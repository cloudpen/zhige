import AppKit

/// 中转卡片拖拽负载标记：值为待放置项 ID（逗号分隔），用于放置成功后清理对应条目
let stagingDragType = NSPasteboard.PasteboardType("local.branchcanvas.stagingitem")

/// 按卡片底色明暗生成柔和的按钮 / 徽标底色，避免深色下白线色铺底过亮
private func stagingSoftFill(for colors: ThemeColors, alpha: CGFloat) -> NSColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    (colors.card.usingColorSpace(.deviceRGB) ?? colors.card).getRed(&r, green: &g, blue: &b, alpha: &a)
    let dark = (r * 0.299 + g * 0.587 + b * 0.114) < 0.45
    return (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? alpha : alpha * 0.55)
}

private func stagingIsDark(_ colors: ThemeColors) -> Bool {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    (colors.card.usingColorSpace(.deviceRGB) ?? colors.card).getRed(&r, green: &g, blue: &b, alpha: &a)
    return (r * 0.299 + g * 0.587 + b * 0.114) < 0.45
}

/// 两个胶囊共用的柔和灰色边框：浅色主题用淡灰，深色主题用淡白，避免深描边刺眼
func capsuleBorderColor(for colors: ThemeColors, strong: Bool = false) -> NSColor {
    if stagingIsDark(colors) {
        return NSColor.white.withAlphaComponent(strong ? 0.24 : 0.14)
    }
    return NSColor(white: 0, alpha: strong ? 0.18 : 0.12)
}

/// 自绘淡底圆角按钮：先铺底色再交回 NSButton 绘制文字或图标，避免 layer 背景遮挡内容
private final class StagingPillButton: NSButton {
    var fillColor: NSColor = .clear {
        didSet { needsDisplay = true }
    }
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

protocol StagingCardDelegate: AnyObject {
    func stagingCardDidChange(_ view: StagingCardView)
    func stagingCardDidDropURLs(_ view: StagingCardView, urls: [URL])
    func stagingCard(_ view: StagingCardView, populatePlaceAllMenu menu: NSMenu)
    func stagingCard(_ view: StagingCardView, chooseTargetForIDs ids: [UUID])
}

/// 画布上常驻的「待放置」中转卡片：只登记源路径引用，不创建真实中转目录。
/// 空态收成一条紧凑胶囊；有条目时展开为精致卡片，标题栏显示数量与「全部放置 / 清空」，
/// 支持手动折叠、拖入登记与拖出到目标卡片落盘。
final class StagingCardView: NSView,
                            NSDraggingSource, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    weak var delegate: StagingCardDelegate?
    var onDragActiveChanged: ((Bool) -> Void)? {
        didSet { tableView.onDragActiveChanged = onDragActiveChanged }
    }

    static let cardWidth: CGFloat = 328
    static let capsuleWidth: CGFloat = 124
    static let headerHeight: CGFloat = 38
    /// NSTableView 在纯样式下为每行保留的左右内边距
    private let tableRowInset: CGFloat = 16
    private let rowHeight: CGFloat = 44
    private let maxBodyHeight: CGFloat = 286
    private let emptyBodyHeight: CGFloat = 76

    var items: [StagingItem] = [] {
        didSet {
            if oldValue.isEmpty && !items.isEmpty {
                collapsed = false
                emptyExpanded = false
            }
            refreshUI()
        }
    }
    var collapsed: Bool = false {
        didSet {
            needsLayout = true
            layoutSubtreeIfNeeded()
            tableView.noteNumberOfRowsChanged()
            tableView.reloadData()
        }
    }
    /// 空态下是否临时展开为投放引导区
    private var emptyExpanded: Bool = false {
        didSet { needsLayout = true; layoutSubtreeIfNeeded() }
    }
    /// 折叠 / 展开动画进行中：以当前 bounds 为准重排内容，不把 frame 拉回目标尺寸
    var isAnimatingFrame: Bool = false
    var colors: ThemeColors = Formatters.colorForTheme(.light, palette: .paper, style: .classic) {
        didSet { applyButtonStyles(); needsDisplay = true; tableView.reloadData() }
    }
    var accent: NSColor = Palette.color(0) {
        didSet { applyButtonStyles(); needsDisplay = true; tableView.reloadData() }
    }

    private let placeAllButton: StagingPillButton
    private let clearButton: StagingPillButton
    private let collapseButton: StagingPillButton
    private let scrollView = NSScrollView()
    private let tableView = StagingTableView()
    var draggingIDs: [UUID] = []
    private var dropHighlight = false

