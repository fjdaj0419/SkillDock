import Foundation
import Yams

public struct DescriptionSuggestion: Codable, Equatable {
    public let skillName: String
    public let competitor: String?
    public let currentDescription: String
    public let suggestedDescription: String
    public let addedClause: String
    public let reason: String
}

func repairSimpleYAMLFrontmatter(_ header: String) -> (repaired: String, fixes: [String])? {
    let rawLines = header.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    var lines = rawLines
    var fixes: [String] = []

    // 1. Replace leading tabs with two spaces
    var fixedTabs = false
    for i in lines.indices {
        if lines[i].hasPrefix("\t") {
            let leadingTabs = lines[i].prefix { $0 == "\t" }.count
            lines[i] = String(repeating: "  ", count: leadingTabs) + lines[i].dropFirst(leadingTabs)
            fixedTabs = true
        }
    }
    if fixedTabs { fixes.append("将 YAML 中的制表符缩进转换为空格") }

    // 2. Quote top-level scalar values that contain unquoted colons/brackets causing YAML parse failure
    let scalarKeys: Set<String> = ["name", "description", "compatibility", "version", "license", "maintainer", "author"]
    var fixedQuotes = false
    for i in lines.indices {
        let line = lines[i]
        guard !line.hasPrefix(" "), !line.hasPrefix("#"), !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
        guard let colonIdx = line.firstIndex(of: ":") else { continue }
        let key = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
        let afterColon = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
        guard scalarKeys.contains(key), !afterColon.isEmpty else { continue }
        if ["|", ">", "|-", ">-", "|+", ">+"].contains(afterColon) { continue }
        if (afterColon.hasPrefix("\"") && afterColon.hasSuffix("\""))
            || (afterColon.hasPrefix("'") && afterColon.hasSuffix("'")) { continue }
        if afterColon.contains(": ") || afterColon.hasPrefix("[") || afterColon.hasPrefix("{") || afterColon.contains(" #") {
            let escaped = afterColon
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            lines[i] = "\(key): \"\(escaped)\""
            fixedQuotes = true
        }
    }
    if fixedQuotes { fixes.append("为包含特殊字符的 YAML 字段值补充引号") }

    // 3. Deduplicate top-level keys (keep the last occurrence of each duplicate block)
    var blocks: [(key: String?, lines: [String])] = []
    for line in lines {
        let isTopLevel = !line.hasPrefix(" ") && !line.hasPrefix("#") && !line.trimmingCharacters(in: .whitespaces).isEmpty
        if isTopLevel, let colonIdx = line.firstIndex(of: ":") {
            let key = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
            blocks.append((key: key, lines: [line]))
        } else if !blocks.isEmpty {
            blocks[blocks.count - 1].lines.append(line)
        } else {
            blocks.append((key: nil, lines: [line]))
        }
    }
    var seenKeys = Set<String>()
    var dedupedReverse: [(key: String?, lines: [String])] = []
    var removedDup = false
    for block in blocks.reversed() {
        if let key = block.key {
            if seenKeys.insert(key).inserted {
                dedupedReverse.append(block)
            } else {
                removedDup = true
            }
        } else {
            dedupedReverse.append(block)
        }
    }
    if removedDup {
        lines = dedupedReverse.reversed().flatMap(\.lines)
        fixes.append("移除 YAML 文件头中的重复字段")
    }

    guard !fixes.isEmpty else { return nil }
    let candidate = lines.joined(separator: "\n")
    guard let node = try? Yams.compose(yaml: candidate),
          let mapping = node.mapping else { return nil }
    let keys = mapping.compactMap { $0.key.scalar?.string }
    guard Set(keys).count == keys.count,
          ((try? Yams.load(yaml: candidate)) as? [String: Any]) != nil else { return nil }
    return (candidate, fixes)
}

