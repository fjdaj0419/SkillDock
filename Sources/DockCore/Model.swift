import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct DockError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

let fm = FileManager.default

extension URL {
    // Foundation may shorten /private/tmp to /tmp while listing the same directory
    // with its full path. Resolve the existing prefix even for a new destination.
    var real: URL {
        var cursor = absoluteURL
        var suffix = [String]()
        while cursor.path != "/" {
            if let raw = realpath(cursor.path, nil) {
                defer { free(raw) }
                cursor = URL(fileURLWithPath: String(cString: raw))
                break
            }
            suffix.append(cursor.lastPathComponent)
            cursor.deleteLastPathComponent()
        }
        return suffix.reversed().reduce(cursor) { $0.appendingPathComponent($1) }
    }

    public var entryURL: URL {
        deletingLastPathComponent().real.appendingPathComponent(lastPathComponent)
    }
    var symlink: String? { try? fm.destinationOfSymbolicLink(atPath: path) }
    var exists: Bool { fm.fileExists(atPath: path) || symlink != nil }
    var directory: Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
    var skillFile: URL { appendingPathComponent("SKILL.md") }
}

public struct Location: Codable {
    public let key: String
    public let title: String
    public let path: String
    public let agent: String
    public let project: Bool
    public var status = "已扫描"
    public var issue: String?
    public var url: URL { URL(fileURLWithPath: path) }
}

public struct Agent: Codable {
    public let key: String
    public let title: String
    public let executable: String?
    public let config: String?
    public let shortTitle: String
    public let userPath: String
    public let projectPath: String?
    public let builtin: Bool
    public let detected: Bool
    public let enabled: Bool
    public let supportsShared: Bool
    public let reservedFolders: [String]
    public let ignoreEntries: [String]
    public let color: String
    public let region: String
    public let capabilities: AgentCapabilities

    public init(key: String, title: String, executable: String?, config: String?,
                shortTitle: String? = nil, userPath: String = "", projectPath: String? = nil,
                builtin: Bool = true, detected: Bool = true, enabled: Bool = true,
                supportsShared: Bool = false, reservedFolders: [String] = [],
                ignoreEntries: [String] = [], color: String = "#0044FF", region: String = "global",
                capabilities: AgentCapabilities = AgentCapabilities()) {
        self.key = key
        self.title = title
        self.executable = executable
        self.config = config
        self.shortTitle = shortTitle ?? title
        self.userPath = userPath
        self.projectPath = projectPath
        self.builtin = builtin
        self.detected = detected
        self.enabled = enabled
        self.supportsShared = supportsShared
        self.reservedFolders = reservedFolders
        self.ignoreEntries = ignoreEntries
        self.color = color
        self.region = region
        self.capabilities = capabilities
    }
}

public struct Issue: Codable, Hashable {
    public let kind: String
    public let detail: String
    public let advice: String
    public let blocking: Bool
    public let category: String
    public let file: String?
    public let line: Int?
    public let snippet: String?

    public init(_ kind: String, _ detail: String, _ advice: String,
                blocking: Bool = false, category: String = "format",
                file: String? = nil, line: Int? = nil, snippet: String? = nil) {
        self.kind = kind
        self.detail = detail
        self.advice = advice
        self.blocking = blocking
        self.category = category
        self.file = file
        self.line = line
        self.snippet = snippet
    }
}

public struct RuntimeRequirement: Codable, Hashable {
    public let runtime: String
    public let requirement: String
    public let detectedVersion: String?
    public let satisfied: Bool
}

public struct RuntimeInfo: Codable, Equatable {
    public let name: String
    public let path: String?
    public let version: String?
}

public struct SecurityFinding: Codable, Hashable {
    public let severity: String // "high" | "medium" | "low"
    public let kind: String
    public let file: String
    public let detail: String
    public let advice: String
    public let line: Int?
    public let snippet: String?

    public init(severity: String, kind: String, file: String, detail: String, advice: String,
                line: Int? = nil, snippet: String? = nil) {
        self.severity = severity
        self.kind = kind
        self.file = file
        self.detail = detail
        self.advice = advice
        self.line = line
        self.snippet = snippet
    }
}

