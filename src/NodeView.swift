import AppKit

protocol NodeViewDelegate: AnyObject {
    func nodeView(_ view: NodeView, didMoveBy delta: NSPoint)
    func nodeViewDidEndDrag(_ view: NodeView)
    func nodeView(_ view: NodeView, didResizeTo size: NSSize)
    func nodeViewDidEndResize(_ view: NodeView)
    func nodeViewDidClose(_ view: NodeView)
    func nodeViewDidRequestMaximize(_ view: NodeView)
    func nodeViewDidRequestRestore(_ view: NodeView)
    func nodeViewDidRequestMinimize(_ view: NodeView)
    func nodeView(_ view: NodeView, didOpenFolder url: URL)
    func nodeView(_ view: NodeView, didOpenArchive url: URL)
    func nodeView(_ view: NodeView, didRequestRevealInCanvas url: URL)
    func nodeView(_ view: NodeView, didDropFiles urls: [URL], into directory: URL,
                  from sourceNodeID: UUID?, stagedIDs: [UUID], copy: Bool)
    func nodeView(_ view: NodeView, didStageURLs urls: [URL])
    func nodeViewAvailableCollections(_ view: NodeView) -> [(id: UUID, name: String)]
    func nodeView(_ view: NodeView, didRequestAddToCollection urls: [URL], collectionID: UUID?)
    func nodeViewDidChange(_ view: NodeView)
    func nodeViewDidScroll(_ view: NodeView)
    func nodeView(_ view: NodeView, didSelect urls: [URL])
    func nodeView(_ view: NodeView, didRequestSort field: SortField)
    func nodeView(_ view: NodeView, didChangeFilter kind: FileFilterKind, ext: String?)
    func nodeView(_ view: NodeView, didResizeColumns sizeWidth: CGFloat?, dateWidth: CGFloat?)
    func nodeView(_ view: NodeView, didRenamePaths changes: [(String, String)])
    func nodeViewDidTogglePin(_ view: NodeView)
    func nodeViewDidRequestCardMenu(_ view: NodeView)
    func nodeViewDidRequestEditNote(_ view: NodeView)
    func nodeView(_ view: NodeView, didSetFileMarks urls: [URL], mark: String?)
    func nodeView(_ view: NodeView, didToggleThumbnailMode enabled: Bool)
}

final class CardHeaderView: NSView {
    weak var owner: NodeView?
    private var dragStart: NSPoint?
    private var dragActive = false
    /// 独立窗口模式：卡片自带窗口按钮隐藏，由宿主窗口原生红绿灯接管；按下标题栏改为移动窗口
    private var standaloneWindowMode = false
    private let closeButton = NSButton()
    private var maximizeButton = NSButton()
    private var restoreButton = NSButton()
    private let minimizeButton = NSButton()
    private let filterButton = NSButton()
    private let thumbnailButton = NSButton()
    private let refreshButton = NSButton()
    private let pinButton = NSButton()
    let noteButton = NSButton()

    init(owner: NodeView) {
        self.owner = owner
        super.init(frame: .zero)
        wantsLayer = true
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.title = "✕"
        closeButton.font = AppFonts.font(12)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton)