func findReferenceCandidate(for brokenRef: String, in skillDir: URL) -> String? {
    let cleanRef = brokenRef.hasPrefix("./") ? String(brokenRef.dropFirst(2)) : brokenRef
    let targetLower = cleanRef.lowercased()
    let targetBase = URL(fileURLWithPath: cleanRef).lastPathComponent.lowercased()
    guard !targetBase.isEmpty else { return nil }

    var allFiles: [String] = []
    for folder in ["references", "assets", "scripts", "agents"] {
        let dir = skillDir.appendingPathComponent(folder)
        guard dir.directory, let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
        for case let fileURL as URL in enumerator {
            guard !fileURL.directory else { continue }
            let rel = fileURL.path.replacingOccurrences(of: skillDir.path + "/", with: "")
            allFiles.append(rel)
            if allFiles.count >= 200 { break }
        }
    }

    // 1. Exact case-insensitive relative path match
    let caseMatches = allFiles.filter { $0.lowercased() == targetLower }
    if caseMatches.count == 1 { return caseMatches[0] }

    // 2. Unambiguous basename match
    let baseMatches = allFiles.filter { URL(fileURLWithPath: $0).lastPathComponent.lowercased() == targetBase }
    if baseMatches.count == 1 { return baseMatches[0] }
    return nil
}

struct SkillTransform {
    let skillMarkdownData: Data?
    let fileOverrides: [String: Data]
    let chmodRelativePaths: Set<String>
    let summary: String
    let changes: [String]
}

extension Dock {
    func computeFixTransform(for sourceDir: URL, folder: String) throws -> SkillTransform {
        let skillURL = sourceDir.skillFile
        guard fm.fileExists(atPath: skillURL.path) else {
            throw DockError("该目录缺少 SKILL.md，无法自动修复。")
        }
        let data = try readMarkdown(skillURL)
        let original = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let cleanText = String(original.drop(while: { $0 == "\u{FEFF}" }))
        let lines = cleanText.components(separatedBy: "\n")

        var changes: [String] = []
        var updatedContent: String?

        let validFolderSlug = folder.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let targetName = validFolderSlug.isEmpty ? "skill" : String(validFolderSlug.prefix(64))

        func synthesizeDescription(from body: String) -> String {
            for raw in body.components(separatedBy: "\n") {
                let t = raw.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") || t.hasPrefix("```") || t.hasPrefix("---") { continue }
                let plain = t.replacingOccurrences(of: #"[*_`]"#, with: "", options: .regularExpression)
                if plain.count >= 4 {
                    return String(plain.prefix(240))
                }
            }
            return "Skill \(targetName) 的使用说明"
        }

        let hasFrontmatter = lines.first?.trimmingCharacters(in: .whitespaces) == "---"
            && lines.indices.dropFirst().contains(where: { lines[$0] == "---" || lines[$0] == "..." })

