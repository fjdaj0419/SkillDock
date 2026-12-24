import XCTest
@testable import DockCore

final class DockTests: XCTestCase {
    private let files = FileManager.default
    private var home: URL!
    private var dock: Dock!

    override func setUpWithError() throws {
        home = files.temporaryDirectory.appendingPathComponent("SkillDock \(UUID().uuidString)")
        try files.createDirectory(at: home, withIntermediateDirectories: false)
        dock = Dock(home: home)
    }

    override func tearDownWithError() throws { try files.removeItem(at: home) }

    @discardableResult
    func make(_ path: String, name: String = "demo", body: String = "# Demo") throws -> URL {
        let url = home.appendingPathComponent(path)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        let content = "---\nname: \(name)\ndescription: >-\n  测试技能\n  的描述\n---\n\(body)"
        try Data(content.utf8).write(to: url.skillFile)
        return url.real
    }

    func link(_ path: String, _ relative: String) throws -> URL {
        let url = home.appendingPathComponent(path)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: url.path, withDestinationPath: relative)
        return url.entryURL
    }

    @discardableResult
    func runChange(_ action: String, _ source: String, _ target: String = "") throws -> Record {
        let plan = try dock.preview(Request(action, source: source, target: target))
        return try dock.apply(plan)
    }

    func testDistinctVersionsSharedFileAndRelativeLinkRestoration() throws {
        let original = try make(".agents/skills/demo")
        let alias = try link(".claude/skills/demo", "../../.agents/skills/demo")
        try make(".agents/skills/demo-external", body: "Other version")
        let skill = try XCTUnwrap(dock.scan().skills.first)
        XCTAssertEqual(skill.relation, "同名异版")
        XCTAssertEqual(skill.entries.count, 3)
        XCTAssertEqual(skill.sources, 2)
        XCTAssertEqual(skill.checks["claude"]?.status, "静态通过")
        XCTAssertEqual(skill.checks["codex"]?.loading, "待验证")
        XCTAssertThrowsError(try runChange("disable", original.path))
        let change = try runChange("unlink", alias.path)
        XCTAssertFalse(alias.exists)
        XCTAssertTrue(original.skillFile.exists)
        XCTAssertEqual(dock.scan().entries.count, 2)
        try runChange("restore", change.id)
        XCTAssertEqual(alias.symlink, "../../.agents/skills/demo")
        XCTAssertEqual(alias.skillFile.real, original.skillFile.real)
    }

    func testStaticChecksKeepUnparsableAndDanglingEntries() throws {
        let skill = try make(".agents/skills/demo")
        let invalid = try make(".claude/skills/bad", name: "bad")
        try Data("---\nname: bad\nx: [\n---\n".utf8).write(to: invalid.skillFile)
        let text = "---\nname: demo\ndescription: test\nrequires:\n  commands: [missing-dock-xyz]\n---\n[ref](references/lost.md)"
        try Data(text.utf8).write(to: skill.skillFile)
        let broken = try link(".codex/skills/dangling", "../missing-directory")
        let report = dock.scan()
        XCTAssertEqual(report.entries.count, 3)
        let issues = report.skills.flatMap(\.issues).map(\.kind)
        for kind in ["引用待核对","缺少命令","YAML 异常","链接失效"] { XCTAssertTrue(issues.contains(kind), kind) }
        let saved = try runChange("unlink", broken.path)
        XCTAssertFalse(broken.exists)
        try runChange("restore", saved.id)
        XCTAssertEqual(broken.symlink, "../missing-directory")
    }

    func testStalePreviewAndModifiedCopyNeverOverwriteNewContent() throws {
        let external = try make("外部 目录/demo")
        let config = external.appendingPathComponent("config.json")
        try Data("v1".utf8).write(to: config)
        let plan = try dock.preview(Request("copy", source: external.path, target: "shared"))
        try Data("v2".utf8).write(to: config)
        XCTAssertThrowsError(try dock.apply(plan))
        let install = try runChange("copy", external.path, "shared")
        let target = URL(fileURLWithPath: install.plan.destination)
        XCTAssertNil(target.symlink)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("config.json")), "v2")
        try Data("local edits".utf8).write(to: target.appendingPathComponent("config.json"))
        XCTAssertThrowsError(try runChange("restore", install.id))
        let sync = try runChange("sync", external.path, "shared")
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("config.json")), "v2")
        try runChange("restore", sync.id)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("config.json")), "local edits")
        let disable = try runChange("disable", target.path)
        XCTAssertFalse(target.exists)
        try runChange("enable", disable.id)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("config.json")), "local edits")
    }

    func testCopyKeepsInternalRelativeLinksAndDetectsMovedExternalLinks() throws {
        let original = try make("sources/demo")
        _ = try link("sources/demo/alias.md", "SKILL.md")
        let saved = try runChange("copy", original.path, "claude")
        let installed = URL(fileURLWithPath: saved.plan.destination)
        XCTAssertEqual(installed.appendingPathComponent("alias.md").real, installed.skillFile.real)
        try runChange("restore", saved.id)
        try Data("external".utf8).write(to: home.appendingPathComponent("sources/note.txt"))
        _ = try link("sources/demo/relative.txt", "../note.txt")
        XCTAssertThrowsError(try runChange("copy", original.path, "claude"))
        XCTAssertFalse(installed.exists)
    }

    func testProjectScopedDistributionAndRevert() throws {
        let original = try make(".agents/skills/demo")
        let project = home.appendingPathComponent("Project")
        try files.createDirectory(at: project, withIntermediateDirectories: false)
        dock = Dock(home: home, project: project)
        let saved = try runChange("link", original.path, "project-claude")
        XCTAssertEqual(dock.scan().entries.count, 2)
        XCTAssertTrue(try Dock(home: home).history().isEmpty)
        try runChange("restore", saved.id)
        XCTAssertEqual(dock.scan().entries.count, 1)
        XCTAssertTrue(original.skillFile.exists)
    }

    func testFailedWriteIsRecordedAndSourceSurvives() throws {
        let original = try make(".agents/skills/demo")
        try Data("occupied".utf8).write(to: home.appendingPathComponent(".claude"))
        XCTAssertThrowsError(try runChange("copy", original.path, "claude"))
        XCTAssertTrue(original.skillFile.exists)
        XCTAssertEqual(try dock.history().first?.state, "failed")
        XCTAssertEqual(try String(contentsOf: home.appendingPathComponent(".claude")), "occupied")
    }

    func testMultiVendorAutoDetectionAndPresetToggle() throws {
        try make(".agents/skills/demo")
        _ = try link(".cursor/skills/demo", "../../.agents/skills/demo")
        try make(".gemini/skills/other", name: "other")
        let scan = dock.scan()
        let keys = Set(scan.agents.map(\.key))
        XCTAssertTrue(keys.contains("cursor"))
        XCTAssertTrue(keys.contains("gemini"))
        XCTAssertFalse(keys.contains("windsurf"))
        let demo = try XCTUnwrap(scan.skills.first { $0.name == "demo" })
        XCTAssertEqual(demo.checks["cursor"]?.status, "静态通过")
        XCTAssertEqual(demo.checks["gemini"]?.status, "共享候选")
        XCTAssertEqual(demo.checks["claude"]?.status, "无入口")
        let other = try XCTUnwrap(scan.skills.first { $0.name == "other" })
        XCTAssertEqual(other.checks["gemini"]?.status, "静态通过")
        // Enable an undetected preset, then hide cursor.
        try dock.setBuiltinAgentEnabled(key: "windsurf", enabled: true)
        try dock.setBuiltinAgentEnabled(key: "cursor", enabled: false)
        let after = dock.scan()
        XCTAssertTrue(after.agents.contains { $0.key == "windsurf" })
        XCTAssertFalse(after.agents.contains { $0.key == "cursor" })
    }

    func testCustomAgentAddDistributeEditAndRemove() throws {
        let original = try make(".agents/skills/demo")
        let saved = try dock.saveCustomAgent(CustomAgent(
            key: "", title: "MyBot", userSkillsPath: "~/.mybot/skills",
            projectSkillsPath: ".mybot/skills", executable: nil, configPath: nil, supportsShared: true
        ))
        XCTAssertEqual(saved.key, "mybot")
        // Duplicate path should be rejected.
        XCTAssertThrowsError(try dock.saveCustomAgent(CustomAgent(
            key: "dup", title: "Dup", userSkillsPath: "~/.mybot/skills"
        )))
        // Protected path should be rejected.
        XCTAssertThrowsError(try dock.saveCustomAgent(CustomAgent(
            key: "bad", title: "Bad", userSkillsPath: home.path
        )))
        // Shared candidate shows up before direct install.
        let before = try XCTUnwrap(dock.scan().skills.first { $0.name == "demo" })
        XCTAssertEqual(before.checks["mybot"]?.status, "共享候选")
        // Distribute into custom agent directly.
        let installed = try runChange("link", original.path, "mybot")
        let after = try XCTUnwrap(dock.scan().skills.first { $0.name == "demo" })
        XCTAssertEqual(after.checks["mybot"]?.status, "静态通过")
        try runChange("restore", installed.id)
        // Edit and remove custom agent.
        let renamed = try dock.saveCustomAgent(CustomAgent(
            key: "mybot", title: "MyBot Pro", userSkillsPath: "~/.mybot/skills",
            projectSkillsPath: ".mybot/skills", supportsShared: false
        ), replacing: "mybot")
        XCTAssertEqual(renamed.title, "MyBot Pro")
        try dock.removeCustomAgent(key: "mybot")
        XCTAssertFalse(dock.scan().agents.contains { $0.key == "mybot" })
    }

    func testChineseVendorPresetsAutoDetect() throws {
        try make(".agents/skills/demo")
        _ = try link(".workbuddy/skills/demo", "../../.agents/skills/demo")
        _ = try link(".dsh/skills/demo", "../../.agents/skills/demo")
        try make(".codebuddy/skills/cn-only", name: "cn-only")
        let scan = dock.scan()
        let keys = Set(scan.agents.map(\.key))
        for expected in ["workbuddy", "dsh", "codebuddy"] {
            XCTAssertTrue(keys.contains(expected), expected)
        }
        XCTAssertEqual(scan.agents.first { $0.key == "workbuddy" }?.region, "cn")
        XCTAssertEqual(scan.agents.first { $0.key == "dsh" }?.region, "cn")
        let demo = try XCTUnwrap(scan.skills.first { $0.name == "demo" })
        XCTAssertEqual(demo.checks["workbuddy"]?.status, "静态通过")
        XCTAssertEqual(demo.checks["dsh"]?.status, "静态通过")
        let cnOnly = try XCTUnwrap(scan.skills.first { $0.name == "cn-only" })
        XCTAssertEqual(cnOnly.checks["codebuddy"]?.status, "静态通过")
    }
}
