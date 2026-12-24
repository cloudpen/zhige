import Foundation
import Darwin

/// 监听单个目录的内容变化（新建、删除、重命名、属性变更），
/// 合并短时间内的连续事件后回调，供卡片即时刷新。
final class DirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private let latency: TimeInterval
    private var pending = false
    var onEvent: (() -> Void)?

    init(path: String, latency: TimeInterval = 0.12) {
        self.latency = latency
        fd = open(path, O_RDONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .attrib],
            queue: .main
        )
        s.setEventHandler { [weak self] in
            guard let self = self, !self.pending else { return }
            self.pending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + self.latency) { [weak self] in
                guard let self = self, self.pending else { return }
                self.pending = false
                self.onEvent?()
            }
        }
        s.setCancelHandler { [weak self] in
            if let fd = self?.fd, fd >= 0 { close(fd) }
            self?.fd = -1
        }
        s.resume()
        source = s
    }

    deinit { stop() }

    func stop() {
        source?.cancel()
        source = nil
    }
}
