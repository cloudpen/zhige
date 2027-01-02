import AppKit
import QuickLook
import QuickLookUI
import UniformTypeIdentifiers

// MARK: - 文件拖拽剪贴板公共载荷

extension NSPasteboardItem {
    /// 填充文件拖拽所需的完整类型集合：
    /// - fileURL：现代文件引用（Finder、本应用内部）
    /// - NSFilenamesPboardType：旧式文件名数组——Dock 废纸篓等系统投放点以此识别文件拖拽
    /// - string：纯路径（拖入终端窗口可直接得到路径）
    func fillFileDragPayload(url: URL) {
        setString(url.absoluteString, forType: .fileURL)
        setPropertyList([url.path], forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
        setString(url.path, forType: .string)
    }
}

protocol FileListViewDelegate: AnyObject {
    func fileListView(_ view: FileListView, didOpenFolder url: URL, from nodeID: UUID)
    func fileListView(_ view: FileListView, didOpenArchive url: URL, from nodeID: UUID)
    func fileListView(_ view: FileListView, didRequestRevealInCanvas url: URL, from nodeID: UUID)
    func fileListViewDidChange(_ view: FileListView)
    func fileListViewDidScroll(_ view: FileListView)
    func fileListView(_ view: FileListView, didSelect urls: [URL])
    func fileListView(_ view: FileListView, didRequestSort field: SortField)
    func fileListView(_ view: FileListView, didChangeFilter kind: FileFilterKind, ext: String?)
    func fileListView(_ view: FileListView, didResizeColumns sizeWidth: CGFloat?, dateWidth: CGFloat?)
    func fileListView(_ view: FileListView, didDropURLs urls: [URL], into directory: URL,
                      from sourceNodeID: UUID?, stagedIDs: [UUID], copy: Bool)
    func fileListView(_ view: FileListView, didStageURLs urls: [URL])
    func fileListViewAvailableCollections(_ view: FileListView) -> [(id: UUID, name: String)]
    func fileListView(_ view: FileListView, didRequestAddToCollection urls: [URL], collectionID: UUID?)
    func fileListView(_ view: FileListView, didRenamePaths changes: [(String, String)])
}

struct FilterAction {
    let kind: FileFilterKind
    let ext: String?
}

// MARK: - 三列边界（Size 与 Date Modified 可拖动，卡片放大时增量全给 Name）

enum FileListColumns {
    static var scale: CGFloat { AppFonts.base / AppFonts.reference }
    static func defaultSizeWidth() -> CGFloat { 72 * scale }
    static func defaultDateWidth() -> CGFloat { 132 * scale }
    static func minNameWidth() -> CGFloat { 110 * scale }
    static func minSizeWidth() -> CGFloat { 52 * scale }
    static func minDateWidth() -> CGFloat { 108 * scale }

    static func boundaries(for width: CGFloat, sizeWidth: CGFloat?, dateWidth: CGFloat?) -> (nameEnd: CGFloat, sizeEnd: CGFloat) {
        let maxDate = max(minDateWidth(), width - minNameWidth() - minSizeWidth())
        let dw = min(max(minDateWidth(), dateWidth ?? defaultDateWidth()), maxDate)
        let sizeEnd = width - dw
        let maxSize = max(minSizeWidth(), sizeEnd - minNameWidth())
        let sw = min(max(minSizeWidth(), sizeWidth ?? defaultSizeWidth()), maxSize)
        return (sizeEnd - sw, sizeEnd)
    }
}

// MARK: - 行视图（蓝色选中 / 悬停 / 细分隔线）

final class FileListRowView: NSTableRowView {
    var rowColors: ThemeColors?
    /// 该行已展开为子卡片时的分支色，与导线、子卡片边框同色
    var branchColor: NSColor?
    var rowIndex: Int = 0
    var isDarkTheme: Bool = false
    var isDropTarget: Bool = false {
        didSet { if oldValue != isDropTarget { needsDisplay = true } }
    }
    /// 从选集追溯来源时短暂高亮对应文件行
    var isSourceFlash: Bool = false {
        didSet { if oldValue != isSourceFlash { needsDisplay = true } }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard let c = rowColors else { return }
        if let bc = branchColor {
            // 已打开分支行被选中时，仅在同一色系内略微加深，保持整行高亮色一致
            let alpha = isDarkTheme ? min(0.45, c.branchRowAlpha + 0.12) : c.branchRowAlpha + 0.08
            bc.withAlphaComponent(alpha).setFill()
            bounds.fill()
            bc.withAlphaComponent(0.95).setFill()
            NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
        } else {
            c.rowSelected.setFill()
            bounds.fill()
        }
    }
    override func drawBackground(in dirtyRect: NSRect) {
        guard let c = rowColors else { return }
        c.card.setFill()
        bounds.fill()
        // 交替浅底色形成色带，无条目分隔线（贴近参考图）
        if rowIndex % 2 == 1 {
            c.rowStripe.setFill()
            bounds.fill()
        }
        // 已打开的目录整行以分支色高亮，与导线、子卡片边框同色
        if let bc = branchColor {
            let alpha = isDarkTheme ? min(0.36, c.branchRowAlpha + 0.06) : c.branchRowAlpha
            bc.withAlphaComponent(alpha).setFill()
            bounds.fill()
        }
        // 来源追溯：对应文件行短暂泛起一层淡色高亮
        if isSourceFlash {
            NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
            bounds.fill()
        }
        // 拖放指向此目录行时给出明确落点提示
        if isDropTarget {
            (branchColor ?? NSColor.controlAccentColor).withAlphaComponent(0.30).setFill()
            bounds.fill()
            (branchColor ?? NSColor.controlAccentColor).setStroke()
            let border = NSBezierPath(rect: bounds.insetBy(dx: 0.75, dy: 0.75))
            border.lineWidth = 1.5
            border.stroke()
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        drawBackground(in: dirtyRect)
        if isSelected { drawSelection(in: dirtyRect) }
    }
}

// MARK: - 行首复选框（选中条目时出现，勾选后移开焦点仍保留）

final class FileCheckboxView: NSView {
    var isChecked = false {
        didSet { if oldValue != isChecked { needsDisplay = true } }
    }
    var themeColors: ThemeColors? {
        didSet { needsDisplay = true }
    }
    var onToggle: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        onToggle?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let side: CGFloat = 14
        let box = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let path = NSBezierPath(roundedRect: box, xRadius: 3.5, yRadius: 3.5)
        if isChecked {
            NSColor.controlAccentColor.setFill()
            path.fill()
            let check = NSBezierPath()
            check.lineWidth = 1.8
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.move(to: NSPoint(x: box.minX + 3.1, y: box.minY + 7.0))
            check.line(to: NSPoint(x: box.minX + 5.8, y: box.minY + 4.3))
            check.line(to: NSPoint(x: box.minX + 10.9, y: box.minY + 9.8))
            NSColor.white.setStroke()
            check.stroke()
        } else {
            let stroke = themeColors?.secondary ?? NSColor.secondaryLabelColor
            stroke.withAlphaComponent(0.65).setStroke()
            path.lineWidth = 1.4
            path.stroke()
        }
    }
}

// MARK: - 单元格（单列三段式，与表头对齐）

final class FileListCellView: NSTableCellView {
    let iconView = NSImageView()
    let thumbnailView = NSImageView()
    let tagDot = NSView()
    let markDot = NSView()
    let nameLabel = NSTextField(labelWithString: "")
    let sizeLabel = NSTextField(labelWithString: "")
    let dateLabel = NSTextField(labelWithString: "")
    let checkboxView = FileCheckboxView()
    var onToggleCheckbox: (() -> Void)?
    /// 启用复选框功能时行首预留 22pt 放置复选框，避免出现/消失时整行文字跳动
    var checkboxGutter = false {
        didSet { if oldValue != checkboxGutter { needsLayout = true } }
    }
    var sizeWidth: CGFloat?
    var dateWidth: CGFloat?
    var thumbnailMode = false
    private var currentURL: URL?
    private static let thumbnailSide: CGFloat = 52

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.imageScaling = .scaleProportionallyDown
        thumbnailView.imageScaling = .scaleProportionallyUpOrDown
        thumbnailView.wantsLayer = true
        thumbnailView.layer?.cornerRadius = 6
        thumbnailView.layer?.masksToBounds = true
        thumbnailView.isHidden = true
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.isSelectable = false
        sizeLabel.isSelectable = false
        dateLabel.isSelectable = false
        sizeLabel.alignment = .right
        dateLabel.alignment = .left
        tagDot.wantsLayer = true
        tagDot.layer?.cornerRadius = 4
        tagDot.isHidden = true
        markDot.wantsLayer = true
        markDot.layer?.cornerRadius = 4
        markDot.isHidden = true
        checkboxView.isHidden = true
        checkboxView.onToggle = { [weak self] in self?.onToggleCheckbox?() }

