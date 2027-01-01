import AppKit

/// 一次撤销/重做执行后的结果：错误描述与卡片路径迁移
struct UndoResult {
    var errors: [String] = []
    var relocations: [(from: String, to: String)] = []
}

/// 一条可回滚的操作（仅本次运行有效，不落盘）
struct UndoEntry {
    let label: String
    /// 绑定工作区的条目（如关闭卡片）在切换或关闭该工作区时清理；文件操作等全局条目为 nil
    let workspaceID: UUID?
    let undo: () -> UndoResult
    let redo: () -> UndoResult

    init(label: String, workspaceID: UUID? = nil,
         undo: @escaping () -> UndoResult, redo: @escaping () -> UndoResult) {
        self.label = label
        self.workspaceID = workspaceID
        self.undo = undo
        self.redo = redo
    }
}

/// 撤销历史中的一项：index 为在撤销栈中的位置（0 最早）
struct UndoHistoryItem {
    let index: Int
    let label: String
}

/// 统一撤销/重做栈：文件操作、选集移除与卡片关闭按时间顺序共用一条栈
final class UndoStack {
    static let shared = UndoStack()

    private var undoStack: [UndoEntry] = []
    private var redoStack: [UndoEntry] = []
    private let maxCount = 100
    var onChange: (() -> Void)?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoLabel: String? { undoStack.last?.label }
    var redoLabel: String? { redoStack.last?.label }

    /// 可撤销操作列表，最新在前
    var undoHistory: [UndoHistoryItem] {
        undoStack.enumerated().reversed().map { UndoHistoryItem(index: $0.offset, label: $0.element.label) }
    }

    func push(_ entry: UndoEntry) {
        undoStack.append(entry)
        if undoStack.count > maxCount { undoStack.removeFirst(undoStack.count - maxCount) }
        redoStack.removeAll()
        onChange?()
    }

    func popUndo() -> UndoEntry? {
        guard let entry = undoStack.popLast() else { return nil }
        redoStack.append(entry)
        onChange?()
        return entry
    }

    func popRedo() -> UndoEntry? {
        guard let entry = redoStack.popLast() else { return nil }
        undoStack.append(entry)
        onChange?()
        return entry
    }

    /// 一次退到指定位置（含该条及其后的全部操作），返回按执行顺序排列的条目（最新在前）
    func undo(downTo targetIndex: Int) -> [UndoEntry] {
        guard targetIndex >= 0, targetIndex < undoStack.count else { return [] }
        var entries: [UndoEntry] = []
        while undoStack.count > targetIndex {
            guard let entry = undoStack.popLast() else { break }
            redoStack.append(entry)
            entries.append(entry)
        }
        if !entries.isEmpty { onChange?() }
        return entries
    }

    /// 清理绑定到指定工作区的撤销/重做条目，避免把卡片恢复到其他工作区
    func removeEntries(boundTo workspaceID: UUID) {
        let beforeUndo = undoStack.count
        let beforeRedo = redoStack.count
        undoStack.removeAll { $0.workspaceID == workspaceID }
        redoStack.removeAll { $0.workspaceID == workspaceID }
        if undoStack.count != beforeUndo || redoStack.count != beforeRedo {
            onChange?()
        }
    }

    func clear() {
        guard !undoStack.isEmpty || !redoStack.isEmpty else { return }
        undoStack.removeAll()
        redoStack.removeAll()
        onChange?()
    }

    func discardRedo() {
        guard !redoStack.isEmpty else { return }
        redoStack.removeAll()
        onChange?()
    }
}