public struct Entry: Codable {
    public let root: String
    public let path: String
    public let real: String
    public let link: String?
    public let folder: String
    public var name: String
    public var description = ""
    public var version = ""
    public var compatibility = ""
    public var digest = ""
    public var issues: [Issue] = []
    public var commands: [String] = []
    public var references: [String] = []
    // V2.0 fields
    public var lineCount: Int = 0
    public var estimatedTokens: Int = 0
    public var frontmatterKeys: [String] = []
    public var allowedTools: [String] = []
    public var envVars: [String] = []
    public var skillDeps: [String] = []
    public var mcpDeps: [String] = []
    public var runtimes: [RuntimeRequirement] = []
    public var securityFindings: [SecurityFinding] = []
    public var fixable: Bool = false
    // V3.0 context breakdown fields
    public var descriptionChars: Int = 0
    public var metadataTokens: Int = 0
    public var bodyTokens: Int = 0
    public var referencesTokens: Int = 0
    public var totalTokens: Int = 0
    // V4.0 governance metadata fields
    public var license: String = ""
    public var maintainer: String = ""
    public var url: URL { URL(fileURLWithPath: path) }
}

public struct AgentCheck: Codable {
    public let status: String
    public let evidence: [String]
    public var loading = "待验证"
    public var execution = "待验证"
    // V2.0 compatibility explanation fields
    public var unsupportedFields: [String] = []
    public var missingMCPs: [String] = []
    public var reasons: [String] = []
    public var adaptable: Bool = false
    // V3.0 verification tracking fields
    public var verifiedAt: Date? = nil
    public var stale: Bool = false
    public var lastRunId: String? = nil
    public var passedCases: Int = 0
    public var totalCases: Int = 0
}

public struct Skill: Codable {
    public let name: String
    public let entries: [Entry]
    public let sources: Int
    public let relation: String
    public let checks: [String: AgentCheck]
    public let issues: [Issue]
    public var lockState: String = "unlocked" // "locked" | "drifted" | "unlocked"
    // V4.0 governance fields
    public var license: String = ""
    public var registryStatus: String = "" // "" | "active" | "deprecated" | "yanked"
    public var shared: Bool { entries.count > 1 && sources == 1 }
}

public struct MCPServer: Codable, Equatable {
    public let name: String
    public let agent: String
    public let agentTitle: String
    public let scope: String // "user" | "project"
    public let configPath: String
    public let format: String // "json" | "toml" | "yaml"
    public let transport: String // "stdio" | "sse" | "streamable-http" | "unknown"
    public let endpoint: String // command + args or redacted URL
    public let enabled: Bool
    public let envKeys: [String]
    public let plaintextSecrets: [String]
    public let port: Int?
    public let transportSupported: Bool
}

public struct MCPConfigSource: Codable, Equatable {
    public let agent: String
    public let agentTitle: String
    public let scope: String
    public let path: String
    public let format: String
    public let status: String // "已读取" | "无 MCP 项" | "解析失败"
    public let serverCount: Int
    public let issue: String?
}

public struct MCPConflict: Codable, Equatable {
    public let kind: String // "配置不一致" | "明文密钥风险" | "传输不兼容" | "端口冲突" | "Skill 缺失 MCP"
    public let severity: String // "high" | "medium" | "low"
    public let server: String
    public let agents: [String]
    public let detail: String
    public let advice: String
}

public struct MCPInventory: Codable, Equatable {
    public let servers: [MCPServer]
    public let sources: [MCPConfigSource]
    public let conflicts: [MCPConflict]

    public init(servers: [MCPServer] = [], sources: [MCPConfigSource] = [], conflicts: [MCPConflict] = []) {
        self.servers = servers
        self.sources = sources
        self.conflicts = conflicts
    }
}

public struct ConflictItem: Codable, Equatable {
    public let id: String
    public let kind: String // "循环依赖" | "缺失依赖" | "同名覆盖" | "触发词重叠" | "指令冲突" | "安全风险" | "字段差异"
    public let severity: String // "high" | "medium" | "low"
    public let skills: [String]
    public let detail: String
    public let advice: String
    public let evidence: [String]
}

public struct LockedSkill: Codable, Equatable {
    public let name: String
    public let realPath: String
    public let treeRevision: String
    public let skillDigest: String
    public let version: String
    public let entries: [String]
    public let lockedAt: Date
}

public struct Lockfile: Codable, Equatable {
    public var schemaVersion: Int = 1
    public var updatedAt: Date
    public var project: String?
    public var skills: [LockedSkill]
}

