import AppKit

/// 一次撤销/重做执行后的结果：错误描述与卡片路径迁移
struct UndoResult {
    var errors: [String] = []
    var relocations: [(from: String, to: String)] = []
}

/// 一条可回滚的文件操作（仅本次运行有效，不落盘）
struct UndoEntry {
    let label: String
    let undo: () -> UndoResult
    let redo: () -> UndoResult
}

/// 文件操作撤销/重做栈：由 Store 在各操作成功后写入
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