        func makeWindowButton(symbol: String, fallback: String, toolTip: String, action: Selector, symbolSize: CGFloat? = nil) -> NSButton {
            let btn = NSButton()
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.toolTip = toolTip
            if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip) {
                if let size = symbolSize {
                    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
                    btn.image = sym.withSymbolConfiguration(config) ?? sym
                } else {
                    btn.image = sym
                }
                btn.imageScaling = .scaleProportionallyDown
            } else {
                btn.title = fallback
                btn.font = AppFonts.font(11)
            }
            btn.contentTintColor = .secondaryLabelColor
            btn.target = self
            btn.action = action
            btn.translatesAutoresizingMaskIntoConstraints = false
            return btn
        }

        maximizeButton = makeWindowButton(symbol: "square",
                                          fallback: "□", toolTip: "最大化此卡片".localized, action: #selector(maximizeTapped), symbolSize: 11)
        restoreButton = makeWindowButton(symbol: "square",
                                         fallback: "□", toolTip: "恢复卡片".localized, action: #selector(restoreTapped), symbolSize: 11)
        restoreButton.isHidden = true
        addSubview(maximizeButton)
        addSubview(restoreButton)

        minimizeButton.bezelStyle = .inline
        minimizeButton.isBordered = false
        minimizeButton.toolTip = "最小化此卡片为图标".localized
        if let sym = NSImage(systemSymbolName: "minus", accessibilityDescription: "最小化".localized) {
            minimizeButton.image = sym
            minimizeButton.imageScaling = .scaleProportionallyDown
        } else {
            minimizeButton.title = "—"
            minimizeButton.font = AppFonts.font(13)
        }
        minimizeButton.contentTintColor = .secondaryLabelColor
        minimizeButton.target = self
        minimizeButton.action = #selector(minimizeTapped)
        minimizeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(minimizeButton)

        filterButton.bezelStyle = .inline
        filterButton.isBordered = false
        filterButton.wantsLayer = true
        filterButton.layer?.cornerRadius = 5
        filterButton.toolTip = "按类型筛选".localized
        if let sym = NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: "筛选".localized) {
            filterButton.image = sym
            filterButton.imageScaling = .scaleProportionallyDown
        } else {
            filterButton.title = "筛选".localized
            filterButton.font = AppFonts.font(11)
        }
        filterButton.target = self
        filterButton.action = #selector(filterTapped)
        filterButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(filterButton)

        thumbnailButton.bezelStyle = .inline
        thumbnailButton.isBordered = false
        thumbnailButton.wantsLayer = true
        thumbnailButton.layer?.cornerRadius = 5
        thumbnailButton.toolTip = "切换为缩略图".localized
        if let sym = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "缩略图视图".localized) {
            thumbnailButton.image = sym
            thumbnailButton.imageScaling = .scaleProportionallyDown
        } else {
            thumbnailButton.title = "▦"
            thumbnailButton.font = AppFonts.font(11)
        }
        thumbnailButton.target = self
        thumbnailButton.action = #selector(thumbnailTapped)
        thumbnailButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumbnailButton)

        refreshButton.bezelStyle = .inline
        refreshButton.isBordered = false
        refreshButton.toolTip = "重新检索".localized
        if let sym = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "重新检索".localized) {
            refreshButton.image = sym
            refreshButton.imageScaling = .scaleProportionallyDown
        } else {
            refreshButton.title = "↻"
            refreshButton.font = AppFonts.font(11)
        }
        refreshButton.contentTintColor = .secondaryLabelColor
        refreshButton.target = self
        refreshButton.action = #selector(refreshTapped)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        refreshButton.isHidden = true
        addSubview(refreshButton)

        pinButton.bezelStyle = .inline
        pinButton.isBordered = false
        pinButton.toolTip = "固定 / 取消固定在画布上".localized
        if let sym = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "固定".localized) {
            pinButton.image = sym
            pinButton.imageScaling = .scaleProportionallyDown
        } else {
            pinButton.title = "📌"
            pinButton.font = AppFonts.font(11)
        }
        pinButton.contentTintColor = .secondaryLabelColor
        pinButton.target = self
        pinButton.action = #selector(pinTapped)
        pinButton.translatesAutoresizingMaskIntoConstraints = false
        pinButton.isHidden = true
        addSubview(pinButton)

        noteButton.bezelStyle = .inline
        noteButton.isBordered = false
        noteButton.toolTip = "卡片便签…".localized
        if let sym = NSImage(systemSymbolName: "note.text", accessibilityDescription: "便签".localized) {
            noteButton.image = sym
            noteButton.imageScaling = .scaleProportionallyDown
        } else {
            noteButton.title = "✎"
            noteButton.font = AppFonts.font(11)
        }
        noteButton.contentTintColor = .secondaryLabelColor
        noteButton.identifier = CardNoteEditor.noteButtonIdentifier
        noteButton.target = self
        noteButton.action = #selector(noteTapped)
        noteButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(noteButton)

        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),

            // 与 macOS 窗口按钮顺序一致：关闭 → 最小化 → 最大化/恢复
            minimizeButton.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 4),
            minimizeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            minimizeButton.widthAnchor.constraint(equalToConstant: 20),
            minimizeButton.heightAnchor.constraint(equalToConstant: 22),

            maximizeButton.leadingAnchor.constraint(equalTo: minimizeButton.trailingAnchor, constant: 4),
            maximizeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            maximizeButton.widthAnchor.constraint(equalToConstant: 22),
            maximizeButton.heightAnchor.constraint(equalToConstant: 22),

            restoreButton.leadingAnchor.constraint(equalTo: minimizeButton.trailingAnchor, constant: 4),
            restoreButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            restoreButton.widthAnchor.constraint(equalToConstant: 22),
            restoreButton.heightAnchor.constraint(equalToConstant: 22),

            thumbnailButton.trailingAnchor.constraint(equalTo: filterButton.leadingAnchor, constant: -2),
            thumbnailButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbnailButton.widthAnchor.constraint(equalToConstant: 22),
            thumbnailButton.heightAnchor.constraint(equalToConstant: 22),

            noteButton.trailingAnchor.constraint(equalTo: thumbnailButton.leadingAnchor, constant: -2),
            noteButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            noteButton.widthAnchor.constraint(equalToConstant: 22),
            noteButton.heightAnchor.constraint(equalToConstant: 22),

            pinButton.trailingAnchor.constraint(equalTo: noteButton.leadingAnchor, constant: -2),
            pinButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: 22),
            pinButton.heightAnchor.constraint(equalToConstant: 22),

            refreshButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -2),
            refreshButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 22),
            refreshButton.heightAnchor.constraint(equalToConstant: 22),

            filterButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            filterButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            filterButton.widthAnchor.constraint(equalToConstant: 24),
            filterButton.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateFilterState(active: Bool, color: NSColor, secondary: NSColor) {
        filterButton.contentTintColor = active ? color : secondary
        filterButton.layer?.backgroundColor = active ? color.withAlphaComponent(0.20).cgColor : NSColor.clear.cgColor
    }

    var showsMinimizeButton: Bool { !minimizeButton.isHidden }

    func updateMaximizeState(_ maximized: Bool) {
        maximizeButton.isHidden = maximized
        restoreButton.isHidden = !maximized
        minimizeButton.isHidden = false
    }

    func updateButtonColors(_ color: NSColor) {
        closeButton.contentTintColor = color
        maximizeButton.contentTintColor = color
        restoreButton.contentTintColor = color
        minimizeButton.contentTintColor = color
        refreshButton.contentTintColor = color
        pinButton.contentTintColor = pinned ? NSColor.controlAccentColor : color
        noteButton.contentTintColor = owner?.noteHasContent == true ? (owner?.noteAccent ?? color) : color
        updateThumbnailState(owner?.fileList.thumbnailMode ?? false)
    }

    func updateThumbnailState(_ enabled: Bool) {
        let active = owner?.branchColor ?? NSColor.controlAccentColor
        let idle = owner?.colors.secondary ?? NSColor.secondaryLabelColor
        let symbol = enabled ? "list.bullet" : "square.grid.2x2"
        let tip = enabled ? "切换为列表".localized : "切换为缩略图".localized
        thumbnailButton.toolTip = tip
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) {
            thumbnailButton.image = sym
            thumbnailButton.imageScaling = .scaleProportionallyDown
        }
        thumbnailButton.contentTintColor = enabled ? active : idle
        thumbnailButton.layer?.backgroundColor = enabled
            ? active.withAlphaComponent(0.16).cgColor : NSColor.clear.cgColor
    }

    var pinned: Bool = false {
        didSet { pinButton.contentTintColor = pinned ? NSColor.controlAccentColor : (owner?.colors.secondary ?? .secondaryLabelColor) }
    }

    /// 独立窗口模式：隐藏卡片自带的关闭／最小化／最大化／还原按钮，原生红绿灯顶替其位
    func setStandaloneWindowMode(_ on: Bool) {
        standaloneWindowMode = on
        closeButton.isHidden = on
        minimizeButton.isHidden = on
        maximizeButton.isHidden = on
        restoreButton.isHidden = on
        if !on { updateMaximizeState(owner?.isMaximized ?? false) }
    }

    func updateSearchCardState(_ isSearchCard: Bool, pinned: Bool) {
        refreshButton.isHidden = !isSearchCard
        pinButton.isHidden = !isSearchCard
        self.pinned = pinned
    }

    func updateNoteState(hasContent: Bool, accent: NSColor, color: NSColor) {
        noteButton.contentTintColor = hasContent ? accent : color
        noteButton.layer?.backgroundColor = hasContent ? accent.withAlphaComponent(0.16).cgColor : NSColor.clear.cgColor
        noteButton.layer?.cornerRadius = 5
    }

    @objc private func closeTapped() { owner?.delegate?.nodeViewDidClose(owner!) }
    @objc private func maximizeTapped() { if let o = owner { o.delegate?.nodeViewDidRequestMaximize(o) } }
    @objc private func restoreTapped() { if let o = owner { o.delegate?.nodeViewDidRequestRestore(o) } }
    @objc private func minimizeTapped() { if let o = owner { o.delegate?.nodeViewDidRequestMinimize(o) } }
    @objc private func refreshTapped() { owner?.refresh() }
    @objc private func pinTapped() { if let o = owner { o.delegate?.nodeViewDidTogglePin(o) } }
    @objc private func noteTapped() { if let o = owner { o.delegate?.nodeViewDidRequestEditNote(o) } }

    @objc private func filterTapped() {
        guard let owner = owner else { return }
        owner.fileList.popUpFilterMenu(from: filterButton)
    }

    @objc private func thumbnailTapped() {
        owner?.toggleThumbnailMode()
    }

    override func mouseDown(with event: NSEvent) {
        if standaloneWindowMode {
            // 独立窗口：双击标题栏在最大化与还原间切换，单击按下则拖动窗口
            if event.clickCount == 2 {
                owner?.onHeaderDoubleClick?()
            } else {
                owner?.window?.performDrag(with: event)
            }
            return
        }
        dragStart = event.locationInWindow
        dragActive = false
        // 明确消费按下事件，避免窗口背景拖动机制接管
    }

    override func mouseDragged(with event: NSEvent) {
        guard !standaloneWindowMode else { return }
        guard let start = dragStart, let owner = owner else { return }
        let cur = event.locationInWindow
        if !dragActive {
            guard abs(cur.x - start.x) > 2 || abs(cur.y - start.y) > 2 else { return }
            dragActive = true
            dragStart = cur
            return
        }
        let delta = NSPoint(x: cur.x - start.x, y: cur.y - start.y)
        dragStart = cur
        owner.delegate?.nodeView(owner, didMoveBy: delta)
    }

    override func mouseUp(with event: NSEvent) {
        guard !standaloneWindowMode else { return }
        if dragActive, let owner = owner {
            owner.delegate?.nodeViewDidEndDrag(owner)
        }
        dragStart = nil
        dragActive = false
    }

    override func rightMouseDown(with event: NSEvent) {
        if let owner = owner { owner.delegate?.nodeViewDidRequestCardMenu(owner) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let owner = owner else { return }
        owner.drawCardHeader(self)
    }
}

