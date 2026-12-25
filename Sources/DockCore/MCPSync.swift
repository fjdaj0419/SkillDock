import Foundation
import Yams
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct MCPSnippet: Codable, Equatable {
    public let serverName: String
    public let sourceAgent: String
    public let targetAgent: String
    public let targetAgentTitle: String
    public let targetPath: String
    public let targetFormat: String
    public let snippet: String
    public let redactedSecrets: [String]
    public let note: String
}

private struct RawSyncCandidate {
    var name: String
    var transport: String
    var command: String?
    var args: [String]
    var url: String?
    var env: [String: String]
    var headers: [String: String]
    var enabled: Bool
}

extension Dock {
    private var mcpSyncDir: URL { store.appendingPathComponent("MCPSync") }
    private func mcpSyncRecordDir(_ id: String) -> URL { mcpSyncDir.appendingPathComponent(id) }

    public func mcpSyncHistory() -> [MCPSyncRecord] {
        guard mcpSyncDir.exists else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let names = try? fm.contentsOfDirectory(atPath: mcpSyncDir.path) else { return [] }
        return names.compactMap { id -> MCPSyncRecord? in
            guard UUID(uuidString: id) != nil else { return nil }
            let file = mcpSyncRecordDir(id).appendingPathComponent("record.json")
            guard let data = try? Data(contentsOf: file) else { return nil }
            return try? decoder.decode(MCPSyncRecord.self, from: data)
        }
        .filter { $0.project == nil || $0.project == project?.path }
        .sorted { $0.date > $1.date }
    }

