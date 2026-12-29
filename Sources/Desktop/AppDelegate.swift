import AppKit
import WebKit
import DockCore

final class DropWebView: WKWebView {
    var onFileDrop: ((URL) -> Void)?
    var onDragState: ((Bool) -> Void)?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    private func extractURL(from sender: NSDraggingInfo) -> URL? {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true]) as? [URL],
              let first = urls.first else { return nil }
        return first
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard extractURL(from: sender) != nil else { return [] }
        onDragState?(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragState?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragState?(false)
        guard let url = extractURL(from: sender) else { return false }
        onFileDrop?(url)
        return true
    }
}

final class TitlebarDragView: NSView {
    weak var dropDelegate: NSDraggingDestination?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override var mouseDownCanMoveWindow: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount == 2 {
            let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
            if action == "Minimize" {
                window.performMiniaturize(nil)
            } else if action != "None" {
                window.performZoom(nil)
            }
            return
        }
        window.performDrag(with: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropDelegate?.draggingEntered?(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropDelegate?.draggingExited?(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropDelegate?.performDragOperation?(sender) ?? false
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private let bridge = Bridge()
    private var window: NSWindow!
    private var web: DropWebView!
    private var start: URL!
    private var lastActiveCheck: Date = .distantPast
    private var activeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        let initialTheme = bridge.currentTheme()
        bridge.onThemeChange = { [weak self] mode in
            DispatchQueue.main.async { self?.applyTheme(mode) }
        }
        applyTheme(initialTheme)

        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1240, height: 820)
        let size = NSSize(width: min(1210, available.width - 48), height: min(802, available.height - 44))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .fullSizeContentView, .closable, .resizable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "SkillDock"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovable = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 900, height: 580)
        window.center()
        window.setFrameAutosaveName("SkillDock.Main")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        if initialTheme == "dark" {
            let script = WKUserScript(
                source: "document.documentElement.dataset.theme='dark';",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
            config.userContentController.addUserScript(script)
        }
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "dock")
        web = DropWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.allowsLinkPreview = false
        applyTheme(initialTheme)
        web.onDragState = { [weak self] active in
            DispatchQueue.main.async {
                self?.web.callAsyncJavaScript("window.onFileDragState?.(active)",
                                              arguments: ["active": active],
                                              in: nil, in: .page, completionHandler: nil)
            }
        }
        web.onFileDrop = { [weak self] url in
            guard let self else { return }
            let targetURL = url.lastPathComponent.lowercased() == "skill.md"
                ? url.deletingLastPathComponent() : url
            let isDir = (try? targetURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            guard isDir else { return }
            self.bridge.registerDroppedImport(path: targetURL.path)
            DispatchQueue.main.async {
                self.web.callAsyncJavaScript("window.onFileDropped?.(path)",
                                             arguments: ["path": targetURL.path],
                                             in: nil, in: .page, completionHandler: nil)
            }
        }
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.autoresizingMask = [.width, .height]
        web.translatesAutoresizingMaskIntoConstraints = false
        let dragStrip = TitlebarDragView(frame: .zero)
        dragStrip.translatesAutoresizingMaskIntoConstraints = false
        dragStrip.dropDelegate = web
        container.addSubview(web)
        container.addSubview(dragStrip)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            web.topAnchor.constraint(equalTo: container.topAnchor),
            web.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            dragStrip.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            dragStrip.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            dragStrip.topAnchor.constraint(equalTo: container.topAnchor),
            dragStrip.heightAnchor.constraint(equalToConstant: 36)
        ])
        window.contentView = container
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let resource = Bundle.main.resourceURL!.appendingPathComponent("Interface")
        let folder = FileManager.default.fileExists(atPath: resource.path) ? resource :
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Interface")
        start = folder.appendingPathComponent("index.html").absoluteURL
        web.loadFileURL(start, allowingReadAccessTo: folder)

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            guard Date().timeIntervalSince(self.lastActiveCheck) > 4.0 else { return }
            self.lastActiveCheck = Date()
            self.bridge.checkExternalChanges { changed in
                guard changed else { return }
                DispatchQueue.main.async {
                    self.web.callAsyncJavaScript("window.onExternalChange?.()",
                                                 arguments: [:],
                                                 in: nil, in: .page, completionHandler: nil)
                }
            }
        }
    }

    private func applyTheme(_ mode: String) {
        switch mode {
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
            let bg = NSColor(srgbRed: 11.0 / 255.0, green: 20.0 / 255.0, blue: 41.0 / 255.0, alpha: 1.0)
            window?.backgroundColor = bg
            web?.underPageBackgroundColor = bg
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
            window?.backgroundColor = .white
            web?.underPageBackgroundColor = .white
        default:
            NSApp.appearance = nil
            window?.backgroundColor = .windowBackgroundColor
            web?.underPageBackgroundColor = .windowBackgroundColor
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let requested = navigationAction.request.url
        let local = requested?.isFileURL == true &&
            requested?.resolvingSymlinksInPath().path == start.resolvingSymlinksInPath().path
        decisionHandler(local ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func performCommand(_ item: NSMenuItem) {
        web.callAsyncJavaScript("window.menuCommand(action)", arguments: ["action": item.tag],
                                in: nil, in: .page, completionHandler: nil)
    }

    private func configureMenu() {
        let main = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let sub = NSMenu(title: name)
            main.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = sub
            return sub
        }
        let app = menu("SkillDock")
        app.addItem(withTitle: "关于 SkillDock", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let checkUpdateItem = app.addItem(withTitle: "检查更新…", action: #selector(performCommand(_:)), keyEquivalent: "")
        checkUpdateItem.tag = 5
        checkUpdateItem.target = self
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 SkillDock", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 SkillDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("文件")
        for (id, title, key) in [(1, "导入 Skill…", "i"), (2, "选择项目…", "o"), (3, "重新扫描", "r"), (4, "搜索", "k")] {
            let item = file.addItem(withTitle: title, action: #selector(performCommand(_:)), keyEquivalent: key)
            item.tag = id
            item.target = self
        }
        file.addItem(.separator())
        file.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = menu("编辑")
        for (title, action, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"),
                                     ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let windows = menu("窗口")
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = main
    }
}
