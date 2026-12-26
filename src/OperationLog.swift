import AppKit

/// 文件操作类型（用于记录与筛选）
enum OperationKind: String, CaseIterable {
    case move = "移动"
    case copy = "复制"
    case createFolder = "新建文件夹"
    case createFile = "新建文件"
    case rename = "重命名"
    case trash = "移到废纸篓"
    case compress = "压缩"
    case extract = "解压缩"
}

/// 一条文件操作记录
struct OperationRecord: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let kind: String
    var summary: String
    let sources: [String]
    let destination: String?
    let succeeded: Bool

    var kindEnum: OperationKind { OperationKind(rawValue: kind) ?? .move }
}

/// 文件操作日志：仅在用户开启记录时，记录经本应用执行的文件变更
final class OperationLog {
    static let shared = OperationLog()
    static let didChangeNotification = Notification.Name("local.zhige.operationLogDidChange")

    private(set) var records: [OperationRecord] = []
    var enabled: Bool = false
    private let fileURL: URL
    private let maxRecords = 3000
    private let queue = DispatchQueue(label: "local.zhige.operationlog", qos: .utility)

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("BranchCanvas", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("operation_log.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              var list = try? JSONDecoder().decode([OperationRecord].self, from: data) else { return }
        // 旧版摘要仅含名称，按现有完整路径重新生成，使历史记录同样显示具体位置
        var changed = false
        for i in list.indices where !list[i].summary.contains("/") {
            let kind = OperationKind(rawValue: list[i].kind) ?? .move
            let sources = list[i].sources.map { URL(fileURLWithPath: $0) }
            let destination = list[i].destination.map { URL(fileURLWithPath: $0) }
            list[i].summary = defaultSummary(kind: kind, sources: sources, destination: destination)
            changed = true
        }
        records = list
        if changed { save() }
    }

    private func save() {
        let snapshot = Array(records.prefix(maxRecords))
        let url = fileURL
        queue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    func record(_ kind: OperationKind,
                sources: [URL],
                destination: URL? = nil,
                detail: String? = nil,
                succeeded: Bool = true) {
        guard enabled else { return }
        let summary = detail ?? defaultSummary(kind: kind, sources: sources, destination: destination)
        let item = OperationRecord(
            id: UUID(),
            timestamp: Date(),
            kind: kind.rawValue,
            summary: summary,
            sources: sources.map { $0.path },
            destination: destination?.path,
            succeeded: succeeded
        )
        records.insert(item, at: 0)
        if records.count > maxRecords { records = Array(records.prefix(maxRecords)) }
        save()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    func clear() {
        records.removeAll()
        save()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    private func defaultSummary(kind: OperationKind, sources: [URL], destination: URL?) -> String {
        let src = sources.map { $0.path }.joined(separator: "、")
        let dst = destination?.path ?? ""
        let firstName = sources.first?.lastPathComponent ?? ""
        let dstName = destination?.lastPathComponent ?? ""
        func arrow(to path: String) -> String { path.isEmpty ? "" : " → \(path)" }

        switch kind {
        case .move:
            return sources.count > 1
                ? L10n.fmt("移动 %@ 个项目：%@%@", String(sources.count), String(src), String(arrow(to: dst)))
                : L10n.fmt("移动“%@”：%@%@", String(firstName), String(src), String(arrow(to: dst)))
        case .copy:
            return sources.count > 1
                ? L10n.fmt("复制 %@ 个项目：%@%@", String(sources.count), String(src), String(arrow(to: dst)))
                : L10n.fmt("复制“%@”：%@%@", String(firstName), String(src), String(arrow(to: dst)))
        case .createFolder:
            return L10n.fmt("新建文件夹“%@”：%@", String(dstName), String(dst))
        case .createFile:
            return L10n.fmt("新建文件“%@”：%@", String(dstName), String(dst))
        case .rename:
            return L10n.fmt("重命名“%@”：%@%@", String(firstName), String(src), String(arrow(to: dst)))
        case .trash:
            return sources.count > 1
                ? L10n.fmt("将 %@ 个项目移到废纸篓：%@", String(sources.count), String(src))
                : L10n.fmt("移到废纸篓“%@”：%@", String(firstName), String(src))
        case .compress:
            return sources.count > 1
                ? L10n.fmt("压缩 %@ 个项目：%@%@", String(sources.count), String(src), String(arrow(to: dst)))
                : L10n.fmt("压缩“%@”：%@%@", String(firstName), String(src), String(arrow(to: dst)))
        case .extract:
            return L10n.fmt("解压缩“%@”：%@%@", String(firstName), String(src), String(arrow(to: dst)))
        }
    }
}