public struct SkillLockCheck: Codable, Equatable {
    public let name: String
    public let state: String // "locked" | "drifted" | "missing" | "unlocked"
    public let lockedDigest: String?
    public let currentDigest: String?
    public let lockedRevision: String?
    public let currentRevision: String?
    public let lockedVersion: String?
    public let currentVersion: String?
    public let lockedAt: Date?
    public let detail: String
}

public struct LockStatus: Codable, Equatable {
    public let path: String
    public let exists: Bool
    public let updatedAt: Date?
    public let lockedCount: Int
    public let driftedCount: Int
    public let missingCount: Int
    public let unlockedCount: Int
    public let items: [SkillLockCheck]

    public init(path: String = "", exists: Bool = false, updatedAt: Date? = nil,
                lockedCount: Int = 0, driftedCount: Int = 0, missingCount: Int = 0,
                unlockedCount: Int = 0, items: [SkillLockCheck] = []) {
        self.path = path
        self.exists = exists
        self.updatedAt = updatedAt
        self.lockedCount = lockedCount
        self.driftedCount = driftedCount
        self.missingCount = missingCount
        self.unlockedCount = unlockedCount
        self.items = items
    }
}

// MARK: - V3.0 Models (Groups, Budget, Overlap, MCP Sync, Test Center)

public struct SkillGroup: Codable, Equatable {
    public var id: String
    public var name: String
    public var description: String
    public var scope: String // "global" | "project"
    public var skills: [String]
    public var targetAgents: [String]
    public var updatedAt: Date

    public init(id: String, name: String, description: String = "", scope: String = "global",
                skills: [String] = [], targetAgents: [String] = [], updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.description = description
        self.scope = scope
        self.skills = skills
        self.targetAgents = targetAgents
        self.updatedAt = updatedAt
    }
}

public struct GroupBudgetSummary: Codable, Equatable {
    public let groupId: String
    public let groupName: String
    public let skillCount: Int
    public let installedSkillCount: Int
    public let missingSkills: [String]
    public let descriptionChars: Int
    public let metadataTokens: Int
    public let bodyTokens: Int
    public let referencesTokens: Int
    public let totalTokens: Int
    public let savedDescriptionChars: Int
    public let savedTokens: Int
    public let reductionPercent: Int
}

public struct GroupActivationRequest: Codable, Equatable {
    public let groupId: String
    public let targetLocation: String
    public let mode: String // "additive" | "exclusive"
    public let adaptIfNeeded: Bool

    public init(groupId: String, targetLocation: String, mode: String = "exclusive", adaptIfNeeded: Bool = true) {
        self.groupId = groupId
        self.targetLocation = targetLocation
        self.mode = mode
        self.adaptIfNeeded = adaptIfNeeded
    }
}

public struct GroupActivationPlan: Codable, Equatable {
    public let request: GroupActivationRequest
    public let groupName: String
    public let locationTitle: String
    public let steps: [Plan]
    public let skipped: [String]
    public let warnings: [String]
    public let beforeCount: Int
    public let afterCount: Int
    public let beforeDescriptionChars: Int
    public let afterDescriptionChars: Int
    public let beforeTotalTokens: Int
    public let afterTotalTokens: Int
}

public struct GroupSwitchRecord: Codable, Equatable {
    public let id: String
    public let date: Date
    public let project: String?
    public let groupId: String
    public let groupName: String
    public let targetLocation: String
    public let mode: String
    public let transactionIds: [String]
    public var state: String // "applied" | "partial" | "restored" | "failed"
    public var message: String
    public var restored: Date?
}

public struct SkillBudgetItem: Codable, Equatable {
    public let name: String
    public let descriptionChars: Int
    public let metadataTokens: Int
    public let bodyTokens: Int
    public let referencesTokens: Int
    public let totalTokens: Int
    public let lineCount: Int
}

public struct AgentBudgetReport: Codable, Equatable {
    public let agent: String
    public let agentTitle: String
    public let installedCount: Int
    public let recommendedMaxSkills: Int
    public let descriptionChars: Int
    public let maxDescriptionChars: Int
    public let descriptionUtilization: Double
    public let truncationRisk: Bool
    public let metadataTokens: Int
    public let bodyTokens: Int
    public let referencesTokens: Int
    public let totalTokens: Int
    public let contextBudgetTokens: Int
    public let loadImpactLevel: String // "低" | "中" | "高" | "超限"
    public let topHeavySkills: [SkillBudgetItem]
    public let advice: String
}

