import Foundation
import Yams

extension Dock {
    public var storePolicyURL: URL { store.appendingPathComponent("policy.yaml") }

    public var candidatePolicyURLs: [URL] {
        var urls: [URL] = []
        if let project {
            urls.append(project.appendingPathComponent("policy.yaml"))
            urls.append(project.appendingPathComponent(".skilldock/policy.yaml"))
        }
        urls.append(storePolicyURL)
        for remote in loadRemotes() where remote.enabled {
            urls.append(remoteCacheDir(for: remote.id).appendingPathComponent("policy.yaml"))
        }
        return urls
    }

    public func loadEffectivePolicy() -> (policy: TeamPolicy, sourcePath: String?)? {
        var loaded: [(TeamPolicy, String)] = []
        for url in candidatePolicyURLs where url.exists && !url.directory {
            if let policy = try? parsePolicy(at: url) {
                loaded.append((policy, url.path))
            }
        }
        guard !loaded.isEmpty else { return nil }
        if loaded.count == 1 { return loaded[0] }
        // Merge policies conservatively: stricter security & intersection/union rules win.
        var merged = loaded[0].0
        let sources = loaded.map(\.1).joined(separator: " + ")
        for (other, _) in loaded.dropFirst() {
            merged.policyName = "\(merged.policyName) + \(other.policyName)"
            merged.blockPlaintextSecrets = merged.blockPlaintextSecrets || other.blockPlaintextSecrets
            merged.blockRiskyScripts = merged.blockRiskyScripts || other.blockRiskyScripts
            merged.blockYanked = merged.blockYanked || other.blockYanked
            merged.requireLicense = merged.requireLicense || other.requireLicense
            merged.requireRegistryIntegrity = merged.requireRegistryIntegrity || other.requireRegistryIntegrity
            merged.requireApprovalForScripts = merged.requireApprovalForScripts || other.requireApprovalForScripts
            merged.deniedSkills = Array(Set(merged.deniedSkills).union(other.deniedSkills)).sorted()
            merged.requiredSkills = Array(Set(merged.requiredSkills).union(other.requiredSkills)).sorted()
            if merged.allowedRemotes.isEmpty { merged.allowedRemotes = other.allowedRemotes }
            else if !other.allowedRemotes.isEmpty {
                merged.allowedRemotes = Array(Set(merged.allowedRemotes).intersection(other.allowedRemotes)).sorted()
            }
            if merged.allowedLicenses.isEmpty { merged.allowedLicenses = other.allowedLicenses }
            else if !other.allowedLicenses.isEmpty {
                merged.allowedLicenses = Array(Set(merged.allowedLicenses).intersection(other.allowedLicenses)).sorted()
            }
            if merged.allowedMCPTransports.isEmpty { merged.allowedMCPTransports = other.allowedMCPTransports }
            else if !other.allowedMCPTransports.isEmpty {
                merged.allowedMCPTransports = Array(Set(merged.allowedMCPTransports).intersection(other.allowedMCPTransports)).sorted()
            }
            if merged.allowedAgents.isEmpty { merged.allowedAgents = other.allowedAgents }
            else if !other.allowedAgents.isEmpty {
                merged.allowedAgents = Array(Set(merged.allowedAgents).intersection(other.allowedAgents)).sorted()
            }
        }
        return (merged, sources)
    }

    public func parsePolicy(at url: URL) throws -> TeamPolicy {
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        return try parsePolicy(yaml: text)
    }