// MARK: - 卡片右下角缩放手柄

final class CardResizeHandleView: NSView {
    weak var owner: NodeView?
    private var lastPoint: NSPoint?
    private var didResize = false

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        lastPoint = event.locationInWindow
        didResize = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = lastPoint, let owner = owner else { return }
        let cur = event.locationInWindow
        let scale = max(0.1, owner.zoomScale)
        // 窗口坐标 y 向上，卡片逻辑坐标 y 向下：向下拖动手柄即增加高度
        let dw = (cur.x - last.x) / scale
        let dh = -(cur.y - last.y) / scale
        let current = owner.logicalSize
        let size = NSSize(
            width: max(NodeView.minCardWidth, current.width + dw),
            height: max(NodeView.minCardHeight, current.height + dh)
        )
        lastPoint = cur
        didResize = true
        owner.setCardSize(size)
        owner.delegate?.nodeView(owner, didResizeTo: size)
    }

    override func mouseUp(with event: NSEvent) {
        if didResize, let owner = owner { owner.delegate?.nodeViewDidEndResize(owner) }
        lastPoint = nil
        didResize = false
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let owner = owner else { return }
        owner.colors.secondary.withAlphaComponent(0.85).setStroke()
        let path = NSBezierPath()
        for i in 0..<3 {
            let off = CGFloat(i) * 4
            path.move(to: NSPoint(x: bounds.maxX - 4 - off, y: bounds.minY + 3))
            path.line(to: NSPoint(x: bounds.maxX - 3, y: bounds.minY + 4 + off))
        }
        path.lineWidth = 1.4
        path.stroke()
    }
}

