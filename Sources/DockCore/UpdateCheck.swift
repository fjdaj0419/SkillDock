import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AppMeta {
    public static let version = "4.0.2"
    public static let githubRepo = "fjdaj0419/SkillDock"
    public static let latestReleaseAPIURL = "https://api.github.com/repos/\(githubRepo)/releases/latest"
    public static let releasesPageURL = "https://github.com/\(githubRepo)/releases/latest"

    public static var platformName: String {
        #if os(macOS)
        return "macos"
        #elseif os(Windows)
        return "windows"
        #else
        return "linux"
        #endif
    }
}

public struct AppUpdateAsset: Codable, Equatable {
    public let name: String
    public let downloadURL: String
    public let size: Int64

    public init(name: String, downloadURL: String, size: Int64) {
        self.name = name
        self.downloadURL = downloadURL
        self.size = size
    }
}

public struct AppUpdateInfo: Codable, Equatable {
    public let currentVersion: String
    public let latestVersion: String
    public let hasUpdate: Bool
    public let releaseURL: String
    public let releaseName: String?
    public let releaseNotes: String?
    public let publishedAt: String?
    public let checkedAt: Date
    public let platform: String
    public let assets: [AppUpdateAsset]
    public let recommendedAsset: AppUpdateAsset?

    public init(
        currentVersion: String,
        latestVersion: String,
        hasUpdate: Bool,
        releaseURL: String,
        releaseName: String? = nil,
        releaseNotes: String? = nil,
        publishedAt: String? = nil,
        checkedAt: Date = Date(),
        platform: String = AppMeta.platformName,
        assets: [AppUpdateAsset] = [],
        recommendedAsset: AppUpdateAsset? = nil
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.hasUpdate = hasUpdate
        self.releaseURL = releaseURL
        self.releaseName = releaseName
        self.releaseNotes = releaseNotes
        self.publishedAt = publishedAt
        self.checkedAt = checkedAt
        self.platform = platform
        self.assets = assets
        self.recommendedAsset = recommendedAsset
    }
}

private struct GitHubReleaseAssetPayload: Decodable {
    let name: String
    let browser_download_url: String
    let size: Int64?
}

private struct GitHubReleasePayload: Decodable {
    let tag_name: String
    let html_url: String?
    let name: String?
    let body: String?
    let published_at: String?
    let draft: Bool?
    let prerelease: Bool?
    let assets: [GitHubReleaseAssetPayload]?
}

public enum AppUpdateChecker {
    public static func normalizeVersion(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let a = splitSemVer(lhs)
        let b = splitSemVer(rhs)
        let maxCore = max(a.core.count, b.core.count)
        for i in 0..<maxCore {
            let av = i < a.core.count ? a.core[i] : 0
            let bv = i < b.core.count ? b.core[i] : 0
            if av < bv { return .orderedAscending }
            if av > bv { return .orderedDescending }
        }
        switch (a.prerelease.isEmpty, b.prerelease.isEmpty) {
        case (true, true):
            return .orderedSame
        case (true, false):
            return .orderedDescending
        case (false, true):
            return .orderedAscending
        case (false, false):
            let maxPre = max(a.prerelease.count, b.prerelease.count)
            for i in 0..<maxPre {
                if i >= a.prerelease.count { return .orderedAscending }
                if i >= b.prerelease.count { return .orderedDescending }
                let ap = a.prerelease[i]
                let bp = b.prerelease[i]
                if ap == bp { continue }
                let aNum = Int(ap)
                let bNum = Int(bp)
                switch (aNum, bNum) {
                case let (an?, bn?):
                    return an < bn ? .orderedAscending : .orderedDescending
                case (.some, .none):
                    return .orderedAscending
                case (.none, .some):
                    return .orderedDescending
                case (.none, .none):
                    return ap.compare(bp, options: [.literal])
                }
            }
            return .orderedSame
        }
    }

