## 变更摘要

<!-- 简述本次 PR 解决的问题、核心改动与影响范围 -->

## 关联 Issue

- Closes #

## 自检清单

请对照 [CODEBUDDY.md](CODEBUDDY.md) 确认以下检查项：

- [ ] **跨平台边界**：`Sources/DockCore/` 未引入 Apple 专属框架（`AppKit` / `WebKit` / `CoreGraphics` / `Combine` / `SwiftUI` / 非 `Hash.swift` 的 `CryptoKit`）
- [ ] **系统调用与路径**：新增系统调用已做 `Darwin` / `Glibc` 条件编译，平台路径已收口至 `Sources/DockCore/Platform.swift`
- [ ] **安全默认**：任何写盘 / 同步类变更默认仅预览，加 `--apply` 才落盘，并具备快照与回滚能力
- [ ] **测试通过**：本地已运行 `swift test`，且新增逻辑已补充对应单元测试
- [ ] **文档同步**：如涉及 CLI 命令、Agent 预设或行为变更，已同步更新 README / 文档
