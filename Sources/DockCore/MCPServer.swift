import Foundation

public final class SkillDockMCPServer {
    public let dock: Dock
    public let readOnly: Bool

    public init(dock: Dock, readOnly: Bool = true) {
        self.dock = dock
        self.readOnly = readOnly
    }

    public func serveStdio() {
        let stdinHandle = FileHandle.standardInput
        let stdoutHandle = FileHandle.standardOutput
        var buffer = Data()

        while true {
            let chunk = stdinHandle.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)

            while let newlineIdx = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer[..<newlineIdx]
                buffer = Data(buffer[buffer.index(after: newlineIdx)...])
                let trimmed = lineData.filter { $0 != 0x0D }
                guard !trimmed.isEmpty else { continue }
                guard let response = handleMessageData(trimmed) else { continue }
                var out = response
                out.append(0x0A)
                stdoutHandle.write(out)
            }
        }
    }

    public func handleMessageData(_ data: Data) -> Data? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return encodeJSON([
                "jsonrpc": "2.0",
                "id": NSNull(),
                "error": ["code": -32700, "message": "Parse error: invalid JSON"]
            ])
        }
        guard let response = handleRequest(obj) else { return nil }
        return encodeJSON(response)
    }

    public func handleRequest(_ req: [String: Any]) -> [String: Any]? {
        let method = req["method"] as? String ?? ""
        let id = req["id"]
        let params = req["params"] as? [String: Any] ?? [:]

        // Notifications have no id and receive no response
        if id == nil || method.hasPrefix("notifications/") {
            return nil
        }

        func ok(_ result: Any) -> [String: Any] {
            ["jsonrpc": "2.0", "id": id!, "result": result]
        }
        func fail(_ code: Int, _ message: String) -> [String: Any] {
            ["jsonrpc": "2.0", "id": id!, "error": ["code": code, "message": message]]
        }

        switch method {
        case "initialize":
            let requestedProto = params["protocolVersion"] as? String ?? "2024-11-05"
            return ok([
                "protocolVersion": requestedProto,
                "capabilities": [
                    "tools": [String: Any](),
                    "resources": [String: Any]()
                ],
                "serverInfo": [
                    "name": "skilldock",
                    "version": AppMeta.version
                ]
            ])
        case "ping":
            return ok([String: Any]())
        case "tools/list":
            return ok(["tools": toolDefinitions()])
        case "tools/call":
            guard let name = params["name"] as? String else {
                return fail(-32602, "Missing tool name")
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            return ok(callTool(name: name, arguments: arguments))
        case "resources/list":
            return ok(["resources": resourceDefinitions()])
        case "resources/read":
            guard let uri = params["uri"] as? String else {
                return fail(-32602, "Missing resource uri")
            }
            return readResource(uri: uri, ok: ok, fail: fail)
        default:
            return fail(-32601, "Method not found: \(method)")
        }
    }

    private func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "skilldock_scan",
                "description": "盘点本机与当前项目的 Skills、已接入 Agent、分组、MCP、团队源告警与策略状态摘要",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_matrix",
                "description": "返回跨 Agent 的 Skill 兼容性矩阵（静态检查、字段差异、缺失 MCP、加载/执行验证与团队撤回状态）",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_diagnose",
                "description": "深度诊断指定 Skill 的问题、依赖、安全风险、提示词注入、许可证与 MCP 就绪状态",
                "inputSchema": [
                    "type": "object",
                    "properties": ["name": ["type": "string", "description": "Skill 名称"]],
                    "required": ["name"]
                ]
            ],
            [
                "name": "skilldock_budget",
                "description": "查询各 Agent 的描述字符预算占用、截断风险与重型 Skill 列表",
                "inputSchema": [
                    "type": "object",
                    "properties": ["agent": ["type": "string", "description": "可选：过滤特定 Agent 标识"]]
                ]
            ],
            [
                "name": "skilldock_overlap",
                "description": "检测功能重叠、触发词竞争对与重叠簇建议",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_mcp_audit",
                "description": "返回脱敏后的跨 Agent MCP 配置盘点与冲突清单（绝不返回明文密钥）",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_policy_check",
                "description": "对照团队策略 policy.yaml 检查合规性与阻断违规项",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_registry_status",
                "description": "查询已订阅团队私有仓库源及 yanked/deprecated/update-available 告警",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_verify",
                "description": "校验本机版本锁文件与项目级 skilldock.lock.json 漂移状态",
                "inputSchema": ["type": "object", "properties": [String: Any]()]
            ],
            [
                "name": "skilldock_run_tests",
                "description": readOnly
                    ? "（当前处于 --read-only 模式已禁用）运行指定 Skill 的回归测试集"
                    : "运行指定 Skill 的加载验证与回归测试集",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "skill": ["type": "string", "description": "Skill 名称"],
                        "agent": ["type": "string", "description": "可选：目标 Agent 标识"]
                    ],
                    "required": ["skill"]
                ]
            ]
        ]
    }

    private func resourceDefinitions() -> [[String: Any]] {
        [
            ["uri": "skilldock://inventory", "name": "SkillDock Inventory", "mimeType": "application/json",
             "description": "当前工作区的脱敏盘点快照"],
            ["uri": "skilldock://policy", "name": "Team Policy Evaluation", "mimeType": "application/json",
             "description": "团队策略 policy.yaml 的实时评估结果"],
            ["uri": "skilldock://audit", "name": "Audit Ledger", "mimeType": "application/json",
             "description": "最近 50 条已脱敏的发布与变更审计事件"],
            ["uri": "skilldock://registry/alerts", "name": "Registry Lifecycle Alerts", "mimeType": "application/json",
             "description": "团队私有仓库撤回（yanked）、废弃（deprecated）与更新告警"]
        ]
    }

    private func textResult(_ payload: Any, isError: Bool = false) -> [String: Any] {
        let text: String
        if let str = payload as? String {
            text = str
        } else if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
                  let s = String(data: data, encoding: .utf8) {
            text = s
        } else {
            text = "\(payload)"
        }
        return [
            "content": [["type": "text", "text": redactAuditText(text)]],
            "isError": isError
        ]
    }

    private func encodeEncodable<T: Encodable>(_ value: T) -> String {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? enc.encode(value)) ?? Data("{}".utf8), as: UTF8.self)
    }

    private func callTool(name: String, arguments: [String: Any]) -> [String: Any] {
        dock.recordAudit(action: "mcp.server.call", target: name, outcome: "ok",
                         detail: readOnly ? "read-only" : "read-write")
        switch name {
        case "skilldock_scan":
            let inv = dock.scan()
            let summary: [String: Any] = [
                "project": inv.project ?? NSNull(),
                "skillCount": inv.skills.count,
                "entryCount": inv.entries.count,
                "agentCount": inv.agents.count,
                "groupCount": inv.groups.count,
                "mcpServerCount": inv.mcp.servers.count,
                "conflictCount": inv.conflicts.count,
                "remoteCount": inv.remotes.count,
                "registryAlertCount": inv.registryAlerts.count,
                "policyPassed": inv.policy.passed,
                "lockDrifted": inv.lockfile.driftedCount,
                "verificationPassed": inv.verification.passedPairs,
                "verificationStale": inv.verification.stalePairs
            ]
            return textResult(summary)

        case "skilldock_matrix":
            let inv = dock.scan()
            let rows: [[String: Any]] = inv.skills.map { s in
                var statusMap: [String: String] = [:]
                for a in inv.agents { statusMap[a.key] = s.checks[a.key]?.status ?? "无入口" }
                return [
                    "name": s.name,
                    "relation": s.relation,
                    "lockState": s.lockState,
                    "license": s.license,
                    "registryStatus": s.registryStatus,
                    "agents": statusMap
                ]
            }
            return textResult(rows)

        case "skilldock_diagnose":
            guard let skillName = arguments["name"] as? String, !skillName.isEmpty else {
                return textResult("缺少参数 name", isError: true)
            }
            let inv = dock.scan()
            guard let skill = inv.skills.first(where: { $0.name == skillName }) else {
                return textResult("未找到 Skill：\(skillName)", isError: true)
            }
            return textResult(encodeEncodable(skill))

        case "skilldock_budget":
            let inv = dock.scan()
            if let agentFilter = arguments["agent"] as? String, !agentFilter.isEmpty {
                let filtered = inv.budget.agents.filter { $0.agent == agentFilter }
                return textResult(encodeEncodable(filtered))
            }
            return textResult(encodeEncodable(inv.budget))

        case "skilldock_overlap":
            return textResult(encodeEncodable(dock.scan().overlap))

        case "skilldock_mcp_audit":
            return textResult(encodeEncodable(dock.scan().mcp))

        case "skilldock_policy_check":
            return textResult(encodeEncodable(dock.scan().policy))

        case "skilldock_registry_status":
            let inv = dock.scan()
            struct StatusPayload: Encodable {
                let remotes: [RemoteSource]
                let alerts: [RegistryAlert]
            }
            return textResult(encodeEncodable(StatusPayload(remotes: inv.remotes, alerts: inv.registryAlerts)))

        case "skilldock_verify":
            let inv = dock.scan()
            struct VerifyPayload: Encodable {
                let localLock: LockStatus
                let projectLock: ProjectLockfile?
            }
            return textResult(encodeEncodable(VerifyPayload(localLock: inv.lockfile, projectLock: dock.loadProjectLockfile())))

        case "skilldock_run_tests":
            if readOnly {
                dock.recordAudit(action: "mcp.server.call", target: name, outcome: "blocked",
                                 detail: "MCP 服务处于 --read-only 模式，拒绝执行脚本测试", policyPassed: false)
                return textResult("当前 MCP 服务运行在 --read-only 安全模式，已禁止执行测试脚本。", isError: true)
            }
            guard let skillName = arguments["skill"] as? String, !skillName.isEmpty else {
                return textResult("缺少参数 skill", isError: true)
            }
            let agent = arguments["agent"] as? String
            do {
                let run = try dock.runTestSuite(skillName: skillName, agentKey: agent)
                return textResult(encodeEncodable(run))
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        default:
            return textResult("未知工具：\(name)", isError: true)
        }
    }

    private func readResource(uri: String, ok: (Any) -> [String: Any], fail: (Int, String) -> [String: Any]) -> [String: Any] {
        let content: String
        switch uri {
        case "skilldock://inventory":
            content = encodeEncodable(dock.scan())
        case "skilldock://policy":
            content = encodeEncodable(dock.scan().policy)
        case "skilldock://audit":
            content = encodeEncodable(dock.loadAuditEvents(limit: 50))
        case "skilldock://registry/alerts":
            content = encodeEncodable(dock.scan().registryAlerts)
        default:
            return fail(-32002, "Resource not found: \(uri)")
        }
        return ok([
            "contents": [[
                "uri": uri,
                "mimeType": "application/json",
                "text": redactAuditText(content)
            ]]
        ])
    }

    private func encodeJSON(_ obj: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    }
}
