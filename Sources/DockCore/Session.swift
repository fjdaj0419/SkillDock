import Foundation

private struct SessionUIPrefs: Codable {
    var langMode: String?
    var theme: String?
    var layout: String?
    var recentProjects: [String]?
    var lastProject: String?
    var teamCollapsed: Bool?
    var petMode: String?
    var petEdge: String?
    var petPos: Double?
    var dismissedUpdateVersion: String?
    var lastUpdateCheck: Double?
}

private struct SessionDashboard: Encodable {
    var inventory: Inventory
    var records: [Record]
    var groupRecords: [GroupSwitchRecord]
    var mcpSyncRecords: [MCPSyncRecord]
    var suggestedGroups: [SkillGroup]
    var auditEvents: [AuditEvent]
    var auditConfig: AuditConfig
    var manifest: ProjectManifest?
    var projectLock: ProjectLockfile?
    var effectivePolicy: TeamPolicy?
    var remoteRegistries: [String: TeamRegistry]
    var historyError: String?
    var store: String
    var prefs: SessionUIPrefs
    var appVersion: String
    var platform: String
    var releasesURL: String
}

private struct SessionPreview: Encodable {
    let token: String
    let plan: Plan
}

private struct SessionGroupPreview: Encodable {
    let token: String
    let plan: GroupActivationPlan
}

private struct SessionMCPSyncPreview: Encodable {
    let token: String
    let plan: MCPSyncPlan
}

private struct SessionRegistryPullPreview: Encodable {
    let token: String
    let plans: [RegistryPullPlan]
    let isSyncLock: Bool
}

/// Cross-platform UI RPC session used by `skilldock ui` (Windows / Linux / macOS browser UI).
public final class DockSession {
    private let lock = NSLock()
    private var dock: Dock
    private var inventory: Inventory?
    private var pending: SessionPreview?
    private var pendingGroup: SessionGroupPreview?
    private var pendingMCPSync: SessionMCPSyncPreview?
    private var pendingPull: SessionRegistryPullPreview?
    private var importPath: String?

