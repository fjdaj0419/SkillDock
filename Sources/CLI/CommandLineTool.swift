import Foundation
import DockCore

struct CommandLineTool {
    private let help = """
    SkillDock 1.1  ·  多厂家 Agent Skill 管理
    用法  skilldock <命令> [参数] [--project 目录] [--json]

      scan | check | matrix | agents        盘点、问题、兼容矩阵、已接入 Agent
      show <名称或入口路径>                  来源、链接、依赖和检查依据
      link <来源> --to <位置>               建立共享链接
      copy <来源> --to <位置>               独立安装
      sync <来源> --to <位置>               备份后同步到已有独立副本
      disable <入口> | unlink <入口>        停用入口或解除软链接
      history                              查看操作与快照编号
      restore <编号> | enable <编号>        恢复操作前状态或重新启用
      agent-add <名称> --path <skills目录>  添加自定义 Agent
        [--key 标识] [--project-path 相对路径] [--bin 命令] [--config 配置] [--shared]
      agent-remove <标识>                  移除自定义 Agent
      agent-toggle <标识> --on | --off     启用或隐藏内置 Agent 预设

    来源支持已安装的名称、入口路径、外部 Skill 目录。多版本请使用路径。
    位置支持 shared 及所有已启用 Agent 标识，项目级加 project- 前缀。
    变更命令默认预览，加 --apply 执行。--json 方便脚本读取。
    """

    func run() throws {
        var args = Array(CommandLine.arguments.dropFirst())
        func flag(_ key: String) -> Bool {
            guard let index = args.firstIndex(of: key) else { return false }
            args.remove(at: index)
            return true
        }
        func option(_ key: String) throws -> String? {
            guard let index = args.firstIndex(of: key) else { return nil }
            args.remove(at: index)
            guard index < args.count else { throw DockError("缺少 \(key) 参数") }
            return args.remove(at: index)
        }
        if args.isEmpty || flag("--help") || flag("-h") { print(help); return }
        if flag("--version") { print("SkillDock 1.1.0"); return }
        let json = flag("--json")
        let apply = flag("--apply")
        let supportsShared = flag("--shared")
        let turnOn = flag("--on")
        let turnOff = flag("--off")
        let project = try option("--project").map { URL(fileURLWithPath: $0) }
        if let project, (try? project.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
            throw DockError("项目路径无效，\(project.path)")
        }
        let target = try option("--to") ?? ""
        let userPath = try option("--path")
        let agentKey = try option("--key") ?? ""
        let projectRel = try option("--project-path")
        let bin = try option("--bin")
        let cfg = try option("--config")
        let dock = Dock(project: project)
        guard let action = args.first else { throw DockError(help) }
        args.removeFirst()
        func output<T: Encodable>(_ value: T) throws {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(value), as: UTF8.self))
        }
        if action == "agent-add" {
            guard args.count == 1, let userPath else { throw DockError(help) }
            let saved = try dock.saveCustomAgent(CustomAgent(
                key: agentKey, title: args[0], userSkillsPath: userPath,
                projectSkillsPath: projectRel, executable: bin, configPath: cfg,
                supportsShared: supportsShared
            ))
            if json { try output(saved) }
            else { print("已添加 Agent：", saved.key, saved.title, saved.userPath) }
            return
        }
        if action == "agent-remove" {
            guard args.count == 1 else { throw DockError(help) }
            try dock.removeCustomAgent(key: args[0])
            if json { try output(["removed": args[0]]) }
            else { print("已移除自定义 Agent：", args[0]) }
            return
        }
        if action == "agent-toggle" {
            struct ToggleResult: Encodable { let key: String; let enabled: Bool }
            guard args.count == 1, turnOn != turnOff else { throw DockError("请指定 --on 或 --off。") }
            try dock.setBuiltinAgentEnabled(key: args[0], enabled: turnOn)
            if json { try output(ToggleResult(key: args[0], enabled: turnOn)) }
            else { print(turnOn ? "已启用" : "已隐藏", args[0]) }
            return
        }
        if action == "history" {
            let records = try dock.history()
            if json { try output(records); return }
            for record in records {
                print(record.id, record.plan.request.action, record.plan.destination, record.state, record.message)
            }
            if records.isEmpty { print("暂无操作记录") }
            return
        }
        let scan = dock.scan()
        if ["scan", "check", "agents", "matrix"].contains(action) {
            guard args.isEmpty else { throw DockError(help) }
            if json { try output(scan); return }
            if action == "agents" {
                for agent in scan.catalog {
                    let state = agent.enabled ? "已启用" : (agent.detected ? "已检测·未启用" : "未检测到")
                    let kind = agent.builtin ? "内置" : "自定义"
                    print("\(agent.key)\t\(agent.title)\t\(kind)\t\(state)\t\(agent.userPath)\t\(agent.executable ?? "未找到命令")")
                }
                for root in scan.locations { print(root.key, root.path, root.status, root.issue ?? "") }
                return
            }
            if action == "matrix" {
                print((["Skill"] + scan.agents.map(\.shortTitle) + ["加载", "执行"]).joined(separator: "\t"))
            }
            for skill in scan.skills {
                switch action {
                case "matrix":
                    print(([skill.name] + scan.agents.map { skill.checks[$0.key]?.status ?? "无入口" } +
                           ["待验证", "待验证"]).joined(separator: "\t"))
                case "check":
                    for issue in skill.issues { print(skill.name, issue.kind, issue.detail, issue.advice) }
                default:
                    print("\(skill.name)\t\(skill.relation)\t\(skill.entries.map(\.root).joined(separator: ", "))")
                }
            }
            for root in scan.locations where root.issue != nil { print(root.path, root.issue ?? "") }
            print("\(scan.skills.count) 个名称 · \(scan.entries.count) 个入口 · \(scan.agents.count) 个 Agent · \(scan.skills.filter { !$0.issues.isEmpty }.count) 个待检查")
            return
        }
        guard args.count == 1, let input = args.first else { throw DockError(help) }
        let path = URL(fileURLWithPath: input).entryURL.path
        let skill = scan.skills.first { $0.name == input || $0.entries.contains { $0.path == path } }
        if action == "show" {
            guard let skill else { throw DockError("未找到 Skill，\(input)") }
            try output(skill)
            return
        }
        var source = path
        if ["restore", "enable"].contains(action) {
            source = input
        } else if let skill, skill.name == input {
            if skill.entries.count > 1 && (skill.sources > 1 || ["disable", "unlink"].contains(action)) {
                throw DockError("存在多个入口，请指定路径。\n" + skill.entries.map(\.path).joined(separator: "\n"))
            }
            source = skill.entries[0].path
        }
        let plan = try dock.preview(Request(action, source: source, target: target))
        if apply {
            let record = try dock.apply(plan)
            if json { try output(record) }
            else { print(record.message, plan.destination, "\n记录编号", record.id) }
        } else if json {
            try output(plan)
        } else {
            print("预览", action, plan.name, "\n来源", source, "\n目标", plan.destination, "\n" + plan.details)
            for item in plan.related { print("关联入口", item) }
            for warning in plan.warnings { print("注意", warning) }
            print("核对后加 --apply 执行。")
        }
    }
}
