# 贡献指南 · Contributing

欢迎向 **SkillDock** 提交 Issue、新增 Agent 预设、修复问题或改进文档。在动手之前，建议先阅读 [CODEBUDDY.md](CODEBUDDY.md) 了解项目的分层架构与跨平台边界。

## 开发环境

| 平台 | 要求 | 说明 |
|---|---|---|
| macOS 13+ | Xcode 15+ 或 Swift 5.9+ 命令行工具 | 完整编译桌面 App（`SkillDockMac`）与 CLI（`skilldock`） |
| Linux | Swift 5.9+ / 6.0 | 编译并验证核心库 `DockCore` 与命令行 `skilldock` |

```bash
# 1. 准备依赖（下载并校验 Yams 6.1.0 到 .deps/）
bash Tools/prepare.sh

# 2. 运行自动化测试
swift test

# 3. 打包 macOS 桌面端与命令行（仅 macOS）
bash build.sh
```

## 核心开发原则

1. **保持 `DockCore` 跨平台纯净**
   - `Sources/DockCore/` 仅依赖 `Foundation`、`Yams` 与系统 C 库（`Darwin` / `Glibc`）。
   - 禁止引入 `AppKit`、`WebKit`、`CoreGraphics`、`Combine`、`SwiftUI` 等 Apple 专属框架（`CryptoKit` 仅允许封装在 `Hash.swift` 内）。
   - 所有平台路径、Shell 入口与可执行文件查找规则统一收口在 `Sources/DockCore/Platform.swift`。
2. **界面层坚持纯 Web 标准**
   - `Interface/` 仅使用标准 HTML / CSS / JS，不引入打包工具、外部 CDN 或 Apple 私有 WebKit 特性。
   - 视觉延续项目统一的 **Swiss Editorial 素风格**（纯白 / 深海蓝 `#0D2052` / 钴蓝 `#0044FF`、`2px` 锐角与 `1px` 结构线）。
3. **默认预览、原子写入、可回滚**
   - 所有涉及本地文件系统或 MCP 配置的写操作必须先生成变更预览，仅在明确确认 / 携带 `--apply` 时落盘，并保留快照回滚路径。
   - 共享配置、审计日志与诊断输出不得泄露明文密钥。

## 新增内置 Agent 预设

如需补充新的 AI 工具预设，编辑 [Sources/DockCore/Agents.swift](Sources/DockCore/Agents.swift) 中的 `builtinAgentPresets`：

- `userSkillsPath` / `projectSkillsPath` 一律采用相对路径（如 `.example/skills`），禁止硬编码绝对路径。
- 同步补充对应工具的 `detectDirs`、`executables`、`configPaths` 与 `supportsShared` 标记。
- 运行 `swift test` 确认预设与能力画像测试全部通过。

## 提交与 Pull Request

- 建议使用清晰的 Conventional Commits 风格，例如：
  - `feat(agents): add Example Agent preset`
  - `fix(mcp): preserve comments when syncing TOML config`
  - `docs: update CLI quick reference`
- 推送后请确认 GitHub Actions 的三项 CI 门禁全部通过：`macOS · build + test`、`Linux · core + CLI build`、`Portability lint`。
