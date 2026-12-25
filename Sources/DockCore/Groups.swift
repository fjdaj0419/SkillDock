import Foundation

extension Dock {
    public var globalGroupsFile: URL { store.appendingPathComponent("groups.json") }

    public var projectGroupsFile: URL? {
        guard let project else { return nil }
        let key = hash(Data(project.path.utf8)).prefix(16)
        return store.appendingPathComponent("Groups/project-\(key).json")
    }

    private var groupSwitchesDir: URL { store.appendingPathComponent("GroupSwitches") }

    private func decodeGroups(from url: URL) -> [SkillGroup] {
        guard url.exists, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SkillGroup].self, from: data)) ?? []
    }

    private func writeGroups(_ groups: [SkillGroup], to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(),
                               withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(groups).write(to: url, options: .atomic)
    }

    public func loadGroups() -> [SkillGroup] {
        var combined = decodeGroups(from: globalGroupsFile)
        if let projURL = projectGroupsFile {
            let projGroups = decodeGroups(from: projURL)
            let projIds = Set(projGroups.map(\.id))
            combined.removeAll { projIds.contains($0.id) }
            combined.append(contentsOf: projGroups)
        }
        return combined.sorted {
            if $0.scope != $1.scope { return $0.scope == "project" }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    @discardableResult
    public func saveGroup(_ input: SkillGroup) throws -> SkillGroup {
        let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48 else {
            throw DockError("请输入 1 至 48 个字符的分组名称。")
        }
        let scope = input.scope == "project" ? "project" : "global"
        let fileURL: URL
        if scope == "project" {
            guard let projURL = projectGroupsFile else {
                throw DockError("当前未选择项目目录，无法保存项目级分组。")
            }
            fileURL = projURL
        } else {
            fileURL = globalGroupsFile
        }

        let cleanSkills = dedupStrings(input.skills)
        guard !cleanSkills.isEmpty else {
            throw DockError("请至少为分组选择 1 个 Skill。")
        }
        let cleanAgents = dedupStrings(input.targetAgents)

        let rawId = input.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = Dock.slugifyAgentKey(rawId.isEmpty ? name : rawId)
        let id = slug.isEmpty ? "group-\(hash(Data(name.utf8)).prefix(8))" : slug

        let saved = SkillGroup(
            id: id,
            name: name,
            description: input.description.trimmingCharacters(in: .whitespacesAndNewlines),
            scope: scope,
            skills: cleanSkills,
            targetAgents: cleanAgents,
            updatedAt: Date()
        )

        var list = decodeGroups(from: fileURL)
        if let idx = list.firstIndex(where: { $0.id == id }) {
            list[idx] = saved
        } else {
            list.append(saved)
        }
        try writeGroups(list, to: fileURL)
        return saved
    }

    public func deleteGroup(id: String) throws {
        var removed = false
        if let projURL = projectGroupsFile {
            var projList = decodeGroups(from: projURL)
            let before = projList.count
            projList.removeAll { $0.id == id }
            if projList.count < before {
                try writeGroups(projList, to: projURL)
                removed = true
            }
        }
        var globalList = decodeGroups(from: globalGroupsFile)
        let before = globalList.count
        globalList.removeAll { $0.id == id }
        if globalList.count < before {
            try writeGroups(globalList, to: globalGroupsFile)
            removed = true
        }
        guard removed else {
            throw DockError("未找到分组：\(id)")
        }
    }

    public func suggestGroups(from skills: [Skill]? = nil) -> [SkillGroup] {
        let pool = skills ?? scan().skills
        guard !pool.isEmpty else { return [] }

        let templates: [(id: String, name: String, desc: String, patterns: [String])] = [
            ("dev-architecture", "代码理解与架构分析", "代码阅读、知识图谱、差异分析与架构可视化相关 Skill",
             ["understand", "archify", "trace", "code", "diff", "git", "review", "refactor", "cmake", "ros2", "cli-anything"]),
            ("web-automation", "浏览器与自动化工具", "网页操控、桌面 GUI 控制、CLI 编排与工作流自动化",
             ["browser", "orca", "computer", "web", "crawl", "scrape", "orchestration", "swarm", "workflow"]),
            ("content-media", "内容创作与演示制作", "视频讲解、PPT 制作、图表可视化、文档润色与科普拆解",
             ["ppt", "chart", "video", "teardown", "humanizer", "eli5", "vibe", "ui", "openui", "param-panel"]),
            ("skill-engineering", "Skill 工程与质量维护", "创建、评测、改进 Skill 以及自我迭代与知识库组织",
             ["skill", "meta", "improve", "proactive", "icm", "distilly", "learn", "find-skills"]),
            ("embedded-hardware", "固件与硬件开发", "嵌入式固件编译、调试、烧录与设备验收",
             ["passport", "firmware", "esp", "device", "flash", "hardware", "ros"])
        ]

        var suggested: [SkillGroup] = []
        let existingIds = Set(loadGroups().map(\.id))
        for tpl in templates {
            let matched = pool.filter { s in
                let hay = (s.name + " " + (s.entries.first?.description ?? "")).lowercased()
                return tpl.patterns.contains { hay.contains($0) }
            }.map(\.name)
            if matched.count >= 2 && !existingIds.contains(tpl.id) {
                suggested.append(SkillGroup(
                    id: tpl.id,
                    name: tpl.name,
                    description: tpl.desc,
                    scope: project != nil ? "project" : "global",
                    skills: matched,
                    targetAgents: [],
                    updatedAt: Date()
                ))
            }
        }
        return suggested
    }

    // MARK: - On-Demand Group Activation (Preview / Apply / Rollback)

    public func previewGroupActivation(_ request: GroupActivationRequest) throws -> GroupActivationPlan {
        guard let group = loadGroups().first(where: { $0.id == request.groupId }) else {
            throw DockError("未找到任务分组：\(request.groupId)")
        }
        guard let targetLoc = locations.first(where: { $0.key == request.targetLocation }) else {
            throw DockError("未找到目标安装目录：\(request.targetLocation)")
        }
        guard ["additive", "exclusive"].contains(request.mode) else {
            throw DockError("切换模式无效，请选择 additive（增量启用）或 exclusive（独占切换）。")
        }

        let inventory = scan()
        let skillByName = Dictionary(uniqueKeysWithValues: inventory.skills.map { ($0.name, $0) })
        let targetAgent = inventory.agents.first { $0.key == targetLoc.agent }
        let currentInTarget = inventory.entries.filter { $0.root == targetLoc.key }
        let currentNames = Set(currentInTarget.map(\.name))
        let desiredSet = Set(group.skills)

        let beforeMetrics = summarizeEntries(currentInTarget)

        var steps: [Plan] = []
        var skipped: [String] = []
        var warnings: [String] = []
        var projectedEntries = currentInTarget

        // 1. Add missing group skills into target location
        for skillName in group.skills {
            if currentNames.contains(skillName) {
                skipped.append("\(skillName)（已在 \(targetLoc.title) 中启用）")
                continue
            }
            guard let skill = skillByName[skillName],
                  let sourceEntry = pickPrimarySource(for: skill) else {
                warnings.append("分组中的 Skill「\(skillName)」在本机尚未安装或无法读取，已跳过。")
                continue
            }
            let needsAdapt: Bool
            if request.adaptIfNeeded, let agent = targetAgent {
                let supported = Set(agent.capabilities.supportedFrontmatter.map { $0.lowercased() })
                needsAdapt = sourceEntry.frontmatterKeys.contains { !supported.contains($0.lowercased()) }
            } else {
                needsAdapt = false
            }
            let action = needsAdapt ? "adapt" : "link"
            do {
                let plan = try preview(Request(action, source: sourceEntry.path, target: targetLoc.key))
                steps.append(plan)
                projectedEntries.append(sourceEntry)
            } catch {
                warnings.append("无法为「\(skillName)」生成启用预览：\(error.localizedDescription)")
            }
        }

        // 2. If exclusive mode, disable/unlink entries in target location outside the group
        if request.mode == "exclusive" {
            for entry in currentInTarget where !desiredSet.contains(entry.name) {
                let action = entry.link != nil ? "unlink" : "disable"
                do {
                    let plan = try preview(Request(action, source: entry.path))
                    steps.append(plan)
                    projectedEntries.removeAll { $0.path == entry.path }
                } catch {
                    warnings.append("无法停用组外项「\(entry.name)」：\(error.localizedDescription)")
                }
            }
        }

        let afterMetrics = summarizeEntries(projectedEntries)

        return GroupActivationPlan(
            request: request,
            groupName: group.name,
            locationTitle: targetLoc.title,
            steps: steps,
            skipped: skipped,
            warnings: warnings,
            beforeCount: beforeMetrics.count,
            afterCount: afterMetrics.count,
            beforeDescriptionChars: beforeMetrics.descChars,
            afterDescriptionChars: afterMetrics.descChars,
            beforeTotalTokens: beforeMetrics.totalTokens,
            afterTotalTokens: afterMetrics.totalTokens
        )
    }

    @discardableResult
    public func applyGroupActivation(_ plan: GroupActivationPlan) throws -> GroupSwitchRecord {
        guard !plan.steps.isEmpty else {
            throw DockError("目标目录已经完全匹配该分组，无需执行任何变更。")
        }
        try fm.createDirectory(at: groupSwitchesDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let recordId = UUID().uuidString
        var completedIds: [String] = []
        var failureDetail: String?

        for step in plan.steps {
            do {
                let rec = try apply(step)
                completedIds.append(rec.id)
            } catch {
                failureDetail = "步骤「\(step.name) · \(step.request.action)」失败：\(error.localizedDescription)"
                break
            }
        }

        let state: String
        let message: String
        if let failureDetail {
            state = completedIds.isEmpty ? "failed" : "partial"
            message = "\(failureDetail)（已完成 \(completedIds.count)/\(plan.steps.count) 步，可一键回滚已执行步骤）"
        } else {
            state = "applied"
            message = "已切换到分组「\(plan.groupName)」，共完成 \(completedIds.count) 项原子变更并复检通过"
        }

        let root = locations.first { $0.key == plan.request.targetLocation }
        let record = GroupSwitchRecord(
            id: recordId,
            date: Date(),
            project: root?.project == true ? project?.path : nil,
            groupId: plan.request.groupId,
            groupName: plan.groupName,
            targetLocation: plan.request.targetLocation,
            mode: plan.request.mode,
            transactionIds: completedIds,
            state: state,
            message: message,
            restored: nil
        )
        try saveGroupSwitchRecord(record)
        recordAudit(action: "group.activate", target: plan.groupName,
                    outcome: failureDetail == nil ? "ok" : "failed",
                    detail: "\(plan.request.targetLocation) (\(plan.request.mode)) · \(message)")
        if let failureDetail {
            throw DockError("\(failureDetail)（记录编号：\(recordId)）")
        }
        return record
    }

    public func groupHistory() -> [GroupSwitchRecord] {
        guard groupSwitchesDir.exists else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? fm.contentsOfDirectory(at: groupSwitchesDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(GroupSwitchRecord.self, from: data)
        }
        .filter { $0.project == nil || $0.project == project?.path }
        .sorted { $0.date > $1.date }
    }

    @discardableResult
    public func rollbackGroupActivation(id: String) throws -> GroupSwitchRecord {
        guard UUID(uuidString: id) != nil else { throw DockError("分组切换记录编号无效。") }
        let url = groupSwitchesDir.appendingPathComponent("\(id).json")
        guard url.exists else { throw DockError("未找到分组切换记录：\(id)") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var record = try decoder.decode(GroupSwitchRecord.self, from: Data(contentsOf: url))
        guard ["applied", "partial"].contains(record.state) else {
            throw DockError("该分组切换记录已恢复或无可回滚步骤。")
        }

        var rolled = 0
        for txId in record.transactionIds.reversed() {
            let restorePlan = try preview(Request("restore", source: txId))
            _ = try apply(restorePlan)
            rolled += 1
        }
        record.state = "restored"
        record.restored = Date()
        record.message = "已按逆序回滚全部 \(rolled) 项变更，目录恢复至切换前状态"
        try saveGroupSwitchRecord(record)
        recordAudit(action: "group.rollback", target: record.groupName, outcome: "ok", detail: record.message)
        return record
    }

    private func saveGroupSwitchRecord(_ record: GroupSwitchRecord) throws {
        try fm.createDirectory(at: groupSwitchesDir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let url = groupSwitchesDir.appendingPathComponent("\(record.id).json")
        try encoder.encode(record).write(to: url, options: .atomic)
    }

    private func pickPrimarySource(for skill: Skill) -> Entry? {
        if let shared = skill.entries.first(where: { $0.root == "shared" && !$0.digest.isEmpty }) {
            return shared
        }
        if let physical = skill.entries.first(where: { $0.link == nil && !$0.digest.isEmpty }) {
            return physical
        }
        return skill.entries.first(where: { !$0.digest.isEmpty })
    }

    private func summarizeEntries(_ entries: [Entry]) -> (count: Int, descChars: Int, totalTokens: Int) {
        var seen = Set<String>()
        var count = 0
        var chars = 0
        var tokens = 0
        for e in entries where seen.insert(e.name).inserted {
            count += 1
            chars += e.descriptionChars
            tokens += e.totalTokens
        }
        return (count, chars, tokens)
    }

    private func dedupStrings(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in values {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}
