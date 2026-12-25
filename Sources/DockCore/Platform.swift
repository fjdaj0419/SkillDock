import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// The single place where SkillDock answers "what does this OS expect?".
// Business logic (scanning, changes, diagnostics) must never branch on the
// platform itself — it asks here instead, so Linux and Windows stay reachable
// without scattering `if macOS` checks through the codebase.
enum Platform {
    // MARK: - Config root

    /// Per-user application data directory, relative to `home`.
    ///
    /// macOS keeps the historical `Library/Application Support` location so
    /// existing installations keep their lockfiles, audit log and history.
    /// Linux follows XDG (`~/.config`), Windows uses the roaming app data
    /// folder. `SKILLDOCK_HOME` still overrides the home directory itself
    /// (see `Dock.fmDefaultHome`), which is how cross-platform tests isolate.
    static func configRoot(home: URL) -> URL {
        #if os(macOS)
        return home.appendingPathComponent("Library/Application Support/SkillDock")
        #elseif os(Windows)
        return home.appendingPathComponent("AppData/Roaming/SkillDock")
        #else
        return home.appendingPathComponent(".config/SkillDock")
        #endif
    }

    // MARK: - Executable lookup

    /// Directories searched in addition to `PATH`, most specific first.
    static func extraExecutableDirs(home: URL) -> [String] {
        #if os(macOS)
        return [home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        #elseif os(Windows)
        let localAppData = environment["LOCALAPPDATA"] ?? home.path + "/AppData/Local"
        let programFiles = environment["ProgramFiles"] ?? "C:/Program Files"
        return [home.path + "/.local/bin", localAppData + "/Programs", programFiles, programFiles + "/Git/bin"]
        #else
        return [home.path + "/.local/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        #endif
    }

    /// Separator between entries of the `PATH` environment variable.
    static var pathSeparator: String {
        #if os(Windows)
        return ";"
        #else
        return ":"
        #endif
    }

    /// True when `dir` looks like an absolute directory on this platform.
    /// Windows paths (`C:/...`, `\\server\share`) are not rooted at `/`.
    static func isAbsolute(_ dir: String) -> Bool {
        #if os(Windows)
        if dir.hasPrefix("/") { return true }
        if let first = dir.first, first.isLetter, dir.dropFirst().hasPrefix(":") { return true }
        return dir.hasPrefix("\\\\")
        #else
        return dir.hasPrefix("/")
        #endif
    }

    /// Candidate file names for an executable, since Windows needs an extension.
    static func executableNames(_ name: String) -> [String] {
        #if os(Windows)
        if name.contains(".") { return [name] }
        return [name + ".exe", name + ".cmd", name + ".bat", name]
        #else
        return [name]
        #endif
    }

    static func join(dir: String, name: String) -> String {
        #if os(Windows)
        return dir.hasSuffix("/") || dir.hasSuffix("\\") ? dir + name : dir + "/" + name
        #else
        return dir + "/" + name
        #endif
    }

    // MARK: - Shell

    /// Shell used to run verification commands, plus the flag that takes the
    /// command string.
    static var shell: (path: String, flag: String) {
        #if os(Windows)
        return (environment["ComSpec"] ?? "C:/Windows/System32/cmd.exe", "/c")
        #else
        return ("/bin/sh", "-c")
        #endif
    }

    // MARK: - Environment

    static var environment: [String: String] {
        ProcessInfo.processInfo.environment
    }

    // MARK: - Package install hints (OS-aware)

    static func installCommand(for command: String) -> String {
        let lower = command.lowercased()
        let pkgMap: [String: (mac: String, linux: String, win: String)] = [
            "python3": ("brew install python", "sudo apt install -y python3", "winget install Python.Python.3"),
            "node": ("brew install node", "sudo apt install -y nodejs npm", "winget install OpenJS.NodeJS.LTS"),
            "npm": ("brew install node", "sudo apt install -y nodejs npm", "winget install OpenJS.NodeJS.LTS"),
            "git": ("brew install git", "sudo apt install -y git", "winget install Git.Git"),
            "uv": ("brew install uv", "curl -LsSf https://astral.sh/uv/install.sh | sh", "winget install astral-sh.uv"),
            "jq": ("brew install jq", "sudo apt install -y jq", "winget install jqlang.jq"),
            "ffmpeg": ("brew install ffmpeg", "sudo apt install -y ffmpeg", "winget install Gyan.FFmpeg"),
            "go": ("brew install go", "sudo apt install -y golang", "winget install GoLang.Go"),
            "docker": ("brew install --cask docker", "sudo apt install -y docker.io", "winget install Docker.DockerDesktop"),
            "rg": ("brew install ripgrep", "sudo apt install -y ripgrep", "winget install BurntSushi.ripgrep.MSVC"),
            "gh": ("brew install gh", "sudo apt install -y gh", "winget install GitHub.cli")
        ]
        let hint = pkgMap[lower] ?? ("brew install \(command)", "sudo apt install -y \(command)", "winget install \(command)")
        #if os(macOS)
        return hint.mac
        #elseif os(Windows)
        return hint.win
        #else
        return hint.linux
        #endif
    }
}