public struct BudgetReport: Codable, Equatable {
    public let totalSkills: Int
    public let totalDescriptionChars: Int
    public let totalMetadataTokens: Int
    public let totalBodyTokens: Int
    public let totalReferencesTokens: Int
    public let totalAllTokens: Int
    public let agents: [AgentBudgetReport]
    public let groups: [GroupBudgetSummary]

    public init(totalSkills: Int = 0, totalDescriptionChars: Int = 0, totalMetadataTokens: Int = 0,
                totalBodyTokens: Int = 0, totalReferencesTokens: Int = 0, totalAllTokens: Int = 0,
                agents: [AgentBudgetReport] = [], groups: [GroupBudgetSummary] = []) {
        self.totalSkills = totalSkills
        self.totalDescriptionChars = totalDescriptionChars
        self.totalMetadataTokens = totalMetadataTokens
        self.totalBodyTokens = totalBodyTokens
        self.totalReferencesTokens = totalReferencesTokens
        self.totalAllTokens = totalAllTokens
        self.agents = agents
        self.groups = groups
    }
}

public struct OverlapPair: Codable, Equatable {
    public let id: String
    public let skillA: String
    public let skillB: String
    public let score: Int // 0..100
    public let riskLevel: String // "高竞争" | "中重叠" | "弱关联"
    public let sharedKeywords: [String]
    public let sharedTools: [String]
    public let sharedAgents: [String]
    public let recommendation: String
}

public struct OverlapCluster: Codable, Equatable {
    public let id: String
    public let title: String
    public let skills: [String]
    public let avgScore: Int
    public let topKeywords: [String]
    public let advice: String
}

public struct OverlapAnalysis: Codable, Equatable {
    public let pairs: [OverlapPair]
    public let clusters: [OverlapCluster]
    public let highCompetitionCount: Int
    public let overlapSkillCount: Int

    public init(pairs: [OverlapPair] = [], clusters: [OverlapCluster] = [],
                highCompetitionCount: Int = 0, overlapSkillCount: Int = 0) {
        self.pairs = pairs
        self.clusters = clusters
        self.highCompetitionCount = highCompetitionCount
        self.overlapSkillCount = overlapSkillCount
    }
}

public struct CanonicalMCPServer: Codable, Equatable {
    public let name: String
    public let transport: String // "stdio" | "sse" | "streamable-http"
    public let command: String?
    public let args: [String]
    public let url: String?
    public let env: [String: String]
    public let headers: [String: String]
    public let enabled: Bool
}

public struct MCPSyncRequest: Codable, Equatable {
    public let serverName: String
    public let sourceAgent: String
    public let sourceScope: String // "user" | "project"
    public let targetAgents: [String]
    public let targetScope: String // "user" | "project"
    public let overwrite: Bool
    public let overridePort: Int?

    public init(serverName: String, sourceAgent: String, sourceScope: String = "user",
                targetAgents: [String], targetScope: String = "user", overwrite: Bool = true,
                overridePort: Int? = nil) {
        self.serverName = serverName
        self.sourceAgent = sourceAgent
        self.sourceScope = sourceScope
        self.targetAgents = targetAgents
        self.targetScope = targetScope
        self.overwrite = overwrite
        self.overridePort = overridePort
    }
}

public struct MCPSyncTargetPlan: Codable, Equatable {
    public let targetAgent: String
    public let targetAgentTitle: String
    public let targetPath: String
    public let targetFormat: String
    public let existedBefore: Bool
    public let previousHash: String
    public let nextHash: String
    public let transportCompatible: Bool
    public let redactedSecrets: [String]
    public let warnings: [String]
    public let renderedSnippet: String
    public let preservedKeysNote: String
    public let hotReloadHint: String
}

public struct MCPSyncPlan: Codable, Equatable {
    public let request: MCPSyncRequest
    public let canonical: CanonicalMCPServer
    public let targets: [MCPSyncTargetPlan]
    public let redactedSecrets: [String]
    public let warnings: [String]
}

public struct MCPSyncRecord: Codable, Equatable {
    public let id: String
    public let date: Date
    public let project: String?
    public let serverName: String
    public let sourceAgent: String
    public let targetAgent: String
    public let targetAgentTitle: String
    public let targetPath: String
    public let targetFormat: String
    public let existedBefore: Bool
    public let beforeHash: String
    public let afterHash: String
    public let redactedSecrets: [String]
    public var state: String // "applied" | "restored" | "failed"
    public var message: String
    public var restored: Date?
}

