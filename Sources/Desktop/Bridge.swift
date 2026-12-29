import AppKit
import WebKit
import DockCore

private struct UIPrefs: Codable {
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

private struct Dashboard: Encodable {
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
    var prefs: UIPrefs
    var appVersion: String
    var platform: String
    var releasesURL: String
}

private struct Preview: Encodable {
    let token: String
    let plan: Plan
}

private struct GroupPreviewWrap: Encodable {
    let token: String
    let plan: GroupActivationPlan
}

private struct MCPSyncPreviewWrap: Encodable {
    let token: String
    let plan: MCPSyncPlan
}

private struct RegistryPullPreviewWrap: Encodable {
    let token: String
    let plans: [RegistryPullPlan]
    let isSyncLock: Bool
}

final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    private let worker = DispatchQueue(label: "SkillDock.worker", qos: .userInitiated)
    private var dock = Dock()
    private var inventory: Inventory?
    private var pending: Preview?
    private var pendingGroup: GroupPreviewWrap?
    private var pendingMCPSync: MCPSyncPreviewWrap?
    private var pendingPull: RegistryPullPreviewWrap?
    private var importPath: String?
    private var lastSnapshotSignature: String = ""
    var onThemeChange: ((String) -> Void)?

    override init() {
        super.init()
        let prefs = loadPrefs()
        if let last = prefs.lastProject, !last.isEmpty {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: last, isDirectory: &isDir), isDir.boolValue {
                dock = Dock(project: URL(fileURLWithPath: last))
            }
        }
    }

    private var prefsURL: URL {
        dock.store.appendingPathComponent("ui-prefs.json")
    }

    private func loadPrefs() -> UIPrefs {
        guard let data = try? Data(contentsOf: prefsURL),
              let prefs = try? JSONDecoder().decode(UIPrefs.self, from: data) else {
            return UIPrefs()
        }
        return prefs
    }

    private func writePrefs(_ prefs: UIPrefs) {
        let dir = dock.store
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(prefs) {
            try? data.write(to: prefsURL, options: .atomic)
        }
    }

    private func recordRecentProject(_ path: String) {
        var prefs = loadPrefs()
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

    func currentTheme() -> String {
        loadPrefs().theme ?? "light"
    }

    func registerDroppedImport(path: String) {
        worker.async {
            self.importPath = path
        }
    }

    private func computeDirectorySignature(for scan: Inventory?) -> String {
        guard let scan else { return "" }
        let fm = FileManager.default
        var parts: [String] = []
        for loc in scan.locations {
            let p = loc.path
            guard let attrs = try? fm.attributesOfItem(atPath: p),
                  let mtime = attrs[.modificationDate] as? Date else { continue }
            parts.append("\(p):\(Int(mtime.timeIntervalSince1970))")
            if let children = try? fm.contentsOfDirectory(atPath: p) {
                parts.append("c\(children.count)")
                for child in children.prefix(120) {
                    let md = (p as NSString).appendingPathComponent("\(child)/SKILL.md")
                    if let mdAttrs = try? fm.attributesOfItem(atPath: md),
                       let mdTime = mdAttrs[.modificationDate] as? Date {
                        parts.append("\(child):\(Int(mdTime.timeIntervalSince1970))")
                    }
                }
            }
        }
        return parts.joined(separator: "|")
    }

    func checkExternalChanges(completion: @escaping (Bool) -> Void) {
        worker.async {
            guard !self.lastSnapshotSignature.isEmpty else {
                completion(false)
                return
            }
            let sig = self.computeDirectorySignature(for: self.inventory)
            completion(!sig.isEmpty && sig != self.lastSnapshotSignature)
        }
    }

    func userContentController(_ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let request = message.body as? [String: String],
              let op = request["op"] else { replyHandler(nil, "请求无效"); return }
        let path = request["path"] ?? ""
        switch op {
        case "pickProject", "pickSkill", "pickAgentDir":
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.showsHiddenFiles = true
            panel.message = op == "pickProject" ? "选择项目文件夹" :
                (op == "pickAgentDir" ? "选择该 Agent 的 Skills 目录" : "选择包含 SKILL.md 的文件夹")
            panel.prompt = "选择"
            guard panel.runModal() == .OK, let url = panel.url else { replyHandler("", nil); return }
            worker.async {
                if op == "pickProject" {
                    self.dock = Dock(project: url)
                    self.recordRecentProject(url.path)
                } else if op == "pickSkill" {
                    self.importPath = url.path
                }
                DispatchQueue.main.async { replyHandler(url.path, nil) }
            }
        case "copyText":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
            replyHandler(true, nil)
        case "openFile":
            guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else {
                replyHandler(nil, "此文件尚未创建或无法访问。"); return
            }
            let ok = NSWorkspace.shared.open(URL(fileURLWithPath: path))
            replyHandler(ok, ok ? nil : "未能使用默认应用打开此文件。")
        case "reveal":
            guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else {
                replyHandler(nil, "此位置尚未创建或无法访问。"); return
            }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            replyHandler(true, nil)
        case "openURL":
            let rawURL = request["url"] ?? ""
            guard AppUpdateChecker.isAllowedReleaseURL(rawURL), let url = URL(string: rawURL) else {
                replyHandler(nil, "仅允许打开受信任的 GitHub HTTPS 链接。"); return
            }
            let ok = NSWorkspace.shared.open(url)
            replyHandler(ok, ok ? nil : "未能打开浏览器。")
        case "checkUpdate":
            DispatchQueue.global(qos: .utility).async {
                do {
                    let info = try AppUpdateChecker.checkForUpdates()
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .iso8601
                    let payload = try JSONSerialization.jsonObject(with: encoder.encode(info))
                    DispatchQueue.main.async { replyHandler(payload, nil) }
                } catch {
                    DispatchQueue.main.async { replyHandler(nil, error.localizedDescription) }
                }
            }
        default:
            worker.async {
                do {
                    let value = try self.handle(op, request)
                    DispatchQueue.main.async { replyHandler(value, nil) }
                } catch {
                    DispatchQueue.main.async { replyHandler(nil, error.localizedDescription) }
                }
            }
        }
    }

    private func handle(_ op: String, _ request: [String: String]) throws -> Any {
        func encode<T: Encodable>(_ item: T) throws -> Any {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            return try JSONSerialization.jsonObject(with: encoder.encode(item))
        }
        switch op {
        case "scan", "clearProject", "selectProject":
            if op == "clearProject" {
                dock = Dock()
                recordRecentProject("")
            } else if op == "selectProject" {
                let targetPath = request["path"] ?? ""
                var isDir: ObjCBool = false
                guard !targetPath.isEmpty,
                      FileManager.default.fileExists(atPath: targetPath, isDirectory: &isDir),
                      isDir.boolValue else {
                    throw DockError("该项目目录已不存在或无法访问。")
                }
                dock = Dock(project: URL(fileURLWithPath: targetPath))
                recordRecentProject(targetPath)
            }
            pending = nil
            pendingGroup = nil
            pendingMCPSync = nil
            pendingPull = nil
            let scan = dock.scan()
            inventory = scan
            lastSnapshotSignature = computeDirectorySignature(for: scan)
            var cachedRegs: [String: TeamRegistry] = [:]
            for r in scan.remotes {
                if let reg = dock.loadCachedRegistry(remoteId: r.id) {
                    cachedRegs[r.id] = reg
                }
            }
            var model = Dashboard(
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
                prefs: loadPrefs(),
                appVersion: AppMeta.version,
                platform: AppMeta.platformName,
                releasesURL: AppMeta.releasesPageURL
            )
            do { model.records = try dock.history() }
            catch { model.historyError = error.localizedDescription }
            return try encode(model)
        case "savePrefs":
            var prefs = loadPrefs()
            if let v = request["langMode"] { prefs.langMode = v }
            if let v = request["theme"] {
                prefs.theme = v
                onThemeChange?(v)
            }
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
            guard let entry = inventory?.entries.first(where: { $0.path == request["path"] }) else {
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
            let preview = Preview(token: UUID().uuidString, plan: plan)
            pending = preview
            return try encode(preview)
        case "apply":
            guard let current = pending, request["token"] == current.token else {
                throw DockError("预览已过期，请重新选择。")
            }
            pending = nil
            return try encode(dock.apply(current.plan))

        // Task Groups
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
            let wrap = GroupPreviewWrap(token: UUID().uuidString, plan: plan)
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

        // MCP Redacted Sync, Snippet & In-Place Sanitization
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
            let wrap = MCPSyncPreviewWrap(token: UUID().uuidString, plan: plan)
            pendingMCPSync = wrap
            return try encode(wrap)
        case "previewMCPSanitize":
            pendingMCPSync = nil
            let plan = try dock.previewMCPSanitize(
                serverName: request["serverName"] ?? "",
                agentKey: request["agent"] ?? "",
                scope: (request["scope"] ?? "").isEmpty ? "user" : (request["scope"] ?? "user")
            )
            let wrap = MCPSyncPreviewWrap(token: UUID().uuidString, plan: plan)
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
            let wrap = MCPSyncPreviewWrap(token: UUID().uuidString, plan: plan)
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

        // Test Center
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

        // Agents & Lockfile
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
            let lockfile = try dock.lockSkills(names: name.isEmpty ? nil : [name])
            return try encode(lockfile)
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

        // MARK: V4.0 Team Registry, Manifest/Lock, Policy, CI Gate, Audit & MCP Probe
        case "addRemote":
            let saved = try dock.addRemote(
                name: request["name"] ?? "",
                url: request["url"] ?? "",
                branch: (request["branch"] ?? "").isEmpty ? "main" : (request["branch"] ?? "main")
            )
            return try encode(saved)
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
            let wrap = RegistryPullPreviewWrap(token: UUID().uuidString, plans: [plan], isSyncLock: false)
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
            let wrap = RegistryPullPreviewWrap(token: UUID().uuidString, plans: plans, isSyncLock: true)
            pendingPull = wrap
            return try encode(wrap)
        case "savePolicyYAML":
            let yamlText = request["yaml"] ?? ""
            let parsed = try dock.parsePolicy(yaml: yamlText)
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
        default: throw DockError("操作无效")
        }
    }
}
