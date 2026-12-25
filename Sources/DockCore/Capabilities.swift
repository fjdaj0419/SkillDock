import Foundation

public struct AgentCapabilities: Codable, Equatable {
    public let supportedFrontmatter: [String]
    public let mcpConfigPaths: [String]
    public let projectMCPPaths: [String]
    public let mcpFormat: String
    public let mcpTransports: [String]
    public let supportsSymlinks: Bool
    public let hotReload: String
    public let scopePriority: String
    public let maxSkillHint: String
    public let notes: String
    // V3.0 budget & loading limits
    public let maxDescriptionChars: Int
    public let recommendedMaxSkills: Int
    public let contextBudgetTokens: Int

    public init(
        supportedFrontmatter: [String] = ["name", "description", "compatibility", "metadata"],
        mcpConfigPaths: [String] = [],
        projectMCPPaths: [String] = [],
        mcpFormat: String = "json",
        mcpTransports: [String] = ["stdio", "sse", "streamable-http"],
        supportsSymlinks: Bool = true,
        hotReload: String = "新会话生效",
        scopePriority: String = "项目级 > 用户级",
        maxSkillHint: String = "按描述预算按需加载",
        notes: String = "",
        maxDescriptionChars: Int = 16000,
        recommendedMaxSkills: Int = 25,
        contextBudgetTokens: Int = 32000
    ) {
        self.supportedFrontmatter = supportedFrontmatter
        self.mcpConfigPaths = mcpConfigPaths
        self.projectMCPPaths = projectMCPPaths
        self.mcpFormat = mcpFormat
        self.mcpTransports = mcpTransports
        self.supportsSymlinks = supportsSymlinks
        self.hotReload = hotReload
        self.scopePriority = scopePriority
        self.maxSkillHint = maxSkillHint
        self.notes = notes
        self.maxDescriptionChars = maxDescriptionChars
        self.recommendedMaxSkills = recommendedMaxSkills
        self.contextBudgetTokens = contextBudgetTokens
    }
}

public let standardFrontmatterFields: [String] = [
    "name", "description", "compatibility", "metadata", "license", "version"
]

private let claudeExtendedFields: [String] = standardFrontmatterFields + [
    "allowed-tools", "model", "context", "agent", "disable-model-invocation",
    "user-invocable", "argument-hint", "hooks", "requires", "dependencies", "bins"
]

private let openStandardFields: [String] = standardFrontmatterFields + [
    "allowed-tools", "requires", "dependencies", "bins", "mcp"
]