public struct SkillTestCase: Codable, Equatable {
    public var id: String
    public var title: String
    public var kind: String // "trigger_positive" | "trigger_negative" | "trigger_boundary" | "execution"
    public var prompt: String
    public var expectedTrigger: Bool
    public var competitorSkill: String?
    public var command: String?
    public var expectContains: [String]
    public var expectNotContains: [String]
    public var timeoutSeconds: Int

    public init(id: String = UUID().uuidString, title: String, kind: String, prompt: String = "",
                expectedTrigger: Bool = true, competitorSkill: String? = nil, command: String? = nil,
                expectContains: [String] = [], expectNotContains: [String] = [], timeoutSeconds: Int = 15) {
        self.id = id
        self.title = title
        self.kind = kind
        self.prompt = prompt
        self.expectedTrigger = expectedTrigger
        self.competitorSkill = competitorSkill
        self.command = command
        self.expectContains = expectContains
        self.expectNotContains = expectNotContains
        self.timeoutSeconds = max(1, min(60, timeoutSeconds))
    }
}

public struct SkillTestSuite: Codable, Equatable {
    public var skillName: String
    public var updatedAt: Date
    public var cases: [SkillTestCase]

    public init(skillName: String, updatedAt: Date = Date(), cases: [SkillTestCase] = []) {
        self.skillName = skillName
        self.updatedAt = updatedAt
        self.cases = cases
    }
}

public struct TriggerMatchScore: Codable, Equatable {
    public let skillName: String
    public let score: Double
    public let matchedTerms: [String]
    public let excludedByClause: Bool
}

public struct TestCaseResult: Codable, Equatable {
    public let caseId: String
    public let title: String
    public let kind: String
    public let passed: Bool
    public let durationMs: Int
    public let detail: String
    public let topMatches: [TriggerMatchScore]
    public let exitCode: Int32?
    public let outputSnippet: String?
}

public struct TestRunRecord: Codable, Equatable {
    public let id: String
    public let date: Date
    public let project: String?
    public let skillName: String
    public let skillDigest: String
    public let treeRevision: String
    public let agent: String
    public let agentTitle: String
    public let agentVersion: String?
    public let loadingStatus: String // "加载通过" | "加载受阻" | "加载有风险"
    public let loadingEvidence: [String]
    public let caseResults: [TestCaseResult]
    public let passedCount: Int
    public let failedCount: Int
    public let overallStatus: String // "通过" | "部分失败" | "失败"
    public let durationMs: Int
}

public struct VerificationSummary: Codable, Equatable {
    public let totalSuites: Int
    public let totalCases: Int
    public let verifiedPairs: Int
    public let passedPairs: Int
    public let failedPairs: Int
    public let stalePairs: Int
    public let suites: [SkillTestSuite]
    public let latestRuns: [TestRunRecord]

    public init(totalSuites: Int = 0, totalCases: Int = 0, verifiedPairs: Int = 0,
                passedPairs: Int = 0, failedPairs: Int = 0, stalePairs: Int = 0,
                suites: [SkillTestSuite] = [], latestRuns: [TestRunRecord] = []) {
        self.totalSuites = totalSuites
        self.totalCases = totalCases
        self.verifiedPairs = verifiedPairs
        self.passedPairs = passedPairs
        self.failedPairs = failedPairs
        self.stalePairs = stalePairs
        self.suites = suites
        self.latestRuns = latestRuns
    }
}

// MARK: - V4.0 Models (Team Registry, Manifest/Lock, Policy, Audit, CI Gate, MCP Probe)

public struct RemoteSource: Codable, Equatable {
    public var id: String
    public var name: String
    public var url: String
    public var branch: String
    public var enabled: Bool
    public var addedAt: Date
    public var lastSyncedAt: Date?
    public var lastCommit: String?
    public var registryName: String?
    public var skillCount: Int
    public var lastError: String?

    public init(id: String, name: String, url: String, branch: String = "main", enabled: Bool = true,
                addedAt: Date = Date(), lastSyncedAt: Date? = nil, lastCommit: String? = nil,
                registryName: String? = nil, skillCount: Int = 0, lastError: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.branch = branch
        self.enabled = enabled
        self.addedAt = addedAt
        self.lastSyncedAt = lastSyncedAt
        self.lastCommit = lastCommit
        self.registryName = registryName
        self.skillCount = skillCount
        self.lastError = lastError
    }
}

