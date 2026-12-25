import AppKit
import CryptoKit
import Foundation

/// 在独立缓存中展开压缩包内容，供画布卡片直接浏览。
///
/// 双击压缩包时不调用系统「归档实用工具」解压到原目录，也不改动压缩包本身；
/// 内容以隐藏缓存形式展开，卡片像普通目录一样可逐层打开子目录，缓存失效后自动重建。
final class ArchiveBrowser {
    static let supportedExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz", "7z", "rar", "cpio", "iso"
    ]

    /// .app 属于目录包，双击应启动应用，不能被当作目录展开或压缩包处理
    static func isApplicationBundle(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "app" else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func isArchive(_ url: URL) -> Bool {
        guard !isApplicationBundle(url) else { return false }
        return supportedExtensions.contains(url.pathExtension.lowercased())
    }

    private static let metaName = ".zhige-archive-meta"

    private static var cacheBase: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BranchCanvas/ArchiveCards", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// 返回压缩包内容目录；若缓存不存在或源文件已更新则原子重建。
    static func cachedRoot(for archiveURL: URL) -> (url: URL?, error: String?) {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: archiveURL.path),
              let size = attrs[.size] as? NSNumber,
              let mtime = attrs[.modificationDate] as? Date else {
            return (nil, "无法读取压缩包信息".localized)
        }
        let token = "\(archiveURL.path)|\(size.uint64Value)|\(Int(mtime.timeIntervalSince1970))"
        let digest = SHA256.hash(data: Data(token.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let slot = cacheBase.appendingPathComponent(digest, isDirectory: true)
        let marker = slot.appendingPathComponent(metaName)
        if let data = try? Data(contentsOf: marker),
           String(data: data, encoding: .utf8) == token,
           let root = contentRoot(in: slot) {
            return (root, nil)
        }

        let tmp = fm.temporaryDirectory
            .appendingPathComponent("zhige-archive-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            let result = extract(archiveURL, to: tmp)
            guard result.ok, contentRoot(in: tmp) != nil else {
                try? fm.removeItem(at: tmp)
                return (nil, result.message.isEmpty ? "无法展开压缩包".localized : result.message)
            }
            if fm.fileExists(atPath: slot.path) { try? fm.removeItem(at: slot) }
            try fm.moveItem(at: tmp, to: slot)
            try? token.write(to: marker, atomically: true, encoding: .utf8)
            return (contentRoot(in: slot), nil)
        } catch {
            try? fm.removeItem(at: tmp)
            return (nil, error.localizedDescription)
        }
    }

    /// 仅当路径位于本应用的压缩包缓存内时返回对应压缩包 URL
    static func archiveURL(forCachedPath path: String) -> URL? {
        var dir = URL(fileURLWithPath: path, isDirectory: true)
        let base = cacheBase.standardizedFileURL.path
        for _ in 0..<32 {
            let marker = dir.appendingPathComponent(metaName)
            if let token = try? String(contentsOf: marker, encoding: .utf8),
               let archivePath = token.split(separator: "|").first {
                return URL(fileURLWithPath: String(archivePath))
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path || !dir.path.hasPrefix(base) { break }
            dir = parent
        }
        return nil
    }

    /// 压缩包内若只有一个顶层目录，直接以该目录内容作为卡片内容
    private static func contentRoot(in dir: URL) -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return nil }
        let meaningful = items.filter { $0 != metaName && !$0.hasPrefix("._") && !$0.hasPrefix(".DS_Store") }
        if meaningful.count == 1 {
            let candidate = dir.appendingPathComponent(meaningful[0])
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                return candidate
            }
        }
        return dir
    }

    private static func extract(_ url: URL, to dest: URL) -> (ok: Bool, message: String) {
        let ext = url.pathExtension.lowercased()
        let tool: String
        let args: [String]
        if ext == "zip" {
            tool = "/usr/bin/ditto"
            args = ["-x", "-k", url.path, dest.path]
        } else {
            tool = "/usr/bin/bsdtar"
            args = ["-xf", url.path, "-C", dest.path]
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: tool)
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        let errPipe = Pipe()
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (proc.terminationStatus == 0, msg)
        } catch {
            return (false, error.localizedDescription)
        }
    }
}