        addSubview(checkboxView)
        addSubview(iconView)
        addSubview(thumbnailView)
        addSubview(tagDot)
        addSubview(markDot)
        addSubview(nameLabel)
        addSubview(sizeLabel)
        addSubview(dateLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        let inset: CGFloat = checkboxGutter ? 22 : 0
        checkboxView.frame = NSRect(x: 0, y: 0, width: 28, height: h)
        if thumbnailMode {
            let side = min(Self.thumbnailSide, max(28, h - 14))
            let ty = (h - side) / 2
            let thumbX = 10 + inset
            thumbnailView.frame = NSRect(x: thumbX, y: ty, width: side, height: side)
            markDot.frame = NSRect(x: thumbX + side - 9, y: ty + 2, width: 8, height: 8)
            let textX = thumbX + side + 11
            let textW = max(40, w - textX - 10)
            nameLabel.frame = NSRect(x: textX, y: h / 2 + 2, width: textW, height: 19)
            let sizeW = min(64, max(28, textW * 0.34))
            sizeLabel.frame = NSRect(x: textX, y: h / 2 - 18, width: sizeW, height: 16)
            sizeLabel.alignment = .left
            dateLabel.frame = NSRect(x: textX + sizeW + 8, y: h / 2 - 18,
                                     width: max(30, w - (textX + sizeW + 8) - 10), height: 16)
            iconView.frame = .zero
            tagDot.frame = .zero
        } else {
            let y = (h - 18) / 2
            let (nameEnd, sizeEnd) = FileListColumns.boundaries(for: w, sizeWidth: sizeWidth, dateWidth: dateWidth)
            iconView.frame = NSRect(x: 10 + inset, y: y, width: 18, height: 18)
            tagDot.frame = NSRect(x: 30 + inset, y: (h - 7) / 2, width: 7, height: 7)
            nameLabel.frame = NSRect(x: 41 + inset, y: y - 1, width: max(40, nameEnd - 47 - inset), height: 20)
            sizeLabel.frame = NSRect(x: nameEnd + 4, y: y - 1, width: max(30, sizeEnd - nameEnd - 8), height: 20)
            sizeLabel.alignment = .right
            dateLabel.frame = NSRect(x: sizeEnd + 6, y: y - 1, width: max(40, w - sizeEnd - 12), height: 20)
            thumbnailView.frame = .zero
            markDot.frame = .zero
        }
    }

    func apply(_ entry: FileEntry, colors: ThemeColors, selected: Bool,
               thumbnailMode: Bool = false, mark: String? = nil,
               checkboxGutter: Bool = false, showCheckbox: Bool = false, checked: Bool = false) {
        if self.thumbnailMode != thumbnailMode {
            self.thumbnailMode = thumbnailMode
            needsLayout = true
        }
        self.checkboxGutter = checkboxGutter
        checkboxView.themeColors = colors
        checkboxView.isChecked = checked
        checkboxView.isHidden = !showCheckbox
        currentURL = entry.url
        let markColor: NSColor? = mark == "todo" ? .systemOrange : (mark == "done" ? .systemGreen : nil)
        let nameFont = AppFonts.font(thumbnailMode ? 12.5 : 13.5, weight: .regular)
        let attributed = NSMutableAttributedString()
        if let markColor {
            attributed.append(NSAttributedString(string: mark == "done" ? "✓ " : "● ", attributes: [
                .font: nameFont, .foregroundColor: markColor
            ]))
        }
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingMiddle
        attributed.append(NSAttributedString(string: entry.name, attributes: [
            .font: nameFont, .foregroundColor: colors.primary, .paragraphStyle: para
        ]))
        nameLabel.attributedStringValue = attributed
        nameLabel.font = nameFont
        sizeLabel.stringValue = entry.isDirectory ? "--" : (entry.size.map { Formatters.byteCount($0) } ?? "--")
        sizeLabel.font = AppFonts.font(thumbnailMode ? 10.5 : 11.5)
        sizeLabel.textColor = colors.secondary
        dateLabel.stringValue = entry.modified.map { Formatters.absoluteDate($0) } ?? ""
        dateLabel.font = AppFonts.font(thumbnailMode ? 10.5 : 11.5)
        dateLabel.textColor = colors.secondary

        if thumbnailMode {
            iconView.isHidden = true
            tagDot.isHidden = true
            thumbnailView.isHidden = false
            thumbnailView.layer?.backgroundColor = colors.rowHover.cgColor
            if entry.isDirectory {
                thumbnailView.image = ThumbnailCache.shared.icon(for: entry.url, isDirectory: true, size: 50)
            } else {
                let cached = ThumbnailCache.shared.request(for: entry.url, size: 56) { [weak self] image in
                    guard let self, let image, self.thumbnailMode,
                          self.currentURL?.path == entry.url.path else { return }
                    self.thumbnailView.image = image
                }
                thumbnailView.image = cached
                    ?? ThumbnailCache.shared.icon(for: entry.url, isDirectory: false, size: 50)
            }
            if let markColor {
                markDot.isHidden = false
                markDot.layer?.backgroundColor = markColor.cgColor
            } else {
                markDot.isHidden = true
            }
        } else {
            iconView.isHidden = false
            iconView.image = IconCache.shared.icon(for: entry.url, isDirectory: entry.isDirectory)
            thumbnailView.isHidden = true
            markDot.isHidden = true
            if FinderColors.enabled, let tagColor = FinderColors.primaryColor(for: entry.url) {
                tagDot.isHidden = false
                tagDot.layer?.backgroundColor = tagColor.cgColor
            } else {
                tagDot.isHidden = true
            }
        }
    }
}

/// 就地重命名输入框：回车提交、Esc 取消，与 Finder 行内重命名一致
final class InlineRenameField: NSTextField {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 { // Return
            onCommit?()
            return
        }
        if event.keyCode == 53 { // Esc
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }
}

final class IconCache {
    static let shared = IconCache()
    private let cache = NSCache<NSString, NSImage>()
    func icon(for url: URL, isDirectory: Bool) -> NSImage {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 18, height: 18)
        cache.setObject(image, forKey: key)
        return image
    }
}

// MARK: - 表头（Name | Size | Date Modified ∨）

final class FileListHeaderView: NSView {
    var colors: ThemeColors
    var accent: NSColor
    var sortField: SortField = .date
    var ascending: Bool = false
    var sizeWidth: CGFloat?
    var dateWidth: CGFloat?
    /// 行首预留复选框位置时同步右移列头文字
    var checkboxGutter: Bool = false
    var onSort: ((SortField) -> Void)?
    var onColumnResize: ((CGFloat?, CGFloat?) -> Void)?
    var onColumnResizeEnd: (() -> Void)?

    private var dragging: Int?
    private var dragStartX: CGFloat = 0
    private var dragOrigSize: CGFloat = 0
    private var dragOrigDate: CGFloat = 0
    private var hovered: Int?

