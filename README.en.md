<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-en-dark.svg">
  <img alt="SkillDock — Cross-Agent Skill Management & Compatibility Platform" src="assets/hero-en-light.svg" width="100%">
</picture>

<br/><br/>

[![CI](https://img.shields.io/github/actions/workflow/status/fjdaj0419/SkillDock/ci.yml?branch=main&style=flat-square&label=CI&labelColor=0D2052&color=0044FF)](https://github.com/fjdaj0419/SkillDock/actions/workflows/ci.yml)
![Version](https://img.shields.io/badge/Version-4.0-0044FF?style=flat-square&labelColor=0D2052)
![Platform](https://img.shields.io/badge/Platform-macOS%2013%2B%20%7C%20Linux-4E6288?style=flat-square&labelColor=0D2052)
![Agents](https://img.shields.io/badge/Presets-39%20Agents-0044FF?style=flat-square&labelColor=0D2052)
[![License](https://img.shields.io/badge/License-MIT-4E6288?style=flat-square&labelColor=0D2052)](LICENSE)

<br/>

[简体中文](README.md) &nbsp;·&nbsp; **English**

<sub>
  <a href="#interface-preview">Preview</a> &nbsp;·&nbsp;
  <a href="#capabilities">Capabilities</a> &nbsp;·&nbsp;
  <a href="#supported-agents">39 Agents</a> &nbsp;·&nbsp;
  <a href="#quick-start">Quick Start</a> &nbsp;·&nbsp;
  <a href="#cli-reference">CLI</a> &nbsp;·&nbsp;
  <a href="#architecture">Architecture</a> &nbsp;·&nbsp;
  <a href="#documentation">Docs</a>
</sub>

</div>

<br/>

> **In one sentence**: A local-first control plane to **inventory, diagnose, adapt, sync, test, and govern** AI Skills and MCP configurations across all your coding agents—available as a **macOS Desktop App**, a **cross-platform CLI**, and a **stdio MCP Diagnostic Server**.

<br/>

## Interface Preview

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/preview-dark.svg">
  <img alt="SkillDock Desktop Interface Preview" src="assets/preview-light.svg" width="100%">
</picture>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## Capabilities

<table>
  <tr>
    <td width="50%" valign="top">
      <p><code>01</code> &nbsp;<strong>Unified Inventory &amp; Safe Distribution</strong></p>
      <p>Scans user-level, project-level, and shared <code>~/.agents/skills/</code> directories; resolves symlinks, duplicate variants, and broken links with cross-agent copy, link, and format adaptation.</p>
    </td>
    <td width="50%" valign="top">
      <p><code>02</code> &nbsp;<strong>Health Diagnostics &amp; Assisted Fixes</strong></p>
      <p>Detects malformed frontmatter, missing dependencies, hardcoded secrets/paths, risky scripts, and prompt injection patterns—with previewed auto-fixes and one-click rollback.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p><code>03</code> &nbsp;<strong>Context Budget &amp; Overlap Control</strong></p>
      <p>Estimates description, metadata, and body token footprint against agent truncation limits; clusters overlapping skills and enables on-demand task group switching.</p>
    </td>
    <td width="50%" valign="top">
      <p><code>04</code> &nbsp;<strong>3-Layer Test &amp; Regression Center</strong></p>
      <p>Generates positive, negative, boundary, and isolated execution test suites per agent; automatically marks historical verifications stale whenever skill files change.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p><code>05</code> &nbsp;<strong>Tamper Lock &amp; Sanitized MCP Sync</strong></p>
      <p>Locks directory trees with SHA-256 drift detection; inventories JSON / TOML / YAML MCP configs, strips plaintext secrets to <code>${ENV_VAR}</code>, and resolves port conflicts.</p>
    </td>
    <td width="50%" valign="top">
      <p><code>06</code> &nbsp;<strong>Team Registry &amp; CI Gate</strong></p>
      <p>Private Git skill registries, committable <code>manifest</code>/<code>lock</code> alignment, <code>deprecated</code>/<code>yanked</code> alerts, <code>policy.yaml</code> enforcement, <code>0o600</code> audit logs, and Markdown / SARIF CI gates.</p>
    </td>
  </tr>
</table>

<br/>

| Safety Principle | Guarantee |
|---|---|
| **Preview First** | All mutating commands dry-run by default; disk writes only happen when `--apply` is explicitly passed |
| **Atomic Rollback** | Snapshots are captured before every write—supporting single-op, group-switch, and per-agent rollback |
| **Secret Sanitization** | Plaintext tokens are stripped to `${ENV_VAR}` across MCP syncs, `0o600` audit logs, and MCP server output |

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## Supported Agents

Ships with **39 built-in presets** (17 global + 22 regional ecosystem tools) plus custom directory registration via `skilldock agent-add`.

<details>
<summary>View all 39 built-in Agent presets</summary>

<br/>

| Category | Built-in Presets |
|---|---|
| **Core Defaults (2)** | `Codex` · `Claude Code` |
| **Global (15)** | `Cursor` · `Gemini CLI` · `OpenCode` · `Roo Code` · `GitHub Copilot` · `Windsurf` · `Kiro` · `Amp` · `Cline` · `Kilo Code` · `Aider` · `Continue` · `Goose` · `Zencoder` · `LM Studio` |
| **China Ecosystem (22)** | `WorkBuddy` · `WorkBuddy AI` · `CodeBuddy` · `DeepSeek Harness (dsh)` · `DeepSeek CLI` · `Qwen Code` · `Trae CN` · `Trae` · `Qoder CN` · `Qoder` · `QoderWork` · `MarsCode` · `Lingma` · `Comate` · `iFlow` · `Kimi Code` · `ZCode` · `MiniMax` · `CatPaw` · `JoyCode` · `OpenClaw` · `CC Switch` |

</details>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## Quick Start

### Requirements

| Platform | Support | Toolchain |
|---|---|---|
| **macOS 13+** | Desktop App (`/Applications/SkillDock.app`) + CLI (`skilldock`) | Xcode 15+ or Swift 5.9+ CLI Tools |
| **Linux** | Core library `DockCore` + CLI (`skilldock`) | Swift 5.9+ / 6.0 |
| **Windows** | Planned (portable core abstractions live in `Platform.swift`) | — |

### Build & Install (macOS)

```bash
git clone https://github.com/fjdaj0419/SkillDock.git
cd SkillDock
bash build.sh
```

This fetches and verifies `Yams 6.1.0`, builds, bundles, and ad-hoc signs:

- `/Applications/SkillDock.app` — Desktop application
- `dist/skilldock` — Standalone CLI binary

### CLI-Only Build & Tests (macOS / Linux)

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

## CLI Reference

Every mutating command previews changes by default; append `--apply` to commit. Pass `--project <dir>` for project scope and `--json` for structured scripting output.

```bash
# Inventory & Diagnostics
./dist/skilldock scan                               # Inventory skills, symlinks & shared sources
./dist/skilldock check                              # Run format, dependency & security checks
./dist/skilldock matrix                             # Inspect 3-layer cross-agent compatibility matrix
./dist/skilldock budget                             # Estimate context footprint & truncation risk
./dist/skilldock overlap                            # Detect overlapping skills & trigger competition

# Safe Distribution & Rollback
./dist/skilldock link <source> --to <target>
./dist/skilldock link <source> --to <target> --apply
./dist/skilldock history                            # View operation snapshots
./dist/skilldock restore <id>                       # Roll back a snapshot
```

<details>
<summary>View MCP, Test Center, Groups &amp; Team Governance commands</summary>

```bash
# MCP Inventory, Sanitized Sync & Diagnostic Server
./dist/skilldock mcp                                # Audit MCP configs, secrets & port conflicts
./dist/skilldock mcp-probe                          # Non-destructive connectivity probe
./dist/skilldock mcp-sync <server> --from <src> --to <dst,...> [--apply]
./dist/skilldock mcp-sanitize <server> --agent <agent> [--apply]
./dist/skilldock mcp-serve --read-only              # Expose read-only stdio JSON-RPC 2.0 MCP server

# Task Groups & Regression Testing
./dist/skilldock group-suggest                      # Suggest context-aware skill groups
./dist/skilldock group-activate <group-id> --to <target> --exclusive [--apply]
./dist/skilldock test-init <skill>                  # Generate positive/negative/boundary/exec suite
./dist/skilldock test-run --all                     # Execute loading & isolated regression tests

# Lockfiles, Private Registries & CI Gate
./dist/skilldock lock                               # Lock SHA-256 directory fingerprints
./dist/skilldock verify --strict                    # Verify integrity & drift
./dist/skilldock sync-lock [--apply]                # Align team skills from manifest/lock
./dist/skilldock ci-gate --strict --format sarif    # Run CI gate with Markdown / SARIF output
./dist/skilldock --help                             # Show full command list
```

</details>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/architecture-dark.svg">
  <img alt="SkillDock 4-Layer Architecture" src="assets/architecture-light.svg" width="100%">
</picture>

<br/>

| Directory | Responsibility | Portability |
|---|---|---|
| `Sources/DockCore/` | Scanning, diagnostics, adaptation, budget, MCP sync, tests, policy & CI engine | Cross-platform (Foundation, Yams, C stdlib only) |
| `Sources/Desktop/` | macOS native shell (AppKit + WebKit Bridge) | macOS only |
| `Sources/CLI/` | Cross-platform CLI entry point | macOS / Linux |
| `Interface/` | Zero-build desktop UI (standard HTML / CSS / JS) | Web standard |
| `Tests/DockTests/` | Core logic, portable SHA-256 & runner unit tests | Cross-platform |
| `Tools/` | Dependency fetcher, icon generator & packaging metadata | Build tooling |
| `docs/` | Interactive HTML guide, positioning doc & 132-item checklist | Documentation |

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/divider-dark.svg">
  <img alt="" src="assets/divider-light.svg" width="100%">
</picture>

## Documentation

| Document | Description |
|---|---|
| [Interactive Guide (ZH)](docs/SkillDock-使用指南.html) | Offline single-page walkthrough of SkillDock 4.0 workflows |
| [Positioning & Roadmap (ZH)](docs/SkillDock%20项目定位.md) | Architecture decisions, V1–V4 milestones & acceptance criteria |
| [Cross-Agent Limits Checklist (ZH)](docs/多个%20Agent%20共用%20Skill%20限制清单.md) | 14 categories, 132 cross-platform compatibility rules |
| [Engineering Guidelines (CODEBUDDY.md)](CODEBUDDY.md) | Layer boundaries, portability guardrails & CI checks |
| [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) | Releases, PR workflow & vulnerability reporting |

<br/>

## License

Released under the [MIT License](LICENSE). Free to use, modify, and distribute commercially with attribution; provided "as is" without warranty.