        if !hasFrontmatter {
            let desc = synthesizeDescription(from: cleanText)
            let yaml = try Yams.dump(object: ["name": targetName, "description": desc], sortKeys: true)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            updatedContent = "---\n\(yaml)\n---\n\n\(cleanText)"
            changes.append("补齐缺失的 YAML 文件头（name: \(targetName)）")
        } else if let end = lines.indices.dropFirst().first(where: { lines[$0] == "---" || lines[$0] == "..." }) {
            var header = lines[1..<end].joined(separator: "\n")
            let body = lines.dropFirst(end + 1).joined(separator: "\n")
            var modified = false

            // Check for parse failure or duplicate YAML keys and repair simple issues automatically
            let parsedNode = try? Yams.compose(yaml: header)
            let parsedKeys = parsedNode?.mapping?.compactMap { $0.key.scalar?.string } ?? []
            let hasDupKeys = Set(parsedKeys).count != parsedKeys.count
            if parsedNode?.mapping == nil || hasDupKeys || ((try? Yams.load(yaml: header)) as? [String: Any]) == nil {
                if let repaired = repairSimpleYAMLFrontmatter(header) {
                    header = repaired.repaired
                    changes.append(contentsOf: repaired.fixes)
                    modified = true
                }
            }

            if var dict = (try? Yams.load(yaml: header)) as? [String: Any] {
                let currentName = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let nameValid = currentName.count >= 1 && currentName.count <= 64
                    && currentName.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil
                if currentName.isEmpty {
                    dict["name"] = targetName
                    changes.append("补齐缺失字段 name: \(targetName)")
                    modified = true
                } else if !nameValid {
                    dict["name"] = targetName
                    changes.append("规范化非法名称 \(currentName) → \(targetName)")
                    modified = true
                } else if currentName != folder && folder.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil {
                    dict["name"] = folder
                    changes.append("统一 name 字段与目录名：\(currentName) → \(folder)")
                    modified = true
                }

                let currentDesc = (dict["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if currentDesc.isEmpty {
                    dict["description"] = synthesizeDescription(from: body)
                    changes.append("根据正文自动补充 description")
                    modified = true
                } else if currentDesc.count > 1024 {
                    dict["description"] = String(currentDesc.prefix(1020)) + "…"
                    changes.append("裁剪超长 description 至 1024 字符以内")
                    modified = true
                }

                if let compat = dict["compatibility"] as? String {
                    let trimmed = compat.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        dict.removeValue(forKey: "compatibility")
                        changes.append("移除空的 compatibility 字段")
                        modified = true
                    } else if trimmed.count > 500 {
                        dict["compatibility"] = String(trimmed.prefix(496)) + "…"
                        changes.append("裁剪超长 compatibility 至 500 字符以内")
                        modified = true
                    }
                }

                // Auto-fill missing license if active team policy requires license
                if let effective = loadEffectivePolicy()?.policy, effective.requireLicense {
                    let existingLicense = ((dict["license"] as? String)
                        ?? ((dict["metadata"] as? [String: Any])?["license"] as? String) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if existingLicense.isEmpty {
                        let defaultLicense = effective.allowedLicenses.first ?? "Internal"
                        dict["license"] = defaultLicense
                        changes.append("按团队策略补齐缺失字段 license: \(defaultLicense)")
                        modified = true
                    }
                }

                if modified {
                    let dumped = try Yams.dump(object: dict, sortKeys: true)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    updatedContent = "---\n\(dumped)\n---\n\(body)"
                }
            }
        }

        // Redact plaintext secrets inside SKILL.md (frontmatter + body)
        var workingMarkdown = updatedContent ?? cleanText
        let mdRedacted = redactSecretsInText(workingMarkdown)
        if !mdRedacted.labels.isEmpty {
            workingMarkdown = mdRedacted.text
            updatedContent = workingMarkdown
            changes.append("将 SKILL.md 中的疑似明文密钥替换为环境变量占位符（\(mdRedacted.labels.joined(separator: "、"))）")
        }

        // Replace hardcoded local user paths in SKILL.md with ~/
        if let pathRegex = try? NSRegularExpression(pattern: hardcodedHomePathPattern) {
            let range = NSRange(workingMarkdown.startIndex..., in: workingMarkdown)
            if pathRegex.firstMatch(in: workingMarkdown, range: range) != nil {
                workingMarkdown = pathRegex.stringByReplacingMatches(in: workingMarkdown, range: range, withTemplate: "~/")
                updatedContent = workingMarkdown
                changes.append("将 SKILL.md 中的硬编码个人主目录路径替换为通用写法 ~/")
            }
        }

        // Fix unambiguous broken relative references in SKILL.md
        let refPattern = #"(?:references|assets|scripts|agents)/[A-Za-z0-9_./-]+"#
        if let refRegex = try? NSRegularExpression(pattern: refPattern) {
            let matches = refRegex.matches(in: workingMarkdown, range: NSRange(workingMarkdown.startIndex..., in: workingMarkdown))
            var seenRefs = Set<String>()
            for m in matches {
                guard let r = Range(m.range, in: workingMarkdown) else { continue }
                let ref = String(workingMarkdown[r])
                guard seenRefs.insert(ref).inserted else { continue }
                guard !fm.fileExists(atPath: sourceDir.appendingPathComponent(ref).path),
                      let candidate = findReferenceCandidate(for: ref, in: sourceDir),
                      candidate != ref else { continue }
                workingMarkdown = workingMarkdown.replacingOccurrences(of: ref, with: candidate)
                updatedContent = workingMarkdown
                changes.append("修正失效引用路径：\(ref) → \(candidate)")
            }
        }

        // Check scripts/ under scripts/: executable permission, secret redaction & Shell set -e guard
        var chmodPaths = Set<String>()
        var fileOverrides: [String: Data] = [:]
        let scriptsDir = sourceDir.appendingPathComponent("scripts")
        if scriptsDir.directory,
           let items = try? fm.contentsOfDirectory(at: scriptsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for script in items.prefix(24).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where !script.directory && script.symlink == nil {
                let ext = script.pathExtension.lowercased()
                let isShell = ext == "sh" || ext == "bash" || ext == "zsh"
                let relPath = "scripts/\(script.lastPathComponent)"
                var scriptContent: String?
                if let attrs = try? fm.attributesOfItem(atPath: script.path),
                   let size = attrs[.size] as? Int, size <= 256 * 1024,
                   let raw = try? Data(contentsOf: script) {
                    scriptContent = String(data: raw, encoding: .utf8)
                }

                let hasShebang = scriptContent?.hasPrefix("#!") == true
                if (isShell || hasShebang) && !fm.isExecutableFile(atPath: script.path) {
                    chmodPaths.insert(relPath)
                }

                guard auditableScriptExtensions.contains(ext), var content = scriptContent else { continue }
                var scriptChanged = false

                // Secret redaction
                let redacted = redactSecretsInText(content)
                if !redacted.labels.isEmpty {
                    content = redacted.text
                    scriptChanged = true
                    changes.append("将脚本 \(script.lastPathComponent) 中的疑似明文密钥替换为环境变量占位符（\(redacted.labels.joined(separator: "、"))）")
                }

                // Hardcoded home paths replacement
                if let pathRegex = try? NSRegularExpression(pattern: hardcodedHomePathPattern) {
                    let range = NSRange(content.startIndex..., in: content)
                    if pathRegex.firstMatch(in: content, range: range) != nil {
                        content = pathRegex.stringByReplacingMatches(in: content, range: range, withTemplate: "~/")
                        scriptChanged = true
                        changes.append("将脚本 \(script.lastPathComponent) 中的硬编码个人目录路径替换为 ~/")
                    }
                }

                // Shell strict error handling protection
                if isShell,
                   !content.contains("set -e"),
                   !content.contains("set -eu"),
                   content.components(separatedBy: "\n").count >= 12 {
                    let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
                    var scriptLines = normalized.components(separatedBy: "\n")
                    let firstLine = scriptLines.first?.lowercased() ?? ""
                    let usesBashOrZsh = ext == "bash" || ext == "zsh" || firstLine.contains("bash") || firstLine.contains("zsh")
                    let strictLine = usesBashOrZsh ? "set -euo pipefail" : "set -eu"
                    if scriptLines.first?.hasPrefix("#!") == true {
                        scriptLines.insert(strictLine, at: 1)
                    } else {
                        scriptLines.insert(strictLine, at: 0)
                    }
                    content = scriptLines.joined(separator: "\n")
                    scriptChanged = true
                    changes.append("为脚本 \(script.lastPathComponent) 添加错误中止保护（\(strictLine)）")
                }

                if scriptChanged {
                    fileOverrides[relPath] = Data(content.utf8)
                }
            }
        }
        if !chmodPaths.isEmpty {
            changes.append("为脚本补充可执行权限（+x）：\(chmodPaths.sorted().joined(separator: "、"))")
        }

        guard !changes.isEmpty else {
            throw DockError("未检测到可自动修复的格式、安全脱敏或脚本保护问题。")
        }

        return SkillTransform(
            skillMarkdownData: updatedContent.map { Data($0.utf8) },
            fileOverrides: fileOverrides,
            chmodRelativePaths: chmodPaths,
            summary: "备份原目录后执行辅助修复：\(changes.joined(separator: "；"))。",
            changes: changes
        )
    }