    private func fetchMCPSyncRecord(_ id: String) throws -> MCPSyncRecord {
        guard UUID(uuidString: id) != nil else { throw DockError("MCP 同步记录编号无效。") }
        let file = mcpSyncRecordDir(id).appendingPathComponent("record.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let rec = try decoder.decode(MCPSyncRecord.self, from: Data(contentsOf: file))
        guard rec.id == id else { throw DockError("MCP 同步记录与编号不匹配。") }
        return rec
    }

    private func saveMCPSyncRecord(_ rec: MCPSyncRecord) throws {
        try fm.createDirectory(at: mcpSyncRecordDir(rec.id), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(rec).write(to: mcpSyncRecordDir(rec.id).appendingPathComponent("record.json"), options: .atomic)
    }

    // MARK: - Target path & format resolution
    private func resolveMCPConfigTarget(agent: Agent, scope: String) throws -> (url: URL, format: String) {
        if scope == "project" {
            guard let project else { throw DockError("请先选择项目目录，再操作项目级 MCP 配置。") }
            let rel = agent.capabilities.projectMCPPaths.first ?? ".mcp.json"
            let url = project.appendingPathComponent(rel).entryURL
            let fmt = inferSyncFormat(url.path, fallback: agent.capabilities.mcpFormat)
            return (url, fmt)
        }
        let candidates = agent.capabilities.mcpConfigPaths
        guard !candidates.isEmpty else {
            throw DockError("\(agent.title) 未定义 MCP 配置文件路径。")
        }
        if let existing = candidates.map({ expandAgentPath($0) }).first(where: { $0.exists && !$0.directory }) {
            return (existing, inferSyncFormat(existing.path, fallback: agent.capabilities.mcpFormat))
        }
        let first = expandAgentPath(candidates[0])
        return (first, inferSyncFormat(first.path, fallback: agent.capabilities.mcpFormat))
    }

    private func inferSyncFormat(_ path: String, fallback: String) -> String {
        let lower = path.lowercased()
        if lower.hasSuffix(".toml") { return "toml" }
        if lower.hasSuffix(".yaml") || lower.hasSuffix(".yml") { return "yaml" }
        if lower.hasSuffix(".json") || lower.hasSuffix(".jsonc") { return "json" }
        return fallback
    }

    // MARK: - Extract raw server & sanitize all plaintext secrets
    private func loadSourceMCPServer(serverName: String, agent: Agent, scope: String) throws -> (raw: RawSyncCandidate, sourcePath: String, sourceFormat: String) {
        let mcp = scanMCP(agents: [agent])
        let matched = mcp.servers.first {
            $0.name.lowercased() == serverName.lowercased() && $0.scope == scope
        } ?? mcp.servers.first {
            $0.name.lowercased() == serverName.lowercased()
        }
        guard let matched else {
            throw DockError("在 \(agent.title) 中未找到名为「\(serverName)」的 MCP 服务。")
        }
        let url = URL(fileURLWithPath: matched.configPath)
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        let parsed: RawSyncCandidate?
        switch matched.format {
        case "toml":
            parsed = extractTOMLServer(text, targetName: matched.name)
        case "yaml":
            parsed = try extractYAMLServer(text, targetName: matched.name)
        default:
            parsed = try extractJSONServer(data, text: text, targetName: matched.name, agentKey: agent.key)
        }
        guard let raw = parsed else {
            throw DockError("未能从 \(matched.configPath) 提取「\(matched.name)」的原始配置。")
        }
        return (raw, matched.configPath, matched.format)
    }

    private func sanitizeEnvVarName(_ raw: String) -> String {
        let up = raw.uppercased()
            .replacingOccurrences(of: #"[^A-Z0-9]+"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return up.isEmpty ? "MCP_SECRET" : up
    }

    private func redactToCanonical(_ raw: RawSyncCandidate) -> (canonical: CanonicalMCPServer, redacted: [String]) {
        var env = raw.env
        var headers = raw.headers
        var args = raw.args
        var url = raw.url
        var redacted: [String] = []

        for (k, v) in raw.env where isLikelyPlaintextSecret(key: k, value: v) {
            let envVar = sanitizeEnvVarName(k)
            env[k] = "${\(envVar)}"
            redacted.append("env:\(k) → ${\(envVar)}")
        }
        for (k, v) in raw.headers where isLikelyPlaintextSecret(key: k, value: v) {
            let envVar = sanitizeEnvVarName(k)
            if v.lowercased().hasPrefix("bearer ") {
                headers[k] = "Bearer ${\(envVar)}"
            } else {
                headers[k] = "${\(envVar)}"
            }
            redacted.append("header:\(k) → ${\(envVar)}")
        }
        args = raw.args.map { arg in
            if let eq = arg.firstIndex(of: "=") {
                let k = String(arg[..<eq])
                let v = String(arg[arg.index(after: eq)...])
                let cleanK = k.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                if isLikelyPlaintextSecret(key: cleanK, value: v) {
                    let envVar = sanitizeEnvVarName(cleanK)
                    redacted.append("arg:\(cleanK) → ${\(envVar)}")
                    return "\(k)=${\(envVar)}"
                }
            }
            return arg
        }
        if let urlStr = raw.url, var comps = URLComponents(string: urlStr) {
            var changed = false
            if comps.password != nil {
                comps.password = "${MCP_PASSWORD}"
                redacted.append("url:password → ${MCP_PASSWORD}")
                changed = true
            }
            if let items = comps.queryItems, !items.isEmpty {
                comps.queryItems = items.map { item in
                    if let val = item.value, isLikelyPlaintextSecret(key: item.name, value: val) {
                        let envVar = sanitizeEnvVarName(item.name)
                        redacted.append("url:\(item.name) → ${\(envVar)}")
                        changed = true
                        return URLQueryItem(name: item.name, value: "${\(envVar)}")
                    }
                    return item
                }
            }
            if changed, let updated = comps.string { url = updated }
        }
        let canonical = CanonicalMCPServer(
            name: raw.name,
            transport: raw.transport,
            command: raw.command,
            args: args,
            url: url,
            env: env,
            headers: headers,
            enabled: raw.enabled
        )
        return (canonical, redacted.sorted())
    }

    // MARK: - Public: Ready-to-Paste Snippet Generator (for missing MCPs or manual paste)
    public func mcpSnippet(serverName: String, sourceAgent fromKey: String? = nil, targetAgent toKey: String, scope: String = "user") throws -> MCPSnippet {
        let catalog = allAgents
        guard let toAgent = catalog.first(where: { $0.key == toKey }) else {
            throw DockError("未找到目标 Agent：\(toKey)")
        }
        let (targetURL, targetFormat) = try resolveMCPConfigTarget(agent: toAgent, scope: scope)

        let canonical: CanonicalMCPServer
        let redacted: [String]
        let effectiveSource: String
        let note: String

        if let fromKey, !fromKey.isEmpty, let srcAgent = catalog.first(where: { $0.key == fromKey }) {
            let loaded = try loadSourceMCPServer(serverName: serverName, agent: srcAgent, scope: scope)
            let pair = redactToCanonical(loaded.raw)
            canonical = pair.canonical
            redacted = pair.redacted
            effectiveSource = srcAgent.key
            note = redacted.isEmpty
                ? "已从 \(srcAgent.title) 转换为 \(toAgent.title) 的 \(targetFormat.uppercased()) 配置片段。"
                : "已自动将 \(redacted.count) 处疑似明文密钥脱敏为环境变量引用。"
        } else {
            let mcp = scanMCP(agents: activeAgents)
            if let existing = mcp.servers.first(where: { $0.name.lowercased() == serverName.lowercased() }),
               let srcAgent = catalog.first(where: { $0.key == existing.agent }) {
                let loaded = try loadSourceMCPServer(serverName: existing.name, agent: srcAgent, scope: existing.scope)
                let pair = redactToCanonical(loaded.raw)
                canonical = pair.canonical
                redacted = pair.redacted
                effectiveSource = srcAgent.key
                note = "已复用本机 \(srcAgent.title) 的「\(existing.name)」配置并转换为 \(toAgent.title) 格式（已脱敏）。"
            } else {
                canonical = CanonicalMCPServer(
                    name: serverName,
                    transport: "stdio",
                    command: "npx",
                    args: ["-y", "@modelcontextprotocol/server-\(serverName)"],
                    url: nil,
                    env: [:],
                    headers: [:],
                    enabled: true
                )
                redacted = []
                effectiveSource = "template"
                note = "本机尚未发现「\(serverName)」配置，已按 \(toAgent.title) 规范生成标准 \(targetFormat.uppercased()) 模板，请按需填入命令或环境变量。"
            }
        }

        let snippet = renderCanonicalSnippet(canonical, agent: toAgent, targetPath: targetURL.path, format: targetFormat)
        return MCPSnippet(
            serverName: canonical.name,
            sourceAgent: effectiveSource,
            targetAgent: toAgent.key,
            targetAgentTitle: toAgent.title,
            targetPath: targetURL.path,
            targetFormat: targetFormat,
            snippet: snippet,
            redactedSecrets: redacted,
            note: note
        )
    }

    // MARK: - Free Local Port Allocation & MCP Port Reassignment

    public func findFreeLocalPort(startingFrom preferred: Int = 18080, avoiding used: Set<Int> = []) -> Int {
        func isPortAvailable(_ port: Int) -> Bool {
            var hints = addrinfo()
            hints.ai_family = AF_INET
            #if canImport(Glibc)
            hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
            #else
            hints.ai_socktype = SOCK_STREAM
            #endif
            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo("127.0.0.1", String(port), &hints, &res) == 0, let first = res else {
                return false
            }
            defer { freeaddrinfo(res) }
            let sock = socket(first.pointee.ai_family, first.pointee.ai_socktype, first.pointee.ai_protocol)
            guard sock >= 0 else { return false }
            defer { close(sock) }
            return bind(sock, first.pointee.ai_addr, first.pointee.ai_addrlen) == 0
        }

        let start = max(1025, min(60000, preferred))
        for p in start..<(start + 200) where !used.contains(p) {
            if isPortAvailable(p) { return p }
        }
        return max(1025, start + 201)
    }

    private func rewritePort(in raw: inout RawSyncCandidate, to newPort: Int) -> Bool {
        var changed = false
        if let urlStr = raw.url, var comps = URLComponents(string: urlStr), comps.port != nil {
            comps.port = newPort
            if let updated = comps.string {
                raw.url = updated
                changed = true
            }
        }
        var args = raw.args
        for idx in args.indices {
            if (args[idx] == "--port" || args[idx] == "-p"), idx + 1 < args.count, Int(args[idx + 1]) != nil {
                args[idx + 1] = String(newPort)
                changed = true
            } else if args[idx].hasPrefix("--port="), Int(args[idx].dropFirst(7)) != nil {
                args[idx] = "--port=\(newPort)"
                changed = true
            }
        }
        raw.args = args
        for (k, v) in raw.env where k.uppercased() == "PORT" || k.uppercased().hasSuffix("_PORT") {
            if Int(v.trimmingCharacters(in: .whitespaces)) != nil {
                raw.env[k] = String(newPort)
                changed = true
            }
        }
        return changed
    }

    public func previewMCPPortReassign(serverName: String, agentKey: String, scope: String = "user", newPort: Int? = nil) throws -> MCPSyncPlan {
        let currentMCP = scanMCP(agents: activeAgents)
        let usedPorts = Set(currentMCP.servers.compactMap(\.port))
        let currentPort = currentMCP.servers.first(where: {
            $0.name.lowercased() == serverName.lowercased() && $0.agent == agentKey
        })?.port ?? 18080
        let chosenPort = newPort ?? findFreeLocalPort(startingFrom: currentPort + 1, avoiding: usedPorts)
        let req = MCPSyncRequest(
            serverName: serverName,
            sourceAgent: agentKey,
            sourceScope: scope,
            targetAgents: [agentKey],
            targetScope: scope,
            overwrite: true,
            overridePort: chosenPort
        )
        return try previewMCPSync(req, allowSameTargetSanitize: true)
    }

    // MARK: - Public: In-Place Secret Sanitization Preview
    public func previewMCPSanitize(serverName: String, agentKey: String, scope: String = "user") throws -> MCPSyncPlan {
        let req = MCPSyncRequest(
            serverName: serverName,
            sourceAgent: agentKey,
            sourceScope: scope,
            targetAgents: [agentKey],
            targetScope: scope,
            overwrite: true
        )
        return try previewMCPSync(req, allowSameTargetSanitize: true)
    }

    // MARK: - Public: Preview Cross-Format Redacted MCP Sync
    public func previewMCPSync(_ request: MCPSyncRequest, allowSameTargetSanitize: Bool = false) throws -> MCPSyncPlan {
        let catalog = allAgents
        guard let sourceAgent = catalog.first(where: { $0.key == request.sourceAgent }) else {
            throw DockError("未找到来源 Agent：\(request.sourceAgent)")
        }
        guard !request.targetAgents.isEmpty else {
            throw DockError("请至少选择一个目标 Agent。")
        }

        var loaded = try loadSourceMCPServer(serverName: request.serverName, agent: sourceAgent, scope: request.sourceScope)
        var portRewritten = false
        if let newPort = request.overridePort {
            portRewritten = rewritePort(in: &loaded.raw, to: newPort)
            guard portRewritten else {
                throw DockError("未能定位「\(request.serverName)」中的可修改端口字段，请手动编辑配置文件。")
            }
        }
        let (canonical, redacted) = redactToCanonical(loaded.raw)

        if allowSameTargetSanitize && redacted.isEmpty && !portRewritten {
            throw DockError("\(sourceAgent.title) 的「\(canonical.name)」未检测到明文密钥，无需脱敏。")
        }

        var targets: [MCPSyncTargetPlan] = []
        var globalWarnings: [String] = []
        if let newPort = request.overridePort, portRewritten {
            globalWarnings.append("已为 \(sourceAgent.title) 的「\(canonical.name)」重新分配空闲端口：\(newPort)（写入前自动备份，可随时回滚）。")
        }
        if !redacted.isEmpty {
            globalWarnings.append("检测到 \(redacted.count) 处疑似明文密钥，已强制替换为环境变量占位符（\(redacted.joined(separator: "、"))），明文不会写入任何目标配置。")
        }

        var seenTargets = Set<String>()
        for targetKey in request.targetAgents {
            guard seenTargets.insert(targetKey).inserted else { continue }
            if targetKey == request.sourceAgent && request.targetScope == request.sourceScope && !allowSameTargetSanitize {
                continue
            }
            guard let targetAgent = catalog.first(where: { $0.key == targetKey }) else {
                throw DockError("未找到目标 Agent：\(targetKey)")
            }
            let (targetURL, targetFormat): (URL, String)
            if allowSameTargetSanitize && targetKey == request.sourceAgent {
                targetURL = URL(fileURLWithPath: loaded.sourcePath)
                targetFormat = loaded.sourceFormat
            } else {
                (targetURL, targetFormat) = try resolveMCPConfigTarget(agent: targetAgent, scope: request.targetScope)
            }

            let existed = targetURL.exists && !targetURL.directory
            let existingData: Data? = existed ? try Data(contentsOf: targetURL) : nil
            let prevHash = existingData.map(hash) ?? "absent"

            // If overwrite is false, check whether server already exists in target
            if !request.overwrite && existed {
                let targetInv = scanMCP(agents: [targetAgent])
                if targetInv.servers.contains(where: { $0.name.lowercased() == canonical.name.lowercased() && $0.configPath == targetURL.path }) {
                    throw DockError("\(targetAgent.title) 中已存在同名 MCP「\(canonical.name)」，且未开启允许覆盖。")
                }
            }

            let nextData = try mergeCanonicalIntoConfig(
                existingData: existingData,
                canonical: canonical,
                agent: targetAgent,
                targetPath: targetURL.path,
                format: targetFormat
            )
            let nextHash = hash(nextData)
            let snippet = renderCanonicalSnippet(canonical, agent: targetAgent, targetPath: targetURL.path, format: targetFormat)
            let compatible = targetAgent.capabilities.mcpTransports.contains(canonical.transport)

            var tWarnings: [String] = []
            if !compatible {
                tWarnings.append("\(targetAgent.title) 可能不原生支持 \(canonical.transport) 传输协议，同步后请核对连接。")
            }
            if prevHash == nextHash {
                tWarnings.append("目标配置已包含完全一致的脱敏条目。")
            }

            let preservedNote: String
            if existed {
                preservedNote = targetFormat == "toml"
                    ? "精准替换 [mcp_servers.\(canonical.name)] 段落，完整保留原文件其余配置与注释。"
                    : "仅更新目标 \(targetFormat.uppercased()) 中的「\(canonical.name)」项，保留原文件其他键与其他 MCP。"
            } else {
                preservedNote = "目标配置文件尚不存在，将新建标准 \(targetFormat.uppercased()) 文件。"
            }

            targets.append(MCPSyncTargetPlan(
                targetAgent: targetAgent.key,
                targetAgentTitle: targetAgent.title,
                targetPath: targetURL.path,
                targetFormat: targetFormat,
                existedBefore: existed,
                previousHash: prevHash,
                nextHash: nextHash,
                transportCompatible: compatible,
                redactedSecrets: redacted,
                warnings: tWarnings,
                renderedSnippet: snippet,
                preservedKeysNote: preservedNote,
                hotReloadHint: targetAgent.capabilities.hotReload
            ))
        }

        guard !targets.isEmpty else {
            throw DockError("没有可写入的目标 Agent（请至少选择一个不同于来源的目标 Agent）。")
        }

        return MCPSyncPlan(
            request: request,
            canonical: canonical,
            targets: targets,
            redactedSecrets: redacted,
            warnings: globalWarnings
        )
    }

    // MARK: - Public: Apply MCP Sync (Per-Agent Snapshot, Atomic Write & Zero-Secret Verify)
    public func applyMCPSync(_ plan: MCPSyncPlan) throws -> [MCPSyncRecord] {
        try fm.createDirectory(at: mcpSyncDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let fd = open(store.appendingPathComponent("mcpsync.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd != -1 else { throw DockError("无法获取 MCP 同步锁。") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw DockError("另一项 MCP 同步正在进行，请稍后重试。") }

        let allowSame = plan.targets.count == 1 && plan.targets[0].targetAgent == plan.request.sourceAgent && plan.request.targetScope == plan.request.sourceScope
        let fresh = try previewMCPSync(plan.request, allowSameTargetSanitize: allowSame)
        guard fresh == plan else {
            throw DockError("源或目标 MCP 配置文件已变化，请重新预览后再执行。")
        }

        let catalog = allAgents
        var records: [MCPSyncRecord] = []

        for target in plan.targets {
            let recordId = UUID().uuidString
            let targetURL = URL(fileURLWithPath: target.targetPath)
            let backupURL = mcpSyncRecordDir(recordId).appendingPathComponent("before")
            try fm.createDirectory(at: mcpSyncRecordDir(recordId), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])

            var rec = MCPSyncRecord(
                id: recordId,
                date: Date(),
                project: plan.request.targetScope == "project" ? project?.path : nil,
                serverName: plan.canonical.name,
                sourceAgent: plan.request.sourceAgent,
                targetAgent: target.targetAgent,
                targetAgentTitle: target.targetAgentTitle,
                targetPath: target.targetPath,
                targetFormat: target.targetFormat,
                existedBefore: target.existedBefore,
                beforeHash: target.previousHash,
                afterHash: target.nextHash,
                redactedSecrets: target.redactedSecrets,
                state: "applied",
                message: ""
            )

            do {
                guard let targetAgent = catalog.first(where: { $0.key == target.targetAgent }) else {
                    throw DockError("未找到目标 Agent。")
                }
                let existingData: Data? = (targetURL.exists && !targetURL.directory) ? try Data(contentsOf: targetURL) : nil
                let currentHash = existingData.map(hash) ?? "absent"
                guard currentHash == target.previousHash else {
                    throw DockError("写入前目标配置文件发生变动。")
                }
                if let existingData {
                    try existingData.write(to: backupURL, options: .atomic)
                }

                let nextData = try mergeCanonicalIntoConfig(
                    existingData: existingData,
                    canonical: plan.canonical,
                    agent: targetAgent,
                    targetPath: target.targetPath,
                    format: target.targetFormat
                )
                guard hash(nextData) == target.nextHash else {
                    throw DockError("生成配置哈希与预览不一致。")
                }

                try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try nextData.write(to: targetURL, options: .atomic)

                // Post-write verification: hash match + re-parse + zero plaintext secret check
                let writtenData = try Data(contentsOf: targetURL)
                guard hash(writtenData) == target.nextHash else {
                    throw DockError("写入后文件校验失败。")
                }
                let recheck = scanMCP(agents: [targetAgent])
                if let writtenServer = recheck.servers.first(where: { $0.name.lowercased() == plan.canonical.name.lowercased() && $0.configPath == targetURL.path }),
                   !writtenServer.plaintextSecrets.isEmpty {
                    // Rollback immediately on secret leak
                    if let existingData { try existingData.write(to: targetURL, options: .atomic) }
                    else { try? fm.removeItem(at: targetURL) }
                    throw DockError("安全复检检测到疑似明文密钥，已自动回滚本次写入。")
                }

                rec.state = "applied"
                rec.message = allowSame
                    ? "已完成原地脱敏并复检通过，可随时回滚"
                    : "已脱敏同步并复检通过（\(target.hotReloadHint)）"
                try saveMCPSyncRecord(rec)
                recordAudit(action: allowSame ? "mcp.sanitize" : "mcp.sync",
                            target: "\(plan.canonical.name)@\(target.targetAgent)",
                            outcome: "ok",
                            detail: "\(target.targetPath) · 脱敏 \(target.redactedSecrets.count) 处",
                            beforeRevision: target.previousHash,
                            afterRevision: target.nextHash)
                records.append(rec)
            } catch {
                rec.state = "failed"
                rec.message = error.localizedDescription
                try? saveMCPSyncRecord(rec)
                recordAudit(action: allowSame ? "mcp.sanitize" : "mcp.sync",
                            target: "\(plan.canonical.name)@\(target.targetAgent)",
                            outcome: "failed",
                            detail: error.localizedDescription)
                records.append(rec)
            }
        }
        return records
    }

    // MARK: - Public: Independent Per-Agent Rollback
    public func rollbackMCPSync(recordId: String) throws -> MCPSyncRecord {
        try fm.createDirectory(at: mcpSyncDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let fd = open(store.appendingPathComponent("mcpsync.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd != -1 else { throw DockError("无法获取 MCP 同步锁。") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw DockError("另一项 MCP 同步正在进行，请稍后重试。") }

        var rec = try fetchMCPSyncRecord(recordId)
        guard rec.state == "applied" else {
            throw DockError("该同步记录状态为「\(rec.state)」，无法重复回滚。")
        }

        let targetURL = URL(fileURLWithPath: rec.targetPath)
        let currentHash: String = (targetURL.exists && !targetURL.directory)
            ? hash(try Data(contentsOf: targetURL))
            : "absent"
        guard currentHash == rec.afterHash else {
            throw DockError("同步后 \(rec.targetPath) 已被手动修改，为保护新内容已停止自动回滚。")
        }

        if rec.existedBefore {
            let backupURL = mcpSyncRecordDir(rec.id).appendingPathComponent("before")
            guard backupURL.exists else { throw DockError("原配置文件快照缺失，无法回滚。") }
            let backupData = try Data(contentsOf: backupURL)
            guard hash(backupData) == rec.beforeHash else { throw DockError("快照哈希校验失败。") }
            try backupData.write(to: targetURL, options: .atomic)
        } else {
            if targetURL.exists {
                try fm.removeItem(at: targetURL)
            }
        }

        rec.state = "restored"
        rec.restored = Date()
        rec.message = rec.existedBefore
            ? "已将 \(rec.targetAgentTitle) 配置恢复为同步前快照"
            : "已移除本次新建的 \(rec.targetAgentTitle) 配置文件"
        try saveMCPSyncRecord(rec)
        recordAudit(action: "mcp.rollback", target: "\(rec.serverName)@\(rec.targetAgent)", outcome: "ok",
                    detail: rec.message, beforeRevision: rec.afterHash, afterRevision: rec.beforeHash)
        return rec
    }

    // MARK: - Format Renderers & Non-Destructive Mergers
    private func jsonContainerKey(agentKey: String, targetPath: String) -> String {
        if agentKey == "opencode" { return "mcp" }
        if targetPath.hasSuffix("/.vscode/mcp.json") { return "servers" }
        return "mcpServers"
    }

    private func buildJSONEntry(_ c: CanonicalMCPServer, agentKey: String) -> [String: Any] {
        if agentKey == "opencode" {
            var dict: [String: Any] = ["enabled": c.enabled]
            if c.transport == "stdio", let cmd = c.command {
                dict["type"] = "local"
                dict["command"] = [cmd] + c.args
                if !c.env.isEmpty { dict["environment"] = c.env }
            } else if let url = c.url {
                dict["type"] = "remote"
                dict["url"] = url
                if !c.headers.isEmpty { dict["headers"] = c.headers }
            }
            return dict
        }
        var dict: [String: Any] = [:]
        if c.transport == "stdio", let cmd = c.command {
            dict["type"] = "stdio"
            dict["command"] = cmd
            if !c.args.isEmpty { dict["args"] = c.args }
            if !c.env.isEmpty { dict["env"] = c.env }
        } else if let url = c.url {
            dict["type"] = c.transport == "sse" ? "sse" : "http"
            dict["url"] = url
            if !c.headers.isEmpty { dict["headers"] = c.headers }
        }
        if !c.enabled { dict["disabled"] = true }
        return dict
    }

    private func buildYAMLEntry(_ c: CanonicalMCPServer, agentKey: String) -> [String: Any] {
        var dict: [String: Any] = ["enabled": c.enabled]
        if agentKey == "goose" {
            if c.transport == "stdio", let cmd = c.command {
                dict["type"] = "stdio"
                dict["cmd"] = cmd
                if !c.args.isEmpty { dict["args"] = c.args }
                if !c.env.isEmpty { dict["envs"] = c.env }
            } else if let url = c.url {
                dict["type"] = c.transport == "sse" ? "sse" : "streamable_http"
                dict["uri"] = url
            }
            return dict
        }
        if c.transport == "stdio", let cmd = c.command {
            dict["type"] = "stdio"
            dict["command"] = cmd
            if !c.args.isEmpty { dict["args"] = c.args }
            if !c.env.isEmpty { dict["env"] = c.env }
        } else if let url = c.url {
            dict["type"] = c.transport
            dict["url"] = url
            if !c.headers.isEmpty { dict["headers"] = c.headers }
        }
        return dict
    }

    private func tomlSegment(_ name: String) -> String {
        if name.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil { return name }
        let esc = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(esc)\""
    }

    private func tomlQuoted(_ val: String) -> String {
        let esc = val.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(esc)\""
    }

    private func renderTOMLBlock(_ c: CanonicalMCPServer) -> String {
        let seg = tomlSegment(c.name)
        var lines = ["[mcp_servers.\(seg)]"]
        if c.transport == "stdio", let cmd = c.command {
            lines.append("command = \(tomlQuoted(cmd))")
            if !c.args.isEmpty {
                lines.append("args = [\(c.args.map(tomlQuoted).joined(separator: ", "))]")
            }
        } else if let url = c.url {
            lines.append("url = \(tomlQuoted(url))")
        }
        if !c.enabled { lines.append("enabled = false") }
        if !c.env.isEmpty {
            lines.append("")
            lines.append("[mcp_servers.\(seg).env]")
            for k in c.env.keys.sorted() {
                lines.append("\(tomlSegment(k)) = \(tomlQuoted(c.env[k] ?? ""))")
            }
        }
        if !c.headers.isEmpty {
            lines.append("")
            lines.append("[mcp_servers.\(seg).http_headers]")
            for k in c.headers.keys.sorted() {
                lines.append("\(tomlSegment(k)) = \(tomlQuoted(c.headers[k] ?? ""))")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func renderCanonicalSnippet(_ c: CanonicalMCPServer, agent: Agent, targetPath: String, format: String) -> String {
        switch format {
        case "toml":
            return renderTOMLBlock(c)
        case "yaml":
            let container = agent.key == "goose" ? "extensions" : "mcpServers"
            return (try? Yams.dump(object: [container: [c.name: buildYAMLEntry(c, agentKey: agent.key)]], sortKeys: true))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        default:
            let container = jsonContainerKey(agentKey: agent.key, targetPath: targetPath)
            let obj: [String: Any] = [container: [c.name: buildJSONEntry(c, agentKey: agent.key)]]
            if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
                return String(decoding: data, as: UTF8.self)
            }
            return "{}"
        }
    }

    private func mergeCanonicalIntoConfig(existingData: Data?, canonical: CanonicalMCPServer, agent: Agent, targetPath: String, format: String) throws -> Data {
        switch format {
        case "toml":
            let text = existingData.map { String(decoding: $0, as: UTF8.self) } ?? ""
            return Data(mergeTOMLPreservingComments(existing: text, canonical: canonical).utf8)
        case "yaml":
            var root: [String: Any] = [:]
            if let existingData, !existingData.isEmpty {
                let text = String(decoding: existingData, as: UTF8.self)
                if let loaded = try Yams.load(yaml: text) as? [String: Any] { root = loaded }
            }
            let container = agent.key == "goose" ? "extensions" : "mcpServers"
            var section = (root[container] as? [String: Any]) ?? [:]
            section[canonical.name] = buildYAMLEntry(canonical, agentKey: agent.key)
            root[container] = section
            return Data((try Yams.dump(object: root, sortKeys: true)).utf8)
        default:
            var root: [String: Any] = [:]
            if let existingData, !existingData.isEmpty {
                guard let obj = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] else {
                    throw DockError("目标 JSON 配置文件无法解析，为防丢失原配置已取消写入：\(targetPath)")
                }
                root = obj
            }
            let container = jsonContainerKey(agentKey: agent.key, targetPath: targetPath)
            var section = (root[container] as? [String: Any]) ?? [:]
            section[canonical.name] = buildJSONEntry(canonical, agentKey: agent.key)
            root[container] = section
            let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            return out + Data("\n".utf8)
        }
    }

    private func mergeTOMLPreservingComments(existing: String, canonical: CanonicalMCPServer) -> String {
        let block = renderTOMLBlock(canonical)
        if existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return block + "\n"
        }
        let lines = existing.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var kept: [String] = []
        var skipping = false
        var insertAt: Int?
        let targetLower = canonical.name.lowercased()

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") && !trimmed.hasPrefix("[[") {
                let header = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                let segs = splitTOMLHeader(header)
                if segs.count >= 2 && (segs[0] == "mcp_servers" || segs[0] == "mcp") && segs[1].lowercased() == targetLower {
                    if insertAt == nil { insertAt = kept.count }
                    skipping = true
                    continue
                } else {
                    skipping = false
                }
            }
            if !skipping { kept.append(line) }
        }

        if let idx = insertAt {
            var pos = idx
            while pos > 0 && kept[pos - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                kept.remove(at: pos - 1)
                pos -= 1
            }
            var insertion: [String] = []
            if pos > 0 { insertion.append("") }
            insertion.append(block)
            if pos < kept.count && !kept[pos].trimmingCharacters(in: .whitespaces).isEmpty {
                insertion.append("")
            }
            kept.insert(contentsOf: insertion, at: pos)
            return kept.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
        } else {
            return existing.trimmingCharacters(in: .newlines) + "\n\n" + block + "\n"
        }
    }

    // MARK: - Raw Extractors
    private func extractJSONServer(_ data: Data, text: String, targetName: String, agentKey: String) throws -> RawSyncCandidate? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let lower = targetName.lowercased()
        func find(_ dict: [String: Any]) -> RawSyncCandidate? {
            for (k, v) in dict where k.lowercased() == lower {
                if let cfg = v as? [String: Any] { return parseRawDict(name: k, cfg: cfg) }
            }
            return nil
        }
        for key in ["mcpServers", "mcp", "servers", "amp.mcpServers"] {
            if let dict = root[key] as? [String: Any], let found = find(dict) { return found }
            if let arr = root[key] as? [[String: Any]] {
                for entry in arr {
                    if let name = entry["name"] as? String, name.lowercased() == lower {
                        return parseRawDict(name: name, cfg: entry)
                    }
                }
            }
        }
        if agentKey == "claude", let project,
           let projects = root["projects"] as? [String: Any],
           let projCfg = projects[project.path] as? [String: Any],
           let projMCP = projCfg["mcpServers"] as? [String: Any],
           let found = find(projMCP) {
            return found
        }
        return nil
    }

    private func extractYAMLServer(_ text: String, targetName: String) throws -> RawSyncCandidate? {
        guard let loaded = try Yams.load(yaml: text) as? [String: Any] else { return nil }
        let lower = targetName.lowercased()
        for key in ["mcpServers", "mcp", "extensions"] {
            if let dict = loaded[key] as? [String: Any] {
                for (k, v) in dict where k.lowercased() == lower {
                    guard var cfg = v as? [String: Any] else { continue }
                    if cfg["command"] == nil, let cmd = cfg["cmd"] as? String { cfg["command"] = cmd }
                    if cfg["env"] == nil, let envs = cfg["envs"] as? [String: Any] { cfg["env"] = envs }
                    return parseRawDict(name: k, cfg: cfg)
                }
            }
        }
        return nil
    }

    private func extractTOMLServer(_ text: String, targetName: String) -> RawSyncCandidate? {
        let lower = targetName.lowercased()
        var found = false
        var actualName = targetName
        var type: String?
        var command: String?
        var args: [String] = []
        var url: String?
        var env: [String: String] = [:]
        var headers: [String: String] = [:]
        var enabled = true
        var active = false, inEnv = false, inHeaders = false

        func unquote(_ raw: String) -> String {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.count >= 2 && ((s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'"))) {
                return String(s.dropFirst().dropLast())
                    .replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\\\", with: "\\")
            }
            return s
        }
        func stripComment(_ line: String) -> String {
            var inD = false, inS = false, esc = false
            var res = ""
            for c in line {
                if esc { res.append(c); esc = false; continue }
                if c == "\\" && inD { res.append(c); esc = true; continue }
                if c == "\"" && !inS { inD.toggle() }
                else if c == "'" && !inD { inS.toggle() }
                else if c == "#" && !inD && !inS { break }
                res.append(c)
            }
            return res
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = stripComment(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") && !line.hasPrefix("[[") {
                let header = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                let segs = splitTOMLHeader(header)
                if segs.count >= 2 && (segs[0] == "mcp_servers" || segs[0] == "mcp") && segs[1].lowercased() == lower {
                    found = true
                    actualName = segs[1]
                    active = true
                    inEnv = segs.count >= 3 && (segs[2] == "env" || segs[2] == "environment")
                    inHeaders = segs.count >= 3 && (segs[2] == "http_headers" || segs[2] == "headers")
                } else {
                    active = false; inEnv = false; inHeaders = false
                }
                continue
            }
            guard active, let eq = line.firstIndex(of: "=") else { continue }
            let k = unquote(String(line[..<eq]))
            let v = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if inEnv { env[k] = unquote(v); continue }
            if inHeaders { headers[k] = unquote(v); continue }
            switch k {
            case "command": command = unquote(v)
            case "url", "http_url": url = unquote(v)
            case "type", "transport": type = unquote(v)
            case "enabled": enabled = v.lowercased() != "false"
            case "disabled": enabled = v.lowercased() != "true"
            case "args":
                if v.hasPrefix("[") && v.hasSuffix("]") {
                    let inner = String(v.dropFirst().dropLast())
                    var arr: [String] = [], buf = "", q: Character? = nil, esc = false
                    for c in inner {
                        if esc { buf.append(c); esc = false; continue }
                        if c == "\\" && q == "\"" { esc = true; buf.append(c); continue }
                        if let quote = q { if c == quote { q = nil }; buf.append(c) }
                        else if c == "\"" || c == "'" { q = c; buf.append(c) }
                        else if c == "," { let u = unquote(buf); if !u.isEmpty { arr.append(u) }; buf = "" }
                        else { buf.append(c) }
                    }
                    let last = unquote(buf); if !last.isEmpty { arr.append(last) }
                    args = arr
                }
            default: break
            }
        }
        guard found else { return nil }
        let lt = (type ?? "").lowercased()
        let transport = (lt == "stdio" || (command != nil && url == nil)) ? "stdio" : (lt == "sse" ? "sse" : "streamable-http")
        return RawSyncCandidate(name: actualName, transport: transport, command: command, args: args, url: url, env: env, headers: headers, enabled: enabled)
    }

    private func parseRawDict(name: String, cfg: [String: Any]) -> RawSyncCandidate {
        let type = (cfg["type"] as? String) ?? (cfg["transport"] as? String)
        var command = cfg["command"] as? String
        var args = (cfg["args"] as? [Any])?.compactMap { "\($0)" } ?? []
        if command == nil, let arr = cfg["command"] as? [Any] {
            let strs = arr.compactMap { "\($0)" }
            command = strs.first
            if strs.count > 1 { args = Array(strs.dropFirst()) }
        }
        let url = (cfg["url"] as? String) ?? (cfg["serverUrl"] as? String) ?? (cfg["httpUrl"] as? String) ?? (cfg["uri"] as? String)
        var env: [String: String] = [:]
        for k in ["env", "environment", "envs"] {
            if let dict = cfg[k] as? [String: Any] {
                for (ek, ev) in dict { env[ek] = "\(ev)" }
            }
        }
        var headers: [String: String] = [:]
        if let dict = cfg["headers"] as? [String: Any] {
            for (hk, hv) in dict { headers[hk] = "\(hv)" }
        }
        let disabled = (cfg["disabled"] as? Bool) == true
        let enabled = (cfg["enabled"] as? Bool) ?? !disabled
        let lt = (type ?? "").lowercased()
        let transport = (lt == "stdio" || lt == "local" || (command != nil && url == nil)) ? "stdio" : (lt == "sse" ? "sse" : "streamable-http")
        return RawSyncCandidate(name: name, transport: transport, command: command, args: args, url: url, env: env, headers: headers, enabled: enabled)
    }
}
