import AppKit
import UniformTypeIdentifiers

/// 虚拟选集卡片：登记跨目录文件的路径引用，不移动、不复制原文件。
/// 与「待放置」分工：待放置解决「准备搬到哪里」，虚拟选集解决「这些文件属于同一件事」。

protocol CollectionCardDelegate: AnyObject {
    func collectionCardDidChange(_ view: CollectionCardView)
    func collectionCardDidMove(_ view: CollectionCardView)
    func collectionCard(_ view: CollectionCardView, revealInCanvas url: URL)
    func collectionCardDidRequestDelete(_ view: CollectionCardView)
    func collectionCardDidRequestMinimize(_ view: CollectionCardView)
    func collectionCardDidRequestMaximize(_ view: CollectionCardView)
    func collectionCardDidRequestRestore(_ view: CollectionCardView)
    func collectionCard(_ view: CollectionCardView, didEditNote text: String, colorHex: String)
    func collectionCardNote(for id: UUID) -> (text: String, colorHex: String)
    func collectionCard(_ view: CollectionCardView, didSelectItem item: CollectionItem?)
    func collectionCard(_ view: CollectionCardView, didRequestRevealSourceFor item: CollectionItem)
    func collectionCardDidToggleSourceRelations(_ view: CollectionCardView)
    func collectionCardIsSourceRelationShown(_ view: CollectionCardView) -> Bool
    func collectionCard(_ view: CollectionCardView, didRemoveItems items: [CollectionItem])
    func collectionCard(_ view: CollectionCardView, didRequestTrashItems items: [CollectionItem])
}

private func collectionSoftFill(for colors: ThemeColors, alpha: CGFloat) -> NSColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    (colors.card.usingColorSpace(.deviceRGB) ?? colors.card).getRed(&r, green: &g, blue: &b, alpha: &a)
    let dark = (r * 0.299 + g * 0.587 + b * 0.114) < 0.45
    return (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? alpha : alpha * 0.55)
}

private func collectionIsDark(_ colors: ThemeColors) -> Bool {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    (colors.card.usingColorSpace(.deviceRGB) ?? colors.card).getRed(&r, green: &g, blue: &b, alpha: &a)
    return (r * 0.299 + g * 0.587 + b * 0.114) < 0.45
}

/// 来源路径只显示末两级目录，避免长绝对路径破坏卡片的留白节奏
private func shortSourceDirectory(_ path: String) -> String {
    if path == "/" { return "Macintosh HD" }
    let comps = path.split(separator: "/").map(String.init)
    guard !comps.isEmpty else { return path }
    return comps.suffix(2).joined(separator: " / ")
}

private final class CollectionPillButton: NSButton {
    var fillColor: NSColor = .clear { didSet { needsDisplay = true } }
    var pillRadius: CGFloat = 5

    override func draw(_ dirtyRect: NSRect) {
        if fillColor.alphaComponent > 0 {
            fillColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                         xRadius: pillRadius, yRadius: pillRadius).fill()
        }
        super.draw(dirtyRect)
    }
}

