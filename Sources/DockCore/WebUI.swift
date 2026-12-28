import Foundation

/// Lightweight 127.0.0.1-only HTTP server that serves SkillDock's pure-Web `Interface/`
/// and exposes the exact same RPC bridge as the macOS desktop shell.
/// Enables full GUI experience on Windows, Linux, and macOS browsers with zero extra frameworks.
public final class SkillDockWebUI {
    private let interfaceDir: URL
    private let session: DockSession
    private let token: String

    public init(interfaceDir: URL, project: URL? = nil) {
        self.interfaceDir = interfaceDir
        self.session = DockSession(project: project)
        self.token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    public static func locateInterfaceDirectory(override: String? = nil) -> URL? {
        let files = FileManager.default
        var candidates: [URL] = []
        if let override, !override.isEmpty {
            candidates.append(URL(fileURLWithPath: override))
        }
        let exeURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let exeDir = exeURL.deletingLastPathComponent()
        candidates.append(exeDir.appendingPathComponent("Interface"))
        candidates.append(exeDir.deletingLastPathComponent().appendingPathComponent("Interface"))
        candidates.append(exeDir.deletingLastPathComponent().appendingPathComponent("Resources/Interface"))
        candidates.append(URL(fileURLWithPath: files.currentDirectoryPath).appendingPathComponent("Interface"))

        for dir in candidates {
            let index = dir.appendingPathComponent("index.html")
            if files.fileExists(atPath: index.path) {
                return dir.standardizedFileURL
            }
        }
        return nil
    }

    public func serve(preferredPort: UInt16 = 0, openBrowser: Bool = true) throws {
        guard let listener = Platform.openLoopbackListener(preferredPort: preferredPort) else {
            throw DockError("无法在 127.0.0.1 绑定本地界面端口（请尝试更换 --port 参数）。")
        }
        defer { Platform.closeSocket(listener.socket) }

        let url = "http://127.0.0.1:\(listener.port)/"
        print("SkillDock 桌面界面已启动：\(url)")
        print("仅监听本机 127.0.0.1，按 Ctrl+C 停止服务。")
        Platform.flushStdout()

        if openBrowser {
            Platform.openInBrowser(url)
        }

        while true {
            let client = Platform.acceptClient(on: listener.socket)
            if client == Platform.invalidSocket { continue }
            DispatchQueue.global(qos: .userInitiated).async {
                self.handleClient(client)
            }
        }
    }

    private func handleClient(_ sock: Platform.SocketHandle) {
        defer { Platform.closeSocket(sock) }
        guard let req = readHTTPRequest(sock) else { return }

        if req.method == "POST" && req.path == "/api/dock" {
            let supplied = req.headers["x-skilldock-token"] ?? ""
            guard supplied == token else {
                sendResponse(sock, status: "403 Forbidden", contentType: "application/json; charset=utf-8",
                             body: Data("{\"error\":\"令牌校验失败\"}".utf8))
                return
            }
            let jsonData = session.dispatchJSON(req.body)
            sendResponse(sock, status: "200 OK", contentType: "application/json; charset=utf-8", body: jsonData)
            return
        }

        if req.method == "GET" {
            let cleanPath = req.path == "/" ? "index.html" : String(req.path.dropFirst())
            guard !cleanPath.contains(".."), !cleanPath.contains("\\"), !cleanPath.hasPrefix("/") else {
                sendResponse(sock, status: "403 Forbidden", contentType: "text/plain; charset=utf-8", body: Data("Forbidden".utf8))
                return
            }
            let fileURL = interfaceDir.appendingPathComponent(cleanPath)
            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let data = try? Data(contentsOf: fileURL) else {
                sendResponse(sock, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8))
                return
            }
            if cleanPath == "index.html" {
                let html = String(decoding: data, as: UTF8.self)
                    .replacingOccurrences(
                        of: "default-src 'none'; img-src data:; style-src 'self' 'unsafe-inline'; script-src 'self'",
                        with: "default-src 'none'; img-src data:; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; connect-src 'self'"
                    )
                    .replacingOccurrences(
                        of: "<script src=\"boot.js\"></script>",
                        with: "<script>window.__SD_TOKEN__=\"\(token)\";</script>\n<script src=\"boot.js\"></script>"
                    )
                sendResponse(sock, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
                return
            }
            sendResponse(sock, status: "200 OK", contentType: mimeType(for: cleanPath), body: data)
            return
        }

        sendResponse(sock, status: "405 Method Not Allowed", contentType: "text/plain; charset=utf-8", body: Data("Method Not Allowed".utf8))
    }

    private struct HTTPRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private func readHTTPRequest(_ sock: Platform.SocketHandle) -> HTTPRequest? {
        var buffer = Data()
        let delimiter = Data("\r\n\r\n".utf8)
        var headerEnd: Range<Data.Index>?
        while headerEnd == nil && buffer.count < 64 * 1024 {
            guard let chunk = Platform.recvChunk(sock, maxBytes: 8192) else { break }
            buffer.append(chunk)
            headerEnd = buffer.range(of: delimiter)
        }
        guard let range = headerEnd else { return nil }
        let headerText = String(decoding: buffer[..<range.lowerBound], as: UTF8.self)
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.split(separator: "?").first.map(String.init) ?? "/"

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = val
            }
        }
        let contentLength = min(Int(headers["content-length"] ?? "0") ?? 0, 8 * 1024 * 1024)
        var body = Data(buffer[range.upperBound...])
        while body.count < contentLength {
            guard let chunk = Platform.recvChunk(sock, maxBytes: min(16384, contentLength - body.count)) else { break }
            body.append(chunk)
        }
        if body.count > contentLength {
            body = body.prefix(contentLength)
        }
        return HTTPRequest(method: method, path: path, headers: headers, body: body)
    }

    private func sendResponse(_ sock: Platform.SocketHandle, status: String, contentType: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\n" +
            "Content-Type: \(contentType)\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Cache-Control: no-store\r\n" +
            "X-Content-Type-Options: nosniff\r\n" +
            "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        Platform.sendAll(sock, data: payload)
    }

    private func mimeType(for path: String) -> String {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js": return "application/javascript; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        default: return "application/octet-stream"
        }
    }
}