    init(colors: ThemeColors, accent: NSColor) {
        self.colors = colors
        self.accent = accent
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    private func dividerHit(_ x: CGFloat) -> Int? {
        let (nameEnd, sizeEnd) = FileListColumns.boundaries(for: bounds.width, sizeWidth: sizeWidth, dateWidth: dateWidth)
        if abs(x - nameEnd) <= 5 { return 0 }
        if abs(x - sizeEnd) <= 5 { return 1 }
        return nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow], owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let hit = dividerHit(x)
        if hit != hovered {
            hovered = hit
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hovered != nil {
            hovered = nil
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        let (nameEnd, sizeEnd) = FileListColumns.boundaries(for: bounds.width, sizeWidth: sizeWidth, dateWidth: dateWidth)
        for x in [nameEnd, sizeEnd] {
            addCursorRect(NSRect(x: x - 5, y: 0, width: 10, height: bounds.height), cursor: .resizeLeftRight)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        if let hit = dividerHit(x) {
            dragging = hit
            dragStartX = event.locationInWindow.x
            let (nameEnd, sizeEnd) = FileListColumns.boundaries(for: bounds.width, sizeWidth: sizeWidth, dateWidth: dateWidth)
            dragOrigSize = sizeEnd - nameEnd
            dragOrigDate = bounds.width - sizeEnd
            needsDisplay = true
            return
        }
        let (nameEnd, sizeEnd) = FileListColumns.boundaries(for: bounds.width, sizeWidth: sizeWidth, dateWidth: dateWidth)
        if x < nameEnd { onSort?(.name) }
        else if x < sizeEnd { onSort?(.size) }
        else { onSort?(.date) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let hit = dragging else { return }
        let delta = event.locationInWindow.x - dragStartX
        if hit == 0 {
            onColumnResize?(max(FileListColumns.minSizeWidth(), dragOrigSize - delta), dragOrigDate)
        } else {
            onColumnResize?(dragOrigSize, max(FileListColumns.minDateWidth(), dragOrigDate - delta))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragging != nil { onColumnResizeEnd?() }
        dragging = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        colors.cardHeader.setFill()
        bounds.fill()
        // 保持主题分隔线原有透明度，略提亮为柔和灰线，避免覆盖成深黑线
        let lineAlpha = min(1.0, colors.separator.alphaComponent * 1.8)
        colors.separator.withAlphaComponent(lineAlpha).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()

        let base: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(11.5, weight: .regular),
            .foregroundColor: colors.secondary
        ]
        let (nameEnd, sizeEnd) = FileListColumns.boundaries(for: bounds.width, sizeWidth: sizeWidth, dateWidth: dateWidth)

        let nameX: CGFloat = checkboxGutter ? 59 : 37
        ("Name" as NSString).draw(in: NSRect(x: nameX, y: 8, width: max(20, nameEnd - nameX - 6), height: 18), withAttributes: base)
        let sizeTitle = "Size" as NSString
        let sizeTitleWidth = sizeTitle.size(withAttributes: base).width
        sizeTitle.draw(in: NSRect(x: sizeEnd - 4 - sizeTitleWidth, y: 8, width: sizeTitleWidth + 2, height: 18), withAttributes: base)

        let arrow = sortField == .date ? (ascending ? " ∧" : " ∨") : ""
        ("Date Modified" + arrow as NSString).draw(
            in: NSRect(x: sizeEnd + 6, y: 8, width: max(40, bounds.width - sizeEnd - 12), height: 18), withAttributes: base
        )
        for (idx, x) in [nameEnd, sizeEnd].enumerated() {
            let active = dragging == idx || (dragging == nil && hovered == idx)
            (active ? accent.withAlphaComponent(0.9) : colors.separator).setFill()
            NSRect(x: x, y: 6, width: active ? 2 : 1, height: 20).fill()
        }
    }
}

// MARK: - 支持空格快速查看的表格

final class FileListTableView: NSTableView {
    var onQuickLook: (() -> Void)?
    var onRevealInCanvas: (() -> Void)?
    var onCopy: (() -> Void)?
    var onPaste: (() -> Void)?
    var onRename: (() -> Void)?
    var onDragEnd: (() -> Void)?
    /// 拖入 Dock 废纸篓等删除型投放点：系统回传 .delete 后，由拖拽源自行把文件移入废纸篓
    var onDragTrash: (([URL]) -> Void)?
    /// 普通点击行后回调（行号，-1 表示空白处），供复选框多选模型同步聚焦行
    var onMouseDownRow: ((Int, NSEvent.ModifierFlags) -> Void)?
    var onRightMouseDownRow: ((Int) -> Void)?
    var onResignFirstResponder: (() -> Void)?
    /// 方向键上下移动聚焦行；返回 true 表示已处理（复选框模式）
    var onMoveFocus: ((Int) -> Bool)?
    private(set) var isTrackingMouseDown = false
    var dragHoverHandler: ((Bool) -> Void)?
    var resolveDropRow: ((NSPoint) -> Int)?
    var validateDropHandler: ((NSDraggingInfo, Int) -> NSDragOperation)?
    var acceptDropHandler: ((NSDraggingInfo, Int) -> Bool)?
    private(set) var contextRow: Int = -1
    var hidesBlankAreaMenu = false
    var onDragActiveChanged: ((Bool) -> Void)?
    private var dragStartWindow: NSPoint?
    private var dragOriginRow: Int = -1
    private var dragInitialSelection: IndexSet = []
    private var customDragStarted = false
    /// 当前拖拽会话携带的文件 URL（会话结束时据此处理 .delete 投放）
    private var activeDragURLs: [URL] = []

    override func mouseDown(with event: NSEvent) {
        // 拖拽起点必须在 super.mouseDown 之前记录：
        // super.mouseDown 内部的事件跟踪循环会阻塞到 mouseUp 才返回，期间到达的
        // mouseDragged 依赖此处预置的起点才能启动拖拽会话；事后补记为时已晚。
        dragStartWindow = event.locationInWindow
        dragOriginRow = row(at: convert(event.locationInWindow, from: nil))
        dragInitialSelection = selectedRowIndexes
        customDragStarted = false
        activeDragURLs = []
        let originRow = dragOriginRow
        isTrackingMouseDown = true
        super.mouseDown(with: event)
        isTrackingMouseDown = false
        onMouseDownRow?(originRow, event.modifierFlags)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartWindow, !customDragStarted else { return }
        let cur = event.locationInWindow
        guard abs(cur.x - start.x) > 2.5 || abs(cur.y - start.y) > 2.5 else { return }
        customDragStarted = true
        let rows = dragInitialSelection.contains(dragOriginRow)
            ? dragInitialSelection : IndexSet(integer: dragOriginRow)
        guard !rows.isEmpty else { return }
        let provider = dataSource as? FileListView
        let items = rows.compactMap { provider?.draggingItem(forRow: $0) }
        guard !items.isEmpty else { return }
        activeDragURLs = rows.compactMap { row in
            guard let provider, row >= 0, row < provider.entries.count else { return nil }
            return provider.entries[row].url
        }
        onDragActiveChanged?(true)
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        dragStartWindow = nil
        dragOriginRow = -1
        dragInitialSelection = []
        customDragStarted = false
        super.mouseUp(with: event)
    }

    override func draggingSession(_ session: NSDraggingSession,
                                  sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // .delete：允许拖入 Dock 废纸篓等删除型投放点
        [.move, .copy, .delete]
    }

    override func draggingSession(_ session: NSDraggingSession,
                                  endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let dragged = activeDragURLs
        activeDragURLs = []
        customDragStarted = false
        dragHoverHandler?(false)
        onDragEnd?()
        if operation.contains(.delete), !dragged.isEmpty {
            // Dock 废纸篓只回传删除意图，落盘由拖拽源完成（与 Finder 同构）
            onDragTrash?(dragged)
        }
        onDragActiveChanged?(false)
    }

    override var acceptsFirstResponder: Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        contextRow = row(at: p)
        onRightMouseDownRow?(contextRow)
        super.rightMouseDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onResignFirstResponder?() }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 125 || event.keyCode == 126, event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            if onMoveFocus?(event.keyCode == 125 ? 1 : -1) == true { return }
        }
        if event.keyCode == 36, event.modifierFlags.contains(.option), onRevealInCanvas != nil {
            onRevealInCanvas?()
            return
        }
        if event.keyCode == 49 { // 空格键
            onQuickLook?()
            return
        }
        if event.keyCode == 36 || event.keyCode == 120 { // Return / F2：行内重命名
            if selectedRow >= 0 { onRename?() }
            return
        }
        if event.modifierFlags.contains(.command) {
            if event.keyCode == 8 { // ⌘C
                onCopy?()
                return
            }
            if event.keyCode == 9 { // ⌘V
                onPaste?()
                return
            }
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        if hidesBlankAreaMenu && contextRow < 0 { return nil }
        return menu
    }

    private func dropRow(for info: NSDraggingInfo) -> Int {
        let p = convert(info.draggingLocation, from: nil)
        return resolveDropRow?(p) ?? row(at: p)
    }

    private func handleValidate(_ info: NSDraggingInfo) -> NSDragOperation {
        let op = validateDropHandler?(info, dropRow(for: info)) ?? []
        dragHoverHandler?(op != [])
        return op
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        _ = super.draggingEntered(sender)
        return handleValidate(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        _ = super.draggingUpdated(sender)
        return handleValidate(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        super.draggingExited(sender)
        onDragEnd?()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let row = dropRow(for: sender)
        let ok = acceptDropHandler?(sender, row) ?? false
        _ = super.performDragOperation(sender)
        onDragEnd?()
        dragHoverHandler?(false)
        return ok
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        super.concludeDragOperation(sender)
        onDragEnd?()
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel) {
        panel.dataSource = QuickLookCenter.shared
        panel.delegate = QuickLookCenter.shared
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel) {}
}

// MARK: - 文件列表

final class FileListView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
    let nodeID: UUID
    weak var delegate: FileListViewDelegate?
    var zoomScale: CGFloat = 1
    var onDragHover: ((Bool) -> Void)?
    var directoryURL: URL
    var colors: ThemeColors
    var sortField: SortField = .date
    var sortAscending: Bool = false
    var filterKind: FileFilterKind = .all
    var filterExtension: String? = nil
    var sizeWidth: CGFloat? = nil
    var dateWidth: CGFloat? = nil
    var nameQuery: String = ""
    /// 缩略图视图：以更高的行高展示图片 / 视频封面 / PDF 首页
    var thumbnailMode: Bool = false {
        didSet {
            guard oldValue != thumbnailMode else { return }
            applyThumbnailMode()
        }
    }
    /// 只读卡片（压缩包缓存）拒绝拖入
    var rejectsDrops: Bool = false
    /// 文件轻量标记（绝对路径 → "todo" / "done"）
    var fileMarks: [String: String] = [:] {
        didSet { if oldValue != fileMarks { tableView.reloadData() } }
    }
    var onSetFileMarks: (([URL], String?) -> Void)?
    /// 拖拽悬停时实时回调落点预览（urls、目标目录、是否复制、风险、是否来自待放置）
    var onDropPreview: (([URL], URL, Bool, DropRisk, Bool) -> Void)?
    var onDropPreviewEnd: (() -> Void)?
    var onDragActiveChanged: ((Bool) -> Void)? {
        didSet { tableView.onDragActiveChanged = onDragActiveChanged }
    }
    /// 已打开子卡片的目录路径 → 分支色（用于行高亮与导线取色一致）
    var openBranchColors: [String: NSColor] = [:] {
        didSet { tableView.reloadData() }
    }
    /// 打开/关闭动画期间短暂抑制双击，避免连锁误开相邻目录
    var suppressDoubleClickUntil: Date = .distantPast
    var onFilterStateChanged: (() -> Void)?
    var compact: Bool = false {
        didSet { isHidden = compact }
    }

    /// 文件列表复选框多选：选中条目时行首出现复选框，勾选后移开焦点仍保留
    var checkboxSelectionEnabled: Bool = true {
        didSet {
            guard oldValue != checkboxSelectionEnabled else { return }
            if checkboxSelectionEnabled {
                // 从原生多选切入复选框模式：当前多选行转为复选，单选行作为聚焦行
                let sel = tableView.selectedRowIndexes
                checkedPaths.removeAll()
                focusedPath = nil
                if sel.count == 1, let r = sel.first, r < entries.count {
                    focusedPath = entries[r].url.path
                } else {
                    for r in sel where r < entries.count { checkedPaths.insert(entries[r].url.path) }
                }
            } else {
                // 退出复选框模式时保留当前已选中的行（表格选区已是“聚焦行 + 已复选行”的并集）
                checkedPaths.removeAll()
                focusedPath = nil
            }
            headerBar.checkboxGutter = checkboxSelectionEnabled
            headerBar.needsDisplay = true
            tableView.reloadData()
            refreshCheckboxState()
            tableView.needsDisplay = true
        }
    }
    /// 已勾选的条目路径
    private var checkedPaths: Set<String> = []
    /// 当前聚焦（最后一次点击/键盘选中）的条目路径
    private var focusedPath: String?
    private var syncingSelection = false

    private func isCheckboxActiveEntry(_ entry: FileEntry) -> Bool {
        checkedPaths.contains(entry.url.path) || focusedPath == entry.url.path
    }

    private var flashPath: String?
    private var flashTimer: Timer?

    /// 从选集追溯来源时短暂高亮对应文件行，随后自动淡出
    func flashHighlight(for url: URL) {
        flashPath = url.path
        flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.flashPath = nil
            self.tableView.reloadData()
        }
        tableView.reloadData()
    }

    private(set) var allEntries: [FileEntry] = []
    private(set) var entries: [FileEntry] = []
    /// 搜索结果卡片使用外部条目集合，不监听目录、不改写磁盘
    private(set) var externalEntries: [FileEntry]?
    let isExternalMode: Bool
    let headerBar: FileListHeaderView
    let nameFilterField = NSSearchField()
    private var nameFilterHeight: NSLayoutConstraint?
    private var headerHeight: NSLayoutConstraint?
    let scrollView = NSScrollView()
    let tableView = FileListTableView()
    private let mainColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "main"))
    private var watcher: DirectoryWatcher?
    private var dropTargetRow: Int = -1