    public func parsePolicy(yaml text: String) throws -> TeamPolicy {
        guard let raw = try Yams.load(yaml: text) as? [String: Any] else {
            throw DockError("policy.yaml 需要 YAML 键值对格式。")
        }
        func strList(_ key: String) -> [String] {
            if let arr = raw[key] as? [Any] {
                return arr.map { "\($0)".trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            }
            if let s = raw[key] as? String {
                return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            }
            return []
        }
        func boolVal(_ key: String, default fallback: Bool) -> Bool {
            if let b = raw[key] as? Bool { return b }
            if let s = raw[key] as? String { return ["true", "yes", "1"].contains(s.lowercased()) }
            return fallback
        }
        return TeamPolicy(
            schemaVersion: (raw["schemaVersion"] as? Int) ?? 1,
            policyName: (raw["policyName"] as? String) ?? (raw["name"] as? String) ?? "团队安全策略",
            allowedRemotes: strList("allowedRemotes"),
            blockPlaintextSecrets: boolVal("blockPlaintextSecrets", default: true),
            blockRiskyScripts: boolVal("blockRiskyScripts", default: true),
            blockYanked: boolVal("blockYanked", default: true),
            requireLicense: boolVal("requireLicense", default: false),
            allowedLicenses: strList("allowedLicenses"),
            deniedSkills: strList("deniedSkills"),
            requiredSkills: strList("requiredSkills"),
            allowedMCPTransports: strList("allowedMCPTransports"),
            allowedAgents: strList("allowedAgents"),
            requireRegistryIntegrity: boolVal("requireRegistryIntegrity", default: true),
            requireApprovalForScripts: boolVal("requireApprovalForScripts", default: true)
        )
    }

    public func renderPolicyYAML(_ policy: TeamPolicy) -> String {
        let dict: [String: Any] = [
            "schemaVersion": policy.schemaVersion,
            "policyName": policy.policyName,
            "allowedRemotes": policy.allowedRemotes,
            "blockPlaintextSecrets": policy.blockPlaintextSecrets,
            "blockRiskyScripts": policy.blockRiskyScripts,
            "blockYanked": policy.blockYanked,
            "requireLicense": policy.requireLicense,
            "allowedLicenses": policy.allowedLicenses,
            "deniedSkills": policy.deniedSkills,
            "requiredSkills": policy.requiredSkills,
            "allowedMCPTransports": policy.allowedMCPTransports,
            "allowedAgents": policy.allowedAgents,
            "requireRegistryIntegrity": policy.requireRegistryIntegrity,
            "requireApprovalForScripts": policy.requireApprovalForScripts
        ]
        let body = (try? Yams.dump(object: dict, sortKeys: true)) ?? ""
        return "# SkillDock V4.0 团队权限与安全策略\n" + body
    }

    @discardableResult
    public func savePolicy(_ policy: TeamPolicy, to destination: URL? = nil) throws -> URL {
        let target = destination ?? (project?.appendingPathComponent("policy.yaml") ?? storePolicyURL)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try Data(renderPolicyYAML(policy).utf8).write(to: target, options: .atomic)
        recordAudit(action: "policy.save", target: target.path, outcome: "ok", detail: "更新策略「\(policy.policyName)」")
        return target
    }

    public func isRemoteAllowed(_ remote: RemoteSource, policy: TeamPolicy) -> Bool {
        guard !policy.allowedRemotes.isEmpty else { return true }
        return policy.allowedRemotes.contains { pattern in
            let p = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty { return false }
            return remote.name.caseInsensitiveCompare(p) == .orderedSame
                || remote.url == p
                || remote.url.hasPrefix(p)
        }
    }

    public func evaluatePolicy(
        skills: [Skill],
        mcp: MCPInventory,
        agents: [Agent],
        remotes: [RemoteSource],
        registryAlerts: [RegistryAlert],
        overridePolicy: TeamPolicy? = nil,
        overrideSourcePath: String? = nil
    ) -> PolicyEvaluation {
        let policy: TeamPolicy
        let sourcePath: String?
        if let overridePolicy {
            policy = overridePolicy
            sourcePath = overrideSourcePath ?? "override"
        } else if let effective = loadEffectivePolicy() {
            policy = effective.policy
            sourcePath = effective.sourcePath
        } else {
            return PolicyEvaluation()
        }

        var violations: [PolicyViolation] = []
        let installedNames = Set(skills.map { $0.name.lowercased() })

        // 1. Remote source allowlist
        if !policy.allowedRemotes.isEmpty {
            for remote in remotes where remote.enabled && !isRemoteAllowed(remote, policy: policy) {
                violations.append(PolicyViolation(
                    rule: "allowedRemotes",
                    severity: "high",
                    target: remote.name,
                    detail: "订阅源「\(remote.name)」(\(remote.url)) 不在团队允许的白名单内。",
                    advice: "移除未批准的源，或由管理员在 policy.yaml 的 allowedRemotes 中加入该地址。",
                    blocking: true
                ))
            }
        }

        // 2. Denied skills
        let deniedLower = Set(policy.deniedSkills.map { $0.lowercased() })
        for skill in skills where deniedLower.contains(skill.name.lowercased()) {
            violations.append(PolicyViolation(
                rule: "deniedSkills",
                severity: "high",
                target: skill.name,
                detail: "Skill「\(skill.name)」已被团队策略列为禁用项。",
                advice: "请停用或卸载该 Skill；如需例外请联系策略管理员审批。",
                blocking: true
            ))
        }

        // 3. Required skills baseline
        let missingRequired = policy.requiredSkills.filter { !installedNames.contains($0.lowercased()) }
        for reqName in missingRequired {
            violations.append(PolicyViolation(
                rule: "requiredSkills",
                severity: "medium",
                target: reqName,
                detail: "缺少团队策略要求的基线 Skill「\(reqName)」。",
                advice: "通过团队私有仓库 pull 或项目锁 sync-lock 补齐该 Skill。",
                blocking: true
            ))
        }

        // 4. Plaintext secrets, risky scripts & prompt injection
        for skill in skills {
            let findings = skill.entries.flatMap(\.securityFindings)
            if policy.blockPlaintextSecrets {
                let secrets = findings.filter { $0.kind == "疑似明文密钥" }
                if !secrets.isEmpty {
                    violations.append(PolicyViolation(
                        rule: "blockPlaintextSecrets",
                        severity: "high",
                        target: skill.name,
                        detail: "「\(skill.name)」检测到 \(secrets.count) 处疑似明文密钥（\(secrets[0].detail)）。",
                        advice: "改为环境变量占位符引用并轮换已暴露的密钥。",
                        blocking: true
                    ))
                }
            }
            if policy.blockRiskyScripts {
                let risky = findings.filter { ["远程脚本管道执行", "高危删除命令", "过宽文件权限", "提示词注入风险"].contains($0.kind) }
                if !risky.isEmpty {
                    let kinds = Array(Set(risky.map(\.kind))).sorted().joined(separator: "、")
                    violations.append(PolicyViolation(
                        rule: "blockRiskyScripts",
                        severity: "high",
                        target: skill.name,
                        detail: "「\(skill.name)」命中高危安全规则（\(kinds)）。",
                        advice: risky[0].advice,
                        blocking: true
                    ))
                }
            }
            // 5. License policy
            if policy.requireLicense && skill.license.isEmpty {
                violations.append(PolicyViolation(
                    rule: "requireLicense",
                    severity: "medium",
                    target: skill.name,
                    detail: "「\(skill.name)」未声明 license 元数据。",
                    advice: "在 SKILL.md 文件头补充 license 字段（如 MIT、Apache-2.0 或 Internal）。",
                    blocking: true
                ))
            } else if !policy.allowedLicenses.isEmpty && !skill.license.isEmpty {
                let allowedSet = Set(policy.allowedLicenses.map { $0.lowercased() })
                if !allowedSet.contains(skill.license.lowercased()) {
                    violations.append(PolicyViolation(
                        rule: "allowedLicenses",
                        severity: "high",
                        target: skill.name,
                        detail: "「\(skill.name)」声明的许可证「\(skill.license)」不在允许范围（\(policy.allowedLicenses.joined(separator: "、"))）内。",
                        advice: "确认分发合规性或替换为满足团队许可要求的版本。",
                        blocking: true
                    ))
                }
            }
        }

        // 6. Yanked skills check
        if policy.blockYanked {
            for alert in registryAlerts where alert.status == "yanked" {
                violations.append(PolicyViolation(
                    rule: "blockYanked",
                    severity: "high",
                    target: alert.skillName,
                    detail: "「\(alert.skillName)」已被团队源「\(alert.remoteName)」紧急撤回（yanked）：\(alert.message)",
                    advice: alert.replacement.map { "立即停用并迁移至「\($0)」。" } ?? "立即停用或回退到安全版本。",
                    blocking: true
                ))
            }
        }

        // 7. MCP plaintext secrets & allowed transports
        if policy.blockPlaintextSecrets {
            for server in mcp.servers where !server.plaintextSecrets.isEmpty {
                violations.append(PolicyViolation(
                    rule: "blockPlaintextSecrets",
                    severity: "high",
                    target: "MCP:\(server.name)@\(server.agent)",
                    detail: "MCP 服务「\(server.name)」在 \(server.agentTitle) 配置中存在明文密钥：\(server.plaintextSecrets.joined(separator: "、"))。",
                    advice: "使用 `skilldock mcp-sanitize \(server.name) --agent \(server.agent) --apply` 原地替换为环境变量引用。",
                    blocking: true
                ))
            }
        }
        if !policy.allowedMCPTransports.isEmpty {
            let allowedTrans = Set(policy.allowedMCPTransports.map { $0.lowercased() })
            for server in mcp.servers where server.enabled && server.transport != "unknown" && !allowedTrans.contains(server.transport.lowercased()) {
                violations.append(PolicyViolation(
                    rule: "allowedMCPTransports",
                    severity: "medium",
                    target: "MCP:\(server.name)@\(server.agent)",
                    detail: "MCP 服务「\(server.name)」使用传输协议 \(server.transport)，不在策略允许列表（\(policy.allowedMCPTransports.joined(separator: "、"))）内。",
                    advice: "切换为受批准的传输方式或联系管理员调整策略。",
                    blocking: true
                ))
            }
        }

        // 8. Allowed agents
        if !policy.allowedAgents.isEmpty {
            let allowed = Set(policy.allowedAgents.map { $0.lowercased() })
            for agent in agents where !allowed.contains(agent.key.lowercased()) {
                violations.append(PolicyViolation(
                    rule: "allowedAgents",
                    severity: "medium",
                    target: agent.title,
                    detail: "已启用的 Agent「\(agent.title)」(\(agent.key)) 不在策略白名单内。",
                    advice: "隐藏该 Agent 或在 policy.yaml 的 allowedAgents 中批准。",
                    blocking: true
                ))
            }
        }

        let passed = !violations.contains(where: \.blocking)
        let summary = passed
            ? "符合策略「\(policy.policyName)」（共检查 \(skills.count) 个 Skill、\(mcp.servers.count) 个 MCP，0 项阻断违规）"
            : "策略「\(policy.policyName)」未通过：发现 \(violations.filter(\.blocking).count) 项阻断违规"

        return PolicyEvaluation(
            active: true,
            sourcePath: sourcePath,
            policyName: policy.policyName,
            passed: passed,
            violations: violations,
            requiredMissing: missingRequired,
            summary: summary
        )
    }

    public func evaluateRegistryCandidate(_ skill: RegistrySkill, remote: RemoteSource, entry: Entry?, policy: TeamPolicy) -> [String] {
        var reasons: [String] = []
        if !isRemoteAllowed(remote, policy: policy) {
            reasons.append("来源「\(remote.name)」不在允许白名单内")
        }
        if policy.blockYanked && skill.status == "yanked" {
            reasons.append("团队源已紧急撤回该版本（yanked）")
        }
        if policy.deniedSkills.contains(where: { $0.caseInsensitiveCompare(skill.name) == .orderedSame }) {
            reasons.append("命中团队策略 disabled/deniedSkills 禁用列表")
        }
        if policy.requireLicense && skill.license.isEmpty {
            reasons.append("缺少必需的 license 声明")
        } else if !policy.allowedLicenses.isEmpty && !skill.license.isEmpty {
            let ok = policy.allowedLicenses.contains { $0.caseInsensitiveCompare(skill.license) == .orderedSame }
            if !ok { reasons.append("许可证「\(skill.license)」不在策略允许范围") }
        }
        if let entry {
            if policy.blockPlaintextSecrets && entry.securityFindings.contains(where: { $0.kind == "疑似明文密钥" }) {
                reasons.append("检测到疑似明文密钥")
            }
            if policy.blockRiskyScripts && entry.securityFindings.contains(where: { ["远程脚本管道执行", "高危删除命令", "过宽文件权限", "提示词注入风险"].contains($0.kind) }) {
                reasons.append("命中高危脚本或提示词注入规则")
            }
        }
        return reasons
    }
}
