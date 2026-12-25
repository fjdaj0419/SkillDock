import Foundation

extension Dock {
    func estimateReferencesTokens(_ entry: Entry) -> Int {
        var total = 0
        var visited = Set<String>()
        for ref in entry.references.prefix(32) {
            let url = entry.url.appendingPathComponent(ref)
            let real = url.real.path
            guard visited.insert(real).inserted, url.exists, !url.directory else { continue }
            guard let attrs = try? fm.attributesOfItem(atPath: real),
                  let size = attrs[.size] as? Int, size <= 512 * 1024,
                  let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) else { continue }
            total += estimateTokens(text)
        }
        return total
    }

    // MARK: - V3.0 Context Budget Estimation

    func analyzeBudget(skills: [Skill], agents: [Agent], groups: [SkillGroup]) -> BudgetReport {
        let primaryByName: [String: Entry] = Dictionary(uniqueKeysWithValues: skills.compactMap { s in
            guard let e = s.entries.first(where: { !$0.digest.isEmpty }) ?? s.entries.first else { return nil }
            return (s.name, e)
        })

        let totalDescChars = primaryByName.values.reduce(0) { $0 + $1.descriptionChars }
        let totalMetaTokens = primaryByName.values.reduce(0) { $0 + $1.metadataTokens }
        let totalBodyTokens = primaryByName.values.reduce(0) { $0 + $1.bodyTokens }
        let totalRefTokens = primaryByName.values.reduce(0) { $0 + $1.referencesTokens }
        let totalAllTokens = primaryByName.values.reduce(0) { $0 + $1.totalTokens }

        var agentReports: [AgentBudgetReport] = []
        for agent in agents {
            let visibleSkills = skills.filter { s in
                guard let check = s.checks[agent.key] else { return false }
                return !check.evidence.isEmpty
            }
            var items: [SkillBudgetItem] = []
            var descChars = 0
            var metaTokens = 0
            var bodyTokens = 0
            var refTokens = 0
            var allTokens = 0

            for s in visibleSkills {
                let evidenceSet = Set(s.checks[agent.key]?.evidence ?? [])
                let entry = s.entries.first(where: { evidenceSet.contains($0.path) && !$0.digest.isEmpty })
                    ?? s.entries.first(where: { evidenceSet.contains($0.path) })
                    ?? primaryByName[s.name]
                guard let entry else { continue }
                descChars += entry.descriptionChars
                metaTokens += entry.metadataTokens
                bodyTokens += entry.bodyTokens
                refTokens += entry.referencesTokens
                allTokens += entry.totalTokens
                items.append(SkillBudgetItem(
                    name: s.name,
                    descriptionChars: entry.descriptionChars,
                    metadataTokens: entry.metadataTokens,
                    bodyTokens: entry.bodyTokens,
                    referencesTokens: entry.referencesTokens,
                    totalTokens: entry.totalTokens,
                    lineCount: entry.lineCount
                ))
            }

            let maxDesc = max(1, agent.capabilities.maxDescriptionChars)
            let maxSkills = max(1, agent.capabilities.recommendedMaxSkills)
            let ctxBudget = max(1, agent.capabilities.contextBudgetTokens)
            let util = Double(descChars) / Double(maxDesc)
            let truncationRisk = descChars > maxDesc || visibleSkills.count > maxSkills

            let impactLevel: String
            if truncationRisk {
                impactLevel = "超限"
            } else if util >= 0.75 || Double(visibleSkills.count) / Double(maxSkills) >= 0.85 {
                impactLevel = "高"
            } else if util >= 0.45 || visibleSkills.count >= max(8, maxSkills / 2) {
                impactLevel = "中"
            } else {
                impactLevel = "低"
            }

            let advice: String
            if descChars > maxDesc {
                let over = descChars - maxDesc
                advice = "描述总字符超出 \(agent.title) 推荐上限 \(over) 字符，列表注入时存在截断或省略风险；建议通过「任务分组」按场景启用，或精简过长 description。"
            } else if visibleSkills.count > maxSkills {
                advice = "当前加载 \(visibleSkills.count) 个 Skill（建议 ≤ \(maxSkills) 个），过多候选项会增加首轮提示词开销并提高自动触发竞争，建议拆分任务分组按需启用。"
            } else if impactLevel == "高" {
                advice = "描述预算使用率已达 \(Int((util * 100).rounded()))%，新增 Skill 前建议复查冗余或重叠项。"
            } else if visibleSkills.isEmpty {
                advice = "该 Agent 当前未加载任何 Skill。"
            } else {
                advice = "当前加载规模与描述开销处于健康区间（描述预算占比 \(Int((util * 100).rounded()))%）。"
            }

            let topHeavy = items.sorted {
                if $0.totalTokens != $1.totalTokens { return $0.totalTokens > $1.totalTokens }
                return $0.descriptionChars > $1.descriptionChars
            }.prefix(6)

            agentReports.append(AgentBudgetReport(
                agent: agent.key,
                agentTitle: agent.title,
                installedCount: visibleSkills.count,
                recommendedMaxSkills: maxSkills,
                descriptionChars: descChars,
                maxDescriptionChars: maxDesc,
                descriptionUtilization: (util * 1000).rounded() / 1000,
                truncationRisk: truncationRisk,
                metadataTokens: metaTokens,
                bodyTokens: bodyTokens,
                referencesTokens: refTokens,
                totalTokens: allTokens,
                contextBudgetTokens: ctxBudget,
                loadImpactLevel: impactLevel,
                topHeavySkills: Array(topHeavy),
                advice: advice
            ))
        }

        var groupSummaries: [GroupBudgetSummary] = []
        for g in groups {
            var installedCount = 0
            var missing: [String] = []
            var gDesc = 0
            var gMeta = 0
            var gBody = 0
            var gRef = 0
            var gTotal = 0
            for name in g.skills {
                if let e = primaryByName[name] {
                    installedCount += 1
                    gDesc += e.descriptionChars
                    gMeta += e.metadataTokens
                    gBody += e.bodyTokens
                    gRef += e.referencesTokens
                    gTotal += e.totalTokens
                } else {
                    missing.append(name)
                }
            }
            let savedDesc = max(0, totalDescChars - gDesc)
            let savedTokens = max(0, totalAllTokens - gTotal)
            let reduction = totalDescChars > 0
                ? Int((Double(savedDesc) / Double(totalDescChars) * 100).rounded())
                : 0
            groupSummaries.append(GroupBudgetSummary(
                groupId: g.id,
                groupName: g.name,
                skillCount: g.skills.count,
                installedSkillCount: installedCount,
                missingSkills: missing,
                descriptionChars: gDesc,
                metadataTokens: gMeta,
                bodyTokens: gBody,
                referencesTokens: gRef,
                totalTokens: gTotal,
                savedDescriptionChars: savedDesc,
                savedTokens: savedTokens,
                reductionPercent: reduction
            ))
        }

        return BudgetReport(
            totalSkills: skills.count,
            totalDescriptionChars: totalDescChars,
            totalMetadataTokens: totalMetaTokens,
            totalBodyTokens: totalBodyTokens,
            totalReferencesTokens: totalRefTokens,
            totalAllTokens: totalAllTokens,
            agents: agentReports,
            groups: groupSummaries
        )
    }

    // MARK: - V3.0 Functional Overlap & Clustering Analysis

    func analyzeOverlap(skills: [Skill], agents: [Agent]) -> OverlapAnalysis {
        struct Profile {
            let name: String
            let tokens: Set<String>
            let tools: Set<String>
            let activeAgents: Set<String>
        }

        let profiles: [Profile] = skills.compactMap { s in
            let desc = s.entries.first(where: { !$0.description.isEmpty })?.description ?? ""
            let tokens = extractSemanticTokens(s.name + " " + desc)
            guard tokens.count >= 3 else { return nil }
            let tools = Set(s.entries.flatMap { $0.mcpDeps.map { "mcp:\($0)" } + $0.commands + $0.allowedTools })
            let active = Set(agents.compactMap { a in
                (s.checks[a.key]?.evidence.isEmpty == false) ? a.title : nil
            })
            return Profile(name: s.name, tokens: tokens, tools: tools, activeAgents: active)
        }

        guard profiles.count >= 2 else {
            return OverlapAnalysis()
        }

        var pairs: [OverlapPair] = []
        for i in 0..<profiles.count {
            for j in (i + 1)..<profiles.count {
                let a = profiles[i]
                let b = profiles[j]
                let sharedKw = a.tokens.intersection(b.tokens)
                let sharedTools = a.tools.intersection(b.tools)
                let unionCount = max(1, a.tokens.union(b.tokens).count)
                let minCount = max(1, min(a.tokens.count, b.tokens.count))
                let jaccard = Double(sharedKw.count) / Double(unionCount)
                let containment = Double(sharedKw.count) / Double(minCount)
                // Blended semantic score (Jaccard + containment) + tool overlap bonus
                let toolBonus = min(0.18, Double(sharedTools.count) * 0.06)
                let rawScore = (jaccard * 0.65 + containment * 0.35 + toolBonus) * 100.0
                let score = min(100, Int(rawScore.rounded()))

                guard (sharedKw.count >= 3 && score >= 28) || (sharedKw.count >= 2 && sharedTools.count >= 1 && score >= 32) else {
                    continue
                }

                let sharedAgents = a.activeAgents.intersection(b.activeAgents).sorted()
                let riskLevel: String
                if score >= 55 || (score >= 42 && !sharedAgents.isEmpty) {
                    riskLevel = "高竞争"
                } else if score >= 36 {
                    riskLevel = "中重叠"
                } else {
                    riskLevel = "弱关联"
                }

                let rec: String
                if riskLevel == "高竞争" {
                    let agentNote = sharedAgents.isEmpty ? "" : "（同时生效于 \(sharedAgents.joined(separator: "、"))）"
                    rec = "两者触发语义高度接近\(agentNote)，建议：1) 在 description 中补充明确「不用于…」排除边界；2) 使用「任务分组」按场景隔离启用；3) 在测试中心添加边界竞争用例验证。"
                } else if riskLevel == "中重叠" {
                    rec = "存在部分职责重叠，建议在描述首句突出各自的核心适用前提，避免模型误选。"
                } else {
                    rec = "存在共同领域词或依赖，可按需归入同一任务分组协同使用。"
                }

                pairs.append(OverlapPair(
                    id: "ov-\(a.name)-\(b.name)",
                    skillA: a.name,
                    skillB: b.name,
                    score: score,
                    riskLevel: riskLevel,
                    sharedKeywords: sharedKw.sorted().prefix(8).map { $0 },
                    sharedTools: sharedTools.sorted().prefix(6).map { $0 },
                    sharedAgents: sharedAgents,
                    recommendation: rec
                ))
            }
        }

        pairs.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.id < $1.id
        }

        // Build connected-component clusters across ALL medium/high overlap pairs (before display cap)
        let strongPairs = pairs.filter { $0.score >= 36 }
        var adj: [String: Set<String>] = [:]
        for p in strongPairs {
            adj[p.skillA, default: []].insert(p.skillB)
            adj[p.skillB, default: []].insert(p.skillA)
        }

        var visited = Set<String>()
        var clusters: [OverlapCluster] = []
        for node in adj.keys.sorted() where !visited.contains(node) {
            var comp: [String] = []
            var queue = [node]
            visited.insert(node)
            while !queue.isEmpty {
                let curr = queue.removeFirst()
                comp.append(curr)
                for nxt in adj[curr] ?? [] where !visited.contains(nxt) {
                    visited.insert(nxt)
                    queue.append(nxt)
                }
            }
            comp.sort()
            let compSet = Set(comp)
            let compPairs = strongPairs.filter { compSet.contains($0.skillA) && compSet.contains($0.skillB) }
            let avg = compPairs.isEmpty ? 0 : Int((Double(compPairs.reduce(0) { $0 + $1.score }) / Double(compPairs.count)).rounded())
            var kwFreq: [String: Int] = [:]
            for p in compPairs {
                for kw in p.sharedKeywords { kwFreq[kw, default: 0] += 1 }
            }
            let topKw = kwFreq.sorted {
                if $0.value != $1.value { return $0.value > $1.value }
                return $0.key < $1.key
            }.prefix(5).map(\.key)
            let title = topKw.isEmpty ? "功能重叠簇（\(comp.count) 项）" : "\(topKw.prefix(3).joined(separator: " / ")) 重叠簇"
            let advice = "该簇包含 \(comp.count) 个功能相近的 Skill（平均相似度 \(avg)%）。建议保留 1 个主力 Skill 常驻，其余移入独立任务分组或通过边界测试用例确认触发分工。"
            clusters.append(OverlapCluster(
                id: "cluster-\(comp.joined(separator: "-").prefix(32))",
                title: title,
                skills: comp,
                avgScore: avg,
                topKeywords: topKw,
                advice: advice
            ))
        }
        clusters.sort {
            if $0.skills.count != $1.skills.count { return $0.skills.count > $1.skills.count }
            return $0.avgScore > $1.avgScore
        }

        let highCount = pairs.filter { $0.riskLevel == "高竞争" }.count
        let uniqueSkills = Set(pairs.flatMap { [$0.skillA, $0.skillB] }).count

        // Cap displayed pairs while guaranteeing representation from every overlap cluster
        var displayPairs: [OverlapPair] = []
        if pairs.count > 64 {
            var seenIds = Set<String>()
            for c in clusters {
                let cSet = Set(c.skills)
                for p in pairs where cSet.contains(p.skillA) && cSet.contains(p.skillB) {
                    if seenIds.insert(p.id).inserted { displayPairs.append(p) }
                    if displayPairs.filter({ cSet.contains($0.skillA) && cSet.contains($0.skillB) }).count >= 6 { break }
                }
            }
            for p in pairs where displayPairs.count < 64 {
                if seenIds.insert(p.id).inserted { displayPairs.append(p) }
            }
            displayPairs.sort {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.id < $1.id
            }
        } else {
            displayPairs = pairs
        }

        return OverlapAnalysis(
            pairs: displayPairs,
            clusters: clusters,
            highCompetitionCount: highCount,
            overlapSkillCount: uniqueSkills
        )
    }
}
