import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

extension Dock {
    // MARK: - CI/CD Quality Gate

    public func runCIGate(
        strict: Bool = true,
        agentKey: String? = nil,
        runTests: Bool = true,
        repoPath: URL? = nil
    ) -> CIGateReport {
        let inventory = scan()
        var checks: [CIGateCheck] = []
        var sarifResults: [[String: Any]] = []

        func addSarif(ruleId: String, level: String, message: String, uri: String) {
            sarifResults.append([
                "ruleId": ruleId,
                "level": level,
                "message": ["text": message],
                "locations": [[
                    "physicalLocation": [
                        "artifactLocation": ["uri": uri]
                    ]
                ]]
            ])
        }

        // Gate 1: Format, Reference, Dependency & Security Static Checks
        var targetSkills = inventory.skills
        var repoNote = ""
        if let repoPath {
            let skillsDir = repoPath.appendingPathComponent("skills").directory
                ? repoPath.appendingPathComponent("skills") : repoPath
            if skillsDir.directory, let dirs = try? fm.contentsOfDirectory(at: skillsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                let entries = dirs.filter { $0.directory && $0.skillFile.exists }.map { inspect($0, root: "ci-repo", runtimes: inventory.environment) }
                targetSkills = entries.map { e in
                    Skill(name: e.name, entries: [e], sources: 1, relation: "单一入口", checks: [:], issues: e.issues, license: e.license)
                }
                repoNote = "（仓库目录：\(repoPath.lastPathComponent)）"
            }
        }
        let blockingIssues = targetSkills.flatMap { s in s.issues.filter(\.blocking).map { (s.name, $0) } }
        let secHighs = targetSkills.flatMap { s in s.entries.flatMap(\.securityFindings).filter { $0.severity == "high" }.map { (s.name, $0) } }
        var staticFindings: [String] = []
        for (name, issue) in blockingIssues {
            let msg = "[\(name)] \(issue.kind)：\(issue.detail)"
            staticFindings.append(msg)
            addSarif(ruleId: "skilldock/\(issue.category)/\(issue.kind)", level: "error", message: msg, uri: "skills/\(name)/SKILL.md")
        }
        for (name, finding) in secHighs {
            let msg = "[\(name)] \(finding.kind)：\(finding.detail)"
            if !staticFindings.contains(msg) { staticFindings.append(msg) }
            addSarif(ruleId: "skilldock/security/\(finding.kind)", level: "error", message: msg, uri: URL(fileURLWithPath: finding.file).lastPathComponent)
        }
        checks.append(CIGateCheck(
            name: "静态规范与安全检查\(repoNote)",
            passed: staticFindings.isEmpty,
            blocking: true,
            summary: staticFindings.isEmpty ? "检查 \(targetSkills.count) 个 Skill，0 项阻断问题或高危安全风险" : "发现 \(staticFindings.count) 项阻断问题或高危风险",
            findings: staticFindings
        ))

        // Gate 2: Team Policy Compliance
        let policyEval: PolicyEvaluation
        if let repoPath, repoPath.appendingPathComponent("policy.yaml").exists,
           let repoPolicy = try? parsePolicy(at: repoPath.appendingPathComponent("policy.yaml")) {
            policyEval = evaluatePolicy(
                skills: targetSkills, mcp: inventory.mcp, agents: inventory.agents,
                remotes: inventory.remotes, registryAlerts: inventory.registryAlerts,
                overridePolicy: repoPolicy, overrideSourcePath: repoPath.appendingPathComponent("policy.yaml").path
            )
        } else {
            policyEval = inventory.policy
        }
        let policyFindings = policyEval.violations.map { v in
            addSarif(ruleId: "skilldock/policy/\(v.rule)", level: v.blocking ? "error" : "warning", message: "[\(v.target)] \(v.detail)", uri: v.target)
            return "[\(v.rule)] \(v.target)：\(v.detail)"
        }
        checks.append(CIGateCheck(
            name: "团队策略合规（policy.yaml）",
            passed: policyEval.passed,
            blocking: policyEval.active,
            summary: policyEval.summary,
            findings: policyFindings
        ))

        // Gate 3: Registry Integrity Check (when running against a team repo)
        if let repoPath, repoPath.appendingPathComponent("registry.json").exists {
            var integrityFindings: [String] = []
            if let reg = try? loadRegistry(at: repoPath) {
                for rs in reg.skills {
                    let dir = repoPath.appendingPathComponent(rs.path)
                    guard dir.directory else {
                        integrityFindings.append("[\(rs.name)] 索引声明的路径不存在：\(rs.path)")
                        continue
                    }
                    let rev = (try? revision(of: dir)) ?? ""
                    if rev != rs.treeRevision {
                        integrityFindings.append("[\(rs.name)] 文件树 SHA-256 与 registry.json 不一致（需重新执行 registry-build）")
                    }
                }
            } else {
                integrityFindings.append("registry.json 解析失败")
            }
            checks.append(CIGateCheck(
                name: "仓库索引完整性（SHA-256）",
                passed: integrityFindings.isEmpty,
                blocking: true,
                summary: integrityFindings.isEmpty ? "registry.json 所有 Skill 指纹校验一致" : "发现 \(integrityFindings.count) 处索引漂移",
                findings: integrityFindings
            ))
        }

        // Gate 4: Context Budget & Truncation Risk
        let budgetAgents = agentKey.map { k in inventory.budget.agents.filter { $0.agent == k } } ?? inventory.budget.agents
        let truncated = budgetAgents.filter(\.truncationRisk)
        let budgetFindings = truncated.map { "\($0.agentTitle)：描述 \($0.descriptionChars)/\($0.maxDescriptionChars) 字符（超出预算）" }
        checks.append(CIGateCheck(
            name: "上下文与描述预算",
            passed: truncated.isEmpty,
            blocking: false,
            summary: truncated.isEmpty ? "所有目标 Agent 描述预算均在安全阈值内" : "\(truncated.count) 个 Agent 存在描述截断风险",
            findings: budgetFindings
        ))

        // Gate 5: High-Competition Trigger Overlap
        let highPairs = inventory.overlap.pairs.filter { $0.riskLevel == "高竞争" }
        let overlapFindings = highPairs.prefix(10).map { "\($0.skillA) ↔ \($0.skillB)（重叠度 \($0.score)%）" }
        checks.append(CIGateCheck(
            name: "触发词重叠与竞争",
            passed: highPairs.isEmpty,
            blocking: false,
            summary: highPairs.isEmpty ? "未检测到高竞争重叠对" : "检测到 \(highPairs.count) 对高竞争重叠 Skill",
            findings: overlapFindings
        ))

        // Gate 6: Lockfile Verification (when lockfile exists)
        if inventory.lockfile.exists {
            let lockIssues = inventory.lockfile.items.filter { $0.state == "drifted" || $0.state == "missing" }
                .map { "[\($0.state)] \($0.name)：\($0.detail)" }
            checks.append(CIGateCheck(
                name: "版本锁基线校验",
                passed: lockIssues.isEmpty,
                blocking: true,
                summary: lockIssues.isEmpty ? "版本锁 \(inventory.lockfile.lockedCount) 项全部一致" : "发现 \(lockIssues.count) 项漂移或缺失",
                findings: lockIssues
            ))
        }

        // Gate 7: Regression Test Suites (optional)
        if runTests && !inventory.verification.suites.isEmpty {
            do {
                let runs = try runAllTestSuites(agentKey: agentKey)
                let failed = runs.filter { $0.overallStatus != "通过" }
                let testFindings = failed.map { "\($0.skillName) @ \($0.agentTitle)：\($0.overallStatus)（\($0.passedCount)/\($0.caseResults.count)）" }
                checks.append(CIGateCheck(
                    name: "回归测试验证",
                    passed: failed.isEmpty,
                    blocking: true,
                    summary: "运行 \(runs.count) 组测试 · \(runs.count - failed.count) 通过 · \(failed.count) 异常",
                    findings: testFindings
                ))
            } catch {
                checks.append(CIGateCheck(
                    name: "回归测试验证",
                    passed: false,
                    blocking: true,
                    summary: "测试执行失败：\(error.localizedDescription)",
                    findings: [error.localizedDescription]
                ))
            }
        }

        let passed = strict
            ? checks.filter(\.blocking).allSatisfy(\.passed)
            : checks.allSatisfy { !$0.blocking || $0.passed }
        let exitCode = passed ? 0 : 1

        // Render Markdown PR Comment
        var md = ["### SkillDock V4.0 CI/CD 质量门禁报告", ""]
        md.append(passed ? "**结论：✅ 通过（允许合并与发布）**" : "**结论：❌ 未通过（已拦截，请修复以下阻断项）**")
        md.append("")
        md.append("| 检查项 | 阻断级别 | 结果 | 摘要 |")
        md.append("|---|---|---|---|")
        for c in checks {
            md.append("| \(c.name) | \(c.blocking ? "阻断" : "提示") | \(c.passed ? "✅ 通过" : (c.blocking ? "❌ 失败" : "⚠️ 预警")) | \(c.summary) |")
        }
        for c in checks where !c.findings.isEmpty {
            md.append("")
            md.append("#### \(c.name)")
            for f in c.findings.prefix(20) { md.append("- \(f)") }
        }
        let markdown = md.joined(separator: "\n")

        // Render SARIF 2.1.0
        let sarifObj: [String: Any] = [
            "version": "2.1.0",
            "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
            "runs": [[
                "tool": [
                    "driver": [
                        "name": "SkillDock",
                        "version": "4.0.0",
                        "informationUri": "https://github.com/skilldock"
                    ]
                ],
                "results": sarifResults
            ]]
        ]
        let sarifData = (try? JSONSerialization.data(withJSONObject: sarifObj, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        let sarif = String(decoding: sarifData, as: UTF8.self)

        recordAudit(action: "ci.gate", target: repoPath?.path ?? project?.path ?? home.path,
                    outcome: passed ? "ok" : "blocked",
                    detail: "CI 门禁\(passed ? "通过" : "拦截") · \(checks.count) 项检查", policyPassed: policyEval.passed)

        return CIGateReport(
            timestamp: Date(),
            project: project?.path,
            repoPath: repoPath?.path,
            passed: passed,
            exitCode: exitCode,
            checks: checks,
            markdown: markdown,
            sarif: sarif
        )
    }

    // MARK: - Opt-in MCP Connectivity & Sandbox Reachability Probe

    public func probeMCPConnectivity(timeoutSeconds: Double = 2.0) -> [MCPProbeResult] {
        let inventory = scan()
        var results: [MCPProbeResult] = []
        let clampedTimeout = max(0.5, min(10.0, timeoutSeconds))

        for server in inventory.mcp.servers where server.enabled {
            let start = Date()
            if server.transport == "stdio" {
                let rawEndpoint = server.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                let cmd: String
                if Platform.isAbsolute(rawEndpoint) && fm.fileExists(atPath: rawEndpoint) {
                    cmd = rawEndpoint
                } else {
                    cmd = rawEndpoint.split(separator: " ").first.map(String.init) ?? ""
                }
                let found: Bool
                let detail: String
                if cmd.isEmpty {
                    found = false
                    detail = "未声明启动命令（请检查配置文件中的 command 字段）"
                } else if Platform.isAbsolute(cmd) {
                    if fm.isExecutableFile(atPath: cmd) {
                        found = true
                        detail = "本地启动命令「\(cmd)」可执行"
                    } else if fm.fileExists(atPath: cmd) {
                        found = false
                        detail = "文件「\(cmd)」存在但缺少可执行权限（运行 chmod +x 即可修复）"
                    } else {
                        found = false
                        detail = "绝对路径「\(cmd)」不存在（文件可能已移动或未安装）"
                    }
                } else if let resolved = executable(cmd) {
                    found = true
                    detail = "本地启动命令「\(cmd)」可执行（\(resolved)）"
                } else {
                    found = false
                    detail = "未在 PATH 找到命令「\(cmd)」（参考安装：\(Platform.installCommand(for: cmd))）"
                }
                let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
                results.append(MCPProbeResult(
                    serverName: server.name,
                    agent: server.agent,
                    agentTitle: server.agentTitle,
                    scope: server.scope,
                    transport: server.transport,
                    reachable: found,
                    latencyMs: ms,
                    detail: detail
                ))
            } else if server.transport == "sse" || server.transport == "streamable-http" {
                // Only probe redacted base scheme://host:port (never send stored credentials or secret query params)
                guard let parsed = URLComponents(string: server.endpoint),
                      let host = parsed.host,
                      let scheme = parsed.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else {
                    results.append(MCPProbeResult(
                        serverName: server.name, agent: server.agent, agentTitle: server.agentTitle,
                        scope: server.scope, transport: server.transport,
                        reachable: false, latencyMs: 1, detail: "URL 地址无法解析或包含非 HTTP 协议"
                    ))
                    continue
                }
                let port = parsed.port ?? (scheme == "https" ? 443 : 80)
                let probe = tcpProbe(host: host, port: port, timeout: clampedTimeout)
                let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
                results.append(MCPProbeResult(
                    serverName: server.name,
                    agent: server.agent,
                    agentTitle: server.agentTitle,
                    scope: server.scope,
                    transport: server.transport,
                    reachable: probe.reachable,
                    latencyMs: ms,
                    detail: probe.detail
                ))
            } else {
                results.append(MCPProbeResult(
                    serverName: server.name, agent: server.agent, agentTitle: server.agentTitle,
                    scope: server.scope, transport: server.transport,
                    reachable: false, latencyMs: 1, detail: "未知传输协议，无法探测"
                ))
            }
        }
        return results
    }

    private func tcpProbe(host: String, port: Int, timeout: Double) -> (reachable: Bool, detail: String) {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else {
            return (false, "域名 \(host) 解析失败（请检查拼写、本机 DNS 或网络连接）")
        }
        defer { freeaddrinfo(res) }

        let sock = socket(first.pointee.ai_family, first.pointee.ai_socktype, first.pointee.ai_protocol)
        guard sock >= 0 else {
            return (false, "无法创建网络连接（可能受系统沙箱策略限制）")
        }
        defer { close(sock) }

        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)
        let rc = connect(sock, first.pointee.ai_addr, first.pointee.ai_addrlen)
        if rc == 0 {
            return (true, "TCP \(host):\(port) 连通（服务正在监听且网络可达）")
        }
        let err = errno
        if err != EINPROGRESS {
            return (false, explainSocketError(err, host: host, port: port))
        }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let ready = poll(&pfd, 1, Int32(timeout * 1000))
        if ready == 0 {
            let hasProxy = (Platform.environment["HTTP_PROXY"] ?? Platform.environment["HTTPS_PROXY"] ?? Platform.environment["http_proxy"] ?? Platform.environment["https_proxy"]) != nil
            let proxyNote = hasProxy ? "（检测到已配置代理环境变量，请确认代理是否正常放行）" : "（请检查防火墙、VPN 或代理设置）"
            return (false, "连接 \(host):\(port) 超时\(proxyNote)")
        }
        guard ready > 0 else {
            return (false, "连接 \(host):\(port) 探测中断")
        }
        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else {
            return (false, "无法获取 \(host):\(port) 连接状态")
        }
        if soError == 0 {
            return (true, "TCP \(host):\(port) 连通（服务正在监听且网络可达）")
        }
        return (false, explainSocketError(soError, host: host, port: port))
    }

    private func explainSocketError(_ code: Int32, host: String, port: Int) -> String {
        switch code {
        case ECONNREFUSED:
            let isLocal = ["localhost", "127.0.0.1", "::1"].contains(host.lowercased())
            return isLocal
                ? "本机端口 \(port) 拒绝连接：目标服务尚未启动，或实际监听在别的端口上"
                : "\(host):\(port) 拒绝连接：远端服务未启动或端口未开放"
        case ETIMEDOUT:
            return "连接 \(host):\(port) 超时：可能被防火墙、VPN 或代理拦截"
        case EPERM, EACCES:
            return "连接 \(host):\(port) 被本机沙箱或安全策略拒绝（权限不足）"
        case ENETUNREACH, EHOSTUNREACH:
            return "网络不可达（\(host):\(port)）：请检查联网状态、VPN 或沙箱出网限制"
        default:
            return "连接 \(host):\(port) 失败（\(String(cString: strerror(code)))）"
        }
    }
}
