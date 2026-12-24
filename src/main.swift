import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.mainController?.window?.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: - Finder 服务与 URL Scheme / 打开方式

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
        NSApp.activate(ignoringOtherApps: true)
        mainController?.openPathsInCanvas(paths)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
