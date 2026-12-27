import AppKit

/// 「在 Finder 中打开」扩展（Zhige Finder.appex）的启停桥接
enum FinderSyncBridge {
    static let extensionID = "local.zhige.canvas.FinderSync"

    private static var appexPath: String {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/PlugIns/Zhige Finder.appex").path
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: appexPath)
    }

    /// 用户是否开启 Finder 右键入口（缺省开启）
    static var isEnabled: Bool {
        Store.shared.currentCollection?.finderContextMenu ?? true
    }

    /// 按偏好登记或停用扩展；停用时同时结束扩展进程，右键菜单即时消失
    static func apply(enabled: Bool) {
        guard isInstalled else { return }
        if enabled {
            _ = run(["-a", appexPath])
            _ = run(["-e", "use", "-i", extensionID])
        } else {
            _ = run(["-e", "ignore", "-i", extensionID])
            NSRunningApplication.runningApplications(withBundleIdentifier: extensionID)
                .forEach { $0.terminate() }
        }
    }

    @discardableResult
    static func run(_ args: [String]) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return ""
        }
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }
}