    private var isCapsule: Bool { items.isEmpty && !emptyExpanded }
    var desiredWidth: CGFloat { isCapsule ? Self.capsuleWidth : Self.cardWidth }
    var desiredHeight: CGFloat {
        if collapsed || isCapsule { return Self.headerHeight }
        if items.isEmpty { return Self.headerHeight + emptyBodyHeight }
        return Self.headerHeight + min(maxBodyHeight, CGFloat(items.count) * rowHeight + 16)
    }

    override var isFlipped: Bool { true }

    private static func makeButton(title: String, toolTip: String, action: Selector?, target: AnyObject?) -> StagingPillButton {
        let b = StagingPillButton()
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

    init() {
        placeAllButton = Self.makeButton(title: "全部放置".localized,
                                         toolTip: "将全部待放置项移动到目标文件夹".localized,
                                         action: #selector(placeAllTapped), target: nil)
        clearButton = Self.makeButton(title: "清空".localized,
                                      toolTip: "仅清空待放置列表，不改动磁盘文件".localized,
                                      action: #selector(clearTapped), target: nil)
        collapseButton = Self.makeButton(title: "", toolTip: "折叠 / 展开".localized,
                                         action: #selector(collapseTapped), target: nil)
        super.init(frame: .zero)
        placeAllButton.target = self
        clearButton.target = self
        collapseButton.target = self
        wantsLayer = true
        layer?.masksToBounds = false
        registerForDraggedTypes([.fileURL, .string, internalDragType])

        if let sym = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "折叠".localized) {
            collapseButton.image = sym
        } else {
            collapseButton.title = "▾"
        }
        collapseButton.imageScaling = .scaleProportionallyDown
        collapseButton.contentTintColor = .secondaryLabelColor
        addSubview(placeAllButton)
        addSubview(clearButton)
        addSubview(collapseButton)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "StagingColumn"))
        column.resizingMask = []
        column.width = Self.cardWidth - 2 - tableRowInset * 2
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.owner = self
        tableView.onDragTrash = { [weak self] urls in
            self?.trashDraggedItems(urls)
        }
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
        tableView.registerForDraggedTypes([stagingDragType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.setDraggingSourceOperationMask([.move, .delete], forLocal: false)
        tableView.target = self
        tableView.doubleAction = #selector(revealSelectedInFinder)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        scrollView.drawsBackground = false
        addSubview(scrollView)

        applyButtonStyles()
        refreshUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func applyButtonStyles() {
        let dark = stagingIsDark(colors)
        placeAllButton.fillColor = accent.withAlphaComponent(dark ? 0.18 : 0.12)
        placeAllButton.contentTintColor = accent
        clearButton.fillColor = stagingSoftFill(for: colors, alpha: 0.09)
        clearButton.contentTintColor = colors.secondary
        collapseButton.fillColor = .clear
        collapseButton.contentTintColor = colors.secondary
    }

    override func layout() {
        super.layout()
        let w = isAnimatingFrame ? bounds.width : desiredWidth
        let h = isAnimatingFrame ? bounds.height : desiredHeight
        if !isAnimatingFrame && (abs(frame.width - w) > 0.5 || abs(frame.height - h) > 0.5) {
            frame.size = NSSize(width: w, height: h)
        }
        let showActions = !items.isEmpty
        placeAllButton.alphaValue = showActions ? 1 : 0
        clearButton.alphaValue = showActions ? 1 : 0
        placeAllButton.isEnabled = showActions
        clearButton.isEnabled = showActions
        // 折叠态高度恰为标题栏，显式给出列表区 frame，避免 Auto Layout 在隐藏态缓存 0 高度
        let bodyHeight = max(0, h - Self.headerHeight - 1)
        scrollView.isHidden = collapsed || items.isEmpty || bodyHeight <= 0
        scrollView.frame = NSRect(x: 1, y: Self.headerHeight,
                                  width: max(1, w - 2), height: bodyHeight)
        if let sym = NSImage(systemSymbolName: collapsed || isCapsule ? "chevron.right" : "chevron.down",
                             accessibilityDescription: "折叠".localized) {
            collapseButton.image = sym
        }
        let btnY = (Self.headerHeight - 22) / 2
        collapseButton.frame = NSRect(x: bounds.width - 29, y: btnY, width: 22, height: 22)
        placeAllButton.frame = NSRect(x: collapseButton.frame.minX - 4 - 58, y: btnY, width: 58, height: 22)
        clearButton.frame = NSRect(x: placeAllButton.frame.minX - 4 - 40, y: btnY, width: 40, height: 22)
        // 扣除表格行内边距，使 AppKit 扩展后的表格宽度与列表区一致，行尾按钮不溢出
        let colWidth = max(1, scrollView.bounds.width)
        let wantedColumn = max(1, colWidth - tableRowInset * 2)
        if let col = tableView.tableColumns.first, abs(col.width - wantedColumn) > 0.5 {
            col.width = wantedColumn
        }
        let tableFrame = NSRect(x: 0, y: 0, width: colWidth,
                                height: max(1, CGFloat(items.count) * rowHeight))
        if tableView.frame != tableFrame {
            tableView.frame = tableFrame
            tableView.noteNumberOfRowsChanged()
        }
        scrollView.hasVerticalScroller = items.count > 6
        needsDisplay = true
    }

    private func refreshUI() {
        tableView.reloadData()
        needsLayout = true
    }

    /// 拖拽进行中：空态自动展开为投放引导区；拖拽结束后恢复胶囊形态
    func setDragActive(_ active: Bool) {
        if active && items.isEmpty && !emptyExpanded {
            emptyExpanded = true
        } else if !active {
            emptyExpanded = false
            dropHighlight = false
            needsDisplay = true
        }
    }

    /// 标题栏空白处点击可折叠 / 展开；空态胶囊点击展开投放引导区
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.y <= Self.headerHeight { collapseTapped() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = (isCapsule || collapsed) ? 14 : 10
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                   xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = colors.primary.withAlphaComponent(0.07)
        shadow.shadowBlurRadius = 9
        shadow.shadowOffset = NSSize(width: 0, height: -2)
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

        let dark = stagingIsDark(colors)
        (dropHighlight ? accent.withAlphaComponent(0.75) : capsuleBorderColor(for: colors)).setStroke()
        outline.lineWidth = dropHighlight ? 1.5 : 1
        outline.stroke()

        if !isCapsule && !collapsed {
            capsuleBorderColor(for: colors, strong: true).setFill()
            NSRect(x: 0, y: Self.headerHeight - 1, width: bounds.width, height: 1).fill()
        }

        // 标题栏图标与标题
        let iconRect = NSRect(x: 10, y: 9, width: 20, height: 20)
        accent.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: iconRect, xRadius: 6, yRadius: 6).fill()
        if let icon = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: "待放置".localized) {
            let tinted = icon.copy() as? NSImage
            tinted?.isTemplate = true
            accent.setFill()
            tinted?.draw(in: iconRect.insetBy(dx: 3, dy: 3))
        }
        let title = "待放置".localized as NSString
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(12.5, weight: .semibold),
            .foregroundColor: colors.primary
        ]
        let titleW = title.size(withAttributes: titleAttrs).width
        title.draw(at: NSPoint(x: 36, y: 10), withAttributes: titleAttrs)

        // 数量胶囊：有条目时始终显示（含折叠态），仅空态胶囊省略无意义的 0
        if !items.isEmpty || emptyExpanded {
            let count = items.count
            let badgeText = "\(count)" as NSString
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: AppFonts.font(10, weight: .semibold),
                .foregroundColor: count == 0 ? colors.secondary : accent
            ]
            let bw = max(20, badgeText.size(withAttributes: badgeAttrs).width + 10)
            let badgeRect = NSRect(x: 36 + titleW + 6, y: 11, width: bw, height: 16)
            (count == 0 ? stagingSoftFill(for: colors, alpha: 0.11) : accent.withAlphaComponent(dark ? 0.22 : 0.15)).setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8).fill()
            badgeText.draw(at: NSPoint(x: badgeRect.minX + (bw - badgeText.size(withAttributes: badgeAttrs).width) / 2,
                                       y: badgeRect.minY + 2), withAttributes: badgeAttrs)
        }

