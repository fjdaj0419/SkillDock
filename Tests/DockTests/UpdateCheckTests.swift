import XCTest
@testable import DockCore

final class UpdateCheckTests: XCTestCase {
    func testNormalizeVersion() {
        XCTAssertEqual(AppUpdateChecker.normalizeVersion("v4.0.1"), "4.0.1")
        XCTAssertEqual(AppUpdateChecker.normalizeVersion("V4.2.0 "), "4.2.0")
        XCTAssertEqual(AppUpdateChecker.normalizeVersion("  4.0.1\n"), "4.0.1")
        XCTAssertEqual(AppUpdateChecker.normalizeVersion(""), "")
    }

    func testCompareVersions() {
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.0.2", "4.0.1"), .orderedDescending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("v4.0.10", "4.0.2"), .orderedDescending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.1", "4.0.99"), .orderedDescending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.0", "4.0.0"), .orderedSame)
        XCTAssertEqual(AppUpdateChecker.compareVersions("v4.0.1", "4.0.1"), .orderedSame)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.0.0", "4.0.1"), .orderedAscending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.1.0-beta.1", "4.1.0"), .orderedAscending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.1.0-beta.2", "4.1.0-beta.1"), .orderedDescending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.1.0-alpha", "4.1.0-beta"), .orderedAscending)
        XCTAssertEqual(AppUpdateChecker.compareVersions("4.1.0+build.1", "4.1.0+build.2"), .orderedSame)
    }

    func testAllowedReleaseURLs() {
        XCTAssertTrue(AppUpdateChecker.isAllowedReleaseURL("https://github.com/fjdaj0419/SkillDock/releases/tag/v4.1.0"))
        XCTAssertTrue(AppUpdateChecker.isAllowedReleaseURL("https://github.com/fjdaj0419/SkillDock/releases/download/v4.1.0/SkillDock-v4.1.0-macos-universal.zip"))
        XCTAssertTrue(AppUpdateChecker.isAllowedReleaseURL("https://objects.githubusercontent.com/some/file.zip"))

        XCTAssertFalse(AppUpdateChecker.isAllowedReleaseURL("http://github.com/fjdaj0419/SkillDock/releases/latest"))
        XCTAssertFalse(AppUpdateChecker.isAllowedReleaseURL("file:///Applications/SkillDock.app"))
        XCTAssertFalse(AppUpdateChecker.isAllowedReleaseURL("javascript:alert(1)"))
        XCTAssertFalse(AppUpdateChecker.isAllowedReleaseURL("https://evil.example/github.com/releases"))
        XCTAssertFalse(AppUpdateChecker.isAllowedReleaseURL("https://github.com.evil.example/releases"))
        XCTAssertFalse(AppUpdateChecker.isAllowedReleaseURL("https://user@github.com/fjdaj0419/SkillDock"))
    }

    func testParseGitHubReleaseWithUpdateAndAssets() throws {
        let json = """
        {
          "tag_name": "v4.1.0",
          "name": "SkillDock v4.1.0",
          "html_url": "https://github.com/fjdaj0419/SkillDock/releases/tag/v4.1.0",
          "published_at": "2026-12-29T03:00:00Z",
          "draft": false,
          "prerelease": false,
          "body": "- 新增检查更新\\n- 修复若干细节",
          "assets": [
            {
              "name": "SkillDock-v4.1.0-macos-universal.zip",
              "browser_download_url": "https://github.com/fjdaj0419/SkillDock/releases/download/v4.1.0/SkillDock-v4.1.0-macos-universal.zip",
              "size": 6566780
            },
            {
              "name": "SkillDock-v4.1.0-windows-x86_64.zip",
              "browser_download_url": "https://github.com/fjdaj0419/SkillDock/releases/download/v4.1.0/SkillDock-v4.1.0-windows-x86_64.zip",
              "size": 12000000
            },
            {
              "name": "SkillDock-v4.1.0-linux-x86_64.tar.gz",
              "browser_download_url": "https://github.com/fjdaj0419/SkillDock/releases/download/v4.1.0/SkillDock-v4.1.0-linux-x86_64.tar.gz",
              "size": 9000000
            },
            {
              "name": "evil.zip",
              "browser_download_url": "https://evil.example/evil.zip",
              "size": 123
            }
          ]
        }
        """.data(using: .utf8)!

        let macInfo = try AppUpdateChecker.parseGitHubReleaseJSON(json, currentVersion: "4.0.1", platform: "macos")
        XCTAssertTrue(macInfo.hasUpdate)
        XCTAssertEqual(macInfo.latestVersion, "4.1.0")
        XCTAssertEqual(macInfo.currentVersion, "4.0.1")
        XCTAssertEqual(macInfo.recommendedAsset?.name, "SkillDock-v4.1.0-macos-universal.zip")
        XCTAssertEqual(macInfo.assets.count, 3)

        let winInfo = try AppUpdateChecker.parseGitHubReleaseJSON(json, currentVersion: "4.0.1", platform: "windows")
        XCTAssertEqual(winInfo.recommendedAsset?.name, "SkillDock-v4.1.0-windows-x86_64.zip")

        let linuxInfo = try AppUpdateChecker.parseGitHubReleaseJSON(json, currentVersion: "4.0.1", platform: "linux")
        XCTAssertEqual(linuxInfo.recommendedAsset?.name, "SkillDock-v4.1.0-linux-x86_64.tar.gz")
    }

    func testParseGitHubReleaseUpToDateAndSanitizesURL() throws {
        let json = """
        {
          "tag_name": "v4.0.1",
          "html_url": "https://evil.example/fake",
          "draft": false,
          "body": ""
        }
        """.data(using: .utf8)!

        let info = try AppUpdateChecker.parseGitHubReleaseJSON(json, currentVersion: "4.0.1", platform: "macos")
        XCTAssertFalse(info.hasUpdate)
        XCTAssertEqual(info.releaseURL, AppMeta.releasesPageURL)
        XCTAssertNil(info.releaseNotes)
    }

    func testParseGitHubReleaseRejectsDraftAndEmptyTag() {
        let draft = #"{"tag_name":"v5.0.0","draft":true}"#.data(using: .utf8)!
        XCTAssertThrowsError(try AppUpdateChecker.parseGitHubReleaseJSON(draft, currentVersion: "4.0.1"))

        let emptyTag = #"{"tag_name":"   ","draft":false}"#.data(using: .utf8)!
        XCTAssertThrowsError(try AppUpdateChecker.parseGitHubReleaseJSON(emptyTag, currentVersion: "4.0.1"))
    }
}
