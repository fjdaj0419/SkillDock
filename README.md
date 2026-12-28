<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg">
  <img alt="SkillDock — 跨 Agent 的 Skill 统一管理与兼容性平台" src="assets/hero-light.svg" width="100%">
</picture>

<br/><br/>

[![CI](https://img.shields.io/github/actions/workflow/status/fjdaj0419/SkillDock/ci.yml?branch=main&style=flat-square&label=CI&labelColor=0D2052&color=0044FF)](https://github.com/fjdaj0419/SkillDock/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/Version-4.0-0044FF?style=flat-square&labelColor=0D2052)
![Platform](https://img.shields.io/badge/Platform-macOS%2013%2B%20%7C%20Windows%20%7C%20Linux-4E6288?style=flat-square&labelColor=0D2052)
![Agents](https://img.shields.io/badge/Presets-39%20Agents-0044FF?style=flat-square&labelColor=0D2052)
[![License](https://img.shields.io/badge/License-MIT-4E6288?style=flat-square&labelColor=0D2052)](LICENSE)

<br/>

🇨🇳 **简体中文** &nbsp;·&nbsp; 🇬🇧 [English](README.en.md)

<sub>
  <a href="#-为什么选择-skilldock">核心优势</a> &nbsp;·&nbsp;
  <a href="#-动态演示">动态演示</a> &nbsp;·&nbsp;
  <a href="#-快速安装">快速安装</a> &nbsp;·&nbsp;
  <a href="#-桌面端完整用法">桌面端用法</a> &nbsp;·&nbsp;
  <a href="#-命令行完整用法">CLI 完整用法</a> &nbsp;·&nbsp;
  <a href="#-39-款内置-agent-生态">支持生态</a> &nbsp;·&nbsp;
  <a href="#-系统架构与文档">架构与文档</a>
</sub>

</div>

<br/>

> 🧭 **一句话定位**：电脑里所有 AI 工具 **Skill + MCP** 的统一控制面——集中完成**盘点、诊断、适配、脱敏同步、回归测试与团队治理**。内置 **39 款**国内外 AI 工具预设，同时提供 **macOS 桌面端 App**、**跨平台 CLI** 与 **对外 MCP 诊断服务**三种形态。

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## ✨ 为什么选择 SkillDock？

当你同时使用 Codex、Claude Code、Cursor、Gemini CLI、Trae、Qwen Code 等多款 AI 编程工具时，Skill 与 MCP 很快就会变成一团黑盒。**SkillDock 直接把“散落的文件拷贝”升级为可核查、可验证、可回滚的工程体系：**

| 日常痛点 | ❌ 传统手动管理 | ✅ 使用 SkillDock |
|---|---|---|
| **📂 目录分散难盘点** | 散落在 `~/.claude`、`~/.codex`、`~/.agents` 等十几个隐藏目录，不知道装了什么 | **开箱自动盘点 39 款 Agent**，一屏看清入口路径、真实源文件、软链关系与同名异版 |
| **🔀 跨工具不兼容** | 同一份 `SKILL.md` 换个 Agent 就静默失效，查不出缺依赖还是字段不支持 | 内置**多平台能力画像 + 132 项检测规则**，自动标出不兼容字段并生成独立适配副本 |
| **🧠 上下文膨胀 & 抢触发** | Skill 越装越多，Token 被悄悄吃满被截断，多个相似 Skill 互相抢活 | **精确估算各 Agent 描述预算**，聚类重叠 Skill，支持**按任务分组一键独占切换** |
| **🧪 改完不知道能不能用** | 改了描述或脚本全靠肉眼猜，旧结论过期也没提醒 | **三层验证中心**（静态 → 加载 → 正/反/边界/隔离执行测试），文件一改动自动标过期 |
| **🔐 MCP 密钥泄露与格式割裂** | JSON / TOML / YAML 手动互抄易错，明文 API Key 容易误提交进仓库 | **保留注释跨格式合并同步**，自动剥离明文密钥转为 `${ENV_VAR}`，自动解决端口冲突 |
| **🧯 误删误改无法复原** | 解除共享入口一不小心把源文件删掉，配坏了只能手动翻历史 | **全链路默认只预览（Dry-Run）**，`--apply` 才落盘；支持单次、整组与按 Agent **一键回滚** |
| **🏢 团队难同步、难审计** | 新人配环境靠口口相传，高危脚本或过期 Skill 无法统一拦截 | 支持 **Git 私有源 + SHA-256 防篡改锁 + `policy.yaml` + `0o600` 审计 + CI SARIF 门禁** |

### 🏆 六大核心产品优势

<table>
  <tr>
    <td width="50%" valign="top">
      <p>🎯 <code>01</code> &nbsp;<strong>零迁徙成本，直接接管现状</strong></p>
      <p>无需重构已有目录。首次打开即自动识别本机 <strong>39 款国内外 AI 工具</strong>与 <code>~/.agents/skills/</code> 共享池，精准区分解除入口与删除源文件，清晰呈现同名共享与同名异版的行级差异。</p>
    </td>
    <td width="50%" valign="top">
      <p>🛡️ <code>02</code> &nbsp;<strong>零盲改安全护栏（预览 + 快照 + 回滚）</strong></p>
      <p>所有分发、修复、分组切换与 MCP 同步默认只做影响预览，携带 <code>--apply</code> 或弹窗确认才真正落盘；写入前自动留存原子快照，改错随时一键逆序恢复。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>🧪 <code>03</code> &nbsp;<strong>不止搬运，更是三层兼容性验证平台</strong></p>
      <p>对照 <strong>14 类、132 项</strong>跨 Agent 限制规则给出可核查的证据链：静态规范检查 → 目标 Agent 加载验证 → 正/反/边界/隔离脚本回归测试。内容变更后自动标记历史结论为「已过期」。</p>
    </td>
    <td width="50%" valign="top">
      <p>⚡ <code>04</code> &nbsp;<strong>省上下文、防抢活、按需装载</strong></p>
      <p>拆分统计描述、元数据与正文 Token 占比，预警各 Agent 截断红线；基于多信号相似度聚类功能重叠簇，支持智能推荐任务分组并一键独占切换。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>🔌 <code>05</code> &nbsp;<strong>Skill + MCP 统一纳管，明文零泄漏</strong></p>
      <p>同一套界面与 CLI 同时打通 JSON / TOML / YAML 三类 MCP 配置，保留原有注释精准合并，明文密钥强制替换为 <code>${ENV_VAR}</code>，还可启动 <code>mcp-serve</code> 让 AI 自己调用 SkillDock 诊断。</p>
    </td>
    <td width="50%" valign="top">
      <p>🧱 <code>06</code> &nbsp;<strong>本地优先 × 纯净架构 × 团队可治理</strong></p>
      <p>纯本地运行无强制云端依赖；<code>DockCore</code> 仅依赖 Foundation / Yams 保持跨平台纯净，界面层零构建纯 Web 标准；内置团队私有源、SHA-256 锁、策略引擎与 CI 门禁。</p>
    </td>
  </tr>
</table>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🎬 动态演示

### 🖥️ 桌面端核心工作流演示

> 一镜看完：**兼容性矩阵盘点** → **变更预览弹窗与原子快照回滚** → **上下文预算预警与独占分组切换** → **MCP 跨格式脱敏同步与三层回归测试**。

<p align="center">
  <img alt="SkillDock 桌面端完整交互演示动图" src="assets/demo-desktop.gif" width="100%">
</p>

<details>
<summary>🖼️ 查看静态高分辨率界面预览（自适应 GitHub 浅色 / 暗黑模式）</summary>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/preview-dark.svg">
  <img alt="SkillDock 桌面端静态高分预览" src="assets/preview-light.svg" width="100%">
</picture>

</details>

### ⌨️ 命令行核心工作流演示

> 展示真实 CLI 闭环：`scan` 盘点 → `link` 默认预览 → `--apply` 落盘与快照 → `mcp-sync` 脱敏同步 → `ci-gate --strict` 门禁通过。

<p align="center">
  <img alt="SkillDock 命令行完整工作流演示动图" src="assets/demo-cli.gif" width="100%">
</p>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🚀 快速安装

### 💻 系统要求与支持矩阵

| 平台 | 支持形态 | 安装方式 |
|---|---|---|
| **🍎 macOS 13+**（M 芯片 & Intel） | 原生桌面 App（`SkillDock.app`）+ 命令行（`skilldock`） | GitHub Releases 下载 Universal 压缩包，或源码 `bash build.sh` |
| **🪟 Windows 10/11**（x86_64） | 桌面图形界面（`SkillDock-UI.bat` / `skilldock ui`）+ 命令行（`skilldock.exe`） | GitHub Releases 下载免装环境压缩包，或源码 `.\build.ps1` |
| **🐧 Linux**（x86_64） | 桌面图形界面（`skilldock ui`）+ 命令行（`skilldock`） | GitHub Releases 下载 `tar.gz`，或源码 `swift build -c release` |

### 1️⃣ 免编译直接下载（推荐，下载即用）

前往 [**GitHub Releases**](https://github.com/fjdaj0419/SkillDock/releases/latest) 下载对应系统的预编译安装包（附带 `SHA256SUMS.txt` 校验）：

- **🍎 macOS（Apple Silicon + Intel 通用包）**：下载 `SkillDock-*-macos-universal.zip` → 解压后将 `SkillDock.app` 拖入 `/Applications/`。
  > ⚠️ 因使用开源临时签名（未经 Apple 付费公证），首次打开若提示“无法验证开发者 / 已损坏”，在终端执行一次放行命令即可：
  > ```bash
  > xattr -cr /Applications/SkillDock.app
  > ```
- **🪟 Windows（免装 Swift 运行时）**：下载 `SkillDock-*-windows-x86_64.zip` → 解压整个目录（保留同级 DLL 与 `Interface/`）→
  - **桌面界面**：直接双击 `SkillDock-UI.bat`（自动在 Edge / Chrome 独立应用窗口中打开完整界面，仅监听 `127.0.0.1`）
  - **命令行**：在 PowerShell / CMD 中运行 `.\skilldock.exe --help`（或把解压目录加入系统 `PATH`）
- **🐧 Linux**：下载 `SkillDock-*-linux-x86_64.tar.gz` → 解压后运行 `./skilldock --help` 或 `./skilldock ui` 启动本地图形界面。

### 2️⃣ 从源码自行构建

**macOS（构建桌面 App + CLI）**：

```bash
git clone https://github.com/fjdaj0419/SkillDock.git
cd SkillDock
bash build.sh
# 可选：把命令行加入全局 PATH
sudo ln -sf "$(pwd)/dist/skilldock" /usr/local/bin/skilldock
```

**Windows PowerShell（需 Swift 6.0+）**：

```powershell
git clone https://github.com/fjdaj0419/SkillDock.git
cd SkillDock
.\build.ps1
# 产物位于 dist\SkillDock-windows\（含 skilldock.exe、Interface\ 与 SkillDock-UI.bat）
```

**Linux / 仅构建 CLI & 运行测试**：

```bash
bash Tools/prepare.sh      # 下载并校验 Yams 6.1.0 依赖
swift build -c release     # 产出 .build/release/skilldock
swift test                 # 运行自动化测试
```

> 💡 **测试隔离小技巧**：设置环境变量 `SKILLDOCK_HOME=/tmp/my-sandbox` 可让 SkillDock 读写独立沙箱目录，方便体验或编写自动化脚本，完全不影响本机真实配置。

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🖥️ 桌面端完整用法

打开 `/Applications/SkillDock.app` 后，按以下 **7 步**即可掌握桌面端全部核心功能（界面右上角支持 **中文 / EN 实时切换** 与 **浅色 / 暗黑主题**，按 `⌘K` 随时唤出全局命令面板）：

1. **🔍 盘点资产与拖入导入（Skill 资产库）**
   - 首次启动自动扫描本机已安装的 AI 工具与 `~/.agents/skills/`；点击左上角作用域切换器可随时切入任意项目目录。
   - **拖拽导入**：把外部 Skill 文件夹或单个 `SKILL.md` 直接拖进窗口，系统会先弹出影响预览再决定导入。
   - 遇到同名 Skill 时，自动标出是「指向同一源文件的共享软链」还是「内容不同的同名异版」，点击即可查看行级 Diff。
2. **🧩 查看兼容性矩阵与字段适配（兼容性矩阵）**
   - 以 **Skill 为行、Agent 为列**，直观展示每个工具的验证层级（`静态通过` / `已加载` / `用例通过` / `待验证`）。
   - 点击任意单元格可查看检测证据；若目标 Agent 不支持某些 Frontmatter 扩展字段，点击**「生成适配副本」**即可自动转换，不污染源文件。
3. **🩺 一键诊断与预览修复（健康诊断）**
   - 集中列出断链、格式错误、缺失运行时依赖、写死绝对路径/明文密钥、高危脚本与提示词注入风险。
   - 常见问题（缺失文件头、命名不匹配、脚本缺少可执行权限等）支持点击**「辅助修复」**，先看 Diff 预览再原子应用。
4. **📊 释放上下文与按需分组（上下文预算 & 任务分组）**
   - 查看各 Agent 的描述预算进度条与重型 Skill TOP 榜，及时发现触发词互相竞争的重叠簇。
   - 点击**「智能推荐分组」**或自定义任务分组（如“前端开发 / 数据分析 / 发布审查”），预览 Token 减少量后一键**独占切换**，用完支持整组逆序回滚。
5. **🔌 统一管理与脱敏同步 MCP（MCP 配置）**
   - 自动盘点各工具的 JSON / TOML / YAML MCP 配置，高亮明文密钥、传输协议不兼容与端口冲突。
   - 支持跨格式脱敏同步（自动将明文 Token 转为 `${ENV_VAR}`）、原地脱敏与自动分配空闲端口，并支持**按 Agent 单独回滚**。
6. **🧪 回归测试与防篡改锁（测试中心 & 版本锁）**
   - 一键为 Skill 自动生成正向、反向排斥、边界竞争与隔离执行用例，按目标 Agent 跑完后自动反哺兼容性矩阵；文件一旦修改，历史通过记录自动标为「已过期」。
   - 对核心 Skill 执行**目录树 SHA-256 锁定**，实时捕捉本地漂移与篡改。
7. **🏢 团队协作与治理（团队治理 & 快照回滚）**
   - 订阅团队私有 Git 仓库，按项目清单 `skilldock.manifest.json` / 锁文件 `skilldock.lock.json` 一键对齐版本；及时响应 `deprecated` / `yanked` 紧急下架提醒。
   - 侧边栏「快照与回滚」永久可查历次变更，右下角**点阵像素桌宠**实时汇报扫描与异常状态（支持拖拽贴边或收纳至左下角）。

> 📖 想要边看边点？用浏览器直接打开仓库内置的离线交互演示页：[docs/SkillDock-使用指南.html](docs/SkillDock-使用指南.html)

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## ⌨️ 命令行完整用法

### ⚙️ 全局通用参数

| 参数 | 作用说明 |
|---|---|
| `--project <目录>` | 指定要一起扫描与治理的项目目录（支持项目级 `.claude/skills`、`.cursor/skills`、manifest/lock 等） |
| `--apply` | **安全开关**：所有变更/同步/修复命令默认仅预览，明确加 `--apply` 才会写入磁盘 |
| `--json` | 以结构化 JSON 输出结果，方便配合 `jq`、Shell 脚本与自动化流水线 |
| `--strict` | 严格模式（用于 `verify`、`policy-check`、`test-run`、`ci-gate`）：存在阻断项时返回非零退出码 |
| `--help` / `--version` | 查看完整命令帮助 / 当前版本号 |

---

### 🔍 场景 1：日常盘点、诊断与兼容性分析

```bash
skilldock ui                            # 启动本地图形界面（Windows / Linux / macOS 通用，仅监听 127.0.0.1）
skilldock scan                          # 盘点所有 Skill、共享关系与同名异版
skilldock scan --project ./my-app       # 同时盘点指定项目级 Skill
skilldock check                         # 检查格式、断链、缺依赖、明文密钥与脚本风险
skilldock matrix                        # 输出跨 Agent 三层兼容性矩阵
skilldock agents                        # 查看已发现与已启用的 Agent 列表
skilldock show <Skill名或入口路径>       # 查看某 Skill 的来源、链接、依赖、预算与验证依据
skilldock conflicts                     # 分析触发词重叠与规则/指令冲突
skilldock capabilities                  # 查看内置多平台能力画像数据库（别名 caps）
```

### 🔗 场景 2：安全分发、字段适配、辅助修复与快照回滚

```bash
# 跨 Agent 分发（支持 link 软链 / copy 复制 / sync 同步 / adapt 自动适配副本）
skilldock link code-review --to claude           # 1) 先预览影响范围与目标路径
skilldock link code-review --to claude --apply   # 2) 确认无误后原子执行
skilldock adapt my-skill --to codex --apply      # 为目标 Agent 生成移除不支持字段的适配副本

# 辅助修复与软链修复
skilldock fix ~/.claude/skills/broken-skill              # 预览格式、脱敏与脚本权限修复
skilldock fix ~/.claude/skills/broken-skill --apply      # 执行修复并备份快照
skilldock relink ~/.claude/skills/dead-link --to ~/.agents/skills/real-dir --apply
skilldock fix-license ~/.agents/skills/my-skill --to MIT --apply

# 停用、解除软链与一键回滚
skilldock disable ~/.claude/skills/unused --apply        # 停用入口（保留源文件）
skilldock unlink ~/.claude/skills/shared-link --apply    # 仅解除软链（绝不删源文件）
skilldock history                                        # 查看全部变更快照列表
skilldock restore <快照编号>                              # 一键回滚指定变更
skilldock enable <记录编号>                               # 重新启用曾停用的入口
```

### 📊 场景 3：上下文预算、重叠分析与任务分组切换

```bash
skilldock budget                                 # 估算全部 Agent 的上下文占用与截断风险
skilldock budget --agent cursor                  # 仅查看指定 Agent 的预算与重型 Skill 排行
skilldock overlap                                # 聚类功能重叠簇，识别互相抢触发的 Skill

# 按项目 / 任务分组按需装载
skilldock groups                                 # 查看已保存分组
skilldock group-suggest                          # 一键智能推荐任务分组
skilldock group-save "后端审查" --skills code-review,sql-audit --scope project
skilldock group-activate <分组ID> --to claude --exclusive          # 预览独占切换与 Token 节省量
skilldock group-activate <分组ID> --to claude --exclusive --apply  # 应用切换
skilldock group-history                          # 查看分组切换历史
skilldock group-rollback <编号>                   # 一键逆序回滚整组变更
skilldock group-remove <分组ID>                   # 删除分组
```

### 🔌 场景 4：MCP 盘点、脱敏同步、连通性探测与对外诊断服务

```bash
skilldock mcp                                    # 盘点全部 Agent 的 JSON/TOML/YAML MCP 配置与风险
skilldock mcp-probe --timeout 3                  # 非破坏性探测已启用 MCP 的命令与端口连通性

# 跨格式脱敏同步（自动剥离明文密钥为 ${ENV_VAR}，保留原注释）
skilldock mcp-sync github --from cursor --to codex,claude          # 先预览跨格式转换与脱敏结果
skilldock mcp-sync github --from cursor --to codex,claude --apply  # 写入并二次解析复检
skilldock mcp-sanitize github --agent cursor --apply               # 原地把明文密钥替换为 ${ENV_VAR}
skilldock mcp-reassign-port local-db --agent codex --apply         # 自动为冲突端口分配空闲端口
skilldock mcp-snippet github --to codex                            # 仅生成目标格式的脱敏配置片段
skilldock mcp-history                                              # 查看 MCP 同步快照
skilldock mcp-rollback <编号>                                       # 按 Agent 独立回滚（拒绝覆盖人工修改）
```

<details>
<summary>🤖 把 SkillDock 接入你的 AI Agent（作为 MCP 诊断服务调用）</summary>

<br/>

SkillDock 内置标准 **stdio JSON-RPC 2.0 MCP 服务**，暴露 **10 项脱敏诊断工具**与 **4 类只读资源**（加 `--read-only` 可彻底阻断脚本执行工具）：

```json
{
  "mcpServers": {
    "skilldock": {
      "command": "/usr/local/bin/skilldock",
      "args": ["mcp-serve", "--read-only"]
    }
  }
}
```

接入后，你可以直接在 Claude Code / Cursor / Codex 对话里让 AI 自行盘点本机 Skill 冲突、估算上下文预算或检查 MCP 接入状态。

</details>

### 🧪 场景 5：三层测试与回归验证

```bash
skilldock test-init code-review                  # 为指定 Skill 自动生成正向/反向/边界/执行回归用例
skilldock test-list                              # 查看全部测试集与验证状态（含过期标记）
skilldock test-run code-review --agent claude    # 针对指定 Agent 执行加载与触发回归测试
skilldock test-run --all --strict                # 运行全部回归测试，失败返回非零退出码
```

### 🔒 场景 6：防篡改版本锁与漂移校验

```bash
skilldock lock                                   # 为全部 Skill 生成目录树 SHA-256 指纹锁
skilldock lock code-review api-docs              # 仅锁定指定 Skill
skilldock verify --strict                        # 实时校验一致 / 漂移 / 缺失状态
skilldock lock-diff code-review                  # 查看指定 Skill 相对锁定版本的改动差异
skilldock unlock code-review                     # 解除单个 Skill 锁定（--all 清空锁文件）
```

### 🏢 场景 7：团队私有仓库、清单锁与安全策略审计

```bash
# 1) 团队仓库管理员：初始化并发布私有 Skill 仓库
skilldock registry-init ./team-skills-repo --name "Engineering Skills"
skilldock registry-build ./team-skills-repo --write
skilldock registry-status-set ./team-skills-repo old-skill \
  --status yanked --message "存在高危脚本，请立即升级" --replacement new-skill

# 2) 开发者：订阅私有源并按项目清单 / 锁文件多设备对齐
skilldock remote-add team git@github.com:org/team-skills.git --branch main
skilldock remote-sync                            # 同步私有源并校验索引完整性
skilldock pull --all --remote team --apply       # 校验 SHA-256 并安全拉取（自动拦截 yanked）
skilldock manifest-init --project ./my-app       # 生成项目级 skilldock.manifest.json
skilldock sync-lock --project ./my-app --apply   # 新设备一键对齐全部团队 Skill 并更新 skilldock.lock.json

# 3) 安全策略与追加式脱敏审计
skilldock policy-init                            # 生成默认 policy.yaml 模板
skilldock policy-check --strict                  # 按策略校验来源、禁装项、高危脚本、注入与许可证
skilldock audit 30                               # 查看最近 30 条 0o600 脱敏审计日志
skilldock audit-config --webhook https://hooks.example.com/audit --auth-env AUDIT_TOKEN --on
```

### 🚦 场景 8：CI/CD 门禁接入（PR Markdown / SARIF 2.1.0）

一条命令跑通静态规范、策略合规、索引完整性、预算、重叠、锁校验与回归测试：

```bash
skilldock ci-gate --strict --format markdown     # 输出适合 PR 评论的 Markdown 门禁报告
skilldock ci-gate --strict --format sarif > skilldock.sarif  # 输出 GitHub Code Scanning SARIF 2.1.0
```

<details>
<summary>📋 复制即用的 GitHub Actions 门禁工作流示例</summary>

```yaml
name: SkillDock Gate
on: [pull_request]
jobs:
  skill-gate:
    runs-on: ubuntu-latest
    container: swift:6.0-jammy
    steps:
      - uses: actions/checkout@v4
      - name: Run SkillDock CI Gate
        run: |
          skilldock ci-gate --strict --project . --format sarif > skilldock.sarif
      - uses: github/codeql-action/upload-sarif@v3
        if: always()
        with:
          sarif_file: skilldock.sarif
```

</details>

### 🧩 场景 9：接入自定义 Agent 目录

```bash
skilldock agent-add "My Agent" --path ~/.my-agent/skills --project-path .my-agent/skills --shared
skilldock agent-toggle cursor --on               # 启用或隐藏内置预设（--on / --off）
skilldock agent-remove my-agent                  # 移除自定义 Agent
```

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🌐 39 款内置 Agent 生态

开箱内置 **17 款国际主流工具 + 22 款国内生态工具**，同时原生识别通用共享目录 `~/.agents/skills/`，并支持无限扩展自定义目录。

<details>
<summary>📂 展开查看全部 39 款内置 Agent 预设清单</summary>

<br/>

| 分类 | 内置预设 |
|---|---|
| **⭐ 核心默认（2）** | `Codex` · `Claude Code` |
| **🌍 国际主流（15）** | `Cursor` · `Gemini CLI` · `OpenCode` · `Roo Code` · `GitHub Copilot` · `Windsurf` · `Kiro` · `Amp` · `Cline` · `Kilo Code` · `Aider` · `Continue` · `Goose` · `Zencoder` · `LM Studio` |
| **🇨🇳 国内生态（22）** | `WorkBuddy` · `WorkBuddy AI` · `CodeBuddy` · `DeepSeek Harness (dsh)` · `DeepSeek CLI` · `Qwen Code` · `Trae CN` · `Trae` · `Qoder CN` · `Qoder` · `QoderWork` · `MarsCode 豆包` · `通义灵码` · `文心快码` · `心流 iFlow` · `Kimi Code` · `ZCode 智谱` · `MiniMax` · `CatPaw 美团` · `JoyCode 京东` · `OpenClaw` · `CC Switch` |

</details>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 📐 系统架构与文档

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/architecture-dark.svg">
  <img alt="SkillDock 四层系统架构图" src="assets/architecture-light.svg" width="100%">
</picture>

<br/>

| 目录 | 职责说明 | 跨平台属性 |
|---|---|---|
| `Sources/DockCore/` | 扫描、诊断、适配、预算、分组、MCP 同步、三层测试、策略与 CI 门禁核心引擎 | ✅ 跨平台（仅依赖 Foundation、Yams 与系统 C 库） |
| `Sources/Desktop/` | macOS 原生桌面外壳（AppKit + WebKit Bridge） | 🍎 macOS 专属 |
| `Sources/CLI/` | 命令行入口与结构化输出 | ✅ 跨平台（macOS / Linux） |
| `Interface/` | 零构建桌面端界面（纯标准 HTML / CSS / JS） | ✅ 跨平台 Web 标准 |
| `Tests/DockTests/` | 核心逻辑、可移植 SHA-256 与进程运行器单元测试 | ✅ 跨平台 |
| `Tools/` | 依赖准备校验、AppIcon 生成与打包配置 | 🛠️ 构建工具 |
| `docs/` | 交互式演示页、项目定位、132 项限制清单与学习清单 | 📚 项目文档 |

### 📚 延伸文档与社区

| 文档 | 内容说明 |
|---|---|
| 🎮 [交互式使用指南](docs/SkillDock-使用指南.html) | 离线单页 HTML，按场景手把手演示 SkillDock 4.0 全流程 |
| 🗺️ [项目定位与路线图](docs/SkillDock%20项目定位.md) | 产品定位、V1–V4 演进里程碑与完整验收标准 |
| 📋 [多 Agent 共用限制清单](docs/多个%20Agent%20共用%20Skill%20限制清单.md) | 14 类、132 项跨平台兼容性检测规则依据 |
| 📏 [开发约定（CODEBUDDY.md）](CODEBUDDY.md) | 分层红线、跨平台规范与三路 CI 门禁说明 |
| 📝 [更新日志](CHANGELOG.md) · 🤝 [贡献指南](CONTRIBUTING.md) · 🔐 [安全政策](SECURITY.md) | 版本演进、PR 自检规范与安全漏洞私密上报渠道 |

<br/>

## 📄 开源协议

基于 [MIT License](LICENSE) 开源——可自由使用、修改与商用，请保留版权与许可声明；软件按“原样”提供，不作任何担保。
