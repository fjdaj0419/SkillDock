import Foundation
import Yams

private let sensitiveKeyTokens = [
    "api_key", "apikey", "access_key", "secret_key", "private_key", "client_secret",
    "token", "secret", "password", "passwd", "auth", "cookie", "credential", "bearer"
]

private let nonSecretKeySuffixes = ["_path", "_paths", "_dir", "_dirs", "_home", "_root", "_bin", "_exe", "_url", "_host", "_port"]

private let knownSecretPrefixes = [
    "sk-", "sk_", "pk_", "ghp_", "gho_", "github_pat_", "xoxb-", "xoxp-", "xoxa-",
    "aiza", "glpat-", "hf_", "npm_", "pypi-", "ak-", "ltai"
]

private func isEnvReference(_ raw: String) -> Bool {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return true }
    if trimmed.hasPrefix("${") && trimmed.hasSuffix("}") { return true }
    if trimmed.hasPrefix("$") && !trimmed.contains(" ") { return true }
    if trimmed.hasPrefix("env:") || trimmed.hasPrefix("op://") || trimmed.hasPrefix("keychain:") { return true }
    if trimmed.lowercased().contains("your_") || trimmed.lowercased().contains("replace_") || trimmed == "..." { return true }
    return false
}

func isLikelyPlaintextSecret(key: String, value: String) -> Bool {
    let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if v.isEmpty || isEnvReference(v) { return false }
    let lowerV = v.lowercased()
    if knownSecretPrefixes.contains(where: { lowerV.hasPrefix($0) }) && v.count >= 12 {
        return true
    }
    let lowerK = key.lowercased()
    if nonSecretKeySuffixes.contains(where: { lowerK.hasSuffix($0) }) || lowerK == "path" {
        return false
    }
    let parts = Set(lowerK.split { !($0.isLetter || $0.isNumber) }.map(String.init))
    if parts.contains("key") || parts.contains("pat") || sensitiveKeyTokens.contains(where: { lowerK.contains($0) }) {
        return v.count >= 6
    }
    return false
}

private func redactURL(_ raw: String) -> (display: String, hasSecret: Bool) {
    guard var components = URLComponents(string: raw) else {
        return (raw, false)
    }
    var hasSecret = false
    if components.password != nil {
        components.password = "***"
        hasSecret = true
    }
    if let items = components.queryItems, !items.isEmpty {
        components.queryItems = items.map { item in
            if let val = item.value, isLikelyPlaintextSecret(key: item.name, value: val) {
                hasSecret = true
                return URLQueryItem(name: item.name, value: "***")
            }
            return item
        }
    }
    return (components.string ?? raw, hasSecret)
}

private func extractPort(url: String?, args: [String], env: [String: String]) -> Int? {
    if let url, let components = URLComponents(string: url), let port = components.port {
        return port
    }
    for (idx, arg) in args.enumerated() {
        if (arg == "--port" || arg == "-p"), idx + 1 < args.count, let port = Int(args[idx + 1]), (1...65535).contains(port) {
            return port
        }
        if arg.hasPrefix("--port="), let port = Int(arg.dropFirst(7)), (1...65535).contains(port) {
            return port
        }
    }
    for (k, v) in env where k.uppercased() == "PORT" || k.uppercased().hasSuffix("_PORT") {
        if let port = Int(v.trimmingCharacters(in: .whitespaces)), (1...65535).contains(port) {
            return port
        }
    }
    return nil
}

struct RawMCPServer {
    var name: String
    var type: String?
    var command: String?
    var args: [String]
    var url: String?
    var env: [String: String]
    var headers: [String: String]
    var enabled: Bool
}

