import AppKit
import WebKit
import DockCore

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private let bridge = Bridge()
    private var window: NSWindow!
    private var web: WKWebView!
    private var start: URL!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        configureMenu()
        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1240, height: 820)
        let size = NSSize(width: min(1210, available.width - 48), height: min(802, available.height - 44))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .fullSizeContentView, .closable, .resizable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "SkillDock"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 900, height: 580)
        window.center()
        window.setFrameAutosaveName("SkillDock.Main")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "dock")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.allowsLinkPreview = false
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let resource = Bundle.main.resourceURL!.appendingPathComponent("Interface")
        let folder = FileManager.default.fileExists(atPath: resource.path) ? resource :
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Interface")
        start = folder.appendingPathComponent("index.html").absoluteURL
        web.loadFileURL(start, allowingReadAccessTo: folder)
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
