import AppKit
import UniformTypeIdentifiers

/// 虚拟选集卡片：登记跨目录文件的路径引用，不移动、不复制原文件。
/// 与「待放置」分工：待放置解决「准备搬到哪里」，虚拟选集解决「这些文件属于同一件事」。
protocol CollectionCardDelegate: AnyObject {
    func collectionCardDidChange(_ view: CollectionCardView)
    func collectionCard(_ view: CollectionCardView, revealInCanvas url: URL)
    func collectionCardDidRequestDelete(_ view: CollectionCardView)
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

private final class CollectionPillButton: NSButton {
    var fillColor: NSColor = .clear { didSet { needsDisplay = true } }
    var pillRadius: CGFloat = 6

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
                                NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
    weak var delegate: CollectionCardDelegate?

    static let cardWidth: CGFloat = 340
    static let headerHeight: CGFloat = 40
    private let tableRowInset: CGFloat = 16
    private let rowHeight: CGFloat = 44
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

    private let renameButton: CollectionPillButton
    private let exportButton: CollectionPillButton
    private let collapseButton: CollectionPillButton
    private let deleteButton: CollectionPillButton
    private let nameEditor = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let divider = NSView()
    private var dropHighlight = false
    private var dragStartWindow: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var dragMoved = false
    private var pendingTitleClick = false
    private var titleRect: NSRect = .zero

    var desiredHeight: CGFloat {
        if collection.collapsed { return Self.headerHeight }
        if collection.items.isEmpty { return Self.headerHeight + emptyBodyHeight }
        return Self.headerHeight + 1 + min(maxBodyHeight, CGFloat(collection.items.count) * rowHeight + 16)
    }

    override var isFlipped: Bool { true }

