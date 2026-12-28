<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-en-dark.svg">
  <img alt="SkillDock — Cross-Agent Skill Management & Compatibility Platform" src="assets/hero-en-light.svg" width="100%">
</picture>

<br/><br/>

[![CI](https://img.shields.io/github/actions/workflow/status/fjdaj0419/SkillDock/ci.yml?branch=main&style=flat-square&label=CI&labelColor=0D2052&color=0044FF)](https://github.com/fjdaj0419/SkillDock/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/Version-4.0-0044FF?style=flat-square&labelColor=0D2052)
![Platform](https://img.shields.io/badge/Platform-macOS%2013%2B%20%7C%20Windows%20%7C%20Linux-4E6288?style=flat-square&labelColor=0D2052)
![Agents](https://img.shields.io/badge/Presets-39%20Agents-0044FF?style=flat-square&labelColor=0D2052)
[![License](https://img.shields.io/badge/License-MIT-4E6288?style=flat-square&labelColor=0D2052)](LICENSE)

<br/>

🇨🇳 [简体中文](README.md) &nbsp;·&nbsp; 🇬🇧 **English**

<sub>
  <a href="#-why-skilldock">Why SkillDock</a> &nbsp;·&nbsp;
  <a href="#-live-demos">Demos</a> &nbsp;·&nbsp;
  <a href="#-installation">Install</a> &nbsp;·&nbsp;
  <a href="#-desktop-app-guide">Desktop Guide</a> &nbsp;·&nbsp;
  <a href="#-complete-cli-usage">CLI Guide</a> &nbsp;·&nbsp;
  <a href="#-39-built-in-agents">39 Agents</a> &nbsp;·&nbsp;
  <a href="#-architecture--docs">Architecture</a>
</sub>

</div>

<br/>

> 🧭 **In one sentence**: A local-first control plane for all your AI **Skills & MCP configurations**—built to **inventory, diagnose, adapt, sanitize-sync, regression-test, and govern** across **39 built-in coding agents**, shipped as a **macOS Desktop App**, a **cross-platform CLI**, and a **stdio MCP Diagnostic Server**.

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## ✨ Why SkillDock?

Using Codex, Claude Code, Cursor, Gemini CLI, OpenCode, and Windsurf side-by-side quickly turns Skills and MCP configs into an unmanageable maze. **SkillDock replaces fragile manual copying with a verifiable, reversible workflow:**

| Everyday Pain Point | ❌ Manual Copy-Paste | ✅ With SkillDock |
|---|---|---|
| **📂 Scattered Directories** | Hidden across `~/.claude`, `~/.codex`, `~/.agents`, and project folders | **Auto-inventories 39 agents**—maps entry paths, real files, symlinks & duplicate variants |
| **🔀 Silent Incompatibility** | Frontmatter or dependencies break quietly when moving across agents | **Capability profiles + 132 rules** flag unsupported fields & generate adapted copies |
| **🧠 Context Bloat & Trigger Wars** | Too many skills eat context budget and hijack each other's triggers | **Per-agent token budget meters**, overlap clustering & **exclusive task group switching** |
| **🧪 Blind Edits** | No easy way to verify whether a skill still triggers or executes safely | **3-layer Test Center** (Static → Load → Positive/Negative/Boundary/Exec) with auto-stale flags |
| **🔐 Leaky, Fragmented MCP** | Copying JSON / TOML / YAML by hand breaks comments & leaks API keys | **Comment-preserving cross-format sync**, `${ENV_VAR}` sanitization & port reassignment |
| **🧯 Irreversible Mistakes** | Unlinking a shared folder accidentally deletes the source file | **Preview-first (Dry-Run) by default** (`--apply` to write) + atomic snapshot rollback |
| **🏢 Team Drift & Governance** | No lockfile, no emergency yank, no CI checks | **Private Git registries + SHA-256 lock + `policy.yaml` + `0o600` audit + SARIF CI gate** |

### 🏆 Six Core Advantages

<table>
  <tr>
    <td width="50%" valign="top">
      <p>🎯 <code>01</code> &nbsp;<strong>Zero-Migration Onboarding</strong></p>
      <p>Start directly from your existing setup. Automatically discovers <strong>39 global &amp; regional AI agents</strong> plus <code>~/.agents/skills/</code>, clearly distinguishing symlink unlinking from deleting source files.</p>
    </td>
    <td width="50%" valign="top">
      <p>🛡️ <code>02</code> &nbsp;<strong>Safety-by-Default Guardrails</strong></p>
      <p>Every mutating operation dry-runs first and writes only with <code>--apply</code> or explicit confirmation. Atomic snapshots support single-op, full group-switch, and per-agent rollback.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>🧪 <code>03</code> &nbsp;<strong>3-Layer Verification &amp; Regression</strong></p>
      <p>Backed by <strong>14 categories / 132 compatibility rules</strong>. Verifies static spec, agent loading, and isolated execution—automatically marking stale verdicts whenever files change.</p>
    </td>
    <td width="50%" valign="top">
      <p>⚡ <code>04</code> &nbsp;<strong>Context Budget &amp; Overlap Control</strong></p>
      <p>Measures description, metadata, and body footprint against per-agent truncation caps, clusters overlapping skills, and switches curated task groups on demand.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>🔌 <code>05</code> &nbsp;<strong>Unified Skill + Sanitized MCP</strong></p>
      <p>Syncs JSON / TOML / YAML MCP configs while keeping comments, strips plaintext secrets to <code>${ENV_VAR}</code>, and exposes <code>skilldock mcp-serve</code> so agents can self-diagnose.</p>
    </td>
    <td width="50%" valign="top">
      <p>🧱 <code>06</code> &nbsp;<strong>Local-First &amp; Portable Core</strong></p>
      <p>No cloud lock-in. <code>DockCore</code> depends only on Foundation + Yams (macOS &amp; Linux CI-verified), zero-build Web-standard UI, plus private Git registry &amp; CI/CD governance.</p>
    </td>
  </tr>
</table>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🎬 Live Demos

### 🖥️ Desktop App Workflow

> Four core flows in one loop: **Compatibility Matrix** → **Dry-Run Preview & Atomic Rollback** → **Context Budget & Exclusive Group Switch** → **Sanitized MCP Sync & 3-Layer Regression Tests**.

<p align="center">
  <img alt="SkillDock Desktop Animated Demo" src="assets/demo-desktop.gif" width="100%">
</p>

<details>
<summary>🖼️ View Hi-DPI Static UI Preview (Adaptive GitHub Light / Dark Mode)</summary>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/preview-dark.svg">
  <img alt="SkillDock Desktop Static Preview" src="assets/preview-light.svg" width="100%">
</picture>

</details>

### ⌨️ CLI Workflow

> End-to-end terminal loop: `scan` → dry-run `link` → `--apply` with snapshot → sanitized `mcp-sync` → strict `ci-gate`.

<p align="center">
  <img alt="SkillDock CLI Animated Demo" src="assets/demo-cli.gif" width="100%">
</p>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🚀 Installation

### 💻 Platform Support

| Platform | Deliverables | Install |
|---|---|---|
| **🍎 macOS 13+** (Apple Silicon & Intel) | Native Desktop App (`SkillDock.app`) + CLI (`skilldock`) | Download Universal zip from Releases, or `bash build.sh` |
| **🪟 Windows 10/11** (x86_64) | Desktop UI (`SkillDock-UI.bat` / `skilldock ui`) + CLI (`skilldock.exe`) | Download standalone zip from Releases, or `.\build.ps1` |
| **🐧 Linux** (x86_64) | Desktop UI (`skilldock ui`) + CLI (`skilldock`) | Download `tar.gz` from Releases, or `swift build -c release` |

### 1️⃣ Download Prebuilt Binaries (Recommended)

Grab the latest archive from [**GitHub Releases**](https://github.com/fjdaj0419/SkillDock/releases/latest) (verified with `SHA256SUMS.txt`):

- **🍎 macOS (Universal)**: Download `SkillDock-*-macos-universal.zip` and drag `SkillDock.app` to `/Applications/`.
  > ⚠️ Because the open-source build uses ad-hoc signing (not Apple-notarized), clear the quarantine attribute once if macOS Gatekeeper blocks first launch:
  > ```bash
  > xattr -cr /Applications/SkillDock.app
  > ```
- **🪟 Windows (Zero-Dependency Bundle)**: Download `SkillDock-*-windows-x86_64.zip` and extract the folder (keep DLLs and `Interface/` alongside `skilldock.exe`):
  - **Desktop UI**: Double-click `SkillDock-UI.bat` (opens the full SkillDock interface in a dedicated Edge/Chrome app window on `127.0.0.1`)
  - **CLI**: Run `.\skilldock.exe --help` in PowerShell / CMD (or add the folder to `PATH`)
- **🐧 Linux**: Extract `SkillDock-*-linux-x86_64.tar.gz` and run `./skilldock --help` or `./skilldock ui`.

### 2️⃣ Build from Source

```bash
# macOS (Desktop App + CLI)
git clone https://github.com/fjdaj0419/SkillDock.git && cd SkillDock
bash build.sh

# Windows PowerShell (Swift 6.0+)
.\build.ps1

# Linux / CLI-Only & Unit Tests
bash Tools/prepare.sh && swift build -c release && swift test
```

> 💡 **Sandbox tip**: Set `SKILLDOCK_HOME=/tmp/skilldock-sandbox` to run isolated experiments or automated tests without touching your real local configs.

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🖥️ Desktop App Guide

Launch `/Applications/SkillDock.app` (supports **EN / 中文 toggle**, **Light / Dark theme**, and `⌘K` Command Palette):

1. **🔍 Inventory & Drag-and-Drop Import**: Scans all detected agents and `~/.agents/skills/` on launch; drop any Skill folder or `SKILL.md` into the window for previewed import.
2. **🧩 Compatibility Matrix & Adaptation**: Inspect per-agent verification badges (`Static`, `Loaded`, `Tests Passed`, `Unverified`), diff duplicate variants, and generate adapted copies for unsupported frontmatter fields.
3. **🩺 Health Diagnostics & Assisted Fix**: Review broken symlinks, missing runtime dependencies, hardcoded secrets/paths, and script risks—apply previewed fixes with one-click rollback.
4. **📊 Context Budget & Task Groups**: Track per-agent token budgets, spot overlapping trigger clusters, and switch curated task groups exclusively to reclaim context.
5. **🔌 Unified MCP & Sanitized Sync**: Audit JSON / TOML / YAML MCP configs, replace plaintext secrets with `${ENV_VAR}`, auto-reassign conflicting ports, and roll back per agent.
6. **🧪 3-Layer Test Center & SHA-256 Locks**: Generate positive/negative/boundary/execution test suites, lock directory trees with SHA-256, and detect drift instantly.
7. **🏢 Team Governance & Snapshots**: Subscribe to private Git skill registries, align via `manifest`/`lock`, enforce `policy.yaml`, and inspect the bottom-right dot-matrix pixel companion for live health status.

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## ⌨️ Complete CLI Usage

### ⚙️ Global Flags

| Flag | Purpose |
|---|---|
| `--project <dir>` | Include project-level skills, manifests, and lockfiles |
| `--apply` | Commit changes to disk (without it, mutating commands only preview) |
| `--json` | Emit structured JSON for scripting and pipelines |
| `--strict` | Exit non-zero on failures (`verify`, `policy-check`, `test-run`, `ci-gate`) |

### 🔍 1. Inventory, Diagnostics & Compatibility

```bash
skilldock ui                            # Launch local 127.0.0.1 Desktop UI (Windows / Linux / macOS)
skilldock scan                          # Inventory skills, symlinks & duplicate variants
skilldock scan --project ./my-app       # Include project-scoped skills
skilldock check                         # Static format, dependency, secret & security checks
skilldock matrix                        # 3-layer cross-agent compatibility matrix
skilldock agents                        # List discovered & enabled agents
skilldock show <name-or-path>           # Inspect sources, dependencies, budget & evidence
skilldock conflicts                     # Trigger overlap & rule conflict analysis
skilldock capabilities                  # View built-in platform capability database (alias: caps)
```

### 🔗 2. Distribution, Adaptation, Fixes & Rollback

```bash
skilldock link code-review --to claude           # Dry-run preview
skilldock link code-review --to claude --apply   # Atomic apply + snapshot
skilldock adapt my-skill --to codex --apply      # Generate adapted copy for target agent
skilldock fix ~/.claude/skills/broken --apply    # Fix frontmatter, naming & script permissions
skilldock relink <dead-symlink> --to <source-dir> --apply
skilldock fix-license <entry> --to MIT --apply
skilldock disable <entry> --apply                # Disable entry without deleting source
skilldock unlink <entry> --apply                 # Remove symlink only
skilldock history                                # List operation snapshots
skilldock restore <snapshot-id>                  # Roll back a snapshot
```

### 📊 3. Context Budget, Overlap & Task Groups

```bash
skilldock budget [--agent cursor]                # Estimate token footprint & truncation risks
skilldock overlap                                # Cluster competing/overlapping skills
skilldock group-suggest                          # Auto-suggest context-efficient groups
skilldock group-save "Backend" --skills code-review,sql-audit --scope project
skilldock group-activate <group-id> --to claude --exclusive --apply
skilldock group-history && skilldock group-rollback <id>
```

### 🔌 4. MCP Audit, Sanitized Sync & MCP Diagnostic Server

```bash
skilldock mcp                                    # Audit JSON / TOML / YAML MCP configs
skilldock mcp-probe --timeout 3                  # Non-destructive connectivity probe
skilldock mcp-sync github --from cursor --to codex,claude --apply
skilldock mcp-sanitize github --agent cursor --apply
skilldock mcp-reassign-port local-db --agent codex --apply
skilldock mcp-snippet github --to codex
skilldock mcp-history && skilldock mcp-rollback <id>
```

<details>
<summary>🤖 Connect SkillDock as an MCP Server inside Claude Code / Cursor / Codex</summary>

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

Exposes **10 sanitized diagnostic tools** and **4 read-only resources** over stdio JSON-RPC 2.0 (`--read-only` blocks all script execution tools).

</details>

### 🧪 5. Test Center & 🔒 6. SHA-256 Version Locks

```bash
skilldock test-init code-review                  # Generate positive/negative/boundary/exec suite
skilldock test-list                              # View suites & stale flags
skilldock test-run --all --strict                # Run loading & isolated regression tests

skilldock lock                                   # Lock SHA-256 fingerprints for all skills
skilldock verify --strict                        # Detect drift or missing files
skilldock lock-diff code-review                  # Inspect changes since last lock
skilldock unlock code-review                     # Unlock one skill (--all clears lockfile)
```

### 🏢 7. Team Private Registries, Policy, Audit & 🚦 8. CI Gate

```bash
# Team Registry Maintenance
skilldock registry-init ./team-skills --name "Engineering Skills"
skilldock registry-build ./team-skills --write
skilldock registry-status-set ./team-skills old-skill --status yanked --replacement new-skill

# Developer Sync & Lock Alignment
skilldock remote-add team git@github.com:org/team-skills.git --branch main
skilldock remote-sync
skilldock pull --all --remote team --apply
skilldock manifest-init --project ./my-app
skilldock sync-lock --project ./my-app --apply

# Policy, Audit & CI Gate
skilldock policy-init && skilldock policy-check --strict
skilldock audit 30
skilldock ci-gate --strict --format markdown
skilldock ci-gate --strict --format sarif > skilldock.sarif

# Custom Agents
skilldock agent-add "My Agent" --path ~/.my-agent/skills --project-path .my-agent/skills --shared
```

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 🌐 39 Built-in Agents

<details>
<summary>📂 View all 39 built-in Agent presets (17 Global + 22 China Ecosystem)</summary>

<br/>

| Category | Presets |
|---|---|
| **⭐ Core Defaults (2)** | `Codex` · `Claude Code` |
| **🌍 Global (15)** | `Cursor` · `Gemini CLI` · `OpenCode` · `Roo Code` · `GitHub Copilot` · `Windsurf` · `Kiro` · `Amp` · `Cline` · `Kilo Code` · `Aider` · `Continue` · `Goose` · `Zencoder` · `LM Studio` |
| **🇨🇳 China Ecosystem (22)** | `WorkBuddy` · `WorkBuddy AI` · `CodeBuddy` · `DeepSeek Harness (dsh)` · `DeepSeek CLI` · `Qwen Code` · `Trae CN` · `Trae` · `Qoder CN` · `Qoder` · `QoderWork` · `MarsCode` · `Lingma` · `Comate` · `iFlow` · `Kimi Code` · `ZCode` · `MiniMax` · `CatPaw` · `JoyCode` · `OpenClaw` · `CC Switch` |

</details>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## 📐 Architecture & Docs

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/architecture-dark.svg">
  <img alt="SkillDock 4-Layer Architecture" src="assets/architecture-light.svg" width="100%">
</picture>

<br/>

| Directory | Responsibility | Portability |
|---|---|---|
| `Sources/DockCore/` | Scanning, diagnostics, adaptation, budget, MCP sync, tests, policy & CI engine | ✅ Cross-platform (Foundation, Yams, C stdlib) |
| `Sources/Desktop/` | macOS native shell (AppKit + WebKit Bridge) | 🍎 macOS only |
| `Sources/CLI/` | Cross-platform CLI entry point | ✅ macOS / Linux |
| `Interface/` | Zero-build desktop UI (standard HTML / CSS / JS) | ✅ Web standard |
| `Tests/DockTests/` | Core logic, portable SHA-256 & runner unit tests | ✅ Cross-platform |
| `Tools/` & `docs/` | Build scripts, icon generator, interactive guide & design specs | 🛠️ / 📚 |

### 📚 Documentation & Community

- 🎮 [Interactive Guide (ZH)](docs/SkillDock-使用指南.html) · 🗺️ [Positioning & Roadmap (ZH)](docs/SkillDock%20项目定位.md) · 📋 [132-Rule Limits Checklist (ZH)](docs/多个%20Agent%20共用%20Skill%20限制清单.md)
- 📏 [Engineering Guidelines (CODEBUDDY.md)](CODEBUDDY.md) · 📝 [Changelog](CHANGELOG.md) · 🤝 [Contributing](CONTRIBUTING.md) · 🔐 [Security](SECURITY.md)

<br/>

## 📄 License

Released under the [MIT License](LICENSE). Free to use, modify, and distribute commercially with attribution; provided "as is" without warranty.
