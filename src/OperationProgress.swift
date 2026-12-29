import AppKit
import Foundation

/// 文件操作进度状态：由状态栏右侧显示
struct OperationProgressState: Equatable {
    let text: String
    /// 0…1 的确定进度；nil 表示不确定进度（单项操作）或操作已完成
    let fraction: Double?
}

/// 文件操作动词，统一状态栏进行中与完成提示的措辞
enum FileOpVerb {
    case copy, move, trash, compress, extract

    var runningPrefix: String {
        switch self {
        case .copy: return "正在复制".localized
        case .move: return "正在移动".localized
        case .trash: return "正在移到废纸篓".localized
        case .compress: return "正在压缩".localized
        case .extract: return "正在解压".localized
        }
    }

    var donePrefix: String {
        switch self {
        case .copy: return "已复制".localized
        case .move: return "已移动".localized
        case .trash: return "已移到废纸篓".localized
        case .compress: return "已压缩".localized
        case .extract: return "已解压".localized
        }
    }

    /// 进行中文本与进度：多项给出「第几项/共几项」与分段进度，单项只报项目名
    func runningText(index: Int, total: Int, name: String?) -> (String, Double?) {
        if total > 1 {
            return (L10n.fmt("%@ %@/%@ 项", runningPrefix, String(index), String(total)),
                    Double(max(0, index - 1)) / Double(total))
        }
        if let name, !name.isEmpty {
            return (L10n.fmt("%@“%@”…", runningPrefix, name), nil)
        }
        return (L10n.fmt("%@…", runningPrefix), nil)
    }

    /// 完成提示；没有任何成功项时返回 nil，由调用方用弹窗说明失败
    func finishedText(succeeded: Int, failed: Int, singleName: String?) -> String? {
        guard succeeded > 0 else { return nil }
        var text: String
        if succeeded == 1, failed == 0, let singleName, !singleName.isEmpty {
            text = L10n.fmt("%@“%@”", donePrefix, singleName)
        } else {
            text = L10n.fmt("%@ %@ 项", donePrefix, String(succeeded))
        }
        if failed > 0 {
            text += L10n.fmt("，%@ 项失败", String(failed))
        }
        return text
    }
}

/// 文件操作进度中心：文件操作在主线程同步执行，每次状态变化立即通知状态栏强制绘制，
/// 让复制、移动、压缩、解压、删除的进度在阻塞期间也能逐项刷新。
final class OperationProgressCenter {
    static let shared = OperationProgressCenter()
    static let didChange = Notification.Name("ZhigeOperationProgressDidChange")

    private(set) var state: OperationProgressState?
    private var dismissWork: DispatchWorkItem?

    private init() {}

    /// 开始新一批操作：取消上一次完成提示的自动消失
    func begin() {
        dismissWork?.cancel()
        dismissWork = nil
    }

    /// 正在处理第 index 项（从 1 起）
    func step(_ verb: FileOpVerb, index: Int, total: Int, name: String?) {
        guard total > 0 else { return }
        let (text, fraction) = verb.runningText(index: index, total: total, name: name)
        setState(OperationProgressState(text: text, fraction: fraction))
    }

    /// 显示完成提示并在片刻后自动隐去
    func finish(_ verb: FileOpVerb, succeeded: Int, failed: Int, singleName: String?,
                duration: TimeInterval = 2.4) {
        guard let message = verb.finishedText(succeeded: succeeded, failed: failed, singleName: singleName) else {
            cancel()
            return
        }
        finish(message: message, duration: duration)
    }

    func finish(message: String, duration: TimeInterval = 2.4) {
        setState(OperationProgressState(text: message, fraction: nil))
        let work = DispatchWorkItem { [weak self] in
            self?.dismissWork = nil
            self?.setState(nil)
        }
        dismissWork?.cancel()
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// 操作中断（失败/取消）：立即清空进度
    func cancel() {
        dismissWork?.cancel()
        dismissWork = nil
        setState(nil)
    }

    private func setState(_ newState: OperationProgressState?) {
        guard state != newState else { return }
        state = newState
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}

/// 文件夹占用空间缓存：后台枚举计算，短时间内缓存结果，避免主线程卡顿与频繁读盘
final class FolderSizeCache {
    enum Lookup {
        case ready(Int64?)
        case pending
    }

    static let shared = FolderSizeCache()
    /// 结果有效时长（秒）；过期后下次状态栏查询时重新计算
    private static let ttl: TimeInterval = 30
    /// 单次计算的时间与项目上限，超出则视为不可用，不在状态栏显示大小
    private static let computeBudget: TimeInterval = 1.2
    private static let maxEntries = 300_000

    private let lock = NSLock()
    private var cache: [String: (bytes: Int64?, stamp: Date)] = [:]
    private var pending: Set<String> = []

    private init() {}

    /// 查询文件夹占用空间；未缓存或已过期时在后台计算，完成后在主线程调用 onChange
    func lookup(for path: String, onChange: @escaping () -> Void) -> Lookup {
        let now = Date()
        lock.lock()
        if let entry = cache[path], now.timeIntervalSince(entry.stamp) < Self.ttl {
            lock.unlock()
            return .ready(entry.bytes)
        }
        if pending.contains(path) {
            lock.unlock()
            return .pending
        }
        pending.insert(path)
        lock.unlock()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let bytes = Self.compute(at: path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.lock.lock()
                self.cache[path] = (bytes, Date())
                self.pending.remove(path)
                self.lock.unlock()
                onChange()
            }
        }
        return .pending
    }

    /// 目录内容变化后清除缓存，下次查询重新计算
    func invalidate(_ path: String) {
        lock.lock()
        cache.removeValue(forKey: path)
        lock.unlock()
    }

    private static func compute(at path: String) -> Int64? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        let keySet = Set(keys)
        guard let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys,
            options: [], errorHandler: { _, _ in true }) else { return nil }
        var total: Int64 = 0
        var visited = 0
        let deadline = Date().addingTimeInterval(computeBudget)
        for case let fileURL as URL in enumerator {
            visited += 1
            if visited > maxEntries { return nil }
            if visited & 0xFF == 0 && Date() > deadline { return nil }
            guard let values = try? fileURL.resourceValues(forKeys: keySet),
                  values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }
}
