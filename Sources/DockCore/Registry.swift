import Foundation
import Yams

extension Dock {
    public var remotesFileURL: URL { store.appendingPathComponent("remotes.json") }
    public var registryCacheRoot: URL { store.appendingPathComponent("RegistryCache") }
    public func remoteCacheDir(for id: String) -> URL { registryCacheRoot.appendingPathComponent(id) }

    public var projectManifestURL: URL? { project?.appendingPathComponent("skilldock.manifest.json") }
    public var projectLockfileURL: URL? { project?.appendingPathComponent("skilldock.lock.json") }

    // MARK: - Remote Subscriptions (Git-native)

    public func loadRemotes() -> [RemoteSource] {
        guard remotesFileURL.exists, let data = try? Data(contentsOf: remotesFileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return ((try? decoder.decode([RemoteSource].self, from: data)) ?? [])
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func writeRemotes(_ remotes: [RemoteSource]) throws {
        try fm.createDirectory(at: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(remotes).write(to: remotesFileURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: remotesFileURL.path)
    }

    private func validateRemoteURL(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else {
            throw DockError("仓库地址无效。")
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("ssh://") || lower.hasPrefix("git@") || lower.hasPrefix("file://") {
            return trimmed
        }
        if trimmed.hasPrefix("/") {
            return trimmed
        }
        throw DockError("仓库地址须为 https://、ssh://、git@、file:// 或本地绝对路径。")
    }

    @discardableResult
    public func addRemote(name: String, url: String, branch: String = "main") throws -> RemoteSource {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, cleanName.count <= 48 else {
            throw DockError("请输入 1 至 48 个字符的团队源名称。")
        }
        let cleanURL = try validateRemoteURL(url)
        let cleanBranch = branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "main" : branch.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = Dock.slugifyAgentKey(cleanName)
        let id = slug.isEmpty ? "remote-\(hash(Data(cleanName.utf8)).prefix(8))" : slug

        var remotes = loadRemotes()
        let entry = RemoteSource(
            id: id, name: cleanName, url: cleanURL, branch: cleanBranch,
            enabled: true, addedAt: Date()
        )
        if let effective = loadEffectivePolicy(), !isRemoteAllowed(entry, policy: effective.policy) {
            recordAudit(action: "registry.add", target: cleanName, outcome: "blocked",
                        detail: "来源 \(cleanURL) 被策略 allowedRemotes 拦截", remote: cleanURL, policyPassed: false)
            throw DockError("策略「\(effective.policy.policyName)」禁止订阅未批准的仓库地址：\(cleanURL)")
        }
        if let idx = remotes.firstIndex(where: { $0.id == id || $0.name.lowercased() == cleanName.lowercased() }) {
            remotes[idx].url = cleanURL
            remotes[idx].branch = cleanBranch
            remotes[idx].enabled = true
        } else {
            remotes.append(entry)
        }
        try writeRemotes(remotes)
        recordAudit(action: "registry.add", target: cleanName, outcome: "ok", detail: "添加私有源 \(cleanURL) (\(cleanBranch))", remote: cleanURL)
        return remotes.first(where: { $0.id == id }) ?? entry
    }

    public func removeRemote(idOrName: String) throws {
        var remotes = loadRemotes()
        let needle = idOrName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let idx = remotes.firstIndex(where: { $0.id.lowercased() == needle || $0.name.lowercased() == needle }) else {
            throw DockError("未找到团队源：\(idOrName)")
        }
        let removed = remotes.remove(at: idx)
        try writeRemotes(remotes)
        let cache = remoteCacheDir(for: removed.id)
        if cache.exists { try? fm.removeItem(at: cache) }
        recordAudit(action: "registry.remove", target: removed.name, outcome: "ok", detail: "移除私有源及本地缓存", remote: removed.url)
    }

    private func runGit(_ args: [String], cwd: URL? = nil, timeout: TimeInterval = 30) throws -> String {
        guard let gitBin = executable("git") else {
            throw DockError("本机未检测到 git 命令，无法同步私有仓库。")
        }
        var env = Platform.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["LC_ALL"] = "C"

        guard let result = ProcessRunner.run(
            executable: URL(fileURLWithPath: gitBin),
            arguments: args,
            currentDirectory: cwd,
            environment: env,
            timeout: timeout
        ) else {
            throw DockError("无法启动 git：git \(args.joined(separator: " "))")
        }
        if result.timedOut {
            throw DockError("git 操作超时（超过 \(Int(timeout)) 秒）：git \(args.joined(separator: " "))")
        }
        if result.exitCode != 0 {
            throw DockError(result.standardError.isEmpty ? "git 退出码 \(result.exitCode)" : result.standardError)
        }
        return result.standardOutput
    }

    @discardableResult
    public func syncRemote(idOrName: String? = nil) throws -> [RemoteSource] {
        var remotes = loadRemotes()
        guard !remotes.isEmpty else {
            throw DockError("尚未订阅任何团队私有源。请先运行 remote-add 添加。")
        }
        let targets: [Int]
        if let idOrName, !idOrName.isEmpty {
            let needle = idOrName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let idx = remotes.firstIndex(where: { $0.id.lowercased() == needle || $0.name.lowercased() == needle }) else {
                throw DockError("未找到团队源：\(idOrName)")
            }
            targets = [idx]
        } else {
            targets = Array(remotes.indices)
        }

        try fm.createDirectory(at: registryCacheRoot, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        var synced: [RemoteSource] = []
        var errors: [String] = []

        for i in targets {
            var remote = remotes[i]
            let cache = remoteCacheDir(for: remote.id)
            do {
                let localDir = localPath(from: remote.url)
                if let localDir, !localDir.appendingPathComponent(".git").exists && localDir.directory {
                    // Support plain local directory registry (for offline air-gapped teams/testing)
                    if cache.exists { try fm.removeItem(at: cache) }
                    try fm.copyItem(at: localDir, to: cache)
                    remote.lastCommit = "dir:\(hash(Data(remote.url.utf8)).prefix(8))"
                } else {
                    if !cache.appendingPathComponent(".git").exists {
                        if cache.exists { try fm.removeItem(at: cache) }
                        _ = try runGit(["clone", "--depth", "1", "--branch", remote.branch, "--", remote.url, cache.path])
                    } else {
                        _ = try runGit(["fetch", "--depth", "1", "origin", remote.branch], cwd: cache)
                        _ = try runGit(["reset", "--hard", "FETCH_HEAD"], cwd: cache)
                    }
                    remote.lastCommit = try? runGit(["rev-parse", "--short=12", "HEAD"], cwd: cache)
                }

                // Read or generate read-only view of registry.json
                let registryURL = cache.appendingPathComponent("registry.json")
                if registryURL.exists {
                    let reg = try loadRegistry(at: cache)
                    remote.registryName = reg.registryName
                    remote.skillCount = reg.skills.count
                } else {
                    let reg = try buildRegistry(at: cache, name: remote.name, write: false)
                    remote.registryName = reg.registryName
                    remote.skillCount = reg.skills.count
                }
                remote.lastSyncedAt = Date()
                remote.lastError = nil
                remotes[i] = remote
                synced.append(remote)
                recordAudit(action: "registry.sync", target: remote.name, outcome: "ok",
                            detail: "同步成功 · \(remote.skillCount) 个 Skill · commit \(remote.lastCommit ?? "-")",
                            remote: remote.url, afterRevision: remote.lastCommit)
            } catch {
                remote.lastError = error.localizedDescription
                remotes[i] = remote
                errors.append("\(remote.name)：\(error.localizedDescription)")
                recordAudit(action: "registry.sync", target: remote.name, outcome: "failed",
                            detail: error.localizedDescription, remote: remote.url)
            }
        }
        try writeRemotes(remotes)
        if !errors.isEmpty && synced.isEmpty {
            throw DockError("团队源同步失败：\n" + errors.joined(separator: "\n"))
        }
        return synced
    }

    private func localPath(from rawURL: String) -> URL? {
        if rawURL.hasPrefix("file://"), let u = URL(string: rawURL) { return u }
        if rawURL.hasPrefix("/") { return URL(fileURLWithPath: rawURL) }
        return nil
    }

    // MARK: - Registry Building, Scaffolding & Lifecycle

    public func loadRegistry(at repoDir: URL) throws -> TeamRegistry {
        let url = repoDir.appendingPathComponent("registry.json")
        guard url.exists else {
            throw DockError("仓库中未找到 registry.json：\(repoDir.path)")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TeamRegistry.self, from: Data(contentsOf: url))
    }

    public func loadCachedRegistry(remoteId: String) -> TeamRegistry? {
        let cache = remoteCacheDir(for: remoteId)
        guard cache.exists else { return nil }
        if let reg = try? loadRegistry(at: cache) { return reg }
        return try? buildRegistry(at: cache, name: remoteId, write: false)
    }

    @discardableResult
    public func initTeamRegistry(at repoDir: URL, name: String = "团队 Skill 私有仓库") throws -> [String] {
        let skillsDir = repoDir.appendingPathComponent("skills")
        let bundlesDir = repoDir.appendingPathComponent("bundles")
        let mcpDir = repoDir.appendingPathComponent("mcp-templates")
        let workflowDir = repoDir.appendingPathComponent(".github/workflows")
        for dir in [repoDir, skillsDir, bundlesDir, mcpDir, workflowDir] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var created: [String] = []

        let policyURL = repoDir.appendingPathComponent("policy.yaml")
        if !policyURL.exists {
            let starter = TeamPolicy(
                policyName: "\(name) 安全策略",
                blockPlaintextSecrets: true,
                blockRiskyScripts: true,
                blockYanked: true,
                requireLicense: false,
                allowedLicenses: ["MIT", "Apache-2.0", "BSD-3-Clause", "Internal"],
                requireRegistryIntegrity: true,
                requireApprovalForScripts: true
            )
            try Data(renderPolicyYAML(starter).utf8).write(to: policyURL, options: .atomic)
            created.append(policyURL.path)
        }

        let codeownersURL = repoDir.appendingPathComponent("CODEOWNERS")
        if !codeownersURL.exists {
            let co = """
            # SkillDock V4.0 分级审批责任人（请替换为团队真实账号/组）
            *                       @team-leads
            /policy.yaml            @security-admins
            /CODEOWNERS             @security-admins
            /skills/*/scripts/      @security-reviewers @team-leads
            /mcp-templates/         @security-reviewers
            """
            try Data((co + "\n").utf8).write(to: codeownersURL, options: .atomic)
            created.append(codeownersURL.path)
        }

        let workflowURL = workflowDir.appendingPathComponent("skilldock-gate.yml")
        if !workflowURL.exists {
            let yml = """
            name: SkillDock V4 Release Gate
            on:
              pull_request:
              push:
                branches: [ main ]

            jobs:
              skilldock-gate:
                runs-on: macos-latest
                steps:
                  - uses: actions/checkout@v4
                  - name: Build SkillDock CLI
                    run: |
                      if command -v skilldock >/dev/null 2>&1; then
                        echo "Using preinstalled skilldock"
                      else
                        echo "Install or bundle SkillDock CLI binary in runner PATH"
                        exit 1
                      fi
                  - name: Run CI Quality & Policy Gate
                    run: skilldock ci-gate --strict --repo "$PWD" --format markdown > gate-report.md
                  - name: Upload SARIF Security Report
                    if: always()
                    run: skilldock ci-gate --repo "$PWD" --format sarif > skilldock.sarif
                  - name: Rebuild registry.json on main
                    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
                    run: |
                      skilldock registry-build "$PWD" --write
                      git config user.name "skilldock-bot"
                      git config user.email "skilldock-bot@users.noreply.github.com"
                      git add registry.json
                      git diff --cached --quiet || (git commit -m "chore(registry): update registry.json" && git push)
            """
            try Data((yml + "\n").utf8).write(to: workflowURL, options: .atomic)
            created.append(workflowURL.path)
        }

        let sampleSkill = skillsDir.appendingPathComponent("hello-team")
        if (try? fm.contentsOfDirectory(atPath: skillsDir.path))?.isEmpty == true {
            try fm.createDirectory(at: sampleSkill, withIntermediateDirectories: true)
            let md = """
            ---
            name: hello-team
            description: 团队示例 Skill：说明协作规范与 PR 审查清单。不用于：生产环境自动部署。
            version: 1.0.0
            license: MIT
            maintainer: team-leads
            ---
            # Hello Team

            这是一个标准的 SkillDock V4 团队仓库示例 Skill。
            """
            try Data(md.utf8).write(to: sampleSkill.skillFile, options: .atomic)
            created.append(sampleSkill.skillFile.path)
        }

        let readmeURL = repoDir.appendingPathComponent("README.md")
        if !readmeURL.exists {
            let readme = """
            # \(name)

            由 SkillDock V4.0 初始化的团队私有 Skill 仓库。

            - `skills/<name>/SKILL.md`：团队 Skill 源文件
            - `bundles/*.json`：预设任务分组
            - `mcp-templates/*.json`：脱敏 MCP 服务模板（禁止明文密钥）
            - `policy.yaml`：团队安全与权限策略
            - `registry.json`：自动生成并校验 SHA-256 指纹的发布索引
            """
            try Data(readme.utf8).write(to: readmeURL, options: .atomic)
            created.append(readmeURL.path)
        }

        let reg = try buildRegistry(at: repoDir, name: name, write: true)
        created.append(repoDir.appendingPathComponent("registry.json").path)
        recordAudit(action: "registry.init", target: repoDir.path, outcome: "ok",
                    detail: "初始化团队仓库「\(reg.registryName)」（\(reg.skills.count) 个 Skill）")
        return created
    }

    @discardableResult
    public func buildRegistry(at repoDir: URL, name: String? = nil, write: Bool = true) throws -> TeamRegistry {
        let existing = try? loadRegistry(at: repoDir)
        let existingByName = Dictionary(uniqueKeysWithValues: (existing?.skills ?? []).map { ($0.name, $0) })

        let skillsDir = repoDir.appendingPathComponent("skills").directory
            ? repoDir.appendingPathComponent("skills") : repoDir
        let runtimes = detectRuntimes()
        var regSkills: [RegistrySkill] = []

        if skillsDir.directory {
            let items = try fm.contentsOfDirectory(at: skillsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for child in items where child.directory && child.skillFile.exists {
                let entry = inspect(child, root: "registry", runtimes: runtimes)
                let rev = try revision(of: child)
                let prev = existingByName[entry.name]
                let scriptsDir = child.appendingPathComponent("scripts")
                let hasScripts = scriptsDir.directory && ((try? fm.contentsOfDirectory(atPath: scriptsDir.path))?.isEmpty == false)
                let severity: String
                if entry.securityFindings.contains(where: { $0.severity == "high" }) { severity = "high" }
                else if entry.securityFindings.contains(where: { $0.severity == "medium" }) { severity = "medium" }
                else if !entry.securityFindings.isEmpty { severity = "low" }
                else { severity = "none" }
                let relPath = skillsDir.path == repoDir.path ? child.lastPathComponent : "skills/\(child.lastPathComponent)"
                regSkills.append(RegistrySkill(
                    name: entry.name,
                    version: entry.version.isEmpty ? (prev?.version ?? "1.0.0") : entry.version,
                    description: entry.description,
                    treeRevision: rev,
                    skillDigest: entry.digest,
                    maintainer: entry.maintainer.isEmpty ? (prev?.maintainer ?? "") : entry.maintainer,
                    license: entry.license.isEmpty ? (prev?.license ?? "") : entry.license,
                    status: prev?.status ?? "active",
                    deprecatedMessage: prev?.deprecatedMessage,
                    replacement: prev?.replacement,
                    path: relPath,
                    hasScripts: hasScripts,
                    securitySeverity: severity,
                    allowedAgents: prev?.allowedAgents ?? []
                ))
            }
        }

        // Load optional bundles/*.json
        var bundles: [SkillGroup] = []
        let bundlesDir = repoDir.appendingPathComponent("bundles")
        if bundlesDir.directory, let files = try? fm.contentsOfDirectory(at: bundlesDir, includingPropertiesForKeys: nil) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where f.pathExtension == "json" {
                if let g = try? dec.decode(SkillGroup.self, from: Data(contentsOf: f)) {
                    bundles.append(g)
                }
            }
        }

        // Load optional mcp-templates/*.json (block plaintext secrets!)
        var mcpTemplates: [CanonicalMCPServer] = []
        let mcpDir = repoDir.appendingPathComponent("mcp-templates")
        if mcpDir.directory, let files = try? fm.contentsOfDirectory(at: mcpDir, includingPropertiesForKeys: nil) {
            let dec = JSONDecoder()
            for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where f.pathExtension == "json" {
                guard let tmpl = try? dec.decode(CanonicalMCPServer.self, from: Data(contentsOf: f)) else { continue }
                for (k, v) in tmpl.env where isLikelyPlaintextSecret(key: k, value: v) {
                    throw DockError("MCP 模板「\(f.lastPathComponent)」存在明文密钥 env.\(k)，请改用 ${\(k)} 占位符后再生成索引。")
                }
                for (k, v) in tmpl.headers where isLikelyPlaintextSecret(key: k, value: v) {
                    throw DockError("MCP 模板「\(f.lastPathComponent)」存在明文密钥 header.\(k)，请改用环境变量占位符后再生成索引。")
                }
                mcpTemplates.append(tmpl)
            }
        }

        let commit = repoDir.appendingPathComponent(".git").exists
            ? (try? runGit(["rev-parse", "--short=12", "HEAD"], cwd: repoDir)) : nil
        let registry = TeamRegistry(
            schemaVersion: 1,
            registryName: name ?? existing?.registryName ?? repoDir.lastPathComponent,
            updatedAt: Date(),
            gitCommit: commit,
            skills: regSkills.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            bundles: bundles,
            mcpTemplates: mcpTemplates
        )
        if write {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(registry).write(to: repoDir.appendingPathComponent("registry.json"), options: .atomic)
            recordAudit(action: "registry.build", target: repoDir.path, outcome: "ok",
                        detail: "生成索引 registry.json · \(regSkills.count) 个 Skill · \(bundles.count) 个分组 · \(mcpTemplates.count) 个 MCP 模板",
                        afterRevision: commit)
        }
        return registry
    }

    @discardableResult
    public func setRegistrySkillStatus(
        at repoDir: URL,
        skillName: String,
        status: String,
        message: String? = nil,
        replacement: String? = nil
    ) throws -> RegistrySkill {
        guard ["active", "deprecated", "yanked"].contains(status) else {
            throw DockError("状态仅支持 active、deprecated 或 yanked。")
        }
        var reg = try loadRegistry(at: repoDir)
        guard let idx = reg.skills.firstIndex(where: { $0.name == skillName }) else {
            throw DockError("registry.json 中未找到 Skill：\(skillName)")
        }
        reg.skills[idx].status = status
        reg.skills[idx].deprecatedMessage = message
        reg.skills[idx].replacement = replacement
        reg.updatedAt = Date()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(reg).write(to: repoDir.appendingPathComponent("registry.json"), options: .atomic)
        recordAudit(action: "registry.status", target: skillName, outcome: "ok",
                    detail: "将「\(skillName)」状态更新为 \(status)" + (message.map { "：\($0)" } ?? ""))
        return reg.skills[idx]
    }

    // MARK: - Yanked / Deprecated / Update Alerts

    func computeRegistryAlerts(skills: [Skill], remotes: [RemoteSource]) -> [RegistryAlert] {
        var alerts: [RegistryAlert] = []
        let installedByName = Dictionary(uniqueKeysWithValues: skills.map { ($0.name.lowercased(), $0) })

        for remote in remotes where remote.enabled {
            guard let reg = loadCachedRegistry(remoteId: remote.id) else { continue }
            for rs in reg.skills {
                guard let installed = installedByName[rs.name.lowercased()],
                      let primary = installed.entries.first(where: { !$0.digest.isEmpty }) else { continue }
                if rs.status == "yanked" {
                    alerts.append(RegistryAlert(
                        skillName: installed.name,
                        remoteId: remote.id,
                        remoteName: remote.name,
                        installedDigest: primary.digest,
                        installedVersion: primary.version,
                        registryVersion: rs.version,
                        status: "yanked",
                        message: rs.deprecatedMessage ?? "该版本存在严重故障或安全风险，已被团队源撤回。",
                        replacement: rs.replacement,
                        severity: "high"
                    ))
                } else if rs.status == "deprecated" {
                    alerts.append(RegistryAlert(
                        skillName: installed.name,
                        remoteId: remote.id,
                        remoteName: remote.name,
                        installedDigest: primary.digest,
                        installedVersion: primary.version,
                        registryVersion: rs.version,
                        status: "deprecated",
                        message: rs.deprecatedMessage ?? "该 Skill 已过时，建议迁移到替代方案。",
                        replacement: rs.replacement,
                        severity: "medium"
                    ))
                } else if primary.digest != rs.skillDigest {
                    alerts.append(RegistryAlert(
                        skillName: installed.name,
                        remoteId: remote.id,
                        remoteName: remote.name,
                        installedDigest: primary.digest,
                        installedVersion: primary.version,
                        registryVersion: rs.version,
                        status: "update-available",
                        message: "团队源存在新版（\(rs.version) · \(rs.skillDigest.prefix(8))）",
                        replacement: nil,
                        severity: "low"
                    ))
                }
            }
        }
        let order = ["high": 0, "medium": 1, "low": 2]
        return alerts.sorted {
            let a = order[$0.severity] ?? 9
            let b = order[$1.severity] ?? 9
            if a != b { return a < b }
            return $0.skillName < $1.skillName
        }
    }

    // MARK: - Preview & Pull with Integrity, Policy & Drift Protection

    public func previewRegistryPull(
        remoteIdOrName: String,
        skillNames: [String]? = nil,
        targetLocation: String = "shared",
        adaptIfNeeded: Bool = true,
        forceOverwrite: Bool = false
    ) throws -> RegistryPullPlan {
        let remotes = loadRemotes()
        let needle = remoteIdOrName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let remote = remotes.first(where: { $0.id.lowercased() == needle || $0.name.lowercased() == needle }) else {
            throw DockError("未找到团队源：\(remoteIdOrName)")
        }
        let cache = remoteCacheDir(for: remote.id)
        guard cache.exists else {
            throw DockError("团队源「\(remote.name)」尚未拉取缓存，请先执行 remote-sync。")
        }
        guard let registry = loadCachedRegistry(remoteId: remote.id) else {
            throw DockError("无法读取团队源「\(remote.name)」的索引 registry.json。")
        }
        guard let targetLoc = locations.first(where: { $0.key == targetLocation }) else {
            throw DockError("未找到目标安装目录：\(targetLocation)")
        }

        let inventory = scan()
        let targetAgent = inventory.agents.first { $0.key == targetLoc.agent }
        let policyObj = loadEffectivePolicy()?.policy ?? TeamPolicy()
        let policyActive = loadEffectivePolicy() != nil
        let projectLock = loadProjectLockfile()
        let projLockByName = Dictionary(uniqueKeysWithValues: (projectLock?.entries ?? []).map { ($0.name.lowercased(), $0) })

        let candidates: [RegistrySkill]
        if let skillNames, !skillNames.isEmpty {
            let wanted = Set(skillNames.map { $0.lowercased() })
            candidates = registry.skills.filter { wanted.contains($0.name.lowercased()) }
            if candidates.isEmpty {
                throw DockError("团队源「\(remote.name)」中未找到指定的 Skill：\(skillNames.joined(separator: "、"))")
            }
        } else {
            candidates = registry.skills
        }

        var items: [RegistryPullItem] = []
        var policyWarnings: [String] = []

        for rs in candidates {
            let srcDir = cache.appendingPathComponent(rs.path)
            let dstDir = targetLoc.url.appendingPathComponent(rs.name)
            var warnings: [String] = []

            guard srcDir.directory, srcDir.skillFile.exists else {
                items.append(RegistryPullItem(
                    skillName: rs.name, remoteName: remote.name, action: "blocked",
                    reason: "缓存目录中缺少源文件：\(rs.path)", targetPath: dstDir.path,
                    installedDigest: nil, registryDigest: rs.skillDigest,
                    registryRevision: rs.treeRevision, registryVersion: rs.version,
                    status: rs.status, warnings: warnings, plan: nil
                ))
                continue
            }

            // 1. Anti-tamper SHA-256 verification against registry.json
            let actualRev = (try? revision(of: srcDir)) ?? ""
            let actualDigest = (try? hash(readMarkdown(srcDir.skillFile))) ?? ""
            if policyObj.requireRegistryIntegrity && (actualRev != rs.treeRevision || actualDigest != rs.skillDigest) {
                items.append(RegistryPullItem(
                    skillName: rs.name, remoteName: remote.name, action: "blocked",
                    reason: "SHA-256 完整性校验失败：仓库文件与 registry.json 记录的指纹不一致（疑似被篡改或未重建索引）。",
                    targetPath: dstDir.path, installedDigest: nil,
                    registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                    registryVersion: rs.version, status: rs.status, warnings: ["integrity-mismatch"], plan: nil
                ))
                continue
            }

            // 2. Policy & lifecycle guard
            let srcEntry = inspect(srcDir, root: "registry", runtimes: inventory.environment)
            if rs.status == "yanked" && (policyObj.blockYanked || !forceOverwrite) {
                items.append(RegistryPullItem(
                    skillName: rs.name, remoteName: remote.name, action: "blocked",
                    reason: "该版本已被团队源紧急撤回（yanked）：\(rs.deprecatedMessage ?? "禁止安装")",
                    targetPath: dstDir.path, installedDigest: nil,
                    registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                    registryVersion: rs.version, status: rs.status, warnings: ["yanked"], plan: nil
                ))
                continue
            }
            if rs.status == "deprecated" {
                warnings.append("已废弃：\(rs.deprecatedMessage ?? "建议改用替代方案")" + (rs.replacement.map { "（推荐：\($0)）" } ?? ""))
            }
            if policyActive {
                let reasons = evaluateRegistryCandidate(rs, remote: remote, entry: srcEntry, policy: policyObj)
                if !reasons.isEmpty {
                    policyWarnings.append("\(rs.name)：\(reasons.joined(separator: "；"))")
                    items.append(RegistryPullItem(
                        skillName: rs.name, remoteName: remote.name, action: "blocked",
                        reason: "被团队策略拦截：\(reasons.joined(separator: "；"))",
                        targetPath: dstDir.path, installedDigest: nil,
                        registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                        registryVersion: rs.version, status: rs.status, warnings: reasons, plan: nil
                    ))
                    continue
                }
            }

            // 3. Compare with current install in target location & drift check
            let existing = inventory.entries.first { $0.path == dstDir.entryURL.path }
            if let existing {
                if existing.digest == rs.skillDigest {
                    items.append(RegistryPullItem(
                        skillName: rs.name, remoteName: remote.name, action: "skip",
                        reason: "已安装且与团队源版本一致（\(rs.version)）",
                        targetPath: existing.path, installedDigest: existing.digest,
                        registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                        registryVersion: rs.version, status: rs.status, warnings: warnings, plan: nil
                    ))
                    continue
                }
                if existing.link != nil {
                    items.append(RegistryPullItem(
                        skillName: rs.name, remoteName: remote.name, action: "conflict",
                        reason: "目标位置已存在软链接，避免自动覆写。请先解除链接或指定独立目录。",
                        targetPath: existing.path, installedDigest: existing.digest,
                        registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                        registryVersion: rs.version, status: rs.status, warnings: warnings, plan: nil
                    ))
                    continue
                }
                let localRev = (try? revision(of: URL(fileURLWithPath: existing.path))) ?? ""
                let knownLockedRev = projLockByName[rs.name.lowercased()]?.treeRevision
                    ?? loadLockfile()?.skills.first(where: { $0.name.lowercased() == rs.name.lowercased() })?.treeRevision
                if let knownLockedRev, localRev != knownLockedRev && !forceOverwrite {
                    items.append(RegistryPullItem(
                        skillName: rs.name, remoteName: remote.name, action: "conflict",
                        reason: "检测到本地改动（与上次锁基线不一致），已拒绝静默覆盖。可加 --force 备份后强制更新。",
                        targetPath: existing.path, installedDigest: existing.digest,
                        registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                        registryVersion: rs.version, status: rs.status, warnings: warnings, plan: nil
                    ))
                    continue
                }
            }

            // 4. Plan atomic copy/sync/adapt
            let needsAdapt: Bool
            if adaptIfNeeded, let agent = targetAgent {
                let supported = Set(agent.capabilities.supportedFrontmatter.map { $0.lowercased() })
                needsAdapt = srcEntry.frontmatterKeys.contains { !supported.contains($0.lowercased()) }
            } else {
                needsAdapt = false
            }
            let actionKind: String
            if existing == nil {
                actionKind = needsAdapt ? "adapt" : "copy"
            } else {
                actionKind = needsAdapt ? "adapt" : "sync"
            }
            do {
                let plan = try preview(Request(actionKind, source: srcDir.path, target: targetLoc.key))
                items.append(RegistryPullItem(
                    skillName: rs.name, remoteName: remote.name,
                    action: existing == nil ? "install" : "upgrade",
                    reason: existing == nil
                        ? (needsAdapt ? "新安装（自动生成兼容适配版）" : "新安装团队版本 \(rs.version)")
                        : "升级至团队版本 \(rs.version)（自动备份旧版，可回滚）",
                    targetPath: plan.destination,
                    installedDigest: existing?.digest,
                    registryDigest: rs.skillDigest,
                    registryRevision: rs.treeRevision,
                    registryVersion: rs.version,
                    status: rs.status,
                    warnings: warnings,
                    plan: plan
                ))
            } catch {
                items.append(RegistryPullItem(
                    skillName: rs.name, remoteName: remote.name, action: "conflict",
                    reason: "无法生成安装计划：\(error.localizedDescription)",
                    targetPath: dstDir.path, installedDigest: existing?.digest,
                    registryDigest: rs.skillDigest, registryRevision: rs.treeRevision,
                    registryVersion: rs.version, status: rs.status, warnings: warnings, plan: nil
                ))
            }
        }

        let installCount = items.filter { $0.action == "install" }.count
        let upgradeCount = items.filter { $0.action == "upgrade" }.count
        let blockedCount = items.filter { $0.action == "blocked" }.count
        let conflictCount = items.filter { $0.action == "conflict" }.count
        return RegistryPullPlan(
            remoteId: remote.id,
            remoteName: remote.name,
            targetLocation: targetLocation,
            items: items,
            policyPassed: blockedCount == 0,
            policyWarnings: policyWarnings,
            installCount: installCount,
            upgradeCount: upgradeCount,
            blockedCount: blockedCount,
            conflictCount: conflictCount
        )
    }

    @discardableResult
    public func applyRegistryPull(_ pullPlan: RegistryPullPlan, updateProjectLock: Bool = true) throws -> RegistryPullResult {
        var appliedIds: [String] = []
        var blocked: [String] = []
        var skipped: [String] = []
        var errors: [String] = []
        var appliedEntries: [ProjectLockedEntry] = []

        let remote = loadRemotes().first { $0.id == pullPlan.remoteId }
        let cachedReg = loadCachedRegistry(remoteId: pullPlan.remoteId)
        let licenseByName = Dictionary(uniqueKeysWithValues: (cachedReg?.skills ?? []).map { ($0.name.lowercased(), $0.license) })
        for item in pullPlan.items {
            let skillLicense = licenseByName[item.skillName.lowercased()] ?? ""
            switch item.action {
            case "blocked":
                blocked.append("\(item.skillName)：\(item.reason)")
                recordAudit(action: "registry.pull", target: item.skillName, outcome: "blocked",
                            detail: item.reason, remote: remote?.url, afterRevision: item.registryRevision, policyPassed: false)
            case "conflict":
                errors.append("\(item.skillName)：\(item.reason)")
                recordAudit(action: "registry.pull", target: item.skillName, outcome: "blocked",
                            detail: item.reason, remote: remote?.url, afterRevision: item.registryRevision, policyPassed: true)
            case "skip":
                skipped.append(item.skillName)
                appliedEntries.append(ProjectLockedEntry(
                    name: item.skillName, remote: pullPlan.remoteName, commit: remote?.lastCommit,
                    version: item.registryVersion, treeRevision: item.registryRevision,
                    skillDigest: item.registryDigest, status: item.status, license: skillLicense
                ))
            case "install", "upgrade":
                guard let plan = item.plan else { continue }
                do {
                    let rec = try apply(plan)
                    appliedIds.append(rec.id)
                    appliedEntries.append(ProjectLockedEntry(
                        name: item.skillName, remote: pullPlan.remoteName, commit: remote?.lastCommit,
                        version: item.registryVersion, treeRevision: item.registryRevision,
                        skillDigest: item.registryDigest, status: item.status, license: skillLicense
                    ))
                    recordAudit(action: "registry.pull", target: item.skillName, outcome: "ok",
                                detail: "\(item.action == "install" ? "安装" : "升级")至 \(item.registryVersion)（事务 \(rec.id)）",
                                remote: remote?.url, beforeRevision: plan.previous, afterRevision: item.registryRevision)
                } catch {
                    errors.append("\(item.skillName)：\(error.localizedDescription)")
                    recordAudit(action: "registry.pull", target: item.skillName, outcome: "failed",
                                detail: error.localizedDescription, remote: remote?.url, afterRevision: item.registryRevision)
                }
            default:
                skipped.append(item.skillName)
            }
        }

        var updatedLockPath: String? = nil
        if updateProjectLock, let lockURL = projectLockfileURL, !appliedEntries.isEmpty {
            var existing = loadProjectLockfile() ?? ProjectLockfile(projectName: project?.lastPathComponent ?? "project")
            var byName = Dictionary(uniqueKeysWithValues: existing.entries.map { ($0.name.lowercased(), $0) })
            for entry in appliedEntries {
                byName[entry.name.lowercased()] = entry
            }
            existing.entries = byName.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            existing.updatedAt = Date()
            try writeProjectLockfile(existing, to: lockURL)
            updatedLockPath = lockURL.path
        }

        let message = "团队源「\(pullPlan.remoteName)」同步完成：安装/升级 \(appliedIds.count) 项，跳过 \(skipped.count) 项，拦截 \(blocked.count) 项，冲突/失败 \(errors.count) 项"
        return RegistryPullResult(
            id: UUID().uuidString,
            date: Date(),
            remoteName: pullPlan.remoteName,
            targetLocation: pullPlan.targetLocation,
            appliedTransactionIds: appliedIds,
            blocked: blocked,
            skipped: skipped,
            errors: errors,
            updatedLockPath: updatedLockPath,
            message: message
        )
    }

    // MARK: - Project Manifest & Committable Lockfile

    public func loadProjectManifest() -> ProjectManifest? {
        guard let url = projectManifestURL, url.exists, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ProjectManifest.self, from: data)
    }

    public func loadProjectLockfile() -> ProjectLockfile? {
        guard let url = projectLockfileURL, url.exists, let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(ProjectLockfile.self, from: data)
    }

    private func writeProjectLockfile(_ lock: ProjectLockfile, to url: URL) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(lock).write(to: url, options: .atomic)
    }

    @discardableResult
    public func initProjectManifest(name: String? = nil) throws -> ProjectManifest {
        guard let project, let manifestURL = projectManifestURL else {
            throw DockError("请先选择项目目录，再初始化 skilldock.manifest.json。")
        }
        let remotes = loadRemotes().filter(\.enabled)
        let manifestRemotes = remotes.map { ManifestRemote(name: $0.name, url: $0.url, branch: $0.branch) }
        var manifestSkills: [ManifestSkill] = []
        for remote in remotes {
            if let reg = loadCachedRegistry(remoteId: remote.id) {
                for rs in reg.skills where rs.status == "active" {
                    manifestSkills.append(ManifestSkill(name: rs.name, remote: remote.name, version: rs.version))
                }
            }
        }
        let manifest = ProjectManifest(
            schemaVersion: 1,
            name: name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? name! : project.lastPathComponent,
            remotes: manifestRemotes,
            skills: manifestSkills,
            groups: loadGroups().filter { $0.scope == "project" }.map(\.id),
            mcpTemplates: []
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(manifest).write(to: manifestURL, options: .atomic)
        recordAudit(action: "manifest.init", target: manifestURL.path, outcome: "ok",
                    detail: "初始化项目清单：\(manifest.remotes.count) 个源，\(manifest.skills.count) 个 Skill")
        return manifest
    }

    public func previewProjectSyncLock(targetLocation: String? = nil, adaptIfNeeded: Bool = true, forceOverwrite: Bool = false) throws -> [RegistryPullPlan] {
        guard let project else {
            throw DockError("请先选择项目目录，再执行项目锁对齐。")
        }
        guard let manifest = loadProjectManifest() else {
            throw DockError("项目根目录缺少 skilldock.manifest.json（可先运行 skilldock manifest-init 创建）。")
        }
        // Ensure manifest remotes exist locally
        var existingRemotes = loadRemotes()
        for mr in manifest.remotes {
            if !existingRemotes.contains(where: { $0.name.lowercased() == mr.name.lowercased() || $0.url == mr.url }) {
                let added = try addRemote(name: mr.name, url: mr.url, branch: mr.branch)
                existingRemotes.append(added)
                _ = try? syncRemote(idOrName: added.id)
            } else if let match = existingRemotes.first(where: { $0.name.lowercased() == mr.name.lowercased() }),
                      !remoteCacheDir(for: match.id).exists {
                _ = try? syncRemote(idOrName: match.id)
            }
        }
        let resolvedTarget = targetLocation ?? (locations.first(where: { $0.key == "project-shared" })?.key ?? "shared")
        let grouped = Dictionary(grouping: manifest.skills, by: \.remote)
        var plans: [RegistryPullPlan] = []
        for (remoteName, list) in grouped.sorted(by: { $0.key < $1.key }) {
            let plan = try previewRegistryPull(
                remoteIdOrName: remoteName,
                skillNames: list.map(\.name),
                targetLocation: resolvedTarget,
                adaptIfNeeded: adaptIfNeeded,
                forceOverwrite: forceOverwrite
            )
            plans.append(plan)
        }
        if plans.isEmpty {
            recordAudit(action: "manifest.sync", target: project.path, outcome: "ok", detail: "项目清单未声明需要同步的 Skill")
        }
        return plans
    }

    @discardableResult
    public func applyProjectSyncLock(plans: [RegistryPullPlan]) throws -> [RegistryPullResult] {
        var results: [RegistryPullResult] = []
        for plan in plans {
            let res = try applyRegistryPull(plan, updateProjectLock: true)
            results.append(res)
        }
        return results
    }
}
