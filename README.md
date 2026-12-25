# SkillDock

跨 Agent 的 Skill 统一管理与兼容性平台：把电脑上各个 AI 工具的 Skill 集中盘点、检查、同步、测试和治理，支持桌面 App 与命令行两种用法。

> 一句话理解：**电脑里所有 AI 工具 Skill 的大管家**。目前内置 39 款国内外 AI 工具的预设。

## 能做什么

1. **统一盘点与同步**：查看所有 Skill，跨工具复制、软链、转兼容格式；所有变更默认先预览，加 `--apply` 才真正执行，改错可一键回滚。
2. **检查与自动修复**：查格式错误、失效链接、缺依赖、写死的密码/路径、恶意指令，常见问题可辅助修复。
3. **省空间、防抢活**：估算上下文/记忆占用与截断风险，找出功能重叠、互相抢触发的 Skill，并支持按场景分组一键切换。
4. **给 Skill 做考试**：自动生成正向/反向/边界/执行回归用例，验证该不该触发、能不能真的跑通，内容改动后提醒重测。
5. **防篡改 + 管 MCP**：给 Skill 上锁并对比改动；盘点各工具的 MCP 配置，支持脱敏跨格式同步、密钥环境变量化、端口冲突处理，也可作为 MCP 服务供 AI 调用。
6. **团队共用 + CI 门禁**：搭建团队私有 Skill 仓库、按清单/锁文件对齐版本、紧急下架提醒、审计日志与 CI 拦截。

## 系统要求

| 平台 | 支持情况 |
|---|---|
| macOS 13+ | 完整支持（桌面 App + 命令行），需安装 Xcode 或 Swift 命令行工具 |
| Linux | 可编译核心库 `DockCore` 与命令行 `skilldock` |
| Windows | 尚未适配 |

## 快速开始（macOS）

克隆仓库后，在项目根目录执行：

```bash
bash build.sh
```

脚本会自动完成依赖准备（下载并校验 Yams 6.1.0）、编译打包与签名，生成：

- `/Applications/SkillDock.app` — 桌面版
- `dist/skilldock` — 命令行版

也可以只编译命令行版：

```bash
bash Tools/prepare.sh
swift build -c release
```

运行测试：

```bash
bash Tools/prepare.sh
swift test
```

## 命令行示例

```bash
./dist/skilldock scan                 # 盘点所有 Skill
./dist/skilldock check                # 检查问题
./dist/skilldock budget               # 估算上下文占用
./dist/skilldock overlap              # 分析功能重叠
./dist/skilldock mcp                  # 盘点 MCP 配置
./dist/skilldock link <来源> --to <位置>        # 先预览将要做的变更
./dist/skilldock link <来源> --to <位置> --apply # 确认无误后真正执行
./dist/skilldock --help               # 查看全部命令
```

所有变更类命令默认只预览，加 `--apply` 才落盘；`--json` 可输出便于脚本处理的 JSON。

## 目录结构

| 目录 | 说明 |
|---|---|
| `Sources/DockCore/` | 核心逻辑，保持跨平台（仅依赖 Foundation、Yams 与系统 C 库） |
| `Sources/Desktop/` | macOS 桌面外壳（AppKit + WebKit） |
| `Sources/CLI/` | 命令行入口（目标跨平台） |
| `Interface/` | 桌面端界面（标准 HTML/CSS/JS） |
| `Tests/DockTests/` | 自动化测试 |
| `Tools/` | 依赖准备、打包图标与配置 |
| `docs/` | 使用指南、项目定位、限制清单与知识学习清单 |

更多说明见 [docs/SkillDock-使用指南.html](docs/SkillDock-使用指南.html) 与 [CODEBUDDY.md](CODEBUDDY.md)（开发约定）。

## 开源协议

[MIT](LICENSE) — 可自由使用、修改与商用，请保留版权与许可声明；软件按“原样”提供，不作任何担保。
