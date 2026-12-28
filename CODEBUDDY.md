# SkillDock 项目约定

跨 Agent 的 Skill 统一管理与兼容性平台。Swift 5.9 包，核心逻辑与界面分离。

## 分层结构

| 层 | 位置 | 规模 | 平台属性 |
|---|---|---|---|
| 核心逻辑 | `Sources/DockCore/` | 约 9200 行 | 必须保持跨平台 |
| 桌面外壳 | `Sources/Desktop/` | 约 490 行 | 允许 macOS 专属 |
| 命令行 | `Sources/CLI/` | 约 830 行 | 目标跨平台 |
| 界面 | `Interface/` | 约 3100 行 | 纯 Web 标准，必须保持跨平台 |

`DockCore` 只依赖 Foundation、Yams，以及系统 C 库（Darwin / Glibc）；桌面端与 CLI 都通过它干活。

## 硬性要求：保留其他操作系统接口

当前只交付 macOS（`Package.swift` 声明 `platforms: [.macOS(.v13)]`，`Tools/Info.plist` 写 `LSMinimumSystemVersion = 13.0`）。**但这不是把代码写成 macOS 专属的理由。** 后续任何改动都必须保证 Linux 与 Windows 的接入路径不被堵死。

### 1. `Sources/DockCore/` 不得引入 Apple 专属框架

禁止在 `DockCore` 中 `import AppKit`、`WebKit`、`CryptoKit`、`Combine`、`CoreGraphics` 等只存在于 Apple 平台的框架。

**唯一例外**：`Hash.swift` 内的 `#if canImport(CryptoKit)` 分支——它把 CryptoKit 包在 `SHA256Hasher` 后面，非 Apple 平台走同文件里的纯 Swift 实现 `PortableSHA256`。**除 `Hash.swift` 之外的任何文件都不得 `import CryptoKit`**，新增哈希需求一律调用 `hash(_:)` 或 `SHA256Hasher`。CI 的 portability-lint 会拦截违规。

### 2. 系统调用一律加平台条件编译

沿用仓库已有写法（`Model.swift:2-6`、`Changes.swift:2-6`、`MCPSync.swift:3-5`、`Audit.swift:2-6`、`CIGate.swift:2-6`、`TestCenter.swift:2-6`）：

```swift
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
```

注意：`Foundation` 在 macOS 上会顺带暴露 Darwin 的符号，**只写 `import Foundation` 在 macOS 上照样能编译，但在 Linux 上会缺符号**。用到 `kill`、`SIGKILL`、`strerror`、`errno`、`renamex_np` 等 C 符号时必须显式加这段条件编译。

已有先例：`Changes.swift` 的 `replace` 为 `renamex_np` 提供了非 Darwin 的 `rename` 回退分支。**新增系统调用必须同样给出非 macOS 分支**，不能只写 Darwin 一支。

### 3. 不硬编码 macOS 路径

平台相关的路径、PATH 分隔符、可执行文件后缀、shell 路径**全部收口在 `Sources/DockCore/Platform.swift`**：

- `Platform.configRoot(home:)` — 配置根目录（macOS `Library/Application Support`、Linux `~/.config`、Windows `AppData/Roaming`）
- `Platform.extraExecutableDirs(home:)` / `pathSeparator` / `isAbsolute` / `executableNames` / `join` — 可执行文件查找
- `Platform.shell` — 执行验证用例的 shell（Unix `/bin/sh -c`、Windows `%ComSpec% /c`）

业务逻辑只调用这些入口，**不得自己写 `/opt/homebrew/bin`、`/bin/sh` 或 `Library/Application Support` 字面量**。CI 的 portability-lint 会拦截违规。

注意 `Analysis.swift` 里匹配 `/tmp/` 的正则**不需要改**：那是识别「别人的脚本是否写了固定临时路径」的诊断规则，不是 SkillDock 自己用的路径。

配置根目录必须继续支持 `SKILLDOCK_HOME` 环境变量覆盖（`Dock.fmDefaultHome`），这是跨平台测试的入口，不要移除。

### 4. 平台差异集中处理，不在业务逻辑里散落判断

新增平台相关行为时，加到 `Platform.swift` 并由调用方使用，不要在扫描、变更、诊断等业务逻辑中到处写 `if macOS`。

### 5. 构建目标按平台条件声明

`Package.swift` 用 `#if os(macOS)` 包裹 `SkillDockMac` 目标（它 import AppKit/WebKit）。去掉这个条件会让 Linux/Windows 上整个 `swift build` 失败。`DockCore`、`skilldock`、`DockTests` 必须在所有平台声明。

### 6. 桌面外壳与界面保持可替换

- `Sources/Desktop/` 可以继续用 `AppKit` + `WebKit`，但不要把业务逻辑写进外壳（`Bridge.swift` 只做转发）。
- `Interface/` 只能使用标准 HTML/CSS/JS，不得依赖 WebKit 私有行为或 Apple 专属字体、材质。

### 7. Agent 预设的路径写法

`Sources/DockCore/Agents.swift` 中 39 个预设目前全是 Unix 风格的 `~/.xxx/skills`。新增预设时保持这一抽象（相对 home 的路径），不要写入 `/Users/...` 这类绝对路径。

## CI 与发版

`.github/workflows/ci.yml` 有四个任务：

| 任务 | 平台 | 作用 |
|---|---|---|
| `macos` | macOS 14 | `swift build` + `swift test` 全量门禁 |
| `linux` | `swift:6.0-jammy` 容器 | 只构建 DockCore + CLI，抓出 Apple 专属 API |
| `windows` | Windows (`windows-latest`) | 编译 DockCore + `skilldock.exe` 并验证 `--version`，守护 Windows 可用性 |
| `portability-lint` | Linux | 静态拦截 DockCore 里的 Apple 框架与 macOS 路径字面量 |

`.github/workflows/release.yml` 在推送 `v*` 标签或手动触发 `workflow_dispatch` 时，自动编译并发布 **macOS Universal (arm64 + x86_64)**、**Windows (x86_64 含运行库与 `SkillDock-UI.bat`)** 与 **Linux (x86_64)** 三端压缩包及 `SHA256SUMS.txt` 到 GitHub Releases。

Linux 与 Windows 两路是「跨平台可用」这条硬性要求的执行者：任何让 `DockCore` 变成单平台专属的改动都会让它们变红。**修改 `DockCore` 后请确认四个任务都是绿的。**

## 常用命令

```bash
swift test            # 31 组自动化测试
bash build.sh         # 打包并签名 dist/SkillDock.app 与 dist/skilldock
```

`Tools/prepare.sh` 会按需下载并校验 Yams 6.1.0 到 `.deps/`。
