import Foundation
import CryptoKit
import Darwin

public struct DockError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

let fm = FileManager.default

func hash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

extension URL {
    // Foundation may shorten /private/tmp to /tmp while listing the same directory
    // with its full path. Resolve the existing prefix even for a new destination.
    var real: URL {
        var cursor = absoluteURL
        var suffix = [String]()
        while cursor.path != "/" {
            if let raw = realpath(cursor.path, nil) {
                defer { free(raw) }
                cursor = URL(fileURLWithPath: String(cString: raw))
                break
            }
            suffix.append(cursor.lastPathComponent)
            cursor.deleteLastPathComponent()
        }
        return suffix.reversed().reduce(cursor) { $0.appendingPathComponent($1) }
    }

    public var entryURL: URL {
        deletingLastPathComponent().real.appendingPathComponent(lastPathComponent)
    }
    var symlink: String? { try? fm.destinationOfSymbolicLink(atPath: path) }
    var exists: Bool { fm.fileExists(atPath: path) || symlink != nil }
    var directory: Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
    var skillFile: URL { appendingPathComponent("SKILL.md") }
}

public struct Location: Codable {
    public let key: String
    public let title: String
    public let path: String
    public let agent: String
    public let project: Bool
    public var status = "已扫描"
    public var issue: String?
    public var url: URL { URL(fileURLWithPath: path) }
}

public struct Agent: Codable {
    public let key: String
    public let title: String
    public let executable: String?
    public let config: String?
    public let shortTitle: String
    public let userPath: String
    public let projectPath: String?
    public let builtin: Bool
    public let detected: Bool
    public let enabled: Bool
    public let supportsShared: Bool
    public let reservedFolders: [String]
    public let ignoreEntries: [String]
    public let color: String
    public let region: String

    public init(key: String, title: String, executable: String?, config: String?,
                shortTitle: String? = nil, userPath: String = "", projectPath: String? = nil,
                builtin: Bool = true, detected: Bool = true, enabled: Bool = true,
                supportsShared: Bool = false, reservedFolders: [String] = [],
                ignoreEntries: [String] = [], color: String = "#0044FF", region: String = "global") {
        self.key = key
        self.title = title
        self.executable = executable
        self.config = config
        self.shortTitle = shortTitle ?? title
        self.userPath = userPath
        self.projectPath = projectPath
        self.builtin = builtin
        self.detected = detected
        self.enabled = enabled
        self.supportsShared = supportsShared
        self.reservedFolders = reservedFolders
        self.ignoreEntries = ignoreEntries
        self.color = color
        self.region = region
    }
}

public struct Issue: Codable, Hashable {
    public let kind: String
    public let detail: String
    public let advice: String
    public let blocking: Bool

    init(_ kind: String, _ detail: String, _ advice: String, blocking: Bool = false) {
        self.kind = kind
        self.detail = detail
        self.advice = advice
        self.blocking = blocking
    }
}

public struct Entry: Codable {
    public let root: String
    public let path: String
    public let real: String
    public let link: String?
    public let folder: String
    public var name: String
    public var description = ""
    public var version = ""
    public var compatibility = ""
    public var digest = ""
    public var issues: [Issue] = []
    public var commands: [String] = []
    public var references: [String] = []
    public var url: URL { URL(fileURLWithPath: path) }
}

public struct AgentCheck: Codable {
    public let status: String
    public let evidence: [String]
    public var loading = "待验证"
    public var execution = "待验证"
}

public struct Skill: Codable {
    public let name: String
    public let entries: [Entry]
    public let sources: Int
    public let relation: String
    public let checks: [String: AgentCheck]
    public let issues: [Issue]
    public var shared: Bool { entries.count > 1 && sources == 1 }
}

public struct Inventory: Codable {
    public let home: String
    public let project: String?
    public let scanned: Date
    public let locations: [Location]
    public let agents: [Agent]
    public let catalog: [Agent]
    public let skills: [Skill]
    public var entries: [Entry] { skills.flatMap(\.entries) }
}

public struct Dock {
    public let home: URL
    public let project: URL?
    public let store: URL

    public init(home: URL = fmDefaultHome, project: URL? = nil) {
        self.home = home.real
        self.project = project?.real == home.real ? nil : project?.real
        self.store = home.real.appendingPathComponent("Library/Application Support/SkillDock")
    }

    public static var fmDefaultHome: URL {
        let env = ProcessInfo.processInfo.environment["SKILLDOCK_HOME"]
        if let env, env.hasPrefix("/") { return URL(fileURLWithPath: env) }
        return fm.homeDirectoryForCurrentUser
    }

    public var locations: [Location] {
        var roots: [Location] = []
        var usedPaths = Set<String>()
        func addPath(_ path: String, _ key: String, _ title: String, _ agent: String, project: Bool = false) {
            let normalized = URL(fileURLWithPath: path).entryURL.path
            guard usedPaths.insert(normalized).inserted else { return }
            roots.append(Location(key: key, title: title, path: normalized,
                                  agent: agent, project: project))
        }
        let active = activeAgents
        addPath(home.appendingPathComponent(".agents/skills").path, "shared", "共享目录", "codex")
        for agent in active {
            let title = agent.key == "codex" ? "Codex 本地目录" : agent.title
            addPath(agent.userPath, agent.key, title, agent.key)
        }
        if let project {
            addPath(project.appendingPathComponent(".agents/skills").path, "project-shared", "项目 · 共享目录", "codex", project: true)
            for agent in active {
                guard let rel = agent.projectPath, !rel.isEmpty else { continue }
                addPath(project.appendingPathComponent(rel).path, "project-\(agent.key)", "项目 · \(agent.title)", agent.key, project: true)
            }
        }
        return roots
    }

    func executable(_ name: String) -> String? {
        let extra = [home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        return (paths + extra).filter { $0.hasPrefix("/") }.map { $0 + "/" + name }.first {
            fm.isExecutableFile(atPath: $0) && !URL(fileURLWithPath: $0).directory
        }
    }

    var agents: [Agent] {
        activeAgents
    }
}