    init(collection: VirtualCollection) {
        self.collection = collection
        renameButton = Self.makeButton(title: "重命名".localized,
                                       toolTip: "重命名选集".localized,
                                       action: #selector(renameTapped), target: nil)
        exportButton = Self.makeButton(title: "导出清单".localized,
                                       toolTip: "导出选集清单".localized,
                                       action: #selector(exportManifest), target: nil)
        collapseButton = Self.makeButton(title: "", toolTip: "折叠 / 展开".localized,
                                         action: #selector(collapseTapped), target: nil)
        deleteButton = Self.makeButton(title: "", toolTip: "删除选集".localized,
                                       action: #selector(deleteTapped), target: nil)
        super.init(frame: .zero)
        renameButton.target = self
        exportButton.target = self
        collapseButton.target = self
        deleteButton.target = self
        wantsLayer = true
        layer?.masksToBounds = false
        registerForDraggedTypes([.fileURL, .string])

        if let sym = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "折叠".localized) {
            collapseButton.image = sym
        } else {
            collapseButton.title = "▾"
        }
        collapseButton.imageScaling = .scaleProportionallyDown
        collapseButton.contentTintColor = .secondaryLabelColor
        if let sym = NSImage(systemSymbolName: "xmark", accessibilityDescription: "删除选集".localized) {
            deleteButton.image = sym
            deleteButton.imageScaling = .scaleProportionallyDown
        } else {
            deleteButton.title = "✕"
        }
        deleteButton.contentTintColor = .secondaryLabelColor

        nameEditor.isHidden = true
        nameEditor.font = AppFonts.font(12.5, weight: .semibold)
        nameEditor.bezelStyle = .roundedBezel
        nameEditor.focusRingType = .default
        nameEditor.delegate = self
        nameEditor.target = self
        nameEditor.action = #selector(commitNameEditing)

        addSubview(renameButton)
        addSubview(exportButton)
        addSubview(collapseButton)
        addSubview(deleteButton)
        addSubview(nameEditor)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "CollectionColumn"))
        column.resizingMask = []
        column.width = Self.cardWidth - 2 - tableRowInset * 2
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
        tableView.menu = NSMenu()
        tableView.menu?.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(openSelected)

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
        addSubview(divider)
        applyButtonStyles()
        refreshUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func makeButton(title: String, toolTip: String, action: Selector?, target: AnyObject?) -> CollectionPillButton {
        let b = CollectionPillButton()
        b.bezelStyle = .inline
        b.isBordered = false
        b.title = title
        b.font = AppFonts.font(10.5, weight: .medium)
        b.contentTintColor = .controlAccentColor
        b.toolTip = toolTip
        b.target = target
        b.action = action
        return b
    }

    private func applyButtonStyles() {
        let dark = collectionIsDark(colors)
        renameButton.fillColor = collectionSoftFill(for: colors, alpha: 0.10)
        renameButton.contentTintColor = colors.secondary
        exportButton.fillColor = accent.withAlphaComponent(dark ? 0.18 : 0.12)
        exportButton.contentTintColor = accent
        collapseButton.fillColor = .clear
        collapseButton.contentTintColor = colors.secondary
        deleteButton.fillColor = .clear
        deleteButton.contentTintColor = colors.secondary
    }

    override func layout() {
        super.layout()
        let w = Self.cardWidth
        let h = desiredHeight
        if abs(frame.width - w) > 0.5 || abs(frame.height - h) > 0.5 {
            frame.size = NSSize(width: w, height: h)
        }
        showActions = !collection.collapsed
        let bodyHeight = max(0, h - Self.headerHeight - 1)
        scrollView.isHidden = collection.collapsed || bodyHeight <= 0
        scrollView.frame = NSRect(x: 1, y: Self.headerHeight + 1,
                                  width: max(1, w - 2), height: bodyHeight)
        divider.isHidden = collection.collapsed
        divider.frame = NSRect(x: 0, y: Self.headerHeight, width: w, height: 1)

        if let sym = NSImage(systemSymbolName: collection.collapsed ? "chevron.right" : "chevron.down",
                             accessibilityDescription: "折叠".localized) {
            collapseButton.image = sym
        }
        let btnY = (Self.headerHeight - 22) / 2
        deleteButton.frame = NSRect(x: bounds.width - 29, y: btnY, width: 22, height: 22)
        collapseButton.frame = NSRect(x: deleteButton.frame.minX - 2 - 22, y: btnY, width: 22, height: 22)
        exportButton.frame = NSRect(x: collapseButton.frame.minX - 4 - 58, y: btnY, width: 58, height: 22)
        renameButton.frame = NSRect(x: exportButton.frame.minX - 4 - 48, y: btnY, width: 48, height: 22)
        titleRect = NSRect(x: 34, y: 9, width: max(40, renameButton.frame.minX - 42), height: 22)
        if !nameEditor.isHidden {
            nameEditor.frame = NSRect(x: 34, y: btnY - 1,
                                      width: max(60, renameButton.frame.minX - 40), height: 24)
        }

        let colWidth = max(1, scrollView.bounds.width)
        let wantedColumn = max(1, colWidth - tableRowInset * 2)
        if let col = tableView.tableColumns.first, abs(col.width - wantedColumn) > 0.5 {
            col.width = wantedColumn
        }
        let tableFrame = NSRect(x: 0, y: 0, width: colWidth,
                                height: max(1, CGFloat(collection.items.count) * rowHeight))
        if tableView.frame != tableFrame {
            tableView.frame = tableFrame
            tableView.noteNumberOfRowsChanged()
        }
        scrollView.hasVerticalScroller = collection.items.count > 7
        needsDisplay = true
    }

    private var showActions = true {
        didSet {
            renameButton.isHidden = !showActions
            exportButton.isHidden = !showActions
            renameButton.isEnabled = showActions
            exportButton.isEnabled = showActions
        }
    }

    private func refreshUI() {
        tableView.reloadData()
        needsLayout = true
    }

    // MARK: - 标题栏交互：拖动卡片位置、点击标题重命名

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.y <= Self.headerHeight, p.x < renameButton.frame.minX {
            dragStartWindow = event.locationInWindow
            dragStartOrigin = frame.origin
            dragMoved = false
            pendingTitleClick = titleRect.contains(p)
        }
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
    }

    override func mouseUp(with event: NSEvent) {
        if dragStartWindow != nil {
            let moved = dragMoved
            let rename = pendingTitleClick && !moved
            dragStartWindow = nil
            dragStartOrigin = nil
            dragMoved = false
            pendingTitleClick = false
            if moved {
                collection.x = Double(frame.origin.x)
                collection.y = Double(frame.origin.y)
                delegate?.collectionCardDidChange(self)
            } else if rename {
                beginNameEditing()
            }
        }
        super.mouseUp(with: event)
    }

    private func beginNameEditing() {
        nameEditor.stringValue = collection.name
        nameEditor.isHidden = false
        nameEditor.frame = NSRect(x: 34, y: (Self.headerHeight - 24) / 2,
                                  width: max(60, renameButton.frame.minX - 40), height: 24)
        window?.makeFirstResponder(nameEditor)
        nameEditor.selectText(nil)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitNameEditing()
    }

    @objc private func commitNameEditing() {
        guard !nameEditor.isHidden else { return }
        let trimmed = nameEditor.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        nameEditor.isHidden = true
        if !trimmed.isEmpty, trimmed != collection.name {
            collection.name = trimmed
            delegate?.collectionCardDidChange(self)
        }
        needsDisplay = true
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        // 与普通目录卡片一致的圆角、阴影与主题色描边，区别于角落胶囊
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
        if !collection.collapsed {
            capsuleBorderColor(for: colors, strong: true).setFill()
            NSRect(x: 0, y: Self.headerHeight, width: bounds.width, height: 1).fill()
        }

        let iconRect = NSRect(x: 10, y: 10, width: 20, height: 20)
        accent.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: iconRect, xRadius: 6, yRadius: 6).fill()
        if let icon = NSImage(systemSymbolName: "square.stack",
                              accessibilityDescription: "虚拟选集".localized) {
            let tinted = icon.copy() as? NSImage
            tinted?.isTemplate = true
            accent.setFill()
            tinted?.draw(in: iconRect.insetBy(dx: 3, dy: 3))
        }

        let title = (collection.name.isEmpty ? "虚拟选集".localized : collection.name) as NSString
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(12.5, weight: .semibold),
            .foregroundColor: colors.primary
        ]
        let maxTitleW = max(40, renameButton.frame.minX - 42)
        let titleW = min(title.size(withAttributes: titleAttrs).width, maxTitleW)
        titleRect = NSRect(x: 34, y: 9, width: maxTitleW, height: 22)
        if nameEditor.isHidden {
            title.draw(at: NSPoint(x: 34, y: 11), withAttributes: titleAttrs)
        }

