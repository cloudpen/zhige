import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainController: MainWindowController?
    /// 启动早期（窗口控制器尚未就绪）从 Finder 或 URL 收到的路径先缓存，待主窗口建好后再统一打开
    private var pendingPaths: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        startFinderRequestListener()
        // 启动时按「设置 → 通用」中的开关状态同步 Finder 右键扩展
        let finderEnabled = Store.shared.loadCollection().finderContextMenu
        DispatchQueue.global(qos: .utility).async {
            FinderSyncBridge.apply(enabled: finderEnabled)
        }
        mainController = MainWindowController()
        mainController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        let screen = NSScreen.screens.first(where: { $0.frame.origin.x >= 0 }) ?? NSScreen.main
        if let screen = screen, let win = mainController?.window {
            let f = screen.visibleFrame
            let w = min(win.frame.width, f.width - 40)
            let h = min(win.frame.height, f.height - 40)
            win.setFrame(NSRect(x: f.minX + (f.width - w) / 2, y: f.minY + (f.height - h) / 2, width: w, height: h), display: true)
        }
        flushPendingPaths()
        DispatchQueue.main.async { [weak self] in
            self?.flushPendingPaths()
            self?.mainController?.window?.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: - Finder 服务与 URL Scheme / 打开方式

    /// 接收 Finder 右键扩展发来的当前目录请求（沙盒扩展经容器文件与分布式通知传递）
    private var finderRequestURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/local.zhige.canvas.FinderSync/Data/Library/Application Support/BranchCanvas/finder-open-request.txt")
    }
    private var lastFinderRequestAt: Date?
    private var finderPollTimer: Timer?

    private func consumeFinderRequest() {
        guard FinderSyncBridge.isEnabled else { return }
        let url = finderRequestURL
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mtime = attrs[.modificationDate] as? Date,
              mtime > (lastFinderRequestAt ?? .distantPast),
              let path = try? String(contentsOf: url, encoding: .utf8), !path.isEmpty else { return }
        lastFinderRequestAt = mtime
        try? FileManager.default.removeItem(at: url)
        handleIncomingPaths([path])
    }

    private func startFinderRequestListener() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("local.zhige.canvas.finderOpenRequest"),
            object: nil, queue: .main) { [weak self] _ in
            // 通知可能早于扩展写入请求文件，稍延时消费；以事件驱动为主
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.consumeFinderRequest()
            }
        }
        consumeFinderRequest()
        // 低频兜底轮询，覆盖通知丢失或扩展未及时写入的情况
        finderPollTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.consumeFinderRequest()
        }
    }

    /// Finder 右键 → 服务 →「在枝格中展开」
    @objc func openInZhige(_ pboard: NSPasteboard, userData: String,
                           error: UnsafeMutablePointer<NSString>?) {
        var paths: [String] = []
        let filenamesType = NSPasteboard.PasteboardType(rawValue: "NSFilenamesPboardType")
        if let list = pboard.propertyList(forType: filenamesType) as? [String] {
            paths = list
        } else if let raw = pboard.string(forType: filenamesType) {
            paths = raw.components(separatedBy: "\n").filter { !$0.isEmpty }
        } else if let objects = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            paths = objects.filter { $0.isFileURL }.map { $0.path }
        }
        guard !paths.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            self?.handleIncomingPaths(paths)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        var paths: [String] = []
        for url in urls {
            if url.scheme?.lowercased() == "zhige" {
                if let query = url.query {
                    for part in query.components(separatedBy: "&") where part.hasPrefix("path=") {
                        if let decoded = String(part.dropFirst(5)).removingPercentEncoding {
                            paths.append(decoded)
                        }
                    }
                }
                if paths.isEmpty && !url.path.isEmpty { paths.append(url.path) }
            } else if url.isFileURL {
                paths.append(url.path)
            }
        }
        handleIncomingPaths(paths)
    }

    func application(_ application: NSApplication, openFile filename: String) -> Bool {
        handleIncomingPaths([filename])
        return true
    }

    private func handleIncomingPaths(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        guard let controller = mainController else {
            pendingPaths.append(contentsOf: paths)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        controller.openPathsInCanvas(paths)
    }

    private func flushPendingPaths() {
        guard !pendingPaths.isEmpty, mainController != nil else { return }
        let paths = pendingPaths
        pendingPaths.removeAll()
        handleIncomingPaths(paths)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