extension Dock {
    public func scanMCP(agents: [Agent]) -> MCPInventory {
        var servers: [MCPServer] = []
        var sources: [MCPConfigSource] = []
        var visited = Set<String>()

        func ingest(path: URL, format: String, agent: Agent, scope: String) {
            let normalized = path.entryURL.path
            let dedupKey = "\(agent.key)|\(scope)|\(normalized)"
            guard visited.insert(dedupKey).inserted else { return }
            guard path.exists, !path.directory else { return }

            do {
                let data = try Data(contentsOf: path)
                guard data.count <= 8 * 1024 * 1024 else {
                    let mb = String(format: "%.1f", Double(data.count) / (1024.0 * 1024.0))
                    sources.append(MCPConfigSource(
                        agent: agent.key, agentTitle: agent.title, scope: scope,
                        path: normalized, format: format, status: "解析失败",
                        serverCount: 0, issue: "配置文件大小 \(mb) MB（超过 8 MB 保护上限），请检查是否混入了日志或缓存数据。"
                    ))
                    return
                }
                let text = String(decoding: data, as: UTF8.self)
                let parsed: [RawMCPServer]
                switch format {
                case "toml":
                    parsed = parseTOMLMCP(text)
                case "yaml":
                    parsed = try parseYAMLMCP(text)
                default:
                    parsed = try parseJSONMCP(data, text: text, agentKey: agent.key, scope: scope)
                }

                for raw in parsed {
                    let server = buildMCPServer(raw, agent: agent, scope: scope, configPath: normalized, format: format)
                    servers.append(server)
                }
                sources.append(MCPConfigSource(
                    agent: agent.key, agentTitle: agent.title, scope: scope,
                    path: normalized, format: format,
                    status: parsed.isEmpty ? "无 MCP 项" : "已读取",
                    serverCount: parsed.count, issue: nil
                ))
            } catch {
                sources.append(MCPConfigSource(
                    agent: agent.key, agentTitle: agent.title, scope: scope,
                    path: normalized, format: format, status: "解析失败",
                    serverCount: 0, issue: error.localizedDescription
                ))
            }
        }

        for agent in agents {
            for rel in agent.capabilities.mcpConfigPaths {
                let url = expandAgentPath(rel)
                let fmt = inferConfigFormat(url.path, fallback: agent.capabilities.mcpFormat)
                ingest(path: url, format: fmt, agent: agent, scope: "user")
            }
            if let project {
                for rel in agent.capabilities.projectMCPPaths {
                    let url = project.appendingPathComponent(rel)
                    let fmt = inferConfigFormat(url.path, fallback: agent.capabilities.mcpFormat)
                    ingest(path: url, format: fmt, agent: agent, scope: "project")
                }
            }
        }

        servers.sort {
            if $0.name.lowercased() != $1.name.lowercased() {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            if $0.agent != $1.agent { return $0.agent < $1.agent }
            return $0.scope < $1.scope
        }

        let conflicts = analyzeMCPConflicts(servers: servers)
        return MCPInventory(servers: servers, sources: sources, conflicts: conflicts)
    }

    func inferConfigFormat(_ path: String, fallback: String) -> String {
        let lower = path.lowercased()
        if lower.hasSuffix(".toml") { return "toml" }
        if lower.hasSuffix(".yaml") || lower.hasSuffix(".yml") || lower.hasSuffix(".yaml.imported") { return "yaml" }
        if lower.hasSuffix(".json") || lower.hasSuffix(".jsonc") { return "json" }
        return fallback
    }

    private func buildMCPServer(_ raw: RawMCPServer, agent: Agent, scope: String, configPath: String, format: String) -> MCPServer {
        let transport: String
        let lowerType = (raw.type ?? "").lowercased()
        if lowerType == "stdio" || lowerType == "local" || (raw.command != nil && raw.url == nil) {
            transport = "stdio"
        } else if lowerType == "sse" {
            transport = "sse"
        } else if ["http", "streamable-http", "streamable_http", "streamablehttp", "remote"].contains(lowerType) || raw.url != nil {
            transport = (raw.url?.lowercased().contains("/sse") == true && lowerType.isEmpty) ? "sse" : "streamable-http"
        } else {
            transport = "unknown"
        }

        var plaintext: [String] = []
        for (k, v) in raw.env where isLikelyPlaintextSecret(key: k, value: v) {
            plaintext.append("env:\(k)")
        }
        for (k, v) in raw.headers where isLikelyPlaintextSecret(key: k, value: v) {
            plaintext.append("header:\(k)")
        }

        let endpoint: String
        if let url = raw.url, !url.isEmpty {
            let redacted = redactURL(url)
            if redacted.hasSecret { plaintext.append("url") }
            endpoint = redacted.display
        } else if let cmd = raw.command, !cmd.isEmpty {
            let safeArgs = raw.args.map { arg -> String in
                if let eq = arg.firstIndex(of: "=") {
                    let k = String(arg[..<eq])
                    let v = String(arg[arg.index(after: eq)...])
                    if isLikelyPlaintextSecret(key: k, value: v) {
                        plaintext.append("arg:\(k)")
                        return "\(k)=***"
                    }
                }
                return arg
            }
            endpoint = ([cmd] + safeArgs).joined(separator: " ")
        } else {
            endpoint = "未声明命令或地址"
        }

        let port = extractPort(url: raw.url, args: raw.args, env: raw.env)
        let supported = transport == "unknown" || agent.capabilities.mcpTransports.contains(transport)

        return MCPServer(
            name: raw.name,
            agent: agent.key,
            agentTitle: agent.title,
            scope: scope,
            configPath: configPath,
            format: format,
            transport: transport,
            endpoint: endpoint,
            enabled: raw.enabled,
            envKeys: raw.env.keys.sorted(),
            plaintextSecrets: Array(Set(plaintext)).sorted(),
            port: port,
            transportSupported: supported
        )
    }

    private func analyzeMCPConflicts(servers: [MCPServer]) -> [MCPConflict] {
        var result: [MCPConflict] = []

        // 1. Plaintext secret exposure warnings
        for s in servers where !s.plaintextSecrets.isEmpty {
            result.append(MCPConflict(
                kind: "明文密钥风险",
                severity: "high",
                server: s.name,
                agents: [s.agent],
                detail: "\(s.agentTitle) 的 MCP「\(s.name)」在配置文件中包含疑似明文凭证（\(s.plaintextSecrets.joined(separator: "、"))）。",
                advice: "改用环境变量引用（如 ${API_KEY}）或本机钥匙串，避免明文进入共享或同步配置。"
            ))
        }

        // 2. Unsupported transport for agent
        for s in servers where !s.transportSupported && s.enabled {
            result.append(MCPConflict(
                kind: "传输不兼容",
                severity: "medium",
                server: s.name,
                agents: [s.agent],
                detail: "\(s.agentTitle) 的 MCP「\(s.name)」声明传输方式为 \(s.transport)，可能不在该平台原生支持范围内。",
                advice: "核对 \(s.agentTitle) 文档确认传输协议，或改用 stdio / streamable-http 桥接。"
            ))
        }

        // 3. Same-name MCP server drift across agents
        let byName = Dictionary(grouping: servers, by: { $0.name.lowercased() })
        for (_, group) in byName.sorted(by: { $0.key < $1.key }) {
            let distinctAgents = Array(Set(group.map(\.agent))).sorted()
            if distinctAgents.count > 1 {
                let signatures = Set(group.map { "\($0.transport)|\($0.endpoint)" })
                if signatures.count > 1 {
                    let displayName = group[0].name
                    let details = group.map { "\($0.agentTitle): \($0.transport) (\($0.endpoint))" }.joined(separator: "；")
                    result.append(MCPConflict(
                        kind: "配置不一致",
                        severity: "medium",
                        server: displayName,
                        agents: distinctAgents,
                        detail: "同名 MCP「\(displayName)」在多个 Agent 中的配置不同：\(details)",
                        advice: "比对各平台命令、参数与地址，确保同款 Skill 跨 Agent 调用行为一致。"
                    ))
                }
            }
        }

        // 4. Local port collision across distinct servers or agents
        let withPorts = servers.filter { $0.enabled && $0.port != nil }
        let byPort = Dictionary(grouping: withPorts, by: { $0.port! })
        for (port, group) in byPort.sorted(by: { $0.key < $1.key }) {
            let names = Array(Set(group.map(\.name))).sorted()
            let stdioCount = group.filter { $0.transport == "stdio" }.count
            if names.count > 1 || (stdioCount > 1 && Set(group.map(\.agent)).count > 1) {
                result.append(MCPConflict(
                    kind: "端口冲突",
                    severity: "medium",
                    server: names.joined(separator: " / "),
                    agents: Array(Set(group.map(\.agent))).sorted(),
                    detail: "端口 \(port) 被多个 MCP 配置引用（\(group.map { "\($0.agentTitle):\($0.name)" }.joined(separator: "、"))）。",
                    advice: "如为本地独立拉起的 stdio 服务，请分配不同端口或改用共享远程端点。"
                ))
            }
        }

        return result
    }

    // MARK: - JSON MCP Parser
    func parseJSONMCP(_ data: Data, text: String, agentKey: String, scope: String) throws -> [RawMCPServer] {
        let obj: Any
        if let decoded = try? JSONSerialization.jsonObject(with: data) {
            obj = decoded
        } else {
            let cleaned = stripJSONComments(text)
            guard let cleanData = cleaned.data(using: .utf8),
                  let decoded = try? JSONSerialization.jsonObject(with: cleanData) else {
                throw DockError("JSON 语法无效（常见原因：末尾多写了逗号、缺少引号或大括号未闭合）")
            }
            obj = decoded
        }
        guard let root = obj as? [String: Any] else { return [] }
        var out: [RawMCPServer] = []

        func parseDict(_ dict: [String: Any]) {
            for (name, rawVal) in dict {
                guard let cfg = rawVal as? [String: Any] else { continue }
                out.append(extractRawServer(name: name, from: cfg))
            }
        }

        for containerKey in ["mcpServers", "mcp", "servers", "amp.mcpServers"] {
            if let dict = root[containerKey] as? [String: Any] {
                parseDict(dict)
            } else if let arr = root[containerKey] as? [[String: Any]] {
                for entry in arr {
                    if let name = entry["name"] as? String {
                        out.append(extractRawServer(name: name, from: entry))
                    }
                }
            }
        }

        // Claude Code stores project-scoped MCP servers inside ~/.claude.json -> projects.<projectPath>.mcpServers
        if agentKey == "claude", scope == "user", let project,
           let projects = root["projects"] as? [String: Any],
           let projCfg = projects[project.path] as? [String: Any],
           let projMCP = projCfg["mcpServers"] as? [String: Any] {
            parseDict(projMCP)
        }

        return out
    }

    private func extractRawServer(name: String, from cfg: [String: Any]) -> RawMCPServer {
        let type = (cfg["type"] as? String) ?? (cfg["transport"] as? String)
        var command = cfg["command"] as? String
        var args = (cfg["args"] as? [Any])?.compactMap { "\($0)" } ?? []
        // OpenCode uses command: ["npx", "-y", "..."]
        if command == nil, let cmdArray = cfg["command"] as? [Any] {
            let strs = cmdArray.compactMap { "\($0)" }
            command = strs.first
            if strs.count > 1 { args = Array(strs.dropFirst()) }
        }
        let url = (cfg["url"] as? String) ?? (cfg["serverUrl"] as? String) ?? (cfg["httpUrl"] as? String) ?? (cfg["uri"] as? String)
        var env: [String: String] = [:]
        for key in ["env", "environment"] {
            if let dict = cfg[key] as? [String: Any] {
                for (k, v) in dict { env[k] = "\(v)" }
            }
        }
        var headers: [String: String] = [:]
        if let dict = cfg["headers"] as? [String: Any] {
            for (k, v) in dict { headers[k] = "\(v)" }
        }
        let disabled = (cfg["disabled"] as? Bool) == true
        let enabled = (cfg["enabled"] as? Bool) ?? !disabled
        return RawMCPServer(name: name, type: type, command: command, args: args, url: url,
                            env: env, headers: headers, enabled: enabled)
    }

    func stripJSONComments(_ text: String) -> String {
        var result = ""
        var inString = false
        var escape = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inString {
                result.append(c)
                if escape { escape = false }
                else if c == "\\" { escape = true }
                else if c == "\"" { inString = false }
                i += 1
                continue
            }
            if c == "\"" {
                inString = true
                result.append(c)
                i += 1
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count && chars[i] != "\n" { i += 1 }
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i += 2
            } else {
                result.append(c)
                i += 1
            }
        }
        return result
    }