let builtinCapabilities: [String: AgentCapabilities] = [
    "codex": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies", "bins"],
        mcpConfigPaths: [".codex/config.toml"],
        projectMCPPaths: [".codex/config.toml"],
        mcpFormat: "toml",
        mcpTransports: ["stdio", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .agents/skills > ~/.agents/skills > ~/.codex/skills",
        maxSkillHint: "仅注入目录元数据，正文按需读取",
        notes: "原生支持 ~/.agents/skills 共享目录；MCP 配置使用 TOML 格式 [mcp_servers.<name>]，忽略 Claude 专属的 allowed-tools/context/hooks 字段。",
        maxDescriptionChars: 24000,
        recommendedMaxSkills: 35,
        contextBudgetTokens: 48000
    ),
    "claude": AgentCapabilities(
        supportedFrontmatter: claudeExtendedFields,
        mcpConfigPaths: [".claude.json", ".claude/settings.json"],
        projectMCPPaths: [".mcp.json", ".claude/settings.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "实时 / 新会话",
        scopePriority: "项目 .claude/skills > ~/.claude/skills（不直接扫描 ~/.agents/skills）",
        maxSkillHint: "描述总预算约 15,000 字符，超限可能截断",
        notes: "支持 allowed-tools、model、context、agent、disable-model-invocation 等扩展字段；用户级 MCP 通常位于 ~/.claude.json，项目级位于 .mcp.json。",
        maxDescriptionChars: 15000,
        recommendedMaxSkills: 25,
        contextBudgetTokens: 32000
    ),
    "cursor": AgentCapabilities(
        supportedFrontmatter: openStandardFields + ["alwaysApply", "globs", "disable-model-invocation"],
        mcpConfigPaths: [".cursor/mcp.json"],
        projectMCPPaths: [".cursor/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "自动热重载",
        scopePriority: "项目 .cursor/skills > 项目 .agents/skills > ~/.cursor/skills > ~/.agents/skills",
        maxSkillHint: "按描述动态发现，建议单文件 ≤ 500 行",
        notes: "兼容 .agents/skills 与 .cursor/skills；支持 Cursor 规则字段 globs/alwaysApply，MCP 位于 mcp.json。",
        maxDescriptionChars: 20000,
        recommendedMaxSkills: 30,
        contextBudgetTokens: 36000
    ),
    "gemini": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".gemini/settings.json"],
        projectMCPPaths: [".gemini/settings.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .gemini/skills > 项目 .agents/skills > ~/.gemini/skills > ~/.agents/skills",
        maxSkillHint: "按需激活 Skill 目录，避免超大正文一次性注入",
        notes: "遵循 Agent Skills 开放规范，MCP 配置存放在 ~/.gemini/settings.json 的 mcpServers 字段。",
        maxDescriptionChars: 24000,
        recommendedMaxSkills: 35,
        contextBudgetTokens: 48000
    ),
    "opencode": AgentCapabilities(
        supportedFrontmatter: openStandardFields + ["model", "agent"],
        mcpConfigPaths: [".config/opencode/opencode.json", ".config/opencode/config.json"],
        projectMCPPaths: ["opencode.json", ".opencode/opencode.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .opencode/skills > 项目 .agents/skills > ~/.config/opencode/skills",
        maxSkillHint: "按需加载，支持多模型切换",
        notes: "MCP 配置在 opencode.json 的 mcp 字段下（支持 local/remote 类型），兼容 ~/.agents/skills。"
    ),
    "roo": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".roo/mcp.json"],
        projectMCPPaths: [".roo/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "自动热重载",
        scopePriority: "项目 .roo/skills > ~/.roo/skills",
        maxSkillHint: "按模式过滤加载",
        notes: "MCP 位于 .roo/mcp.json，独立于 ~/.agents/skills，建议通过软链或同步分发。"
    ),
    "copilot": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".copilot/mcp-config.json", ".copilot/config.json"],
        projectMCPPaths: [".vscode/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "需重载窗口 / 新会话",
        scopePriority: "项目 .github/skills > 项目 .agents/skills > ~/.copilot/skills",
        maxSkillHint: "遵循 Agent Skills 规范，忽略平台专属工具白名单",
        notes: "项目级 Skills 位于 .github/skills，项目 MCP 通常位于 .vscode/mcp.json（servers 字段）。"
    ),
    "windsurf": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".codeium/windsurf/mcp_config.json"],
        projectMCPPaths: [".windsurf/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "需刷新 MCP 列表",
        scopePriority: "项目 .windsurf/skills > ~/.codeium/windsurf/skills",
        maxSkillHint: "受 Cascade 上下文窗口限制，建议精简描述",
        notes: "MCP 配置在 ~/.codeium/windsurf/mcp_config.json，不自动读取 ~/.agents/skills。",
        maxDescriptionChars: 12000,
        recommendedMaxSkills: 20,
        contextBudgetTokens: 24000
    ),
    "kiro": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".kiro/settings/mcp.json"],
        projectMCPPaths: [".kiro/settings/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "自动热重载",
        scopePriority: "项目 .kiro/skills > ~/.kiro/skills",
        maxSkillHint: "按需读取 Skill 正文",
        notes: "MCP 配置位于 .kiro/settings/mcp.json。"
    ),
    "amp": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".config/amp/settings.json"],
        projectMCPPaths: [".amp/settings.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .amp/skills > 项目 .agents/skills > ~/.config/amp/skills",
        maxSkillHint: "兼容开放标准，支持 ~/.agents/skills",
        notes: "MCP 配置位于 ~/.config/amp/settings.json（amp.mcpServers 或 mcpServers）。"
    ),
    "cline": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".cline/settings.json", ".cline/mcp_settings.json"],
        projectMCPPaths: [".cline/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "自动热重载",
        scopePriority: "项目 .cline/skills > ~/.cline/skills",
        maxSkillHint: "建议单文件 ≤ 500 行",
        notes: "VS Code 扩展侧配置可能额外位于 Application Support，此处盘点主目录配置。"
    ),
    "kilocode": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".kilocode/mcp.json"],
        projectMCPPaths: [".kilocode/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "自动热重载",
        scopePriority: "项目 .kilocode/skills > ~/.kilocode/skills",
        maxSkillHint: "建议精简正文与引用深度",
        notes: "MCP 配置位于 .kilocode/mcp.json。"
    ),
    "continue": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields,
        mcpConfigPaths: [".continue/config.yaml", ".continue/config.json"],
        projectMCPPaths: [".continue/config.yaml"],
        mcpFormat: "yaml",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "自动热重载",
        scopePriority: "项目 .continue/skills > ~/.continue/skills",
        maxSkillHint: "支持 YAML / JSON 配置",
        notes: "Continue 新版使用 YAML 格式（mcpServers 列表或映射）。"
    ),
    "goose": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: [".config/goose/config.yaml"],
        projectMCPPaths: [],
        mcpFormat: "yaml",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "~/.config/goose/skills",
        maxSkillHint: "通过 extensions 管理 MCP",
        notes: "Goose 在 config.yaml 中使用 extensions 字段声明 stdio/sse MCP 服务。"
    ),
    "workbuddy": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".workbuddy/mcp.json", ".workbuddy/settings.json", ".workbuddy/config.json"],
        projectMCPPaths: [".workbuddy/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .workbuddy/skills > ~/.workbuddy/skills",
        maxSkillHint: "支持 SkillHub 安装来源，注意避免与共享目录同名异版",
        notes: "MCP 配置位于 ~/.workbuddy/mcp.json（mcpServers 字段）。"
    ),
    "codebuddy": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".codebuddy/mcp.json", ".codebuddy/settings.json"],
        projectMCPPaths: [".codebuddy/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .codebuddy/skills > ~/.codebuddy/skills",
        maxSkillHint: "独立目录，建议通过软链共享",
        notes: "MCP 配置采用标准 mcpServers JSON 结构。"
    ),
    "dsh": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".dsh/mcp.json", ".dsh/settings.yaml.imported"],
        projectMCPPaths: [".dsh/mcp.json"],
        mcpFormat: "yaml",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .dsh/skills > ~/.agents/skills > ~/.dsh/skills",
        maxSkillHint: "兼容 ~/.agents/skills",
        notes: "DeepSeek Harness 兼容开放 Skill 规范。"
    ),
    "qwen": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".qwen/settings.json"],
        projectMCPPaths: [".qwen/settings.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .qwen/skills > ~/.qwen/skills",
        maxSkillHint: "兼容 mcpServers 配置",
        notes: "Qwen Code 在 ~/.qwen/settings.json 中使用 mcpServers 字段。"
    ),
    "trae": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields,
        mcpConfigPaths: [".trae/mcp.json"],
        projectMCPPaths: [".trae/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse"],
        supportsSymlinks: true,
        hotReload: "需刷新配置",
        scopePriority: "项目 .trae/skills > ~/.trae/skills",
        maxSkillHint: "支持标准 name/description",
        notes: "Trae MCP 配置位于 .trae/mcp.json。"
    ),
    "trae-cn": AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields,
        mcpConfigPaths: [".trae-cn/mcp.json", ".trae-cn/skill-config.json"],
        projectMCPPaths: [".trae/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse"],
        supportsSymlinks: true,
        hotReload: "需刷新配置",
        scopePriority: "项目 .trae/skills > ~/.trae-cn/skills",
        maxSkillHint: "支持标准 name/description",
        notes: "Trae CN 独立维护用户级配置目录 ~/.trae-cn。"
    ),
    "kimi": AgentCapabilities(
        supportedFrontmatter: openStandardFields,
        mcpConfigPaths: [".kimi/config.toml", ".kimi-code/config.toml"],
        projectMCPPaths: [".kimi/mcp.json"],
        mcpFormat: "toml",
        mcpTransports: ["stdio", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .kimi-code/skills > ~/.agents/skills > ~/.kimi/skills",
        maxSkillHint: "支持 ~/.agents/skills 共享目录",
        notes: "Kimi Code 使用 TOML 格式管理配置与 MCP。"
    ),
    "openclaw": AgentCapabilities(
        supportedFrontmatter: openStandardFields + ["requires", "bins"],
        mcpConfigPaths: [".openclaw/config.json", ".openclaw/mcp.json"],
        projectMCPPaths: [".openclaw/mcp.json"],
        mcpFormat: "json",
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: "项目 .openclaw/skills > ~/.agents/skills > ~/.openclaw/skills",
        maxSkillHint: "支持 ~/.agents/skills 与 OpenClaw 扩展元数据",
        notes: "支持 OpenClaw 规范与开放 Skill 元数据。"
    )
]

