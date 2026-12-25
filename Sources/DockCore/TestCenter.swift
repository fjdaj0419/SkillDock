import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

extension Dock {
    public var globalTestSuitesFile: URL { store.appendingPathComponent("Tests/suites.json") }
    private var testRunsDir: URL { store.appendingPathComponent("TestRuns") }

    public var projectTestSuitesFile: URL? {
        guard let project else { return nil }
        let key = hash(Data(project.path.utf8)).prefix(16)
        return store.appendingPathComponent("Tests/project-\(key)-suites.json")
    }

    private func decodeSuites(from url: URL) -> [SkillTestSuite] {
        guard url.exists, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SkillTestSuite].self, from: data)) ?? []
    }

    private func writeSuites(_ suites: [SkillTestSuite], to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(),
                               withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(suites).write(to: url, options: .atomic)
    }

    public func loadTestSuites() -> [SkillTestSuite] {
        var combined = decodeSuites(from: globalTestSuitesFile)
        if let projURL = projectTestSuitesFile {
            let projSuites = decodeSuites(from: projURL)
            let projNames = Set(projSuites.map(\.skillName))
            combined.removeAll { projNames.contains($0.skillName) }
            combined.append(contentsOf: projSuites)
        }
        return combined.sorted { $0.skillName.localizedStandardCompare($1.skillName) == .orderedAscending }
    }

    @discardableResult
    public func saveTestSuite(_ input: SkillTestSuite) throws -> SkillTestSuite {
        let name = input.skillName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw DockError("请指定测试用例所属的 Skill 名称。") }
        let validKinds: Set<String> = ["trigger_positive", "trigger_negative", "trigger_boundary", "execution"]
        var cleanedCases: [SkillTestCase] = []
        for c in input.cases {
            let title = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw DockError("每个测试用例都需要填写名称。") }
            guard validKinds.contains(c.kind) else { throw DockError("无效的测试类型：\(c.kind)") }
            if c.kind == "execution" {
                let cmd = c.command?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !cmd.isEmpty else { throw DockError("执行验证用例「\(title)」需要填写校验命令。") }
            } else {
                guard !c.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DockError("触发用例「\(title)」需要填写测试提示词。")
                }
            }
            cleanedCases.append(SkillTestCase(
                id: c.id.isEmpty ? UUID().uuidString : c.id,
                title: title,
                kind: c.kind,
                prompt: c.prompt.trimmingCharacters(in: .whitespacesAndNewlines),
                expectedTrigger: c.kind == "trigger_negative" ? false : true,
                competitorSkill: c.competitorSkill?.trimmingCharacters(in: .whitespacesAndNewlines),
                command: c.command?.trimmingCharacters(in: .whitespacesAndNewlines),
                expectContains: c.expectContains.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                expectNotContains: c.expectNotContains.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                timeoutSeconds: max(1, min(60, c.timeoutSeconds))
            ))
        }
        guard !cleanedCases.isEmpty else { throw DockError("请至少保留 1 条测试用例。") }

        let saved = SkillTestSuite(skillName: name, updatedAt: Date(), cases: cleanedCases)
        let targetURL = projectTestSuitesFile ?? globalTestSuitesFile
        var list = decodeSuites(from: targetURL)
        if let idx = list.firstIndex(where: { $0.skillName == name }) {
            list[idx] = saved
        } else {
            list.append(saved)
        }
        try writeSuites(list, to: targetURL)
        return saved
    }

    public func deleteTestSuite(skillName: String) throws {
        var removed = false
        if let projURL = projectTestSuitesFile {
            var projList = decodeSuites(from: projURL)
            let before = projList.count
            projList.removeAll { $0.skillName == skillName }
            if projList.count < before {
                try writeSuites(projList, to: projURL)
                removed = true
            }
        }
        var globalList = decodeSuites(from: globalTestSuitesFile)
        let before = globalList.count
        globalList.removeAll { $0.skillName == skillName }
        if globalList.count < before {
            try writeSuites(globalList, to: globalTestSuitesFile)
            removed = true
        }
        guard removed else { throw DockError("未找到 Skill「\(skillName)」的测试集。") }
    }

    // MARK: - Starter Suite Generator

    @discardableResult
    public func generateStarterTests(for skillName: String) throws -> SkillTestSuite {
        let inventory = scan()
        guard let skill = inventory.skills.first(where: { $0.name == skillName }) else {
            throw DockError("未找到已安装的 Skill：\(skillName)")
        }
        guard let primary = skill.entries.first(where: { !$0.digest.isEmpty }) ?? skill.entries.first else {
            throw DockError("Skill「\(skillName)」缺少可读取的 SKILL.md。")
        }

        let (positiveText, exclusionText) = splitDescriptionClauses(primary.description)
        let positiveSnippet = positiveText.isEmpty ? skill.name : String(positiveText.prefix(120))
        var cases: [SkillTestCase] = []

        // 1. Positive trigger case
        cases.append(SkillTestCase(
            title: "正向触发：典型任务描述",
            kind: "trigger_positive",
            prompt: "请使用 \(skill.name) 帮我完成：\(positiveSnippet)",
            expectedTrigger: true
        ))

        // 2. Negative trigger case (from exclusion clause if declared, else unrelated task)
        let negativePrompt: String
        if !exclusionText.isEmpty {
            negativePrompt = "请帮我处理：\(String(exclusionText.prefix(100)))"
        } else {
            negativePrompt = "请帮我查询明天上海天气预报，并换算 300 美元等于多少人民币"
        }
        cases.append(SkillTestCase(
            title: exclusionText.isEmpty ? "反向排斥：无关任务不误触发" : "反向排斥：排除场景不误触发",
            kind: "trigger_negative",
            prompt: negativePrompt,
            expectedTrigger: false
        ))

        // 3. Boundary competition case against highest-overlap sibling
        if let pair = inventory.overlap.pairs.first(where: { $0.skillA == skill.name || $0.skillB == skill.name }) {
            let rivalName = pair.skillA == skill.name ? pair.skillB : pair.skillA
            let rivalDesc = inventory.skills.first(where: { $0.name == rivalName })?.entries.first?.description ?? ""
            let myTokens = extractSemanticTokens(skill.name + " " + positiveText)
            let rivalTokens = extractSemanticTokens(rivalName + " " + rivalDesc)
            let uniqueTerms = myTokens.subtracting(rivalTokens).sorted().prefix(5).joined(separator: " ")
            let boundaryPrompt = uniqueTerms.isEmpty
                ? "请明确使用 \(skill.name) 处理：\(positiveSnippet)"
                : "需要 \(skill.name) 专长处理：\(uniqueTerms)（\(String(positiveSnippet.prefix(60)))）"
            cases.append(SkillTestCase(
                title: "边界竞争：优先于 \(rivalName)",
                kind: "trigger_boundary",
                prompt: boundaryPrompt,
                expectedTrigger: true,
                competitorSkill: rivalName
            ))
        }

        // 4. Execution validation case (non-destructive verification of SKILL.md & scripts syntax)
        let scriptsDir = URL(fileURLWithPath: primary.real).deletingLastPathComponent().appendingPathComponent("scripts")
        var shellScripts: [String] = []
        if scriptsDir.directory, let items = try? fm.contentsOfDirectory(at: scriptsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            shellScripts = items.filter { ["sh", "bash", "zsh"].contains($0.pathExtension.lowercased()) }.map(\.lastPathComponent).sorted()
        }
        let execCmd: String
        if let firstScript = shellScripts.first {
            execCmd = "test -f \"$SKILL_FILE\" && sh -n \"$SKILL_DIR/scripts/\(firstScript)\" && echo \"SKILL_EXEC_OK:\(skill.name)\""
        } else {
            execCmd = "test -s \"$SKILL_FILE\" && grep -q '^name:' \"$SKILL_FILE\" && echo \"SKILL_EXEC_OK:\(skill.name)\""
        }
        cases.append(SkillTestCase(
            title: shellScripts.isEmpty ? "执行验证：源文件与元数据完整性" : "执行验证：脚本语法与文件完整性",
            kind: "execution",
            prompt: "在隔离目录中核验 Skill 文件与附带脚本可执行性",
            expectedTrigger: true,
            command: execCmd,
            expectContains: ["SKILL_EXEC_OK:\(skill.name)"],
            expectNotContains: [],
            timeoutSeconds: 15
        ))

        return try saveTestSuite(SkillTestSuite(skillName: skill.name, updatedAt: Date(), cases: cases))
    }

    // MARK: - Three-Layer Verification & Test Runner

    @discardableResult
    public func runTestSuite(skillName: String, agentKey: String? = nil) throws -> TestRunRecord {
        let inventory = scan()
        guard let skill = inventory.skills.first(where: { $0.name == skillName }) else {
            throw DockError("未找到 Skill：\(skillName)")
        }
        guard let primary = skill.entries.first(where: { !$0.digest.isEmpty }) ?? skill.entries.first else {
            throw DockError("Skill「\(skillName)」无法读取 SKILL.md。")
        }

        let targetAgent: Agent
        if let agentKey, !agentKey.isEmpty {
            guard let found = inventory.agents.first(where: { $0.key == agentKey }) else {
                throw DockError("未找到已启用的 Agent：\(agentKey)")
            }
            targetAgent = found
        } else if let firstCovered = inventory.agents.first(where: { (skill.checks[$0.key]?.evidence.isEmpty == false) }) {
            targetAgent = firstCovered
        } else if let first = inventory.agents.first {
            targetAgent = first
        } else {
            throw DockError("当前没有已启用的 Agent。")
        }

        let suites = loadTestSuites()
        let suite = suites.first(where: { $0.skillName == skillName })
            ?? SkillTestSuite(skillName: skillName, updatedAt: Date(), cases: [])

        let runStart = Date()
        // Layer 2: Loading verification
        let loading = verifyLoading(skill: skill, agent: targetAgent, inventory: inventory)

        // Layer 3: Trigger & execution cases
        let triggerIndex = buildTriggerIndex(skills: inventory.skills)
        var caseResults: [TestCaseResult] = []
        let skillRealDir = URL(fileURLWithPath: primary.real).deletingLastPathComponent()

        for testCase in suite.cases {
            let t0 = Date()
            if testCase.kind == "execution" {
                let res = runExecutionCase(testCase, skillName: skill.name, skillDir: skillRealDir, agent: targetAgent)
                caseResults.append(res)
            } else {
                let matches = scoreTrigger(prompt: testCase.prompt, index: triggerIndex)
                let durationMs = max(1, Int(Date().timeIntervalSince(t0) * 1000))
                let targetRankIdx = matches.firstIndex(where: { $0.skillName == skill.name })
                let targetScore = targetRankIdx.map { matches[$0] }
                let topMatch = matches.first
                let passed: Bool
                let detail: String

                switch testCase.kind {
                case "trigger_positive":
                    let score = targetScore?.score ?? 0
                    let isTop = (targetRankIdx == 0) || (topMatch != nil && score >= 0.25 && (topMatch!.score - score) <= 0.04)
                    passed = isTop && score >= 0.20 && (targetScore?.excludedByClause != true)
                    if passed {
                        detail = "正向命中：得分 \(String(format: "%.2f", score))，排名 #\(targetRankIdx.map { $0 + 1 } ?? 0)"
                    } else if targetScore?.excludedByClause == true {
                        detail = "疑似漏触发：提示词命中了描述中的排除语（得分 \(String(format: "%.2f", score))）"
                    } else {
                        let winner = topMatch.map { "首位为 \($0.skillName) (\(String(format: "%.2f", $0.score)))" } ?? "无候选命中"
                        detail = "漏触发风险：目标得分 \(String(format: "%.2f", score))，\(winner)"
                    }

                case "trigger_negative":
                    let score = targetScore?.score ?? 0
                    let wouldTrigger = (targetRankIdx == 0 && score >= 0.22 && targetScore?.excludedByClause != true)
                    passed = !wouldTrigger
                    if passed {
                        detail = targetScore?.excludedByClause == true
                            ? "反向排斥通过：排除条款成功抑制误触发（得分 \(String(format: "%.2f", score))）"
                            : "反向排斥通过：未发生误触发（目标得分 \(String(format: "%.2f", score))）"
                    } else {
                        detail = "误触发风险：无关/排除任务下「\(skill.name)」仍排第 1（得分 \(String(format: "%.2f", score))），建议收窄描述触发范围"
                    }

                case "trigger_boundary":
                    let rival = testCase.competitorSkill ?? ""
                    let score = targetScore?.score ?? 0
                    let rivalScore = matches.first(where: { $0.skillName == rival })?.score ?? 0
                    let margin = score - rivalScore
                    passed = score >= 0.20 && margin >= 0.02 && (targetScore?.excludedByClause != true)
                    if passed {
                        detail = "边界胜出：目标 \(String(format: "%.2f", score)) > 对手 \(rival) \(String(format: "%.2f", rivalScore))（优势 +\(String(format: "%.2f", margin))）"
                    } else {
                        detail = "边界竞争失利：目标 \(String(format: "%.2f", score)) vs 对手 \(rival) \(String(format: "%.2f", rivalScore))，建议补充区分关键词或使用任务分组隔离"
                    }

                default:
                    passed = false
                    detail = "未知用例类型"
                }

                caseResults.append(TestCaseResult(
                    caseId: testCase.id,
                    title: testCase.title,
                    kind: testCase.kind,
                    passed: passed,
                    durationMs: durationMs,
                    detail: detail,
                    topMatches: Array(matches.prefix(5)),
                    exitCode: nil,
                    outputSnippet: nil
                ))
            }
        }

        let passedCount = caseResults.filter(\.passed).count
        let failedCount = caseResults.count - passedCount
        let overallStatus: String
        if loading.status == "加载受阻" || (caseResults.count > 0 && passedCount == 0) {
            overallStatus = "失败"
        } else if failedCount > 0 || loading.status == "加载有风险" {
            overallStatus = "部分失败"
        } else {
            overallStatus = "通过"
        }

        let treeRev = (try? revision(of: skillRealDir)) ?? "digest:\(primary.digest)"
        let totalDurationMs = max(1, Int(Date().timeIntervalSince(runStart) * 1000))

        let record = TestRunRecord(
            id: UUID().uuidString,
            date: Date(),
            project: project?.path,
            skillName: skill.name,
            skillDigest: primary.digest,
            treeRevision: treeRev,
            agent: targetAgent.key,
            agentTitle: targetAgent.title,
            agentVersion: loading.agentVersion,
            loadingStatus: loading.status,
            loadingEvidence: loading.evidence,
            caseResults: caseResults,
            passedCount: passedCount,
            failedCount: failedCount,
            overallStatus: overallStatus,
            durationMs: totalDurationMs
        )
        try saveTestRun(record)
        recordAudit(action: "test.run", target: "\(skill.name)@\(targetAgent.key)",
                    outcome: overallStatus == "通过" ? "ok" : "failed",
                    detail: "\(overallStatus) · 加载:\(loading.status) · 用例:\(passedCount)/\(caseResults.count)",
                    afterRevision: treeRev)
        return record
    }

    @discardableResult
    public func runAllTestSuites(agentKey: String? = nil) throws -> [TestRunRecord] {
        let suites = loadTestSuites()
        guard !suites.isEmpty else {
            throw DockError("尚未创建任何测试集，请先为 Skill 生成或添加测试用例。")
        }
        let installedNames = Set(scan().skills.map(\.name))
        var results: [TestRunRecord] = []
        for suite in suites where installedNames.contains(suite.skillName) {
            let rec = try runTestSuite(skillName: suite.skillName, agentKey: agentKey)
            results.append(rec)
        }
        return results
    }

    public func loadTestRuns() -> [TestRunRecord] {
        guard testRunsDir.exists else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? fm.contentsOfDirectory(at: testRunsDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(TestRunRecord.self, from: data)
        }
        .filter { $0.project == nil || $0.project == project?.path }
        .sorted { $0.date > $1.date }
    }

    private func saveTestRun(_ record: TestRunRecord) throws {
        try fm.createDirectory(at: testRunsDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let url = testRunsDir.appendingPathComponent("\(record.id).json")
        try encoder.encode(record).write(to: url, options: .atomic)
    }

    // MARK: - Loading Verification & Staleness Attachment

    private func verifyLoading(skill: Skill, agent: Agent, inventory: Inventory) -> (status: String, evidence: [String], agentVersion: String?) {
        var evidence: [String] = []
        var blocked = false
        var risky = false

        let check = skill.checks[agent.key]
        if let check, !check.evidence.isEmpty {
            evidence.append("目录发现通过：在 \(agent.title) 扫描路径中找到 \(check.evidence.count) 个入口（\(check.evidence.joined(separator: "、"))）")
        } else {
            blocked = true
            evidence.append("目录未发现：\(agent.title) 的扫描目录中无此 Skill 入口（作用域优先级：\(agent.capabilities.scopePriority)）")
        }

        let localEntries = skill.entries.filter { check?.evidence.contains($0.path) == true }
        if localEntries.contains(where: { $0.issues.contains(where: \.blocking) }) {
            blocked = true
            let kinds = localEntries.flatMap(\.issues).filter(\.blocking).map(\.kind).joined(separator: "、")
            evidence.append("静态阻断项：\(kinds)")
        } else if !localEntries.isEmpty {
            evidence.append("SKILL.md 元数据与软链接解析有效")
        }

        if let check, !check.missingMCPs.isEmpty {
            blocked = true
            evidence.append("缺少必需 MCP 服务：\(check.missingMCPs.joined(separator: "、"))")
        }

        if let check, !check.unsupportedFields.isEmpty {
            risky = true
            evidence.append("存在平台扩展字段差异（\(check.unsupportedFields.joined(separator: "、"))），建议生成适配副本")
        }

        if skill.sources > 1 {
            risky = true
            evidence.append("多源覆盖风险（\(skill.relation)），请核对优先级确保加载目标版本")
        }

        if let budgetReport = inventory.budget.agents.first(where: { $0.agent == agent.key }) {
            if budgetReport.truncationRisk {
                risky = true
                evidence.append("上下文预算预警：\(agent.title) 总描述字符 \(budgetReport.descriptionChars)/\(budgetReport.maxDescriptionChars)，存在截断风险")
            } else {
                evidence.append("描述预算正常：\(budgetReport.descriptionChars)/\(budgetReport.maxDescriptionChars) 字符")
            }
        }

        var agentVersion: String? = nil
        if let execPath = agent.executable {
            agentVersion = probeVersion(executablePath: execPath, args: ["--version"])
            evidence.append("检测到可执行文件：\(execPath)" + (agentVersion.map { " (v\($0))" } ?? ""))
        }

        let status = blocked ? "加载受阻" : (risky ? "加载有风险" : "加载通过")
        return (status, evidence, agentVersion)
    }

    func attachVerificationState(skills: inout [Skill], agents: [Agent]) -> VerificationSummary {
        let suites = loadTestSuites()
        let runs = loadTestRuns()

        // Latest run per (skillName, agent)
        var latestByPair: [String: TestRunRecord] = [:]
        for run in runs {
            let key = "\(run.skillName)|\(run.agent)"
            if latestByPair[key] == nil {
                latestByPair[key] = run
            }
        }

        // Compute current treeRevision only for skills that actually have runs (fast!)
        let testedSkillNames = Set(latestByPair.values.map(\.skillName))
        var currentRevs: [String: (digest: String, tree: String)] = [:]
        for s in skills where testedSkillNames.contains(s.name) {
            if let primary = s.entries.first(where: { !$0.digest.isEmpty }) {
                let dir = URL(fileURLWithPath: primary.real).deletingLastPathComponent()
                let tree = (try? revision(of: dir)) ?? "digest:\(primary.digest)"
                currentRevs[s.name] = (primary.digest, tree)
            }
        }

        var verifiedPairs = 0
        var passedPairs = 0
        var failedPairs = 0
        var stalePairs = 0

        for i in skills.indices {
            let sName = skills[i].name
            var updatedChecks = skills[i].checks
            for agent in agents {
                let pairKey = "\(sName)|\(agent.key)"
                guard let run = latestByPair[pairKey], var check = updatedChecks[agent.key] else { continue }
                verifiedPairs += 1
                let cur = currentRevs[sName]
                let isStale = cur == nil || cur!.digest != run.skillDigest || cur!.tree != run.treeRevision
                check.verifiedAt = run.date
                check.lastRunId = run.id
                check.passedCases = run.passedCount
                check.totalCases = run.caseResults.count
                check.stale = isStale
                if isStale {
                    stalePairs += 1
                    check.loading = "已过期"
                    check.execution = "已过期"
                    check.reasons.append("Skill 文件已变更，上次验证（\(run.overallStatus)）已失效，请重新回归测试。")
                } else {
                    check.loading = run.loadingStatus
                    if run.caseResults.isEmpty {
                        check.execution = "待验证"
                    } else if run.failedCount == 0 {
                        check.execution = "用例通过 (\(run.passedCount)/\(run.caseResults.count))"
                    } else {
                        check.execution = "回归失败 (\(run.passedCount)/\(run.caseResults.count))"
                    }
                    if run.overallStatus == "通过" {
                        passedPairs += 1
                    } else {
                        failedPairs += 1
                    }
                }
                updatedChecks[agent.key] = check
            }
            skills[i] = Skill(
                name: skills[i].name,
                entries: skills[i].entries,
                sources: skills[i].sources,
                relation: skills[i].relation,
                checks: updatedChecks,
                issues: skills[i].issues,
                lockState: skills[i].lockState,
                license: skills[i].license,
                registryStatus: skills[i].registryStatus
            )
        }

        let totalCases = suites.reduce(0) { $0 + $1.cases.count }
        let latestRuns = latestByPair.values.sorted { $0.date > $1.date }
        return VerificationSummary(
            totalSuites: suites.count,
            totalCases: totalCases,
            verifiedPairs: verifiedPairs,
            passedPairs: passedPairs,
            failedPairs: failedPairs,
            stalePairs: stalePairs,
            suites: suites,
            latestRuns: Array(latestRuns.prefix(60))
        )
    }

    // MARK: - Trigger Scoring & Execution Engine Helpers

    private struct TriggerIndex {
        struct Doc {
            let name: String
            let lowerName: String
            let nameTokens: Set<String>
            let posTokens: Set<String>
            let exclTokens: Set<String>
        }
        let docs: [Doc]
        let idf: [String: Double]
    }

    private func splitDescriptionClauses(_ desc: String) -> (positive: String, exclusion: String) {
        let patterns = [
            "(?:不用于|不要用于|不适用于|不触发|切勿用于)[:：]?(.+)",
            "(?i)(?:not for|do not use for|exclude|do not trigger on)[:：]?(.+)"
        ]
        var pos = desc
        var exclParts: [String] = []
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat) {
                let matches = regex.matches(in: pos, range: NSRange(pos.startIndex..., in: pos))
                for m in matches.reversed() {
                    if let fullRange = Range(m.range, in: pos), let grp = Range(m.range(at: 1), in: pos) {
                        exclParts.append(String(pos[grp]).trimmingCharacters(in: .whitespacesAndNewlines))
                        pos.removeSubrange(fullRange)
                    }
                }
            }
        }
        return (pos.trimmingCharacters(in: .whitespacesAndNewlines), exclParts.joined(separator: "；"))
    }

    private func buildTriggerIndex(skills: [Skill]) -> TriggerIndex {
        var docs: [TriggerIndex.Doc] = []
        var df: [String: Int] = [:]
        for s in skills {
            let desc = s.entries.first(where: { !$0.description.isEmpty })?.description ?? ""
            let (pos, excl) = splitDescriptionClauses(desc)
            let nameToks = extractSemanticTokens(s.name.replacingOccurrences(of: "-", with: " "))
            let posToks = extractSemanticTokens(pos).union(nameToks)
            let exclToks = extractSemanticTokens(excl)
            docs.append(TriggerIndex.Doc(
                name: s.name,
                lowerName: s.name.lowercased(),
                nameTokens: nameToks,
                posTokens: posToks,
                exclTokens: exclToks
            ))
            for t in posToks { df[t, default: 0] += 1 }
        }
        let n = Double(max(1, docs.count))
        var idf: [String: Double] = [:]
        for (term, count) in df {
            idf[term] = log((n + 1.0) / (Double(count) + 1.0)) + 1.0
        }
        return TriggerIndex(docs: docs, idf: idf)
    }

    private func scoreTrigger(prompt: String, index: TriggerIndex) -> [TriggerMatchScore] {
        let lowerPrompt = prompt.lowercased()
        let promptTokens = extractSemanticTokens(prompt)
        let promptWeightSum = promptTokens.reduce(0.0) { $0 + (index.idf[$1] ?? 1.2) }
        var results: [TriggerMatchScore] = []

        for doc in index.docs {
            var score = 0.0
            let exactMention = lowerPrompt.contains(doc.lowerName)
                || lowerPrompt.contains("/" + doc.lowerName)
            if exactMention {
                score += 0.55
            }

            let matched = promptTokens.intersection(doc.posTokens)
            let matchedWeight = matched.reduce(0.0) { $0 + (index.idf[$1] ?? 1.0) }
            if promptWeightSum > 0 {
                let coverage = matchedWeight / promptWeightSum
                let docWeightSum = max(1.0, doc.posTokens.reduce(0.0) { $0 + (index.idf[$1] ?? 1.0) })
                let recall = matchedWeight / docWeightSum
                let nameHits = promptTokens.intersection(doc.nameTokens).count
                let nameBoost = doc.nameTokens.isEmpty ? 0.0 : (Double(nameHits) / Double(doc.nameTokens.count)) * 0.20
                score += coverage * 0.65 + recall * 0.35 + nameBoost
            }

            // Exclusion clause suppression
            var excluded = false
            if !doc.exclTokens.isEmpty && !exactMention {
                let exclHit = promptTokens.intersection(doc.exclTokens)
                let exclRatio = Double(exclHit.count) / Double(max(1, min(promptTokens.count, doc.exclTokens.count)))
                if exclHit.count >= 2 && exclRatio >= 0.30 {
                    excluded = true
                    score *= 0.20
                }
            }

            let clamped = min(1.0, (score * 1000).rounded() / 1000)
            if clamped > 0.01 || exactMention {
                results.append(TriggerMatchScore(
                    skillName: doc.name,
                    score: clamped,
                    matchedTerms: matched.sorted().prefix(6).map { $0 },
                    excludedByClause: excluded
                ))
            }
        }

        return results.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.skillName < $1.skillName
        }
    }

    // The command runs with the SkillDock process's own privileges: only the
    // working directory is isolated. Callers must not describe this as a
    // sandbox — the command can still read and write the user's real files.
    private func runExecutionCase(
        _ testCase: SkillTestCase,
        skillName: String,
        skillDir: URL,
        agent: Agent
    ) -> TestCaseResult {
        let start = Date()
        let cmd = testCase.command ?? ""
        let workDir = fm.temporaryDirectory.appendingPathComponent("skilldock-exec-\(UUID().uuidString)")
        try? fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        var env = Platform.environment
        env["SKILL_DIR"] = skillDir.path
        env["SKILL_FILE"] = skillDir.skillFile.path
        env["SKILL_NAME"] = skillName
        env["SKILLDOCK_AGENT"] = agent.key
        if let project { env["SKILLDOCK_PROJECT"] = project.path }

        let shell = Platform.shell
        let timeout = TimeInterval(max(1, min(60, testCase.timeoutSeconds)))
        guard let result = ProcessRunner.run(
            executable: URL(fileURLWithPath: shell.path),
            arguments: [shell.flag, cmd],
            currentDirectory: workDir,
            environment: env,
            timeout: timeout,
            mergeStandardError: true,
            maxOutputBytes: 64 * 1024
        ) else {
            let durationMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return TestCaseResult(
                caseId: testCase.id, title: testCase.title, kind: testCase.kind,
                passed: false, durationMs: durationMs,
                detail: "无法启动命令：找不到 shell（\(shell.path)）",
                topMatches: [], exitCode: -1, outputSnippet: nil
            )
        }

        let durationMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
        let output = result.combinedOutput
        let snippet = String(output.prefix(600))

        if result.timedOut {
            let hint = diagnoseExecutionFailure(exitCode: -1, output: output, timedOut: true, timeoutSeconds: testCase.timeoutSeconds)
            return TestCaseResult(
                caseId: testCase.id, title: testCase.title, kind: testCase.kind,
                passed: false, durationMs: durationMs,
                detail: "执行超时（超过 \(testCase.timeoutSeconds) 秒已中止）· \(hint)",
                topMatches: [], exitCode: -1, outputSnippet: snippet
            )
        }

        let exitCode = result.exitCode
        var reasons: [String] = []
        if exitCode != 0 {
            reasons.append("退出码为 \(exitCode)（期望 0）")
        }
        for needle in testCase.expectContains where !output.contains(needle) {
            reasons.append("输出缺少期望片段「\(needle)」")
        }
        for forbidden in testCase.expectNotContains where output.contains(forbidden) {
            reasons.append("输出包含禁止片段「\(forbidden)」")
        }

        let passed = reasons.isEmpty
        let hint = passed ? "" : diagnoseExecutionFailure(exitCode: exitCode, output: output, timedOut: false, timeoutSeconds: testCase.timeoutSeconds)
        let detail = passed
            ? "执行通过（退出码 0，耗时 \(durationMs) ms）"
            : "执行失败：\(reasons.joined(separator: "；"))\(hint.isEmpty ? "" : " · 可能原因：\(hint)")"

        return TestCaseResult(
            caseId: testCase.id, title: testCase.title, kind: testCase.kind,
            passed: passed, durationMs: durationMs, detail: detail,
            topMatches: [], exitCode: exitCode, outputSnippet: snippet
        )
    }

    private func diagnoseExecutionFailure(exitCode: Int32, output: String, timedOut: Bool, timeoutSeconds: Int) -> String {
        let lower = output.lowercased()
        if timedOut {
            return "命令运行超过 \(timeoutSeconds) 秒未结束，常见原因是脚本在等待手动输入（如 read/input）或网络请求卡住"
        }
        if exitCode == 127 || lower.contains("command not found") || lower.contains("not recognized as an internal") {
            return "缺少外部命令或未加入 PATH，请核对电脑配套软件是否已安装"
        }
        if exitCode == 126 || lower.contains("permission denied") {
            return "文件缺少执行权限（+x）或目录不可写，可先在详情中执行「预览修复」补齐权限"
        }
        if lower.contains("no such file or directory") {
            return "引用的脚本或文件路径不存在，请检查相对路径拼写"
        }
        if lower.contains("syntax error") || lower.contains("unexpected token") || lower.contains("unexpected eof") {
            return "脚本存在语法错误（如括号、引号未闭合或 Shell 语法不兼容）"
        }
        if lower.contains("modulenotfounderror") || lower.contains("cannot find module") {
            return "缺少脚本所需的第三方依赖包（Python/Node 模块未安装）"
        }
        return ""
    }
}
