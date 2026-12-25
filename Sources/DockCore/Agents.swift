import Foundation

public struct CustomAgent: Codable, Equatable {
    public var key: String
    public var title: String
    public var userSkillsPath: String
    public var projectSkillsPath: String?
    public var executable: String?
    public var configPath: String?
    public var supportsShared: Bool

    public init(key: String, title: String, userSkillsPath: String,
                projectSkillsPath: String? = nil, executable: String? = nil,
                configPath: String? = nil, supportsShared: Bool = false) {
        self.key = key
        self.title = title
        self.userSkillsPath = userSkillsPath
        self.projectSkillsPath = projectSkillsPath
        self.executable = executable
        self.configPath = configPath
        self.supportsShared = supportsShared
    }
}

public struct AgentSettings: Codable, Equatable {
    public var enabledBuiltins: [String]
    public var hiddenBuiltins: [String]
    public var customAgents: [CustomAgent]

    public init(enabledBuiltins: [String] = [], hiddenBuiltins: [String] = [], customAgents: [CustomAgent] = []) {
        self.enabledBuiltins = enabledBuiltins
        self.hiddenBuiltins = hiddenBuiltins
        self.customAgents = customAgents
    }
}

struct AgentPreset {
    let key: String
    let title: String
    let shortTitle: String
    let userSkillsPath: String
    let projectSkillsPath: String?
    let detectDirs: [String]
    let executables: [String]
    let configPaths: [String]
    let supportsShared: Bool
    let alwaysVisible: Bool
    let reservedFolders: [String]
    let ignoreEntries: [String]
    let color: String
    let region: String

    init(key: String, title: String, shortTitle: String, userSkillsPath: String,
         projectSkillsPath: String?, detectDirs: [String], executables: [String],
         configPaths: [String], supportsShared: Bool, alwaysVisible: Bool,
         reservedFolders: [String], ignoreEntries: [String], color: String,
         region: String = "global") {
        self.key = key
        self.title = title
        self.shortTitle = shortTitle
        self.userSkillsPath = userSkillsPath
        self.projectSkillsPath = projectSkillsPath
        self.detectDirs = detectDirs
        self.executables = executables
        self.configPaths = configPaths
        self.supportsShared = supportsShared
        self.alwaysVisible = alwaysVisible
        self.reservedFolders = reservedFolders
        self.ignoreEntries = ignoreEntries
        self.color = color
        self.region = region
    }
}