    // MARK: - YAML MCP Parser (Goose / Continue / dsh)
    func parseYAMLMCP(_ text: String) throws -> [RawMCPServer] {
        guard let loaded = try Yams.load(yaml: text) as? [String: Any] else { return [] }
        var out: [RawMCPServer] = []
        for container in ["mcpServers", "mcp", "extensions"] {
            if let dict = loaded[container] as? [String: Any] {
                for (name, val) in dict {
                    guard let cfg = val as? [String: Any] else { continue }
                    // For Goose extensions, only include stdio/sse/streamable_http/mcp types
                    if container == "extensions" {
                        let extType = (cfg["type"] as? String)?.lowercased() ?? ""
                        if !["stdio", "sse", "streamable_http", "streamable-http", "http", "mcp"].contains(extType) && cfg["cmd"] == nil && cfg["command"] == nil && cfg["uri"] == nil {
                            continue
                        }
                    }
                    var normalized = cfg
                    if normalized["command"] == nil, let cmd = cfg["cmd"] as? String {
                        normalized["command"] = cmd
                    }
                    out.append(extractRawServer(name: name, from: normalized))
                }
            } else if let arr = loaded[container] as? [[String: Any]] {
                for entry in arr {
                    if let name = entry["name"] as? String {
                        out.append(extractRawServer(name: name, from: entry))
                    }
                }
            }
        }
        return out
    }