        // 空态展开时的虚线投放区
        if !isCapsule && items.isEmpty && !collapsed {
            let zone = NSRect(x: 10, y: Self.headerHeight + 8,
                              width: bounds.width - 20, height: emptyBodyHeight - 16)
            let dashed = NSBezierPath(roundedRect: zone, xRadius: 8, yRadius: 8)
            capsuleBorderColor(for: colors, strong: true).setStroke()
            dashed.lineWidth = 1
            let dash: [CGFloat] = [4, 3]
            dashed.setLineDash(dash, count: 2, phase: 0)
            dashed.stroke()
            dashed.setLineDash([], count: 0, phase: 0)

            let hint = L10n.isChinese ? "拖入文件，或在卡片中右键“加入待放置”" : "Drop files here, or right-click to add"
            let hintAttrs: [NSAttributedString.Key: Any] = [
                .font: AppFonts.font(10.5),
                .foregroundColor: colors.secondary
            ]
            let hintW = (hint as NSString).size(withAttributes: hintAttrs).width
            hint.draw(at: NSPoint(x: zone.midX - hintW / 2, y: zone.midY - 7),
                      withAttributes: hintAttrs)
        }
    }

    // MARK: - 按钮动作

    @objc private func collapseTapped() {
        if items.isEmpty { emptyExpanded.toggle() }
        else { collapsed.toggle() }
        delegate?.stagingCardDidChange(self)
    }

    @objc private func placeAllTapped() {
        guard !items.isEmpty else { return }
        let menu = NSMenu(title: "选择放置目标".localized)
        delegate?.stagingCard(self, populatePlaceAllMenu: menu)
        guard !menu.items.isEmpty else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: placeAllButton.bounds.height + 4), in: placeAllButton)
    }

    @objc private func clearTapped() {
        guard !items.isEmpty else { return }
        items.removeAll()
        delegate?.stagingCardDidChange(self)
    }

    @objc private func removeSelected() {
        let ids = selectedItemIDs()
        guard !ids.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        delegate?.stagingCardDidChange(self)
    }

    @objc private func revealSelectedInFinder() {
        let urls = selectedItems().map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    private func selectedItems() -> [StagingItem] {
        tableView.selectedRowIndexes.compactMap { row in
            row < items.count ? items[row] : nil
        }
    }

    private func selectedItemIDs() -> [UUID] { selectedItems().map(\.id) }

    // MARK: - 表格数据

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]
        let id = NSUserInterfaceItemIdentifier(rawValue: "StagingRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? StagingRowView) ?? {
            let c = StagingRowView(frame: .zero)
            c.identifier = id
            c.onRemove = { [weak self] in
                guard let self else { return }
                self.items.removeAll { $0.id == item.id }
                self.delegate?.stagingCardDidChange(self)
            }
            return c
        }()
        cell.configure(item: item, colors: colors, accent: accent)
        return cell
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard row < items.count else { return nil }
        let item = items[row]
        let pbItem = NSPasteboardItem()
        pbItem.fillFileDragPayload(url: item.url)
        return pbItem
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                   willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        draggingIDs = rowIndexes.compactMap { $0 < items.count ? items[$0].id : nil }
        session.draggingPasteboard.setString(draggingIDs.map(\.uuidString).joined(separator: ","),
                                             forType: stagingDragType)
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                   endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggingIDs.removeAll()
        guard let pb = session.draggingPasteboard.string(forType: stagingDragType) else { return }
        let ids = pb.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
        if operation.contains(.delete) {
            // 拖入 Dock 废纸篓：源文件实际移入系统废纸篓，再清出暂存
            trashDraggedItems(items.filter { ids.contains($0.id) }.map(\.url))
            return
        }
        // .move：拖到目录完成移动
        if operation == .move {
            let before = items.count
            items.removeAll { ids.contains($0.id) }
            if items.count != before { delegate?.stagingCardDidChange(self) }
        }
    }

    /// 拖入 Dock 废纸篓：将暂存项对应的源文件移入系统废纸篓并清出暂存列表
    func trashDraggedItems(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // 仍留在暂存列表且磁盘上存在的条目才执行，避免重复回调误伤
            let live = urls.filter { url in
                self.items.contains { $0.sourcePath == url.path }
                    && FileManager.default.fileExists(atPath: url.path)
            }
            guard !live.isEmpty else { return }
            _ = Store.shared.trash(live)
            let paths = Set(live.map(\.path))
            let before = self.items.count
            self.items.removeAll { paths.contains($0.sourcePath) }
            if self.items.count != before { self.delegate?.stagingCardDidChange(self) }
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.move, .delete]
    }

    // MARK: - 右键菜单

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if tableView.selectedRowIndexes.isEmpty,
           tableView.clickedRow >= 0, tableView.clickedRow < items.count {
            tableView.selectRowIndexes(IndexSet(integer: tableView.clickedRow), byExtendingSelection: false)
        }
        let sel = selectedItems()
        let add = { (title: String, action: Selector, enabled: Bool) in
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            menu.addItem(item)
        }
        add("放置到目标卡片…".localized, #selector(placeSelectedTapped), !sel.isEmpty)
        add("在 Finder 中显示".localized, #selector(revealSelectedInFinder), !sel.isEmpty)
        menu.addItem(NSMenuItem.separator())
        add("移除".localized, #selector(removeSelected), !sel.isEmpty)
    }

    @objc private func placeSelectedTapped() {
        let ids = selectedItemIDs()
        guard !ids.isEmpty else { return }
        delegate?.stagingCard(self, chooseTargetForIDs: ids)
    }

    // MARK: - 拖入登记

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

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        validateDrop(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        validateDrop(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropHighlight = false
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHighlight = false
        needsDisplay = true
        let urls = extractDroppedURLs(from: sender)
        guard !urls.isEmpty else { return false }
        delegate?.stagingCardDidDropURLs(self, urls: urls)
        return true
    }

    private func validateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = !extractDroppedURLs(from: sender).isEmpty
        if ok != dropHighlight {
            dropHighlight = ok
            needsDisplay = true
        }
        return ok ? .move : []
    }
}

// MARK: - 主动触发拖拽的表格（与文件列表一致，保证拖出到目标卡片稳定）

private final class StagingTableView: NSTableView {
    weak var owner: StagingCardView?
    var onDragActiveChanged: ((Bool) -> Void)?
    /// 拖入 Dock 废纸篓等删除型投放点后回调（携带本次拖拽的源文件 URL）
    var onDragTrash: (([URL]) -> Void)?
    private var dragStart: NSPoint?
    private var originRow = -1
    private var initialSelection = IndexSet()
    private var started = false
    private var draggedURLs: [URL] = []

    override func mouseDown(with event: NSEvent) {
        // 起点须在 super 之前记录：super.mouseDown 的事件跟踪循环阻塞到 mouseUp，
        // 期间的 mouseDragged 依赖此处预置的起点才能启动拖拽会话
        dragStart = event.locationInWindow
        originRow = row(at: convert(event.locationInWindow, from: nil))
        initialSelection = selectedRowIndexes
        started = false
        draggedURLs = []
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, !started, originRow >= 0, let owner else { return }
        let cur = event.locationInWindow
        guard abs(cur.x - start.x) > 2.5 || abs(cur.y - start.y) > 2.5 else { return }
        started = true
        let rows = initialSelection.contains(originRow) ? initialSelection : IndexSet(integer: originRow)
        let items = rows.compactMap { row -> NSDraggingItem? in
            guard row < owner.items.count else { return nil }
            let item = owner.items[row]
            let pb = NSPasteboardItem()
            pb.fillFileDragPayload(url: item.url)
            let di = NSDraggingItem(pasteboardWriter: pb)
            let image = NSWorkspace.shared.icon(forFile: item.sourcePath)
            di.setDraggingFrame(NSRect(x: 0, y: 0, width: 32, height: 32), contents: image)
            return di
        }
        guard !items.isEmpty else { return }
        draggedURLs = rows.compactMap { $0 < owner.items.count ? owner.items[$0].url : nil }
        owner.draggingIDs = rows.compactMap { $0 < owner.items.count ? owner.items[$0].id : nil }
        onDragActiveChanged?(true)
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        originRow = -1
        initialSelection = []
        started = false
        super.mouseUp(with: event)
    }

    override func draggingSession(_ session: NSDraggingSession,
                                  endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let urls = draggedURLs
        draggedURLs = []
        onDragActiveChanged?(false)
        if operation.contains(.delete), !urls.isEmpty {
            // Dock 废纸篓只回传删除意图，移入废纸篓由拖拽源完成
            onDragTrash?(urls)
        }
    }

    override func draggingSession(_ session: NSDraggingSession,
                                  sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        if let owner, !owner.draggingIDs.isEmpty {
            session.draggingPasteboard.setString(owner.draggingIDs.map(\.uuidString).joined(separator: ","),
                                                 forType: stagingDragType)
        }
        // .delete：允许拖入 Dock 废纸篓等删除型投放点
        return [.move, .delete]
    }
}

// MARK: - 单行视图

private final class StagingRowView: NSView {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let sourceLabel = NSTextField(labelWithString: "")
    private let removeButton = StagingPillButton()
    private let warningLabel = NSTextField(labelWithString: "")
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
        if let sym = NSImage(systemSymbolName: "xmark", accessibilityDescription: "从待放置移除".localized) {
            removeButton.image = sym
            removeButton.imageScaling = .scaleProportionallyDown
        } else {
            removeButton.title = "✕"
            removeButton.font = AppFonts.font(10)
        }
        removeButton.contentTintColor = .secondaryLabelColor
        removeButton.toolTip = "从待放置移除".localized
        removeButton.target = self
        removeButton.action = #selector(removeTapped)
        addSubview(removeButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func removeTapped() { onRemove?() }

    func configure(item: StagingItem, colors: ThemeColors, accent: NSColor) {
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
        removeButton.fillColor = stagingSoftFill(for: colors, alpha: 0.10)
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
        (stagingIsDark(colors) ? NSColor.white.withAlphaComponent(0.07) : NSColor(white: 0, alpha: 0.06)).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