public struct RegistrySkill: Codable, Equatable {
    public var name: String
    public var version: String
    public var description: String
    public var treeRevision: String
    public var skillDigest: String
    public var maintainer: String
    public var license: String
    public var status: String // "active" | "deprecated" | "yanked"
    public var deprecatedMessage: String?
    public var replacement: String?
    public var path: String
    public var hasScripts: Bool
    public var securitySeverity: String // "none" | "low" | "medium" | "high"
    public var allowedAgents: [String]

    public init(name: String, version: String = "1.0.0", description: String = "",
                treeRevision: String, skillDigest: String, maintainer: String = "",
                license: String = "", status: String = "active",
                deprecatedMessage: String? = nil, replacement: String? = nil,
                path: String, hasScripts: Bool = false, securitySeverity: String = "none",
                allowedAgents: [String] = []) {
        self.name = name
        self.version = version
        self.description = description
        self.treeRevision = treeRevision
        self.skillDigest = skillDigest
        self.maintainer = maintainer
        self.license = license
        self.status = status
        self.deprecatedMessage = deprecatedMessage
        self.replacement = replacement
        self.path = path
        self.hasScripts = hasScripts
        self.securitySeverity = securitySeverity
        self.allowedAgents = allowedAgents
    }
}

public struct TeamRegistry: Codable, Equatable {
    public var schemaVersion: Int
    public var registryName: String
    public var updatedAt: Date
    public var gitCommit: String?
    public var skills: [RegistrySkill]
    public var bundles: [SkillGroup]
    public var mcpTemplates: [CanonicalMCPServer]

    public init(schemaVersion: Int = 1, registryName: String = "Team Skill Registry",
                updatedAt: Date = Date(), gitCommit: String? = nil,
                skills: [RegistrySkill] = [], bundles: [SkillGroup] = [],
                mcpTemplates: [CanonicalMCPServer] = []) {
        self.schemaVersion = schemaVersion
        self.registryName = registryName
        self.updatedAt = updatedAt
        self.gitCommit = gitCommit
        self.skills = skills
        self.bundles = bundles
        self.mcpTemplates = mcpTemplates
    }
}

public struct RegistryAlert: Codable, Equatable {
    public let skillName: String
    public let remoteId: String
    public let remoteName: String
    public let installedDigest: String
    public let installedVersion: String
    public let registryVersion: String
    public let status: String // "deprecated" | "yanked" | "update-available"
    public let message: String
    public let replacement: String?
    public let severity: String // "high" | "medium" | "low"
}

public struct ManifestRemote: Codable, Equatable {
    public var name: String
    public var url: String
    public var branch: String

    public init(name: String, url: String, branch: String = "main") {
        self.name = name
        self.url = url
        self.branch = branch
    }
}

public struct ManifestSkill: Codable, Equatable {
    public var name: String
    public var remote: String
    public var version: String?
    public var required: Bool
    public var targetAgents: [String]

    public init(name: String, remote: String, version: String? = nil,
                required: Bool = true, targetAgents: [String] = []) {
        self.name = name
        self.remote = remote
        self.version = version
        self.required = required
        self.targetAgents = targetAgents
    }
}

public struct ProjectManifest: Codable, Equatable {
    public var schemaVersion: Int
    public var name: String
    public var remotes: [ManifestRemote]
    public var skills: [ManifestSkill]
    public var groups: [String]
    public var mcpTemplates: [String]

    public init(schemaVersion: Int = 1, name: String, remotes: [ManifestRemote] = [],
                skills: [ManifestSkill] = [], groups: [String] = [], mcpTemplates: [String] = []) {
        self.schemaVersion = schemaVersion
        self.name = name
        self.remotes = remotes
        self.skills = skills
        self.groups = groups
        self.mcpTemplates = mcpTemplates
    }
}

public struct ProjectLockedEntry: Codable, Equatable {
    public var name: String
    public var remote: String
    public var commit: String?
    public var version: String
    public var treeRevision: String
    public var skillDigest: String
    public var status: String
    public var license: String
}

public struct ProjectLockfile: Codable, Equatable {
    public var schemaVersion: Int
    public var updatedAt: Date
    public var projectName: String
    public var entries: [ProjectLockedEntry]

