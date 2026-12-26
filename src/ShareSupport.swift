import AppKit

/// 打包并分享：多选文件先压缩为一个临时 zip，再交给系统分享菜单（AirDrop / 邮件 / 信息 / 微信等）；
/// 单选时直接分享原文件。临时归档保存在缓存目录，供分享服务读取。
enum ShareSupport {
    fileprivate static var activePicker: NSSharingServicePicker?
    fileprivate static let pickerDelegate = SharePickerDelegate()

    /// 临时打包分享的存放目录
    private static var exchangeDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("BranchCanvas/ShareExchange", isDirectory: true)
    }

    /// 从指定视图附近弹出分享面板
    static func share(urls: [URL], from view: NSView) {
        let items = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !items.isEmpty else { return }
        if items.count == 1 {
            present(items: items, from: view)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = makeArchive(urls: items)
            DispatchQueue.main.async {
                if let archive = result.archive {
                    present(items: [archive], from: view)
                } else {
                    let alert = NSAlert()
                    alert.messageText = "分享失败".localized
                    alert.informativeText = result.message.isEmpty ? "无法生成分享用的压缩包".localized : result.message
                    alert.addButton(withTitle: "确定".localized)
                    alert.runModal()
                }
            }
        }
    }

    private static func present(items: [URL], from view: NSView) {
        guard view.window != nil else { return }
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = pickerDelegate
        activePicker = picker
        let rect = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    // MARK: - 压缩

    private static func runDitto(_ arguments: [String], workingDirectory: URL? = nil) -> (Bool, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = arguments
        if let dir = workingDirectory { proc.currentDirectoryURL = dir }
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let message = (String(data: data, encoding: .utf8) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (proc.terminationStatus == 0, message)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    private static func uniqueURL(for preferred: URL, in directory: URL) -> URL {
        let fm = FileManager.default
        let candidate = directory.appendingPathComponent(preferred.lastPathComponent)
        if !fm.fileExists(atPath: candidate.path) { return candidate }
        let base = preferred.deletingPathExtension().lastPathComponent
        let ext = preferred.pathExtension
        for i in 2...999 {
            let name = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            let url = directory.appendingPathComponent(name)
            if !fm.fileExists(atPath: url.path) { return url }
        }
        return candidate
    }

    private static func makeArchive(urls: [URL]) -> (archive: URL?, message: String) {
        let fm = FileManager.default
        let uid = UUID().uuidString
        let work = fm.temporaryDirectory.appendingPathComponent("zhige-share-\(uid)", isDirectory: true)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            for url in urls {
                let dest = uniqueURL(for: url, in: work)
                let (ok, message) = runDitto([url.path, dest.path])
                if !ok {
                    throw NSError(domain: "ShareSupport", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: message])
                }
            }
            let exchange = exchangeDirectory.appendingPathComponent(uid, isDirectory: true)
            try fm.createDirectory(at: exchange, withIntermediateDirectories: true)
            let zipURL = exchange.appendingPathComponent("分享归档.zip".localized)
            let (ok, message) = runDitto(["-c", "-k", "--sequesterRsrc", ".", zipURL.path],
                                         workingDirectory: work)
            if !ok {
                throw NSError(domain: "ShareSupport", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: message])
            }
            try? fm.removeItem(at: work)
            cleanupStale(excluding: uid)
            return (zipURL, "")
        } catch {
            try? fm.removeItem(at: work)
            return (nil, error.localizedDescription)
        }
    }

    /// 清理缓存中 3 天前的临时分享归档，避免占用磁盘
    private static func cleanupStale(excluding uid: String) {
        let fm = FileManager.default
        let base = exchangeDirectory
        guard let dirs = try? fm.contentsOfDirectory(at: base,
                                                     includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-3 * 24 * 3600)
        for dir in dirs where dir.lastPathComponent != uid {
            let date = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date < cutoff {
                try? fm.removeItem(at: dir)
            }
        }
    }
}

private final class SharePickerDelegate: NSObject, NSSharingServicePickerDelegate {
    func sharingServicePickerDidClose(_ sharingServicePicker: NSSharingServicePicker) {
        ShareSupport.activePicker = nil
    }
}