    func computeAdaptTransform(for sourceDir: URL, targetAgent: Agent) throws -> SkillTransform {
        let skillURL = sourceDir.skillFile
        let data = try readMarkdown(skillURL)
        let original = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let cleanText = String(original.drop(while: { $0 == "\u{FEFF}" }))
        let lines = cleanText.components(separatedBy: "\n")

        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.indices.dropFirst().first(where: { lines[$0] == "---" || lines[$0] == "..." }) else {
            throw DockError("源 SKILL.md 缺少 YAML 文件头，请先执行格式修复后再适配。")
        }

        let header = lines[1..<end].joined(separator: "\n")
        let body = lines.dropFirst(end + 1).joined(separator: "\n")
        guard var dict = (try? Yams.load(yaml: header)) as? [String: Any] else {
            throw DockError("源 SKILL.md 文件头无法解析，请先修复 YAML 语法。")
        }

        let supported = Set(targetAgent.capabilities.supportedFrontmatter.map { $0.lowercased() })
        var stripped: [String] = []
        for key in Array(dict.keys).sorted() {
            if !supported.contains(key.lowercased()) {
                stripped.append(key)
                dict.removeValue(forKey: key)
            }
        }

        var changes: [String] = []
        if !stripped.isEmpty {
            var meta = (dict["metadata"] as? [String: Any]) ?? [:]
            meta["adapted_for"] = targetAgent.key
            meta["stripped_fields"] = stripped.joined(separator: ", ")
            dict["metadata"] = meta
            changes.append("移除 \(targetAgent.title) 不支持的扩展字段：\(stripped.joined(separator: "、"))")
        } else {
            var meta = (dict["metadata"] as? [String: Any]) ?? [:]
            meta["adapted_for"] = targetAgent.key
            dict["metadata"] = meta
            changes.append("已按 \(targetAgent.title) 规范生成独立适配副本（所有字段均兼容）")
        }

        let dumped = try Yams.dump(object: dict, sortKeys: true)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let adapted = "---\n\(dumped)\n---\n\(body)"

        return SkillTransform(
            skillMarkdownData: Data(adapted.utf8),
            fileOverrides: [:],
            chmodRelativePaths: [],
            summary: "为 \(targetAgent.title) 生成独立适配副本：\(changes.joined(separator: "；"))。原有源文件保持不变。",
            changes: changes
        )
    }

