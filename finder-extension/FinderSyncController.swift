import AppKit
import FinderSync

/// Finder 右键菜单入口：在当前浏览目录打开枝格并展示对应卡片
/// 注意：扩展主体必须继承 FIFinderSync，FIFinderSyncController 只负责查询上下文。
@objc(FinderSyncController)
final class FinderSyncController: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    /// 扩展运行在沙盒中，经自身容器向主应用传递请求目录
    private func supportDirectory() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = support.appendingPathComponent("BranchCanvas", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForContainer || menuKind == .contextualMenuForItems
                || menuKind == .contextualMenuForSidebar || menuKind == .toolbarItemMenu else { return nil }
        let menu = NSMenu(title: "")
        let item = NSMenuItem(title: "在枝格中打开", action: #selector(openInZhige(_:)), keyEquivalent: "")
        item.target = self
        item.tag = Int(menuKind.rawValue)
        item.image = NSImage(systemSymbolName: "folder.badge.grid", accessibilityDescription: nil)
        menu.addItem(item)
        return menu
    }

    @objc private func openInZhige(_ sender: NSMenuItem) {
        let controller = FIFinderSyncController.default()
        let kind = FIMenuKind(rawValue: UInt(sender.tag))
        var dir = controller.targetedURL()
        // 仅当右键落在条目上时优先取所选文件夹；窗口空白处始终打开当前目录
        if kind == .contextualMenuForItems, let selected = controller.selectedItemURLs()?.first {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: selected.path, isDirectory: &isDir), isDir.boolValue {
                dir = selected
            }
        }
        guard let url = dir else { return }
        let path = url.path
        if let targetDir = supportDirectory() {
            try? path.write(to: targetDir.appendingPathComponent("finder-open-request.txt"),
                            atomically: true, encoding: .utf8)
        }
        DistributedNotificationCenter.default().post(
            name: Notification.Name("local.zhige.canvas.finderOpenRequest"),
            object: nil, userInfo: ["path": path])
        var comps = URLComponents(string: "zhige://open")!
        comps.queryItems = [URLQueryItem(name: "path", value: path)]
        if let openURL = comps.url { NSWorkspace.shared.open(openURL) }
    }
}

// App Extension 入口：由系统托管运行循环，等待 Finder 的 XPC 调用
@_silgen_name("NSExtensionMain")
private func ZhigeNSExtensionMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
_ = ZhigeNSExtensionMain(CommandLine.argc, CommandLine.unsafeArgv)
