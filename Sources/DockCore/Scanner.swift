import Foundation
import Yams

private extension String {
    var cleaned: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    func captures(_ pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: self) else { return nil }
            return String(self[range])
        }
    }
}

extension Dock {
    public func scan() -> Inventory {
        var entries: [Entry] = []
        let catalog = allAgents
        let active = catalog.filter(\.enabled)
        let activeByKey = Dictionary(uniqueKeysWithValues: active.map { ($0.key, $0) })
        var roots = locations
        for i in roots.indices {
            let root = roots[i]
            guard root.url.exists else {
                roots[i].status = "未创建"
                continue
            }
            let ignored = Set((activeByKey[root.agent]?.ignoreEntries ?? []).map { $0.lowercased() })
            do {
                let children = try fm.contentsOfDirectory(at: root.url, includingPropertiesForKeys: nil,
                                                         options: [.skipsHiddenFiles])
                for child in children.sorted(by: { $0.path < $1.path }) {
                    if ignored.contains(child.lastPathComponent.lowercased()) { continue }
                    guard child.directory || child.symlink != nil else { continue }
                    entries.append(inspect(root.url.appendingPathComponent(child.lastPathComponent), root: root.key))
                }
            } catch {
                roots[i].status = "读取失败"
                roots[i].issue = error.localizedDescription
            }
        }
        let groups = Dictionary(grouping: entries, by: \.name)
        let skills = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { group($0, entries: groups[$0] ?? [], locations: roots, agents: active) }
        return Inventory(home: home.path, project: project?.path, scanned: Date(),
                         locations: roots, agents: active, catalog: catalog, skills: skills)
    }

    func inspect(_ url: URL, root: String) -> Entry {
        let file = url.skillFile
        let folder = url.lastPathComponent
        var entry = Entry(root: root, path: url.path, real: file.real.path, link: url.symlink,
                          folder: folder, name: folder)
        guard fm.fileExists(atPath: file.path) else {
            let broken = (url.symlink != nil && !url.directory) || file.symlink != nil
            entry.issues.append(Issue(broken ? "链接失效" : "缺少文件",
                                      broken ? "目标不可访问，\(url.symlink ?? file.symlink ?? url.path)" : "入口中缺少 SKILL.md",
                                      broken ? "检查链接目标是否移动，或解除失效的链接。" : "确认所选目录直接包含 SKILL.md。",
                                      blocking: true))
            return entry
        }
        do {
            let data = try readMarkdown(file)
            entry.digest = hash(data)
            let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
            let lines = text.drop(while: { $0 == "\u{FEFF}" }).components(separatedBy: "\n")
            guard lines.first?.cleaned == "---", let end = lines.indices.dropFirst().first(where: {
                lines[$0] == "---" || lines[$0] == "..."
            }) else {
                entry.issues.append(Issue("元数据缺失", "未找到完整的 YAML 文件头", "用两行 --- 包围 name 和 description。", blocking: true))
                return entry
            }
            let header = lines[1..<end].joined(separator: "\n")
            do {
                guard let node = try compose(yaml: header), let mapping = node.mapping else {
                    throw DockError("文件头需要键值对")
                }
                let keys = mapping.compactMap { $0.key.scalar?.string }
                if Set(keys).count != keys.count { throw DockError("文件头存在重复字段") }
                parse(node, into: &entry)
            } catch {
                if let name = header.captures(#"(?m)^name:[ \t]*["']?([a-zA-Z0-9_-]+)["']?[ \t]*$"#).first {
                    entry.name = name
                }
                let detail = (error as? DockError)?.localizedDescription ?? String(String(describing: error).prefix(180))
                entry.issues.append(Issue("YAML 异常", detail, "检查文件头中的缩进和引号。当前名称仅供定位。", blocking: true))
            }
            let body = lines.dropFirst(end + 1).joined(separator: "\n")
            checkReferences(body, in: &entry)
        } catch {
            entry.issues.append(Issue("无法读取", error.localizedDescription, "检查文件类型、编码和读取权限。", blocking: true))
        }
        return entry
    }

    func readMarkdown(_ url: URL) throws -> Data {
        let info = try url.real.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, (info.fileSize ?? 0) <= 4 * 1024 * 1024 else {
            throw DockError("SKILL.md 应为 4 MB 以内的普通文本文件")
        }
        let data = try Data(contentsOf: url)
        guard String(data: data, encoding: .utf8) != nil else { throw DockError("SKILL.md 需要 UTF-8 编码") }
        return data
    }