func defaultCapabilities(for preset: AgentPreset) -> AgentCapabilities {
    if let known = builtinCapabilities[preset.key] {
        return known
    }
    let mcpFormat: String
    if preset.configPaths.contains(where: { $0.hasSuffix(".toml") }) {
        mcpFormat = "toml"
    } else if preset.configPaths.contains(where: { $0.hasSuffix(".yaml") || $0.hasSuffix(".yml") }) {
        mcpFormat = "yaml"
    } else {
        mcpFormat = "json"
    }
    let priority = preset.supportsShared
        ? (preset.projectSkillsPath != nil ? "项目级 > ~/.agents/skills > 用户级" : "~/.agents/skills > 用户级")
        : (preset.projectSkillsPath != nil ? "项目级 > 用户级" : "仅用户级")
    return AgentCapabilities(
        supportedFrontmatter: standardFrontmatterFields + ["requires", "dependencies"],
        mcpConfigPaths: preset.configPaths,
        projectMCPPaths: [],
        mcpFormat: mcpFormat,
        mcpTransports: ["stdio", "sse", "streamable-http"],
        supportsSymlinks: true,
        hotReload: "新会话生效",
        scopePriority: priority,
        maxSkillHint: "遵循标准 SKILL.md 元数据",
        notes: preset.supportsShared ? "支持 ~/.agents/skills 共享目录。" : "独立目录管理，建议软链或同步分发。"
    )
}
