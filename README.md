<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg">
  <img alt="SkillDock — 跨 Agent 的 Skill 统一管理与兼容性平台" src="assets/hero-light.svg" width="100%">
</picture>

<br/><br/>

[![CI](https://img.shields.io/github/actions/workflow/status/fjdaj0419/SkillDock/ci.yml?branch=main&style=flat-square&label=CI&labelColor=0D2052&color=0044FF)](https://github.com/fjdaj0419/SkillDock/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/Version-4.0-0044FF?style=flat-square&labelColor=0D2052)
![Platform](https://img.shields.io/badge/Platform-macOS%2013%2B%20%7C%20Linux-4E6288?style=flat-square&labelColor=0D2052)
![Agents](https://img.shields.io/badge/Presets-39%20Agents-0044FF?style=flat-square&labelColor=0D2052)
[![License](https://img.shields.io/badge/License-MIT-4E6288?style=flat-square&labelColor=0D2052)](LICENSE)

<br/>

**简体中文** &nbsp;·&nbsp; [English](README.en.md)

<sub>
  <a href="#界面预览">界面预览</a> &nbsp;·&nbsp;
  <a href="#核心能力">核心能力</a> &nbsp;·&nbsp;
  <a href="#支持生态">支持生态</a> &nbsp;·&nbsp;
  <a href="#快速开始">快速开始</a> &nbsp;·&nbsp;
  <a href="#命令行">命令行</a> &nbsp;·&nbsp;
  <a href="#系统架构">系统架构</a> &nbsp;·&nbsp;
  <a href="#文档与社区">文档</a>
</sub>

</div>

<br/>

> **一句话定位**：把本机所有 AI 工具的 Skill 与 MCP 配置集中**盘点、诊断、适配、同步、测试与治理**。内置 39 款国内外 AI 工具预设，提供 **macOS 桌面端**、**跨平台 CLI** 与 **MCP 诊断服务**三种形态。

<br/>

## 界面预览

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/preview-dark.svg">
  <img alt="SkillDock 桌面端界面预览" src="assets/preview-light.svg" width="100%">
</picture>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 核心能力

<table>
  <tr>
    <td width="50%" valign="top">
      <p><code>01</code> &nbsp;<strong>统一盘点与安全分发</strong></p>
      <p>自动解析本机用户级、项目级与 <code>~/.agents/skills/</code> 共享目录，识别同名共享、同名异版与失效软链。支持跨工具复制、软链与字段格式适配。</p>
    </td>
    <td width="50%" valign="top">
      <p><code>02</code> &nbsp;<strong>健康检查与辅助修复</strong></p>
      <p>检测元数据格式错误、断链、缺失依赖、写死密钥/绝对路径与高危脚本或提示词注入；常见问题提供预览式辅助修复与一键回滚。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p><code>03</code> &nbsp;<strong>上下文预算与防抢活</strong></p>
      <p>拆分估算描述、元数据与正文的上下文占用及截断风险；聚类功能重叠、互相抢触发的 Skill，支持按项目/任务分组独占或增量切换。</p>
    </td>
    <td width="50%" valign="top">
      <p><code>04</code> &nbsp;<strong>三层测试与回归中心</strong></p>
      <p>自动生成正向、反向排斥、边界竞争与隔离执行用例，按目标 Agent 验证加载与运行效果；Skill 内容变动后自动将历史结论标为过期。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p><code>05</code> &nbsp;<strong>防篡改锁定与 MCP 同步</strong></p>
      <p>目录树 SHA-256 锁定与漂移对比；统一盘点 JSON / TOML / YAML 三类 MCP 配置，脱敏跨格式同步、密钥环境变量化与端口冲突重分配。</p>
    </td>
    <td width="50%" valign="top">
      <p><code>06</code> &nbsp;<strong>团队私有源与 CI 门禁</strong></p>
      <p>支持 Git 私有 Skill 仓库、<code>manifest</code> / <code>lock</code> 多设备对齐、<code>deprecated</code> / <code>yanked</code> 告警、<code>policy.yaml</code> 策略引擎、脱敏审计与 SARIF / PR 门禁。</p>
    </td>
  </tr>
</table>

<br/>

| 默认原则 | 机制说明 |
|---|---|
| **预览先行** | 所有写入、分发、同步与修复命令默认仅输出影响预览，携带 `--apply` 才会真正落盘 |
| **原子回滚** | 写入前自动留存快照，支持单次操作、整组切换记录与按 Agent 维度的独立回滚 |
| **密钥脱敏** | MCP 跨格式同步、审计日志（`0o600`）与对外诊断服务默认剥离明文密钥并转为 `${ENV_VAR}` |

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 支持生态

内置 **39 款**国内外 AI 编程工具与 Agent 预设（17 款国际工具 + 22 款国内生态），并支持通过 `skilldock agent-add` 或桌面端接入任意自定义目录。

<details>
<summary>展开查看全部 39 款内置 Agent 预设</summary>

<br/>

| 类别 | 内置预设 |
|---|---|
| **核心默认（2）** | `Codex` · `Claude Code` |
| **国际常用（15）** | `Cursor` · `Gemini CLI` · `OpenCode` · `Roo Code` · `GitHub Copilot` · `Windsurf` · `Kiro` · `Amp` · `Cline` · `Kilo Code` · `Aider` · `Continue` · `Goose` · `Zencoder` · `LM Studio` |
| **国内生态（22）** | `WorkBuddy` · `WorkBuddy AI` · `CodeBuddy` · `DeepSeek Harness (dsh)` · `DeepSeek CLI` · `Qwen Code` · `Trae CN` · `Trae` · `Qoder CN` · `Qoder` · `QoderWork` · `MarsCode 豆包` · `通义灵码` · `文心快码` · `心流 iFlow` · `Kimi Code` · `ZCode 智谱` · `MiniMax` · `CatPaw 美团` · `JoyCode 京东` · `OpenClaw` · `CC Switch` |

</details>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 快速开始

### 系统要求

| 平台 | 支持范围 | 依赖要求 |
|---|---|---|
| **macOS 13+** | 桌面 App（`/Applications/SkillDock.app`）+ 命令行（`skilldock`） | Xcode 15+ 或 Swift 5.9+ 命令行工具 |
| **Linux** | 核心库 `DockCore` + 命令行 `skilldock` | Swift 5.9+ / 6.0 |
| **Windows** | 尚未适配（核心层已通过 `Platform.swift` 预留抽象） | — |

### 构建与安装（macOS）

```bash
git clone https://github.com/fjdaj0419/SkillDock.git
cd SkillDock
bash build.sh
```

脚本会自动下载并校验依赖（`Yams 6.1.0`）、编译打包并完成本地签名，产物位于：

- `/Applications/SkillDock.app` — 桌面应用
- `dist/skilldock` — 命令行工具

### 仅构建命令行与运行测试（macOS / Linux）

```bash
bash Tools/prepare.sh
swift build -c release
swift test
```

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 命令行

所有变更类命令默认只预览，加 `--apply` 才落盘；支持 `--project <目录>` 指定项目作用域，`--json` 输出机器可读结果。

```bash
# 日常盘点与诊断
./dist/skilldock scan                               # 盘点所有 Skill 与共享关系
./dist/skilldock check                              # 检查格式、断链、依赖与安全风险
./dist/skilldock matrix                             # 查看跨 Agent 三层兼容矩阵
./dist/skilldock budget                             # 估算上下文占用与截断风险
./dist/skilldock overlap                            # 分析功能重叠与触发竞争

# 安全分发与回滚（默认预览，加 --apply 执行）
./dist/skilldock link <来源> --to <位置>
./dist/skilldock link <来源> --to <位置> --apply
./dist/skilldock history                            # 查看变更快照
./dist/skilldock restore <编号>                     # 一键回滚指定快照
```

<details>
<summary>展开查看 MCP、测试中心、分组与团队治理命令</summary>

```bash
# MCP 配置盘点、脱敏同步与对外诊断服务
./dist/skilldock mcp                                # 盘点跨 Agent MCP 配置与密钥/端口冲突
./dist/skilldock mcp-probe                          # 非破坏性探测 MCP 连通性
./dist/skilldock mcp-sync <服务> --from <源> --to <目标,...> [--apply]
./dist/skilldock mcp-sanitize <服务> --agent <Agent> [--apply]
./dist/skilldock mcp-serve --read-only              # 以 stdio JSON-RPC 2.0 提供只读 MCP 诊断服务

# 任务分组与三层回归测试
./dist/skilldock group-suggest                      # 智能推荐任务分组
./dist/skilldock group-activate <分组ID> --to <位置> --exclusive [--apply]
./dist/skilldock test-init <Skill名称>              # 自动生成正向/反向/边界/执行用例
./dist/skilldock test-run --all                     # 运行加载与隔离回归测试

# 防篡改、团队私有源与 CI 门禁
./dist/skilldock lock                               # 锁定全部 Skill 的目录树 SHA-256
./dist/skilldock verify --strict                    # 校验漂移与完整性
./dist/skilldock sync-lock [--apply]                # 按项目 manifest/lock 对齐团队 Skill
./dist/skilldock ci-gate --strict --format sarif    # 运行 CI 门禁并输出 Markdown / SARIF 报告
./dist/skilldock --help                             # 查看全部命令与参数
```

</details>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 系统架构

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/architecture-dark.svg">
  <img alt="SkillDock 四层系统架构图" src="assets/architecture-light.svg" width="100%">
</picture>

<br/>

| 目录 | 职责 | 平台属性 |
|---|---|---|
| `Sources/DockCore/` | 扫描、诊断、适配、预算、MCP 同步、测试、策略与 CI 核心引擎 | 跨平台（仅依赖 Foundation、Yams 与系统 C 库） |
| `Sources/Desktop/` | macOS 原生外壳（AppKit + WebKit Bridge） | macOS 专属 |
| `Sources/CLI/` | 命令行入口与格式化输出 | 跨平台（macOS / Linux） |
| `Interface/` | 桌面端界面（无构建依赖的标准 HTML / CSS / JS） | 跨平台 Web 标准 |
| `Tests/DockTests/` | 核心引擎、哈希与进程运行器自动化测试 | 跨平台 |
| `Tools/` | 依赖校验脚本、AppIcon 生成与打包配置 | 构建辅助 |
| `docs/` | 交互式使用指南、项目定位、132 项限制清单与学习清单 | 项目文档 |

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 文档与社区

| 文档 | 说明 |
|---|---|
| [交互式使用指南](docs/SkillDock-使用指南.html) | 离线单页 HTML，按场景演示 SkillDock 4.0 全流程 |
| [项目定位与路线图](docs/SkillDock%20项目定位.md) | 产品定位、V1–V4 里程碑与验收标准 |
| [多 Agent 共用限制清单](docs/多个%20Agent%20共用%20Skill%20限制清单.md) | 14 类、132 项跨平台兼容性检测规则来源 |
| [开发约定（CODEBUDDY.md）](CODEBUDDY.md) | 分层边界、跨平台硬性规范与 CI 门禁说明 |
| [更新日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [安全政策](SECURITY.md) | 版本演进、PR 规范与漏洞私密上报渠道 |

<br/>

## 开源协议

基于 [MIT License](LICENSE) 开源——可自由使用、修改与商用，请保留版权与许可声明；软件按“原样”提供，不作任何担保。