    private static func splitSemVer(_ raw: String) -> (core: [Int], prerelease: [String]) {
        var text = normalizeVersion(raw)
        if let plusIdx = text.firstIndex(of: "+") {
            text = String(text[..<plusIdx])
        }
        var prerelease: [String] = []
        if let dashIdx = text.firstIndex(of: "-") {
            let pre = String(text[text.index(after: dashIdx)...])
            text = String(text[..<dashIdx])
            prerelease = pre.split(separator: ".").map(String.init).filter { !$0.isEmpty }
        }
        let core = text.split(separator: ".").map { part -> Int in
            let digits = part.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
        return (core.isEmpty ? [0] : core, prerelease)
    }

    public static func isAllowedReleaseURL(_ raw: String) -> Bool {
        guard let comps = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              comps.scheme?.lowercased() == "https",
              comps.user == nil,
              comps.password == nil,
              let host = comps.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        return host == "github.com"
            || host.hasSuffix(".github.com")
            || host == "githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    public static func selectRecommendedAsset(from assets: [AppUpdateAsset], platform: String = AppMeta.platformName) -> AppUpdateAsset? {
        let lowerPlatform = platform.lowercased()
        let lowerAssets = assets.map { (asset: $0, lower: $0.name.lowercased()) }
        switch lowerPlatform {
        case "macos":
            return lowerAssets.first(where: { $0.lower.contains("macos") && $0.lower.contains("universal") && $0.lower.hasSuffix(".zip") })?.asset
                ?? lowerAssets.first(where: { $0.lower.contains("macos") && $0.lower.hasSuffix(".zip") })?.asset
        case "windows":
            return lowerAssets.first(where: { $0.lower.contains("windows") && $0.lower.hasSuffix(".zip") })?.asset
        default:
            return lowerAssets.first(where: { $0.lower.contains("linux") && $0.lower.hasSuffix(".tar.gz") })?.asset
        }
    }

    public static func parseGitHubReleaseJSON(
        _ data: Data,
        currentVersion: String = AppMeta.version,
        now: Date = Date(),
        platform: String = AppMeta.platformName
    ) throws -> AppUpdateInfo {
        let payload: GitHubReleasePayload
        do {
            payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw DockError("解析 GitHub Release 信息失败。")
        }
        if payload.draft == true {
            throw DockError("最新记录为草稿版本，暂不可用。")
        }
        let latest = normalizeVersion(payload.tag_name)
        guard !latest.isEmpty else {
            throw DockError("GitHub Release 缺少版本号标签。")
        }
        let current = normalizeVersion(currentVersion)
        let candidateURL = (payload.html_url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let safeURL = isAllowedReleaseURL(candidateURL) ? candidateURL : AppMeta.releasesPageURL

        let validAssets = (payload.assets ?? []).compactMap { raw -> AppUpdateAsset? in
            let dl = raw.browser_download_url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.name.isEmpty, isAllowedReleaseURL(dl) else { return nil }
            return AppUpdateAsset(name: raw.name, downloadURL: dl, size: raw.size ?? 0)
        }

        let trimmedBody: String? = payload.body.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            if trimmed.count > 2000 {
                return String(trimmed.prefix(2000)) + "\n…"
            }
            return trimmed
        }

        let trimmedName = payload.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let releaseName = (trimmedName?.isEmpty == false) ? trimmedName : nil

        return AppUpdateInfo(
            currentVersion: current,
            latestVersion: latest,
            hasUpdate: compareVersions(latest, current) == .orderedDescending,
            releaseURL: safeURL,
            releaseName: releaseName,
            releaseNotes: trimmedBody,
            publishedAt: payload.published_at,
            checkedAt: now,
            platform: platform,
            assets: Array(validAssets.prefix(12)),
            recommendedAsset: selectRecommendedAsset(from: validAssets, platform: platform)
        )
    }

    public static func checkForUpdates(
        currentVersion: String = AppMeta.version,
        timeout: TimeInterval = 6.0
    ) throws -> AppUpdateInfo {
        if ProcessInfo.processInfo.environment["SKILLDOCK_NO_UPDATE_CHECK"] == "1" {
            throw DockError("已通过环境变量 SKILLDOCK_NO_UPDATE_CHECK 禁用更新检查。")
        }
        guard let url = URL(string: AppMeta.latestReleaseAPIURL) else {
            throw DockError("更新检查地址无效。")
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("SkillDock/\(normalizeVersion(currentVersion))", forHTTPHeaderField: "User-Agent")

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            private var _result: (Data?, URLResponse?, Error?) = (nil, nil, nil)
            func set(_ data: Data?, _ response: URLResponse?, _ error: Error?) {
                lock.lock()
                _result = (data, response, error)
                lock.unlock()
            }
            func get() -> (Data?, URLResponse?, Error?) {
                lock.lock()
                defer { lock.unlock() }
                return _result
            }
        }

        let box = Box()
        let sem = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            box.set(data, response, error)
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + timeout + 1.5)

        let (data, response, error) = box.get()
        if let error {
            throw DockError("无法连接 GitHub 检查更新：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw DockError("检查更新超时，请检查网络连接或稍后再试。")
        }
        switch http.statusCode {
        case 200:
            guard let data else {
                throw DockError("GitHub 返回了空的响应内容。")
            }
            return try parseGitHubReleaseJSON(data, currentVersion: currentVersion)
        case 404:
            throw DockError("暂未找到已发布的线上版本。")
        case 403, 429:
            throw DockError("GitHub 接口请求频率受限，请稍后再试或直接前往 Releases 页面。")
        default:
            throw DockError("检查更新失败（HTTP \(http.statusCode)）。")
        }
    }
}