    public init(project: URL? = nil) {
        if let project {
            self.dock = Dock(project: project)
        } else {
            self.dock = Dock()
            let prefs = loadPrefs(for: self.dock)
            if let last = prefs.lastProject, !last.isEmpty {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: last, isDirectory: &isDir), isDir.boolValue {
                    self.dock = Dock(project: URL(fileURLWithPath: last))
                }
            }
        }
    }

    private func prefsURL(for dock: Dock) -> URL {
        dock.store.appendingPathComponent("ui-prefs.json")
    }

    private func loadPrefs(for dock: Dock) -> SessionUIPrefs {
        guard let data = try? Data(contentsOf: prefsURL(for: dock)),
              let prefs = try? JSONDecoder().decode(SessionUIPrefs.self, from: data) else {
            return SessionUIPrefs()
        }
        return prefs
    }

    private func writePrefs(_ prefs: SessionUIPrefs) {
        try? FileManager.default.createDirectory(at: dock.store, withIntermediateDirectories: true,
                                                 attributes: Platform.privateDirAttributes)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(prefs) {
            try? data.write(to: prefsURL(for: dock), options: .atomic)
        }
    }

    private func recordRecentProject(_ path: String) {
        var prefs = loadPrefs(for: dock)
        var list = (prefs.recentProjects ?? []).filter { $0 != path }
        if !path.isEmpty {
            list.insert(path, at: 0)
            prefs.lastProject = path
        } else {
            prefs.lastProject = nil
        }
        prefs.recentProjects = Array(list.prefix(5))
        writePrefs(prefs)
    }

    /// Dispatches a UI RPC request and returns an encoded JSON envelope: `{"result": ...}` or `{"error": "..."}`.
    public func dispatchJSON(_ body: Data) -> Data {
        do {
            guard let raw = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let op = raw["op"] as? String else {
                return errorEnvelope("请求格式无效")
            }
            var request: [String: String] = [:]
            for (k, v) in raw {
                if let s = v as? String { request[k] = s }
                else if let b = v as? Bool { request[k] = b ? "1" : "0" }
                else if let n = v as? NSNumber { request[k] = n.stringValue }
            }
            if op == "checkUpdate" {
                let info = try AppUpdateChecker.checkForUpdates()
                let result = try encode(info)
                return try JSONSerialization.data(withJSONObject: ["result": result])
            }
            if op == "openURL" {
                let rawURL = request["url"] ?? ""
                guard AppUpdateChecker.isAllowedReleaseURL(rawURL) else {
                    return errorEnvelope("仅允许打开受信任的 GitHub HTTPS 链接。")
                }
                Platform.openInBrowser(rawURL)
                return try JSONSerialization.data(withJSONObject: ["result": true])
            }
            lock.lock()
            defer { lock.unlock() }
            let result = try handle(op, request)
            return try JSONSerialization.data(withJSONObject: ["result": result])
        } catch {
            return errorEnvelope(error.localizedDescription)
        }
    }

    private func errorEnvelope(_ message: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["error": message])) ?? Data("{\"error\":\"内部错误\"}".utf8)
    }

    private func encode<T: Encodable>(_ item: T) throws -> Any {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try JSONSerialization.jsonObject(with: encoder.encode(item))
    }

    private func handle(_ op: String, _ request: [String: String]) throws -> Any {
        let path = request["path"] ?? ""
        switch op {
        case "copyText":
            return true
        case "registerImportPath":
            guard !path.isEmpty else { return false }
            importPath = path
            return true
        case "pickProject", "pickSkill", "pickAgentDir":
            let prompt = op == "pickProject" ? "选择项目文件夹" :
                (op == "pickAgentDir" ? "选择该 Agent 的 Skills 目录" : "选择包含 SKILL.md 的文件夹")
            #if os(Windows)
            guard let chosen = Platform.pickDirectory(prompt: prompt), !chosen.isEmpty else { return "" }
            if op == "pickProject" {
                dock = Dock(project: URL(fileURLWithPath: chosen))
                recordRecentProject(chosen)
            } else if op == "pickSkill" {
                importPath = chosen
            }
            return chosen
            #else
            return "__PROMPT__"
            #endif
        case "openFile":
            guard Platform.isAbsolute(path), FileManager.default.fileExists(atPath: path) else {
                throw DockError("此文件尚未创建或无法访问。")
            }
            guard Platform.openLocalPath(path) else {
                throw DockError("未能使用默认应用打开此文件。")
            }
            return true
        case "reveal":
            guard Platform.isAbsolute(path), FileManager.default.fileExists(atPath: path) else {
                throw DockError("此位置尚未创建或无法访问。")
            }
            _ = Platform.revealLocalPath(path)
            return true
        case "scan", "clearProject", "selectProject":
            if op == "clearProject" {
                dock = Dock()
                recordRecentProject("")
            } else if op == "selectProject" {
                var isDir: ObjCBool = false
                guard !path.isEmpty,
                      FileManager.default.fileExists(atPath: path, isDirectory: &isDir),
                      isDir.boolValue else {
                    throw DockError("该项目目录已不存在或无法访问。")
                }
                dock = Dock(project: URL(fileURLWithPath: path))
                recordRecentProject(path)
            }
            pending = nil
            pendingGroup = nil
            pendingMCPSync = nil
            pendingPull = nil
            let scan = dock.scan()
            inventory = scan
            var cachedRegs: [String: TeamRegistry] = [:]
            for r in scan.remotes {
                if let reg = dock.loadCachedRegistry(remoteId: r.id) {
                    cachedRegs[r.id] = reg
                }
            }
            var model = SessionDashboard(
                inventory: scan,
                records: [],
                groupRecords: dock.groupHistory(),
                mcpSyncRecords: dock.mcpSyncHistory(),
                suggestedGroups: dock.suggestGroups(from: scan.skills),
                auditEvents: dock.loadAuditEvents(limit: 120),
                auditConfig: dock.loadAuditConfig(),
                manifest: dock.loadProjectManifest(),
                projectLock: dock.loadProjectLockfile(),
                effectivePolicy: dock.loadEffectivePolicy()?.policy,
                remoteRegistries: cachedRegs,
                store: dock.store.path,
                prefs: loadPrefs(for: dock),
                appVersion: AppMeta.version,
                platform: AppMeta.platformName,
                releasesURL: AppMeta.releasesPageURL
            )
            do { model.records = try dock.history() }
            catch { model.historyError = error.localizedDescription }
            return try encode(model)
        case "savePrefs":
            var prefs = loadPrefs(for: dock)
            if let v = request["langMode"] { prefs.langMode = v }
            if let v = request["theme"] { prefs.theme = v }
            if let v = request["layout"] { prefs.layout = v }
            if let v = request["teamCollapsed"] { prefs.teamCollapsed = (v == "1") }
            if let v = request["petMode"] { prefs.petMode = v }
            if let v = request["petEdge"] { prefs.petEdge = v }
            if let v = request["petPos"], let num = Double(v) { prefs.petPos = num }
            if let v = request["dismissedUpdateVersion"] {
                prefs.dismissedUpdateVersion = v.isEmpty ? nil : v
            }
            if let v = request["lastUpdateCheck"], let num = Double(v) {
                prefs.lastUpdateCheck = num
            }
            writePrefs(prefs)
            return try encode(prefs)
        case "markdown":
            guard let entry = inventory?.entries.first(where: { $0.path == path }) else {
                throw DockError("未找到该入口，请刷新。")
            }
            return try dock.markdown(entry)
        case "preview":
            pending = nil
            let source = request["source"] ?? ""
            let action = request["action"] ?? ""
            guard action == "restore" || source == importPath || inventory?.entries.contains(where: { $0.path == source }) == true else {
                throw DockError("请重新选择来源。")
            }
            let plan = try dock.preview(Request(action, source: source, target: request["target"] ?? ""))
            let preview = SessionPreview(token: UUID().uuidString, plan: plan)
            pending = preview
            return try encode(preview)
        case "apply":
            guard let current = pending, request["token"] == current.token else {
                throw DockError("预览已过期，请重新选择。")
            }
            pending = nil
            return try encode(try dock.apply(current.plan))
        case "saveGroup":
            let skills = (request["skills"] ?? "").split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let group = SkillGroup(
                id: request["id"] ?? "",
                name: request["name"] ?? "",
                description: request["description"] ?? "",
                scope: (request["scope"] ?? "").isEmpty ? "global" : (request["scope"] ?? "global"),
                skills: skills
            )
            return try encode(try dock.saveGroup(group))
        case "deleteGroup":
            try dock.deleteGroup(id: request["id"] ?? "")
            return true
        case "adoptSuggestedGroup":
            let targetId = request["id"] ?? ""
            let suggested = dock.suggestGroups(from: inventory?.skills)
            guard let match = suggested.first(where: { $0.id == targetId }) else {
                throw DockError("未找到该推荐分组，请刷新后重试。")
            }
            return try encode(try dock.saveGroup(match))
        case "previewGroupActivation":
            pendingGroup = nil
            let req = GroupActivationRequest(
                groupId: request["groupId"] ?? "",
                targetLocation: request["targetLocation"] ?? "",
                mode: request["mode"] ?? "exclusive",
                adaptIfNeeded: request["adaptIfNeeded"] != "0"
            )
            let plan = try dock.previewGroupActivation(req)
            let wrap = SessionGroupPreview(token: UUID().uuidString, plan: plan)
            pendingGroup = wrap
            return try encode(wrap)
        case "applyGroupActivation":
            guard let current = pendingGroup, request["token"] == current.token else {
                throw DockError("分组切换预览已过期，请重新预览。")
            }
            pendingGroup = nil
            return try encode(try dock.applyGroupActivation(current.plan))
        case "rollbackGroupActivation":
            return try encode(try dock.rollbackGroupActivation(id: request["id"] ?? ""))
        case "mcpSnippet":
            let fromRaw = (request["sourceAgent"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let snippet = try dock.mcpSnippet(
                serverName: request["serverName"] ?? "",
                sourceAgent: fromRaw.isEmpty ? nil : fromRaw,
                targetAgent: request["targetAgent"] ?? "",
                scope: (request["scope"] ?? "").isEmpty ? "user" : (request["scope"] ?? "user")
            )
            return try encode(snippet)
        case "previewMCPSync":
            pendingMCPSync = nil
            let targets = (request["targetAgents"] ?? "").split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let req = MCPSyncRequest(
                serverName: request["serverName"] ?? "",
                sourceAgent: request["sourceAgent"] ?? "",
                sourceScope: (request["sourceScope"] ?? "").isEmpty ? "user" : (request["sourceScope"] ?? "user"),
                targetAgents: targets,
                targetScope: (request["targetScope"] ?? "").isEmpty ? "user" : (request["targetScope"] ?? "user"),
                overwrite: request["overwrite"] != "0"
            )
            let plan = try dock.previewMCPSync(req)
            let wrap = SessionMCPSyncPreview(token: UUID().uuidString, plan: plan)
            pendingMCPSync = wrap
            return try encode(wrap)
        case "previewMCPSanitize":
            pendingMCPSync = nil
            let plan = try dock.previewMCPSanitize(
                serverName: request["serverName"] ?? "",
                agentKey: request["agent"] ?? "",
                scope: (request["scope"] ?? "").isEmpty ? "user" : (request["scope"] ?? "user")
            )
            let wrap = SessionMCPSyncPreview(token: UUID().uuidString, plan: plan)
            pendingMCPSync = wrap
            return try encode(wrap)
        case "previewMCPPortReassign":
            pendingMCPSync = nil
            let portVal = (request["port"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let plan = try dock.previewMCPPortReassign(
                serverName: request["serverName"] ?? "",
                agentKey: request["agent"] ?? "",
                scope: (request["scope"] ?? "").isEmpty ? "user" : (request["scope"] ?? "user"),
                newPort: Int(portVal)
            )
            let wrap = SessionMCPSyncPreview(token: UUID().uuidString, plan: plan)
            pendingMCPSync = wrap
            return try encode(wrap)
        case "suggestDescription":
            let comp = (request["competitor"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try encode(try dock.suggestDescriptionBoundary(
                for: request["skillName"] ?? "",
                competitor: comp.isEmpty ? nil : comp
            ))
        case "applyMCPSync":
            guard let current = pendingMCPSync, request["token"] == current.token else {
                throw DockError("MCP 同步预览已过期，请重新预览。")
            }
            pendingMCPSync = nil
            return try encode(try dock.applyMCPSync(current.plan))
        case "rollbackMCPSync":
            return try encode(try dock.rollbackMCPSync(recordId: request["id"] ?? ""))
        case "generateStarterTests":
            return try encode(try dock.generateStarterTests(for: request["skillName"] ?? ""))
        case "saveTestSuite":
            let raw = request["suiteJson"] ?? ""
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let suite = try decoder.decode(SkillTestSuite.self, from: Data(raw.utf8))
            return try encode(try dock.saveTestSuite(suite))
        case "deleteTestSuite":
            try dock.deleteTestSuite(skillName: request["skillName"] ?? "")
            return true
        case "runTests":
            let ag = (request["agent"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try encode(try dock.runTestSuite(skillName: request["skillName"] ?? "", agentKey: ag.isEmpty ? nil : ag))
        case "runAllTests":
            let ag = (request["agent"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try encode(try dock.runAllTestSuites(agentKey: ag.isEmpty ? nil : ag))
        case "saveAgent":
            let agent = CustomAgent(
                key: request["key"] ?? "",
                title: request["title"] ?? "",
                userSkillsPath: request["userPath"] ?? "",
                projectSkillsPath: request["projectPath"],
                executable: request["executable"],
                configPath: request["config"],
                supportsShared: request["supportsShared"] == "1"
            )
            let oldKey = (request["oldKey"] ?? "").isEmpty ? nil : request["oldKey"]
            return try encode(try dock.saveCustomAgent(agent, replacing: oldKey))
        case "removeAgent":
            try dock.removeCustomAgent(key: request["key"] ?? "")
            return true
        case "toggleAgent":
            try dock.setBuiltinAgentEnabled(key: request["key"] ?? "", enabled: request["enabled"] == "1")
            return true
        case "lockSkills":
            let name = (request["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try encode(try dock.lockSkills(names: name.isEmpty ? nil : [name]))
        case "unlockSkill":
            let all = request["all"] == "1"
            let name = (request["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            try dock.unlockSkill(name: all ? nil : name)
            return true
        case "lockedMarkdown":
            return try dock.lockedSnapshot(for: request["name"] ?? "")
        case "rebuildRegistry":
            let dir = (request["repoPath"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !dir.isEmpty else { throw DockError("请指定要重建索引的仓库目录。") }
            return try encode(try dock.buildRegistry(at: URL(fileURLWithPath: dir), name: nil, write: true))
        case "addRemote":
            return try encode(try dock.addRemote(
                name: request["name"] ?? "",
                url: request["url"] ?? "",
                branch: (request["branch"] ?? "").isEmpty ? "main" : (request["branch"] ?? "main")
            ))
        case "removeRemote":
            try dock.removeRemote(idOrName: request["id"] ?? "")
            return true
        case "syncRemote":
            let rawId = (request["id"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try encode(try dock.syncRemote(idOrName: rawId.isEmpty ? nil : rawId))
        case "previewRegistryPull":
            pendingPull = nil
            let skillsRaw = (request["skills"] ?? "").split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let targetLoc = (request["targetLocation"] ?? "").isEmpty
                ? (dock.project != nil ? "project-shared" : "shared")
                : (request["targetLocation"] ?? "shared")
            let plan = try dock.previewRegistryPull(
                remoteIdOrName: request["remoteId"] ?? "",
                skillNames: skillsRaw.isEmpty ? nil : skillsRaw,
                targetLocation: targetLoc,
                adaptIfNeeded: request["adaptIfNeeded"] != "0",
                forceOverwrite: request["forceOverwrite"] == "1"
            )
            let wrap = SessionRegistryPullPreview(token: UUID().uuidString, plans: [plan], isSyncLock: false)
            pendingPull = wrap
            return try encode(wrap)
        case "applyRegistryPull":
            guard let current = pendingPull, request["token"] == current.token else {
                throw DockError("拉取预览已过期，请重新预览。")
            }
            pendingPull = nil
            if current.isSyncLock {
                return try encode(try dock.applyProjectSyncLock(plans: current.plans))
            }
            guard let first = current.plans.first else {
                throw DockError("预览内容为空。")
            }
            return try encode([try dock.applyRegistryPull(first)])
        case "initProjectManifest":
            return try encode(try dock.initProjectManifest(name: request["name"]))
        case "previewSyncLock":
            pendingPull = nil
            let targetLoc = (request["targetLocation"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let plans = try dock.previewProjectSyncLock(
                targetLocation: targetLoc.isEmpty ? nil : targetLoc,
                adaptIfNeeded: request["adaptIfNeeded"] != "0",
                forceOverwrite: request["forceOverwrite"] == "1"
            )
            let wrap = SessionRegistryPullPreview(token: UUID().uuidString, plans: plans, isSyncLock: true)
            pendingPull = wrap
            return try encode(wrap)
        case "savePolicyYAML":
            let parsed = try dock.parsePolicy(yaml: request["yaml"] ?? "")
            let url = try dock.savePolicy(parsed)
            return try encode(["path": url.path])
        case "initPolicy":
            let url = try dock.savePolicy(TeamPolicy())
            return try encode(["path": url.path])
        case "renderPolicy":
            let policy = dock.loadEffectivePolicy()?.policy ?? TeamPolicy()
            return dock.renderPolicyYAML(policy)
        case "initTeamRegistry":
            let dir = (request["path"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !dir.isEmpty else { throw DockError("请指定要初始化的仓库目录路径。") }
            return try encode(try dock.initTeamRegistry(at: URL(fileURLWithPath: dir), name: request["name"] ?? "团队 Skill 私有仓库"))
        case "runCIGate":
            let repoStr = (request["repoPath"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let report = dock.runCIGate(
                strict: request["strict"] != "0",
                agentKey: nil,
                runTests: request["runTests"] != "0",
                repoPath: repoStr.isEmpty ? nil : URL(fileURLWithPath: repoStr)
            )
            return try encode(report)
        case "probeMCP":
            return try encode(dock.probeMCPConnectivity(timeoutSeconds: 2.0))
        case "saveAuditConfig":
            let cfg = AuditConfig(
                enabled: request["enabled"] == "1",
                webhookURL: request["webhookURL"] ?? "",
                authEnvVar: (request["authEnvVar"] ?? "").isEmpty ? "SKILLDOCK_AUDIT_TOKEN" : (request["authEnvVar"] ?? "SKILLDOCK_AUDIT_TOKEN")
            )
            return try encode(try dock.saveAuditConfig(cfg))
        case "refreshAudit":
            let filter = (request["action"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try encode(dock.loadAuditEvents(limit: 200, actionFilter: filter.isEmpty ? nil : filter))
        default:
            throw DockError("操作无效：\(op)")
        }
    }
}