    public init(schemaVersion: Int = 1, updatedAt: Date = Date(),
                projectName: String, entries: [ProjectLockedEntry] = []) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.projectName = projectName
        self.entries = entries
    }
}

public struct RegistryPullItem: Codable, Equatable {
    public let skillName: String
    public let remoteName: String
    public let action: String // "install" | "upgrade" | "skip" | "blocked" | "conflict"
    public let reason: String
    public let targetPath: String
    public let installedDigest: String?
    public let registryDigest: String
    public let registryRevision: String
    public let registryVersion: String
    public let status: String
    public let warnings: [String]
    public let plan: Plan?
}

public struct RegistryPullPlan: Codable, Equatable {
    public let remoteId: String
    public let remoteName: String
    public let targetLocation: String
    public let items: [RegistryPullItem]
    public let policyPassed: Bool
    public let policyWarnings: [String]
    public let installCount: Int
    public let upgradeCount: Int
    public let blockedCount: Int
    public let conflictCount: Int
}

public struct RegistryPullResult: Codable, Equatable {
    public let id: String
    public let date: Date
    public let remoteName: String
    public let targetLocation: String
    public let appliedTransactionIds: [String]
    public let blocked: [String]
    public let skipped: [String]
    public let errors: [String]
    public let updatedLockPath: String?
    public let message: String
}

public struct TeamPolicy: Codable, Equatable {
    public var schemaVersion: Int
    public var policyName: String
    public var allowedRemotes: [String]
    public var blockPlaintextSecrets: Bool
    public var blockRiskyScripts: Bool
    public var blockYanked: Bool
    public var requireLicense: Bool
    public var allowedLicenses: [String]
    public var deniedSkills: [String]
    public var requiredSkills: [String]
    public var allowedMCPTransports: [String]
    public var allowedAgents: [String]
    public var requireRegistryIntegrity: Bool
    public var requireApprovalForScripts: Bool

    public init(schemaVersion: Int = 1,
                policyName: String = "默认团队策略",
                allowedRemotes: [String] = [],
                blockPlaintextSecrets: Bool = true,
                blockRiskyScripts: Bool = true,
                blockYanked: Bool = true,
                requireLicense: Bool = false,
                allowedLicenses: [String] = [],
                deniedSkills: [String] = [],
                requiredSkills: [String] = [],
                allowedMCPTransports: [String] = [],
                allowedAgents: [String] = [],
                requireRegistryIntegrity: Bool = true,
                requireApprovalForScripts: Bool = true) {
        self.schemaVersion = schemaVersion
        self.policyName = policyName
        self.allowedRemotes = allowedRemotes
        self.blockPlaintextSecrets = blockPlaintextSecrets
        self.blockRiskyScripts = blockRiskyScripts
        self.blockYanked = blockYanked
        self.requireLicense = requireLicense
        self.allowedLicenses = allowedLicenses
        self.deniedSkills = deniedSkills
        self.requiredSkills = requiredSkills
        self.allowedMCPTransports = allowedMCPTransports
        self.allowedAgents = allowedAgents
        self.requireRegistryIntegrity = requireRegistryIntegrity
        self.requireApprovalForScripts = requireApprovalForScripts
    }
}

public struct PolicyViolation: Codable, Equatable {
    public let rule: String
    public let severity: String // "high" | "medium"
    public let target: String
    public let detail: String
    public let advice: String
    public let blocking: Bool
}

public struct PolicyEvaluation: Codable, Equatable {
    public let active: Bool
    public let sourcePath: String?
    public let policyName: String
    public let passed: Bool
    public let violations: [PolicyViolation]
    public let requiredMissing: [String]
    public let summary: String

    public init(active: Bool = false, sourcePath: String? = nil, policyName: String = "未配置策略",
                passed: Bool = true, violations: [PolicyViolation] = [],
                requiredMissing: [String] = [], summary: String = "尚未配置团队策略（policy.yaml）") {
        self.active = active
        self.sourcePath = sourcePath
        self.policyName = policyName
        self.passed = passed
        self.violations = violations
        self.requiredMissing = requiredMissing
        self.summary = summary
    }
}

public struct AuditEvent: Codable, Equatable {
    public let id: String
    public let timestamp: Date
    public let actor: String
    public let device: String
    public let action: String
    public let target: String
    public let project: String?
    public let remote: String?
    public let beforeRevision: String?
    public let afterRevision: String?
    public let outcome: String // "ok" | "blocked" | "failed"
    public let detail: String
    public let policyPassed: Bool
}