let builtinAgentPresets: [AgentPreset] = [
    // 核心默认
    AgentPreset(key: "codex", title: "Codex", shortTitle: "Codex",
                userSkillsPath: ".codex/skills", projectSkillsPath: nil,
                detectDirs: [".codex"], executables: ["codex"],
                configPaths: [".codex/config.toml"], supportsShared: true,
                alwaysVisible: true, reservedFolders: [], ignoreEntries: [], color: "#0D2052"),
    AgentPreset(key: "claude", title: "Claude Code", shortTitle: "Claude",
                userSkillsPath: ".claude/skills", projectSkillsPath: ".claude/skills",
                detectDirs: [".claude"], executables: ["claude"],
                configPaths: [".claude/settings.json"], supportsShared: false,
                alwaysVisible: true, reservedFolders: ["synced", "anthropic-skills"],
                ignoreEntries: ["synced"], color: "#D95D2B"),
    // 国际常用
    AgentPreset(key: "cursor", title: "Cursor", shortTitle: "Cursor",
                userSkillsPath: ".cursor/skills", projectSkillsPath: ".cursor/skills",
                detectDirs: [".cursor"], executables: ["cursor-agent", "cursor"],
                configPaths: [".cursor/mcp.json", ".cursor/cli-config.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0044FF"),
    AgentPreset(key: "gemini", title: "Gemini CLI", shortTitle: "Gemini",
                userSkillsPath: ".gemini/skills", projectSkillsPath: ".gemini/skills",
                detectDirs: [".gemini"], executables: ["gemini"],
                configPaths: [".gemini/settings.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1A56DB"),
    AgentPreset(key: "opencode", title: "OpenCode", shortTitle: "OpenCode",
                userSkillsPath: ".config/opencode/skills", projectSkillsPath: ".opencode/skills",
                detectDirs: [".config/opencode", ".opencode"], executables: ["opencode"],
                configPaths: [".config/opencode/opencode.json", ".config/opencode/config.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0F2942"),
    AgentPreset(key: "roo", title: "Roo Code", shortTitle: "Roo",
                userSkillsPath: ".roo/skills", projectSkillsPath: ".roo/skills",
                detectDirs: [".roo"], executables: [],
                configPaths: [".roo/mcp.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#2D478F"),
    AgentPreset(key: "copilot", title: "GitHub Copilot", shortTitle: "Copilot",
                userSkillsPath: ".copilot/skills", projectSkillsPath: ".github/skills",
                detectDirs: [".copilot"], executables: ["copilot"],
                configPaths: [".copilot/config.json", ".copilot/mcp-config.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1E2F5C"),
    AgentPreset(key: "windsurf", title: "Windsurf", shortTitle: "Windsurf",
                userSkillsPath: ".codeium/windsurf/skills", projectSkillsPath: ".windsurf/skills",
                detectDirs: [".codeium/windsurf", ".windsurf"], executables: ["windsurf"],
                configPaths: [".codeium/windsurf/mcp_config.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0066CC"),
    AgentPreset(key: "kiro", title: "Kiro", shortTitle: "Kiro",
                userSkillsPath: ".kiro/skills", projectSkillsPath: ".kiro/skills",
                detectDirs: [".kiro"], executables: ["kiro-cli", "kiro"],
                configPaths: [".kiro/settings/mcp.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#3549D9"),
    AgentPreset(key: "amp", title: "Amp", shortTitle: "Amp",
                userSkillsPath: ".config/amp/skills", projectSkillsPath: ".amp/skills",
                detectDirs: [".config/amp", ".amp"], executables: ["amp"],
                configPaths: [".config/amp/settings.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0038CC"),
    AgentPreset(key: "cline", title: "Cline", shortTitle: "Cline",
                userSkillsPath: ".cline/skills", projectSkillsPath: ".cline/skills",
                detectDirs: [".cline"], executables: ["cline"],
                configPaths: [".cline/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1B3A7A"),
    AgentPreset(key: "kilocode", title: "Kilo Code", shortTitle: "Kilo",
                userSkillsPath: ".kilocode/skills", projectSkillsPath: ".kilocode/skills",
                detectDirs: [".kilocode"], executables: [],
                configPaths: [".kilocode/mcp.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#2A4494"),
    AgentPreset(key: "aider", title: "Aider", shortTitle: "Aider",
                userSkillsPath: ".aider/skills", projectSkillsPath: nil,
                detectDirs: [".aider"], executables: ["aider"],
                configPaths: [".aider.conf.yml"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1D3566"),
    AgentPreset(key: "continue", title: "Continue", shortTitle: "Continue",
                userSkillsPath: ".continue/skills", projectSkillsPath: ".continue/skills",
                detectDirs: [".continue"], executables: ["cn"],
                configPaths: [".continue/config.yaml", ".continue/config.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0E48D9"),
    AgentPreset(key: "goose", title: "Goose", shortTitle: "Goose",
                userSkillsPath: ".config/goose/skills", projectSkillsPath: nil,
                detectDirs: [".config/goose"], executables: ["goose"],
                configPaths: [".config/goose/config.yaml"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#233F70"),
    AgentPreset(key: "zencoder", title: "Zencoder", shortTitle: "Zencoder",
                userSkillsPath: ".zencoder/skills", projectSkillsPath: ".zencoder/skills",
                detectDirs: [".zencoder"], executables: [],
                configPaths: [], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1435B8"),
    AgentPreset(key: "lmstudio", title: "LM Studio", shortTitle: "LMStudio",
                userSkillsPath: ".lmstudio/skills", projectSkillsPath: nil,
                detectDirs: [".lmstudio"], executables: ["lms"],
                configPaths: [".lmstudio/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#163063"),
    // 国内厂家与生态工具
    AgentPreset(key: "workbuddy", title: "WorkBuddy", shortTitle: "WorkBuddy",
                userSkillsPath: ".workbuddy/skills", projectSkillsPath: ".workbuddy/skills",
                detectDirs: [".workbuddy"], executables: ["workbuddy"],
                configPaths: [".workbuddy/settings.json", ".workbuddy/config.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0052D9", region: "cn"),
    AgentPreset(key: "workbuddy-ai", title: "WorkBuddy AI", shortTitle: "WB-AI",
                userSkillsPath: ".workbuddy-ai/skills", projectSkillsPath: ".workbuddy-ai/skills",
                detectDirs: [".workbuddy-ai"], executables: [],
                configPaths: [".workbuddy-ai/settings.json", ".workbuddy-ai/config.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0044FF", region: "cn"),
    AgentPreset(key: "codebuddy", title: "CodeBuddy", shortTitle: "CodeBuddy",
                userSkillsPath: ".codebuddy/skills", projectSkillsPath: ".codebuddy/skills",
                detectDirs: [".codebuddy"], executables: ["codebuddy"],
                configPaths: [".codebuddy/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0047B3", region: "cn"),
    AgentPreset(key: "dsh", title: "DeepSeek Harness", shortTitle: "DS / dsh",
                userSkillsPath: ".dsh/skills", projectSkillsPath: ".dsh/skills",
                detectDirs: [".dsh"], executables: ["dsh"],
                configPaths: [".dsh/cordis.patch.yml", ".dsh/settings.yaml.imported"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#4D6BFE", region: "cn"),
    AgentPreset(key: "deepseek", title: "DeepSeek CLI", shortTitle: "DeepSeek",
                userSkillsPath: ".deepseek/skills", projectSkillsPath: ".deepseek/skills",
                detectDirs: [".deepseek"], executables: ["deepseek"],
                configPaths: [".deepseek/config.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#3A5BFF", region: "cn"),
    AgentPreset(key: "qwen", title: "Qwen Code", shortTitle: "Qwen",
                userSkillsPath: ".qwen/skills", projectSkillsPath: ".qwen/skills",
                detectDirs: [".qwen"], executables: ["qwen"],
                configPaths: [".qwen/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#2647FF", region: "cn"),
    AgentPreset(key: "trae-cn", title: "Trae CN", shortTitle: "Trae CN",
                userSkillsPath: ".trae-cn/skills", projectSkillsPath: ".trae/skills",
                detectDirs: [".trae-cn"], executables: ["trae-cn"],
                configPaths: [".trae-cn/skill-config.json", ".trae-cn/argv.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0C52BA", region: "cn"),
    AgentPreset(key: "trae", title: "Trae", shortTitle: "Trae",
                userSkillsPath: ".trae/skills", projectSkillsPath: ".trae/skills",
                detectDirs: [".trae"], executables: ["trae"],
                configPaths: [".trae/mcp.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0C52BA", region: "cn"),
    AgentPreset(key: "qoder-cn", title: "Qoder CN", shortTitle: "Qoder CN",
                userSkillsPath: ".qoder-cn/skills", projectSkillsPath: ".qoder/skills",
                detectDirs: [".qoder-cn"], executables: ["qoder-cn"],
                configPaths: [".qoder-cn/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1B4DFF", region: "cn"),
    AgentPreset(key: "qoder", title: "Qoder", shortTitle: "Qoder",
                userSkillsPath: ".qoder/skills", projectSkillsPath: ".qoder/skills",
                detectDirs: [".qoder"], executables: ["qoder"],
                configPaths: [".qoder/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1B4DFF", region: "cn"),
    AgentPreset(key: "qoderwork", title: "QoderWork", shortTitle: "QoderWork",
                userSkillsPath: ".qoderwork/skills", projectSkillsPath: ".qoder/skills",
                detectDirs: [".qoderwork"], executables: ["qoderwork"],
                configPaths: [".qoderwork/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#003AD6", region: "cn"),
    AgentPreset(key: "marscode", title: "MarsCode 豆包", shortTitle: "MarsCode",
                userSkillsPath: ".marscode/skills", projectSkillsPath: ".marscode/skills",
                detectDirs: [".marscode"], executables: ["marscode"],
                configPaths: [".marscode/skill-config.json", ".marscode/config.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#2D5BFF", region: "cn"),
    AgentPreset(key: "lingma", title: "通义灵码", shortTitle: "灵码",
                userSkillsPath: ".lingma/skills", projectSkillsPath: ".lingma/skills",
                detectDirs: [".lingma"], executables: ["lingma"],
                configPaths: [".lingma/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#2447E0", region: "cn"),
    AgentPreset(key: "comate", title: "文心快码", shortTitle: "Comate",
                userSkillsPath: ".comate/skills", projectSkillsPath: ".comate/skills",
                detectDirs: [".comate"], executables: ["comate"],
                configPaths: [".comate/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1742CC", region: "cn"),
    AgentPreset(key: "iflow", title: "心流 iFlow", shortTitle: "iFlow",
                userSkillsPath: ".iflow/skills", projectSkillsPath: ".iflow/skills",
                detectDirs: [".iflow"], executables: ["iflow"],
                configPaths: [".iflow/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0E52D9", region: "cn"),
    AgentPreset(key: "kimi", title: "Kimi Code", shortTitle: "Kimi",
                userSkillsPath: ".kimi/skills", projectSkillsPath: ".kimi-code/skills",
                detectDirs: [".kimi", ".kimi-code"], executables: ["kimi", "kimi-code"],
                configPaths: [".kimi/config.toml", ".kimi-code/config.toml"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0D2052", region: "cn"),
    AgentPreset(key: "zcode", title: "ZCode 智谱", shortTitle: "ZCode",
                userSkillsPath: ".zcode/skills", projectSkillsPath: ".zcode/skills",
                detectDirs: [".zcode", ".zhipu", ".glm"], executables: ["zcode", "glm"],
                configPaths: [".zcode/config.json", ".zcode/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1F44FF", region: "cn"),
    AgentPreset(key: "minimax", title: "MiniMax", shortTitle: "MiniMax",
                userSkillsPath: ".minimax/skills", projectSkillsPath: ".minimax/skills",
                detectDirs: [".minimax"], executables: ["minimax", "mmx"],
                configPaths: [".minimax/config.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#2841CC", region: "cn"),
    AgentPreset(key: "catpaw", title: "CatPaw 美团", shortTitle: "CatPaw",
                userSkillsPath: ".catpaw/skills", projectSkillsPath: ".catpaw/skills",
                detectDirs: [".catpaw"], executables: ["catpaw"],
                configPaths: [".catpaw/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#163D8F", region: "cn"),
    AgentPreset(key: "joycode", title: "JoyCode 京东", shortTitle: "JoyCode",
                userSkillsPath: ".joycode/skills", projectSkillsPath: ".joycode/skills",
                detectDirs: [".joycode"], executables: ["joycode"],
                configPaths: [".joycode/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#1E3A9A", region: "cn"),
    AgentPreset(key: "openclaw", title: "OpenClaw", shortTitle: "OpenClaw",
                userSkillsPath: ".openclaw/skills", projectSkillsPath: ".openclaw/skills",
                detectDirs: [".openclaw"], executables: ["openclaw"],
                configPaths: [".openclaw/config.json"], supportsShared: true,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0044FF", region: "cn"),
    AgentPreset(key: "cc-switch", title: "CC Switch", shortTitle: "CCSwitch",
                userSkillsPath: ".cc-switch/skills", projectSkillsPath: nil,
                detectDirs: [".cc-switch"], executables: ["cc-switch"],
                configPaths: [".cc-switch/settings.json"], supportsShared: false,
                alwaysVisible: false, reservedFolders: [], ignoreEntries: [], color: "#0D2052", region: "cn")
]

private let reservedAgentKeys: Set<String> = ["shared", "project-shared", "import", "library", "matrix", "health", "history", "agents", "all", "custom"]

public extension Dock {
    var agentsFile: URL { store.appendingPathComponent("agents.json") }

    func expandAgentPath(_ raw: String) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" { return home }
        if trimmed.hasPrefix("~/") {
            return home.appendingPathComponent(String(trimmed.dropFirst(2))).entryURL
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed).entryURL
        }
        return home.appendingPathComponent(trimmed).entryURL
    }

    func loadAgentSettings() -> AgentSettings {
        guard let data = try? Data(contentsOf: agentsFile),
              let decoded = try? JSONDecoder().decode(AgentSettings.self, from: data) else {
            return AgentSettings()
        }
        return decoded
    }

    private func writeAgentSettings(_ settings: AgentSettings) throws {
        try fm.createDirectory(at: store, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(settings).write(to: agentsFile, options: .atomic)
    }

    static func slugifyAgentKey(_ input: String) -> String {
        let lowered = input.lowercased()
        let parts = lowered.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let slug = parts.joined(separator: "-")
        return String(slug.prefix(32))
    }

    private func resolveExecutable(_ candidates: [String]) -> String? {
        for candidate in candidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") {
                let url = expandAgentPath(trimmed)
                if fm.isExecutableFile(atPath: url.path) && !url.directory { return url.path }
            } else if let found = executable(trimmed) {
                return found
            }
        }
        return nil
    }

    private func resolveConfig(_ candidates: [String]) -> String? {
        for candidate in candidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let url = expandAgentPath(trimmed)
            if url.exists { return url.path }
        }
        return nil
    }

    private func isInsidePath(_ path: String, _ parent: String) -> Bool {
        path == parent || path.hasPrefix(parent + "/")
    }

    private func resolveCatalog(settings: AgentSettings) -> [Agent] {
        var result: [Agent] = []
        let enabledSet = Set(settings.enabledBuiltins)
        let hiddenSet = Set(settings.hiddenBuiltins)

        for preset in builtinAgentPresets {
            let skillsURL = home.appendingPathComponent(preset.userSkillsPath)
            let binary = resolveExecutable(preset.executables)
            let config = resolveConfig(preset.configPaths)
            let dirDetected = preset.detectDirs.contains { home.appendingPathComponent($0).exists }
            let detected = skillsURL.exists || dirDetected || binary != nil
            let enabled: Bool
            if hiddenSet.contains(preset.key) {
                enabled = preset.alwaysVisible
            } else {
                enabled = preset.alwaysVisible || enabledSet.contains(preset.key) || detected
            }
            result.append(Agent(
                key: preset.key,
                title: preset.title,
                executable: binary,
                config: config,
                shortTitle: preset.shortTitle,
                userPath: skillsURL.path,
                projectPath: preset.projectSkillsPath,
                builtin: true,
                detected: detected,
                enabled: enabled,
                supportsShared: preset.supportsShared,
                reservedFolders: preset.reservedFolders,
                ignoreEntries: preset.ignoreEntries,
                color: preset.color,
                region: preset.region,
                capabilities: defaultCapabilities(for: preset)
            ))
        }

        for custom in settings.customAgents {
            let skillsURL = expandAgentPath(custom.userSkillsPath)
            let binary = custom.executable.flatMap { resolveExecutable([$0]) }
            let config = custom.configPath.flatMap { resolveConfig([$0]) }
            let detected = skillsURL.exists || binary != nil || config != nil
            let shortTitle = custom.title.count > 12 ? String(custom.title.prefix(12)) : custom.title
            let customMcpPaths = custom.configPath.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }.map { [$0] } ?? []
            let customFormat: String = customMcpPaths.contains(where: { $0.hasSuffix(".toml") }) ? "toml" :
                (customMcpPaths.contains(where: { $0.hasSuffix(".yaml") || $0.hasSuffix(".yml") }) ? "yaml" : "json")
            let customCaps = AgentCapabilities(
                supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
                mcpConfigPaths: customMcpPaths,
                projectMCPPaths: [],
                mcpFormat: customFormat,
                mcpTransports: ["stdio", "sse", "streamable-http"],
                supportsSymlinks: true,
                hotReload: "视平台而定",
                scopePriority: custom.supportsShared ? "项目级 > ~/.agents/skills > 用户级" : "项目级 > 用户级",
                maxSkillHint: "自定义 Agent 目录",
                notes: "用户自定义接入的 Agent。"
            )
            result.append(Agent(
                key: custom.key,
                title: custom.title,
                executable: binary,
                config: config,
                shortTitle: shortTitle,
                userPath: skillsURL.path,
                projectPath: custom.projectSkillsPath?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                builtin: false,
                detected: detected,
                enabled: true,
                supportsShared: custom.supportsShared,
                reservedFolders: [],
                ignoreEntries: [],
                color: "#0044FF",
                capabilities: customCaps
            ))
        }
        return result
    }

    var allAgents: [Agent] { resolveCatalog(settings: loadAgentSettings()) }

    var activeAgents: [Agent] { allAgents.filter(\.enabled) }

    func saveCustomAgent(_ input: CustomAgent, replacing oldKey: String? = nil) throws -> Agent {
        let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 40 else {
            throw DockError("请输入 1 至 40 个字符的 Agent 名称。")
        }
        let rawPath = input.userSkillsPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawPath.isEmpty else {
            throw DockError("请填写 Agent 的 Skills 目录路径。")
        }
        let resolvedUser = expandAgentPath(rawPath)
        guard resolvedUser.path != "/", resolvedUser.path != home.path,
              !isInsidePath(resolvedUser.path, store.path),
              !isInsidePath(store.path, resolvedUser.path) else {
            throw DockError("该目录不能作为 Agent Skills 根目录，请选择独立的子目录。")
        }
        var settings = loadAgentSettings()
        let rawKey = input.key.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = Dock.slugifyAgentKey(rawKey.isEmpty ? title : rawKey)
        guard !candidate.isEmpty else {
            throw DockError("无法生成有效的标识，请使用字母或数字填写标识。")
        }
        let key: String
        if let oldKey, !oldKey.isEmpty {
            key = oldKey
        } else if builtinAgentPresets.contains(where: { $0.key == candidate }) || reservedAgentKeys.contains(candidate) {
            key = "custom-\(candidate)"
        } else {
            key = candidate
        }
        if builtinAgentPresets.contains(where: { $0.key == key }) || reservedAgentKeys.contains(key) {
            throw DockError("标识 \(key) 已被内置项占用，请换一个名称或标识。")
        }
        let existingOthers = settings.customAgents.filter { $0.key != oldKey && $0.key != key }
        if oldKey == nil && settings.customAgents.contains(where: { $0.key == key }) {
            throw DockError("已存在同标识的自定义 Agent：\(key)")
        }
        let existingPaths = Set(
            [home.appendingPathComponent(".agents/skills").entryURL.path] +
            builtinAgentPresets.map { home.appendingPathComponent($0.userSkillsPath).entryURL.path } +
            existingOthers.map { expandAgentPath($0.userSkillsPath).entryURL.path }
        )
        guard !existingPaths.contains(resolvedUser.entryURL.path) else {
            throw DockError("该 Skills 目录已被其他 Agent 使用：\(resolvedUser.path)")
        }

        let projectRel = input.projectSkillsPath?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        if let projectRel {
            guard !projectRel.hasPrefix("/"), !projectRel.hasPrefix("~"),
                  !projectRel.split(separator: "/").contains("..") else {
                throw DockError("项目级路径需填写相对项目根目录的子路径，例如 .myagent/skills")
            }
        }
        let clean = CustomAgent(
            key: key,
            title: title,
            userSkillsPath: rawPath,
            projectSkillsPath: projectRel,
            executable: input.executable?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            configPath: input.configPath?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            supportsShared: input.supportsShared
        )
        if let oldKey, let idx = settings.customAgents.firstIndex(where: { $0.key == oldKey }) {
            settings.customAgents[idx] = clean
        } else {
            settings.customAgents.append(clean)
        }
        try writeAgentSettings(settings)
        guard let saved = resolveCatalog(settings: settings).first(where: { $0.key == key }) else {
            throw DockError("保存后未找到该 Agent 配置。")
        }
        return saved
    }

    func removeCustomAgent(key: String) throws {
        var settings = loadAgentSettings()
        guard let idx = settings.customAgents.firstIndex(where: { $0.key == key }) else {
            throw DockError("未找到自定义 Agent：\(key)")
        }
        settings.customAgents.remove(at: idx)
        try writeAgentSettings(settings)
    }

    func setBuiltinAgentEnabled(key: String, enabled: Bool) throws {
        guard let preset = builtinAgentPresets.first(where: { $0.key == key }) else {
            throw DockError("未找到内置 Agent 预设：\(key)")
        }
        if preset.alwaysVisible && !enabled {
            throw DockError("\(preset.title) 为默认核心目录，不能停用。")
        }
        var settings = loadAgentSettings()
        settings.enabledBuiltins.removeAll { $0 == key }
        settings.hiddenBuiltins.removeAll { $0 == key }
        if enabled {
            settings.enabledBuiltins.append(key)
        } else {
            settings.hiddenBuiltins.append(key)
        }
        try writeAgentSettings(settings)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