/// 拖拽悬停时的落点预览胶囊：显示「将移动 / 复制 / 放置 N 项到目标」
final class DropPreviewView: NSView {
    private var text: String = ""
    private var subtitle: String?
    private var warning = false
    private var colors: ThemeColors?
    private var accent: NSColor = .controlAccentColor

    override var isFlipped: Bool { true }

    func present(text: String, warning: Bool, colors: ThemeColors, accent: NSColor, subtitle: String? = nil) {
        self.text = text
        self.subtitle = subtitle
        self.warning = warning
        self.colors = colors
        self.accent = accent
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let colors, !text.isEmpty else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        let fill = warning ? NSColor.systemOrange.withAlphaComponent(0.16) : colors.cardHeader.withAlphaComponent(0.97)
        fill.setFill()
        path.fill()
        (warning ? NSColor.systemOrange.withAlphaComponent(0.85) : accent.withAlphaComponent(0.50)).setStroke()
        path.lineWidth = 1
        path.stroke()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(11.5, weight: .medium),
            .foregroundColor: warning ? NSColor.systemOrange : colors.primary
        ]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let sub = subtitle as NSString?
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(10),
            .foregroundColor: colors.secondary
        ]
        let subSize = sub?.size(withAttributes: subAttrs) ?? .zero
        let gap: CGFloat = sub == nil ? 0 : 3
        let totalH = size.height + gap + subSize.height
        let y0 = (bounds.height - totalH) / 2
        ns.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: y0), withAttributes: attrs)
        if let sub {
            sub.draw(at: NSPoint(x: (bounds.width - subSize.width) / 2, y: y0 + size.height + gap),
                     withAttributes: subAttrs)
        }
    }
}

final class NodeView: NSView, FileListViewDelegate {
    let nodeID: UUID
    var nodeURL: URL
    var branchColor: NSColor
    var header: CardHeaderView!
    /// 快捷按钮栏（后退/前进/撤销/重做），仅独立窗口模式下显示
    let toolbar = CardToolbarView()
    /// 独立窗口模式下的状态联动钩子：选中变化 / 列表内容变化时由画布刷新窗口状态栏与按钮态
    var onSelectionChanged: (() -> Void)?
    var onContentChanged: (() -> Void)?
    /// 独立窗口模式下双击标题栏（由 CardHeaderView 触发）
    var onHeaderDoubleClick: (() -> Void)?
    let fileList: FileListView
    let noteBar = CardNoteBarView()
    /// 圆角裁剪蒙版：保留阴影（masksToBounds = false）的同时，裁掉标题栏与列表在四角溢出的方形白角
    private let cornerMask = CAShapeLayer()
    private var noteBarHeightConstraint: NSLayoutConstraint?
    private var toolbarHeightConstraint: NSLayoutConstraint?
    var colors: ThemeColors
    var style: AppearanceStyle = .classic
    var compact: Bool = false
    var highlighted: Bool = false {
        didSet { syncLayerBorder() }
    }
    /// 从选集追溯来源时，已打开的来源卡片浮出一圈淡色高亮
    var isSourceHighlighted: Bool = false {
        didSet { syncLayerBorder() }
    }
    var isCanvasSelected: Bool = false {
        didSet { syncLayerBorder() }
    }
    private func syncLayerBorder() {
        let crisp = style == .crisp
        if isSourceHighlighted {
            layer?.borderColor = Palette.color(0).withAlphaComponent(0.62).cgColor
            layer?.borderWidth = crisp ? 2.8 : 3.4
            return
        }
        let active = highlighted || isCanvasSelected
        let color = highlighted ? branchColor : (isCanvasSelected ? NSColor.controlAccentColor : branchColor)
        let alpha: CGFloat = crisp ? (active ? 0.95 : 0.62) : (active ? 1 : 0.92)
        layer?.borderColor = color.withAlphaComponent(alpha).cgColor
        layer?.borderWidth = highlighted ? (crisp ? 2.6 : 3.5)
            : (isCanvasSelected ? (crisp ? 2.2 : 3) : (crisp ? 1.5 : 2))
    }
    var isMaximized: Bool = false {
        didSet {
            header?.updateMaximizeState(isMaximized)
            resizeHandle.isHidden = compact || isMaximized
        }
    }
    /// 独立窗口模式：卡片被托出为独立窗口后，隐藏卡片自带窗口按钮、抹平圆角与阴影以贴合窗口轮廓
    var standaloneWindowMode: Bool = false {
        didSet {
            guard standaloneWindowMode != oldValue else { return }
            header?.setStandaloneWindowMode(standaloneWindowMode)
            resizeHandle.isHidden = compact || isMaximized || standaloneWindowMode
            toolbar.isHidden = !standaloneWindowMode
            toolbarHeightConstraint?.constant = standaloneWindowMode ? CardToolbarView.height : 0
            if standaloneWindowMode {
                layer?.mask = nil
                layer?.cornerRadius = 0
                layer?.shadowOpacity = 0
                layer?.shadowRadius = 0
                layer?.borderWidth = 0
            } else {
                layer?.mask = cornerMask
                applyTheme(colors: colors, style: style, compact: compact,
                           sortField: fileList.sortField, ascending: fileList.sortAscending)
            }
        }
    }
    var itemCount: Int = 0
    var zoomScale: CGFloat = 1 {
        didSet { fileList.zoomScale = zoomScale }
    }
    /// 搜索结果卡片参数
    var searchQuery: String?
    var searchScope: String?
    var searchRoots: [String] = []
    var includeContent: Bool = false
    var isPinned: Bool = false
    var noteText: String = ""
    var noteColorHex: String = ""
    var noteHasContent: Bool { !noteText.isEmpty || !noteColorHex.isEmpty }
    var noteAccent: NSColor { colorFromHex(noteColorHex) ?? branchColor }
    var noteBarHeight: CGFloat { noteHasContent ? CardNoteBarView.barHeight : 0 }
    /// 便签编辑窗口的锚点：优先底部便签条，没有便签时锚定标题栏便签按钮
    var noteAnchorView: NSView { noteBar.isHidden ? header.noteButton : noteBar }
    var onNoteChanged: (() -> Void)?
    var onDragActiveChanged: ((Bool) -> Void)? {
        didSet { fileList.onDragActiveChanged = onDragActiveChanged }
    }
    var onExternalDragHover: ((Bool) -> Void)?
    var isSearchCard: Bool { searchQuery != nil }
    /// 非空表示该卡片展示压缩包内容（nodeURL 指向隐藏缓存目录）
    var archivePath: String?
    var isArchiveCard: Bool { archivePath != nil }
    /// 卡片位于逻辑坐标容器中，bounds 与 frame 保持 1:1，内部所有视图按逻辑尺寸布局
    var logicalSize: NSSize { bounds.size }
    weak var delegate: NodeViewDelegate?