public struct AuditConfig: Codable, Equatable {
    public var enabled: Bool
    public var webhookURL: String
    public var authEnvVar: String
    public var includeOutcomes: [String]

    public init(enabled: Bool = false, webhookURL: String = "",
                authEnvVar: String = "SKILLDOCK_AUDIT_TOKEN",
                includeOutcomes: [String] = ["ok", "blocked", "failed"]) {
        self.enabled = enabled
        self.webhookURL = webhookURL
        self.authEnvVar = authEnvVar
        self.includeOutcomes = includeOutcomes
    }
}

public struct CIGateCheck: Codable, Equatable {
    public let name: String
    public let passed: Bool
    public let blocking: Bool
    public let summary: String
    public let findings: [String]
}

public struct CIGateReport: Codable, Equatable {
    public let timestamp: Date
    public let project: String?
    public let repoPath: String?
    public let passed: Bool
    public let exitCode: Int
    public let checks: [CIGateCheck]
    public let markdown: String
    public let sarif: String
}

public struct MCPProbeResult: Codable, Equatable {
    public let serverName: String
    public let agent: String
    public let agentTitle: String
    public let scope: String
    public let transport: String
    public let reachable: Bool
    public let latencyMs: Int
    public let detail: String
}

public struct Inventory: Codable {
    public let home: String
    public let project: String?
    public let scanned: Date
    public let locations: [Location]
    public let agents: [Agent]
    public let catalog: [Agent]
    public let skills: [Skill]
    public let mcp: MCPInventory
    public let conflicts: [ConflictItem]
    public let lockfile: LockStatus
    public let environment: [RuntimeInfo]
    // V3.0 Inventory extensions
    public let groups: [SkillGroup]
    public let budget: BudgetReport
    public let overlap: OverlapAnalysis
    public let verification: VerificationSummary
    // V4.0 Inventory extensions
    public let remotes: [RemoteSource]
    public let registryAlerts: [RegistryAlert]
    public let policy: PolicyEvaluation
    public var entries: [Entry] { skills.flatMap(\.entries) }
}

public struct Dock {
    public let home: URL
    public let project: URL?
    public let store: URL

    public init(home: URL = fmDefaultHome, project: URL? = nil) {
        self.home = home.real
        self.project = project?.real == home.real ? nil : project?.real
        self.store = Platform.configRoot(home: home.real)
    }

    public static var fmDefaultHome: URL {
        let env = ProcessInfo.processInfo.environment["SKILLDOCK_HOME"]
        if let env, env.hasPrefix("/") { return URL(fileURLWithPath: env) }
        return fm.homeDirectoryForCurrentUser
    }

    public var locations: [Location] {
        var roots: [Location] = []
        var usedPaths = Set<String>()
        func addPath(_ path: String, _ key: String, _ title: String, _ agent: String, project: Bool = false) {
            let normalized = URL(fileURLWithPath: path).entryURL.path
            guard usedPaths.insert(normalized).inserted else { return }
            roots.append(Location(key: key, title: title, path: normalized,
                                  agent: agent, project: project))
        }
        let active = activeAgents
        addPath(home.appendingPathComponent(".agents/skills").path, "shared", "共享目录", "codex")
        for agent in active {
            let title = agent.key == "codex" ? "Codex 本地目录" : agent.title
            addPath(agent.userPath, agent.key, title, agent.key)
        }
        if let project {
            addPath(project.appendingPathComponent(".agents/skills").path, "project-shared", "项目 · 共享目录", "codex", project: true)
            for agent in active {
                guard let rel = agent.projectPath, !rel.isEmpty else { continue }
                addPath(project.appendingPathComponent(rel).path, "project-\(agent.key)", "项目 · \(agent.title)", agent.key, project: true)
            }
        }
        return roots
    }

    func executable(_ name: String) -> String? {
        let env = Platform.environment["PATH"] ?? ""
        let dirs = env.components(separatedBy: Platform.pathSeparator) + Platform.extraExecutableDirs(home: home)
        return dirs.filter(Platform.isAbsolute).lazy.flatMap { dir in
            Platform.executableNames(name).map { Platform.join(dir: dir, name: $0) }
        }.first {
            fm.isExecutableFile(atPath: $0) && !URL(fileURLWithPath: $0).directory
        }
    }

    var agents: [Agent] {
        activeAgents
    }
}