    private func parse(_ node: Node, into entry: inout Entry) {
        let name = node["name"]?.scalar?.string.cleaned ?? ""
        if name.isEmpty {
            entry.name = node["slug"]?.scalar?.string.cleaned.nonempty ?? entry.folder
            entry.issues.append(Issue("缺少名称", "文件头缺少 name，暂用 \(entry.name) 显示", "补充与目录名一致的 name。", blocking: true))
        } else {
            entry.name = name
            if name.count > 64 || name.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) == nil {
                entry.issues.append(Issue("名称格式", "name 为 \(name)", "使用 1 至 64 位小写字母、数字或单个分隔连字符。"))
            }
            if name != entry.folder {
                entry.issues.append(Issue("目录名不同", "name 为 \(name)，目录名为 \(entry.folder)", "检查安装时是否添加了后缀，分发时可以使用声明名称。"))
            }
        }
        entry.version = node["metadata"]?["version"]?.scalar?.string ?? node["version"]?.scalar?.string ?? ""
        entry.description = node["description"]?.scalar?.string.cleaned ?? ""
        if entry.description.isEmpty || entry.description.count > 1024 {
            entry.issues.append(Issue("描述异常", "description 长度为 \(entry.description.count)", "补充 1 至 1024 个字符的使用说明。", blocking: entry.description.isEmpty))
        }
        entry.compatibility = node["compatibility"]?.scalar?.string.cleaned ?? ""
        if node["compatibility"] != nil && !(1...500).contains(entry.compatibility.count) {
            entry.issues.append(Issue("兼容性说明", "compatibility 长度为 \(entry.compatibility.count)", "使用 1 至 500 个字符描述运行条件。"))
        }
        var commands = Set<String>()
        for parent in [node, node["metadata"]].compactMap({ $0 }) {
            for field in ["requires", "dependencies"] {
                guard let requirements = parent[field] else { continue }
                for key in ["commands", "bins", "tools"] {
                    if let value = requirements[key] { commands.formUnion(commandNames(value)) }
                }
                if requirements.mapping == nil { commands.formUnion(commandNames(requirements)) }
            }
            if let bins = parent["bins"] { commands.formUnion(commandNames(bins)) }
        }
        for key in ["python3", "node", "git", "ffmpeg", "uv", "jq", "npm", "docker", "brew"] {
            if entry.compatibility.lowercased().range(of: "\\b\(key)\\b", options: .regularExpression) != nil {
                commands.insert(key)
            }
        }
        if entry.compatibility.lowercased().contains("python 3") { commands.insert("python3") }
        entry.commands = commands.sorted()
        for command in entry.commands where executable(command) == nil {
            entry.issues.append(Issue("缺少命令", "在本机搜索路径中找不到 \(command)", "确认已安装 \(command)，并核对 Agent 的 PATH。"))
        }
    }

    private func commandNames(_ value: Node) -> [String] {
        let names = value.sequence?.compactMap { $0.scalar?.string } ?? [value.scalar?.string ?? ""]
        return names.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ", \n")) }
            .filter { $0.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9_.+-]*$"#, options: .regularExpression) != nil }
    }

    private func checkReferences(_ body: String, in entry: inout Entry) {
        let links = body.captures(#"\]\(\s*<?((?:\./)?(?:references|assets|scripts|agents)/[^<>\n)#]+)"#)
        let paths = body.captures(#"\x60((?:\./)?(?:references|assets|scripts|agents)/[\p{L}0-9_./-]+\.[a-zA-Z0-9]+)\x60"#)
        entry.references = Set((links + paths).map {
            let raw = $0.components(separatedBy: " \"").first ?? $0
            return raw.removingPercentEncoding ?? raw
        }).filter { !$0.contains("..") && !$0.contains("*") && !$0.contains("{") }.sorted()
        for ref in entry.references where !fm.fileExists(atPath: entry.url.appendingPathComponent(ref).path) {
            entry.issues.append(Issue("引用待核对", "入口内找不到 \(ref)", "核对相对路径。如果这是示例路径，可以忽略。"))
        }
    }

    private func group(_ name: String, entries: [Entry], locations: [Location], agents: [Agent]) -> Skill {
        let sources = Set(entries.map(\.real)).count
        let versions = Set(entries.map(\.digest).filter { !$0.isEmpty }).count
        var issues = entries.flatMap(\.issues)
        var relation = entries.count > 1 ? "同源共享" : "单一入口"
        if sources > 1 {
            relation = versions > 1 ? "同名异版" : (entries.contains { $0.digest.isEmpty } ? "来源待查" : "同名同文")
            issues.append(Issue(relation, "\(entries.count) 个入口指向 \(sources) 份 SKILL.md",
                                "对照真实路径与正文，再选择要使用的来源。"))
        }
        var seen = Set<Issue>()
        issues = issues.filter { seen.insert($0).inserted }
        var checks = [String: AgentCheck]()
        let sharedRoots = locations.filter { $0.key == "shared" || $0.key == "project-shared" }
        for agent in agents {
            let directRoots = locations.filter { $0.agent == agent.key && $0.key != "shared" && $0.key != "project-shared" }
            let roots = agent.supportsShared ? (directRoots + sharedRoots) : directRoots
            let local = entries.filter { entry in roots.contains { $0.key == entry.root } }
            let directLocal = entries.filter { entry in directRoots.contains { $0.key == entry.root } }
            let evidence = local.map(\.path)
            let status: String
            if local.isEmpty {
                status = roots.contains { $0.issue != nil } ? "待验证" : "无入口"
            } else if local.allSatisfy({ $0.issues.contains(where: \.blocking) }) {
                status = "检查异常"
            } else if Set(local.map(\.real)).count > 1 {
                status = "多份来源"
            } else if local.contains(where: { !$0.issues.isEmpty }) {
                status = "需核对"
            } else if agent.key == "codex", local.allSatisfy({ $0.root == "codex" }) {
                status = "目录待验证"
            } else if agent.key != "codex", directLocal.isEmpty, agent.supportsShared {
                status = "共享候选"
            } else {
                status = "静态通过"
            }
            checks[agent.key] = AgentCheck(status: status, evidence: evidence)
        }
        return Skill(name: name, entries: entries, sources: sources, relation: relation, checks: checks, issues: issues)
    }
}

private extension String {
    var nonempty: String? { isEmpty ? nil : self }
}

extension Dock {
    public func markdown(_ entry: Entry) throws -> String {
        let data = try readMarkdown(entry.url.skillFile)
        guard entry.digest == hash(data) else { throw DockError("文件已变化，请重新扫描。") }
        return String(decoding: data, as: UTF8.self)
    }
}
