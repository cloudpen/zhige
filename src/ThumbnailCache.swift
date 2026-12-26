import AppKit
import QuickLookThumbnailing

/// 卡片缩略图缓存：为图片、视频、PDF 等文件生成 Quick Look 缩略图；
/// 文件夹与无缩略图的文件回退到系统图标。请求自动去重，回调统一在主线程。
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private var pending: [String: [(NSImage?) -> Void]] = [:]
    private var failed: Set<String> = []
    private let lock = NSLock()
    private let lockQueue = DispatchQueue(label: "com.zhige.thumbnails")

    private init() {
        cache.countLimit = 500
    }

    /// 按系统图标尺寸返回一份可安全修改大小的副本
    func icon(for url: URL, isDirectory: Bool, size: CGFloat) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage ?? NSImage()
        icon.size = NSSize(width: size, height: size)
        return icon
    }

    private func cacheKey(for url: URL, size: CGFloat) -> String {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        return "\(url.path)|\(Int(size))|\(Int(mtime))"
    }

    /// 读取（或异步生成）文件缩略图；若已有缓存则同步返回，否则返回 nil 并通过 completion 回调
    @discardableResult
    func request(for url: URL, size: CGFloat, completion: @escaping (NSImage?) -> Void) -> NSImage? {
        let key = cacheKey(for: url, size: size)
        if let cached = cache.object(forKey: key as NSString) { return cached }

        lock.lock()
        if failed.contains(key) {
            lock.unlock()
            return nil
        }
        if pending[key] != nil {
            pending[key]?.append(completion)
            lock.unlock()
            return nil
        }
        pending[key] = [completion]
        lock.unlock()

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url,
                                                  size: CGSize(width: size, height: size),
                                                  scale: scale,
                                                  representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let self else { return }
            var image: NSImage?
            if let cg = representation?.cgImage {
                // 按 CGImage 实际宽高比创建图像（像素尺寸 ÷ 请求缩放系数），避免被压成正方形后变形
                let pointSize = NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale)
                image = NSImage(cgImage: cg, size: pointSize)
            }
            DispatchQueue.main.async {
                self.lock.lock()
                let callbacks = self.pending.removeValue(forKey: key) ?? []
                if let image {
                    self.cache.setObject(image, forKey: key as NSString)
                } else {
                    self.failed.insert(key)
                }
                self.lock.unlock()
                for cb in callbacks { cb(image) }
            }
        }
        return nil
    }
}
