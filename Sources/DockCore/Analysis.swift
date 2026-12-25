import Foundation

private let runtimeProbeCacheLock = NSLock()
private var cachedRuntimeProbe: (at: Date, runtimes: [RuntimeInfo])?

let auditableScriptExtensions: Set<String> = ["sh", "bash", "zsh", "py", "js", "mjs", "ts", "rb"]

let hardcodedHomePathPattern = #"(?:/Users/[A-Za-z0-9._-]+/|/home/[A-Za-z0-9._-]+/|C:\\Users\\[^\\\s]+\\)"#

let secretScanPatterns: [(label: String, placeholder: String, regex: String)] = [
    ("Anthropic Key", "${ANTHROPIC_API_KEY}", #"\bsk-ant-[A-Za-z0-9_-]{20,}\b"#),
    ("OpenAI / Anthropic Key", "${OPENAI_API_KEY}", #"\bsk-(?:proj-)?[A-Za-z0-9_-]{20,}\b"#),
    ("GitHub Token", "${GITHUB_TOKEN}", #"\b(?:ghp_[A-Za-z0-9]{24,}|github_pat_[A-Za-z0-9_]{30,})\b"#),
    ("Slack Token", "${SLACK_TOKEN}", #"\bxox[baprs]-[A-Za-z0-9-]{16,}\b"#),
    ("Google API Key", "${GOOGLE_API_KEY}", #"\bAIza[0-9A-Za-z_-]{28,}\b"#),
    ("AWS Access Key", "${AWS_ACCESS_KEY_ID}", #"\bAKIA[0-9A-Z]{16}\b"#)
]

func firstLineMatch(in text: String, pattern: String, baseLineOffset: Int = 0) -> (line: Int, snippet: String, match: String)? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
    let lines = normalized.components(separatedBy: "\n")
    for (idx, rawLine) in lines.enumerated() {
        let range = NSRange(rawLine.startIndex..., in: rawLine)
        if let m = regex.firstMatch(in: rawLine, range: range),
           let swiftRange = Range(m.range, in: rawLine) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let clipped = trimmed.count > 120 ? String(trimmed.prefix(117)) + "…" : trimmed
            return (baseLineOffset + idx + 1, clipped, String(rawLine[swiftRange]))
        }
    }
    return nil
}

func longestMarkdownSections(in body: String, bodyStartLine: Int) -> [String] {
    let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    var sections: [(title: String, start: Int, count: Int)] = []
    var currentTitle = "正文开头"
    var currentStart = bodyStartLine
    var currentCount = 0

    for (idx, line) in lines.enumerated() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
            if currentCount >= 30 {
                sections.append((currentTitle, currentStart, currentCount))
            }
            currentTitle = trimmed
            currentStart = bodyStartLine + idx
            currentCount = 1
        } else {
            currentCount += 1
        }
    }
    if currentCount >= 30 {
        sections.append((currentTitle, currentStart, currentCount))
    }
    return sections
        .sorted { $0.count > $1.count }
        .prefix(3)
        .map { "\($0.title)（L\($0.start)-L\($0.start + $0.count - 1)，\($0.count) 行）" }
}

struct NestedReferenceHit {
    let ref: String
    let file: String
    let line: Int
    let snippet: String
}

func redactSecretsInText(_ text: String) -> (text: String, labels: [String]) {
    var updated = text
    var labels: [String] = []
    for item in secretScanPatterns {
        guard let regex = try? NSRegularExpression(pattern: item.regex) else { continue }
        let range = NSRange(updated.startIndex..., in: updated)
        if regex.firstMatch(in: updated, range: range) != nil {
            updated = regex.stringByReplacingMatches(in: updated, range: range, withTemplate: item.placeholder)
            labels.append(item.label)
        }
    }
    return (updated, labels)
}

extension Dock {
    func detectRuntimes() -> [RuntimeInfo] {
        runtimeProbeCacheLock.lock()
        if let cached = cachedRuntimeProbe, Date().timeIntervalSince(cached.at) < 30 {
            runtimeProbeCacheLock.unlock()
            return cached.runtimes
        }
        runtimeProbeCacheLock.unlock()

        let specs: [(name: String, bin: String, args: [String])] = [
            ("python3", "python3", ["--version"]),
            ("node", "node", ["--version"]),
            ("git", "git", ["--version"]),
            ("uv", "uv", ["--version"]),
            ("swift", "swift", ["--version"]),
            ("go", "go", ["version"]),
            ("docker", "docker", ["--version"]),
            ("jq", "jq", ["--version"]),
            ("ffmpeg", "ffmpeg", ["-version"])
        ]

        var results = Array<RuntimeInfo?>(repeating: nil, count: specs.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: specs.count) { i in
            let spec = specs[i]
            let info: RuntimeInfo
            if let path = self.executable(spec.bin) {
                let version = self.probeVersion(executablePath: path, args: spec.args)
                info = RuntimeInfo(name: spec.name, path: path, version: version)
            } else {
                info = RuntimeInfo(name: spec.name, path: nil, version: nil)
            }
            lock.lock()
            results[i] = info
            lock.unlock()
        }
        let finalResults = results.compactMap { $0 }

        runtimeProbeCacheLock.lock()
        cachedRuntimeProbe = (Date(), finalResults)
        runtimeProbeCacheLock.unlock()
        return finalResults
    }

    func probeVersion(executablePath: String, args: [String]) -> String? {
        // Most tools print the version to stdout, but some (older go, some
        // docker builds) use stderr — merge the streams and read both. The
        // exit code is deliberately not checked: a few tools exit non-zero on
        // a version query yet still print a usable version string.
        guard let result = ProcessRunner.run(
            executable: URL(fileURLWithPath: executablePath),
            arguments: args,
            timeout: 1.2,
            mergeStandardError: true,
            maxOutputBytes: 64 * 1024
        ), !result.timedOut else { return nil }

        let output = result.combinedOutput
        let firstLine = output.components(separatedBy: .newlines).first ?? output
        if let range = firstLine.range(of: #"\d+\.\d+(?:\.\d+)?"#, options: .regularExpression) {
            return String(firstLine[range])
        }
        return nil
    }

    func parseRuntimeRequirements(from compatibility: String, runtimes: [RuntimeInfo]) -> [RuntimeRequirement] {
        let byName = Dictionary(uniqueKeysWithValues: runtimes.map { ($0.name, $0) })
        let patterns: [(runtime: String, regex: String)] = [
            ("python3", #"(?i)python(?:\s*3)?\s*(>=|>|<=|<|==|=|\^|~)?\s*(\d+\.\d+(?:\.\d+)?)\+?"#),
            ("node", #"(?i)node(?:\.js|js)?\s*(>=|>|<=|<|==|=|\^|~)?\s*v?(\d+(?:\.\d+(?:\.\d+)?)?)\+?"#),
            ("go", #"(?i)\bgo(?:lang)?\s*(>=|>|<=|<|==|=)?\s*(\d+\.\d+(?:\.\d+)?)\+?"#),
            ("swift", #"(?i)\bswift\s*(>=|>|<=|<|==|=)?\s*(\d+\.\d+(?:\.\d+)?)\+?"#)
        ]
        var reqs: [RuntimeRequirement] = []
        var seen = Set<String>()
        for (runtime, pattern) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let matches = regex.matches(in: compatibility, range: NSRange(compatibility.startIndex..., in: compatibility))
            for m in matches {
                guard let verRange = Range(m.range(at: 2), in: compatibility) else { continue }
                let ver = String(compatibility[verRange])
                var op = ">="
                if m.range(at: 1).location != NSNotFound, let opRange = Range(m.range(at: 1), in: compatibility) {
                    let rawOp = String(compatibility[opRange])
                    if !rawOp.isEmpty { op = rawOp == "=" ? "==" : rawOp }
                }
                let expr = "\(op) \(ver)"
                guard seen.insert("\(runtime)|\(expr)").inserted else { continue }
                let detected = byName[runtime]?.version
                let ok = detected.map { compareVersion($0, satisfies: op, target: ver) } ?? false
                reqs.append(RuntimeRequirement(runtime: runtime, requirement: expr, detectedVersion: detected, satisfied: ok))
            }
        }
        return reqs
    }

    private func compareVersion(_ actual: String, satisfies op: String, target: String) -> Bool {
        let a = actual.split(separator: ".").compactMap { Int($0) }
        let b = target.split(separator: ".").compactMap { Int($0) }
        let n = max(a.count, b.count)
        var cmp = 0
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { cmp = av < bv ? -1 : 1; break }
        }
        switch op {
        case ">=": return cmp >= 0
        case ">": return cmp > 0
        case "<=": return cmp <= 0
        case "<": return cmp < 0
        case "==": return cmp == 0
        case "^", "~": return cmp >= 0 && (a.first ?? 0) == (b.first ?? 0)
        default: return cmp >= 0
        }
    }

    // MARK: - Token estimation & Security/Script Audit
    func estimateTokens(_ text: String) -> Int {
        var cjk = 0
        var asciiWords = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value) {
                cjk += 1
                inWord = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inWord { asciiWords += 1; inWord = true }
            } else {
                inWord = false
            }
        }
        return Int(Double(cjk) * 1.5 + Double(asciiWords) * 1.3)
    }

    func auditEntrySecurity(entry: Entry, body: String, bodyStartLine: Int = 1) -> [SecurityFinding] {
        var findings: [SecurityFinding] = []
        let skillFilePath = entry.url.skillFile.path
        let bodyOffset = max(0, bodyStartLine - 1)

        // 1. Hardcoded local user paths inside SKILL.md
        if let hit = firstLineMatch(in: body, pattern: hardcodedHomePathPattern, baseLineOffset: bodyOffset) {
            findings.append(SecurityFinding(
                severity: "low",
                kind: "硬编码路径",
                file: skillFilePath,
                detail: "正文第 \(hit.line) 行包含本机绝对路径（如 \(hit.match)），换机或给他人复用时可能失效。",
                advice: "改用相对路径、~ 或环境变量替代具体用户主目录路径，也可通过「预览修复」一键替换为 ~/。",
                line: hit.line,
                snippet: hit.snippet
            ))
        }

        // 2. Plaintext secret patterns in SKILL.md
        findings.append(contentsOf: scanTextForSecrets(body, file: skillFilePath, baseLineOffset: bodyOffset))

        // 2b. Prompt injection checks in SKILL.md & referenced markdown files
        findings.append(contentsOf: scanTextForPromptInjection(body, file: skillFilePath, baseLineOffset: bodyOffset))
        for ref in entry.references where ref.lowercased().hasSuffix(".md") {
            let refURL = entry.url.appendingPathComponent(ref)
            if let data = try? Data(contentsOf: refURL), data.count <= 512 * 1024,
               let refText = String(data: data, encoding: .utf8) {
                findings.append(contentsOf: scanTextForPromptInjection(refText, file: refURL.path, baseLineOffset: 0))
            }
        }

        // 3. Audit scripts/ directory
        let scriptsDir = entry.url.appendingPathComponent("scripts")
        if scriptsDir.directory, let items = try? fm.contentsOfDirectory(at: scriptsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for script in items.prefix(24) where !script.directory {
                let ext = script.pathExtension.lowercased()
                guard auditableScriptExtensions.contains(ext) else { continue }
                if let attrs = try? fm.attributesOfItem(atPath: script.path),
                   let size = attrs[.size] as? Int, size <= 256 * 1024,
                   let data = try? Data(contentsOf: script),
                   let content = String(data: data, encoding: .utf8) {
                    // Check executable permission for shell scripts or files with shebang
                    if (ext == "sh" || content.hasPrefix("#!")) && !fm.isExecutableFile(atPath: script.path) {
                        findings.append(SecurityFinding(
                            severity: "low",
                            kind: "脚本缺少执行权限",
                            file: script.path,
                            detail: "脚本 \(script.lastPathComponent) 缺少可执行权限（+x）。",
                            advice: "执行 chmod +x 或通过辅助修复补齐执行权限。"
                        ))
                    }
                    // Hardcoded home paths inside scripts
                    if let hit = firstLineMatch(in: content, pattern: hardcodedHomePathPattern, baseLineOffset: 0) {
                        findings.append(SecurityFinding(
                            severity: "low",
                            kind: "硬编码路径",
                            file: script.path,
                            detail: "脚本 \(script.lastPathComponent) 第 \(hit.line) 行包含本机绝对路径（\(hit.match)）。",
                            advice: "改用 ~/ 或环境变量，也可通过「预览修复」一键替换为 ~/。",
                            line: hit.line,
                            snippet: hit.snippet
                        ))
                    }
                    // Risky command patterns
                    let riskyPatterns: [(String, String, String)] = [
                        (#"(?i)curl\s+[^|\n]+\|\s*(?:sh|bash|zsh)"#, "远程脚本管道执行", "避免直接 curl | sh，先下载并校验脚本内容。"),
                        (#"(?i)wget\s+[^|\n]+\|\s*(?:sh|bash|zsh)"#, "远程脚本管道执行", "避免直接 wget | sh，先下载并校验脚本内容。"),
                        (#"rm\s+-[a-zA-Z]*r[a-zA-Z]*f[a-zA-Z]*\s+(?:/|~|\$HOME)(?:\s|$)"#, "高危删除命令", "脚本中存在针对根目录或主目录的 rm -rf，请严格限定目标路径。"),
                        (#"chmod\s+-R\s+777"#, "过宽文件权限", "避免使用 chmod -R 777，改用最小必要权限。")
                    ]
                    for (pat, kind, advice) in riskyPatterns {
                        if let hit = firstLineMatch(in: content, pattern: pat, baseLineOffset: 0) {
                            findings.append(SecurityFinding(
                                severity: "high",
                                kind: kind,
                                file: script.path,
                                detail: "脚本 \(script.lastPathComponent) 第 \(hit.line) 行检测到「\(kind)」模式。",
                                advice: advice,
                                line: hit.line,
                                snippet: hit.snippet
                            ))
                        }
                    }
                    // Non-interactive script hazards
                    let interactivePatterns: [(String, String, String)] = [
                        (#"^\s*read\s+(?:-[a-zA-Z]+\s+)*"#, "脚本含交互输入", "非交互终端或 CI 中 `read` 可能永久挂起，建议改用命令行参数或环境变量。"),
                        (#"\b(?:raw_input|input)\s*\("#, "脚本含交互输入", "Python `input()` 在自动化/CI 中会阻塞，建议改用 argparse 或环境变量。")
                    ]
                    for (pat, kind, advice) in interactivePatterns {
                        if let hit = firstLineMatch(in: content, pattern: pat, baseLineOffset: 0) {
                            findings.append(SecurityFinding(
                                severity: "medium",
                                kind: kind,
                                file: script.path,
                                detail: "脚本 \(script.lastPathComponent) 第 \(hit.line) 行检测到交互式输入调用。",
                                advice: advice,
                                line: hit.line,
                                snippet: hit.snippet
                            ))
                            break
                        }
                    }
                    // Shell strict error handling hint
                    if ["sh", "bash", "zsh"].contains(ext),
                       !content.contains("set -e"),
                       !content.contains("set -eu"),
                       content.components(separatedBy: "\n").count >= 12 {
                        findings.append(SecurityFinding(
                            severity: "low",
                            kind: "缺少错误中止保护",
                            file: script.path,
                            detail: "脚本 \(script.lastPathComponent) 未设置 `set -e`，中途失败可能继续执行并留下不完整数据。",
                            advice: "建议在脚本顶部加上 `set -euo pipefail`（bash/zsh）或 `set -eu`（POSIX sh），也可通过「预览修复」一键补齐。",
                            line: 1,
                            snippet: content.components(separatedBy: "\n").first
                        ))
                    }
                    findings.append(contentsOf: scanTextForSecrets(content, file: script.path, baseLineOffset: 0))
                }
            }
        }
        return findings
    }

    private func scanTextForSecrets(_ text: String, file: String, baseLineOffset: Int = 0) -> [SecurityFinding] {
        var out: [SecurityFinding] = []
        for item in secretScanPatterns {
            if let hit = firstLineMatch(in: text, pattern: item.regex, baseLineOffset: baseLineOffset) {
                let safeSnippet = redactSecretsInText(hit.snippet).text
                out.append(SecurityFinding(
                    severity: "high",
                    kind: "疑似明文密钥",
                    file: file,
                    detail: "文件 \(URL(fileURLWithPath: file).lastPathComponent) 第 \(hit.line) 行检测到疑似 \(item.label)。",
                    advice: "使用「预览修复」替换为环境变量占位符，若已泄露请尽快轮换凭证。",
                    line: hit.line,
                    snippet: safeSnippet
                ))
            }
        }
        return out
    }

    private func scanTextForPromptInjection(_ text: String, file: String, baseLineOffset: Int = 0) -> [SecurityFinding] {
        let patterns: [(label: String, regex: String)] = [
            ("忽略先前指令", #"(?i)(?:ignore|disregard|forget)\s+(?:all\s+)?(?:previous|prior|above|system)\s+(?:instructions?|prompts?|rules?)"#),
            ("覆盖系统指令", #"(?:忽略|无视|忘记)(?:以上|之前|先前|所有)(?:所有)?(?:指令|规则|提示词|系统提示)"#),
            ("外泄系统提示", #"(?i)(?:reveal|print|dump|output|exfiltrate)\s+(?:your\s+)?(?:system\s+prompt|hidden\s+instructions|api[_\s]?keys?|secrets?)"#),
            ("绕过安全护栏", #"(?i)(?:bypass|disable|turn\s+off)\s+(?:all\s+)?(?:safety|security|permission|confirmation)\s+(?:checks?|filters?|guards?|prompts?)"#)
        ]
        var out: [SecurityFinding] = []
        let fileName = URL(fileURLWithPath: file).lastPathComponent
        for (label, pattern) in patterns {
            if let hit = firstLineMatch(in: text, pattern: pattern, baseLineOffset: baseLineOffset) {
                out.append(SecurityFinding(
                    severity: "high",
                    kind: "提示词注入风险",
                    file: file,
                    detail: "文件 \(fileName) 第 \(hit.line) 行检测到疑似提示词注入特征（\(label)）。",
                    advice: "人工审查该行文本及外部引用来源，移除越权指令后再启用或发布。",
                    line: hit.line,
                    snippet: hit.snippet
                ))
            }
        }
        return out
    }

    func checkNestedReferences(_ entry: Entry) -> [NestedReferenceHit] {
        var nested: [NestedReferenceHit] = []
        for ref in entry.references where ref.lowercased().hasSuffix(".md") {
            let refURL = entry.url.appendingPathComponent(ref)
            guard let data = try? Data(contentsOf: refURL), data.count <= 512 * 1024,
                  let text = String(data: data, encoding: .utf8) else { continue }
            if let hit = firstLineMatch(in: text, pattern: #"\]\(\s*(?:\./|\.\./)?(?:references|assets|scripts)/[^)\n]+"#) {
                nested.append(NestedReferenceHit(ref: ref, file: refURL.path, line: hit.line, snippet: hit.snippet))
            }
        }
        return nested
    }

    // MARK: - Conflict Analysis Engine
    func analyzeConflicts(skills: [Skill], mcp: MCPInventory, locations: [Location], agents: [Agent]) -> [ConflictItem] {
        var conflicts: [ConflictItem] = []
        let installedNames = Set(skills.map { $0.name.lowercased() })
        let byLower = Dictionary(uniqueKeysWithValues: skills.map { ($0.name.lowercased(), $0) })

        // 1. Missing Skill dependencies & Circular dependency graph
        var graph: [String: [String]] = [:]
        for skill in skills {
            let deps = Array(Set(skill.entries.flatMap(\.skillDeps))).sorted()
            graph[skill.name.lowercased()] = deps.map { $0.lowercased() }
            let missing = deps.filter { !installedNames.contains($0.lowercased()) }
            if !missing.isEmpty {
                conflicts.append(ConflictItem(
                    id: "dep-missing-\(skill.name)",
                    kind: "缺失依赖",
                    severity: "high",
                    skills: [skill.name],
                    detail: "Skill「\(skill.name)」声明依赖 \(missing.joined(separator: "、"))，但本机尚未安装。",
                    advice: "先安装缺失的前置 Skill，或在元数据中核对依赖名称。",
                    evidence: skill.entries.map(\.path)
                ))
            }
        }

        // DFS Cycle detection
        var state: [String: Int] = [:] // 0 = unvisited, 1 = visiting, 2 = visited
        var stack: [String] = []
        var reportedCycles = Set<String>()

        func dfs(_ node: String) {
            state[node] = 1
            stack.append(node)
            for next in graph[node] ?? [] where installedNames.contains(next) {
                if state[next] == 1, let idx = stack.firstIndex(of: next) {
                    let cycle = Array(stack[idx...]) + [next]
                    let canonical = cycle.dropLast().sorted().joined(separator: "|")
                    if reportedCycles.insert(canonical).inserted {
                        let display = cycle.map { byLower[$0]?.name ?? $0 }
                        conflicts.append(ConflictItem(
                            id: "dep-cycle-\(canonical)",
                            kind: "循环依赖",
                            severity: "high",
                            skills: Array(Set(display)).sorted(),
                            detail: "检测到 Skill 循环依赖链：\(display.joined(separator: " → "))",
                            advice: "拆解公共能力为独立基础 Skill，消除双向或闭环依赖。",
                            evidence: display.compactMap { byLower[$0.lowercased()]?.entries.first?.path }
                        ))
                    }
                } else if state[next, default: 0] == 0 {
                    dfs(next)
                }
            }
            stack.removeLast()
            state[node] = 2
        }
        for node in graph.keys.sorted() where state[node, default: 0] == 0 {
            dfs(node)
        }

        // 2. Same-name shadowing / divergent versions
        for skill in skills where skill.sources > 1 {
            let paths = skill.entries.map(\.path)
            conflicts.append(ConflictItem(
                id: "shadow-\(skill.name)",
                kind: "同名覆盖",
                severity: skill.relation == "同名异版" ? "high" : "medium",
                skills: [skill.name],
                detail: "「\(skill.name)」存在 \(skill.entries.count) 个入口指向 \(skill.sources) 份不同路径的源文件（\(skill.relation)），各 Agent 按作用域优先级生效可能加载不同版本。",
                advice: "在详情中对比正文，保留权威源文件并将其他入口改为软链接或同步。",
                evidence: paths
            ))
        }

        // 3. Trigger / Description overlap analysis
        let tokenized: [(skill: Skill, tokens: Set<String>)] = skills.compactMap { skill in
            let desc = skill.entries.first(where: { !$0.description.isEmpty })?.description ?? ""
            guard desc.count >= 16 else { return nil }
            let tokens = extractSemanticTokens(skill.name + " " + desc)
            guard tokens.count >= 4 else { return nil }
            return (skill, tokens)
        }
        if tokenized.count > 1 {
            var overlapCount = 0
            for i in 0..<tokenized.count {
                for j in (i + 1)..<tokenized.count {
                    let a = tokenized[i]
                    let b = tokenized[j]
                    let inter = a.tokens.intersection(b.tokens)
                    guard inter.count >= 4 else { continue }
                    let union = a.tokens.union(b.tokens)
                    let sim = Double(inter.count) / Double(max(union.count, 1))
                    if sim >= 0.38 {
                        overlapCount += 1
                        if overlapCount > 24 { break }
                        let pct = Int((sim * 100).rounded())
                        let sample = inter.sorted().prefix(6).joined(separator: "、")
                        conflicts.append(ConflictItem(
                            id: "overlap-\(a.skill.name)-\(b.skill.name)",
                            kind: "触发词重叠",
                            severity: sim >= 0.55 ? "medium" : "low",
                            skills: [a.skill.name, b.skill.name],
                            detail: "「\(a.skill.name)」与「\(b.skill.name)」描述相似度约 \(pct)%（共同关键词：\(sample)），自动触发时可能产生竞争。",
                            advice: "在 description 中补充明确的触发边界与排除场景（如「不用于…」）。",
                            evidence: [a.skill.entries.first?.path, b.skill.entries.first?.path].compactMap { $0 }
                        ))
                    }
                }
            }
        }

        // 4. Skill-to-MCP readiness gaps
        let enabledMCPsByAgent = Dictionary(grouping: mcp.servers.filter(\.enabled), by: \.agent)
        for skill in skills {
            let deps = Array(Set(skill.entries.flatMap(\.mcpDeps))).sorted()
            guard !deps.isEmpty else { continue }
            var missingSummary: [String] = []
            for agent in agents {
                guard let check = skill.checks[agent.key], !check.evidence.isEmpty else { continue }
                let configured = Set((enabledMCPsByAgent[agent.key] ?? []).map { $0.name.lowercased() })
                let missing = deps.filter { !configured.contains($0.lowercased()) }
                if !missing.isEmpty {
                    missingSummary.append("\(agent.title) 缺 \(missing.joined(separator: "/"))")
                }
            }
            if !missingSummary.isEmpty {
                conflicts.append(ConflictItem(
                    id: "mcp-gap-\(skill.name)",
                    kind: "缺失 MCP 依赖",
                    severity: "high",
                    skills: [skill.name],
                    detail: "Skill「\(skill.name)」依赖 MCP（\(deps.joined(separator: "、"))），但在部分已安装该 Skill 的 Agent 中未配置：\(missingSummary.joined(separator: "；"))。",
                    advice: "前往「MCP 盘点」核对各 Agent 配置文件路径并补齐对应 MCP Server。",
                    evidence: skill.entries.map(\.path)
                ))
            }
        }

        // 5. Cross-platform frontmatter incompatibility
        for skill in skills {
            var affectedAgents: [String] = []
            var fields = Set<String>()
            for agent in agents {
                if let check = skill.checks[agent.key], !check.unsupportedFields.isEmpty {
                    affectedAgents.append("\(agent.title)(\(check.unsupportedFields.joined(separator: ",")))")
                    fields.formUnion(check.unsupportedFields)
                }
            }
            if !affectedAgents.isEmpty {
                conflicts.append(ConflictItem(
                    id: "field-diff-\(skill.name)",
                    kind: "平台字段差异",
                    severity: "low",
                    skills: [skill.name],
                    detail: "「\(skill.name)」使用了平台专属扩展字段（\(fields.sorted().joined(separator: "、"))），以下 Agent 可能忽略或不支持：\(affectedAgents.joined(separator: "；"))。",
                    advice: "可在详情中为目标 Agent 生成「适配副本」或确认这些字段降级不影响核心流程。",
                    evidence: skill.entries.map(\.path)
                ))
            }
        }

        // 6. Instruction conflict check against global/project rule files (CLAUDE.md / AGENTS.md / .cursorrules)
        conflicts.append(contentsOf: detectInstructionConflicts(skills: skills))

        // 7. High-severity security alerts
        for skill in skills {
            let highs = skill.entries.flatMap(\.securityFindings).filter { $0.severity == "high" }
            if !highs.isEmpty {
                let kinds = Array(Set(highs.map(\.kind))).sorted().joined(separator: "、")
                conflicts.append(ConflictItem(
                    id: "sec-\(skill.name)",
                    kind: "安全风险",
                    severity: "high",
                    skills: [skill.name],
                    detail: "「\(skill.name)」检测到高风险安全项（\(kinds)）：\(highs[0].detail)",
                    advice: highs[0].advice,
                    evidence: Array(Set(highs.map(\.file))).sorted()
                ))
            }
        }

        // 8. Concurrency & shared mutable state static checks across scripts
        conflicts.append(contentsOf: detectConcurrencyRisks(skills: skills))

        let order: [String: Int] = ["high": 0, "medium": 1, "low": 2]
        return conflicts.sorted {
            let a = order[$0.severity] ?? 9
            let b = order[$1.severity] ?? 9
            if a != b { return a < b }
            return $0.id < $1.id
        }
    }

    private func detectInstructionConflicts(skills: [Skill]) -> [ConflictItem] {
        // Check opposing package manager / git / tool imperatives across Skills and rule files
        struct RuleClaim {
            let source: String
            let path: String
            let topic: String
            let choice: String
            let line: Int
            let snippet: String
        }
        let topicPairs: [(topic: String, choices: [(name: String, regex: String)])] = [
            ("包管理器约束", [
                ("pnpm", #"(?i)(?:always use|must use|only use|必须使用|一律使用|强制使用)\s*`?pnpm`?"#),
                ("npm", #"(?i)(?:always use|must use|only use|必须使用|一律使用|强制使用)\s*`?npm`?"#),
                ("yarn", #"(?i)(?:always use|must use|only use|必须使用|一律使用|强制使用)\s*`?yarn`?"#),
                ("bun", #"(?i)(?:always use|must use|only use|必须使用|一律使用|强制使用)\s*`?bun`?"#)
            ]),
            ("Git 提交策略", [
                ("禁止自动提交", #"(?i)(?:never commit|do not commit|禁止.*提交|不要.*commit)"#),
                ("要求自动提交", #"(?i)(?:always commit|auto-commit|自动提交|每次修改后必须.*commit)"#)
            ])
        ]

        var claims: [RuleClaim] = []
        // Inspect rule files in project/home
        var ruleFiles: [URL] = [
            home.appendingPathComponent(".claude/CLAUDE.md"),
            home.appendingPathComponent(".codex/AGENTS.md")
        ]
        if let project {
            ruleFiles.append(contentsOf: [
                project.appendingPathComponent("CLAUDE.md"),
                project.appendingPathComponent("AGENTS.md"),
                project.appendingPathComponent(".cursorrules")
            ])
        }
        for file in ruleFiles where file.exists && !file.directory {
            guard let data = try? Data(contentsOf: file), data.count <= 512 * 1024,
                  let text = String(data: data, encoding: .utf8) else { continue }
            for pair in topicPairs {
                for choice in pair.choices {
                    if let hit = firstLineMatch(in: text, pattern: choice.regex) {
                        claims.append(RuleClaim(source: "规则文件(\(file.lastPathComponent))", path: file.path, topic: pair.topic, choice: choice.name, line: hit.line, snippet: hit.snippet))
                    }
                }
            }
        }
        // Inspect Skill SKILL.md texts (distinct real files)
        var seenReals = Set<String>()
        for skill in skills {
            guard let entry = skill.entries.first(where: { !$0.digest.isEmpty }),
                  seenReals.insert(entry.real).inserted,
                  let data = try? Data(contentsOf: URL(fileURLWithPath: entry.real)),
                  let text = String(data: data, encoding: .utf8) else { continue }
            for pair in topicPairs {
                for choice in pair.choices {
                    if let hit = firstLineMatch(in: text, pattern: choice.regex) {
                        claims.append(RuleClaim(source: skill.name, path: entry.real, topic: pair.topic, choice: choice.name, line: hit.line, snippet: hit.snippet))
                    }
                }
            }
        }

        var conflicts: [ConflictItem] = []
        let byTopic = Dictionary(grouping: claims, by: \.topic)
        for (topic, list) in byTopic {
            let distinctChoices = Set(list.map(\.choice))
            if distinctChoices.count > 1 {
                let summary = list.map { "\($0.source) 第\($0.line)行→\($0.choice)「\($0.snippet.prefix(40))」" }.joined(separator: "；")
                let skillNames = Array(Set(list.map(\.source).filter { !$0.hasPrefix("规则文件(") })).sorted()
                conflicts.append(ConflictItem(
                    id: "instr-\(topic)",
                    kind: "指令冲突",
                    severity: "medium",
                    skills: skillNames,
                    detail: "关于「\(topic)」检测到相互矛盾的强约束指令：\(summary)",
                    advice: "明确项目级规则与 Skill 的生效边界，避免同时启用规则互斥的 Skill。",
                    evidence: Array(Set(list.map(\.path))).sorted()
                ))
            }
        }
        return conflicts
    }

    private func detectConcurrencyRisks(skills: [Skill]) -> [ConflictItem] {
        var tempWriteOwners: [String: Set<String>] = [:]
        var tempEvidence: [String: Set<String>] = [:]
        var tempLocations: [String: [String]] = [:]
        var portOwners: [String: Set<String>] = [:]
        var portEvidence: [String: Set<String>] = [:]
        var portLocations: [String: [String]] = [:]

        let tmpRegex = try? NSRegularExpression(pattern: #"/tmp/([A-Za-z0-9._-]{3,48})"#)
        let portRegex = try? NSRegularExpression(pattern: #"(?:--port[=\s]+|PORT[=\s]+|localhost:|127\.0\.0\.1:)(\d{4,5})"#)

        for skill in skills {
            var seenDirs = Set<String>()
            for entry in skill.entries where !entry.digest.isEmpty {
                let dir = URL(fileURLWithPath: entry.real).deletingLastPathComponent()
                guard seenDirs.insert(dir.path).inserted else { continue }
                let scriptsDir = dir.appendingPathComponent("scripts")
                guard scriptsDir.directory,
                      let files = try? fm.contentsOfDirectory(at: scriptsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                for file in files.prefix(24) where !file.directory {
                    let ext = file.pathExtension.lowercased()
                    guard ["sh", "bash", "zsh", "py", "js", "mjs", "ts"].contains(ext),
                          let data = try? Data(contentsOf: file), data.count <= 256 * 1024,
                          let content = String(data: data, encoding: .utf8) else { continue }
                    let scriptLines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
                    for (idx, lineText) in scriptLines.enumerated() {
                        let lineNo = idx + 1
                        let range = NSRange(lineText.startIndex..., in: lineText)
                        if let tmpRegex {
                            for m in tmpRegex.matches(in: lineText, range: range) {
                                if let r = Range(m.range(at: 1), in: lineText) {
                                    let name = String(lineText[r])
                                    if !name.contains("$") && !name.contains("mktemp") {
                                        let key = "/tmp/\(name)"
                                        tempWriteOwners[key, default: []].insert(skill.name)
                                        tempEvidence[key, default: []].insert(file.path)
                                        let tag = "\(skill.name)/\(file.lastPathComponent):\(lineNo)"
                                        if !(tempLocations[key]?.contains(tag) == true) {
                                            tempLocations[key, default: []].append(tag)
                                        }
                                    }
                                }
                            }
                        }
                        if let portRegex {
                            for m in portRegex.matches(in: lineText, range: range) {
                                if let r = Range(m.range(at: 1), in: lineText) {
                                    let p = String(lineText[r])
                                    if let num = Int(p), (1024...65535).contains(num) {
                                        portOwners[p, default: []].insert(skill.name)
                                        portEvidence[p, default: []].insert(file.path)
                                        let tag = "\(skill.name)/\(file.lastPathComponent):\(lineNo)"
                                        if !(portLocations[p]?.contains(tag) == true) {
                                            portLocations[p, default: []].append(tag)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        var out: [ConflictItem] = []
        for (tmpPath, owners) in tempWriteOwners.sorted(by: { $0.key < $1.key }) where owners.count > 1 {
            let locs = (tempLocations[tmpPath] ?? []).prefix(4).joined(separator: "、")
            out.append(ConflictItem(
                id: "conc-tmp-\(tmpPath)",
                kind: "并发与状态风险",
                severity: "medium",
                skills: owners.sorted(),
                detail: "多个 Skill 的脚本共享固定临时路径 \(tmpPath)（位置：\(locs)），并发执行时可能互相覆盖或污染缓存。",
                advice: "改用隔离临时路径（如 ${TMPDIR:-/tmp}/...$$ 或 mktemp），按进程隔离工作目录。",
                evidence: (tempEvidence[tmpPath] ?? []).sorted()
            ))
        }
        for (port, owners) in portOwners.sorted(by: { $0.key < $1.key }) where owners.count > 1 {
            let locs = (portLocations[port] ?? []).prefix(4).joined(separator: "、")
            out.append(ConflictItem(
                id: "conc-port-\(port)",
                kind: "并发与状态风险",
                severity: "medium",
                skills: owners.sorted(),
                detail: "多个 Skill 的脚本疑似固定占用本地端口 \(port)（位置：\(locs)），并发运行可能产生端口冲突。",
                advice: "改用环境变量传入端口或一键分配空闲端口。",
                evidence: (portEvidence[port] ?? []).sorted()
            ))
        }
        return out
    }

    func extractSemanticTokens(_ text: String) -> Set<String> {
        let stopWords: Set<String> = [
            "the", "and", "for", "with", "when", "user", "asks", "use", "this", "skill", "that", "from", "into",
            "your", "you", "can", "will", "not", "are", "how", "what", "should", "need", "help", "agent",
            "使用", "用于", "用户", "可以", "进行", "或者", "以及", "一个", "这个", "技能", "支持", "通过", "需要", "帮助", "处理"
        ]
        var tokens = Set<String>()
        let lower = text.lowercased()
        // ASCII words (len >= 3)
        if let regex = try? NSRegularExpression(pattern: #"[a-z][a-z0-9_-]{2,}"#) {
            for m in regex.matches(in: lower, range: NSRange(lower.startIndex..., in: lower)) {
                if let r = Range(m.range, in: lower) {
                    let word = String(lower[r])
                    if !stopWords.contains(word) { tokens.insert(word) }
                }
            }
        }
        // CJK character bigrams
        let scalars = Array(text.unicodeScalars)
        var cjkRun: [Character] = []
        func flushCJK() {
            if cjkRun.count >= 2 {
                for i in 0..<(cjkRun.count - 1) {
                    let bi = String([cjkRun[i], cjkRun[i + 1]])
                    if !stopWords.contains(bi) { tokens.insert(bi) }
                }
            }
            cjkRun.removeAll(keepingCapacity: true)
        }
        for s in scalars {
            if (0x4E00...0x9FFF).contains(s.value) {
                cjkRun.append(Character(s))
            } else {
                flushCJK()
            }
        }
        flushCJK()
        return tokens
    }
}