    // MARK: - TOML MCP Parser (Codex / Kimi)
    func parseTOMLMCP(_ text: String) -> [RawMCPServer] {
        var map: [String: RawMCPServer] = [:]
        var currentServer: String?
        var inEnvSubtable = false
        var inHeadersSubtable = false

        func ensure(_ name: String) {
            if map[name] == nil {
                map[name] = RawMCPServer(name: name, type: nil, command: nil, args: [], url: nil, env: [:], headers: [:], enabled: true)
            }
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = stripTOMLComment(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("[") && line.hasSuffix("]") && !line.hasPrefix("[[") {
                let header = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                let segments = splitTOMLHeader(header)
                if segments.count >= 2 && (segments[0] == "mcp_servers" || segments[0] == "mcp") {
                    let name = segments[1]
                    currentServer = name
                    ensure(name)
                    inEnvSubtable = segments.count >= 3 && (segments[2] == "env" || segments[2] == "environment")
                    inHeadersSubtable = segments.count >= 3 && (segments[2] == "http_headers" || segments[2] == "headers")
                } else {
                    currentServer = nil
                    inEnvSubtable = false
                    inHeadersSubtable = false
                }
                continue
            }

            guard let serverName = currentServer, let eqIdx = line.firstIndex(of: "=") else { continue }
            let key = unquoteTOML(String(line[..<eqIdx]).trimmingCharacters(in: .whitespaces))
            let valRaw = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)

            if inEnvSubtable {
                map[serverName]?.env[key] = unquoteTOML(valRaw)
                continue
            }
            if inHeadersSubtable {
                map[serverName]?.headers[key] = unquoteTOML(valRaw)
                continue
            }

            switch key {
            case "command":
                map[serverName]?.command = unquoteTOML(valRaw)
            case "args":
                map[serverName]?.args = parseTOMLStringArray(valRaw)
            case "url", "http_url":
                map[serverName]?.url = unquoteTOML(valRaw)
            case "type", "transport":
                map[serverName]?.type = unquoteTOML(valRaw)
            case "enabled":
                map[serverName]?.enabled = (valRaw.lowercased() != "false")
            case "disabled":
                map[serverName]?.enabled = (valRaw.lowercased() != "true")
            case "env":
                for (ek, ev) in parseTOMLInlineTable(valRaw) {
                    map[serverName]?.env[ek] = ev
                }
            case "http_headers", "headers":
                for (hk, hv) in parseTOMLInlineTable(valRaw) {
                    map[serverName]?.headers[hk] = hv
                }
            default:
                break
            }
        }
        return map.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func stripTOMLComment(_ line: String) -> String {
        var inDouble = false
        var inSingle = false
        var escape = false
        var out = ""
        for c in line {
            if escape {
                out.append(c)
                escape = false
                continue
            }
            if c == "\\" && inDouble {
                out.append(c)
                escape = true
                continue
            }
            if c == "\"" && !inSingle { inDouble.toggle() }
            else if c == "'" && !inDouble { inSingle.toggle() }
            else if c == "#" && !inDouble && !inSingle { break }
            out.append(c)
        }
        return out
    }

    func splitTOMLHeader(_ header: String) -> [String] {
        var parts: [String] = []
        var buf = ""
        var inQuote: Character?
        for c in header {
            if let q = inQuote {
                if c == q { inQuote = nil }
                else { buf.append(c) }
            } else if c == "\"" || c == "'" {
                inQuote = c
            } else if c == "." {
                parts.append(buf.trimmingCharacters(in: .whitespaces))
                buf = ""
            } else {
                buf.append(c)
            }
        }
        if !buf.isEmpty { parts.append(buf.trimmingCharacters(in: .whitespaces)) }
        return parts
    }

    private func unquoteTOML(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2 && ((s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'"))) {
            return String(s.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        return s
    }

    private func parseTOMLStringArray(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("[") && trimmed.hasSuffix("]") else { return [] }
        let inner = String(trimmed.dropFirst().dropLast())
        var items: [String] = []
        var buf = ""
        var inQuote: Character?
        var escape = false
        for c in inner {
            if escape { buf.append(c); escape = false; continue }
            if c == "\\" && inQuote == "\"" { escape = true; buf.append(c); continue }
            if let q = inQuote {
                if c == q { inQuote = nil }
                buf.append(c)
            } else if c == "\"" || c == "'" {
                inQuote = c
                buf.append(c)
            } else if c == "," {
                let item = unquoteTOML(buf)
                if !item.isEmpty { items.append(item) }
                buf = ""
            } else {
                buf.append(c)
            }
        }
        let last = unquoteTOML(buf)
        if !last.isEmpty { items.append(last) }
        return items
    }

    private func parseTOMLInlineTable(_ raw: String) -> [String: String] {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("{") && trimmed.hasSuffix("}") else { return [:] }
        let inner = String(trimmed.dropFirst().dropLast())
        var dict: [String: String] = [:]
        var pairs: [String] = []
        var buf = ""
        var inQuote: Character?
        for c in inner {
            if let q = inQuote {
                if c == q { inQuote = nil }
                buf.append(c)
            } else if c == "\"" || c == "'" {
                inQuote = c
                buf.append(c)
            } else if c == "," {
                pairs.append(buf)
                buf = ""
            } else {
                buf.append(c)
            }
        }
        if !buf.isEmpty { pairs.append(buf) }
        for pair in pairs {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let k = unquoteTOML(String(pair[..<eq]))
            let v = unquoteTOML(String(pair[pair.index(after: eq)...]))
            if !k.isEmpty { dict[k] = v }
        }
        return dict
    }
}