    func isEntryFixable(_ entry: Entry) -> Bool {
        guard entry.link == nil else { return false }
        let fixableKinds: Set<String> = ["元数据缺失", "缺少名称", "名称格式", "目录名不同", "描述异常", "兼容性说明"]
        if entry.issues.contains(where: { fixableKinds.contains($0.kind) }) {
            return true
        }
        let fixableSecurityKinds: Set<String> = ["脚本缺少执行权限", "缺少错误中止保护", "疑似明文密钥", "硬编码路径"]
        if entry.securityFindings.contains(where: { fixableSecurityKinds.contains($0.kind) }) {
            return true
        }
        return false
    }

    // MARK: - Targeted Atomic Fix Transforms (License, Concurrency Tmp/Port, Description Boundary)

    func computeLicenseFixTransform(for sourceDir: URL, license: String) throws -> SkillTransform {
        let cleanLicense = license.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLicense.isEmpty, cleanLicense.count <= 64 else {
            throw DockError("请填写有效的许可证名称（例如 MIT、Apache-2.0 或 Internal）。")
        }
        let skillURL = sourceDir.skillFile
        let data = try readMarkdown(skillURL)
        let original = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let cleanText = String(original.drop(while: { $0 == "\u{FEFF}" }))
        let lines = cleanText.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.indices.dropFirst().first(where: { lines[$0] == "---" || lines[$0] == "..." }) else {
            throw DockError("SKILL.md 缺少 YAML 文件头，请先执行基础修复。")
        }
        let header = lines[1..<end].joined(separator: "\n")
        let body = lines.dropFirst(end + 1).joined(separator: "\n")
        guard var dict = (try? Yams.load(yaml: header)) as? [String: Any] else {
            throw DockError("YAML 文件头无法解析，请先修复格式。")
        }
        dict["license"] = cleanLicense
        let dumped = try Yams.dump(object: dict, sortKeys: true).trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = "---\n\(dumped)\n---\n\(body)"
        return SkillTransform(
            skillMarkdownData: Data(updated.utf8),
            fileOverrides: [:],
            chmodRelativePaths: [],
            summary: "备份原目录后在 SKILL.md 写入 license: \(cleanLicense)。",
            changes: ["写入 license: \(cleanLicense)"]
        )
    }