    static let cardWidth: CGFloat = 456
    static let cardHeight: CGFloat = 432
    static let minCardWidth: CGFloat = 320
    static let minCardHeight: CGFloat = 240

    private let resizeHandle = CardResizeHandleView()
    private let dropPreview = DropPreviewView()
    private var dropPreviewWidth: NSLayoutConstraint!

    init(nodeID: UUID, url: URL, color: NSColor, colors: ThemeColors, sortField: SortField, ascending: Bool,
         filterKind: FileFilterKind = .all, filterExtension: String? = nil,
         sizeWidth: CGFloat? = nil, dateWidth: CGFloat? = nil,
         size: NSSize = NSSize(width: cardWidth, height: cardHeight),
         searchQuery: String? = nil, searchScope: String? = nil, searchRoots: [String] = [],
         includeContent: Bool = false, pinned: Bool = false, archivePath: String? = nil,
         thumbnailMode: Bool = false, fileMarks: [String: String] = [:]) {
        self.nodeID = nodeID
        self.nodeURL = url
        self.branchColor = color
        self.colors = colors
        self.archivePath = archivePath
        self.searchQuery = searchQuery
        self.searchScope = searchScope
        self.searchRoots = searchRoots
        self.includeContent = includeContent
        self.isPinned = pinned
        let external: [FileEntry]? = searchQuery != nil ? [] : nil
        self.fileList = FileListView(nodeID: nodeID, directoryURL: url, colors: colors,
                                     accent: color, filterKind: filterKind, filterExtension: filterExtension,
                                     sizeWidth: sizeWidth, dateWidth: dateWidth, externalEntries: external)
        self.fileList.thumbnailMode = thumbnailMode
        self.fileList.fileMarks = fileMarks
        self.fileList.sortField = sortField
        self.fileList.sortAscending = ascending
        if searchQuery == nil { self.fileList.reload() }
        super.init(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height))
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true
        cornerMask.fillColor = NSColor.black.cgColor
        layer?.mask = cornerMask
        registerForDraggedTypes([.fileURL, internalDragType])