    init(nodeID: UUID, directoryURL: URL, colors: ThemeColors, accent: NSColor,
         filterKind: FileFilterKind = .all, filterExtension: String? = nil,
         sizeWidth: CGFloat? = nil, dateWidth: CGFloat? = nil,
         externalEntries: [FileEntry]? = nil) {
        self.nodeID = nodeID
        self.directoryURL = directoryURL
        self.externalEntries = externalEntries
        self.isExternalMode = externalEntries != nil
        self.colors = colors
        self.filterKind = filterKind
        self.filterExtension = filterExtension
        self.sizeWidth = sizeWidth
        self.dateWidth = dateWidth
        self.headerBar = FileListHeaderView(colors: colors, accent: accent)
        super.init(frame: .zero)
        setup()
        reload()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { watcher?.stop() }

    private func setup() {
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        headerBar.sizeWidth = sizeWidth
        headerBar.dateWidth = dateWidth
        headerBar.checkboxGutter = checkboxSelectionEnabled
        headerBar.onSort = { [weak self] field in self?.delegate?.fileListView(self!, didRequestSort: field) }
        headerBar.onColumnResize = { [weak self] size, date in
            guard let self = self else { return }
            self.sizeWidth = size
            self.dateWidth = date
            self.headerBar.sizeWidth = size
            self.headerBar.dateWidth = date
            self.headerBar.needsDisplay = true
            self.headerBar.window?.invalidateCursorRects(for: self.headerBar)
            self.tableView.reloadData()
        }
        headerBar.onColumnResizeEnd = { [weak self] in
            guard let self = self else { return }
            self.delegate?.fileListView(self, didResizeColumns: self.sizeWidth, dateWidth: self.dateWidth)
        }

        nameFilterField.translatesAutoresizingMaskIntoConstraints = false
        nameFilterField.placeholderString = "按名称筛选…".localized
        nameFilterField.isBezeled = true
        nameFilterField.bezelStyle = .roundedBezel
        nameFilterField.font = AppFonts.font(11.5)
        nameFilterField.target = self
        nameFilterField.action = #selector(nameFilterChanged)
        nameFilterField.isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(nameFilterTextChanged(_:)),
                                               name: NSText.didChangeNotification, object: nameFilterField)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        addSubview(headerBar)
        addSubview(nameFilterField)
        addSubview(scrollView)
        let filterHeight = nameFilterField.heightAnchor.constraint(equalToConstant: 0)
        nameFilterHeight = filterHeight
        let headerH = headerBar.heightAnchor.constraint(equalToConstant: 32)
        headerHeight = headerH
        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerH,

            nameFilterField.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            nameFilterField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            nameFilterField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            filterHeight,

            scrollView.topAnchor.constraint(equalTo: nameFilterField.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        tableView.headerView = nil
        if #available(macOS 11.0, *) { tableView.style = .plain }
        tableView.rowHeight = 30
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = .clear
        tableView.gridStyleMask = []
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.validateDropHandler = { [weak self] info, row in self?.validateDrop(info, row: row) ?? [] }
        tableView.acceptDropHandler = { [weak self] info, row in self?.acceptDrop(info, row: row) ?? false }
        tableView.resolveDropRow = { [weak self] p in self?.resolvedDropRow(at: p) ?? -1 }
        tableView.dragHoverHandler = { [weak self] on in self?.onDragHover?(on) }
        tableView.registerForDraggedTypes([.fileURL, internalDragType])
        tableView.target = self
        tableView.doubleAction = #selector(doubleClickRow)
        tableView.onQuickLook = { [weak self] in
            guard let self = self else { return }
            let urls = self.selectedURLs()
            if !urls.isEmpty { QuickLookCenter.shared.present(urls, toggle: true) }
        }
        tableView.onRevealInCanvas = { [weak self] in
            guard let self = self, self.isExternalMode else { return }
            if self.tableView.selectedRow >= 0 { self.revealInCanvas() }
        }
        tableView.onCopy = { [weak self] in self?.copySelected() }
        tableView.onPaste = { [weak self] in self?.pasteHere() }
        tableView.onRename = { [weak self] in
            guard let self else { return }
            if let row = self.focusedRowIndex { self.startInlineRename(row: row) }
        }
        tableView.onMouseDownRow = { [weak self] row, modifiers in
            self?.handleMouseDown(row: row, modifiers: modifiers)
        }
        tableView.onRightMouseDownRow = { [weak self] row in
            self?.handleRightMouseDown(row: row)
        }
        tableView.onResignFirstResponder = { [weak self] in
            self?.handleResignFirstResponder()
        }
        tableView.onMoveFocus = { [weak self] delta in
            guard let self, self.checkboxSelectionEnabled, !self.entries.isEmpty else { return false }
            let currentRow = self.focusedPath.flatMap { f in self.entries.firstIndex { $0.url.path == f } }
            let base = currentRow ?? (delta > 0 ? -1 : self.entries.count)
            let next = max(0, min(self.entries.count - 1, base + delta))
            self.focusedPath = self.entries[next].url.path
            self.syncSelection(notify: true)
            self.tableView.scrollRowToVisible(next)
            return true
        }
        tableView.onDragEnd = { [weak self] in
            self?.setDropTargetRow(-1)
            self?.onDragHover?(false)
            self?.onDropPreviewEnd?()
        }
        tableView.onDragTrash = { [weak self] urls in
            self?.trashDraggedItems(urls)
        }
        let menu = NSMenu()
        menu.delegate = self
        tableView.menu = menu
        tableView.hidesBlankAreaMenu = isExternalMode
        scrollView.documentView = tableView
        NotificationCenter.default.addObserver(self, selector: #selector(listDidScroll),
                                               name: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView)

        mainColumn.width = 456
        mainColumn.resizingMask = NSTableColumn.ResizingOptions.autoresizingMask
        tableView.addTableColumn(mainColumn)

        // 恢复已保存的缩略图模式（此时高度约束已建立）
        if thumbnailMode {
            headerBar.isHidden = true
            headerHeight?.constant = 0
            tableView.rowHeight = 70
        }

        if !isExternalMode {
            let w = DirectoryWatcher(path: directoryURL.path)
            w.onEvent = { [weak self] in self?.reloadPreservingSelection() }
            watcher = w
        }
    }

    /// 更新搜索结果卡片的内容（保留 relevance 顺序与用户筛选）
    func setExternalEntries(_ items: [FileEntry]) {
        externalEntries = items
        allEntries = items
        applyFilter()
    }

    /// 外部删除、新建、重命名后刷新，尽量保留原有选中项
    private func reloadPreservingSelection() {
        let selectedPaths = Set(selectedURLs().map { $0.path })
        let oldFocused = focusedPath
        reload()
        guard checkboxSelectionEnabled else {
            guard !selectedPaths.isEmpty else { return }
            let indexes = IndexSet(entries.enumerated().filter { selectedPaths.contains($0.element.url.path) }.map { $0.offset })
            if !indexes.isEmpty {
                tableView.selectRowIndexes(indexes, byExtendingSelection: false)
            }
            return
        }
        let existing = Set(entries.map { $0.url.path })
        checkedPaths.formIntersection(existing)
        if let oldFocused, existing.contains(oldFocused) { focusedPath = oldFocused }
        syncSelection(notify: true)
    }

    override func layout() {
        super.layout()
        if bounds.width > 10 && abs(mainColumn.width - bounds.width) > 0.5 {
            mainColumn.width = bounds.width
        }
    }

    func applyTheme(_ colors: ThemeColors, accent: NSColor, sortField: SortField, ascending: Bool) {
        let sortChanged = self.sortField != sortField || self.sortAscending != ascending
        self.colors = colors
        self.sortField = sortField
        self.sortAscending = ascending
        if sortChanged { reload() }
        if bounds.width > 10 { mainColumn.width = bounds.width }
        headerBar.colors = colors
        headerBar.accent = accent
        headerBar.sortField = sortField
        headerBar.ascending = ascending
        headerBar.needsDisplay = true
        nameFilterField.textColor = colors.primary
        tableView.reloadData()
    }

    var isFilterActive: Bool {
        filterExtension != nil || filterKind != .all || !nameQuery.isEmpty
    }

    /// 完整展示列头、名称筛选栏和所有条目所需的精确高度
    var requiredListHeight: CGFloat {
        let filter = nameFilterField.isHidden ? 0 : (nameFilterHeight?.constant ?? 0)
        let header: CGFloat = thumbnailMode ? 0 : 32
        return header + filter + CGFloat(entries.count) * tableView.rowHeight
    }

    /// 切换缩略图 / 列表模式：隐藏表头、调整行高并重载，让卡片重新适配高度
    private func applyThumbnailMode() {
        tableView.rowHeight = thumbnailMode ? 70 : 30
        headerBar.isHidden = thumbnailMode
        headerHeight?.constant = thumbnailMode ? 0 : 32
        needsLayout = true
        tableView.reloadData()
        delegate?.fileListViewDidChange(self)
    }

    func setFilter(_ kind: FileFilterKind, ext: String? = nil, notify: Bool = false) {
        filterKind = kind
        filterExtension = ext
        if kind == .all && ext == nil {
            nameQuery = ""
            nameFilterField.stringValue = ""
            hideNameFilter()
        }
        applyFilter()
        onFilterStateChanged?()
        if notify { delegate?.fileListView(self, didChangeFilter: kind, ext: ext) }
    }

    private func applyFilter() {
        var list = allEntries
        if let ext = filterExtension {
            list = list.filter { !$0.isDirectory && $0.url.pathExtension.lowercased() == ext }
        } else {
            list = list.filter { filterKind.matches($0) }
        }
        if !nameQuery.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(nameQuery) }
        }
        entries = list
        if checkboxSelectionEnabled {
            pruneSelectionState()
            syncingSelection = true
            tableView.reloadData()
            syncingSelection = false
            syncSelection(notify: true)
        } else {
            tableView.reloadData()
        }
        delegate?.fileListViewDidChange(self)
    }

    func reload() {
        if let items = externalEntries {
            allEntries = items
        } else {
            allEntries = Store.shared.entries(in: directoryURL.path, sortField: sortField, ascending: sortAscending)
        }
        applyFilter()
    }

    // MARK: - 右上角筛选菜单（仿 Trellis）

    func popUpFilterMenu(from anchor: NSView) {
        let menu = buildFilterMenu()
        let x = anchor.bounds.maxX - 150
        let y = anchor.bounds.minY - 4
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: y), in: anchor)
    }

    private func buildFilterMenu() -> NSMenu {
        let menu = NSMenu()
        let total = allEntries.count
        let active = isFilterActive

        func add(_ title: String, action: FilterAction, checked: Bool) {
            let item = NSMenuItem(title: title, action: #selector(filterAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
            item.state = checked ? .on : .off
            menu.addItem(item)
        }

        add(L10n.fmt("全部 (%@)", String(total)), action: FilterAction(kind: .all, ext: nil), checked: !active)
        let nameItem = NSMenuItem(title: "按名称筛选…".localized, action: #selector(showNameFilter), keyEquivalent: "")
        nameItem.target = self
        menu.addItem(nameItem)
        menu.addItem(NSMenuItem.separator())

        let folders = allEntries.filter { $0.isDirectory }.count
        if folders > 0 {
            add(L10n.fmt("文件夹 (%@)", String(folders)), action: FilterAction(kind: .folders, ext: nil),
                checked: filterExtension == nil && filterKind == .folders)
        }

        var extCounts: [String: Int] = [:]
        for entry in allEntries where !entry.isDirectory {
            let ext = entry.url.pathExtension.lowercased()
            if !ext.isEmpty { extCounts[ext, default: 0] += 1 }
        }
        let sortedExts = extCounts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        for (ext, count) in sortedExts.prefix(10) {
            add("\(ext) (\(count))", action: FilterAction(kind: .all, ext: ext), checked: filterExtension == ext)
        }

        menu.addItem(NSMenuItem.separator())
        let category = NSMenuItem(title: "按类别".localized, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for kind in FileFilterKind.allCases {
            let count = allEntries.filter { kind.matches($0) }.count
            let item = NSMenuItem(title: "\(kind.rawValue.localized) (\(count))", action: #selector(filterAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = FilterAction(kind: kind, ext: nil)
            item.state = (filterExtension == nil && filterKind == kind) ? .on : .off
            sub.addItem(item)
        }
        category.submenu = sub
        menu.addItem(category)

        if active {
            menu.addItem(NSMenuItem.separator())
            let clear = NSMenuItem(title: "清除筛选".localized, action: #selector(clearFilter), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
        return menu
    }

    @objc private func filterAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? FilterAction else { return }
        setFilter(action.kind, ext: action.ext, notify: true)
    }

    @objc private func clearFilter() {
        setFilter(.all, ext: nil, notify: true)
    }

    @objc private func showNameFilter() {
        nameFilterField.isHidden = false
        nameFilterHeight?.constant = 26
        needsLayout = true
        window?.makeFirstResponder(nameFilterField)
        delegate?.fileListViewDidChange(self)
    }

    private func hideNameFilter() {
        nameFilterField.isHidden = true
        nameFilterHeight?.constant = 0
        needsLayout = true
        delegate?.fileListViewDidChange(self)
    }

    @objc private func nameFilterChanged() {
        if nameFilterField.stringValue.isEmpty { hideNameFilter() }
    }

    @objc private func nameFilterTextChanged(_ note: Notification) {
        nameQuery = nameFilterField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        applyFilter()
        onFilterStateChanged?()
    }

    func selectedURLs() -> [URL] {
        if checkboxSelectionEnabled, !checkedPaths.isEmpty || focusedPath != nil {
            return entries.filter { isCheckboxActiveEntry($0) }.map { $0.url }
        }
        return tableView.selectedRowIndexes.compactMap { row in
            row < entries.count ? entries[row].url : nil
        }
    }

    private var focusedRowIndex: Int? {
        if checkboxSelectionEnabled, let f = focusedPath,
           let idx = entries.firstIndex(where: { $0.url.path == f }) {
            return idx
        }
        let row = tableView.selectedRow
        return row >= 0 && row < entries.count ? row : nil
    }

    func selectAndScroll(to url: URL) -> Bool {
        guard let idx = entries.firstIndex(where: { $0.url.path == url.path }) else { return false }
        if checkboxSelectionEnabled {
            focusedPath = url.path
            syncSelection(notify: true)
        } else {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        }
        tableView.scrollRowToVisible(idx)
        return true
    }

    // MARK: - 复选框多选与聚焦行

    private func pruneSelectionState() {
        let paths = Set(entries.map { $0.url.path })
        checkedPaths.formIntersection(paths)
        if let f = focusedPath, !paths.contains(f) { focusedPath = nil }
    }

    /// 把“已复选行 + 当前聚焦行”的并集写回表格选区，并刷新复选框显示
    private func syncSelection(notify: Bool) {
        var indexes = IndexSet()
        for (i, entry) in entries.enumerated() where isCheckboxActiveEntry(entry) {
            indexes.insert(i)
        }
        syncingSelection = true
        tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        syncingSelection = false
        refreshCheckboxState()
        if notify { delegate?.fileListView(self, didSelect: selectedURLs()) }
    }

    private func refreshCheckboxState() {
        guard checkboxSelectionEnabled else { return }
        for row in 0..<entries.count {
            guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileListCellView else { continue }
            let path = entries[row].url.path
            let checked = checkedPaths.contains(path)
            let focused = focusedPath == path
            cell.checkboxView.themeColors = colors
            cell.checkboxView.isChecked = checked
            cell.checkboxView.isHidden = !(checked || focused)
        }
    }

    private func toggleChecked(path: String) {
        guard checkboxSelectionEnabled else { return }
        if checkedPaths.contains(path) {
            checkedPaths.remove(path)
        } else {
            checkedPaths.insert(path)
        }
        syncSelection(notify: true)
    }

    private func handleMouseDown(row: Int, modifiers: NSEvent.ModifierFlags) {
        guard checkboxSelectionEnabled else {
            delegate?.fileListView(self, didSelect: selectedURLs())
            return
        }
        guard row >= 0, row < entries.count else {
            // 点击空白处：聚焦离开，未复选的条目复选框消失，已复选条目保留
            focusedPath = nil
            syncSelection(notify: true)
            return
        }
        let path = entries[row].url.path
        if modifiers.contains(.command) || modifiers.contains(.shift) {
            // 沿用系统多选手势：除点击行外的选中行转为复选
            var newChecked = Set<String>()
            for r in tableView.selectedRowIndexes where r < entries.count && r != row {
                newChecked.insert(entries[r].url.path)
            }
            checkedPaths = newChecked
            focusedPath = tableView.selectedRowIndexes.contains(row) ? path : nil
        } else {
            focusedPath = path
        }
        syncSelection(notify: true)
    }

    private func handleRightMouseDown(row: Int) {
        if checkboxSelectionEnabled {
            if row >= 0, row < entries.count {
                focusedPath = entries[row].url.path
            } else {
                focusedPath = nil
            }
            syncSelection(notify: true)
            return
        }
        if row >= 0, row < entries.count {
            if !tableView.selectedRowIndexes.contains(row) {
                tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        } else {
            // 空白处右键：取消既有选中，避免沿用上次选中的文件菜单
            tableView.deselectAll(nil)
        }
    }

    private func handleResignFirstResponder() {
        guard checkboxSelectionEnabled, focusedPath != nil else { return }
        // 行内重命名会把焦点交给编辑框，此时保持当前行不变
        if renameState != nil { return }
        focusedPath = nil
        syncSelection(notify: true)
    }

    // MARK: - 表格数据

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    private var isDarkTheme: Bool {
        (colors.card.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0.5) < 0.5
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rv = FileListRowView()
        rv.rowColors = colors
        rv.rowIndex = row
        rv.isDarkTheme = isDarkTheme
        guard row < entries.count else { return rv }
        rv.branchColor = openBranchColors[entries[row].url.path]
        rv.isSourceFlash = flashPath == entries[row].url.path
        return rv
    }

    /// 指定目录行在卡片内的纵向中心（用于导线从对应行右边缘出发）
    func rowCenterY(for urlPath: String) -> CGFloat? {
        guard let idx = entries.firstIndex(where: { $0.url.path == urlPath }) else { return nil }
        let rect = tableView.rect(ofRow: idx)
        // FileListView 非翻转坐标，窗口顶部到表格顶部的距离需由 maxY 反推
        let topInset = bounds.height - scrollView.frame.maxY
        return topInset - scrollView.contentView.bounds.origin.y + rect.midY
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < entries.count else { return nil }
        let id = NSUserInterfaceItemIdentifier(rawValue: "Cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? FileListCellView) ?? {
            let c = FileListCellView(frame: .zero)
            c.identifier = id
            return c
        }()
        cell.sizeWidth = sizeWidth
        cell.dateWidth = dateWidth
        let entry = entries[row]
        let path = entry.url.path
        let checked = checkboxSelectionEnabled && checkedPaths.contains(path)
        let focused = checkboxSelectionEnabled && focusedPath == path
        cell.onToggleCheckbox = { [weak self] in self?.toggleChecked(path: path) }
        cell.apply(entry, colors: colors, selected: tableView.selectedRowIndexes.contains(row),
                   thumbnailMode: thumbnailMode, mark: fileMarks[path],
                   checkboxGutter: checkboxSelectionEnabled,
                   showCheckbox: checkboxSelectionEnabled && (checked || focused),
                   checked: checked)
        return cell
    }

    @objc private func doubleClickRow() {
        if Date() < suppressDoubleClickUntil { return }
        let row = tableView.clickedRow
        guard row >= 0, row < entries.count else { return }
        let entry = entries[row]
        if ArchiveBrowser.isApplicationBundle(entry.url) {
            NSWorkspace.shared.open(entry.url)
        } else if entry.isDirectory {
            delegate?.fileListView(self, didOpenFolder: entry.url, from: nodeID)
        } else if ArchiveBrowser.isArchive(entry.url) {
            delegate?.fileListView(self, didOpenArchive: entry.url, from: nodeID)
        } else {
            NSWorkspace.shared.open(entry.url)
        }
    }

    @objc private func listDidScroll() {
        delegate?.fileListViewDidScroll(self)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if syncingSelection { return }
        if checkboxSelectionEnabled {
            // 鼠标按下的选区变化由 handleMouseDown 统一收口，避免覆盖已复选行
            if tableView.isTrackingMouseDown { return }
            let sel = tableView.selectedRowIndexes
            if sel.count > 1 {
                // ⌘A 等全选或多选：全部记为复选
                var paths = Set<String>()
                for r in sel where r < entries.count { paths.insert(entries[r].url.path) }
                checkedPaths = paths
                focusedPath = nil
            } else if let r = sel.first, r < entries.count {
                focusedPath = entries[r].url.path
            } else {
                focusedPath = nil
            }
            syncSelection(notify: true)
            return
        }
        delegate?.fileListView(self, didSelect: selectedURLs())
    }

    // MARK: - 拖拽源

    func pasteboardItem(forRow row: Int) -> NSPasteboardItem? {
        guard row >= 0, row < entries.count else { return nil }
        let item = NSPasteboardItem()
        item.fillFileDragPayload(url: entries[row].url)
        item.setString(nodeID.uuidString, forType: internalDragType)
        return item
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        pasteboardItem(forRow: row)
    }

    /// 自定义拖拽提前触发，附带图标与文件名的拖影，保证拖动反馈清晰
    func draggingItem(forRow row: Int) -> NSDraggingItem? {
        guard let item = pasteboardItem(forRow: row) else { return nil }
        let di = NSDraggingItem(pasteboardWriter: item)
        let entry = entries[row]
        let font = AppFonts.font(12, weight: .medium)
        let name = entry.name as NSString
        let width = min(260, max(130, name.size(withAttributes: [.font: font]).width + 46))
        let image = NSImage(size: NSSize(width: width, height: 32))
        image.lockFocus()
        NSWorkspace.shared.icon(forFile: entry.url.path).draw(in: NSRect(x: 3, y: 4, width: 24, height: 24))
        name.draw(in: NSRect(x: 34, y: 7, width: width - 38, height: 20),
                  withAttributes: [.font: font, .foregroundColor: NSColor.labelColor])
        image.unlockFocus()
        di.setDraggingFrame(NSRect(x: 0, y: 0, width: width, height: 32), contents: image)
        return di
    }

    // MARK: - 拖拽目标（拖到目录行进入该子目录，拖到列表空白处进入卡片根目录）

    /// 低缩放下行高很小，按屏幕像素折算容差，自动吸附到邻近的目录行
    private func resolvedDropRow(at point: NSPoint) -> Int {
        let exact = tableView.row(at: point)
        let rowH = max(1, tableView.rowHeight)
        let tolerance = max(rowH * 0.85, 20 / max(0.22, zoomScale))
        var bestRow = -1
        var bestDist = CGFloat.greatestFiniteMagnitude
        for i in 0..<entries.count where entries[i].isDirectory {
            let center = CGFloat(i) * rowH + rowH / 2
            let d = abs(center - point.y)
            if d <= tolerance && d < bestDist {
                bestDist = d
                bestRow = i
            }
        }
        return bestRow >= 0 ? bestRow : exact
    }

    private func draggedURLs(from info: NSDraggingInfo) -> ([URL], UUID?, [UUID]) {
        let pb = info.draggingPasteboard
        var urls: [URL] = []
        for item in pb.pasteboardItems ?? [] {
            if let str = item.string(forType: .fileURL), let url = URL(string: str), url.isFileURL {
                urls.append(url)
            }
        }
        let source = pb.string(forType: internalDragType).flatMap { UUID(uuidString: $0) }
        let staged = pb.string(forType: stagingDragType)?.split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) } ?? []
        return (urls, source, staged)
    }

    private func setDropTargetRow(_ row: Int) {
        guard row != dropTargetRow else { return }
        let old = dropTargetRow
        dropTargetRow = row
        for r in [old, row] where r >= 0 && r < entries.count {
            (tableView.rowView(atRow: r, makeIfNecessary: false) as? FileListRowView)?.isDropTarget = (r == row)
        }
    }

    private func dropDirectory(forRow row: Int) -> URL {
        if row >= 0, row < entries.count, entries[row].isDirectory { return entries[row].url }
        return directoryURL
    }

    private func validateDrop(_ info: NSDraggingInfo, row: Int) -> NSDragOperation {
        let (urls, _, staged) = draggedURLs(from: info)
        let optionCopy = NSEvent.modifierFlags.contains(.option)
        let fromStaging = !staged.isEmpty
        if isExternalMode {
            if !urls.isEmpty {
                onDropPreview?(urls, directoryURL, optionCopy, .readOnlySearchCard, fromStaging)
            }
            return []
        }
        if rejectsDrops {
            if !urls.isEmpty {
                onDropPreview?(urls, directoryURL, optionCopy, .readOnlyArchive, fromStaging)
            }
            return []
        }
        guard !urls.isEmpty else {
            setDropTargetRow(-1)
            onDropPreviewEnd?()
            return []
        }
        let dest = dropDirectory(forRow: row)
        let invalid = urls.contains { url in
            let prefix = url.path.hasSuffix("/") ? url.path : url.path + "/"
            return dest.path == url.path || dest.path.hasPrefix(prefix)
        }
        guard !invalid else {
            setDropTargetRow(-1)
            onDropPreviewEnd?()
            return []
        }
        let op: NSDragOperation = optionCopy
            ? .copy
            : (info.draggingSourceOperationMask.contains(.move) ? .move : .copy)
        setDropTargetRow(dest.path == directoryURL.path ? -1 : row)
        onDropPreview?(urls, dest, op == .copy, DropSafety.risk(for: dest), fromStaging)
        return op
    }

    private func acceptDrop(_ info: NSDraggingInfo, row: Int) -> Bool {
        guard !isExternalMode, !rejectsDrops else { return false }
        let (urls, source, staged) = draggedURLs(from: info)
        guard !urls.isEmpty else { setDropTargetRow(-1); return false }
        let dest = dropDirectory(forRow: row)
        let copy = NSEvent.modifierFlags.contains(.option)
        delegate?.fileListView(self, didDropURLs: urls, into: dest, from: source, stagedIDs: staged, copy: copy)
        setDropTargetRow(-1)
        onDropPreviewEnd?()
        return true
    }

    // MARK: - 右键菜单

    private struct OpenWithPayload {
        let app: URL
        let urls: [URL]
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let hasContextRow = tableView.contextRow >= 0 && tableView.contextRow < entries.count
        let urls = hasContextRow ? targetURLs() : []
        let hasTarget = !urls.isEmpty
        let archives = urls.filter { ArchiveBrowser.isArchive($0) }
        let isReadOnly = isExternalMode || rejectsDrops

        // 动态拼装：只呈现对当前右键对象真正可用的操作，不出现灰掉的无效项
        var items: [NSMenuItem] = []
        func add(_ title: String, _ action: Selector, keyEquivalent: String = "") {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
            item.target = self
            items.append(item)
        }
        func addSubmenu(_ title: String, _ submenu: NSMenu) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            items.append(item)
        }
        func sep() { items.append(NSMenuItem.separator()) }

        if hasTarget {
            // 具体文件 / 文件夹：仅针对所选条目的操作
            add("打开".localized, #selector(openSelected))
            addSubmenu("打开方式".localized, openWithMenu(for: urls))
            add("在 Finder 中显示".localized, #selector(revealSelected))
            if urls.count == 1, let first = urls.first, !ArchiveBrowser.isApplicationBundle(first) {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), isDir.boolValue {
                    add("在 Finder 中打开此文件夹".localized, #selector(openFolderInFinder))
                }
            }
            add("快速查看".localized, #selector(quickLookSelected))
            if isExternalMode, urls.count == 1 {
                add("在画布中显示所在目录".localized, #selector(revealInCanvas))
            }
            sep()
            add("复制".localized, #selector(copySelected), keyEquivalent: "c")
            add(urls.count > 1 ? L10n.fmt("打包并分享 %@ 项…", String(urls.count)) : "分享…".localized,
                #selector(shareSelected))
            // 选集只登记路径引用，因此在只读搜索卡中亦可用；待放置用于搬运，仅限可写目录
            let collectionSub = NSMenu(title: "加入选集".localized)
            for col in delegate?.fileListViewAvailableCollections(self) ?? [] {
                let entry = NSMenuItem(title: col.name, action: #selector(addToCollection(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = col.id
                collectionSub.addItem(entry)
            }
            if !collectionSub.items.isEmpty { collectionSub.addItem(NSMenuItem.separator()) }
            let newCol = NSMenuItem(title: "新建选集…".localized, action: #selector(addToCollection(_:)), keyEquivalent: "")
            newCol.target = self
            collectionSub.addItem(newCol)
            addSubmenu("加入选集".localized, collectionSub)
            if !isReadOnly {
                sep()
                add("加入待放置".localized, #selector(stageSelected))

                let markMenu = NSMenu(title: "标记".localized)
                let currentMarks = Set(urls.map { fileMarks[$0.path] ?? "" })
                func addMark(_ title: String, _ value: String?) {
                    let item = NSMenuItem(title: title, action: #selector(markSelected(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = value ?? ""
                    if currentMarks == [value ?? ""] { item.state = .on }
                    markMenu.addItem(item)
                }
                addMark("标记为待处理".localized, "todo")
                addMark("标记为已处理".localized, "done")
                markMenu.addItem(NSMenuItem.separator())
                addMark("清除标记".localized, nil)
                addSubmenu("标记".localized, markMenu)
                sep()
                add(urls.count > 1 ? L10n.fmt("压缩 %@ 项", String(urls.count)) : "压缩".localized,
                    #selector(compressSelected))
                if !archives.isEmpty {
                    add("在卡片中展开".localized, #selector(browseArchivesInCard))
                    add("解压缩到此处".localized, #selector(extractSelected))
                }
                if urls.count == 1 {
                    add("重命名".localized, #selector(renameSelected), keyEquivalent: "\r")
                } else {
                    add("批量重命名…".localized, #selector(batchRenameSelected))
                }
                add("移到废纸篓".localized, #selector(trashSelected))
            }
            sep()
            if urls.count == 1 {
                add("拷贝路径".localized, #selector(copyPath))
            }
        } else {
            // 空白区域：仅针对当前目录的操作
            if !isReadOnly {
                addSubmenu("新建".localized, buildNewMenu())
                if !clipboardFileURLs().isEmpty {
                    add("粘贴".localized, #selector(pasteHere), keyEquivalent: "v")
                }
                sep()
            }
            if !isExternalMode {
                add("在 Finder 中显示".localized, #selector(revealDirectory))
                add("在此处打开终端".localized, #selector(openTerminalHere))
                add("拷贝路径".localized, #selector(copyDirectoryPath))
            }
        }

        // 清理首尾及连续分隔线
        var cleaned: [NSMenuItem] = []
        for item in items {
            if item.isSeparatorItem {
                guard let last = cleaned.last, !last.isSeparatorItem else { continue }
            }
            cleaned.append(item)
        }
        while cleaned.last?.isSeparatorItem == true { cleaned.removeLast() }
        for item in cleaned { menu.addItem(item) }
    }

    /// 右键「新建」子菜单：新建文件夹 + 可自定义的文件类型模板
    private func buildNewMenu() -> NSMenu {
        let menu = NSMenu(title: "新建".localized)
        let folder = NSMenuItem(title: "新建文件夹".localized, action: #selector(newFolderHere), keyEquivalent: "")
        folder.target = self
        menu.addItem(folder)

        let templates = Store.shared.newFileTemplates.filter { $0.enabled }
        if !templates.isEmpty {
            menu.addItem(NSMenuItem.separator())
            if Store.shared.newFileMenuExpanded {
                for t in templates { menu.addItem(templateMenuItem(t)) }
            } else {
                let sub = NSMenu(title: "新建文件".localized)
                for t in templates { sub.addItem(templateMenuItem(t)) }
                let item = NSMenuItem(title: "新建文件".localized, action: nil, keyEquivalent: "")
                item.submenu = sub
                menu.addItem(item)
            }
        }
        menu.addItem(NSMenuItem.separator())
        let customize = NSMenuItem(title: "自定义新建文件…".localized,
                                   action: #selector(openNewFileSettings), keyEquivalent: "")
        customize.target = self
        menu.addItem(customize)
        return menu
    }

    private func templateMenuItem(_ template: NewFileTemplate) -> NSMenuItem {
        let title = template.ext.isEmpty
            ? template.displayName
            : "\(template.displayName)（.\(template.ext)）"
        let item = NSMenuItem(title: title, action: #selector(createFileFromTemplate(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = template.id.uuidString
        if Store.shared.newFileMenuShowsIcons, !template.ext.isEmpty {
            item.image = NewFileTemplate.icon(forExtension: template.ext)
        }
        return item
    }

    @objc private func createFileFromTemplate(_ sender: NSMenuItem) {
        guard !isExternalMode, !rejectsDrops,
              let idString = sender.representedObject as? String,
              let id = UUID(uuidString: idString),
              let template = Store.shared.newFileTemplates.first(where: { $0.id == id }),
              let created = Store.shared.createFile(in: directoryURL, template: template) else { return }
        reload()
        if let idx = entries.firstIndex(where: { $0.url.path == created.path }) {
            _ = selectAndScroll(to: created)
            startInlineRename(row: idx)
        }
    }

    @objc private func openNewFileSettings() {
        SettingsWindowController.shared.show(tab: .newFile)
    }

    private func targetURLs() -> [URL] {
        let row = tableView.contextRow
        if row >= 0, row < entries.count {
            if !tableView.selectedRowIndexes.contains(row) { return [entries[row].url] }
            return selectedURLs()
        }
        return selectedURLs()
    }

    private func terminalDirectory() -> URL {
        let row = tableView.contextRow
        if row >= 0, row < entries.count, entries[row].isDirectory { return entries[row].url }
        return directoryURL
    }

    private func openWithMenu(for urls: [URL]) -> NSMenu {
        let menu = NSMenu(title: "打开方式".localized)
        if let target = urls.first {
            for app in NSWorkspace.shared.urlsForApplications(toOpen: target).prefix(10) {
                let item = NSMenuItem(title: app.deletingPathExtension().lastPathComponent,
                                      action: #selector(openWithApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = OpenWithPayload(app: app, urls: urls)
                item.image = NSWorkspace.shared.icon(forFile: app.path)
                menu.addItem(item)
            }
        }
        if !menu.items.isEmpty { menu.addItem(NSMenuItem.separator()) }
        let other = NSMenuItem(title: "选择其他应用…".localized, action: #selector(chooseAppToOpen(_:)), keyEquivalent: "")
        other.target = self
        other.representedObject = urls
        menu.addItem(other)
        return menu
    }

    @objc private func openWithApp(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? OpenWithPayload else { return }
        NSWorkspace.shared.open(payload.urls, withApplicationAt: payload.app,
                                configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            if let error = error {
                DispatchQueue.main.async { self?.showError("无法打开".localized, error.localizedDescription) }
            }
        }
    }

    @objc private func chooseAppToOpen(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL], !urls.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.title = "选择打开方式".localized
        if panel.runModal() == .OK, let app = panel.url {
            NSWorkspace.shared.open(urls, withApplicationAt: app,
                                    configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                if let error = error {
                    DispatchQueue.main.async { self?.showError("无法打开".localized, error.localizedDescription) }
                }
            }
        }
    }

    @objc private func openSelected() {
        for url in targetURLs() {
            if ArchiveBrowser.isApplicationBundle(url) {
                NSWorkspace.shared.open(url)
            } else {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    delegate?.fileListView(self, didOpenFolder: url, from: nodeID)
                } else if ArchiveBrowser.isArchive(url) {
                    delegate?.fileListView(self, didOpenArchive: url, from: nodeID)
                } else {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    @objc private func stageSelected() {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        delegate?.fileListView(self, didStageURLs: urls)
    }

    @objc private func addToCollection(_ sender: NSMenuItem) {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        delegate?.fileListView(self, didRequestAddToCollection: urls,
                               collectionID: sender.representedObject as? UUID)
    }

    @objc private func markSelected(_ sender: NSMenuItem) {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        let raw = sender.representedObject as? String ?? ""
        onSetFileMarks?(urls, raw.isEmpty ? nil : raw)
    }

    @objc private func shareSelected() {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        ShareSupport.share(urls: urls, from: self)
    }

    @objc private func revealSelected() {
        for url in targetURLs() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    @objc private func openFolderInFinder() {
        for url in targetURLs() { NSWorkspace.shared.open(url) }
    }

    @objc private func quickLookSelected() {
        QuickLookCenter.shared.present(targetURLs())
    }

    @objc private func revealInCanvas() {
        let urls = targetURLs()
        guard urls.count == 1 else { return }
        delegate?.fileListView(self, didRequestRevealInCanvas: urls[0], from: nodeID)
    }

    @objc private func newFolderHere() {
        guard let created = Store.shared.createFolder(in: directoryURL) else { return }
        reload()
        _ = selectAndScroll(to: created)
        if let idx = entries.firstIndex(where: { $0.url.path == created.path }) {
            startInlineRename(row: idx)
        }
    }

    @objc private func renameSelected() {
        guard let url = targetURLs().first else { return }
        guard let idx = entries.firstIndex(where: { $0.url.path == url.path }) else { return }
        if checkboxSelectionEnabled {
            focusedPath = url.path
            syncSelection(notify: true)
        } else {
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        }
        tableView.scrollRowToVisible(idx)
        startInlineRename(row: idx)
    }

    @objc private func browseArchivesInCard() {
        for archive in targetURLs().filter({ ArchiveBrowser.isArchive($0) }) {
            delegate?.fileListView(self, didOpenArchive: archive, from: nodeID)
        }
    }

    @objc private func batchRenameSelected() {
        let urls = targetURLs()
        guard urls.count > 1 else { return }
        BatchRenameWindowController.shared.run(with: urls, completion: { [weak self] changes in
            guard let self = self else { return }
            self.reload()
            let paths = changes.map { ($0.from.path, $0.to.path) }
            if !paths.isEmpty { self.delegate?.fileListView(self, didRenamePaths: paths) }
        })
    }

    // MARK: - 行内重命名（Finder 风格，回车提交 / Esc 取消）

    private var renameState: (cell: FileListCellView, field: InlineRenameField, url: URL)?

    func startInlineRename(row: Int) {
        guard !isExternalMode, row >= 0, row < entries.count else { return }
        if renameState != nil { commitInlineRename() }
        let entry = entries[row]
        guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileListCellView else { return }
        let field = InlineRenameField(frame: cell.nameLabel.frame.insetBy(dx: -2, dy: -2))
        field.font = AppFonts.font(13.5, weight: .regular)
        field.textColor = colors.primary
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.drawsBackground = true
        field.backgroundColor = colors.card
        field.stringValue = entry.name
        field.delegate = self
        field.onCommit = { [weak self] in self?.commitInlineRename() }
        field.onCancel = { [weak self] in self?.cancelInlineRename() }
        cell.addSubview(field)
        cell.nameLabel.isHidden = true
        renameState = (cell, field, entry.url)
        window?.makeFirstResponder(field)
        // 与 Finder 一致：默认只选中主文件名，不动扩展名
        let name = entry.name as NSString
        let ext = entry.url.pathExtension
        let selLen = ext.isEmpty ? name.length : max(0, name.length - ext.count - 1)
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: selLen)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? InlineRenameField, field === renameState?.field else { return }
        commitInlineRename()
    }

    private func commitInlineRename() {
        guard let state = renameState else { return }
        renameState = nil
        let newName = state.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        state.field.removeFromSuperview()
        state.cell.nameLabel.isHidden = false
        guard !newName.isEmpty, newName != state.url.lastPathComponent, !newName.contains("/") else {
            tableView.reloadData()
            return
        }
        if Store.shared.rename(state.url, to: newName) {
            let newPath = state.url.deletingLastPathComponent().appendingPathComponent(newName).path
            if focusedPath == state.url.path { focusedPath = newPath }
            if checkedPaths.remove(state.url.path) != nil { checkedPaths.insert(newPath) }
            reload()
            delegate?.fileListView(self, didRenamePaths: [(state.url.path, newPath)])
            if let idx = entries.firstIndex(where: { $0.url.path == newPath }) {
                if checkboxSelectionEnabled {
                    focusedPath = newPath
                    syncSelection(notify: true)
                } else {
                    tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
                }
                tableView.scrollRowToVisible(idx)
            }
        } else {
            tableView.reloadData()
            NSSound.beep()
        }
    }

    private func cancelInlineRename() {
        guard let state = renameState else { return }
        renameState = nil
        state.field.removeFromSuperview()
        state.cell.nameLabel.isHidden = false
        reload()
        window?.makeFirstResponder(tableView)
    }

    @objc func trashSelected() {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = urls.count == 1
            ? L10n.fmt("确定将“%@”移到废纸篓吗？", String(urls[0].lastPathComponent))
            : L10n.fmt("确定将 %@ 个项目移到废纸篓吗？", String(urls.count))
        alert.informativeText = "所选文件或目录将被移入废纸篓，可从废纸篓恢复。".localized
        alert.addButton(withTitle: "取消".localized)
        alert.addButton(withTitle: "移到废纸篓".localized)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        let ok = Store.shared.trash(urls)
        reload()
        if !ok { showError("无法移到废纸篓".localized, "部分项目未能删除，请检查文件权限。".localized) }
    }

    /// 拖入 Dock 废纸篓后由拖拽源完成落盘：复用统一废纸篓通道（含撤销记录与进度提示）
    private func trashDraggedItems(_ urls: [URL]) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !urls.isEmpty else { return }
            let ok = Store.shared.trash(urls)
            self.reload()
            if !ok { self.showError("无法移到废纸篓".localized, "部分项目未能删除，请检查文件权限。".localized) }
        }
    }

    @objc private func copyPath() {
        guard let url = targetURLs().first else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    @objc private func copyDirectoryPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(directoryURL.path, forType: .string)
    }

    @objc private func revealDirectory() {
        NSWorkspace.shared.activateFileViewerSelecting([directoryURL])
    }

    // MARK: - 复制 / 粘贴文件项

    private func clipboardFileURLs() -> [URL] {
        let pb = NSPasteboard.general
        var urls: [URL] = []
        for item in pb.pasteboardItems ?? [] {
            if let str = item.string(forType: .fileURL), let url = URL(string: str), url.isFileURL {
                urls.append(url)
            }
        }
        return urls
    }

    @objc private func copySelected() {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        let items = urls.map { url -> NSPasteboardItem in
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            return item
        }
        pb.writeObjects(items)
    }

    @objc private func pasteHere() {
        guard !isExternalMode else { return }
        let urls = clipboardFileURLs()
        guard !urls.isEmpty else { return }
        let failures = Store.shared.copy(urls: urls, into: directoryURL)
        reload()
        if !failures.isEmpty {
            showError("粘贴失败".localized, L10n.fmt("%@ 个项目未能粘贴到“%@”。", String(failures.count), String(directoryURL.lastPathComponent)))
        }
    }

    // MARK: - 压缩 / 解压缩 / 终端

    @discardableResult
    private func runTool(_ path: String, _ arguments: [String], workingDirectory: URL? = nil) -> (Bool, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        if let dir = workingDirectory { proc.currentDirectoryURL = dir }
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let msg = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (proc.terminationStatus == 0, msg)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    private func uniqueURL(for preferred: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: preferred.path) { return preferred }
        let base = preferred.deletingPathExtension().lastPathComponent
        let ext = preferred.pathExtension
        for i in 2...999 {
            let name = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
            let candidate = preferred.deletingLastPathComponent().appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return preferred
    }

    @objc private func compressSelected() {
        let urls = targetURLs()
        guard !urls.isEmpty else { return }
        let fm = FileManager.default
        let zipURL = uniqueURL(for: urls.count == 1
            ? urls[0].appendingPathExtension("zip")
            : directoryURL.appendingPathComponent("归档.zip".localized))

        OperationProgressCenter.shared.begin()
        if urls.count == 1 {
            OperationProgressCenter.shared.step(.compress, index: 1, total: 1, name: urls[0].lastPathComponent)
            let (ok, msg) = runTool("/usr/bin/ditto",
                                    ["-c", "-k", "--sequesterRsrc", "--keepParent", urls[0].path, zipURL.path])
            if !ok {
                OperationProgressCenter.shared.cancel()
                showError("压缩失败".localized, msg)
                return
            }
        } else {
            let tmp = fm.temporaryDirectory.appendingPathComponent("zhige-archive-" + UUID().uuidString, isDirectory: true)
            do {
                try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
                for (index, url) in urls.enumerated() {
                    OperationProgressCenter.shared.step(.compress, index: index + 1, total: urls.count, name: url.lastPathComponent)
                    let (ok, msg) = runTool("/usr/bin/ditto", [url.path, tmp.appendingPathComponent(url.lastPathComponent).path])
                    if !ok { throw NSError(domain: "Archive", code: 1, userInfo: [NSLocalizedDescriptionKey: msg]) }
                }
                OperationProgressCenter.shared.step(.compress, index: urls.count, total: urls.count, name: nil)
                let (ok, msg) = runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", ".", zipURL.path],
                                        workingDirectory: tmp)
                if !ok { throw NSError(domain: "Archive", code: 1, userInfo: [NSLocalizedDescriptionKey: msg]) }
            } catch {
                OperationProgressCenter.shared.cancel()
                showError("压缩失败".localized, error.localizedDescription)
                try? fm.removeItem(at: tmp)
                return
            }
            try? fm.removeItem(at: tmp)
        }
        OperationLog.shared.record(.compress, sources: urls, destination: zipURL)
        FolderSizeCache.shared.invalidate(directoryURL.path)
        OperationProgressCenter.shared.finish(message: L10n.fmt("已压缩为“%@”", String(zipURL.lastPathComponent)))
        reload()
        _ = selectAndScroll(to: zipURL)
    }

    @objc private func extractSelected() {
        let archives = targetURLs().filter { ArchiveBrowser.isArchive($0) }
        guard !archives.isEmpty else { return }
        let fm = FileManager.default
        OperationProgressCenter.shared.begin()
        var succeeded = 0
        var failed = 0
        for (index, archive) in archives.enumerated() {
            OperationProgressCenter.shared.step(.extract, index: index + 1, total: archives.count, name: archive.lastPathComponent)
            let dest = uniqueURL(for: archive.deletingPathExtension())
            do {
                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                let ext = archive.pathExtension.lowercased()
                let result = ext == "zip"
                    ? runTool("/usr/bin/ditto", ["-x", "-k", archive.path, dest.path])
                    : runTool("/usr/bin/tar", ["-xf", archive.path, "-C", dest.path])
                if result.0 {
                    OperationLog.shared.record(.extract, sources: [archive], destination: dest)
                    succeeded += 1
                } else {
                    try? fm.removeItem(at: dest)
                    NSWorkspace.shared.open(archive)
                    OperationLog.shared.record(.extract, sources: [archive], destination: dest, succeeded: false)
                    failed += 1
                    OperationProgressCenter.shared.cancel()
                    showError("无法解压缩".localized, L10n.fmt("%@：%@\n已交给系统默认应用尝试打开。", String(archive.lastPathComponent), String(result.1)))
                }
            } catch {
                OperationLog.shared.record(.extract, sources: [archive], succeeded: false)
                failed += 1
                OperationProgressCenter.shared.cancel()
                showError("解压缩失败".localized, error.localizedDescription)
                break
            }
        }
        FolderSizeCache.shared.invalidate(directoryURL.path)
        OperationProgressCenter.shared.finish(.extract, succeeded: succeeded, failed: failed,
                                              singleName: archives.count == 1 ? archives[0].lastPathComponent : nil)
        reload()
    }

    @objc private func openTerminalHere() {
        let dir = terminalDirectory()
        let (ok, msg) = runTool("/usr/bin/open", ["-a", "Terminal", dir.path])
        if !ok { showError("无法打开终端".localized, msg) }
    }

    private func showError(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message.isEmpty ? "请检查文件权限或格式。".localized : message
        alert.addButton(withTitle: "确定".localized)
        alert.runModal()
    }
}