final class CollectionCardView: NSView,
                                NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    weak var delegate: CollectionCardDelegate?

    static let defaultWidth: CGFloat = 380
    static let headerHeight: CGFloat = 40
    private let tableRowInset: CGFloat = 16
    private let compactRowHeight: CGFloat = 44
    private let thumbRowHeight: CGFloat = 62
    private let maxBodyHeight: CGFloat = 320
    private let emptyBodyHeight: CGFloat = 74

    var collection: VirtualCollection {
        didSet { refreshUI() }
    }
    var colors: ThemeColors = Formatters.colorForTheme(.light, palette: .paper, style: .classic) {
        didSet { applyButtonStyles(); needsDisplay = true; tableView.reloadData() }
    }
    var accent: NSColor = Palette.color(0) {
        didSet { applyButtonStyles(); needsDisplay = true; tableView.reloadData() }
    }
    var noteText: String = "" { didSet { syncNoteBar(); needsLayout = true; needsDisplay = true } }
    var noteColorHex: String = "" { didSet { syncNoteBar(); needsDisplay = true } }
    var cardWidth: CGFloat = defaultWidth
    var maximizedSize: NSSize?
    /// 最大化 / 还原动画期间：按当前 bounds 重排内容，不强行把 frame 拉回目标尺寸
    var suppressFrameAutosize = false

    private let closeButton = NSButton()
    private let minimizeButton = NSButton()
    private let maximizeButton = NSButton()
    private let restoreButton = NSButton()
    private let noteButton = NSButton()
    private let thumbnailButton = NSButton()
    private let filterButton = NSButton()
    private let nameEditor = NSTextField(frame: .zero)
    private let noteBar = CardNoteBarView()
    private let scrollView = NSScrollView()
    private let tableView = CollectionTableView()
    private let divider = NSView()
    private let dropPreview = DropPreviewView()
    private var dropHighlight = false
    private var dragStartWindow: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var dragMoved = false
    private var titleRect: NSRect = .zero

    private var rowHeight: CGFloat { collection.thumbnailMode ? thumbRowHeight : compactRowHeight }
    private var visibleItems: [CollectionItem] {
        var items = collection.items
        switch collection.filterStatus {
        case .valid: items = items.filter(\.exists)
        case .missing: items = items.filter { !$0.exists }
        case .all: break
        }
        if let ext = collection.filterExtension.isEmpty ? nil : collection.filterExtension.lowercased() {
            items = items.filter { ($0.url.pathExtension as NSString).lowercased == ext }
        }
        if let name = collection.filterName.isEmpty ? nil : collection.filterName.lowercased() {
            items = items.filter { $0.name.lowercased().contains(name) || $0.sourcePath.lowercased().contains(name) }
        }
        return items
    }
    private var filterActive: Bool {
        collection.filterStatus != .all || !collection.filterExtension.isEmpty || !collection.filterName.isEmpty
    }

    var contentHeight: CGFloat {
        let body: CGFloat
        if collection.items.isEmpty { body = emptyBodyHeight }
        else { body = min(maxBodyHeight, CGFloat(visibleItems.count) * rowHeight + 16) }
        return Self.headerHeight + 1 + body + (noteText.isEmpty ? 0 : CardNoteBarView.barHeight)
    }
    var desiredHeight: CGFloat { maximizedSize?.height ?? contentHeight }

    override var isFlipped: Bool { true }

    init(collection: VirtualCollection) {
        self.collection = collection
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        registerForDraggedTypes([.fileURL, .string])

        // 与 CardHeaderView 一致：左侧关闭、最小化、最大化/还原
        Self.configure(closeButton, toolTip: "关闭选集".localized, symbol: nil, fallback: "✕")
        closeButton.font = AppFonts.font(12)
        Self.configure(minimizeButton, toolTip: "最小化此卡片为图标".localized, symbol: "minus", fallback: "—")
        Self.configure(maximizeButton, toolTip: "最大化此卡片".localized, symbol: "square", fallback: "□")
        Self.configure(restoreButton, toolTip: "恢复卡片".localized, symbol: "square", fallback: "□")
        restoreButton.isHidden = true

        // 右侧：便签、切换缩略图、筛选
        Self.configure(noteButton, toolTip: "卡片便签…".localized, symbol: "note.text", fallback: "✎")
        noteButton.identifier = CardNoteEditor.noteButtonIdentifier
        Self.configure(thumbnailButton, toolTip: "切换为缩略图".localized, symbol: "square.grid.2x2", fallback: "▦")
        Self.configure(filterButton, toolTip: "按类型筛选".localized,
                       symbol: "line.3.horizontal.decrease", fallback: "筛选")

        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        minimizeButton.target = self
        minimizeButton.action = #selector(minimizeTapped)
        maximizeButton.target = self
        maximizeButton.action = #selector(maximizeTapped)
        restoreButton.target = self
        restoreButton.action = #selector(restoreTapped)
        noteButton.target = self
        noteButton.action = #selector(editNote)
        thumbnailButton.target = self
        thumbnailButton.action = #selector(toggleThumbnailMode)
        filterButton.target = self
        filterButton.action = #selector(showFilterMenu)

        nameEditor.isHidden = true
        nameEditor.isEditable = true
        nameEditor.isSelectable = true
        nameEditor.isBezeled = true
        nameEditor.drawsBackground = true
        nameEditor.font = AppFonts.font(12.5, weight: .semibold)
        nameEditor.bezelStyle = .roundedBezel
        nameEditor.focusRingType = .default
        nameEditor.lineBreakMode = .byTruncatingTail
        nameEditor.cell?.usesSingleLineMode = true
        nameEditor.cell?.isScrollable = true
        nameEditor.cell?.wraps = false
        nameEditor.delegate = self
        nameEditor.target = self
        nameEditor.action = #selector(commitNameEditing)

        noteBar.onTapped = { [weak self] in self?.editNote() }

        for v in [closeButton, minimizeButton, maximizeButton, restoreButton,
                  noteButton, thumbnailButton, filterButton, nameEditor, noteBar, divider] {
            addSubview(v)
        }
        dropPreview.isHidden = true
        addSubview(dropPreview)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "CollectionColumn"))
        column.resizingMask = []
        column.width = Self.defaultWidth - 2 - tableRowInset * 2
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.dataSource = self
        tableView.delegate = self
        tableView.headerView = nil
        tableView.gridStyleMask = []
        tableView.rowHeight = rowHeight
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.target = self
        tableView.doubleAction = #selector(openSelected)
        tableView.onQuickLook = { [weak self] in self?.quickLookSelected() }

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        scrollView.drawsBackground = false
        addSubview(scrollView)

        divider.wantsLayer = true
        applyButtonStyles()
        refreshUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func configure(_ button: NSButton, toolTip: String, symbol: String?, fallback: String) {
        button.bezelStyle = .inline
        button.isBordered = false
        button.toolTip = toolTip
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = .secondaryLabelColor
        button.title = ""
        button.wantsLayer = true
        button.layer?.cornerRadius = 5
        if let symbol, let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip) {
            button.image = sym
        } else {
            button.title = fallback
            button.font = AppFonts.font(11)
        }
    }

    private func applyButtonStyles() {
        let secondary = colors.secondary
        for btn in [closeButton, minimizeButton, maximizeButton, restoreButton, noteButton] {
            btn.contentTintColor = secondary
        }
        noteButton.layer?.backgroundColor = noteText.isEmpty
            ? NSColor.clear.cgColor : accent.withAlphaComponent(0.16).cgColor
        noteButton.contentTintColor = noteText.isEmpty ? secondary : accent
        let thumbActive = collection.thumbnailMode
        thumbnailButton.contentTintColor = thumbActive ? accent : secondary
        thumbnailButton.layer?.backgroundColor = thumbActive
            ? accent.withAlphaComponent(0.16).cgColor : NSColor.clear.cgColor
        let symbol = thumbActive ? "list.bullet" : "square.grid.2x2"
        let tip = thumbActive ? "切换为列表".localized : "切换为缩略图".localized
        thumbnailButton.toolTip = tip
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) {
            thumbnailButton.image = sym
        }
        filterButton.contentTintColor = filterActive ? accent : secondary
        filterButton.layer?.backgroundColor = filterActive
            ? accent.withAlphaComponent(0.16).cgColor : NSColor.clear.cgColor
    }

    override func layout() {
        super.layout()
        let w = suppressFrameAutosize ? bounds.width : cardWidth
        let h = suppressFrameAutosize ? bounds.height : desiredHeight
        if !suppressFrameAutosize && (abs(frame.width - w) > 0.5 || abs(frame.height - h) > 0.5) {
            frame.size = NSSize(width: w, height: h)
        }
        let btnY = (Self.headerHeight - 22) / 2
        closeButton.frame = NSRect(x: 8, y: btnY, width: 22, height: 22)
        minimizeButton.frame = NSRect(x: 34, y: btnY, width: 20, height: 22)
        maximizeButton.frame = NSRect(x: 58, y: btnY, width: 22, height: 22)
        restoreButton.frame = NSRect(x: 58, y: btnY, width: 22, height: 22)

        filterButton.frame = NSRect(x: bounds.width - 6 - 24, y: 8, width: 24, height: 24)
        thumbnailButton.frame = NSRect(x: filterButton.frame.minX - 2 - 22, y: btnY, width: 22, height: 22)
        noteButton.frame = NSRect(x: thumbnailButton.frame.minX - 2 - 22, y: btnY, width: 22, height: 22)
        let titleStart: CGFloat = 84
        let titleEnd: CGFloat = noteButton.frame.minX - 8
        titleRect = NSRect(x: titleStart, y: 6, width: max(40, titleEnd - titleStart), height: 28)
        if !nameEditor.isHidden {
            nameEditor.frame = NSRect(x: titleStart, y: btnY - 1,
                                      width: max(60, titleRect.width), height: 24)
        }

        let noteH: CGFloat = noteText.isEmpty ? 0 : CardNoteBarView.barHeight
        let bodyH = max(0, h - Self.headerHeight - 1 - noteH)
        scrollView.isHidden = bodyH <= 0
        scrollView.frame = NSRect(x: 1, y: Self.headerHeight + 1,
                                  width: max(1, w - 2), height: bodyH)
        divider.isHidden = false
        divider.frame = NSRect(x: 0, y: Self.headerHeight, width: w, height: 1)
        noteBar.isHidden = noteText.isEmpty
        noteBar.frame = NSRect(x: 0, y: h - noteH, width: w, height: noteH)
        noteBar.text = noteText
        noteBar.colors = colors
        noteBar.accent = noteColorHex.isEmpty ? accent : (colorFromHex(noteColorHex) ?? accent)

        if tableView.rowHeight != rowHeight { tableView.rowHeight = rowHeight }
        let colWidth = max(1, scrollView.bounds.width)
        let wantedColumn = max(1, colWidth - tableRowInset * 2)
        if let col = tableView.tableColumns.first, abs(col.width - wantedColumn) > 0.5 {
            col.width = wantedColumn
        }
        let tableFrame = NSRect(x: 0, y: 0, width: colWidth,
                                height: max(1, CGFloat(visibleItems.count) * rowHeight))
        if tableView.frame != tableFrame {
            tableView.frame = tableFrame
            tableView.noteNumberOfRowsChanged()
        }
        scrollView.hasVerticalScroller = visibleItems.count > 7 && bodyH < CGFloat(visibleItems.count) * rowHeight
        if !dropPreview.isHidden {
            dropPreview.frame = NSRect(x: (w - dropPreview.frame.width) / 2,
                                       y: Self.headerHeight + 8,
                                       width: dropPreview.frame.width,
                                       height: dropPreview.frame.height)
        }
        needsDisplay = true
    }

    private func refreshUI() {
        tableView.reloadData()
        applyButtonStyles()
        syncMaximizeState()
        needsLayout = true
    }

    /// 与普通卡片一致：最大化后隐藏绿色最大化按钮、显示还原按钮，二者同位重叠
    private func syncMaximizeState() {
        let maximized = collection.maximized
        maximizeButton.isHidden = maximized
        restoreButton.isHidden = !maximized
    }

    private func syncNoteBar() {
        noteBar.text = noteText
        noteBar.accent = noteColorHex.isEmpty ? accent : (colorFromHex(noteColorHex) ?? accent)
        applyButtonStyles()
    }

    // MARK: - 标题栏交互：拖动卡片位置、双击标题改名

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard p.y <= Self.headerHeight, titleRect.contains(p) else { return }
        if event.clickCount == 2 {
            beginNameEditing()
            return
        }
        // 最大化期间不参与拖动，避免把全幅位置写回普通坐标
        guard !collection.maximized else { return }
        dragStartWindow = event.locationInWindow
        dragStartOrigin = frame.origin
        dragMoved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartWindow, let origin = dragStartOrigin, let superview else { return }
        let cur = event.locationInWindow
        if !dragMoved {
            guard abs(cur.x - start.x) > 2 || abs(cur.y - start.y) > 2 else { return }
            dragMoved = true
        }
        // 窗口坐标 y 向上，卡片逻辑坐标 y 向下：向上拖动减小 y，向下拖动增大 y
        let scale = superview.bounds.width > 0 ? superview.bounds.width / max(1, superview.frame.width) : 1
        frame.origin = NSPoint(x: origin.x + (cur.x - start.x) / scale,
                               y: origin.y - (cur.y - start.y) / scale)
        delegate?.collectionCardDidMove(self)
    }

    override func mouseUp(with event: NSEvent) {
        if dragStartWindow != nil {
            let moved = dragMoved
            dragStartWindow = nil
            dragStartOrigin = nil
            dragMoved = false
            if moved {
                collection.x = Double(frame.origin.x)
                collection.y = Double(frame.origin.y)
                delegate?.collectionCardDidChange(self)
            }
        }
        super.mouseUp(with: event)
    }

    private func beginNameEditing() {
        guard let delegate else { return }
        let note = delegate.collectionCardNote(for: collection.id)
        if noteText.isEmpty && noteColorHex.isEmpty {
            noteText = note.text
            noteColorHex = note.colorHex
        }
        nameEditor.textColor = colors.primary
        nameEditor.backgroundColor = colors.cardHeader
        nameEditor.stringValue = collection.name
        nameEditor.isHidden = false
        needsLayout = true
        needsDisplay = true
        // 先完成布局再取焦点：编辑框以零尺寸成为第一响应者会被系统立即结束编辑
        layoutSubtreeIfNeeded()
        guard let window else { return }
        window.makeFirstResponder(nameEditor)
        // 直接设置全选范围：selectText(_:) 在 macOS 26 上会拉起系统文本操作浮条并让编辑框退焦
        if let editor = nameEditor.currentEditor() {
            editor.selectedRange = NSRange(location: 0, length: (nameEditor.stringValue as NSString).length)
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitNameEditing()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelNameEditing()
            return true
        }
        return false
    }

    @objc private func commitNameEditing() {
        guard !nameEditor.isHidden else { return }
        let trimmed = nameEditor.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        endNameEditing()
        if !trimmed.isEmpty, trimmed != collection.name {
            collection.name = trimmed
            delegate?.collectionCardDidChange(self)
        }
    }

    private func cancelNameEditing() {
        guard !nameEditor.isHidden else { return }
        endNameEditing()
    }

    /// 收起编辑框并交还焦点；先标记隐藏，避免退焦触发的结束编辑回调重入
    private func endNameEditing() {
        nameEditor.isHidden = true
        if nameEditor.currentEditor() != nil {
            window?.makeFirstResponder(nil)
        }
        needsDisplay = true
        needsLayout = true
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = 10
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1),
                                   xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.set()
        colors.card.setFill()
        outline.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        colors.cardHeader.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: Self.headerHeight).fill()
        if dropHighlight {
            accent.withAlphaComponent(0.10).setFill()
            bounds.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        (dropHighlight ? accent.withAlphaComponent(0.95) : accent.withAlphaComponent(0.92)).setStroke()
        outline.lineWidth = dropHighlight ? 2.5 : 1.6
        outline.stroke()
        capsuleBorderColor(for: colors, strong: true).setFill()
        NSRect(x: 0, y: Self.headerHeight, width: bounds.width, height: 1).fill()

        // 与普通卡片一致的居中「图标 + 名称 + 条目数与来源数」标题区
        let title = (collection.name.isEmpty ? "虚拟选集".localized : collection.name) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(13, weight: .semibold),
            .foregroundColor: colors.primary
        ]
        let countAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(10.5),
            .foregroundColor: colors.secondary
        ]
        let itemCount = collection.items.count
        let sourceCount = Set(collection.items.map(\.sourceDirectory)).count
        let available = max(60, titleRect.width - 16)
        let fullCount = L10n.fmt("%@ 项 · %@ 个来源", String(itemCount), String(sourceCount)) as NSString
        let shortCount = L10n.fmt("%@ 项 · %@ 源", String(itemCount), String(sourceCount)) as NSString
        let plainCount = L10n.fmt("%@ 项", String(itemCount)) as NSString
        let countCandidates = [fullCount, shortCount, plainCount]
        let count = countCandidates.first {
            $0.size(withAttributes: countAttrs).width <= available * 0.50
        } ?? plainCount
        let cw = count.size(withAttributes: countAttrs).width
        let maxTitleW = max(36, available - 16 - 6 - 8 - cw)
        var displayTitle = title
        var titleWidth = displayTitle.size(withAttributes: attrs).width
        if titleWidth > maxTitleW {
            var lo = 0, hi = title.length
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                let candidate = title.substring(to: mid) + "…"
                if (candidate as NSString).size(withAttributes: attrs).width <= maxTitleW { lo = mid }
                else { hi = mid - 1 }
            }
            displayTitle = (title.substring(to: lo) + "…") as NSString
            titleWidth = displayTitle.size(withAttributes: attrs).width
        }
        let totalW: CGFloat = 16 + 6 + titleWidth + 8 + cw
        let startX = titleRect.midX - totalW / 2
        let iconRect = NSRect(x: startX, y: 10, width: 16, height: 16)
        accent.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: iconRect, xRadius: 4, yRadius: 4).fill()
        if let icon = NSImage(systemSymbolName: "square.stack", accessibilityDescription: "虚拟选集".localized) {
            let tinted = icon.copy() as? NSImage
            tinted?.isTemplate = true
            accent.setFill()
            tinted?.draw(in: iconRect.insetBy(dx: 2.5, dy: 2.5))
        }
        if nameEditor.isHidden {
            displayTitle.draw(in: NSRect(x: iconRect.maxX + 6, y: 9.5, width: titleWidth + 2, height: 18),
                              withAttributes: attrs)
            count.draw(in: NSRect(x: iconRect.maxX + 6 + titleWidth + 8, y: 10.5, width: cw + 4, height: 16),
                       withAttributes: countAttrs)
        }

        if collection.items.isEmpty && !collection.collapsed {
            let hint = "将文件拖入此处，仅加入选集，不移动原文件".localized
            let hintAttrs: [NSAttributedString.Key: Any] = [
                .font: AppFonts.font(10.5),
                .foregroundColor: colors.secondary
            ]
            let hintW = (hint as NSString).size(withAttributes: hintAttrs).width
            hint.draw(at: NSPoint(x: (bounds.width - hintW) / 2,
                                  y: Self.headerHeight + (emptyBodyHeight - 13) / 2),
                      withAttributes: hintAttrs)
        }
    }

    // MARK: - 标题栏按钮动作

    @objc private func closeTapped() { delegate?.collectionCardDidRequestDelete(self) }
    @objc private func minimizeTapped() { delegate?.collectionCardDidRequestMinimize(self) }
    @objc private func maximizeTapped() { delegate?.collectionCardDidRequestMaximize(self) }
    @objc private func restoreTapped() { delegate?.collectionCardDidRequestRestore(self) }

    @objc private func editNote() {
        guard let delegate else { return }
        let note = delegate.collectionCardNote(for: collection.id)
        noteText = note.text
        noteColorHex = note.colorHex
        CardNoteEditor.shared.show(from: noteButton, text: noteText, colorHex: noteColorHex) { [weak self] text, hex in
            guard let self else { return }
            self.noteText = text
            self.noteColorHex = hex
            self.delegate?.collectionCard(self, didEditNote: text, colorHex: hex)
        }
    }

    @objc private func toggleThumbnailMode() {
        collection.thumbnailMode.toggle()
        delegate?.collectionCardDidChange(self)
    }

    @objc private func showFilterMenu() {
        let menu = NSMenu()
        func add(_ title: String, status: CollectionFilterStatus, ext: String = "", name: String = "", checked: Bool) {
            let item = NSMenuItem(title: title, action: #selector(applyFilter(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = ["status": status.rawValue, "ext": ext, "name": name]
            item.state = checked ? .on : .off
            menu.addItem(item)
        }
        add(L10n.fmt("全部 (%@)", String(collection.items.count)), status: .all, checked: !filterActive)
        let nameItem = NSMenuItem(title: "按名称筛选…".localized, action: #selector(promptNameFilter), keyEquivalent: "")
        nameItem.target = self
        menu.addItem(nameItem)
        menu.addItem(NSMenuItem.separator())

        let valid = collection.items.filter(\.exists).count
        add(L10n.fmt("仅有效 (%@)", String(valid)), status: .valid,
            checked: collection.filterStatus == .valid && collection.filterExtension.isEmpty && collection.filterName.isEmpty)
        add(L10n.fmt("仅失效 (%@)", String(collection.items.count - valid)), status: .missing,
            checked: collection.filterStatus == .missing && collection.filterExtension.isEmpty && collection.filterName.isEmpty)

        var extCounts: [String: Int] = [:]
        for item in collection.items {
            let ext = item.url.pathExtension.lowercased()
            if !ext.isEmpty { extCounts[ext, default: 0] += 1 }
        }
        if !extCounts.isEmpty {
            menu.addItem(NSMenuItem.separator())
            for (ext, count) in extCounts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).prefix(10) {
                add("\(ext) (\(count))", status: .all, ext: ext, checked: collection.filterExtension == ext)
            }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: filterButton.bounds.maxX - 150, y: filterButton.bounds.minY - 4),
                   in: filterButton)
    }

    @objc private func applyFilter(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: String],
              let status = CollectionFilterStatus(rawValue: info["status"] ?? "") else { return }
        collection.filterStatus = status
        collection.filterExtension = info["ext"] ?? ""
        collection.filterName = ""
        delegate?.collectionCardDidChange(self)
    }

    @objc private func promptNameFilter() {
        let alert = NSAlert()
        alert.messageText = "按名称筛选选集".localized
        alert.informativeText = "留空则取消名称筛选。".localized
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = collection.filterName
        alert.accessoryView = field
        alert.addButton(withTitle: "确定".localized)
        alert.addButton(withTitle: "取消".localized)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        collection.filterName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        collection.filterStatus = .all
        collection.filterExtension = ""
        delegate?.collectionCardDidChange(self)
    }

    // MARK: - 表格数据与条目动作

    private func selectedItems() -> [CollectionItem] {
        tableView.selectedRowIndexes.compactMap { row in
            row < visibleItems.count ? visibleItems[row] : nil
        }
    }

    @objc private func removeSelected() {
        let items = selectedItems()
        guard !items.isEmpty else { return }
        delegate?.collectionCard(self, didRemoveItems: items)
    }

    @objc private func trashSelected() {
        let items = selectedItems().filter(\.exists)
        guard !items.isEmpty else { return }
        delegate?.collectionCard(self, didRequestTrashItems: items)
    }

    @objc private func openSelected() {
        let urls = selectedItems().filter(\.exists).map(\.url)
        guard !urls.isEmpty else { return }
        for url in urls { NSWorkspace.shared.open(url) }
    }

    @objc private func quickLookSelected() {
        let selected = selectedItems().filter(\.exists).map(\.url)
        let urls = selected.isEmpty ? visibleItems.filter(\.exists).map(\.url) : selected
        guard !urls.isEmpty else { return }
        QuickLookCenter.shared.present(urls, toggle: true)
    }

    @objc private func revealSelectedInFinder() {
        let urls = selectedItems().filter(\.exists).map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func revealSelectedInCanvas() {
        guard let item = selectedItems().first else { return }
        delegate?.collectionCard(self, didRequestRevealSourceFor: item)
    }

    @objc private func toggleSourceRelations() {
        delegate?.collectionCardDidToggleSourceRelations(self)
    }

    @objc private func shareSelected() {
        let sel = selectedItems()
        let valid = sel.filter(\.exists)
        guard !valid.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "无法分享".localized
            alert.informativeText = "所选条目的原位置已失效。".localized
            alert.addButton(withTitle: "确定".localized)
            alert.runModal()
            return
        }
        let skipped = sel.count - valid.count
        if skipped > 0 {
            let alert = NSAlert()
            alert.messageText = "分享选集条目".localized
            alert.informativeText = L10n.fmt("有 %@ 项原位置已失效，将跳过这些项目。", String(skipped))
            alert.addButton(withTitle: "继续".localized)
            alert.addButton(withTitle: "取消".localized)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        ShareSupport.share(urls: valid.map(\.url), from: tableView)
    }

    // MARK: - 右键菜单（整张卡片可用，含重命名入口）

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let row = p.y > Self.headerHeight ? tableView.row(at: tableView.convert(p, from: self)) : -1
        if row >= 0, row < visibleItems.count, !tableView.selectedRowIndexes.contains(row) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        let sel = selectedItems()
        let validCount = sel.filter(\.exists).count
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ enabled: Bool) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            menu.addItem(item)
        }
        if !sel.isEmpty {
            add("打开".localized, #selector(openSelected), validCount > 0)
            add("快速查看".localized, #selector(quickLookSelected), validCount > 0)
            add(sel.count > 1 ? L10n.fmt("打包并分享 %@ 项…", String(sel.count)) : "打包分享…".localized,
                #selector(shareSelected), validCount > 0)
            add("在 Finder 中显示".localized, #selector(revealSelectedInFinder), validCount > 0)
            add("在来源卡片中显示".localized, #selector(revealSelectedInCanvas), sel.count == 1)
            if sel.count == 1 {
                let shown = delegate?.collectionCardIsSourceRelationShown(self) ?? false
                add(shown ? "隐藏来源关系".localized : "显示来源关系".localized,
                    #selector(toggleSourceRelations), true)
            }
            add("从选集移除".localized, #selector(removeSelected), true)
            add("移到废纸篓…".localized, #selector(trashSelected), validCount > 0)
            menu.addItem(NSMenuItem.separator())
        }
        add("重命名选集…".localized, #selector(renameFromMenu), true)
        add("导出清单…".localized, #selector(exportManifest), true)
        add("卡片便签…".localized, #selector(editNote), true)
        menu.addItem(NSMenuItem.separator())
        add("删除选集…".localized, #selector(closeTapped), true)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func renameFromMenu() {
        // 菜单跟踪循环结束、右键事件完全收尾后再取焦点，否则编辑框会随菜单关闭立即失焦
        DispatchQueue.main.async { [weak self] in
            self?.beginNameEditing()
        }
    }

    // MARK: - 导出清单

    @objc private func exportManifest() {
        let panel = NSSavePanel()
        panel.title = "导出选集清单".localized
        let suffix = "清单".localized
        panel.nameFieldStringValue = "\(collection.name)-\(suffix).md"
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md")].compactMap { $0 }
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        let text = manifestText()
        do {
            try text.write(to: dest, atomically: true, encoding: .utf8)
        } catch {
            let alert = NSAlert()
            alert.messageText = "导出清单失败".localized
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "确定".localized)
            alert.runModal()
        }
    }

    private func manifestText() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let total = collection.items.count
        let valid = collection.items.filter(\.exists).count
        let missing = total - valid
        var lines: [String] = []
        lines.append("# \(collection.name)")
        lines.append("")
        lines.append("\("导出时间".localized)：\(fmt.string(from: Date()))")
        lines.append("\("条目数".localized)：\(total)（\("有效".localized) \(valid)，\("失效".localized) \(missing)）")
        if !noteText.isEmpty {
            lines.append("\("卡片便签".localized)：\(noteText.replacingOccurrences(of: "\n", with: " "))")
        }
        lines.append("")
        lines.append("| \("状态".localized) | \("名称".localized) | \("原路径".localized) |")
        lines.append("| --- | --- | --- |")
        for item in collection.items {
            let status = item.exists ? "有效".localized : "失效".localized
            let name = item.name.replacingOccurrences(of: "|", with: "\\|")
            let path = item.sourcePath.replacingOccurrences(of: "|", with: "\\|")
            lines.append("| \(status) | \(name) | `\(path)` |")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func numberOfRows(in tableView: NSTableView) -> Int { visibleItems.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        delegate?.collectionCard(self, didSelectItem: selectedItems().first)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < visibleItems.count else { return nil }
        let item = visibleItems[row]
        let id = NSUserInterfaceItemIdentifier(rawValue: "CollectionRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? CollectionRowView) ?? {
            let c = CollectionRowView(frame: .zero)
            c.identifier = id
            c.onRemove = { [weak self] in
                guard let self else { return }
                self.delegate?.collectionCard(self, didRemoveItems: [item])
            }
            return c
        }()
        cell.configure(item: item, colors: colors, accent: accent, thumbnailMode: collection.thumbnailMode)
        return cell
    }

    // MARK: - 拖入登记路径引用

    private func extractDroppedURLs(from info: NSDraggingInfo) -> [URL] {
        var urls: [URL] = []
        for item in info.draggingPasteboard.pasteboardItems ?? [] {
            if let str = item.string(forType: .fileURL), let url = URL(string: str), url.isFileURL {
                urls.append(url)
            } else if let str = item.string(forType: .string),
                      str.hasPrefix("/"), FileManager.default.fileExists(atPath: str) {
                urls.append(URL(fileURLWithPath: str))
            }
        }
        return urls
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { validateDrop(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { validateDrop(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropHighlight = false
        hideDropPreview()
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHighlight = false
        hideDropPreview()
        needsDisplay = true
        let urls = extractDroppedURLs(from: sender)
        guard !urls.isEmpty else { return false }
        add(urls: urls)
        return true
    }

    private func validateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = extractDroppedURLs(from: sender)
        let ok = !urls.isEmpty
        if ok != dropHighlight {
            dropHighlight = ok
            needsDisplay = true
        }
        if ok { showDropPreview(urls: urls) } else { hideDropPreview() }
        return ok ? .copy : []
    }

    private func showDropPreview(urls: [URL]) {
        let count = urls.filter { FileManager.default.fileExists(atPath: $0.path) }.count
        guard count > 0 else { hideDropPreview(); return }
        let title = L10n.fmt("将 %@ 项加入选集“%@”", String(count), collection.name)
        let sub = "仅添加引用，原文件保持不变".localized
        let titleW = (title as NSString).size(withAttributes: [.font: AppFonts.font(11.5, weight: .medium)]).width
        let subW = (sub as NSString).size(withAttributes: [.font: AppFonts.font(10)]).width
        let w = max(240, min(360, max(titleW, subW) + 28))
        let h: CGFloat = 46
        dropPreview.frame = NSRect(x: (bounds.width - w) / 2, y: Self.headerHeight + 8, width: w, height: h)
        dropPreview.present(text: title, warning: false, colors: colors, accent: accent, subtitle: sub)
        dropPreview.isHidden = false
    }

    private func hideDropPreview() {
        if !dropPreview.isHidden { dropPreview.isHidden = true }
    }

    /// 登记路径引用：只保存绝对路径，不移动、不复制原文件
    func add(urls: [URL]) {
        var added = 0
        for url in urls {
            let path = url.path
            guard FileManager.default.fileExists(atPath: path) else { continue }
            if ArchiveBrowser.archiveURL(forCachedPath: path) != nil { continue }
            guard !collection.items.contains(where: { $0.sourcePath == path }) else { continue }
            collection.items.append(CollectionItem(sourcePath: path))
            added += 1
        }
        guard added > 0 else { return }
        collection.lastUsedAt = Date()
        delegate?.collectionCardDidChange(self)
    }
}

// MARK: - 支持空格快速查看的选集表格

private final class CollectionTableView: NSTableView {
    var onQuickLook: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 { // 空格键：快速查看选中条目
            onQuickLook?()
            return
        }
        super.keyDown(with: event)
    }
}

// MARK: - 单行视图

private final class CollectionRowView: NSView {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let sourceLabel = NSTextField(labelWithString: "")
    private let warningLabel = NSTextField(labelWithString: "")
    private let removeButton = CollectionPillButton()
    private var colors: ThemeColors = Formatters.colorForTheme(.light, palette: .paper, style: .classic)
    private var thumbnailMode = false
    private var currentPath: String?
    var onRemove: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)
        nameLabel.font = AppFonts.font(11.5, weight: .medium)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.isSelectable = false
        addSubview(nameLabel)
        sourceLabel.font = AppFonts.font(9.5)
        sourceLabel.lineBreakMode = .byTruncatingMiddle
        sourceLabel.isSelectable = false
        addSubview(sourceLabel)
        warningLabel.font = AppFonts.font(9.5, weight: .semibold)
        warningLabel.textColor = .systemOrange
        warningLabel.isHidden = true
        warningLabel.isSelectable = false
        addSubview(warningLabel)
        removeButton.bezelStyle = .inline
        removeButton.isBordered = false
        removeButton.pillRadius = 5
        if let sym = NSImage(systemSymbolName: "xmark", accessibilityDescription: "从选集移除".localized) {
            removeButton.image = sym
            removeButton.imageScaling = .scaleProportionallyDown
        } else {
            removeButton.title = "✕"
            removeButton.font = AppFonts.font(10)
        }
        removeButton.contentTintColor = .secondaryLabelColor
        removeButton.toolTip = "从选集移除".localized
        removeButton.target = self
        removeButton.action = #selector(removeTapped)
        addSubview(removeButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func removeTapped() { onRemove?() }

    func configure(item: CollectionItem, colors: ThemeColors, accent: NSColor, thumbnailMode: Bool) {
        self.colors = colors
        self.thumbnailMode = thumbnailMode
        currentPath = item.sourcePath
        let exists = item.exists
        if thumbnailMode, exists {
            // 缩略图预览：与目录卡片一致，用 Quick Look 生成真实内容缩略图，
            // 生成完成前先显示文件图标，成功后替换。
            iconView.imageScaling = .scaleProportionallyUpOrDown
            iconView.wantsLayer = true
            iconView.layer?.cornerRadius = 5
            iconView.layer?.masksToBounds = true
            iconView.layer?.backgroundColor = colors.rowHover.cgColor
            iconView.alphaValue = 1
            let fallback = ThumbnailCache.shared.icon(for: item.url, isDirectory: false, size: 44)
            let cached = ThumbnailCache.shared.request(for: item.url, size: 56) { [weak self] image in
                guard let self, let image, self.thumbnailMode,
                      self.currentPath == item.sourcePath else { return }
                self.iconView.image = image
            }
            iconView.image = cached ?? fallback
        } else {
            iconView.imageScaling = .scaleProportionallyDown
            iconView.layer?.cornerRadius = 0
            iconView.layer?.masksToBounds = false
            iconView.layer?.backgroundColor = nil
            iconView.image = NSWorkspace.shared.icon(forFile: item.sourcePath)
            iconView.alphaValue = exists ? 1 : 0.45
        }
        nameLabel.stringValue = item.name
        nameLabel.textColor = exists ? colors.primary : colors.secondary
        sourceLabel.stringValue = shortSourceDirectory(item.sourceDirectory)
        sourceLabel.toolTip = item.sourceDirectory
        sourceLabel.textColor = colors.secondary
        warningLabel.stringValue = "原位置已失效".localized
        warningLabel.isHidden = exists
        removeButton.fillColor = collectionSoftFill(for: colors, alpha: 0.10)
        removeButton.contentTintColor = colors.secondary
        wantsLayer = true
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let iconSide: CGFloat = thumbnailMode ? 44 : 24
        let iconX: CGFloat = thumbnailMode ? 10 : 10
        iconView.frame = NSRect(x: iconX, y: (bounds.height - iconSide) / 2, width: iconSide, height: iconSide)
        removeButton.frame = NSRect(x: bounds.maxX - 30, y: (bounds.height - 22) / 2, width: 22, height: 22)
        let textX = iconX + iconSide + 8
        let textW = max(60, removeButton.frame.minX - textX - 6)
        if thumbnailMode {
            nameLabel.frame = NSRect(x: textX, y: bounds.height - 29, width: textW, height: 16)
            sourceLabel.frame = NSRect(x: textX, y: 19, width: textW - (warningLabel.isHidden ? 0 : 76), height: 13)
            warningLabel.frame = NSRect(x: bounds.maxX - 84, y: 19, width: 56, height: 13)
        } else {
            nameLabel.frame = NSRect(x: textX, y: bounds.height - 23, width: textW, height: 16)
            sourceLabel.frame = NSRect(x: textX, y: 5, width: textW - (warningLabel.isHidden ? 0 : 76), height: 13)
            warningLabel.frame = NSRect(x: bounds.maxX - 84, y: 5, width: 56, height: 13)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        (collectionIsDark(colors) ? NSColor.white.withAlphaComponent(0.07) : NSColor(white: 0, alpha: 0.06)).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