        header = CardHeaderView(owner: self)
        header.translatesAutoresizingMaskIntoConstraints = false
        fileList.translatesAutoresizingMaskIntoConstraints = false
        resizeHandle.owner = self
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        noteBar.translatesAutoresizingMaskIntoConstraints = false
        noteBar.onTapped = { [weak self] in
            guard let self = self else { return }
            self.delegate?.nodeViewDidRequestEditNote(self)
        }
        addSubview(header)
        addSubview(toolbar)
        addSubview(noteBar)
        addSubview(fileList)
        addSubview(resizeHandle)
        dropPreview.translatesAutoresizingMaskIntoConstraints = false
        dropPreview.isHidden = true
        addSubview(dropPreview)
        let noteHeight = noteBar.heightAnchor.constraint(equalToConstant: 0)
        noteBarHeightConstraint = noteHeight
        toolbar.isHidden = true
        let toolbarHeight = toolbar.heightAnchor.constraint(equalToConstant: 0)
        toolbarHeightConstraint = toolbarHeight
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 36),
            toolbar.topAnchor.constraint(equalTo: header.bottomAnchor),
            toolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            toolbarHeight,
            fileList.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            fileList.leadingAnchor.constraint(equalTo: leadingAnchor),
            fileList.trailingAnchor.constraint(equalTo: trailingAnchor),
            fileList.bottomAnchor.constraint(equalTo: noteBar.topAnchor),
            noteBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            noteBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            noteBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            noteHeight,
            resizeHandle.trailingAnchor.constraint(equalTo: trailingAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: bottomAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: 22),
            resizeHandle.heightAnchor.constraint(equalToConstant: 22)
        ])
        dropPreviewWidth = dropPreview.widthAnchor.constraint(equalToConstant: 160)
        NSLayoutConstraint.activate([
            dropPreview.topAnchor.constraint(equalTo: fileList.topAnchor, constant: 8),
            dropPreview.centerXAnchor.constraint(equalTo: centerXAnchor),
            dropPreview.heightAnchor.constraint(equalToConstant: 26),
            dropPreviewWidth
        ])
        fileList.delegate = self
        fileList.zoomScale = zoomScale
        fileList.rejectsDrops = isArchiveCard
        fileList.onDragHover = { [weak self] on in self?.highlighted = on }
        fileList.onFilterStateChanged = { [weak self] in self?.syncFilterButton() }
        fileList.onSetFileMarks = { [weak self] urls, mark in
            guard let self else { return }
            self.delegate?.nodeView(self, didSetFileMarks: urls, mark: mark)
        }
        fileList.onDropPreview = { [weak self] urls, dest, copy, risk, staged in
            guard let self else { return }
            let resolved: DropRisk = self.isArchiveCard ? .readOnlyArchive
                : (self.isSearchCard ? .readOnlySearchCard : risk)
            self.showDropPreview(urls: urls, dest: dest, copy: copy, risk: resolved, staged: staged)
            self.onExternalDragHover?(true)
        }
        fileList.onDropPreviewEnd = { [weak self] in
            self?.hideDropPreview()
            self?.onExternalDragHover?(false)
        }
        noteBar.colors = colors
        itemCount = fileList.entries.count
        header.updateSearchCardState(isSearchCard, pinned: isPinned)
        applyTheme(colors: colors, style: style, compact: compact, sortField: fileList.sortField, ascending: fileList.sortAscending)
        if isSearchCard { refresh() }
    }

    /// 同步圆角蒙版与阴影路径，使卡片内容与阴影都严格贴合圆角轮廓
    private func updateCornerMask() {
        let radius = layer?.cornerRadius ?? 10
        let rect = CGRect(origin: .zero, size: bounds.size)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        cornerMask.frame = rect
        cornerMask.path = path
        layer?.shadowPath = path
    }

    override func layout() {
        super.layout()
        updateCornerMask()
    }

    /// 在逻辑坐标容器中的完整定位（frame 与 bounds 同为逻辑尺寸）
    func setLogicalFrame(_ f: NSRect) {
        // 必须先设 frame 再设 bounds：AppKit 的 setFrame 会按新旧 frame 尺寸比例缩放 bounds，
        // 若先设 bounds 会被反向缩放，导致最大化恢复等内容被非等比放大并溢出卡片
        frame = f
        bounds = NSRect(origin: .zero, size: f.size)
        updateCornerMask()
        resizeHandle.needsDisplay = true
    }

    /// size 为逻辑尺寸，保持 frame 与 bounds 一致
    func setCardSize(_ size: NSSize) {
        var f = frame
        f.size = size
        frame = f
        bounds = NSRect(origin: .zero, size: size)
        updateCornerMask()
        resizeHandle.needsDisplay = true
    }

    func applyTheme(colors: ThemeColors, style: AppearanceStyle, compact: Bool, sortField: SortField, ascending: Bool) {
        self.colors = colors
        self.style = style
        self.compact = compact
        fileList.applyTheme(colors, accent: branchColor, sortField: sortField, ascending: ascending)
        fileList.compact = compact
        layer?.cornerRadius = style == .crisp ? 11 : (style == .floating ? 14 : (style == .sunken ? 8 : 10))
        syncLayerBorder()
        resizeHandle.isHidden = compact || isMaximized
        layer?.backgroundColor = (style == .floating ? colors.card.withAlphaComponent(0.9) : colors.card).cgColor
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = style == .crisp ? 0.08 : (style == .floating ? 0.28 : 0.12)
        layer?.shadowRadius = style == .crisp ? 10 : (style == .floating ? 18 : 6)
        layer?.shadowOffset = NSSize(width: 0, height: style == .crisp ? -2 : -3)
        updateCornerMask()
        header.updateButtonColors(colors.secondary)
        toolbar.colors = colors
        header.updateSearchCardState(isSearchCard, pinned: isPinned)
        header.needsDisplay = true
        syncFilterButton()
        syncNoteDisplay()
    }

    func updateBranchColor(_ color: NSColor) {
        branchColor = color
        fileList.applyTheme(colors, accent: color, sortField: fileList.sortField, ascending: fileList.sortAscending)
        syncLayerBorder()
        syncFilterButton()
        syncNoteDisplay()
        header?.needsDisplay = true
        needsDisplay = true
    }

    func updateNote(text: String, colorHex: String) {
        noteText = text
        noteColorHex = colorHex
        syncNoteDisplay()
        onNoteChanged?()
    }

    private func syncNoteDisplay() {
        noteBar.text = noteText
        noteBar.accent = noteAccent
        noteBar.colors = colors
        noteBar.toolTip = noteText
        noteBar.isHidden = !noteHasContent
        noteBarHeightConstraint?.constant = noteBarHeight
        header?.updateNoteState(hasContent: noteHasContent, accent: noteAccent, color: colors.secondary)
    }

    private func syncFilterButton() {
        header?.updateFilterState(active: fileList.isFilterActive, color: branchColor, secondary: colors.secondary)
    }

    func drawCardHeader(_ view: NSView) {
        colors.cardHeader.setFill()
        view.bounds.fill()
        colors.separator.setFill()
        NSRect(x: 0, y: 0, width: view.bounds.width, height: 1).fill()

        let title: String
        let icon: NSImage
        if isSearchCard {
            title = L10n.fmt("搜索：%@", String(searchQuery ?? ""))
            icon = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "搜索".localized) ?? NSImage()
        } else if let archivePath {
            let archiveURL = URL(fileURLWithPath: archivePath)
            title = archiveURL.lastPathComponent.isEmpty ? archivePath : archiveURL.lastPathComponent
            icon = NSWorkspace.shared.icon(forFile: archivePath)
        } else {
            title = nodeURL.lastPathComponent.isEmpty ? nodeURL.path : nodeURL.lastPathComponent
            icon = NSWorkspace.shared.icon(forFile: nodeURL.path)
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(13, weight: .semibold),
            .foregroundColor: colors.primary
        ]
        let countAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(11.5),
            .foregroundColor: colors.secondary
        ]
        let count = "\(itemCount)" as NSString
        let cw = count.size(withAttributes: countAttrs).width

        // 按左右按钮实际占位预留安全区，标题与计数作为一个整体居中，避免与按钮或彼此重叠
        let leftReserve: CGFloat = 8 + 22 + 4 + 20 + 4 + 22
        let rightReserve: CGFloat = 6 + 24 + 2 + 24 + 2 + 22 + (isSearchCard ? 2 + 22 + 2 + 22 : 0)
        let available = max(60, view.bounds.width - leftReserve - rightReserve - 16)
        let maxTitleW = max(40, available - 16 - 6 - 8 - cw)
        let nsTitle = title as NSString
        var displayTitle = nsTitle
        var titleWidth = nsTitle.size(withAttributes: attrs).width
        if titleWidth > maxTitleW {
            var lo = 0, hi = nsTitle.length
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                let candidate = nsTitle.substring(to: mid) + "…"
                if (candidate as NSString).size(withAttributes: attrs).width <= maxTitleW {
                    lo = mid
                } else {
                    hi = mid - 1
                }
            }
            displayTitle = (nsTitle.substring(to: lo) + "…") as NSString
            titleWidth = displayTitle.size(withAttributes: attrs).width
        }
        let totalW: CGFloat = 16 + 6 + titleWidth + 8 + cw
        let startX = view.bounds.midX - totalW / 2
        let iconRect = NSRect(x: startX, y: 10, width: 16, height: 16)
        if isSearchCard {
            let tinted = icon.copy() as? NSImage
            tinted?.isTemplate = true
            branchColor.setFill()
            NSRect(x: iconRect.minX + 2, y: iconRect.minY + 2, width: 12, height: 12).fill()
            tinted?.draw(in: iconRect)
        } else {
            icon.draw(in: iconRect)
        }
        displayTitle.draw(
            in: NSRect(x: iconRect.maxX + 6, y: 9.5, width: titleWidth + 2, height: 18),
            withAttributes: attrs
        )
        count.draw(in: NSRect(x: iconRect.maxX + 6 + titleWidth + 8, y: 10.5, width: cw + 4, height: 16),
                   withAttributes: countAttrs)
    }

    func updateNodeURL(_ url: URL) {
        guard !isSearchCard else { return }
        nodeURL = url
        fileList.directoryURL = url
        fileList.reload()
        header?.needsDisplay = true
    }

    // MARK: - 缩略图视图与文件标记

    func toggleThumbnailMode() {
        fileList.thumbnailMode.toggle()
        header.updateThumbnailState(fileList.thumbnailMode)
        delegate?.nodeView(self, didToggleThumbnailMode: fileList.thumbnailMode)
    }

    func updateFileMarks(_ marks: [String: String]) {
        if fileList.fileMarks != marks { fileList.fileMarks = marks }
    }

    // MARK: - 拖拽落点预览

    private func truncatedDropText(_ text: String, maxWidth: CGFloat, font: NSFont) -> String {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let ns = text as NSString
        if ns.size(withAttributes: attrs).width <= maxWidth { return text }
        var lo = 0, hi = ns.length
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            let candidate = ns.substring(to: mid) + "…"
            if (candidate as NSString).size(withAttributes: attrs).width <= maxWidth {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return ns.substring(to: lo) + "…"
    }

    private func showDropPreview(urls: [URL], dest: URL, copy: Bool, risk: DropRisk, staged: Bool) {
        guard !urls.isEmpty else { hideDropPreview(); return }
        let count = urls.count
        let destName = dest.path == "/" ? "Macintosh HD"
            : (dest.lastPathComponent.isEmpty ? dest.path : dest.lastPathComponent)
        let title: String
        switch risk {
        case .readOnlyArchive:
            title = "压缩包内容为只读缓存，无法放入".localized
        case .readOnlySearchCard:
            title = "搜索结果卡片为只读，无法放入".localized
        case .systemDirectory:
            if staged {
                title = L10n.fmt("将放置 %@ 项到“%@”（系统目录）", String(count), destName)
            } else {
                title = L10n.fmt(copy ? "将复制 %@ 项到“%@”（系统目录）" : "将移动 %@ 项到“%@”（系统目录）",
                                 String(count), destName)
            }
        case .remoteMirror:
            if staged {
                title = L10n.fmt("将放置 %@ 项到“%@”（远程镜像）", String(count), destName)
            } else {
                title = L10n.fmt(copy ? "将复制 %@ 项到“%@”（远程镜像）" : "将移动 %@ 项到“%@”（远程镜像）",
                                 String(count), destName)
            }
        case .normal:
            if staged {
                title = L10n.fmt("将放置 %@ 项到“%@”", String(count), destName)
            } else {
                title = L10n.fmt(copy ? "将复制 %@ 项到“%@”" : "将移动 %@ 项到“%@”", String(count), destName)
            }
        }
        let font = AppFonts.font(11.5, weight: .medium)
        let maxTextW: CGFloat = 280
        let fitted = truncatedDropText(title, maxWidth: maxTextW, font: font)
        let textW = ceil((fitted as NSString).size(withAttributes: [.font: font]).width)
        dropPreviewWidth.constant = max(70, min(maxTextW, textW) + 24)
        dropPreview.isHidden = false
        dropPreview.present(text: fitted, warning: risk.isWarning, colors: colors, accent: branchColor)
    }

    private func hideDropPreview() {
        if !dropPreview.isHidden { dropPreview.isHidden = true }
    }

    /// 搜索结果卡片按保存的查询条件重新检索；普通卡片刷新目录
    func refresh() {
        guard isSearchCard, let q = searchQuery else { fileList.reload(); return }
        let scope = FileSearchScope(rawValue: searchScope ?? "") ?? .openCards
        let roots = searchRoots.map { URL(fileURLWithPath: $0) }
        FileSearchEngine.shared.search(query: q, scope: scope, roots: roots,
                                       includeContent: includeContent,
                                       cancelPrevious: false) { [weak self] hits, _ in
            guard let self = self else { return }
            let items = hits.map { FileEntry(url: $0.url, name: $0.name, isDirectory: $0.isDirectory,
                                             size: $0.size, modified: $0.modified) }
            self.fileList.setExternalEntries(items)
            self.itemCount = self.fileList.entries.count
            self.header.needsDisplay = true
        }
    }

    // MARK: - FileListViewDelegate

    func fileListView(_ view: FileListView, didOpenFolder url: URL, from nodeID: UUID) {
        delegate?.nodeView(self, didOpenFolder: url)
    }

    func fileListView(_ view: FileListView, didOpenArchive url: URL, from nodeID: UUID) {
        delegate?.nodeView(self, didOpenArchive: url)
    }

    func fileListView(_ view: FileListView, didRequestRevealInCanvas url: URL, from nodeID: UUID) {
        delegate?.nodeView(self, didRequestRevealInCanvas: url)
    }

    func fileListViewDidChange(_ view: FileListView) {
        itemCount = view.entries.count
        header.needsDisplay = true
        onContentChanged?()
        delegate?.nodeViewDidChange(self)
    }

    func fileListViewDidScroll(_ view: FileListView) {
        delegate?.nodeViewDidScroll(self)
    }

    func fileListView(_ view: FileListView, didSelect urls: [URL]) {
        onSelectionChanged?()
        delegate?.nodeView(self, didSelect: urls)
    }

    func fileListView(_ view: FileListView, didRequestSort field: SortField) {
        delegate?.nodeView(self, didRequestSort: field)
    }

    func fileListView(_ view: FileListView, didChangeFilter kind: FileFilterKind, ext: String?) {
        delegate?.nodeView(self, didChangeFilter: kind, ext: ext)
    }

    func fileListView(_ view: FileListView, didResizeColumns sizeWidth: CGFloat?, dateWidth: CGFloat?) {
        delegate?.nodeView(self, didResizeColumns: sizeWidth, dateWidth: dateWidth)
    }

    func fileListView(_ view: FileListView, didDropURLs urls: [URL], into directory: URL,
                      from sourceNodeID: UUID?, stagedIDs: [UUID], copy: Bool) {
        delegate?.nodeView(self, didDropFiles: urls, into: directory,
                           from: sourceNodeID, stagedIDs: stagedIDs, copy: copy)
    }

    func fileListView(_ view: FileListView, didStageURLs urls: [URL]) {
        delegate?.nodeView(self, didStageURLs: urls)
    }

    func fileListViewAvailableCollections(_ view: FileListView) -> [(id: UUID, name: String)] {
        delegate?.nodeViewAvailableCollections(self) ?? []
    }

    func fileListView(_ view: FileListView, didRequestAddToCollection urls: [URL], collectionID: UUID?) {
        delegate?.nodeView(self, didRequestAddToCollection: urls, collectionID: collectionID)
    }

    func fileListView(_ view: FileListView, didRenamePaths changes: [(String, String)]) {
        delegate?.nodeView(self, didRenamePaths: changes)
    }

    // MARK: - 拖拽目标

    private func extractDrop(_ info: NSDraggingInfo) -> (urls: [URL], source: UUID?, staged: [UUID]) {
        let pb = info.draggingPasteboard
        var urls: [URL] = []
        if let items = pb.pasteboardItems {
            for item in items {
                if let str = item.string(forType: .fileURL), let url = URL(string: str) {
                    urls.append(url)
                } else if let str = item.string(forType: .string), let url = URL(string: str), url.isFileURL {
                    urls.append(url)
                }
            }
        }
        let source = pb.string(forType: internalDragType).flatMap { UUID(uuidString: $0) }
        let staged = pb.string(forType: stagingDragType)?.split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) } ?? []
        return (urls, source, staged)
    }

    private func dropOperation(_ info: NSDraggingInfo) -> NSDragOperation {
        if NSEvent.modifierFlags.contains(.option) { return .copy }
        if info.draggingSourceOperationMask.contains(.move) { return .move }
        if info.draggingSourceOperationMask.contains(.copy) { return .copy }
        return []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let (urls, _, staged) = extractDrop(sender)
        guard !urls.isEmpty else { hideDropPreview(); return [] }
        let risk = dropRisk(for: nodeURL)
        showDropPreview(urls: urls, dest: nodeURL, copy: dropOperation(sender) == .copy,
                        risk: risk, staged: !staged.isEmpty)
        guard !isSearchCard, !isArchiveCard else { highlighted = false; return [] }
        highlighted = true
        return dropOperation(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlighted = false
        hideDropPreview()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !isSearchCard && !isArchiveCard && !extractDrop(sender).urls.isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        hideDropPreview()
        let (urls, source, staged) = extractDrop(sender)
        guard !urls.isEmpty, !isSearchCard, !isArchiveCard else { return false }
        let copy = dropOperation(sender) == .copy
        delegate?.nodeView(self, didDropFiles: urls, into: nodeURL,
                           from: source, stagedIDs: staged, copy: copy)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        highlighted = false
        hideDropPreview()
    }

    /// 当前卡片作为落点的风险（压缩包缓存与搜索结果卡片只读）
    private func dropRisk(for dest: URL) -> DropRisk {
        if isArchiveCard { return .readOnlyArchive }
        if isSearchCard { return .readOnlySearchCard }
        return DropSafety.risk(for: dest)
    }
}
