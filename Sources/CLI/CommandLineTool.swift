import Foundation
import DockCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(ucrt)
import ucrt
#endif

struct CommandLineTool {
    private let help = """
    SkillDock 4.0  ·  跨 Agent Skill 团队治理、私有仓库同步与 MCP 诊断服务平台
    用法  skilldock <命令> [参数] [--project 目录] [--json]

      ui [--port 端口] [--no-open]          启动本地图形界面（支持 Windows / Linux / macOS）
      scan | check | matrix | agents        盘点、问题、三层兼容矩阵、已接入 Agent
      budget [--agent 标识]                 上下文与描述预算估算、截断风险与重型 Skill 排行
      overlap                               功能重叠分析、触发竞争对与重叠簇建议
      groups | group-suggest                查看项目/任务分组或生成智能推荐分组
      group-save <名称> --skills s1,s2      保存分组 [--id] [--desc] [--agents] [--scope global|project]
      group-remove <分组ID>                 删除任务分组
      group-activate <分组ID> --to <位置>   按需切换分组 [--additive|--exclusive] [--no-adapt] [--apply]
      group-history | group-rollback <编号> 查看分组切换记录或一键回滚整组变更
      mcp                                   盘点跨 Agent MCP 配置与密钥/冲突核对
      mcp-probe [--timeout 秒]              探测已启用 MCP 服务连通性与启动命令可用性
      mcp-serve [--read-only]               以 stdio JSON-RPC 2.0 对外提供 MCP 诊断服务
      mcp-sync <服务> --from <源> --to <目标,...>
                                            跨格式脱敏同步 MCP [--scope] [--target-scope] [--no-overwrite] [--apply]
      mcp-sanitize <服务> --agent <Agent>   原地将明文密钥替换为 ${ENV} 引用 [--scope] [--apply]
      mcp-reassign-port <服务> --agent <Agent>
                                            为冲突的 MCP 自动分配空闲端口 [--scope] [--apply]
      mcp-snippet <服务> --to <Agent>       生成目标 Agent 格式的脱敏配置片段 [--from 源] [--scope]
      mcp-history | mcp-rollback <编号>     查看 MCP 同步快照或按 Agent 单独回滚
      remote-add <名称> <仓库URL>           订阅团队私有 Git 仓库 [--branch main]
      remote-list | remote-remove <名称>    查看或移除团队私有源
      remote-sync [名称]                    拉取/更新私有源缓存并校验索引
      registry-init <目录> [--name 名称]    初始化私有仓库结构（policy/CODEOWNERS/CI/registry）
      registry-build <目录> [--write]       生成/更新带 SHA-256 指纹的 registry.json
      registry-status-set <目录> <Skill> --status active|deprecated|yanked [--message] [--replacement]
      pull [Skill|--all] --remote <名称>    从团队源预览/拉取 [--to 位置] [--no-adapt] [--force] [--apply]
      manifest-init [--name 名称]           生成项目级 skilldock.manifest.json
      sync-lock [--to 位置] [--force] [--apply]
                                            按项目清单/锁文件对齐团队 Skill 并更新 skilldock.lock.json
      policy-check [--strict]               评估团队权限与安全策略（policy.yaml）合规性
      policy-init [--dir 目录]              生成默认 policy.yaml 模板
      audit [数量] [--action 类型]          查看追加式脱敏审计日志（audit.jsonl）
      audit-config [--webhook URL] [--auth-env VAR] [--on|--off]
      ci-gate [--strict] [--agent 标识] [--no-tests] [--format text|json|markdown|sarif] [--repo 目录]
      test-init <名称>                      为 Skill 自动生成正向/反向/边界/执行回归测试集
      test-list [名称]                      查看已保存的测试集与最近验证状态（含过期标记）
      test-run [名称 | --all] [--agent 标识] [--strict]
                                            执行加载验证、触发竞争模拟与隔离脚本回归测试
      conflicts | capabilities | caps       冲突分析 / 查看各 Agent 平台能力画像数据库
      show <名称或入口路径>                  来源、链接、依赖、预算、安全与验证依据
      link | copy | sync | adapt <来源> --to <位置>
      fix <入口路径>                        预览/应用格式、脱敏、路径与脚本保护辅助修复
      relink <失效软链> --to <目标目录>     将失效软链接重新指向新的源目录
      fix-license <入口路径> --to <许可证>  写入或更新 license 字段
      disable <入口> | unlink <入口>        停用入口或解除软链接
      lock [名称] | unlock <名称|--all> | verify [--strict] | lock-diff <名称>
      history | restore <编号> | enable <编号>
      agent-add <名称> --path <skills目录>  添加自定义 Agent
      agent-remove <标识> | agent-toggle <标识> --on | --off

    变更与同步命令默认预览，加 --apply 执行。--json 方便脚本与自动化读取。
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
        if flag("--version") { print("SkillDock \(AppMeta.version)"); return }
        let json = flag("--json")
        let apply = flag("--apply")
        let supportsShared = flag("--shared")
        let turnOn = flag("--on")
        let turnOff = flag("--off")
        let allFlag = flag("--all")
        let strict = flag("--strict")
        let additive = flag("--additive")
        let exclusive = flag("--exclusive")
        let noAdapt = flag("--no-adapt")
        let noOverwrite = flag("--no-overwrite")
        let forceFlag = flag("--force")
        let readOnlyFlag = flag("--read-only")
        let noTestsFlag = flag("--no-tests")
        let writeFlag = flag("--write")
        let noOpenFlag = flag("--no-open")
        let portOpt = try option("--port").flatMap(UInt16.init) ?? 0
        let interfaceOpt = try option("--interface")
        let project = try option("--project").map { URL(fileURLWithPath: $0) }
        if let project, (try? project.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
            throw DockError("项目路径无效，\(project.path)")
        }
        let target = try option("--to") ?? ""
        let fromAgent = try option("--from") ?? ""
        let agentFilter = try option("--agent")
        let userPath = try option("--path")
        let agentKey = try option("--key") ?? ""
        let projectRel = try option("--project-path")
        let bin = try option("--bin")
        let cfg = try option("--config")
        let skillsOpt = try option("--skills")
        let agentsOpt = try option("--agents")
        let descOpt = try option("--desc") ?? ""
        let idOpt = try option("--id") ?? ""
        let scopeOpt = try option("--scope")
        let targetScopeOpt = try option("--target-scope")
        let branchOpt = try option("--branch") ?? "main"
        let remoteOpt = try option("--remote") ?? ""
        let statusOpt = try option("--status") ?? ""
        let messageOpt = try option("--message")
        let replacementOpt = try option("--replacement")
        let formatOpt = try option("--format") ?? (json ? "json" : "text")
        let repoOpt = try option("--repo")
        let nameOpt = try option("--name")
        let actionOpt = try option("--action")
        let webhookOpt = try option("--webhook")
        let authEnvOpt = try option("--auth-env")
        let dirOpt = try option("--dir")
        let timeoutOpt = try option("--timeout").flatMap(Double.init) ?? 2.0
        let dock = Dock(project: project)
        guard let action = args.first else { throw DockError(help) }
        args.removeFirst()

        func output<T: Encodable>(_ value: T) throws {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(value), as: UTF8.self))
        }

        // MARK: Cross-Platform Local Web UI
        if action == "ui" {
            guard let uiDir = SkillDockWebUI.locateInterfaceDirectory(override: interfaceOpt) else {
                throw DockError("未找到 Interface/ 界面目录（可通过 --interface <目录> 指定）。")
            }
            let server = SkillDockWebUI(interfaceDir: uiDir, project: project)
            try server.serve(preferredPort: portOpt, openBrowser: !noOpenFlag)
            return
        }

        // MARK: V4.0 Team Governance, Registry, Policy, Audit, CI Gate & MCP Server Commands
        if action == "mcp-serve" {
            let server = SkillDockMCPServer(dock: dock, readOnly: readOnlyFlag)
            server.serveStdio()
            return
        }
        if action == "mcp-probe" {
            let results = dock.probeMCPConnectivity(timeoutSeconds: timeoutOpt)
            if json { try output(results); return }
            if results.isEmpty { print("当前无已启用的 MCP 服务可供探测。"); return }
            for r in results {
                print("[\(r.reachable ? "通" : "不通")] \(r.serverName) @ \(r.agentTitle) (\(r.transport)) · \(r.latencyMs)ms — \(r.detail)")
            }
            return
        }
        if action == "remote-add" {
            guard args.count == 2 else { throw DockError("用法：skilldock remote-add <名称> <仓库URL> [--branch main]") }
            let saved = try dock.addRemote(name: args[0], url: args[1], branch: branchOpt)
            if json { try output(saved) }
            else { print("已订阅团队源：\(saved.name) (\(saved.id)) → \(saved.url) [\(saved.branch)]") }
            return
        }
        if action == "remote-list" {
            let remotes = dock.loadRemotes()
            if json { try output(remotes); return }
            if remotes.isEmpty { print("尚未订阅任何团队私有源（使用 remote-add 添加）。"); return }
            for r in remotes {
                let err = r.lastError.map { " · 异常: \($0)" } ?? ""
                print("\(r.id)\t\(r.name)\t\(r.branch)\t\(r.skillCount) Skill\t\(r.lastCommit ?? "未同步")\t\(r.url)\(err)")
            }
            return
        }
        if action == "remote-remove" {
            guard args.count == 1 else { throw DockError("用法：skilldock remote-remove <名称或ID>") }
            try dock.removeRemote(idOrName: args[0])
            if json { try output(["removed": args[0]]) }
            else { print("已移除团队源：", args[0]) }
            return
        }
        if action == "remote-sync" {
            let synced = try dock.syncRemote(idOrName: args.first)
            if json { try output(synced); return }
            for r in synced {
                print("已同步团队源：\(r.name) · \(r.skillCount) 个 Skill · commit \(r.lastCommit ?? "-")")
            }
            return
        }
        if action == "registry-init" {
            guard args.count == 1 else { throw DockError("用法：skilldock registry-init <目录> [--name 名称]") }
            let created = try dock.initTeamRegistry(at: URL(fileURLWithPath: args[0]), name: nameOpt ?? "团队 Skill 私有仓库")
            if json { try output(["created": created]) }
            else {
                print("已初始化团队私有仓库结构（共生成 \(created.count) 个文件）：")
                for p in created { print("  · \(p)") }
            }
            return
        }
        if action == "registry-build" {
            guard args.count == 1 else { throw DockError("用法：skilldock registry-build <仓库目录> [--name 名称] [--write]") }
            let shouldWrite = writeFlag || !json
            let reg = try dock.buildRegistry(at: URL(fileURLWithPath: args[0]), name: nameOpt, write: shouldWrite)
            if json { try output(reg); return }
            print("已生成索引 registry.json：\(reg.registryName) · \(reg.skills.count) 个 Skill · \(reg.bundles.count) 个分组 · \(reg.mcpTemplates.count) 个脱敏 MCP 模板")
            return
        }
        if action == "registry-status-set" {
            guard args.count == 2, !statusOpt.isEmpty else {
                throw DockError("用法：skilldock registry-status-set <仓库目录> <Skill名> --status active|deprecated|yanked [--message 说明] [--replacement 替代Skill]")
            }
            let updated = try dock.setRegistrySkillStatus(
                at: URL(fileURLWithPath: args[0]),
                skillName: args[1],
                status: statusOpt,
                message: messageOpt,
                replacement: replacementOpt
            )
            if json { try output(updated) }
            else { print("已更新「\(updated.name)」状态为 \(updated.status)") }
            return
        }
        if action == "pull" {
            let remoteRef = remoteOpt.isEmpty ? (dock.loadRemotes().first?.id ?? "") : remoteOpt
            guard !remoteRef.isEmpty else { throw DockError("请先通过 remote-add 订阅团队源，或用 --remote 指定。") }
            let skillNames = (allFlag || args.isEmpty) ? nil : args
            let destLoc = target.isEmpty ? (dock.project != nil ? "project-shared" : "shared") : target
            let plan = try dock.previewRegistryPull(
                remoteIdOrName: remoteRef,
                skillNames: skillNames,
                targetLocation: destLoc,
                adaptIfNeeded: !noAdapt,
                forceOverwrite: forceFlag
            )
            if apply {
                let res = try dock.applyRegistryPull(plan)
                if json { try output(res) }
                else {
                    print(res.message)
                    for b in res.blocked { print("  [拦截] \(b)") }
                    for e in res.errors { print("  [冲突/失败] \(e)") }
                    if let lockPath = res.updatedLockPath { print("已更新项目锁：\(lockPath)") }
                }
                if !res.blocked.isEmpty || !res.errors.isEmpty { exit(1) }
            } else if json {
                try output(plan)
            } else {
                print("团队源拉取预览：\(plan.remoteName) → \(plan.targetLocation)（安装 \(plan.installCount) / 升级 \(plan.upgradeCount) / 拦截 \(plan.blockedCount) / 冲突 \(plan.conflictCount)）")
                for it in plan.items {
                    print("  [\(it.action)] \(it.skillName) (v\(it.registryVersion)) — \(it.reason)")
                    for w in it.warnings { print("    注意：\(w)") }
                }
                print("核对后加 --apply 执行（自动校验 SHA-256 与策略，并支持一键回滚）。")
            }
            return
        }
        if action == "manifest-init" {
            let manifest = try dock.initProjectManifest(name: nameOpt)
            if json { try output(manifest) }
            else { print("已生成项目清单 skilldock.manifest.json（\(manifest.remotes.count) 个源，\(manifest.skills.count) 个 Skill）") }
            return
        }
        if action == "sync-lock" {
            let plans = try dock.previewProjectSyncLock(
                targetLocation: target.isEmpty ? nil : target,
                adaptIfNeeded: !noAdapt,
                forceOverwrite: forceFlag
            )
            if apply {
                let results = try dock.applyProjectSyncLock(plans: plans)
                if json { try output(results) }
                else {
                    for r in results { print(r.message) }
                }
                if results.contains(where: { !$0.blocked.isEmpty || !$0.errors.isEmpty }) { exit(1) }
            } else if json {
                try output(plans)
            } else {
                for p in plans {
                    print("项目锁对齐预览：\(p.remoteName) → \(p.targetLocation)（安装 \(p.installCount) / 升级 \(p.upgradeCount) / 拦截 \(p.blockedCount) / 冲突 \(p.conflictCount)）")
                    for it in p.items { print("  [\(it.action)] \(it.skillName) — \(it.reason)") }
                }
                print("核对后加 --apply 执行。")
            }
            return
        }
        if action == "policy-init" {
            let dest = dirOpt.map { URL(fileURLWithPath: $0).appendingPathComponent("policy.yaml") }
            let saved = try dock.savePolicy(TeamPolicy(), to: dest)
            if json { try output(["path": saved.path]) }
            else { print("已生成默认策略文件：", saved.path) }
            return
        }
        if action == "policy-check" {
            let inv = dock.scan()
            if json { try output(inv.policy) }
            else {
                print(inv.policy.summary)
                if let src = inv.policy.sourcePath { print("策略来源：\(src)") }
                for v in inv.policy.violations {
                    print("  [\(v.severity.uppercased())][\(v.rule)] \(v.target)：\(v.detail)")
                    print("    建议：\(v.advice)")
                }
            }
            if strict && !inv.policy.passed { exit(1) }
            return
        }
        if action == "audit" {
            let limit = args.first.flatMap(Int.init) ?? 50
            let events = dock.loadAuditEvents(limit: limit, actionFilter: actionOpt)
            if json { try output(events); return }
            if events.isEmpty { print("暂无审计记录。"); return }
            for e in events {
                let ts = ISO8601DateFormatter().string(from: e.timestamp)
                print("\(ts)\t[\(e.outcome)]\t\(e.actor)@\(e.device)\t\(e.action)\t\(e.target)\t\(e.detail)")
            }
            return
        }
        if action == "audit-config" {
            var current = dock.loadAuditConfig()
            if let webhookOpt { current.webhookURL = webhookOpt }
            if let authEnvOpt { current.authEnvVar = authEnvOpt }
            if turnOn { current.enabled = true }
            if turnOff { current.enabled = false }
            let saved = try dock.saveAuditConfig(current)
            if json { try output(saved) }
            else { print("审计配置：enabled=\(saved.enabled) webhook=\(saved.webhookURL.isEmpty ? "-" : saved.webhookURL) authEnv=\(saved.authEnvVar)") }
            return
        }
        if action == "ci-gate" {
            let report = dock.runCIGate(
                strict: strict,
                agentKey: agentFilter,
                runTests: !noTestsFlag,
                repoPath: repoOpt.map { URL(fileURLWithPath: $0) }
            )
            switch formatOpt.lowercased() {
            case "json":
                try output(report)
            case "markdown", "md":
                print(report.markdown)
            case "sarif":
                print(report.sarif)
            default:
                print(report.markdown)
            }
            if strict && !report.passed { exit(1) }
            return
        }

        // MARK: Agent & History & Lock Commands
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
        if action == "lock" {
            let names = args.isEmpty ? nil : args
            let lockfile = try dock.lockSkills(names: names)
            if json { try output(lockfile); return }
            print("已锁定 \(lockfile.skills.count) 个 Skill → \(dock.lockfileURL.path)")
            return
        }
        if action == "unlock" {
            if allFlag {
                try dock.unlockSkill(name: nil)
                if json { try output(["cleared": true]) }
                else { print("已清空版本锁文件。") }
                return
            }
            guard args.count == 1 else { throw DockError("请指定要解除锁定的 Skill 名称，或使用 --all。") }
            try dock.unlockSkill(name: args[0])
            if json { try output(["unlocked": args[0]]) }
            else { print("已解除锁定：", args[0]) }
            return
        }

        // MARK: V3.0 Group Commands
        if action == "group-save" {
            guard args.count == 1, let skillsOpt else { throw DockError("用法：skilldock group-save <名称> --skills s1,s2 [--desc 说明] [--scope global|project]") }
            let skillsList = skillsOpt.split(separator: ",").map(String.init)
            let agentsList = (agentsOpt ?? "").split(separator: ",").map(String.init)
            let scope = scopeOpt ?? (project != nil ? "project" : "global")
            let saved = try dock.saveGroup(SkillGroup(
                id: idOpt, name: args[0], description: descOpt, scope: scope,
                skills: skillsList, targetAgents: agentsList
            ))
            if json { try output(saved) }
            else { print("已保存分组：\(saved.id) (\(saved.name)) · \(saved.scope) · \(saved.skills.count) 个 Skill") }
            return
        }
        if action == "group-remove" {
            guard args.count == 1 else { throw DockError("请指定要删除的分组 ID。") }
            try dock.deleteGroup(id: args[0])
            if json { try output(["removed": args[0]]) }
            else { print("已删除分组：", args[0]) }
            return
        }
        if action == "group-history" {
            let list = dock.groupHistory()
            if json { try output(list); return }
            if list.isEmpty { print("暂无分组切换记录"); return }
            for r in list {
                print("\(r.id)\t\(r.groupName)\t\(r.targetLocation)\t\(r.mode)\t\(r.state)\t\(r.message)")
            }
            return
        }
        if action == "group-rollback" {
            guard args.count == 1 else { throw DockError("请指定要回滚的分组切换记录编号。") }
            let rec = try dock.rollbackGroupActivation(id: args[0])
            if json { try output(rec) }
            else { print(rec.message) }
            return
        }
        if action == "group-activate" {
            guard args.count == 1, !target.isEmpty else {
                throw DockError("用法：skilldock group-activate <分组ID> --to <位置> [--additive|--exclusive] [--apply]")
            }
            let mode = additive ? "additive" : (exclusive ? "exclusive" : "exclusive")
            let req = GroupActivationRequest(groupId: args[0], targetLocation: target, mode: mode, adaptIfNeeded: !noAdapt)
            let plan = try dock.previewGroupActivation(req)
            if apply {
                let rec = try dock.applyGroupActivation(plan)
                if json { try output(rec) }
                else { print(rec.message, "\n切换记录编号", rec.id) }
            } else if json {
                try output(plan)
            } else {
                print("分组切换预览：\(plan.groupName) → \(plan.locationTitle)（\(mode == "exclusive" ? "独占切换" : "增量启用")）")
                print("数量变化：\(plan.beforeCount) → \(plan.afterCount) · 描述字符：\(plan.beforeDescriptionChars) → \(plan.afterDescriptionChars) · 总估算 Token：\(plan.beforeTotalTokens) → \(plan.afterTotalTokens)")
                for step in plan.steps {
                    print("  [\(step.request.action)] \(step.name) → \(step.destination)")
                }
                for w in plan.warnings { print("注意：\(w)") }
                print("核对后加 --apply 执行。")
            }
            return
        }

        // MARK: V3.0 MCP Sync Commands
        if action == "mcp-history" {
            let list = dock.mcpSyncHistory()
            if json { try output(list); return }
            if list.isEmpty { print("暂无 MCP 同步记录"); return }
            for r in list {
                print("\(r.id)\t\(r.serverName)\t\(r.sourceAgent)→\(r.targetAgent)\t\(r.targetFormat)\t\(r.state)\t\(r.targetPath)")
            }
            return
        }
        if action == "mcp-rollback" {
            guard args.count == 1 else { throw DockError("请指定要回滚的 MCP 同步记录编号。") }
            let rec = try dock.rollbackMCPSync(recordId: args[0])
            if json { try output(rec) }
            else { print(rec.message, rec.targetPath) }
            return
        }
        if action == "mcp-snippet" {
            guard args.count == 1, !target.isEmpty else {
                throw DockError("用法：skilldock mcp-snippet <服务名> [--from 源Agent] --to <目标Agent> [--scope user|project]")
            }
            let snip = try dock.mcpSnippet(
                serverName: args[0],
                sourceAgent: fromAgent.isEmpty ? nil : fromAgent,
                targetAgent: target,
                scope: scopeOpt ?? "user"
            )
            if json { try output(snip); return }
            print("目标 Agent：\(snip.targetAgentTitle) (\(snip.targetFormat.uppercased()))")
            print("配置文件：\(snip.targetPath)")
            print("说明：\(snip.note)")
            if !snip.redactedSecrets.isEmpty { print("已脱敏：\(snip.redactedSecrets.joined(separator: "、"))") }
            print("\n\(snip.snippet)")
            return
        }
        if action == "lock-diff" {
            guard args.count == 1 else { throw DockError("用法：skilldock lock-diff <Skill 名称>") }
            let snap = try dock.lockedSnapshot(for: args[0])
            let scan = dock.scan()
            guard let skill = scan.skills.first(where: { $0.name == args[0] }),
                  let primary = skill.entries.first(where: { !$0.digest.isEmpty }) else {
                throw DockError("未找到当前已安装的 Skill：\(args[0])")
            }
            let current = try dock.markdown(primary)
            if json {
                struct LockDiffPayload: Encodable {
                    let name: String
                    let locked: String
                    let current: String
                    let changed: Bool
                }
                try output(LockDiffPayload(name: args[0], locked: snap, current: current, changed: snap != current))
            } else if snap == current {
                print("「\(args[0])」的 SKILL.md 与锁定快照一致（可能是附带文件或权限发生漂移）。")
            } else {
                print("--- locked:\(args[0])/SKILL.md\n+++ current:\(args[0])/SKILL.md")
                let oldLines = snap.components(separatedBy: "\n")
                let newLines = current.components(separatedBy: "\n")
                let maxN = max(oldLines.count, newLines.count)
                for idx in 0..<maxN {
                    let a = idx < oldLines.count ? oldLines[idx] : nil
                    let b = idx < newLines.count ? newLines[idx] : nil
                    if a != b {
                        if let a { print("-\(idx + 1): \(a)") }
                        if let b { print("+\(idx + 1): \(b)") }
                    }
                }
            }
            return
        }
        if action == "mcp-reassign-port" {
            let ag = agentFilter ?? target
            guard args.count == 1, !ag.isEmpty else {
                throw DockError("用法：skilldock mcp-reassign-port <服务名> --agent <Agent> [--scope user|project] [--apply]")
            }
            let plan = try dock.previewMCPPortReassign(serverName: args[0], agentKey: ag, scope: scopeOpt ?? "user")
            if apply {
                let recs = try dock.applyMCPSync(plan)
                if json { try output(recs) }
                else {
                    for r in recs { print("[\(r.state)] \(r.targetAgentTitle) → \(r.targetPath) · \(r.message) · 回滚编号 \(r.id)") }
                }
            } else if json {
                try output(plan)
            } else {
                print("MCP 端口重分配预览：\(plan.canonical.name)")
                for w in plan.warnings { print("说明：\(w)") }
                for t in plan.targets {
                    print("→ \(t.targetAgentTitle) [\(t.targetFormat.uppercased())] \(t.targetPath)")
                    print("\n\(t.renderedSnippet)\n")
                }
                print("核对后加 --apply 执行（自动备份，可随时用 mcp-rollback 回滚）。")
            }
            return
        }
        if action == "mcp-sanitize" {
            let ag = agentFilter ?? target
            guard args.count == 1, !ag.isEmpty else {
                throw DockError("用法：skilldock mcp-sanitize <服务名> --agent <Agent> [--scope user|project] [--apply]")
            }
            let plan = try dock.previewMCPSanitize(serverName: args[0], agentKey: ag, scope: scopeOpt ?? "user")
            if apply {
                let recs = try dock.applyMCPSync(plan)
                if json { try output(recs) }
                else {
                    for r in recs { print("[\(r.state)] \(r.targetAgentTitle) → \(r.targetPath) · \(r.message) · 回滚编号 \(r.id)") }
                }
            } else if json {
                try output(plan)
            } else {
                print("MCP 原地脱敏预览：\(plan.canonical.name)")
                for w in plan.warnings { print("脱敏项：\(w)") }
                for t in plan.targets {
                    print("→ \(t.targetAgentTitle) [\(t.targetFormat.uppercased())] \(t.targetPath)")
                    print("\n\(t.renderedSnippet)\n")
                }
                print("核对后加 --apply 执行（自动备份原文件，可随时用 mcp-rollback 回滚）。")
            }
            return
        }
        if action == "mcp-sync" {
            guard args.count == 1, !fromAgent.isEmpty, !target.isEmpty else {
                throw DockError("用法：skilldock mcp-sync <服务名> --from <源Agent> --to <目标Agent1,目标Agent2> [--apply]")
            }
            let targets = target.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let srcScope = scopeOpt ?? "user"
            let dstScope = targetScopeOpt ?? srcScope
            let req = MCPSyncRequest(
                serverName: args[0], sourceAgent: fromAgent, sourceScope: srcScope,
                targetAgents: targets, targetScope: dstScope, overwrite: !noOverwrite
            )
            let plan = try dock.previewMCPSync(req)
            if apply {
                let records = try dock.applyMCPSync(plan)
                if json { try output(records) }
                else {
                    for r in records {
                        print("[\(r.state)] \(r.targetAgentTitle) (\(r.targetFormat.uppercased())) → \(r.targetPath)")
                        print("  \(r.message) · 回滚编号 \(r.id)")
                    }
                }
            } else if json {
                try output(plan)
            } else {
                print("MCP 脱敏同步预览：\(plan.canonical.name)（\(plan.canonical.transport)）")
                for w in plan.warnings { print("安全提醒：\(w)") }
                for t in plan.targets {
                    print("→ \(t.targetAgentTitle) [\(t.targetFormat.uppercased())] \(t.targetPath)")
                    print("  \(t.preservedKeysNote)")
                    print("  热重载：\(t.hotReloadHint)")
                    for tw in t.warnings { print("  注意：\(tw)") }
                }
                print("核对后加 --apply 执行（自动备份原文件并支持按 Agent 单独回滚）。")
            }
            return
        }

        // MARK: V3.0 Test Center Commands
        if action == "test-init" {
            guard args.count == 1 else { throw DockError("用法：skilldock test-init <Skill 名称>") }
            let suite = try dock.generateStarterTests(for: args[0])
            if json { try output(suite) }
            else {
                print("已为「\(suite.skillName)」生成 \(suite.cases.count) 条测试集：")
                for c in suite.cases { print("  [\(c.kind)] \(c.title)") }
            }
            return
        }
        if action == "test-run" {
            if allFlag || args.isEmpty {
                let runs = try dock.runAllTestSuites(agentKey: agentFilter)
                if json { try output(runs) }
                else {
                    for r in runs {
                        print("[\(r.overallStatus)] \(r.skillName) @ \(r.agentTitle) · 加载:\(r.loadingStatus) · 用例:\(r.passedCount)/\(r.caseResults.count) (\(r.durationMs)ms)")
                    }
                    let failed = runs.filter { $0.overallStatus != "通过" }.count
                    print("回归汇总：共运行 \(runs.count) 组测试 · \(runs.count - failed) 通过 · \(failed) 异常")
                }
                if strict && runs.contains(where: { $0.overallStatus != "通过" }) {
                    throw DockError("回归测试存在失败项。")
                }
                return
            }
            guard args.count == 1 else { throw DockError("用法：skilldock test-run <Skill 名称 | --all> [--agent 标识]") }
            let run = try dock.runTestSuite(skillName: args[0], agentKey: agentFilter)
            if json { try output(run) }
            else {
                print("测试验证报告：\(run.skillName) @ \(run.agentTitle)\(run.agentVersion.map { " (v\($0))" } ?? "") · 结论：\(run.overallStatus)")
                print("加载验证：\(run.loadingStatus)")
                for ev in run.loadingEvidence { print("  · \(ev)") }
                for c in run.caseResults {
                    print("  [\(c.passed ? "PASS" : "FAIL")][\(c.kind)] \(c.title) — \(c.detail)")
                }
            }
            if strict && run.overallStatus != "通过" {
                throw DockError("Skill「\(run.skillName)」测试未通过。")
            }
            return
        }

        let scan = dock.scan()

        if action == "group-suggest" {
            let suggestions = dock.suggestGroups(from: scan.skills)
            if json { try output(suggestions); return }
            if suggestions.isEmpty { print("当前暂无新的推荐分组。"); return }
            for g in suggestions {
                print("\(g.id)\t\(g.name)\t\(g.skills.count) 项\t\(g.skills.joined(separator: ", "))")
            }
            return
        }
        if action == "groups" {
            if json { try output(scan.groups); return }
            if scan.groups.isEmpty {
                print("尚未创建任务分组（可运行 skilldock group-suggest 查看智能推荐）。")
                return
            }
            let byId = Dictionary(uniqueKeysWithValues: scan.budget.groups.map { ($0.groupId, $0) })
            for g in scan.groups {
                let b = byId[g.id]
                let saveInfo = b.map { "省 \($0.reductionPercent)% 描述字符 (\($0.descriptionChars) chars / ~\($0.totalTokens) tok)" } ?? ""
                print("\(g.id)\t\(g.name)\t[\(g.scope)]\t\(g.skills.count) 项\t\(saveInfo)")
            }
            return
        }
        if action == "budget" {
            if json { try output(scan.budget); return }
            print("全量基线：\(scan.budget.totalSkills) 个 Skill · 描述 \(scan.budget.totalDescriptionChars) 字符 · 元数据 ~\(scan.budget.totalMetadataTokens) / 正文 ~\(scan.budget.totalBodyTokens) / 引用 ~\(scan.budget.totalReferencesTokens) tokens")
            let targets = agentFilter.map { key in scan.budget.agents.filter { $0.agent == key } } ?? scan.budget.agents
            for a in targets {
                let pct = Int((a.descriptionUtilization * 100).rounded())
                print("\n[\(a.loadImpactLevel)] \(a.agentTitle) (\(a.agent)) · \(a.installedCount)/\(a.recommendedMaxSkills) 项 · 描述 \(a.descriptionChars)/\(a.maxDescriptionChars) 字符 (\(pct)%) · 总计 ~\(a.totalTokens) tokens")
                print("  建议：\(a.advice)")
                for heavy in a.topHeavySkills.prefix(3) {
                    print("  · \(heavy.name): 描述 \(heavy.descriptionChars) 字符 · 总计 ~\(heavy.totalTokens) tok (元数据 \(heavy.metadataTokens) + 正文 \(heavy.bodyTokens) + 引用 \(heavy.referencesTokens))")
                }
            }
            return
        }
        if action == "overlap" {
            if json { try output(scan.overlap); return }
            if scan.overlap.pairs.isEmpty {
                print("未检测到显著的功能重叠或自动触发竞争。")
                return
            }
            if !scan.overlap.clusters.isEmpty {
                print("功能重叠簇（\(scan.overlap.clusters.count)）：")
                for c in scan.overlap.clusters {
                    print("  [\(c.avgScore)%] \(c.title)：\(c.skills.joined(separator: "、"))")
                    print("    建议：\(c.advice)")
                }
                print("")
            }
            print("重叠对明细（共 \(scan.overlap.pairs.count) 对，其中高竞争 \(scan.overlap.highCompetitionCount) 对）：")
            for p in scan.overlap.pairs.prefix(20) {
                print("  [\(p.riskLevel)][\(p.score)%] \(p.skillA) ↔ \(p.skillB) · 共同词：\(p.sharedKeywords.joined(separator: "、"))")
            }
            return
        }
        if action == "test-list" {
            if json { try output(scan.verification); return }
            let targetName = args.first
            let suites = targetName.map { n in scan.verification.suites.filter { $0.skillName == n } } ?? scan.verification.suites
            if suites.isEmpty {
                print("暂无已保存测试集（可运行 skilldock test-init <Skill名> 一键生成）。")
                return
            }
            for s in suites {
                let skill = scan.skills.first { $0.name == s.skillName }
                let staleAgents = skill?.checks.filter(\.value.stale).map(\.key) ?? []
                let staleNote = staleAgents.isEmpty ? "" : " [已过期:\(staleAgents.joined(separator: ","))]"
                print("\(s.skillName)\t\(s.cases.count) 条用例\(staleNote)")
                for c in s.cases { print("  - [\(c.kind)] \(c.title)") }
            }
            print("测试总览：\(scan.verification.totalSuites) 套测试集 · \(scan.verification.totalCases) 条用例 · \(scan.verification.passedPairs) 通过 · \(scan.verification.failedPairs) 失败 · \(scan.verification.stalePairs) 已过期")
            return
        }

        if action == "verify" {
            let status = scan.lockfile
            if json { try output(status) }
            else {
                if !status.exists {
                    print("尚未建立锁文件（可运行 skilldock lock 创建）。当前共 \(status.unlockedCount) 个未锁定 Skill。")
                } else {
                    for item in status.items {
                        let label: String
                        switch item.state {
                        case "locked": label = "一致"
                        case "drifted": label = "漂移"
                        case "missing": label = "缺失"
                        default: label = "未锁"
                        }
                        print("[\(label)]\t\(item.name)\t\(item.detail)")
                    }
                    print("锁文件校验：\(status.lockedCount) 一致 · \(status.driftedCount) 漂移 · \(status.missingCount) 缺失 · \(status.unlockedCount) 未锁")
                }
            }
            if strict && (!status.exists || status.driftedCount > 0 || status.missingCount > 0) {
                throw DockError("锁文件严格校验未通过。")
            }
            return
        }

        if action == "mcp" {
            if json { try output(scan.mcp); return }
            if scan.mcp.servers.isEmpty {
                print("未在已启用 Agent 配置文件中发现 MCP Server。")
            } else {
                print("名称\tAgent\t作用域\t传输\t状态\t脱敏端点\t风险")
                for s in scan.mcp.servers {
                    let risk = s.plaintextSecrets.isEmpty ? "-" : "疑似明文:\(s.plaintextSecrets.joined(separator: ","))"
                    print("\(s.name)\t\(s.agentTitle)\t\(s.scope)\t\(s.transport)\t\(s.enabled ? "启用" : "禁用")\t\(s.endpoint)\t\(risk)")
                }
            }
            for c in scan.mcp.conflicts {
                print("[\(c.kind)] \(c.server): \(c.detail)")
            }
            print("共 \(scan.mcp.servers.count) 个 MCP 服务 · \(scan.mcp.sources.count) 个配置文件 · \(scan.mcp.conflicts.count) 项提醒")
            return
        }

        if action == "conflicts" {
            if json { try output(scan.conflicts); return }
            if scan.conflicts.isEmpty {
                print("未检测到冲突或高风险异常。")
            } else {
                for c in scan.conflicts {
                    print("[\(c.severity.uppercased())][\(c.kind)]\t\(c.skills.joined(separator: ", "))\t\(c.detail)")
                    print("  建议：\(c.advice)")
                }
            }
            print("共 \(scan.conflicts.count) 项冲突与兼容性诊断发现")
            return
        }

        if action == "capabilities" || action == "caps" {
            if json { try output(scan.agents); return }
            for a in scan.agents {
                let c = a.capabilities
                print("\(a.title) (\(a.key))  ·  MCP: \(c.mcpFormat.uppercased()) [\(c.mcpTransports.joined(separator: "/"))]  ·  热更新: \(c.hotReload)  ·  描述预算: \(c.maxDescriptionChars) 字符")
                print("  优先级: \(c.scopePriority)")
                print("  支持字段: \(c.supportedFrontmatter.joined(separator: ", "))")
                if !c.notes.isEmpty { print("  说明: \(c.notes)") }
            }
            return
        }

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
                print((["Skill"] + scan.agents.map(\.shortTitle) + ["锁定", "验证状态"]).joined(separator: "\t"))
            }
            for skill in scan.skills {
                switch action {
                case "matrix":
                    let lockLabel = skill.lockState == "locked" ? "已锁" : (skill.lockState == "drifted" ? "漂移" : "-")
                    let verSummary = summarizeSkillVerification(skill)
                    print(([skill.name] + scan.agents.map { skill.checks[$0.key]?.status ?? "无入口" } +
                           [lockLabel, verSummary]).joined(separator: "\t"))
                case "check":
                    for issue in skill.issues { print(skill.name, issue.kind, issue.detail, issue.advice) }
                default:
                    print("\(skill.name)\t\(skill.relation)\t\(skill.lockState)\t\(skill.entries.map(\.root).joined(separator: ", "))")
                }
            }
            for root in scan.locations where root.issue != nil { print(root.path, root.issue ?? "") }
            print("\(scan.skills.count) 个 Skill · \(scan.entries.count) 个入口 · \(scan.agents.count) 个 Agent · \(scan.groups.count) 个分组 · \(scan.mcp.servers.count) 个 MCP · \(scan.verification.passedPairs) 组已验证 · \(scan.remotes.count) 个团队源")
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
            if skill.entries.count > 1 && (skill.sources > 1 || ["disable", "unlink", "fix"].contains(action)) {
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

    private func summarizeSkillVerification(_ skill: Skill) -> String {
        let checks = Array(skill.checks.values)
        if checks.contains(where: \.stale) { return "已过期" }
        if let fail = checks.first(where: { $0.execution.hasPrefix("回归失败") || $0.loading == "加载受阻" }) {
            return fail.execution != "待验证" ? fail.execution : fail.loading
        }
        if let pass = checks.first(where: { $0.execution.hasPrefix("用例通过") }) {
            return pass.execution
        }
        if let load = checks.first(where: { $0.loading != "待验证" }) {
            return load.loading
        }
        return "待验证"
    }
}