    func computeConcurrencyTmpFixTransform(for sourceDir: URL, sharedTmpPath: String) throws -> SkillTransform {
        let trimmed = sharedTmpPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/tmp/"), trimmed.count > 5 else {
            throw DockError("请指定要隔离的固定临时路径（以 /tmp/ 开头）。")
        }
        let suffix = String(trimmed.dropFirst(5))
        let scriptsDir = sourceDir.appendingPathComponent("scripts")
        guard scriptsDir.directory,
              let items = try? fm.contentsOfDirectory(at: scriptsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            throw DockError("未找到 scripts/ 目录。")
        }
        var fileOverrides: [String: Data] = [:]
        var changes: [String] = []
        for script in items.prefix(24).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where !script.directory && script.symlink == nil {
            let ext = script.pathExtension.lowercased()
            guard ["sh", "bash", "zsh"].contains(ext),
                  let raw = try? Data(contentsOf: script), raw.count <= 256 * 1024,
                  let content = String(data: raw, encoding: .utf8),
                  content.contains(trimmed) else { continue }
            let isolated = "${TMPDIR:-/tmp}/\(suffix).$$"
            let updated = content.replacingOccurrences(of: trimmed, with: isolated)
            if updated != content {
                fileOverrides["scripts/\(script.lastPathComponent)"] = Data(updated.utf8)
                changes.append("脚本 \(script.lastPathComponent)：\(trimmed) → \(isolated)")
            }
        }
        guard !fileOverrides.isEmpty else {
            throw DockError("未在 Shell 脚本中检测到固定路径 \(trimmed)（非 Shell 脚本请手动改用进程隔离临时目录）。")
        }
        return SkillTransform(
            skillMarkdownData: nil,
            fileOverrides: fileOverrides,
            chmodRelativePaths: [],
            summary: "备份原目录后隔离并发临时路径：\(changes.joined(separator: "；"))。",
            changes: changes
        )
    }

    func computeConcurrencyPortFixTransform(for sourceDir: URL, portSpec: String) throws -> SkillTransform {
        let parts = portSpec.split(separator: ":").map(String.init)
        guard let oldPort = parts.first, Int(oldPort) != nil else {
            throw DockError("端口号格式无效。")
        }
        let newPort = parts.count > 1 && Int(parts[1]) != nil ? parts[1] : String(findFreeLocalPort())
        let scriptsDir = sourceDir.appendingPathComponent("scripts")
        guard scriptsDir.directory,
              let items = try? fm.contentsOfDirectory(at: scriptsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            throw DockError("未找到 scripts/ 目录。")
        }
        let pattern = #"(--port[=\s]+|PORT[=\s]+|localhost:|127\.0\.0\.1:)\#(oldPort)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            throw DockError("端口匹配规则初始化失败。")
        }
        var fileOverrides: [String: Data] = [:]
        var changes: [String] = []
        for script in items.prefix(24).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where !script.directory && script.symlink == nil {
            let ext = script.pathExtension.lowercased()
            guard ["sh", "bash", "zsh", "py", "js", "mjs", "ts"].contains(ext),
                  let raw = try? Data(contentsOf: script), raw.count <= 256 * 1024,
                  let content = String(data: raw, encoding: .utf8) else { continue }
            let range = NSRange(content.startIndex..., in: content)
            guard regex.firstMatch(in: content, range: range) != nil else { continue }
            let isShell = ["sh", "bash", "zsh"].contains(ext)
            let replacement = isShell ? "$1${SKILL_PORT:-\(newPort)}" : "$1\(newPort)"
            let updated = regex.stringByReplacingMatches(in: content, range: range, withTemplate: replacement)
            if updated != content {
                fileOverrides["scripts/\(script.lastPathComponent)"] = Data(updated.utf8)
                changes.append("脚本 \(script.lastPathComponent)：端口 \(oldPort) → \(isShell ? "${SKILL_PORT:-\(newPort)}" : newPort)")
            }
        }
        guard !fileOverrides.isEmpty else {
            throw DockError("未在 scripts/ 中找到固定端口 \(oldPort)。")
        }
        return SkillTransform(
            skillMarkdownData: nil,
            fileOverrides: fileOverrides,
            chmodRelativePaths: [],
            summary: "备份原目录后隔离固定端口：\(changes.joined(separator: "；"))。",
            changes: changes
        )
    }

    func computeDescriptionUpdateTransform(for sourceDir: URL, newDescription: String) throws -> SkillTransform {
        let trimmed = newDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 1024 else {
            throw DockError("description 长度需在 1 至 1024 个字符之间。")
        }
        let skillURL = sourceDir.skillFile
        let data = try readMarkdown(skillURL)
        let original = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let cleanText = String(original.drop(while: { $0 == "\u{FEFF}" }))
        let lines = cleanText.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.indices.dropFirst().first(where: { lines[$0] == "---" || lines[$0] == "..." }) else {
            throw DockError("SKILL.md 缺少 YAML 文件头，请先执行基础修复。")
        }
        let header = lines[1..<end].joined(separator: "\n")
        let body = lines.dropFirst(end + 1).joined(separator: "\n")
        guard var dict = (try? Yams.load(yaml: header)) as? [String: Any] else {
            throw DockError("YAML 文件头无法解析，请先修复格式。")
        }
        dict["description"] = trimmed
        let dumped = try Yams.dump(object: dict, sortKeys: true).trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = "---\n\(dumped)\n---\n\(body)"
        return SkillTransform(
            skillMarkdownData: Data(updated.utf8),
            fileOverrides: [:],
            chmodRelativePaths: [],
            summary: "备份原目录后更新 SKILL.md 触发描述（description），划清自动触发边界。",
            changes: ["更新 description（\(trimmed.count) 字符）"]
        )
    }

    public func suggestDescriptionBoundary(for skillName: String, competitor: String? = nil) throws -> DescriptionSuggestion {
        let inventory = scan()
        guard let skill = inventory.skills.first(where: { $0.name == skillName }),
              let primary = skill.entries.first(where: { !$0.digest.isEmpty }) else {
            throw DockError("未找到 Skill：\(skillName)")
        }
        let current = primary.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCJK = current.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }

        let rivalName: String?
        if let competitor, !competitor.isEmpty {
            rivalName = competitor
        } else {
            rivalName = inventory.overlap.pairs.first(where: { $0.skillA == skillName || $0.skillB == skillName })
                .map { $0.skillA == skillName ? $0.skillB : $0.skillA }
        }

        var clause: String
        var reason: String
        if let rivalName, let rival = inventory.skills.first(where: { $0.name == rivalName }) {
            let rivalDesc = rival.entries.first(where: { !$0.description.isEmpty })?.description ?? ""
            let myTokens = extractSemanticTokens(skill.name + " " + current)
            let rivalTokens = extractSemanticTokens(rival.name + " " + rivalDesc)
            let rivalOnly = rivalTokens.subtracting(myTokens).sorted().prefix(4)
            let topicStr = rivalOnly.isEmpty ? rivalName : rivalOnly.joined(separator: "、")
            if hasCJK {
                clause = "不用于：\(topicStr)等更适合「\(rivalName)」的任务场景。"
            } else {
                clause = "Not for: \(topicStr) tasks handled by \(rivalName)."
            }
            reason = "根据与「\(rivalName)」的差异关键词自动草拟排除条款，可在下方微调后再预览写入。"
        } else {
            if hasCJK {
                clause = "不用于：无关的通用问答、单纯文案润色或超出本技能明确范围的任务。"
            } else {
                clause = "Not for: general Q&A or tasks outside this skill's specific workflow."
            }
            reason = "已草拟通用排除条款，建议补充具体不适用场景以减少误触发。"
        }

        let separator = current.isEmpty ? "" : (hasCJK ? (current.hasSuffix("。") ? "" : "。") : (current.hasSuffix(".") ? " " : ". "))
        var suggested = current + separator + clause
        if suggested.count > 1024 {
            suggested = String(suggested.prefix(1020)) + "…"
        }
        return DescriptionSuggestion(
            skillName: skillName,
            competitor: rivalName,
            currentDescription: current,
            suggestedDescription: suggested,
            addedClause: clause,
            reason: reason
        )
    }
}
