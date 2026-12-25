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
        let runtimes = detectRuntimes()
        let mcp = scanMCP(agents: active)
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
                    entries.append(inspect(root.url.appendingPathComponent(child.lastPathComponent), root: root.key, runtimes: runtimes))
                }
            } catch {
                roots[i].status = "读取失败"
                roots[i].issue = error.localizedDescription
            }
        }
        let groups = Dictionary(grouping: entries, by: \.name)
        var skills = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { group($0, entries: groups[$0] ?? [], locations: roots, agents: active, mcp: mcp) }
        let lockStatus = verifyLockfile(skills: skills)
        let lockMap = Dictionary(uniqueKeysWithValues: lockStatus.items.map { ($0.name, $0.state) })
        for i in skills.indices {
            skills[i].lockState = lockMap[skills[i].name] ?? "unlocked"
        }
        let conflicts = analyzeConflicts(skills: skills, mcp: mcp, locations: roots, agents: active)
        let skillGroups = loadGroups()
        let budget = analyzeBudget(skills: skills, agents: active, groups: skillGroups)
        let overlap = analyzeOverlap(skills: skills, agents: active)
        let verification = attachVerificationState(skills: &skills, agents: active)
        // V4.0 team governance enrichment (purely local cache & file read — zero network during scan)
        let remotes = loadRemotes()
        let registryAlerts = computeRegistryAlerts(skills: skills, remotes: remotes)
        let alertBySkill = Dictionary(grouping: registryAlerts, by: \.skillName)
        for i in skills.indices {
            if let matches = alertBySkill[skills[i].name] {
                if matches.contains(where: { $0.status == "yanked" }) {
                    skills[i].registryStatus = "yanked"
                } else if matches.contains(where: { $0.status == "deprecated" }) {
                    skills[i].registryStatus = "deprecated"
                } else {
                    skills[i].registryStatus = "active"
                }
            }
        }
        var allConflicts = conflicts
        for alert in registryAlerts where alert.status == "yanked" || alert.status == "deprecated" {
            allConflicts.append(ConflictItem(
                id: "reg-\(alert.status)-\(alert.remoteId)-\(alert.skillName)",
                kind: alert.status == "yanked" ? "版本已撤回" : "版本已废弃",
                severity: alert.status == "yanked" ? "high" : "medium",
                skills: [alert.skillName],
                detail: "团队源「\(alert.remoteName)」已将「\(alert.skillName)」标记为 \(alert.status == "yanked" ? "紧急撤回（yanked）" : "已废弃（deprecated）")：\(alert.message)",
                advice: alert.replacement.map { "建议迁移到替代 Skill「\($0)」或立即停用当前版本。" } ?? "请停用或升级/降级至团队批准的安全版本。",
                evidence: skills.first(where: { $0.name == alert.skillName })?.entries.map(\.path) ?? []
            ))
        }
        let policy = evaluatePolicy(skills: skills, mcp: mcp, agents: active, remotes: remotes, registryAlerts: registryAlerts)
        return Inventory(home: home.path, project: project?.path, scanned: Date(),
                         locations: roots, agents: active, catalog: catalog, skills: skills,
                         mcp: mcp, conflicts: allConflicts, lockfile: lockStatus, environment: runtimes,
                         groups: skillGroups, budget: budget, overlap: overlap, verification: verification,
                         remotes: remotes, registryAlerts: registryAlerts, policy: policy)
    }

    func inspect(_ url: URL, root: String, runtimes: [RuntimeInfo] = []) -> Entry {
        let file = url.skillFile
        let folder = url.lastPathComponent
        var entry = Entry(root: root, path: url.path, real: file.real.path, link: url.symlink,
                          folder: folder, name: folder)
        guard fm.fileExists(atPath: file.path) else {
            let broken = (url.symlink != nil && !url.directory) || file.symlink != nil
            entry.issues.append(Issue(broken ? "链接失效" : "缺少文件",
                                      broken ? "目标不可访问，\(url.symlink ?? file.symlink ?? url.path)" : "入口中缺少 SKILL.md",
                                      broken ? "检查链接目标是否移动，或解除失效的链接。" : "确认所选目录直接包含 SKILL.md。",
                                      blocking: true, category: "discovery"))
            return entry
        }
        do {
            let data = try readMarkdown(file)
            entry.digest = hash(data)
            let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
            let lines = text.drop(while: { $0 == "\u{FEFF}" }).components(separatedBy: "\n")
            entry.lineCount = lines.count
            entry.estimatedTokens = estimateTokens(text)

            guard lines.first?.cleaned == "---", let end = lines.indices.dropFirst().first(where: {
                lines[$0] == "---" || lines[$0] == "..."
            }) else {
                entry.bodyTokens = entry.estimatedTokens
                entry.totalTokens = entry.estimatedTokens
                entry.issues.append(Issue("元数据缺失", "未找到完整的 YAML 文件头", "用两行 --- 包围 name 和 description，或使用辅助修复自动生成。", blocking: true, category: "format"))
                entry.securityFindings = auditEntrySecurity(entry: entry, body: text)
                entry.fixable = isEntryFixable(entry)
                return entry
            }
            let header = lines[1..<end].joined(separator: "\n")
            entry.metadataTokens = estimateTokens(header)
            var yamlRepairable = false
            do {
                guard let node = try compose(yaml: header), let mapping = node.mapping else {
                    throw DockError("文件头需要键值对")
                }
                let keys = mapping.compactMap { $0.key.scalar?.string }
                entry.frontmatterKeys = keys
                if Set(keys).count != keys.count { throw DockError("文件头存在重复字段") }
                parse(node, into: &entry, runtimes: runtimes)
            } catch {
                if let name = header.captures(#"(?m)^name:[ \t]*["']?([a-zA-Z0-9_-]+)["']?[ \t]*$"#).first {
                    entry.name = name
                }
                let detail = (error as? DockError)?.localizedDescription ?? String(String(describing: error).prefix(180))
                yamlRepairable = repairSimpleYAMLFrontmatter(header) != nil
                let advice = yamlRepairable
                    ? "可通过「预览修复」自动修正缩进、引号或重复字段问题。"
                    : "检查文件头中的缩进和引号。当前名称仅供定位。"
                entry.issues.append(Issue("YAML 异常", detail, advice, blocking: true, category: "format", file: file.path, line: 2))
            }
            let body = lines.dropFirst(end + 1).joined(separator: "\n")
            let bodyStartLine = end + 2
            entry.descriptionChars = entry.description.count
            entry.bodyTokens = estimateTokens(body)
            let hasFixableRef = checkReferences(body, in: &entry, bodyStartLine: bodyStartLine)
            entry.referencesTokens = estimateReferencesTokens(entry)
            entry.totalTokens = entry.metadataTokens + entry.bodyTokens + entry.referencesTokens

            // V2.0 writing guidelines & context budget checks (+ P3 longest sections pinpoint)
            let longSections = (entry.lineCount > 500 || entry.estimatedTokens > 5000)
                ? longestMarkdownSections(in: body, bodyStartLine: bodyStartLine)
                : []
            let sectionHint = longSections.isEmpty ? "" : " 最占篇幅的章节：\(longSections.joined(separator: "、"))。"
            if entry.lineCount > 500 {
                entry.issues.append(Issue("篇幅较长", "SKILL.md 共 \(entry.lineCount) 行（建议 ≤ 500 行）。\(sectionHint)",
                                          "可将上述长篇章节拆到 references/ 子目录按需引用，减少上下文负担。", category: "context", file: file.path))
            }
            if entry.estimatedTokens > 5000 {
                entry.issues.append(Issue("上下文偏大", "正文估算约 \(entry.estimatedTokens) tokens（建议 ≤ 5,000）。\(sectionHint)",
                                          "精简正文或将最长章节拆分到独立文档，降低多 Skill 并发加载截断风险。", category: "context", file: file.path))
            }

            // Nested references check (with file, line, snippet)
            let nested = checkNestedReferences(entry)
            for hit in nested {
                entry.issues.append(Issue("嵌套引用", "引用文件 \(hit.ref) 第 \(hit.line) 行又包含下级相对引用",
                                          "部分 Agent 仅展开一层引用，建议将关键说明保持在单层引用深度内。",
                                          category: "format", file: hit.file, line: hit.line, snippet: hit.snippet))
            }

            // Security & script checks (with file, line, snippet)
            entry.securityFindings = auditEntrySecurity(entry: entry, body: body, bodyStartLine: bodyStartLine)
            for finding in entry.securityFindings {
                entry.issues.append(Issue(finding.kind, finding.detail, finding.advice,
                                          blocking: finding.severity == "high", category: "security",
                                          file: finding.file, line: finding.line, snippet: finding.snippet))
            }

            entry.fixable = isEntryFixable(entry) || (entry.link == nil && (yamlRepairable || hasFixableRef))
        } catch {
            entry.issues.append(Issue("无法读取", error.localizedDescription, "检查文件类型、编码和读取权限。", blocking: true, category: "discovery"))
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

    private func parse(_ node: Node, into entry: inout Entry, runtimes: [RuntimeInfo]) {
        let name = node["name"]?.scalar?.string.cleaned ?? ""
        if name.isEmpty {
            entry.name = node["slug"]?.scalar?.string.cleaned.nonempty ?? entry.folder
            entry.issues.append(Issue("缺少名称", "文件头缺少 name，暂用 \(entry.name) 显示", "补充与目录名一致的 name，或使用辅助修复。", blocking: true, category: "format"))
        } else {
            entry.name = name
            if name.count > 64 || name.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) == nil {
                entry.issues.append(Issue("名称格式", "name 为 \(name)", "使用 1 至 64 位小写字母、数字或单个分隔连字符。", category: "format"))
            }
            if name != entry.folder {
                entry.issues.append(Issue("目录名不同", "name 为 \(name)，目录名为 \(entry.folder)", "检查安装时是否添加了后缀，分发时可以使用声明名称。", category: "format"))
            }
        }
        entry.version = node["metadata"]?["version"]?.scalar?.string ?? node["version"]?.scalar?.string ?? ""
        entry.license = (node["license"]?.scalar?.string ?? node["metadata"]?["license"]?.scalar?.string ?? "").cleaned
        entry.maintainer = (node["maintainer"]?.scalar?.string ?? node["author"]?.scalar?.string ?? node["metadata"]?["maintainer"]?.scalar?.string ?? node["metadata"]?["author"]?.scalar?.string ?? "").cleaned
        entry.description = node["description"]?.scalar?.string.cleaned ?? ""
        if entry.description.isEmpty || entry.description.count > 1024 {
            entry.issues.append(Issue("描述异常", "description 长度为 \(entry.description.count)", "补充 1 至 1024 个字符的使用说明。", blocking: entry.description.isEmpty, category: "format"))
        }
        entry.compatibility = node["compatibility"]?.scalar?.string.cleaned ?? ""
        if node["compatibility"] != nil && !(1...500).contains(entry.compatibility.count) {
            entry.issues.append(Issue("兼容性说明", "compatibility 长度为 \(entry.compatibility.count)", "使用 1 至 500 个字符描述运行条件。", category: "format"))
        }

        // Parse allowed-tools
        if let allowed = node["allowed-tools"] {
            entry.allowedTools = listItems(allowed)
        }

        var commands = Set<String>()
        var envVars = Set<String>()
        var skillDeps = Set<String>()
        var mcpDeps = Set<String>()

        for parent in [node, node["metadata"]].compactMap({ $0 }) {
            for field in ["requires", "dependencies"] {
                guard let requirements = parent[field] else { continue }
                for key in ["commands", "bins", "tools"] {
                    if let value = requirements[key] { commands.formUnion(commandNames(value)) }
                }
                for key in ["env", "environment"] {
                    if let value = requirements[key] { envVars.formUnion(listItems(value)) }
                }
                for key in ["skills", "skill"] {
                    if let value = requirements[key] { skillDeps.formUnion(listItems(value)) }
                }
                for key in ["mcp", "mcp_servers", "mcpServers"] {
                    if let value = requirements[key] { mcpDeps.formUnion(listItems(value)) }
                }
                if requirements.mapping == nil { commands.formUnion(commandNames(requirements)) }
            }
            if let bins = parent["bins"] { commands.formUnion(commandNames(bins)) }
            if let env = parent["env"] { envVars.formUnion(listItems(env)) }
            if let depSkills = parent["depends_on"] ?? parent["depends-on"] {
                skillDeps.formUnion(listItems(depSkills))
            }
            if let mcp = parent["mcp"] ?? parent["mcp_servers"] ?? parent["mcpServers"] {
                mcpDeps.formUnion(listItems(mcp))
            }
        }

        // Infer MCP dependencies from allowed-tools entries like mcp__github__create_issue
        for tool in entry.allowedTools {
            if tool.hasPrefix("mcp__") {
                let parts = tool.dropFirst(5).components(separatedBy: "__")
                if let server = parts.first, !server.isEmpty {
                    mcpDeps.insert(server)
                }
            }
        }

        for key in ["python3", "node", "git", "ffmpeg", "uv", "jq", "npm", "docker", "brew"] {
            if entry.compatibility.lowercased().range(of: "\\b\(key)\\b", options: .regularExpression) != nil {
                commands.insert(key)
            }
        }
        if entry.compatibility.lowercased().contains("python 3") { commands.insert("python3") }

        entry.commands = commands.sorted()
        entry.envVars = envVars.sorted()
        entry.skillDeps = skillDeps.filter { $0.lowercased() != entry.name.lowercased() }.sorted()
        entry.mcpDeps = mcpDeps.sorted()

        for command in entry.commands where executable(command) == nil {
            let installCmd = Platform.installCommand(for: command)
            entry.issues.append(Issue("缺少命令", "在本机搜索路径中找不到 \(command)",
                                      "参考安装命令：\(installCmd)（安装后请核对 Agent 的 PATH）。", category: "dependency"))
        }

        // Runtime version requirements from compatibility
        let runtimeReqs = parseRuntimeRequirements(from: entry.compatibility, runtimes: runtimes)
        entry.runtimes = runtimeReqs
        for req in runtimeReqs where !req.satisfied {
            let actual = req.detectedVersion.map { "当前 \($0)" } ?? "未检测到"
            let installCmd = Platform.installCommand(for: req.runtime)
            entry.issues.append(Issue("运行环境版本", "\(req.runtime) 要求 \(req.requirement)（\(actual)）",
                                      "参考安装/升级命令：\(installCmd)，并确认新版本在 PATH 中优先命中。", category: "dependency"))
        }

        // Required environment variables check
        let processEnv = ProcessInfo.processInfo.environment
        for envName in entry.envVars {
            let val = processEnv[envName] ?? ""
            if val.isEmpty {
                entry.issues.append(Issue("缺少环境变量", "当前环境未设置 \(envName)",
                                          "在目标 Agent 配置或 Shell 中注入：export \(envName)=\"your_value\"", category: "dependency"))
            }
        }
    }

    private func listItems(_ value: Node) -> [String] {
        if let seq = value.sequence {
            return seq.compactMap { $0.scalar?.string.cleaned }.filter { !$0.isEmpty }
        }
        if let str = value.scalar?.string {
            return str.components(separatedBy: CharacterSet(charactersIn: ",\n"))
                .map(\.cleaned).filter { !$0.isEmpty }
        }
        return []
    }

    private func commandNames(_ value: Node) -> [String] {
        let names = value.sequence?.compactMap { $0.scalar?.string } ?? [value.scalar?.string ?? ""]
        return names.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ", \n")) }
            .filter { $0.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9_.+-]*$"#, options: .regularExpression) != nil }
    }

    @discardableResult
    private func checkReferences(_ body: String, in entry: inout Entry, bodyStartLine: Int = 1) -> Bool {
        let links = body.captures(#"\]\(\s*<?((?:\./)?(?:references|assets|scripts|agents)/[^<>\n)#]+)"#)
        let paths = body.captures(#"\x60((?:\./)?(?:references|assets|scripts|agents)/[\p{L}0-9_./-]+\.[a-zA-Z0-9]+)\x60"#)
        entry.references = Set((links + paths).map {
            let raw = $0.components(separatedBy: " \"").first ?? $0
            return raw.removingPercentEncoding ?? raw
        }).filter { !$0.contains("..") && !$0.contains("*") && !$0.contains("{") }.sorted()
        let bodyOffset = max(0, bodyStartLine - 1)
        var hasFixableCandidate = false
        for ref in entry.references where !fm.fileExists(atPath: entry.url.appendingPathComponent(ref).path) {
            let escaped = NSRegularExpression.escapedPattern(for: ref)
            let hit = firstLineMatch(in: body, pattern: escaped, baseLineOffset: bodyOffset)
            let candidate = findReferenceCandidate(for: ref, in: entry.url)
            if candidate != nil { hasFixableCandidate = true }
            let advice = candidate.map { "目录中存在候选文件「\($0)」，可通过「预览修复」一键修正引用路径。" }
                ?? "核对相对路径。如果这是示例路径，可以忽略。"
            entry.issues.append(Issue("引用待核对", "入口内找不到 \(ref)", advice,
                                      category: "format", file: entry.url.skillFile.path, line: hit?.line, snippet: hit?.snippet))
        }
        return hasFixableCandidate
    }

    private func group(_ name: String, entries: [Entry], locations: [Location], agents: [Agent], mcp: MCPInventory) -> Skill {
        let sources = Set(entries.map(\.real)).count
        let versions = Set(entries.map(\.digest).filter { !$0.isEmpty }).count
        var issues = entries.flatMap(\.issues)
        var relation = entries.count > 1 ? "同源共享" : "单一入口"
        if sources > 1 {
            relation = versions > 1 ? "同名异版" : (entries.contains { $0.digest.isEmpty } ? "来源待查" : "同名同文")
            issues.append(Issue(relation, "\(entries.count) 个入口指向 \(sources) 份 SKILL.md",
                                "对照真实路径与正文，再选择要使用的来源。", category: "conflict"))
        }
        var seen = Set<Issue>()
        issues = issues.filter { seen.insert($0).inserted }
        var checks = [String: AgentCheck]()
        let sharedRoots = locations.filter { $0.key == "shared" || $0.key == "project-shared" }
        let enabledMCPsByAgent = Dictionary(grouping: mcp.servers.filter(\.enabled), by: \.agent)

        for agent in agents {
            let directRoots = locations.filter { $0.agent == agent.key && $0.key != "shared" && $0.key != "project-shared" }
            let roots = agent.supportsShared ? (directRoots + sharedRoots) : directRoots
            let local = entries.filter { entry in roots.contains { $0.key == entry.root } }
            let directLocal = entries.filter { entry in directRoots.contains { $0.key == entry.root } }
            let evidence = local.map(\.path)

            // V2.0 capability & MCP readiness evaluation
            let supportedSet = Set(agent.capabilities.supportedFrontmatter.map { $0.lowercased() })
            let unsupportedFields = Array(Set(local.flatMap(\.frontmatterKeys)
                .filter { !supportedSet.contains($0.lowercased()) })).sorted()
            let requiredMCPs = Array(Set(local.flatMap(\.mcpDeps))).sorted()
            let configuredMCPs = Set((enabledMCPsByAgent[agent.key] ?? []).map { $0.name.lowercased() })
            let missingMCPs = requiredMCPs.filter { !configuredMCPs.contains($0.lowercased()) }

            var reasons: [String] = []
            if !unsupportedFields.isEmpty {
                reasons.append("扩展字段 \(unsupportedFields.joined(separator: "、")) 在 \(agent.title) 中可能被忽略")
            }
            if !missingMCPs.isEmpty {
                reasons.append("依赖的 MCP（\(missingMCPs.joined(separator: "、"))）尚未在 \(agent.title) 中启用")
            }
            if !local.isEmpty && !agent.capabilities.notes.isEmpty {
                reasons.append(agent.capabilities.notes)
            }

            let status: String
            if local.isEmpty {
                status = roots.contains { $0.issue != nil } ? "待验证" : "无入口"
            } else if local.allSatisfy({ $0.issues.contains(where: \.blocking) }) {
                status = "检查异常"
            } else if Set(local.map(\.real)).count > 1 {
                status = "多份来源"
            } else if !missingMCPs.isEmpty {
                status = "缺少 MCP"
            } else if local.contains(where: { !$0.issues.isEmpty }) {
                status = "需核对"
            } else if !unsupportedFields.isEmpty {
                status = "字段差异"
            } else if agent.key == "codex", local.allSatisfy({ $0.root == "codex" }) {
                status = "目录待验证"
            } else if agent.key != "codex", directLocal.isEmpty, agent.supportsShared {
                status = "共享候选"
            } else {
                status = "静态通过"
            }

            checks[agent.key] = AgentCheck(
                status: status,
                evidence: evidence,
                loading: "待验证",
                execution: "待验证",
                unsupportedFields: unsupportedFields,
                missingMCPs: missingMCPs,
                reasons: reasons,
                adaptable: !unsupportedFields.isEmpty
            )
        }
        let license = entries.compactMap { $0.license.nonempty }.first ?? ""
        return Skill(name: name, entries: entries, sources: sources, relation: relation, checks: checks, issues: issues, license: license)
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