        let count = collection.items.count
        if count > 0 {
            let badgeText = "\(count)" as NSString
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: AppFonts.font(10, weight: .semibold),
                .foregroundColor: accent
            ]
            let bw = max(20, badgeText.size(withAttributes: badgeAttrs).width + 10)
            let badgeRect = NSRect(x: 34 + titleW + 5, y: 12, width: bw, height: 16)
            accent.withAlphaComponent(collectionIsDark(colors) ? 0.22 : 0.15).setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8).fill()
            badgeText.draw(at: NSPoint(x: badgeRect.minX + (bw - badgeText.size(withAttributes: badgeAttrs).width) / 2,
                                       y: badgeRect.minY + 2), withAttributes: badgeAttrs)
        }

        if !collection.collapsed && collection.items.isEmpty {
            let hint = "拖入文件，或在文件右键菜单中「加入选集」".localized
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

    // MARK: - 按钮动作

    @objc private func collapseTapped() {
        collection.collapsed.toggle()
        delegate?.collectionCardDidChange(self)
    }

    @objc private func renameTapped() { beginNameEditing() }

    @objc private func deleteTapped() {
        delegate?.collectionCardDidRequestDelete(self)
    }

    private func selectedItems() -> [CollectionItem] {
        tableView.selectedRowIndexes.compactMap { row in
            row < collection.items.count ? collection.items[row] : nil
        }
    }

    @objc private func removeSelected() {
        let ids = selectedItems().map(\.id)
        guard !ids.isEmpty else { return }
        collection.items.removeAll { ids.contains($0.id) }
        delegate?.collectionCardDidChange(self)
    }

    @objc private func openSelected() {
        let urls = selectedItems().filter(\.exists).map(\.url)
        guard !urls.isEmpty else { return }
        for url in urls { NSWorkspace.shared.open(url) }
    }

    @objc private func revealSelectedInFinder() {
        let urls = selectedItems().filter(\.exists).map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func revealSelectedInCanvas() {
        guard let url = selectedItems().first?.url else { return }
        delegate?.collectionCard(self, revealInCanvas: url)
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

    // MARK: - 表格数据

    func numberOfRows(in tableView: NSTableView) -> Int { collection.items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < collection.items.count else { return nil }
        let item = collection.items[row]
        let id = NSUserInterfaceItemIdentifier(rawValue: "CollectionRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? CollectionRowView) ?? {
            let c = CollectionRowView(frame: .zero)
            c.identifier = id
            c.onRemove = { [weak self] in
                guard let self else { return }
                self.collection.items.removeAll { $0.id == item.id }
                self.delegate?.collectionCardDidChange(self)
            }
            return c
        }()
        cell.configure(item: item, colors: colors, accent: accent)
        return cell
    }

    // MARK: - 右键菜单

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if tableView.selectedRowIndexes.isEmpty,
           tableView.clickedRow >= 0, tableView.clickedRow < collection.items.count {
            tableView.selectRowIndexes(IndexSet(integer: tableView.clickedRow), byExtendingSelection: false)
        }
        let sel = selectedItems()
        let validCount = sel.filter(\.exists).count
        func add(_ title: String, _ action: Selector, _ enabled: Bool) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            menu.addItem(item)
        }
        add(sel.count > 1 ? L10n.fmt("分享选中的 %@ 项…", String(sel.count)) : "分享…".localized,
            #selector(shareSelected), validCount > 0)
        add("在 Finder 中显示".localized, #selector(revealSelectedInFinder), validCount > 0)
        add("在画布中显示所在目录".localized, #selector(revealSelectedInCanvas), sel.count == 1)
        menu.addItem(NSMenuItem.separator())
        add("从选集移除".localized, #selector(removeSelected), !sel.isEmpty)
        menu.addItem(NSMenuItem.separator())
        add("重命名选集…".localized, #selector(renameTapped), true)
        add("导出清单…".localized, #selector(exportManifest), true)
        add("删除选集…".localized, #selector(deleteTapped), true)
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
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHighlight = false
        needsDisplay = true
        let urls = extractDroppedURLs(from: sender)
        guard !urls.isEmpty else { return false }
        add(urls: urls)
        return true
    }

    private func validateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = !extractDroppedURLs(from: sender).isEmpty
        if ok != dropHighlight {
            dropHighlight = ok
            needsDisplay = true
        }
        return ok ? .copy : []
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
        collection.collapsed = false
        delegate?.collectionCardDidChange(self)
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

    func configure(item: CollectionItem, colors: ThemeColors, accent: NSColor) {
        self.colors = colors
        let exists = item.exists
        iconView.image = NSWorkspace.shared.icon(forFile: item.sourcePath)
        iconView.alphaValue = exists ? 1 : 0.45
        nameLabel.stringValue = item.name
        nameLabel.textColor = exists ? colors.primary : colors.secondary
        sourceLabel.stringValue = item.sourceDirectory
        sourceLabel.textColor = colors.secondary
        warningLabel.stringValue = "原位置已失效".localized
        warningLabel.isHidden = exists
        removeButton.fillColor = collectionSoftFill(for: colors, alpha: 0.10)
        removeButton.contentTintColor = colors.secondary
        wantsLayer = true
    }

    override func layout() {
        super.layout()
        iconView.frame = NSRect(x: 10, y: (bounds.height - 24) / 2, width: 24, height: 24)
        removeButton.frame = NSRect(x: bounds.maxX - 30, y: (bounds.height - 22) / 2, width: 22, height: 22)
        let textX: CGFloat = 40
        let textW = max(60, removeButton.frame.minX - textX - 6)
        nameLabel.frame = NSRect(x: textX, y: bounds.height - 23, width: textW, height: 16)
        sourceLabel.frame = NSRect(x: textX, y: 5, width: textW - (warningLabel.isHidden ? 0 : 76), height: 13)
        warningLabel.frame = NSRect(x: bounds.maxX - 84, y: 5, width: 56, height: 13)
    }

    override func draw(_ dirtyRect: NSRect) {
        (collectionIsDark(colors) ? NSColor.white.withAlphaComponent(0.07) : NSColor(white: 0, alpha: 0.06)).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
