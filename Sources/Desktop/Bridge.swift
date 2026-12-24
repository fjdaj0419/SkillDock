import AppKit
import WebKit
import DockCore

private struct Dashboard: Encodable {
    var inventory: Inventory
    var records: [Record]
    var historyError: String?
    var store: String
}

private struct Preview: Encodable {
    let token: String
    let plan: Plan
}

final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    private let worker = DispatchQueue(label: "SkillDock.worker", qos: .userInitiated)
    private var dock = Dock()
    private var inventory: Inventory?
    private var pending: Preview?
    private var importPath: String?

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
                if op == "pickProject" { self.dock = Dock(project: url) }
                else if op == "pickSkill" { self.importPath = url.path }
                DispatchQueue.main.async { replyHandler(url.path, nil) }
            }
        case "copyText":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
            replyHandler(true, nil)
        case "reveal":
            guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else {
                replyHandler(nil, "此位置尚未创建或无法访问。"); return
            }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            replyHandler(true, nil)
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
        case "scan", "clearProject":
            if op == "clearProject" { dock = Dock() }
            pending = nil
            let scan = dock.scan()
            inventory = scan
            var model = Dashboard(inventory: scan, records: [], store: dock.store.path)
            do { model.records = try dock.history() }
            catch { model.historyError = error.localizedDescription }
            return try encode(model)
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
        default: throw DockError("操作无效")
        }
    }
}
