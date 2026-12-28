import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
import ucrt
#endif

// The single place where SkillDock answers "what does this OS expect?".
// Business logic (scanning, changes, diagnostics) must never branch on the
// platform itself — it asks here instead, so Linux and Windows stay reachable
// without scattering `if macOS` checks through the codebase.
public enum Platform {
    #if os(Windows)
    private static let winSockInit: Void = {
        var data = WSADATA()
        _ = WSAStartup(WORD(0x0202), &data)
    }()

    static func ensureWinSock() {
        _ = winSockInit
    }
    #endif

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

    static var privateDirAttributes: [FileAttributeKey: Any]? {
        #if os(Windows)
        return nil
        #else
        return [.posixPermissions: 0o700]
        #endif
    }

    static var privateFileAttributes: [FileAttributeKey: Any]? {
        #if os(Windows)
        return nil
        #else
        return [.posixPermissions: 0o600]
        #endif
    }

    // MARK: - Path resolution

    static func resolveRealPath(_ url: URL) -> URL {
        #if os(Windows)
        return url.resolvingSymlinksInPath().standardizedFileURL
        #else
        var cursor = url.absoluteURL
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
    public static func isAbsolute(_ dir: String) -> Bool {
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

    // MARK: - Shell & Process helpers

    /// Shell used to run verification commands, plus the flag that takes the
    /// command string.
    static var shell: (path: String, flag: String) {
        #if os(Windows)
        return (environment["ComSpec"] ?? "C:\\Windows\\System32\\cmd.exe", "/c")
        #else
        return ("/bin/sh", "-c")
        #endif
    }

    /// Force-kill a child process that ignored `process.terminate()`.
    static func terminateForcefully(_ process: Process) {
        guard process.isRunning else { return }
        #if os(Windows)
        process.terminate()
        #else
        kill(process.processIdentifier, SIGKILL)
        #endif
    }

    /// Drain a pipe handle into `sink` without hanging on Darwin grandchild FDs.
    static func drainHandle(_ handle: FileHandle, onChunk: ([UInt8], Int) -> Void) {
        #if os(Windows)
        while true {
            guard let chunk = try? handle.read(upToCount: 16 * 1024), !chunk.isEmpty else { break }
            let bytes = [UInt8](chunk)
            onChunk(bytes, bytes.count)
        }
        try? handle.close()
        #else
        let fd = handle.fileDescriptor
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0 {
                if errno == EINTR { continue }
                break
            }
            if count == 0 { break }
            onChunk(buffer, Int(count))
        }
        try? handle.close()
        #endif
    }

    // MARK: - File locking, locked append & atomic replacement

    static func withExclusiveFileLock<T>(
        at lockURL: URL,
        nonBlocking: Bool = true,
        openErrorMessage: String,
        busyMessage: String,
        _ body: () throws -> T
    ) throws -> T {
        #if os(Windows)
        let wide = Array(lockURL.path.utf16) + [0]
        var handle: HANDLE? = INVALID_HANDLE_VALUE
        let attempts = nonBlocking ? 1 : 50
        for attempt in 0..<attempts {
            handle = wide.withUnsafeBufferPointer {
                CreateFileW(
                    $0.baseAddress,
                    DWORD(GENERIC_READ) | DWORD(bitPattern: GENERIC_WRITE),
                    0, // Exclusive lock: disallow sharing while handle is open
                    nil,
                    DWORD(OPEN_ALWAYS),
                    DWORD(FILE_ATTRIBUTE_NORMAL),
                    nil
                )
            }
            if handle != INVALID_HANDLE_VALUE { break }
            let err = GetLastError()
            if err == DWORD(ERROR_SHARING_VIOLATION) {
                if attempt + 1 < attempts {
                    Sleep(10)
                    continue
                }
                throw DockError(busyMessage)
            }
            throw DockError(openErrorMessage)
        }
        guard let validHandle = handle, validHandle != INVALID_HANDLE_VALUE else {
            throw DockError(busyMessage)
        }
        defer { CloseHandle(validHandle) }
        return try body()
        #else
        let fd = open(lockURL.path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd != -1 else { throw DockError(openErrorMessage) }
        defer { close(fd) }
        let flags = nonBlocking ? (LOCK_EX | LOCK_NB) : LOCK_EX
        guard flock(fd, flags) == 0 else { throw DockError(busyMessage) }
        return try body()
        #endif
    }

    static func appendLockedLine(_ data: Data, to fileURL: URL) throws {
        #if os(Windows)
        let lockURL = fileURL.deletingLastPathComponent().appendingPathComponent(fileURL.lastPathComponent + ".lock")
        try withExclusiveFileLock(
            at: lockURL,
            nonBlocking: false,
            openErrorMessage: "无法打开审计日志锁文件",
            busyMessage: "审计日志正被占用"
        ) {
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        }
        #else
        let fd = open(fileURL.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
        guard fd != -1 else { return }
        defer { close(fd) }
        _ = flock(fd, LOCK_EX)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < raw.count {
                let n = write(fd, base.advanced(by: written), raw.count - written)
                if n <= 0 { break }
                written += n
            }
        }
        #endif
    }

    /// Replace or swap `from` and `to` on the same volume.
    static func atomicReplace(from: URL, to: URL, exclusive: Bool) throws {
        #if canImport(Darwin)
        let flags = UInt32(exclusive ? RENAME_EXCL : RENAME_SWAP)
        guard renamex_np(from.path, to.path, flags) == 0 else {
            throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
        }
        #elseif os(Windows)
        let files = FileManager.default
        if exclusive {
            guard !to.exists else { throw DockError("切换文件失败，目标已存在") }
            do {
                try files.moveItem(at: from, to: to)
            } catch {
                throw DockError("切换文件失败，\(error.localizedDescription)")
            }
        } else {
            let tmpSwap = to.deletingLastPathComponent().appendingPathComponent(".skilldock-swap-" + UUID().uuidString)
            do {
                try files.moveItem(at: to, to: tmpSwap)
            } catch {
                throw DockError("切换文件失败，\(error.localizedDescription)")
            }
            do {
                try files.moveItem(at: from, to: to)
            } catch {
                try? files.moveItem(at: tmpSwap, to: to)
                throw DockError("切换文件失败，\(error.localizedDescription)")
            }
            do {
                try files.moveItem(at: tmpSwap, to: from)
            } catch {
                try? files.moveItem(at: to, to: from)
                try? files.moveItem(at: tmpSwap, to: to)
                throw DockError("切换文件失败，\(error.localizedDescription)")
            }
        }
        #else
        if exclusive {
            guard !to.exists else { throw DockError("切换文件失败，目标已存在") }
            guard rename(from.path, to.path) == 0 else {
                throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
            }
        } else {
            let tmpSwap = to.deletingLastPathComponent().appendingPathComponent(".skilldock-swap-" + UUID().uuidString)
            guard rename(to.path, tmpSwap.path) == 0 else {
                throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
            }
            if rename(from.path, to.path) != 0 {
                _ = rename(tmpSwap.path, to.path)
                throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
            }
            if rename(tmpSwap.path, from.path) != 0 {
                _ = rename(to.path, from.path)
                _ = rename(tmpSwap.path, to.path)
                throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
            }
        }
        #endif
    }

    // MARK: - Networking primitives (TCP port check & non-blocking probe)

    static func isLocalTCPPortAvailable(_ port: Int) -> Bool {
        #if os(Windows)
        ensureWinSock()
        var hints = ADDRINFOA()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<ADDRINFOA>?
        guard getaddrinfo("127.0.0.1", String(port), &hints, &res) == 0, let first = res else {
            return false
        }
        defer { freeaddrinfo(res) }
        let sock = socket(first.pointee.ai_family, first.pointee.ai_socktype, first.pointee.ai_protocol)
        guard sock != INVALID_SOCKET else { return false }
        defer { closesocket(sock) }
        return bind(sock, first.pointee.ai_addr, Int32(first.pointee.ai_addrlen)) == 0
        #else
        var hints = addrinfo()
        hints.ai_family = AF_INET
        #if canImport(Glibc)
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
        hints.ai_socktype = SOCK_STREAM
        #endif
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo("127.0.0.1", String(port), &hints, &res) == 0, let first = res else {
            return false
        }
        defer { freeaddrinfo(res) }
        let sock = socket(first.pointee.ai_family, first.pointee.ai_socktype, first.pointee.ai_protocol)
        guard sock >= 0 else { return false }
        defer { close(sock) }
        return bind(sock, first.pointee.ai_addr, first.pointee.ai_addrlen) == 0
        #endif
    }

    static func tcpProbe(host: String, port: Int, timeout: Double) -> (reachable: Bool, detail: String) {
        #if os(Windows)
        ensureWinSock()
        var hints = ADDRINFOA()
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<ADDRINFOA>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else {
            return (false, "域名 \(host) 解析失败（请检查拼写、本机 DNS 或网络连接）")
        }
        defer { freeaddrinfo(res) }

        let sock = socket(first.pointee.ai_family, first.pointee.ai_socktype, first.pointee.ai_protocol)
        guard sock != INVALID_SOCKET else {
            return (false, "无法创建网络连接（可能受系统策略限制）")
        }
        defer { closesocket(sock) }

        var nonBlocking: UInt32 = 1
        _ = ioctlsocket(sock, Int32(bitPattern: 0x8004667e), &nonBlocking)
        let rc = connect(sock, first.pointee.ai_addr, Int32(first.pointee.ai_addrlen))
        if rc == 0 {
            return (true, "TCP \(host):\(port) 连通（服务正在监听且网络可达）")
        }
        let err = WSAGetLastError()
        if err != WSAEWOULDBLOCK && err != WSAEINPROGRESS {
            return (false, explainWindowsSocketError(err, host: host, port: port))
        }

        var pfd = WSAPOLLFD(fd: sock, events: Int16(POLLWRNORM), revents: 0)
        let ready = WSAPoll(&pfd, 1, Int32(timeout * 1000))
        if ready == 0 {
            let hasProxy = (environment["HTTP_PROXY"] ?? environment["HTTPS_PROXY"] ?? environment["http_proxy"] ?? environment["https_proxy"]) != nil
            let proxyNote = hasProxy ? "（检测到已配置代理环境变量，请确认代理是否正常放行）" : "（请检查防火墙、VPN 或代理设置）"
            return (false, "连接 \(host):\(port) 超时\(proxyNote)")
        }
        guard ready > 0 else {
            return (false, "连接 \(host):\(port) 探测中断")
        }
        var soError: Int32 = 0
        var len = Int32(MemoryLayout<Int32>.size)
        let ok = withUnsafeMutableBytes(of: &soError) { raw in
            getsockopt(sock, SOL_SOCKET, SO_ERROR, raw.baseAddress?.assumingMemoryBound(to: CChar.self), &len)
        }
        guard ok == 0 else {
            return (false, "无法获取 \(host):\(port) 连接状态")
        }
        if soError == 0 {
            return (true, "TCP \(host):\(port) 连通（服务正在监听且网络可达）")
        }
        return (false, explainWindowsSocketError(soError, host: host, port: port))
        #else
        var hints = addrinfo()
        #if canImport(Glibc)
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
        hints.ai_socktype = SOCK_STREAM
        #endif
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else {
            return (false, "域名 \(host) 解析失败（请检查拼写、本机 DNS 或网络连接）")
        }
        defer { freeaddrinfo(res) }

        let sock = socket(first.pointee.ai_family, first.pointee.ai_socktype, first.pointee.ai_protocol)
        guard sock >= 0 else {
            return (false, "无法创建网络连接（可能受系统沙箱策略限制）")
        }
        defer { close(sock) }

        let flags = fcntl(sock, F_GETFL, 0)
        _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)
        let rc = connect(sock, first.pointee.ai_addr, first.pointee.ai_addrlen)
        if rc == 0 {
            return (true, "TCP \(host):\(port) 连通（服务正在监听且网络可达）")
        }
        let err = errno
        if err != EINPROGRESS {
            return (false, explainUnixSocketError(err, host: host, port: port))
        }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let ready = poll(&pfd, 1, Int32(timeout * 1000))
        if ready == 0 {
            let hasProxy = (environment["HTTP_PROXY"] ?? environment["HTTPS_PROXY"] ?? environment["http_proxy"] ?? environment["https_proxy"]) != nil
            let proxyNote = hasProxy ? "（检测到已配置代理环境变量，请确认代理是否正常放行）" : "（请检查防火墙、VPN 或代理设置）"
            return (false, "连接 \(host):\(port) 超时\(proxyNote)")
        }
        guard ready > 0 else {
            return (false, "连接 \(host):\(port) 探测中断")
        }
        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else {
            return (false, "无法获取 \(host):\(port) 连接状态")
        }
        if soError == 0 {
            return (true, "TCP \(host):\(port) 连通（服务正在监听且网络可达）")
        }
        return (false, explainUnixSocketError(soError, host: host, port: port))
        #endif
    }

    #if os(Windows)
    private static func explainWindowsSocketError(_ code: Int32, host: String, port: Int) -> String {
        switch code {
        case WSAECONNREFUSED:
            let isLocal = ["localhost", "127.0.0.1", "::1"].contains(host.lowercased())
            return isLocal
                ? "本机端口 \(port) 拒绝连接：目标服务尚未启动，或实际监听在别的端口上"
                : "\(host):\(port) 拒绝连接：远端服务未启动或端口未开放"
        case WSAETIMEDOUT:
            return "连接 \(host):\(port) 超时：可能被防火墙、VPN 或代理拦截"
        case WSAEACCES:
            return "连接 \(host):\(port) 被系统防火墙或安全策略拒绝（权限不足）"
        case WSAENETUNREACH, WSAEHOSTUNREACH:
            return "网络不可达（\(host):\(port)）：请检查联网状态、VPN 或出网限制"
        default:
            return "连接 \(host):\(port) 失败（WSA error \(code)）"
        }
    }
    #else
    private static func explainUnixSocketError(_ code: Int32, host: String, port: Int) -> String {
        switch code {
        case ECONNREFUSED:
            let isLocal = ["localhost", "127.0.0.1", "::1"].contains(host.lowercased())
            return isLocal
                ? "本机端口 \(port) 拒绝连接：目标服务尚未启动，或实际监听在别的端口上"
                : "\(host):\(port) 拒绝连接：远端服务未启动或端口未开放"
        case ETIMEDOUT:
            return "连接 \(host):\(port) 超时：可能被防火墙、VPN 或代理拦截"
        case EPERM, EACCES:
            return "连接 \(host):\(port) 被本机沙箱或安全策略拒绝（权限不足）"
        case ENETUNREACH, EHOSTUNREACH:
            return "网络不可达（\(host):\(port)）：请检查联网状态、VPN 或沙箱出网限制"
        default:
            return "连接 \(host):\(port) 失败（\(String(cString: strerror(code)))）"
        }
    }
    #endif

    // MARK: - Loopback TCP Server Socket Helpers (for cross-platform Web UI)

    #if os(Windows)
    typealias SocketHandle = SOCKET
    static let invalidSocket: SocketHandle = INVALID_SOCKET
    #else
    typealias SocketHandle = Int32
    static let invalidSocket: SocketHandle = -1
    #endif

    static func openLoopbackListener(preferredPort: UInt16) -> (socket: SocketHandle, port: UInt16)? {
        #if os(Windows)
        ensureWinSock()
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock != INVALID_SOCKET else { return nil }
        var reuse: Int32 = 1
        _ = withUnsafeBytes(of: &reuse) { raw in
            setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, raw.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(MemoryLayout<Int32>.size))
        }
        var addr = sockaddr_in()
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        addr.sin_addr.S_un.S_addr = UInt32(0x7f000001).bigEndian // 127.0.0.1
        addr.sin_port = preferredPort.bigEndian
        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(sock, $0, Int32(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, listen(sock, 32) == 0 else {
            closesocket(sock)
            return nil
        }
        var bound = sockaddr_in()
        var boundLen = Int32(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(sock, $0, &boundLen)
            }
        }
        return (sock, UInt16(bigEndian: bound.sin_port))
        #else
        #if canImport(Glibc)
        let sock = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        guard sock >= 0 else { return nil }
        var reuse: Int32 = 1
        _ = setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = UInt32(0x7f000001).bigEndian
        addr.sin_port = preferredPort.bigEndian
        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, listen(sock, 32) == 0 else {
            close(sock)
            return nil
        }
        var bound = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(sock, $0, &boundLen)
            }
        }
        return (sock, UInt16(bigEndian: bound.sin_port))
        #endif
    }

    static func acceptClient(on serverSocket: SocketHandle) -> SocketHandle {
        #if os(Windows)
        return accept(serverSocket, nil, nil)
        #else
        return accept(serverSocket, nil, nil)
        #endif
    }

    static func closeSocket(_ sock: SocketHandle) {
        #if os(Windows)
        _ = closesocket(sock)
        #else
        _ = close(sock)
        #endif
    }

    static func recvChunk(_ sock: SocketHandle, maxBytes: Int) -> Data? {
        var buf = [UInt8](repeating: 0, count: maxBytes)
        #if os(Windows)
        let n = buf.withUnsafeMutableBytes { raw -> Int32 in
            recv(sock, raw.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(raw.count), 0)
        }
        #else
        let n = buf.withUnsafeMutableBytes { raw -> Int in
            recv(sock, raw.baseAddress, raw.count, 0)
        }
        #endif
        if n <= 0 { return nil }
        return Data(buf.prefix(Int(n)))
    }

    static func sendAll(_ sock: SocketHandle, data: Data) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                #if os(Windows)
                let ptr = base.advanced(by: sent).assumingMemoryBound(to: CChar.self)
                let n = Int(send(sock, ptr, Int32(raw.count - sent), 0))
                #else
                let n = send(sock, base.advanced(by: sent), raw.count - sent, 0)
                #endif
                if n <= 0 { break }
                sent += n
            }
        }
    }

    // MARK: - Desktop shell helpers (Browser / Explorer / Finder)

    public static func openInBrowser(_ urlString: String) {
        let p = Process()
        #if os(macOS)
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = [urlString]
        #elseif os(Windows)
        // Prefer Microsoft Edge / Chrome app window for a native desktop feel; fall back to default browser.
        let candidates = [
            "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
            "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
            "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe"
        ]
        if let browser = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            p.executableURL = URL(fileURLWithPath: browser)
            p.arguments = ["--app=\(urlString)"]
        } else {
            p.executableURL = URL(fileURLWithPath: shell.path)
            p.arguments = ["/c", "start", "", urlString]
        }
        #else
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["xdg-open", urlString]
        #endif
        try? p.run()
    }

    public static func openLocalPath(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        let p = Process()
        #if os(macOS)
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = [path]
        #elseif os(Windows)
        p.executableURL = URL(fileURLWithPath: shell.path)
        p.arguments = ["/c", "start", "", path]
        #else
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["xdg-open", path]
        #endif
        return (try? p.run()) != nil
    }

    public static func revealLocalPath(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        let p = Process()
        #if os(macOS)
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-R", path]
        #elseif os(Windows)
        p.executableURL = URL(fileURLWithPath: "C:\\Windows\\explorer.exe")
        p.arguments = ["/select,\(path.replacingOccurrences(of: "/", with: "\\"))"]
        #else
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["xdg-open", dir]
        #endif
        return (try? p.run()) != nil
    }

    public static func pickDirectory(prompt: String) -> String? {
        #if os(Windows)
        let psScript = """
        Add-Type -AssemblyName System.Windows.Forms
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = '\(prompt.replacingOccurrences(of: "'", with: "''"))'
        if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $d.SelectedPath }
        """
        let exe = URL(fileURLWithPath: "C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe")
        guard let res = ProcessRunner.run(executable: exe, arguments: ["-NoProfile", "-STA", "-Command", psScript], timeout: 120) else {
            return nil
        }
        let trimmed = res.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
        #else
        return nil
        #endif
    }

    // MARK: - Environment

    static func flushStdout() {
        fflush(stdout)
    }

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
