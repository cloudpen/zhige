import AppKit

protocol CanvasViewDelegate: AnyObject {
    func canvasViewDidChange(_ canvas: CanvasView)
    func canvasViewDidSelect(_ urls: [URL])
    /// 当前卡片或卡片内选中项变化，状态栏据此刷新路径
    func canvasViewStatusPathDidChange(_ canvas: CanvasView)
}

extension CanvasViewDelegate {
    func canvasViewStatusPathDidChange(_ canvas: CanvasView) {}
}

/// 逻辑坐标画布容器：通过 bounds 变换统一完成缩放平移，子卡片内部保持 1:1 等比布局
final class CardStageView: NSView {
    override var isFlipped: Bool { true }
}

/// 独立导线层：只重绘贝塞尔曲线，不牵动画布点阵、小地图与卡片布局
final class ConnectionOverlayView: NSView {
    var onDraw: (() -> Void)?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { onDraw?() }
}

/// 单卡聚焦时覆盖其他卡片的暗色遮罩，吞掉鼠标与滚轮事件
final class CanvasDimOverlay: NSView {
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
}

/// 卡片最小化后在画布上的图标形态，单击恢复、拖动移位
final class MinimizedCardIconView: NSView {
    let nodeID: UUID
    var title: String
    var count: Int
    var colors: ThemeColors
    var accent: NSColor
    var isSearchCard: Bool
    var isCollection: Bool = false
    var folderPath: String?
    var onRestore: (UUID) -> Void
    var onMove: (UUID, NSPoint) -> Void
    var onClose: (UUID) -> Void
    private var dragStart: NSPoint?
    private var dragging = false

    init(nodeID: UUID, title: String, count: Int, colors: ThemeColors, accent: NSColor,
         isSearchCard: Bool, folderPath: String? = nil,
         onRestore: @escaping (UUID) -> Void, onMove: @escaping (UUID, NSPoint) -> Void,
         onClose: @escaping (UUID) -> Void) {
        self.nodeID = nodeID
        self.title = title
        self.count = count
        self.colors = colors
        self.accent = accent
        self.isSearchCard = isSearchCard
        self.folderPath = folderPath
        self.onRestore = onRestore
        self.onMove = onMove
        self.onClose = onClose
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.14
        layer?.shadowRadius = 5
        layer?.shadowOffset = NSSize(width: 0, height: -2)
        updateToolTip()
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateToolTip() {
        let label = isSearchCard ? L10n.fmt("搜索：%@", String(title)) : title
        toolTip = L10n.fmt("%@ · %@ 项（单击恢复卡片）", String(label), String(count))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func mouseDown(with event: NSEvent) {
        dragStart = event.locationInWindow
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let cur = event.locationInWindow
        if !dragging {
            guard abs(cur.x - start.x) > 3 || abs(cur.y - start.y) > 3 else { return }
            dragging = true
            dragStart = cur
            return
        }
        let delta = NSPoint(x: cur.x - start.x, y: cur.y - start.y)
        dragStart = cur
        onMove(nodeID, delta)
    }

    override func mouseUp(with event: NSEvent) {
        let wasDragging = dragging
        dragStart = nil
        dragging = false
        if !wasDragging { onRestore(nodeID) }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let restore = NSMenuItem(title: "恢复卡片".localized, action: #selector(restoreTapped), keyEquivalent: "")
        restore.target = self
        let close = NSMenuItem(title: "关闭".localized, action: #selector(closeTapped), keyEquivalent: "")
        close.target = self
        menu.addItem(restore)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(close)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func restoreTapped() { onRestore(nodeID) }
    @objc private func closeTapped() { onClose(nodeID) }

    override func draw(_ dirtyRect: NSRect) {
        colors.card.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        accent.withAlphaComponent(0.95).setStroke()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.2, dy: 1.2), xRadius: 11, yRadius: 11)
        border.lineWidth = 2.2
        border.stroke()

        let s = bounds.width
        let cx = bounds.midX
        let cy = bounds.midY + s * 0.09
        if isSearchCard {
            let r = s * 0.18
            accent.setStroke()
            let lens = NSBezierPath(ovalIn: NSRect(x: cx - r - s * 0.04, y: cy - r + s * 0.04,
                                                   width: r * 2, height: r * 2))
            lens.lineWidth = max(1.8, s * 0.045)
            lens.stroke()
            let handle = NSBezierPath()
            handle.lineWidth = max(1.8, s * 0.045)
            handle.move(to: NSPoint(x: cx + r * 0.55 - s * 0.04, y: cy - r * 0.55 + s * 0.04))
            handle.line(to: NSPoint(x: cx + r * 1.25 - s * 0.04, y: cy - r * 1.25 + s * 0.04))
            handle.stroke()

            // 右上角固定标记
            let pinR = max(3, s * 0.065)
            accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.maxX - pinR * 2 - 7, y: 7,
                                        width: pinR * 2, height: pinR * 2)).fill()
        } else if isCollection {
            let iconSide = s * 0.48
            let rect = NSRect(x: cx - iconSide / 2, y: cy - iconSide / 2,
                              width: iconSide, height: iconSide)
            accent.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
            if let sym = NSImage(systemSymbolName: "square.stack", accessibilityDescription: "虚拟选集".localized) {
                let tinted = sym.copy() as? NSImage
                tinted?.isTemplate = true
                accent.setFill()
                tinted?.draw(in: rect.insetBy(dx: 6, dy: 6))
            }
        } else {
            // 使用 macOS 原生目录图标，保留 Finder 的蓝色质感与特殊文件夹装饰
            let iconSide = s * 0.56
            let rect = NSRect(x: cx - iconSide / 2, y: cy - iconSide / 2,
                              width: iconSide, height: iconSide)
            let icon = NSWorkspace.shared.icon(forFile: folderPath ?? "/")
            icon.draw(in: rect)
        }

        // 底部短标签与条目计数
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(9.5, weight: .semibold),
            .foregroundColor: colors.primary
        ]
        let maxLabel = max(24, s - 12)
        var label = title as NSString
        if label.size(withAttributes: labelAttrs).width > maxLabel {
            var lo = 0, hi = label.length
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                let cand = label.substring(to: mid) + "…"
                if (cand as NSString).size(withAttributes: labelAttrs).width <= maxLabel { lo = mid }
                else { hi = mid - 1 }
            }
            label = (label.substring(to: lo) + "…") as NSString
        }
        label.draw(in: NSRect(x: 6, y: 5, width: maxLabel, height: 14), withAttributes: labelAttrs)

        let countAttrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(9),
            .foregroundColor: colors.secondary
        ]
        let countStr = "\(count)" as NSString
        let cw = countStr.size(withAttributes: countAttrs).width
        countStr.draw(in: NSRect(x: bounds.maxX - cw - 7, y: bounds.maxY - 16, width: cw + 2, height: 12),
                      withAttributes: countAttrs)
    }
}

/// 一次卡片关闭前捕获的现场：节点、位置、父子关系、选中聚焦与视口，供统一撤销栈恢复
private struct ClosedCardsSnapshot {
    let workspaceID: UUID
    let items: [(index: Int, node: CanvasNode)]
    let selectedNodeIDs: Set<UUID>
    let focusedNodeID: UUID?
    let focusedCollectionID: UUID?
    let panX: Double
    let panY: Double
    let zoom: Double
    let label: String
    let singleTitle: String?

    var count: Int { items.count }
}

final class CanvasView: NSView, NodeViewDelegate {
    weak var delegate: CanvasViewDelegate?
    var onDirty: (() -> Void)?
    /// 点击关闭提示条上的「撤销」时回调主窗口，走统一的撤销入口
    var onUndoRequested: (() -> Void)?
    var workspace: Workspace {
        didSet { onDirty?() }
    }

    private var nodeViews: [UUID: NodeView] = [:]
    private var minimizedIcons: [UUID: MinimizedCardIconView] = [:]
    private var cachedPositions: [UUID: NSPoint] = [:]
    private var panStart: NSPoint?
    private(set) var selectedNodeIDs: Set<UUID> = []
    private var selectionStart: NSPoint?
    private var selectionCurrent: NSPoint?
    private var selectionMode = false
    var hasCardSelection: Bool { !selectedNodeIDs.isEmpty }
    var isSelectionMode: Bool { selectionMode }
    weak var searchResultsOverlay: NSView?
    weak var shortcutOverlayView: NSView?
    private var miniMapDragging = false
    private let miniMapSize = NSSize(width: 172, height: 118)
    /// 全局自动调整卡片高度开关，由 MainWindowController 同步
    var autoCardHeightEnabled: Bool = true
    /// 文件列表行首复选框多选（设置 → 通用），切换后同步到所有已打开卡片
    var checkboxSelectionEnabled: Bool = true {
        didSet {
            guard oldValue != checkboxSelectionEnabled else { return }
            for view in nodeViews.values { view.fileList.checkboxSelectionEnabled = checkboxSelectionEnabled }
        }
    }
    /// 最小化与还原是否同时应用到分枝上所有子卡片（设置 → 画布与快照）
    var minimizeIncludesSubcardsEnabled: Bool = false
    /// 卡片最大化是否托出为独立窗口（设置 → 画布与快照，默认开启）；关闭则使用画布内最大化
    private(set) var standaloneMaximizeEnabled: Bool = true
    private var lastFitScreenHeight: CGFloat = 0
    /// 右侧浮层（便签抽屉）覆盖的宽度：定位与带入视口时将其视为不可用区域，避免卡片落在抽屉下方
    var trailingOverlayInset: CGFloat = 0

    /// 卡片开合缓动：展开轻快带微弱回弹，收起先稳后收，兄弟卡片平滑让位
    private enum CardEase {
        case spring
        case easeOutQuint
        case easeOutCubic
        case easeInCubic
        case easeInOutCubic

        func progress(_ raw: Double) -> CGFloat {
            let t = max(0, min(1, raw))
            switch self {
            case .spring:
                // 欠阻尼弹簧：约 1.5% 回弹，t = 1 时收敛，观感轻盈而不晃动
                let zeta = 0.8
                let omega = 10.0
                let root = sqrt(1 - zeta * zeta)
                let wd = omega * root
                let decay = exp(-zeta * omega * t)
                let value = 1 - decay * (cos(wd * t) + (zeta / root) * sin(wd * t))
                return CGFloat(value)
            case .easeOutQuint:
                return CGFloat(1 - pow(1 - t, 5))
            case .easeOutCubic:
                return CGFloat(1 - pow(1 - t, 3))
            case .easeInCubic:
                return CGFloat(t * t * t)
            case .easeInOutCubic:
                return CGFloat(t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2)
            }
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private struct CardAnimation {
        var from: NSRect
        var to: NSRect
        let inStage: Bool
        let fromAlpha: CGFloat
        let toAlpha: CGFloat
        let begin: TimeInterval
        let duration: TimeInterval
        let removeOnFinish: Bool
        let ease: CardEase
    }
    /// 新卡片完全展开后的视口平移过渡（与卡片动画分开执行，避免画布急跳）
    private struct PanAnimation {
        let fromX: CGFloat
        let fromY: CGFloat
        let toX: CGFloat
        let toY: CGFloat
        let begin: TimeInterval
        let duration: TimeInterval
        let ease: CardEase
    }
    private let cardStage = CardStageView()
    private let connectionOverlay = ConnectionOverlayView()
    /// 祖先卡与子卡之间省略的目录层级胶囊（点击后补开中间所有层级卡片）
    private var levelCapsules: [(rect: NSRect, parentID: UUID, childID: UUID, paths: [String])] = []
    /// 「待放置」中转卡片（空态隐藏，拖拽时出现，独立于节点树与导线）
    private let stagingCard = StagingCardView()
    /// 「虚拟选集」卡片（跨目录路径引用集合，独立于节点树与导线，可拖动位置）
    private var collectionCards: [UUID: CollectionCardView] = [:]
    private var minimizedCollectionIcons: [UUID: MinimizedCardIconView] = [:]
    /// 拖拽期间临时出现的「废纸篓」投放胶囊
    private let trashCapsule = TrashCapsuleView()
    private var localDragging = false
    private var externalDragHover = false
    private var isDragAidActive: Bool { localDragging || externalDragHover }
    private var cardAnimations: [UUID: CardAnimation] = [:]
    /// 选集卡片的最大化 / 还原 / 最小化过渡
    private var collectionAnimations: [UUID: CardAnimation] = [:]
    /// 待放置卡片的折叠 / 展开过渡（固定于画布右上角）
    private var stagingAnimation: CardAnimation?
    private var lastStagingFrame: NSRect?
    /// 新卡片完全展开后才执行的视口平移
    private var panAnimation: PanAnimation?
    /// 正在等待展开动画结束、随后需要平移画布带入可视区的新卡片
    private var pendingRevealNodeID: UUID?
    /// 关闭动画完全结束后再平移画布回正
    private var pendingCloseRecenter = false
    private var animationTimer: Timer?
    private var maximizedNodeID: UUID?
    private var maximizeSavedFrame: NSRect?
    /// 目录卡片「最大化 = 托出为独立窗口」模式的运行态：卡片仍在工作区中，视图暂时寄宿于独立窗口
    private var standaloneMaximized = false
    private var standaloneWindowController: StandaloneCardWindowController?
    private var standaloneSavedLogicalFrame: NSRect = .zero
    private var standaloneSavedMainWindowFrame: NSRect?
    /// 独立窗口内的目录导航历史（后退/前进用）
    private var standaloneNavURLs: [URL] = []
    private var standaloneNavIndex: Int = 0
    private let dimOverlay = CanvasDimOverlay()
    /// 选集来源关系：平时不画引用线，选中条目并主动展开时才浮现
    private var selectedCollectionItem: (collectionID: UUID, item: CollectionItem)?
    /// 状态栏的「当前卡片」：最近一次交互的目录卡片／选集卡片
    private var focusedNodeID: UUID?
    private var focusedCollectionID: UUID?
    private var showSourceRelation = false
    private let toastView = ToastBannerView()
    private var toastTimer: Timer?
    /// 底纹按“样式＋步距＋颜色”缓存成 NSColor(patternImage:)，一次铺平替代逐点绘制
    private let patternCache = NSCache<NSString, NSColor>()

    override var isFlipped: Bool { true }

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init(frame: .zero)
        patternCache.countLimit = 24
        wantsLayer = true
        layer?.masksToBounds = true
        cardStage.wantsLayer = true
        cardStage.layer?.masksToBounds = true
        addSubview(cardStage)
        connectionOverlay.onDraw = { [weak self] in self?.drawConnections() }
        addSubview(connectionOverlay, positioned: .below, relativeTo: cardStage)
        stagingCard.delegate = self
        stagingCard.items = workspace.stagingItems
        stagingCard.collapsed = workspace.stagingCollapsed
        stagingCard.onDragActiveChanged = { [weak self] active in self?.setLocalDragging(active) }
        addSubview(stagingCard)
        syncCollectionCards()
        trashCapsule.delegate = self
        trashCapsule.isHidden = true
        addSubview(trashCapsule)
        toastView.isHidden = true
        addSubview(toastView)
        setupNodes()
        if workspace.nodes.isEmpty {
            addNode(at: NSHomeDirectory(), parentID: nil)
        }
        relayout()
    }

    required init?(coder: NSCoder) { fatalError() }

    var colors: ThemeColors {
        Formatters.colorForTheme(workspace.theme, palette: workspace.cardPalette, style: workspace.appearance)
    }
    var zoom: CGFloat { CGFloat(workspace.zoom) }
    var pan: NSPoint { NSPoint(x: CGFloat(workspace.panX), y: CGFloat(workspace.panY)) }

    /// 画布背景色：跟随主题、预设莫兰迪色或自定义颜色
    var canvasBackgroundColor: NSColor {
        switch workspace.canvasBackground {
        case .theme: return colors.canvas
        case .custom: return colorFromHex(workspace.customCanvasColor) ?? colors.canvas
        default: return workspace.canvasBackground.presetColor ?? colors.canvas
        }
    }

    /// 底纹点线颜色随背景明暗自适应，深底用浅点、浅底用深点
    private var canvasDotColor: NSColor {
        let bg = canvasBackgroundColor.usingColorSpace(.sRGB) ?? canvasBackgroundColor
        let lum = 0.2126 * bg.redComponent + 0.7152 * bg.greenComponent + 0.0722 * bg.blueComponent
        let crisp = workspace.appearance == .crisp
        return lum < 0.42
            ? NSColor(white: 1, alpha: crisp ? 0.08 : 0.11)
            : NSColor(white: 0, alpha: crisp ? 0.06 : 0.09)
    }

    func replaceWorkspace(_ ws: Workspace) {
        restoreMaximized(animated: false)
        cancelAnimations()
        stagingAnimation = nil
        stagingCard.isAnimatingFrame = false
        lastStagingFrame = nil
        clearCardSelection()
        focusedNodeID = nil
        focusedCollectionID = nil
        selectedCollectionItem = nil
        for v in nodeViews.values { v.removeFromSuperview() }
        nodeViews.removeAll()
        for v in minimizedIcons.values { v.removeFromSuperview() }
        minimizedIcons.removeAll()
        workspace = ws
        FinderColors.enabled = ws.allowFinderColors
        stagingCard.items = ws.stagingItems
        stagingCard.collapsed = ws.stagingCollapsed
        syncCollectionCards()
        updateDragAids()
        setupNodes()
        syncNodeRelations()
        relayout()
        ensureVisible()
        delegate?.canvasViewStatusPathDidChange(self)
    }

    private func setupNodes() {
        for idx in workspace.nodes.indices {
            var node = workspace.nodes[idx]
            if node.archivePath == nil {
                node.archivePath = ArchiveBrowser.archiveURL(forCachedPath: node.path)?.path
                workspace.nodes[idx].archivePath = node.archivePath
            }
            if let archivePath = node.archivePath,
               let root = ArchiveBrowser.cachedRoot(for: URL(fileURLWithPath: archivePath)).url {
                node.path = root.path
                workspace.nodes[idx].path = root.path
            }
            makeNodeView(for: node)
        }
    }

    private func makeNodeView(for node: CanvasNode) {
        let view = NodeView(
            nodeID: node.id,
            url: node.url,
            color: branchColor(for: node),
            colors: colors,
            sortField: workspace.sortField,
            ascending: workspace.sortAscending,
            filterKind: node.filterKind,
            filterExtension: node.filterExtension,
            sizeWidth: node.sizeColumnWidth.map { CGFloat($0) },
            dateWidth: node.dateColumnWidth.map { CGFloat($0) },
            size: node.size,
            searchQuery: node.searchQuery,
            searchScope: node.searchScope,
            searchRoots: node.searchRoots,
            includeContent: node.includeContent,
            pinned: node.pinned,
            archivePath: node.archivePath,
            thumbnailMode: node.thumbnailMode,
            fileMarks: workspace.fileMarks
        )
        view.delegate = self
        view.fileList.checkboxSelectionEnabled = checkboxSelectionEnabled
        view.onDragActiveChanged = { [weak self] active in self?.setLocalDragging(active) }
        view.onExternalDragHover = { [weak self] active in self?.setExternalDragHover(active) }
        view.zoomScale = zoom
        view.style = workspace.appearance
        view.applyTheme(colors: colors, style: workspace.appearance, compact: false,
                        sortField: workspace.sortField, ascending: workspace.sortAscending)
        let storedNote = workspace.cardNotes[node.path]
        view.updateNote(text: storedNote?.text ?? node.note, colorHex: storedNote?.colorHex ?? node.noteColor)
        view.onNoteChanged = { [weak self, weak view] in
            guard let self = self, let view = view,
                  let idx = self.workspace.nodes.firstIndex(where: { $0.id == view.nodeID }) else { return }
            let hadNote = !self.workspace.nodes[idx].note.isEmpty || !self.workspace.nodes[idx].noteColor.isEmpty
            let hasNote = view.noteHasContent
            let heightChanged = hadNote != hasNote
            self.workspace.nodes[idx].note = view.noteText
            self.workspace.nodes[idx].noteColor = view.noteColorHex
            // 便签按目录路径独立保存，关闭卡片再打开也能恢复
            if view.noteHasContent {
                self.workspace.cardNotes[view.nodeURL.path] = CardNoteData(
                    text: view.noteText, colorHex: view.noteColorHex, updatedAt: Date())
            } else {
                self.workspace.cardNotes.removeValue(forKey: view.nodeURL.path)
            }
            if heightChanged {
                self.autoFitCardHeights()
                self.relayout()
            }
            self.onDirty?()
        }
        cardStage.addSubview(view)
        nodeViews[node.id] = view
    }

    // MARK: - 坐标换算

    private func canvasPoint(from event: NSEvent) -> NSPoint {
        // isFlipped = true，convert 返回的已是左上角原点坐标，无需再翻转 y
        convert(event.locationInWindow, from: nil)
    }

    private func screenPoint(for logical: NSPoint) -> NSPoint {
        NSPoint(x: logical.x * zoom + pan.x, y: logical.y * zoom + pan.y)
    }

    private func logicalPoint(for screen: NSPoint) -> NSPoint {
        NSPoint(x: (screen.x - pan.x) / zoom, y: (screen.y - pan.y) / zoom)
    }

    /// 卡片逻辑尺寸（在 cardStage 中 1:1 布局）
    private func cardSize(for node: CanvasNode) -> NSSize {
        NSSize(width: CGFloat(node.width), height: CGFloat(node.height))
    }

    /// 将屏幕坐标矩形换算为逻辑坐标容器中的矩形
    private func logicalFrame(fromScreen f: NSRect) -> NSRect {
        NSRect(x: (f.origin.x - pan.x) / zoom,
               y: (f.origin.y - pan.y) / zoom,
               width: f.width / zoom,
               height: f.height / zoom)
    }

    private func screenFrame(fromLogical f: NSRect) -> NSRect {
        NSRect(x: f.origin.x * zoom + pan.x,
               y: f.origin.y * zoom + pan.y,
               width: f.width * zoom,
               height: f.height * zoom)
    }

    /// 只更新逻辑容器的 bounds 完成平移与缩放，不触碰卡片布局与列表数据
    private func syncCardStage() {
        let f = bounds
        if cardStage.frame != f { cardStage.frame = f }
        let b = NSRect(x: -pan.x / zoom, y: -pan.y / zoom,
                       width: f.width / zoom, height: f.height / zoom)
        if cardStage.bounds != b { cardStage.bounds = b }
    }

    var visibleNodeViews: [NodeView] { Array(nodeViews.values) }

    private func iconFrame(for node: CanvasNode) -> NSRect {
        let p = logicalPosition(of: node)
        let center = NSPoint(x: (p.x + CGFloat(node.width) / 2) * zoom + pan.x,
                             y: (p.y + CGFloat(node.height) / 2) * zoom + pan.y)
        let side = max(56, min(120, 80 * zoom))
        return NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// 卡片在画布上的实际占位（最小化后为图标区域）
    private func nodeFrame(for node: CanvasNode) -> NSRect {
        if node.minimized { return iconFrame(for: node) }
        let s = cardSize(for: node)
        return NSRect(origin: screenPoint(for: logicalPosition(of: node)),
                      size: NSSize(width: s.width * zoom, height: s.height * zoom))
    }

    private func logicalPosition(of node: CanvasNode) -> NSPoint {
        cachedPositions[node.id] ?? NSPoint(x: CGFloat(node.x), y: CGFloat(node.y))
    }

    /// 导线绘制使用的实时卡片帧：最小化图标、开合动画期间都跟随实际位置，避免线与卡片脱节
    private func visualFrame(for node: CanvasNode) -> NSRect {
        if node.minimized {
            return minimizedIcons[node.id]?.frame ?? nodeFrame(for: node)
        }
        if let view = nodeViews[node.id], let anim = cardAnimations[node.id] {
            return anim.inStage ? screenFrame(fromLogical: view.frame) : view.frame
        }
        return nodeFrame(for: node)
    }

    /// 卡片（含最小化图标）当前是否显示在画布上，供导线端点判断
    private func connectionEndpointVisible(for node: CanvasNode) -> Bool {
        if node.minimized { return minimizedIcons[node.id] != nil }
        guard let view = nodeViews[node.id] else { return false }
        return !view.isHidden && view.alphaValue > 0.01
    }

    // MARK: - 树状递归布局（保证父子并排、兄弟不重叠）

    private func recomputePositions() {
        var result: [UUID: NSPoint] = [:]
        switch workspace.layoutMode {
        case .manual:
            for node in workspace.nodes {
                result[node.id] = NSPoint(x: CGFloat(node.x), y: CGFloat(node.y))
            }
        case .treeRight, .treeDown:
            let metrics = depthMetrics()
            let right = workspace.layoutMode == .treeRight
            let gapX: CGFloat = right ? 72 : 28
            let gapY: CGFloat = right ? 28 : 72
            let origin: CGFloat = 40
            // 已钉住的卡片先占位，作为其子卡的参照
            for p in workspace.nodes.filter({ $0.pinned }) {
                result[p.id] = NSPoint(x: CGFloat(p.x), y: CGFloat(p.y))
            }
            let ordered = orderedNodesByTree()
            let maxDepth = ordered.map { depth(of: $0) }.max() ?? 0
            // 逐层独立排布：某一层的位置只取决于更浅层（父卡）与同层已排卡片，
            // 绝不受更深层子卡的数量、高度或跨度影响，因此打开子卡不会让父级卡片漂移
            for d in 0...maxDepth {
                var cursor: CGFloat = origin
                for node in ordered where !node.pinned && depth(of: node) == d {
                    let parentPos = node.parentID.flatMap { result[$0] }
                    if right {
                        let x = origin + (0..<d).reduce(0) { $0 + (metrics.widths[$1] ?? NodeView.cardWidth) + gapX }
                        let y = max(cursor, parentPos?.y ?? origin)
                        result[node.id] = NSPoint(x: x, y: y)
                        cursor = y + CGFloat(node.height) + gapY
                    } else {
                        let y = origin + (0..<d).reduce(0) { $0 + (metrics.heights[$1] ?? NodeView.cardHeight) + gapY }
                        let x = max(cursor, parentPos?.x ?? origin)
                        result[node.id] = NSPoint(x: x, y: y)
                        cursor = x + CGFloat(node.width) + gapX
                    }
                }
            }
        case .radial:
            for p in workspace.nodes.filter({ $0.pinned }) {
                result[p.id] = NSPoint(x: CGFloat(p.x), y: CGFloat(p.y))
            }
            guard let first = workspace.nodes.first(where: { !$0.pinned }) else { break }
            result[first.id] = NSPoint(x: 320, y: 220)
            let others = workspace.nodes.filter { $0.id != first.id && !$0.pinned }
            for (idx, node) in others.enumerated() {
                let angle = Double(idx) * (2 * .pi / Double(max(1, others.count))) - .pi / 2
                let radius: CGFloat = 520
                result[node.id] = NSPoint(
                    x: 320 + CGFloat(cos(angle)) * radius - CGFloat(node.width) / 2,
                    y: 220 + CGFloat(sin(angle)) * radius - CGFloat(node.height) / 2
                )
            }
        }
        cachedPositions = result
    }

    private func depth(of node: CanvasNode) -> Int {
        var d = 0
        var cur = node
        while let pid = cur.parentID, let parent = workspace.nodes.first(where: { $0.id == pid }), d < 32 {
            d += 1
            cur = parent
        }
        return d
    }

    /// 按父卡目录顺序得到的树序遍历，供逐层排布使用
    private func orderedNodesByTree() -> [CanvasNode] {
        var ordered: [CanvasNode] = []
        func visit(_ parentID: UUID?) {
            for node in children(of: parentID) {
                ordered.append(node)
                visit(node.id)
            }
        }
        visit(nil)
        let seen = Set(ordered.map(\.id))
        for node in workspace.nodes where !seen.contains(node.id) { ordered.append(node) }
        return ordered
    }

    /// 手动排布下为新增的顶层卡片寻找不与现有卡片重叠的位置
    private func nextFreeRootPosition(width: CGFloat, height: CGFloat) -> NSPoint {
        let gap: CGFloat = 40
        let existing = workspace.nodes.map {
            NSRect(x: CGFloat($0.x), y: CGFloat($0.y), width: CGFloat($0.width), height: CGFloat($0.height))
        }
        var pos = NSPoint(x: 80, y: 80)
        if let rightmost = workspace.nodes.max(by: { $0.x + $0.width < $1.x + $1.width }) {
            pos = NSPoint(x: CGFloat(rightmost.x) + CGFloat(rightmost.width) + gap, y: CGFloat(rightmost.y))
        }
        for _ in 0..<40 {
            let rect = NSRect(origin: pos, size: NSSize(width: width, height: height))
            if !existing.contains(where: { $0.intersects(rect) }) { return pos }
            pos.x += width + gap
        }
        return NSPoint(x: (existing.map(\.maxX).max() ?? 0) + gap, y: 80)
    }

    private func depthMetrics() -> (widths: [Int: CGFloat], heights: [Int: CGFloat]) {
        var widths: [Int: CGFloat] = [:]
        var heights: [Int: CGFloat] = [:]
        for node in workspace.nodes {
            let d = depth(of: node)
            widths[d] = max(widths[d] ?? 0, CGFloat(node.width))
            heights[d] = max(heights[d] ?? 0, CGFloat(node.height))
        }
        return (widths, heights)
    }

    /// 默认按父卡片当前目录顺序排列已打开子卡，保证分支导线不交叉；手动摆放与搜索卡不受影响
    private func children(of parentID: UUID?) -> [CanvasNode] {
        let kids = workspace.nodes.filter { $0.parentID == parentID }
        guard let pid = parentID,
              let parentView = nodeViews[pid], !parentView.isSearchCard,
              !parentView.fileList.entries.isEmpty else { return kids }
        var order: [String: Int] = [:]
        for (idx, entry) in parentView.fileList.entries.enumerated() {
            order[entry.url.path] = idx
        }
        return kids.sorted { a, b in
            switch (order[a.path], order[b.path]) {
            case let (ia?, ib?): return ia < ib
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.path.localizedCaseInsensitiveCompare(b.path) == .orderedAscending
            }
        }
    }

    // MARK: - 卡片高度自适应

    private enum CardFitMetrics {
        static let header: CGFloat = 36
        static let columnHeader: CGFloat = 32
        static let row: CGFloat = 30
        static let bottomInset: CGFloat = 6
        static let minHeight: CGFloat = 116
        static let maxHeight: CGFloat = 6000
        static let columnGap: CGFloat = 28
        static let screenMargin: CGFloat = 32
        static let columnTolerance: CGFloat = 80
    }

    /// 当前一屏对应的逻辑高度（按缩放折算）
    private var screenLogicalBudget: CGFloat {
        let visible = max(240, bounds.height - CardFitMetrics.screenMargin * 2)
        return max(CardFitMetrics.minHeight, visible / max(0.22, zoom))
    }

    /// 按实际布局计算卡片完整内容高度（标题栏 + 列头 + 筛选栏 + 全部条目行）
    private func contentHeight(for node: CanvasNode) -> CGFloat {
        if let view = nodeViews[node.id] {
            return CardFitMetrics.header + view.noteBarHeight + view.fileList.requiredListHeight + CardFitMetrics.bottomInset
        }
        return CardFitMetrics.header + CardFitMetrics.columnHeader + CardFitMetrics.bottomInset
    }

    /// 按同列分组自动调整卡片高度：
    /// 单卡内容与一屏取小；同列多卡内容都很多时平均分配一屏高度，内容不多时各取内容高度，
    /// 个别超出的卡片平分剩余空间，尽量把整列控制在一屏内。
    @discardableResult
    private func autoFitCardHeights() -> Bool {
        guard autoCardHeightEnabled else { return false }
        let active = workspace.nodes.filter {
            !$0.minimized && !$0.pinned && $0.autoHeight && $0.id != maximizedNodeID
        }
        guard !active.isEmpty else { return false }

        let budget = screenLogicalBudget
        // 持久化坐标在树状排布下可能仍是旧值，按当前排布先算出真实列位置再分组
        recomputePositions()
        let positions = cachedPositions
        let columnX = { (node: CanvasNode) -> CGFloat in positions[node.id]?.x ?? CGFloat(node.x) }
        let sorted = active.sorted { columnX($0) < columnX($1) }
        var columns: [[CanvasNode]] = []
        for node in sorted {
            if let last = columns.last, abs(columnX(node) - columnX(last[0])) <= CardFitMetrics.columnTolerance {
                columns[columns.count - 1].append(node)
            } else {
                columns.append([node])
            }
        }

        var changed = false
        for col in columns {
            let n = col.count
            let gap = CardFitMetrics.columnGap * CGFloat(n - 1)
            let share = max(CardFitMetrics.minHeight, (budget - gap) / CGFloat(n))
            let contents = col.map {
                min(CardFitMetrics.maxHeight, max(CardFitMetrics.minHeight, contentHeight(for: $0)))
            }
            var targets = [CGFloat](repeating: 0, count: n)

            if contents.allSatisfy({ $0 > share + 1 }) {
                for i in 0..<n { targets[i] = share }
            } else {
                var used: CGFloat = gap
                var big: [Int] = []
                for i in 0..<n where contents[i] <= share {
                    targets[i] = contents[i]
                    used += contents[i]
                }
                for i in 0..<n where contents[i] > share { big.append(i) }
                if !big.isEmpty {
                    let remain = max(CardFitMetrics.minHeight * CGFloat(big.count), budget - used)
                    let each = remain / CGFloat(big.count)
                    for i in big { targets[i] = each }
                }
            }

            for i in 0..<n {
                let clamped = min(CardFitMetrics.maxHeight,
                                  max(CardFitMetrics.minHeight, round(targets[i])))
                guard let idx = workspace.nodes.firstIndex(where: { $0.id == col[i].id }) else { continue }
                let newH = Double(clamped)
                if abs(workspace.nodes[idx].height - newH) > 0.5 {
                    workspace.nodes[idx].height = newH
                    changed = true
                }
            }
        }
        if changed { onDirty?() }
        return changed
    }

    /// 供菜单、命令面板、窗口尺寸变化调用：重新适配卡片高度
    func refitCardHeights() {
        let pendingReveal = pendingRevealNodeID
        let pendingClose = pendingCloseRecenter
        if autoFitCardHeights() {
            relayout()
            // 布局重算会中止进行中的动画；若仍有待执行的视口过渡，重排后继续完成
            if let id = pendingReveal { beginRevealPan(for: id) }
            if pendingClose { recenterPanAfterClosing() }
        }
    }

    func relayout() {
        cancelAnimations()
        autoFitCardHeights()
        recomputePositions()
        syncCardStage()
        let compact = false
        for node in workspace.nodes {
            guard let view = nodeViews[node.id] else { continue }
            if standaloneMaximized && node.id == maximizedNodeID { continue }
            view.isHidden = node.minimized
            view.alphaValue = 1
            view.zoomScale = zoom
            view.setLogicalFrame(NSRect(origin: logicalPosition(of: node), size: cardSize(for: node)))
            if view.compact != compact {
                view.applyTheme(colors: colors, style: workspace.appearance, compact: compact,
                                sortField: view.fileList.sortField, ascending: view.fileList.sortAscending)
            }
        }
        syncMinimizedIcons()
        syncOpenBranchColors()
        if let mid = maximizedNodeID, !standaloneMaximized, let mv = nodeViews[mid] {
            if mv.superview !== self { addSubview(mv) }
            mv.frame = maximizedFrame()
            mv.alphaValue = 1
        }
        bringCollectionsToFront()
        syncSelectionVisuals()
        updateDragAids()
        updateConnections()
        needsDisplay = true
    }

    // MARK: - 拖拽辅助胶囊（待放置 + 废纸篓）

    private func setLocalDragging(_ active: Bool) {
        guard localDragging != active else { return }
        localDragging = active
        updateDragAids()
    }

    private func setExternalDragHover(_ active: Bool) {
        guard externalDragHover != active else { return }
        externalDragHover = active
        updateDragAids()
    }

    private func updateDragAids() {
        let active = isDragAidActive
        stagingCard.setDragActive(active)
        stagingCard.isHidden = workspace.stagingItems.isEmpty && !active
        trashCapsule.isHidden = !active
        syncStagingCardFrame(animated: true)
        syncTrashCapsuleFrame()
    }

    /// 废纸篓胶囊固定在画布左上角，仅在拖拽期间出现
    private func syncTrashCapsuleFrame() {
        let w = TrashCapsuleView.capsuleWidth
        let h = TrashCapsuleView.capsuleHeight
        let f = NSRect(x: 18, y: 16, width: w, height: h)
        if trashCapsule.frame != f { trashCapsule.frame = f }
        trashCapsule.colors = colors
    }

    /// 待放置卡片固定在画布右上角（不随平移缩放移动）；空态隐藏，拖拽时展开为投放区
    private func syncStagingCardFrame(animated: Bool = false) {
        let w = stagingCard.desiredWidth
        let h = stagingCard.desiredHeight
        let x = max(18, bounds.width - w - 18)
        let f = NSRect(x: x, y: 16, width: w, height: h)
        stagingCard.colors = colors
        stagingCard.accent = Palette.color(0)
        // 已在向同一目标过渡时不重复启动，避免拖拽状态连续回调把动画打回起点
        if stagingAnimation != nil, lastStagingFrame == f { return }
        if animated, !reduceMotion, bounds.width > 80, !stagingCard.isHidden,
           let last = lastStagingFrame, last != f {
            let from = stagingCard.isAnimatingFrame ? stagingCard.frame : last
            stagingCard.isAnimatingFrame = true
            stagingCard.frame = from
            stagingCard.needsLayout = true
            stagingCard.layoutSubtreeIfNeeded()
            let expanding = f.width > from.width + 0.5 || f.height > from.height + 0.5
            stagingAnimation = CardAnimation(from: from, to: f, inStage: true,
                                             fromAlpha: 1, toAlpha: 1,
                                             begin: Date().timeIntervalSinceReferenceDate,
                                             duration: 0.34, removeOnFinish: false,
                                             ease: expanding ? .spring : .easeInCubic)
            lastStagingFrame = f
            ensureAnimationTimer()
            return
        }
        stagingAnimation = nil
        stagingCard.isAnimatingFrame = false
        if stagingCard.frame != f { stagingCard.frame = f }
        if stagingCard.window != nil {
            stagingCard.needsLayout = true
            stagingCard.layoutSubtreeIfNeeded()
        }
        lastStagingFrame = f
    }

    /// 虚拟选集卡片随画布平移缩放，位置存于工作区，不参与目录树导线
    private func syncCollectionCards() {
        // 兼容旧版折叠态：迁移为最小化图标
        for idx in workspace.collections.indices where workspace.collections[idx].collapsed {
            workspace.collections[idx].collapsed = false
            workspace.collections[idx].minimized = true
        }
        let ids = Set(workspace.collections.map(\.id))
        for (id, view) in collectionCards where !ids.contains(id) {
            collectionAnimations.removeValue(forKey: id)
            view.removeFromSuperview()
            collectionCards.removeValue(forKey: id)
        }
        for col in workspace.collections {
            let view: CollectionCardView
            if let existing = collectionCards[col.id] {
                view = existing
            } else {
                view = CollectionCardView(collection: col)
                view.delegate = self
                collectionCards[col.id] = view
                cardStage.addSubview(view)
            }
            if view.collection != col { view.collection = col }
            view.colors = colors
            view.accent = Palette.color(0)
            let note = workspace.cardNotes["collection:\(col.id.uuidString)"]
            view.noteText = note?.text ?? ""
            view.noteColorHex = note?.colorHex ?? ""
            view.isHidden = col.minimized
            let f = collectionFrame(for: col, view: view)
            if collectionAnimations[col.id] == nil, view.frame != f { view.frame = f }
        }
        bringCollectionsToFront()
        syncCollectionMinimizedIcons()
    }

    /// 选集卡始终处在卡片最高层级：以 zPosition 压过后续新建的目录卡，最大化选集再置于选集之上
    private func bringCollectionsToFront() {
        for col in workspace.collections {
            guard let view = collectionCards[col.id], !view.isHidden else { continue }
            view.layer?.zPosition = 10
        }
        guard let idx = workspace.collections.lastIndex(where: { $0.maximized }),
              let view = collectionCards[workspace.collections[idx].id], !view.isHidden else { return }
        if cardStage.subviews.last !== view {
            cardStage.addSubview(view, positioned: .above, relativeTo: nil)
        }
    }

    private func collectionFrame(for col: VirtualCollection, view: CollectionCardView) -> NSRect {
        if col.maximized {
            let vis = logicalFrame(fromScreen: bounds)
            let w = max(CollectionCardView.defaultWidth, vis.width - 40)
            let h = max(180, vis.height - 40)
            view.cardWidth = w
            view.maximizedSize = NSSize(width: w, height: h)
            return NSRect(x: vis.minX + 20, y: vis.minY + 20, width: w, height: h)
        }
        view.cardWidth = CollectionCardView.defaultWidth
        view.maximizedSize = nil
        return NSRect(x: CGFloat(col.x), y: CGFloat(col.y),
                      width: CollectionCardView.defaultWidth, height: view.contentHeight)
    }

    private func syncCollectionCardFrames() {
        for col in workspace.collections {
            guard let view = collectionCards[col.id] else { continue }
            view.colors = colors
            if collectionAnimations[col.id] != nil { continue }
            let f = collectionFrame(for: col, view: view)
            if view.frame != f { view.frame = f }
        }
    }

    private func syncCollectionMinimizedIcons() {
        for col in workspace.collections where col.minimized {
            let icon: MinimizedCardIconView
            if let existing = minimizedCollectionIcons[col.id] {
                icon = existing
                icon.title = col.name
                icon.count = col.items.count
                icon.colors = colors
                icon.accent = Palette.color(0)
                icon.updateToolTip()
            } else {
                icon = MinimizedCardIconView(nodeID: col.id, title: col.name, count: col.items.count,
                                             colors: colors, accent: Palette.color(0),
                                             isSearchCard: false,
                                             onRestore: { [weak self] in self?.restoreCollectionIcon(id: $0) },
                                             onMove: { [weak self] in self?.moveCollectionIcon(id: $0, by: $1) },
                                             onClose: { [weak self] in self?.removeCollection(id: $0) })
                icon.isCollection = true
                addSubview(icon)
                minimizedCollectionIcons[col.id] = icon
            }
            let p = NSPoint(x: CGFloat(col.x) * zoom + pan.x, y: CGFloat(col.y) * zoom + pan.y)
            let display = NSPoint(x: min(max(p.x, 8), max(8, bounds.width - 96)),
                                  y: min(max(p.y, 8), max(8, bounds.height - 96)))
            let side = max(56, min(120, 80 * zoom))
            icon.frame = NSRect(x: display.x, y: display.y, width: side, height: side)
            icon.needsDisplay = true
        }
        for (id, icon) in minimizedCollectionIcons
            where !workspace.collections.contains(where: { $0.id == id && $0.minimized }) {
            icon.removeFromSuperview()
            minimizedCollectionIcons.removeValue(forKey: id)
        }
    }

    /// 平移与缩放：只更新逻辑容器 bounds 与最小化图标位置，卡片内部零重排
    private func syncViewport() {
        syncCardStage()
        for view in nodeViews.values { view.zoomScale = zoom }
        syncMinimizedIcons()
        syncCollectionCardFrames()
        syncCollectionMinimizedIcons()
        updateConnections()
        needsDisplay = true
    }

    private func syncMinimizedIcons() {
        for node in workspace.nodes where node.minimized {
            let count = nodeViews[node.id]?.itemCount ?? 0
            let accent = branchColor(for: node)
            let title = node.isSearchCard ? (node.searchQuery ?? "") : ((node.path as NSString).lastPathComponent.isEmpty ? node.path : (node.path as NSString).lastPathComponent)
            let icon: MinimizedCardIconView
            if let existing = minimizedIcons[node.id] {
                icon = existing
                icon.title = title
                icon.count = count
                icon.colors = colors
                icon.accent = accent
                icon.isSearchCard = node.isSearchCard
                icon.folderPath = node.path
                icon.updateToolTip()
            } else {
                icon = MinimizedCardIconView(nodeID: node.id, title: title, count: count,
                                             colors: colors, accent: accent,
                                             isSearchCard: node.isSearchCard, folderPath: node.path,
                                             onRestore: { [weak self] in self?.restoreMinimized(nodeID: $0) },
                                             onMove: { [weak self] in self?.moveMinimized(nodeID: $0, by: $1) },
                                             onClose: { [weak self] in self?.removeNode($0) })
                addSubview(icon)
                minimizedIcons[node.id] = icon
            }
            icon.frame = iconFrame(for: node)
            icon.needsDisplay = true
        }
        for (id, icon) in minimizedIcons
            where !workspace.nodes.contains(where: { $0.id == id && $0.minimized }) {
            icon.removeFromSuperview()
            minimizedIcons.removeValue(forKey: id)
        }
    }

    func nodeViewDidRequestMinimize(_ view: NodeView) { minimize(nodeID: view.nodeID) }

    /// 卡片最小化过渡：卡片缩小并淡出至图标位置，图标同步淡入
    private func animateMinimize(nodeID: UUID, from: NSRect) {
        guard !reduceMotion, from.width > 1,
              let view = nodeViews[nodeID], let icon = minimizedIcons[nodeID] else { return }
        let dest = logicalFrame(fromScreen: icon.frame)
        view.isHidden = false
        view.alphaValue = 1
        view.frame = from
        cardAnimations[nodeID] = CardAnimation(from: from, to: dest, inStage: true,
                                               fromAlpha: 1, toAlpha: 0,
                                               begin: Date().timeIntervalSinceReferenceDate,
                                               duration: 0.26, removeOnFinish: true,
                                               ease: .easeInCubic)
        ensureAnimationTimer()
        icon.alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            icon.animator().alphaValue = 1
        }
    }

    /// 最小化 / 还原的作用范围：开启「应用到子卡片」时包含该卡片分枝上的所有后代
    private func minimizeTargetIDs(for nodeID: UUID) -> [UUID] {
        guard minimizeIncludesSubcardsEnabled else { return [nodeID] }
        var result: [UUID] = [nodeID]
        var seen: Set<UUID> = [nodeID]
        var queue: [UUID] = [nodeID]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for node in workspace.nodes where node.parentID == current && !seen.contains(node.id) {
                seen.insert(node.id)
                result.append(node.id)
                queue.append(node.id)
            }
        }
        return result
    }

    private func minimize(nodeID: UUID) {
        guard workspace.nodes.contains(where: { $0.id == nodeID }) else { return }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        let targets = minimizeTargetIDs(for: nodeID)
        let targetSet = Set(targets)
        var froms: [UUID: NSRect] = [:]
        for id in targets {
            if let view = nodeViews[id], !view.isHidden { froms[id] = view.frame }
        }
        cancelAnimations()
        for i in workspace.nodes.indices where targetSet.contains(workspace.nodes[i].id) {
            workspace.nodes[i].minimized = true
        }
        relayout()
        for id in targets {
            if let from = froms[id] { animateMinimize(nodeID: id, from: from) }
        }
        needsDisplay = true
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    private func restoreMinimized(nodeID: UUID) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == nodeID }),
              workspace.nodes[idx].minimized else { return }
        let targets = minimizeTargetIDs(for: nodeID)
        let targetSet = Set(targets)
        let iconFrames = Dictionary(uniqueKeysWithValues: targets.compactMap { id -> (UUID, NSRect)? in
            guard let frame = minimizedIcons[id]?.frame else { return nil }
            return (id, frame)
        })
        cancelAnimations()
        for i in workspace.nodes.indices where targetSet.contains(workspace.nodes[i].id) {
            workspace.nodes[i].minimized = false
        }
        for id in targets {
            minimizedIcons[id]?.removeFromSuperview()
            minimizedIcons.removeValue(forKey: id)
        }
        relayout()
        if let view = nodeViews[nodeID] {
            // 从图标所在位置舒展开来，形成图标到卡片的连续感
            if let iconFrame = iconFrames[nodeID] {
                view.frame = logicalFrame(fromScreen: iconFrame)
            } else {
                let target = view.frame
                let side = 32 / zoom
                view.frame = NSRect(x: target.midX - side / 2, y: target.midY - side / 2,
                                    width: side, height: side)
            }
            view.alphaValue = 0
            startAnimation(to: currentTargetFrames(), duration: 0.40,
                           primaryID: nodeID, primaryEase: .spring, glideEase: .easeOutCubic)
        }
        needsDisplay = true
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    private func moveMinimized(nodeID: UUID, by delta: NSPoint) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
        if workspace.layoutMode != .manual {
            recomputePositions()
            for i in workspace.nodes.indices {
                let pos = logicalPosition(of: workspace.nodes[i])
                workspace.nodes[i].x = Double(pos.x)
                workspace.nodes[i].y = Double(pos.y)
            }
            workspace.layoutMode = .manual
        }
        workspace.nodes[idx].x += Double(delta.x / zoom)
        workspace.nodes[idx].y += Double(-delta.y / zoom)
        relayout()
        onDirty?()
    }

    override func layout() {
        super.layout()
        // 首次布局或窗口高度变化时，按新的一屏高度重算卡片高度
        if bounds.height > 120 && abs(bounds.height - lastFitScreenHeight) > 2 {
            lastFitScreenHeight = bounds.height
            refitCardHeights()
        }
        syncCardStage()
        updateConnections()
        syncStagingCardFrame()
        syncCollectionCardFrames()
        syncTrashCapsuleFrame()
        if !dimOverlay.isDescendant(of: self) { return }
        dimOverlay.frame = bounds
        if let mid = maximizedNodeID, !standaloneMaximized, let mv = nodeViews[mid], !cardAnimations.keys.contains(mid) {
            mv.frame = maximizedFrame()
        }
    }

    // MARK: - 单卡最大化 / 恢复

    private var dimColor: NSColor {
        NSColor.black.withAlphaComponent(workspace.theme.resolvedIsDark ? 0.52 : 0.36)
    }

    private func maximizedFrame() -> NSRect {
        let margin: CGFloat = bounds.width < 900 ? 20 : 36
        let w = max(320, bounds.width - margin * 2)
        let h = max(240, bounds.height - margin * 2)
        return NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    private func maximize(nodeID: UUID) {
        guard let view = nodeViews[nodeID] else { return }
        if maximizedNodeID == nodeID { return }
        // 目录卡片最大化：开启「托出为独立窗口」时托出为类似 Finder 的独立窗口，主窗口隐藏
        if standaloneMaximizeEnabled && !view.isSearchCard && !view.isArchiveCard {
            maximizeStandalone(nodeID: nodeID, view: view)
            return
        }
        // 搜索卡与压缩包卡，或关闭独立窗口选项时：使用画布内最大化（遮罩 + 满幅卡片）
        setFocused(nodeID: nodeID, collectionID: nil)
        for idx in workspace.collections.indices where workspace.collections[idx].maximized {
            workspace.collections[idx].maximized = false
        }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        syncCollectionCards()
        cancelAnimations()
        let current = screenFrame(fromLogical: view.frame)
        maximizeSavedFrame = current
        maximizedNodeID = nodeID
        view.isMaximized = true
        view.compact = false
        dimOverlay.frame = bounds
        dimOverlay.layer?.backgroundColor = dimColor.cgColor
        dimOverlay.alphaValue = 0
        addSubview(dimOverlay)
        addSubview(view)
        view.frame = current
        view.bounds = NSRect(origin: .zero, size: current.size)
        var targets = currentTargetFrames()
        targets[nodeID] = maximizedFrame()
        if reduceMotion {
            dimOverlay.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.32
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.dimOverlay.animator().alphaValue = 1
            }
        }
        startAnimation(to: targets, duration: 0.34, primaryID: nodeID,
                       primaryEase: .easeOutQuint, glideEase: .easeOutCubic)
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func restoreMaximized(animated: Bool = true) {
        if standaloneMaximized {
            restoreStandalone()
            return
        }
        guard let mid = maximizedNodeID, let view = nodeViews[mid] else { return }
        let currentScreen = view.frame
        maximizedNodeID = nil
        maximizeSavedFrame = nil
        view.isMaximized = false
        view.applyTheme(colors: colors, style: workspace.appearance, compact: false,
                        sortField: view.fileList.sortField, ascending: view.fileList.sortAscending)
        if dimOverlay.isDescendant(of: cardStage) {
            cardStage.addSubview(view, positioned: .below, relativeTo: dimOverlay)
        } else {
            cardStage.addSubview(view)
        }
        view.setLogicalFrame(logicalFrame(fromScreen: currentScreen))
        let targets = currentTargetFrames()
        if animated {
            startAnimation(to: targets, duration: 0.38, primaryID: mid,
                           primaryEase: .spring, glideEase: .easeOutCubic)
            if reduceMotion {
                dimOverlay.alphaValue = 0
                dimOverlay.removeFromSuperview()
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.26
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    self.dimOverlay.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    guard let self = self, self.maximizedNodeID == nil else { return }
                    self.dimOverlay.removeFromSuperview()
                })
            }
        } else {
            relayout()
            dimOverlay.alphaValue = 0
            dimOverlay.removeFromSuperview()
        }
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func nodeViewDidRequestMaximize(_ view: NodeView) { maximize(nodeID: view.nodeID) }
    func nodeViewDidRequestRestore(_ view: NodeView) { restoreMaximized() }

    /// 切换「最大化托出为独立窗口」选项：关闭时若正处于独立窗口，先还原回画布
    func setStandaloneMaximizeEnabled(_ on: Bool) {
        standaloneMaximizeEnabled = on
        if !on && standaloneMaximized { restoreMaximized() }
    }

    // MARK: - 目录卡片独立窗口最大化 / 还原

    /// 将目录卡片托出为独立窗口：记住卡片在画布中的逻辑帧，主窗口隐藏，
    /// 独立窗口从卡片屏幕位置过渡到适配尺寸；关闭窗口即还原回画布
    private func maximizeStandalone(nodeID: UUID, view: NodeView) {
        guard let win = view.window ?? self.window else { return }
        guard let screen = win.screen ?? NSScreen.main else { return }
        setFocused(nodeID: nodeID, collectionID: nil)
        for idx in workspace.collections.indices where workspace.collections[idx].maximized {
            workspace.collections[idx].maximized = false
        }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        syncCollectionCards()
        cancelAnimations()
        standaloneSavedLogicalFrame = view.frame
        maximizedNodeID = nodeID
        standaloneMaximized = true
        view.isMaximized = true
        view.zoomScale = 1
        view.standaloneWindowMode = true
        let visible = screen.visibleFrame
        let cardScreen = win.convertToScreen(view.convert(view.bounds, to: nil))
        let target = standaloneFrame(for: cardScreen, in: visible)
        standaloneSavedMainWindowFrame = win.frame
        let controller = StandaloneCardWindowController(card: view,
                                                        from: cardScreen,
                                                        to: target,
                                                        animate: !reduceMotion)
        controller.onRequestRestore = { [weak self] in self?.restoreMaximized() }
        wireStandaloneChrome(view: view)
        standaloneNavURLs = [view.nodeURL]
        standaloneNavIndex = 0
        standaloneWindowController = controller
        controller.present()
        syncStandaloneChrome()
        win.orderOut(nil)
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    /// 独立窗口目标帧：从卡片屏幕帧出发，钳制到合理尺寸并完整落在可视区内
    private func standaloneFrame(for cardRect: NSRect, in visible: NSRect) -> NSRect {
        let w = max(640, min(max(cardRect.width, 640), visible.width - 48))
        let h = max(430, min(max(cardRect.height, 430), visible.height - 48))
        var x = cardRect.isEmpty ? visible.midX - w / 2 : cardRect.origin.x
        var y = cardRect.isEmpty ? visible.midY - h / 2 : cardRect.maxY - h
        x = max(visible.minX + 12, min(x, visible.maxX - w - 12))
        y = max(visible.minY + 12, min(y, visible.maxY - h - 12))
        return NSRect(x: x, y: y, width: w, height: h)
    }

    /// 独立窗口还原：卡片送回画布原位，主窗口重新显示
    private func restoreStandalone() {
        guard let mid = maximizedNodeID, let view = nodeViews[mid] else { return }
        clearStandaloneChrome(view: view)
        maximizedNodeID = nil
        standaloneMaximized = false
        let controller = standaloneWindowController
        standaloneWindowController = nil
        controller?.tearDown()
        view.isMaximized = false
        view.standaloneWindowMode = false
        cardStage.addSubview(view)
        // 回画布后恢复显式坐标定位（独立窗口内由约束布局）
        view.translatesAutoresizingMaskIntoConstraints = true
        view.setLogicalFrame(standaloneSavedLogicalFrame)
        view.zoomScale = zoom
        // 独立窗口内可能已导航至子目录；还原画布时回到模型登记的原始目录
        if let node = workspace.nodes.first(where: { $0.id == mid }),
           node.path != view.nodeURL.path, !view.isSearchCard {
            view.updateNodeURL(URL(fileURLWithPath: node.path))
        }
        standaloneSavedLogicalFrame = .zero
        if let frame = standaloneSavedMainWindowFrame {
            standaloneSavedMainWindowFrame = nil
            self.window?.setFrame(frame, display: false)
        }
        self.window?.makeKeyAndOrderFront(nil)
        controller?.dismiss()
        relayout()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    // MARK: - 独立窗口快捷按钮栏与状态栏联动

    /// 接线：快捷按钮栏的后退/前进/撤销/重做，以及状态栏与按钮态的刷新钩子
    private func wireStandaloneChrome(view: NodeView) {
        view.toolbar.onBack = { [weak self] in self?.standaloneNavigate(delta: -1) }
        view.toolbar.onForward = { [weak self] in self?.standaloneNavigate(delta: 1) }
        view.toolbar.onUp = { [weak self] in self?.standaloneNavigateUp() }
        view.toolbar.onToggleHidden = {
            // 与主窗口「显示隐藏文件」共用同一工作区设置，由主窗口控制器执行并刷新全部卡片
            NotificationCenter.default.post(name: .zhigeHiddenFilesToggleRequested, object: nil)
        }
        view.toolbar.onUndo = { [weak self] in self?.standaloneRequestUndo() }
        view.toolbar.onRedo = { [weak self] in self?.standaloneRequestRedo() }
        view.toolbar.onTogglePreview = { [weak self] in self?.standaloneTogglePreview() }
        view.onSelectionChanged = { [weak self] in self?.syncStandaloneChrome() }
        view.onContentChanged = { [weak self] in self?.syncStandaloneChrome() }
        view.onHeaderDoubleClick = { [weak self] in self?.standaloneWindowController?.toggleZoom() }
    }

    /// 还原回画布前摘除钩子，避免残留闭包持有画布
    private func clearStandaloneChrome(view: NodeView) {
        view.toolbar.onBack = nil
        view.toolbar.onForward = nil
        view.toolbar.onUp = nil
        view.toolbar.onToggleHidden = nil
        view.toolbar.onUndo = nil
        view.toolbar.onRedo = nil
        view.toolbar.onTogglePreview = nil
        view.onSelectionChanged = nil
        view.onContentChanged = nil
        view.onHeaderDoubleClick = nil
        standaloneNavURLs = []
        standaloneNavIndex = 0
    }

    /// 独立窗口内后退/前进：沿导航历史切换卡片目录并同步标题、状态栏与按钮态
    private func standaloneNavigate(delta: Int) {
        guard standaloneMaximized, let mid = maximizedNodeID, let view = nodeViews[mid] else { return }
        let target = standaloneNavIndex + delta
        guard standaloneNavURLs.indices.contains(target) else { return }
        standaloneNavIndex = target
        let url = standaloneNavURLs[target]
        view.updateNodeURL(url)
        standaloneWindowController?.navigate(to: url)
        syncStandaloneChrome()
    }

    /// 独立窗口内进入父目录：作为一次新导航记入历史，供后退/前进往返
    private func standaloneNavigateUp() {
        guard standaloneMaximized, let mid = maximizedNodeID, let view = nodeViews[mid] else { return }
        guard standaloneNavURLs.indices.contains(standaloneNavIndex) else { return }
        let current = standaloneNavURLs[standaloneNavIndex]
        let parent = current.deletingLastPathComponent()
        guard parent.path != current.path else { return }   // 已到根卷
        if standaloneNavIndex < standaloneNavURLs.count - 1 {
            standaloneNavURLs.removeSubrange((standaloneNavIndex + 1)...)
        }
        standaloneNavURLs.append(parent)
        standaloneNavIndex = standaloneNavURLs.count - 1
        view.updateNodeURL(parent)
        standaloneWindowController?.navigate(to: parent)
        syncStandaloneChrome()
    }

    /// 快捷按钮栏的撤销/重做：交由主窗口控制器执行统一撤销栈操作（与「编辑」菜单同一实现）
    private func standaloneRequestUndo() {
        NotificationCenter.default.post(name: .zhigeUndoRequested, object: nil)
        DispatchQueue.main.async { [weak self] in self?.syncStandaloneChrome() }
    }

    private func standaloneRequestRedo() {
        NotificationCenter.default.post(name: .zhigeRedoRequested, object: nil)
        DispatchQueue.main.async { [weak self] in self?.syncStandaloneChrome() }
    }

    /// 独立窗口预览开关：切换右侧预览面板并同步按钮高亮与面板内容
    private func standaloneTogglePreview() {
        standaloneWindowController?.togglePreview()
        syncStandaloneChrome()
    }

    /// 同步独立窗口的按钮可用状态与状态栏内容
    private func syncStandaloneChrome() {
        guard standaloneMaximized, let mid = maximizedNodeID, let view = nodeViews[mid] else { return }
        let canGoUp: Bool = {
            guard standaloneNavURLs.indices.contains(standaloneNavIndex) else { return false }
            let current = standaloneNavURLs[standaloneNavIndex]
            return current.deletingLastPathComponent().path != current.path
        }()
        view.toolbar.updateState(back: standaloneNavIndex > 0,
                                 forward: standaloneNavIndex < standaloneNavURLs.count - 1,
                                 up: canGoUp,
                                 undo: UndoStack.shared.canUndo,
                                 redo: UndoStack.shared.canRedo,
                                 hiddenOn: Store.shared.showsHiddenFiles,
                                 previewOn: standaloneWindowController?.isPreviewVisible ?? false)
        standaloneWindowController?.refreshStatusBar()
        standaloneWindowController?.refreshPreviewPanel()
    }

    // MARK: - 卡片开合动画与分支配色同步

    private func cancelAnimations() {
        panAnimation = nil
        pendingRevealNodeID = nil
        pendingCloseRecenter = false
        for (id, anim) in cardAnimations where anim.removeOnFinish {
            // 最小化收起动画中的卡片仍属于工作区：仅隐藏保留，便于随时从图标恢复；关闭动画则回收视图
            if workspace.nodes.contains(where: { $0.id == id }) {
                nodeViews[id]?.isHidden = true
                nodeViews[id]?.alphaValue = 1
            } else {
                nodeViews[id]?.removeFromSuperview()
                nodeViews.removeValue(forKey: id)
            }
        }
        cardAnimations.removeAll()
        for id in Array(collectionAnimations.keys) { finalizeCollectionAnimation(id) }
        collectionAnimations.removeAll()
        if stagingAnimation != nil {
            stagingAnimation = nil
            stagingCard.isAnimatingFrame = false
            if let last = lastStagingFrame, stagingCard.frame != last {
                stagingCard.frame = last
                stagingCard.needsLayout = true
                stagingCard.layoutSubtreeIfNeeded()
            }
        }
        animationTimer?.invalidate()
        animationTimer = nil
        for view in nodeViews.values { view.alphaValue = 1 }
        for view in collectionCards.values { view.alphaValue = 1 }
    }

    private func ensureAnimationTimer() {
        guard animationTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tickAnimations()
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    private func interpolatedRect(from: NSRect, to: NSRect, ease: CardEase, t: Double) -> NSRect {
        let e = t >= 1 ? 1 : ease.progress(t)
        return NSRect(
            x: from.origin.x + (to.origin.x - from.origin.x) * e,
            y: from.origin.y + (to.origin.y - from.origin.y) * e,
            width: from.size.width + (to.size.width - from.size.width) * e,
            height: from.size.height + (to.size.height - from.size.height) * e
        )
    }

    /// 选集卡片动画结束后回到由数据驱动的最终帧与正常布局
    private func finalizeCollectionAnimation(_ id: UUID) {
        guard let view = collectionCards[id] else { return }
        view.suppressFrameAutosize = false
        view.alphaValue = 1
        guard let col = workspace.collections.first(where: { $0.id == id }) else { return }
        let f = collectionFrame(for: col, view: view)
        view.isHidden = col.minimized
        if view.frame != f { view.frame = f }
        view.needsLayout = true
        if view.window != nil { view.layoutSubtreeIfNeeded() }
    }

    /// 启动选集卡片帧过渡：模型状态已切到最终态，视图从旧帧平滑过渡到 collectionFrame
    private func animateCollectionCard(id: UUID, from: NSRect, duration: TimeInterval,
                                       ease: CardEase, fromAlpha: CGFloat = 1, toAlpha: CGFloat = 1,
                                       removeOnFinish: Bool = false) {
        guard let view = collectionCards[id] else { return }
        let target = view.frame
        if reduceMotion {
            view.suppressFrameAutosize = false
            view.alphaValue = 1
            view.needsLayout = true
            if view.window != nil { view.layoutSubtreeIfNeeded() }
            return
        }
        view.suppressFrameAutosize = true
        view.frame = from
        view.alphaValue = fromAlpha
        view.needsLayout = true
        if view.window != nil { view.layoutSubtreeIfNeeded() }
        collectionAnimations[id] = CardAnimation(
            from: from, to: target, inStage: true,
            fromAlpha: fromAlpha, toAlpha: toAlpha,
            begin: Date().timeIntervalSinceReferenceDate,
            duration: duration, removeOnFinish: removeOnFinish, ease: ease
        )
        ensureAnimationTimer()
    }

    private func currentTargetFrames() -> [UUID: NSRect] {
        var out: [UUID: NSRect] = [:]
        for node in workspace.nodes { out[node.id] = nodeFrame(for: node) }
        return out
    }

    private func branchColor(for node: CanvasNode) -> NSColor {
        if workspace.allowFinderColors, !node.isSearchCard,
           let tagged = FinderColors.primaryColor(for: URL(fileURLWithPath: node.path)) {
            return tagged
        }
        return Palette.color(node.colorIndex)
    }

    func applyFinderColors() {
        FinderColors.enabled = workspace.allowFinderColors
        for node in workspace.nodes {
            guard let view = nodeViews[node.id] else { continue }
            let color = branchColor(for: node)
            view.branchColor = color
            view.applyTheme(colors: colors, style: workspace.appearance, compact: false,
                            sortField: view.fileList.sortField, ascending: view.fileList.sortAscending)
            view.fileList.reload()
        }
        syncMinimizedIcons()
        syncOpenBranchColors()
        updateConnections()
        needsDisplay = true
    }

    /// 目录改名或移动后，同步按路径保存的便签键与文件标记
    private func migrateCardNotes(_ relocations: [(from: String, to: String)]) {
        guard !relocations.isEmpty else { return }
        if !workspace.cardNotes.isEmpty {
            var migrated: [String: CardNoteData] = [:]
            for (path, note) in workspace.cardNotes {
                var newPath = path
                for (from, to) in relocations where path == from || path.hasPrefix(from + "/") {
                    newPath = to + path.dropFirst(from.count)
                    break
                }
                migrated[newPath] = note
            }
            workspace.cardNotes = migrated
        }
        if !workspace.fileMarks.isEmpty {
            var migrated: [String: String] = [:]
            for (path, mark) in workspace.fileMarks {
                var newPath = path
                for (from, to) in relocations where path == from || path.hasPrefix(from + "/") {
                    newPath = to + path.dropFirst(from.count)
                    break
                }
                migrated[newPath] = mark
            }
            workspace.fileMarks = migrated
            syncFileMarksToViews()
        }
    }

    private func syncFileMarksToViews() {
        let marks = workspace.fileMarks
        for view in nodeViews.values { view.updateFileMarks(marks) }
    }

    /// 撤销/重做后同步已打开卡片的路径、父子连线与列表内容
    func applyPathRelocations(_ relocations: [(from: String, to: String)]) {
        if !relocations.isEmpty {
            migrateCardNotes(relocations)
            for i in workspace.nodes.indices {
                var path = workspace.nodes[i].path
                for (from, to) in relocations where path == from || path.hasPrefix(from + "/") {
                    path = to + path.dropFirst(from.count)
                    break
                }
                guard path != workspace.nodes[i].path else { continue }
                workspace.nodes[i].path = path
                nodeViews[workspace.nodes[i].id]?.updateNodeURL(URL(fileURLWithPath: path))
            }
        }
        syncNodeRelations()
        refreshAll()
        relayout()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    /// 启动时或切换工作区后校正已保存的父子关系，保证旧版工作区也能正确连线
    func repairNodeRelations() {
        if syncNodeRelations() { relayout() }
    }

    /// 按磁盘目录层级重建卡片父子关系，确保移动/改名后导线与分支高亮指向新的上级卡片
    @discardableResult
    private func syncNodeRelations() -> Bool {
        var idByPath: [String: UUID] = [:]
        for node in workspace.nodes where !node.isSearchCard {
            if idByPath[node.path] == nil { idByPath[node.path] = node.id }
        }
        var changed = false
        for i in workspace.nodes.indices {
            let node = workspace.nodes[i]
            if node.isSearchCard {
                if node.parentID != nil {
                    workspace.nodes[i].parentID = nil
                    changed = true
                }
                continue
            }
            // 压缩包卡片以原压缩包所在目录作为父级，重启后仍与来源卡片保持连线
            let parentPath = ((node.archivePath ?? node.path) as NSString).deletingLastPathComponent
            var parentID = idByPath[parentPath]
            if parentID == nil {
                // 直接上级未打开时挂到最深一层已打开祖先卡，导线胶囊负责展开中间层级
                parentID = workspace.nodes.filter { candidate in
                    guard !candidate.isSearchCard else { return false }
                    let base = candidate.path.hasSuffix("/") ? candidate.path : candidate.path + "/"
                    return parentPath.hasPrefix(base) && candidate.path != parentPath
                }.max(by: { $0.path.count < $1.path.count })?.id
            }
            if parentID == node.id { continue }
            if workspace.nodes[i].parentID != parentID {
                workspace.nodes[i].parentID = parentID
                changed = true
            }
        }
        if changed { onDirty?() }
        return changed
    }

    private func syncOpenBranchColors() {
        var map: [UUID: [String: NSColor]] = [:]
        for node in workspace.nodes {
            guard let pid = node.parentID else { continue }
            map[pid, default: [:]][node.path] = branchColor(for: node)
        }
        for (id, view) in nodeViews {
            if let node = workspace.nodes.first(where: { $0.id == id }) {
                let color = branchColor(for: node)
                if !view.branchColor.isEqual(color) {
                    view.branchColor = color
                    view.applyTheme(colors: colors, style: workspace.appearance, compact: false,
                                    sortField: view.fileList.sortField, ascending: view.fileList.sortAscending)
                }
            }
            let next = map[id] ?? [:]
            let old = view.fileList.openBranchColors
            let same = next.count == old.count && next.allSatisfy { key, color in
                old[key]?.isEqual(color) ?? false
            }
            if !same { view.fileList.openBranchColors = next }
        }
    }

    private func suppressDoubleClicks(duration: TimeInterval = 0.45) {
        let until = Date().addingTimeInterval(duration)
        for view in nodeViews.values { view.fileList.suppressDoubleClickUntil = until }
    }

    /// targets 为屏幕坐标目标帧，按卡片所在容器自动换算为逻辑或屏幕坐标；
    /// 主卡片使用轻盈的回弹/缓出曲线，其余卡片以平滑缓出随之让位
    private func startAnimation(to screenTargets: [UUID: NSRect], duration: TimeInterval,
                                primaryID: UUID? = nil,
                                primaryEase: CardEase = .spring,
                                glideEase: CardEase = .easeOutCubic) {
        syncOpenBranchColors()
        let now = Date().timeIntervalSinceReferenceDate
        let compact = false
        for (id, view) in nodeViews {
            guard let screen = screenTargets[id] else { continue }
            let inStage = (id != maximizedNodeID)
            let to = inStage ? logicalFrame(fromScreen: screen) : screen
            if inStage && view.superview !== cardStage {
                if dimOverlay.isDescendant(of: cardStage) {
                    cardStage.addSubview(view, positioned: .below, relativeTo: dimOverlay)
                } else {
                    cardStage.addSubview(view)
                }
            } else if !inStage && view.superview !== self {
                addSubview(view)
            }
            view.zoomScale = zoom
            if view.compact != compact {
                view.applyTheme(colors: colors, style: workspace.appearance, compact: compact,
                                sortField: view.fileList.sortField, ascending: view.fileList.sortAscending)
            }
            if reduceMotion {
                view.frame = to
                view.alphaValue = 1
                cardAnimations.removeValue(forKey: id)
                continue
            }
            let from = view.frame
            let sameFrame = abs(from.origin.x - to.origin.x) < 0.5 && abs(from.origin.y - to.origin.y) < 0.5
                && abs(from.size.width - to.size.width) < 0.5 && abs(from.size.height - to.size.height) < 0.5
            if sameFrame && view.alphaValue > 0.99 {
                cardAnimations.removeValue(forKey: id)
            } else {
                let ease: CardEase = (id == primaryID) ? primaryEase : glideEase
                cardAnimations[id] = CardAnimation(from: from, to: to, inStage: inStage,
                                                   fromAlpha: view.alphaValue, toAlpha: 1,
                                                   begin: now, duration: duration,
                                                   removeOnFinish: false, ease: ease)
            }
        }
        bringCollectionsToFront()
        needsDisplay = true
        updateConnections()
        if !cardAnimations.isEmpty { ensureAnimationTimer() }
    }

    /// 手动平移 / 缩放或切换焦点时中止自动视口过渡，避免与用户操作争抢
    private func cancelPanTransition() {
        panAnimation = nil
        pendingRevealNodeID = nil
        pendingCloseRecenter = false
    }

    private func tickAnimations() {
        let now = Date().timeIntervalSinceReferenceDate
        var nodeFinished = true
        let pendingReveal = pendingRevealNodeID
        var revealReady: UUID?
        for (id, anim) in cardAnimations {
            let t = anim.duration > 0 ? max(0, min(1, (now - anim.begin) / anim.duration)) : 1
            let f = interpolatedRect(from: anim.from, to: anim.to, ease: anim.ease, t: t)
            if let view = nodeViews[id] {
                view.frame = f
                let a = t >= 1 ? anim.toAlpha
                    : anim.fromAlpha + (anim.toAlpha - anim.fromAlpha) * anim.ease.progress(t)
                view.alphaValue = max(0, min(1, a))
            }
            if t < 1 { nodeFinished = false }
            if t >= 1, id == pendingReveal { revealReady = id }
        }
        if nodeFinished && !cardAnimations.isEmpty {
            for (id, anim) in cardAnimations where anim.removeOnFinish {
                if workspace.nodes.contains(where: { $0.id == id }) {
                    nodeViews[id]?.isHidden = true
                    nodeViews[id]?.alphaValue = 1
                } else {
                    nodeViews[id]?.removeFromSuperview()
                    nodeViews.removeValue(forKey: id)
                }
            }
            cardAnimations.removeAll()
        }
        // 新卡片完全展开后再平移画布
        if let id = revealReady, pendingRevealNodeID == id {
            beginRevealPan(for: id)
        }
        // 关闭卡片完全收起后再移动画布回正
        if pendingCloseRecenter && cardAnimations.isEmpty {
            pendingCloseRecenter = false
            recenterPanAfterClosing()
        }
        var finishedCollections: [UUID] = []
        for (id, anim) in collectionAnimations {
            let t = anim.duration > 0 ? max(0, min(1, (now - anim.begin) / anim.duration)) : 1
            let f = interpolatedRect(from: anim.from, to: anim.to, ease: anim.ease, t: t)
            if let view = collectionCards[id] {
                view.frame = f
                let a = t >= 1 ? anim.toAlpha
                    : anim.fromAlpha + (anim.toAlpha - anim.fromAlpha) * anim.ease.progress(t)
                view.alphaValue = max(0, min(1, a))
                view.needsLayout = true
                if view.window != nil { view.layoutSubtreeIfNeeded() }
            }
            if t >= 1 { finishedCollections.append(id) }
        }
        for id in finishedCollections {
            collectionAnimations.removeValue(forKey: id)
            finalizeCollectionAnimation(id)
        }
        if let anim = stagingAnimation {
            let t = anim.duration > 0 ? max(0, min(1, (now - anim.begin) / anim.duration)) : 1
            let f = interpolatedRect(from: anim.from, to: anim.to, ease: anim.ease, t: t)
            stagingCard.frame = f
            stagingCard.needsLayout = true
            stagingCard.layoutSubtreeIfNeeded()
            if t >= 1 {
                stagingAnimation = nil
                stagingCard.isAnimatingFrame = false
                if stagingCard.frame != anim.to { stagingCard.frame = anim.to }
                lastStagingFrame = anim.to
                stagingCard.needsLayout = true
                stagingCard.layoutSubtreeIfNeeded()
            }
        }
        if let anim = panAnimation {
            let t = anim.duration > 0 ? max(0, min(1, (now - anim.begin) / anim.duration)) : 1
            let e = t >= 1 ? 1 : anim.ease.progress(t)
            workspace.panX = Double(anim.fromX + (anim.toX - anim.fromX) * e)
            workspace.panY = Double(anim.fromY + (anim.toY - anim.fromY) * e)
            if t >= 1 {
                workspace.panX = Double(anim.toX)
                workspace.panY = Double(anim.toY)
                panAnimation = nil
            }
            syncViewport()
            if t >= 1 {
                delegate?.canvasViewDidChange(self)
                onDirty?()
            }
        }
        if cardAnimations.isEmpty && collectionAnimations.isEmpty && stagingAnimation == nil && panAnimation == nil {
            animationTimer?.invalidate()
            animationTimer = nil
        }
        updateConnections()
    }

    /// 计算将矩形完整带入视口所需的最小平移量（统一使用 24pt 安全边距）
    private func revealDelta(for rect: NSRect) -> NSPoint {
        var dx: CGFloat = 0, dy: CGFloat = 0
        let right = bounds.width - trailingOverlayInset
        if rect.minX < 24 { dx = 24 - rect.minX }
        else if rect.maxX > right - 24 { dx = right - 24 - rect.maxX }
        if rect.minY < 24 { dy = 24 - rect.minY }
        else if rect.maxY > bounds.height - 24 { dy = bounds.height - 24 - rect.maxY }
        return NSPoint(x: dx, y: dy)
    }

    private func adjustPanToReveal(_ rect: NSRect) {
        guard bounds.width > 120, bounds.height > 120 else { return }
        cancelPanTransition()
        let d = revealDelta(for: rect)
        guard d.x != 0 || d.y != 0 else { return }
        workspace.panX += Double(d.x)
        workspace.panY += Double(d.y)
        // 平移后必须同步逻辑容器 bounds，否则卡片渲染位置与导线换算所用 pan 不一致
        syncCardStage()
        updateConnections()
        needsDisplay = true
    }

    private func isFullyVisible(_ rect: NSRect, inset: CGFloat = 24) -> Bool {
        rect.minX >= inset && rect.maxX <= bounds.width - trailingOverlayInset - inset &&
        rect.minY >= inset && rect.maxY <= bounds.height - inset
    }

    /// 当前所有卡片在画布坐标系中的整体水平跨度
    private func contentHorizontalSpan() -> (minX: CGFloat, maxX: CGFloat)? {
        let frames = workspace.nodes.map { nodeFrame(for: $0) }
        guard let minX = frames.map(\.minX).min(), let maxX = frames.map(\.maxX).max() else { return nil }
        return (minX, maxX)
    }

    /// 新卡片完全展开后再平移画布使其完整可见：按当前布局坐标系计算所需位移，
    /// 以平滑缓出过渡过去（不改变缩放比），避免展开动画与画布位移叠加造成眩晕
    private func beginRevealPan(for nodeID: UUID) {
        pendingRevealNodeID = nil
        guard maximizedNodeID == nil, bounds.width > 120, bounds.height > 120,
              let node = workspace.nodes.first(where: { $0.id == nodeID }),
              nodeViews[nodeID] != nil, !node.minimized else { return }
        let target = nodeFrame(for: node)
        guard !isFullyVisible(target) else { return }
        let d = revealDelta(for: target)
        guard d.x != 0 || d.y != 0 else { return }
        if reduceMotion {
            workspace.panX += Double(d.x)
            workspace.panY += Double(d.y)
            syncViewport()
            delegate?.canvasViewDidChange(self)
            onDirty?()
            return
        }
        let from = pan
        panAnimation = PanAnimation(fromX: from.x, fromY: from.y,
                                   toX: from.x + d.x, toY: from.y + d.y,
                                   begin: Date().timeIntervalSinceReferenceDate,
                                   duration: 0.32, ease: .easeOutCubic)
        ensureAnimationTimer()
    }

    /// 新开卡片后仅平移画布使其完整可见，保持当前缩放比不变
    private func ensureNodeFullyVisible(_ id: UUID) {
        guard let node = workspace.nodes.first(where: { $0.id == id }) else { return }
        let target = nodeFrame(for: node)
        guard !isFullyVisible(target) else { return }
        adjustPanToReveal(target)
    }

    /// 侧栏显隐改变可用宽度后，仅平移画布避免右侧卡片被裁切，不改变缩放比
    func ensureCardsFitInViewport() {
        guard maximizedNodeID == nil, !workspace.nodes.isEmpty,
              bounds.width > 120, bounds.height > 120,
              let span = contentHorizontalSpan() else { return }
        cancelPanTransition()
        var dx: CGFloat = 0
        if span.maxX > bounds.width - 24 { dx = bounds.width - 24 - span.maxX }
        else if span.minX < 24 { dx = 24 - span.minX }
        guard dx != 0 else { return }
        workspace.panX += Double(dx)
        syncViewport()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func applyAppearance() {
        if maximizedNodeID != nil { dimOverlay.layer?.backgroundColor = dimColor.cgColor }
        for view in nodeViews.values {
            view.applyTheme(colors: colors, style: workspace.appearance, compact: false,
                            sortField: view.fileList.sortField, ascending: view.fileList.sortAscending)
        }
        relayout()
        syncMinimizedIcons()
    }

    func applySort() {
        for view in nodeViews.values {
            view.applyTheme(colors: colors, style: workspace.appearance, compact: false,
                            sortField: workspace.sortField, ascending: workspace.sortAscending)
            view.refresh()
        }
    }

    func refreshAll() { for view in nodeViews.values { view.refresh() } }
    func nodeView(for id: UUID) -> NodeView? { nodeViews[id] }

    // MARK: - 状态栏路径

    private func setFocused(nodeID: UUID?, collectionID: UUID?, notify: Bool = true) {
        if focusedNodeID == nodeID && focusedCollectionID == collectionID { return }
        focusedNodeID = nodeID
        focusedCollectionID = collectionID
        if notify { delegate?.canvasViewStatusPathDidChange(self) }
    }

    /// 鼠标按下时按点击位置更新当前卡片；点在卡片之外（画布空白、侧栏、工具栏）时保留原卡片
    func updateFocusedCard(for event: NSEvent) {
        guard let mainWindow = window, event.window === mainWindow, let content = mainWindow.contentView else { return }
        let point = content.convert(event.locationInWindow, from: nil)
        var view = content.hitTest(point)
        while let cur = view {
            if let nodeView = cur as? NodeView {
                setFocused(nodeID: nodeView.nodeID, collectionID: nil)
                return
            }
            if let card = cur as? CollectionCardView {
                setFocused(nodeID: nil, collectionID: card.collection.id)
                return
            }
            view = cur.superview
        }
    }

    /// 状态栏路径与统计：卡片内选中文件优先，其次当前卡片目录；未交互时回退到首张可见卡片
    func statusBarPath() -> StatusBarPath? {
        if let cid = focusedCollectionID, let card = collectionCards[cid], !card.isHidden {
            if let selected = selectedCollectionItem, selected.collectionID == cid {
                let trailing = selected.item.exists ? nil : "原位置已失效".localized
                let stats = selected.item.exists
                    ? StatusBarSummary.selectionText(for: [URL(fileURLWithPath: selected.item.sourcePath)])
                    : nil
                return StatusBarPath(path: selected.item.sourcePath, trailing: trailing, stats: stats)
            }
            let col = card.collection
            return StatusBarPath(virtualTitle: "虚拟选集".localized,
                                 detail: "\(col.name) · \(L10n.fmt("%@ 项", String(col.items.count)))")
        }
        let nodeID: UUID? = {
            if let id = focusedNodeID, let view = nodeViews[id], !view.isHidden { return id }
            if let mid = maximizedNodeID, let view = nodeViews[mid], !view.isHidden { return mid }
            return workspace.nodes.first(where: { !$0.minimized && nodeViews[$0.id] != nil })?.id
        }()
        guard let id = nodeID, let view = nodeViews[id] else { return nil }
        let selected = view.fileList.selectedURLs()
        if let first = selected.first {
            return StatusBarPath(path: first.path, stats: StatusBarSummary.selectionText(for: selected))
        }
        if view.isSearchCard {
            let query = workspace.nodes.first(where: { $0.id == id })?.searchQuery ?? ""
            return StatusBarPath(virtualTitle: "搜索结果".localized, detail: query)
        }
        if let archive = workspace.nodes.first(where: { $0.id == id })?.archivePath {
            return StatusBarPath(path: archive)
        }
        let folderPath = view.nodeURL.path
        let lookup = FolderSizeCache.shared.lookup(for: folderPath) { [weak self] in
            guard let self else { return }
            self.delegate?.canvasViewStatusPathDidChange(self)
        }
        let sizeBytes: Int64? = {
            if case .ready(let bytes) = lookup { return bytes }
            return nil
        }()
        let stats = StatusBarSummary.folderText(count: view.fileList.entries.count, sizeBytes: sizeBytes)
        return StatusBarPath(path: folderPath, stats: stats)
    }

    // MARK: - 节点增删

    @discardableResult
    func addNode(at path: String, parentID: UUID?, focusNew: Bool = true, archivePath: String? = nil) -> CanvasNode {
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        // 从外部打开目录时按路径复用任意层级的已有卡片（启动修复可能已把它挂到父卡片下），不重复建卡
        if let existing = workspace.nodes.first(where: { $0.path == path && ($0.parentID == parentID || parentID == nil) }) {
            if focusNew { focus(on: existing.id) }
            return existing
        }
        cancelAnimations()
        let parentColor = parentID.flatMap { id in workspace.nodes.first(where: { $0.id == id })?.colorIndex }
        let usedColors = Set(workspace.nodes.map(\.colorIndex))
        let startSlot = (parentColor ?? -1) + 1
        // 优先取未被占用的分支色，按晴蓝起始的色表顺序依次分配，尽量让同时打开的卡片颜色互不相同
        let colorIndex = (workspace.tintSubfolders && parentColor != nil)
            ? parentColor!
            : ((0..<Palette.colors.count).map { (startSlot + $0) % Palette.colors.count }.first { !usedColors.contains($0) }
                ?? (startSlot % Palette.colors.count))
        var node = CanvasNode(path: path, x: 80, y: 80, colorIndex: colorIndex, parentID: parentID)
        // 手动排布下新增无父卡片时，避开已有卡片，避免默认叠在同一位置
        if parentID == nil && workspace.layoutMode == .manual {
            let pos = nextFreeRootPosition(width: CGFloat(node.width), height: CGFloat(node.height))
            node.x = Double(pos.x)
            node.y = Double(pos.y)
        }
        node.archivePath = archivePath
        if let stored = workspace.cardNotes[path] {
            node.note = stored.text
            node.noteColor = stored.colorHex
        }
        workspace.nodes.append(node)
        makeNodeView(for: node)
        // 打开子文件夹时回到树状并排布局，避免卡片叠加
        if parentID != nil && workspace.layoutMode == .manual {
            workspace.layoutMode = .treeRight
        }
        // 新卡片内容已同步加载，打开时立即按内容与一屏预算重算高度并参与排布
        autoFitCardHeights()
        recomputePositions()
        let targets = currentTargetFrames()
        // 新卡先在当前视口内展开，等完全打开后再由 beginRevealPan 平移画布带入可视区
        let needsReveal = focusNew && targets[node.id].map { !isFullyVisible($0) } ?? false
        if let target = targets[node.id], let view = nodeViews[node.id] {
            let origin: NSRect
            if let pid = parentID, let pv = nodeViews[pid] {
                let parentScreen = screenFrame(fromLogical: pv.frame)
                origin = logicalFrame(fromScreen: NSRect(x: parentScreen.maxX - 6,
                                                        y: min(parentScreen.maxY - 40, parentScreen.minY + 48),
                                                        width: 28, height: 36))
            } else {
                origin = logicalFrame(fromScreen: NSRect(x: target.midX - 14, y: target.midY - 14,
                                                        width: 28, height: 28))
            }
            view.frame = origin
            view.alphaValue = 0
        }
        if focusNew { setFocused(nodeID: node.id, collectionID: nil, notify: false) }
        startAnimation(to: targets, duration: 0.38, primaryID: node.id,
                       primaryEase: .spring, glideEase: .easeOutCubic)
        if needsReveal {
            if !reduceMotion, cardAnimations[node.id] != nil {
                pendingRevealNodeID = node.id
            } else {
                beginRevealPan(for: node.id)
            }
        }
        suppressDoubleClicks()
        delegate?.canvasViewDidChange(self)
        onDirty?()
        // 下一帧窗口布局定型后兜底重算；若高度未变则不会打断动画
        DispatchQueue.main.async { [weak self] in self?.refitCardHeights() }
        return node
    }

    /// 将搜索结果固定为画布上的独立卡片（无父子关系、不随自动排布移动）
    @discardableResult
    func addSearchCard(query: String, scope: String, roots: [String],
                       includeContent: Bool, pinned: Bool = true) -> CanvasNode {
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        cancelAnimations()
        let usedColors = Set(workspace.nodes.map(\.colorIndex))
        let colorIndex = (0..<Palette.colors.count).first { !usedColors.contains($0) }
            ?? (workspace.nodes.count % Palette.colors.count)
        var node = CanvasNode(path: NSHomeDirectory(), x: 80, y: 80,
                              colorIndex: colorIndex, parentID: nil)
        node.pinned = pinned
        node.searchQuery = query
        node.searchScope = scope
        node.searchRoots = roots
        node.includeContent = includeContent
        node.width = 520
        node.height = 480
        // 以当前可见区域为基准找一个不重叠的位置
        let visible = NSRect(x: -pan.x / zoom, y: -pan.y / zoom,
                             width: bounds.width / zoom, height: bounds.height / zoom)
        var origin = NSPoint(x: visible.minX + 72, y: visible.minY + 64)
        for _ in 0..<12 {
            let overlaps = workspace.nodes.contains { other in
                let p = cachedPositions[other.id] ?? NSPoint(x: other.x, y: other.y)
                return abs(p.x - origin.x) < 360 && abs(p.y - origin.y) < 320
            }
            if !overlaps { break }
            origin.x += 48
            origin.y += 48
        }
        node.x = Double(origin.x)
        node.y = Double(origin.y)
        workspace.nodes.append(node)
        makeNodeView(for: node)
        recomputePositions()
        let targets = currentTargetFrames()
        let needsReveal = targets[node.id].map { !isFullyVisible($0) } ?? false
        if let target = targets[node.id], let view = nodeViews[node.id] {
            view.frame = logicalFrame(fromScreen: NSRect(x: target.midX - 14, y: target.midY - 14,
                                                        width: 28, height: 28))
            view.alphaValue = 0
        }
        startAnimation(to: targets, duration: 0.38, primaryID: node.id,
                       primaryEase: .spring, glideEase: .easeOutCubic)
        if needsReveal {
            if !reduceMotion, cardAnimations[node.id] != nil {
                pendingRevealNodeID = node.id
            } else {
                beginRevealPan(for: node.id)
            }
        }
        suppressDoubleClicks()
        setFocused(nodeID: node.id, collectionID: nil, notify: false)
        delegate?.canvasViewDidChange(self)
        onDirty?()
        // 下一帧窗口布局定型后兜底重算；若高度未变则不会打断动画
        DispatchQueue.main.async { [weak self] in self?.refitCardHeights() }
        return node
    }

    func removeNode(_ id: UUID) {
        closeCards(rootIDs: [id], includeDescendants: true, registerUndo: true)
    }

    /// 清空画布：整批卡片合并为一条可撤销记录
    func closeAllCards() {
        guard !workspace.nodes.isEmpty else { return }
        closeCards(rootIDs: Set(workspace.nodes.map(\.id)), includeDescendants: false,
                   registerUndo: true, labelOverride: "清空画布".localized)
    }

    /// 关闭卡片（含可选后代），按需压入统一撤销栈；重做时复用同一入口但不重复记账
    private func closeCards(rootIDs: Set<UUID>, includeDescendants: Bool, registerUndo: Bool,
                            labelOverride: String? = nil, presentToast: Bool = true) {
        let existingIDs = Set(workspace.nodes.map(\.id))
        var closing = rootIDs.intersection(existingIDs)
        guard !closing.isEmpty else { return }
        if includeDescendants {
            // 递归收集所有后代节点，关闭父级时一并关闭已展开的子目录
            var expanded = true
            while expanded {
                expanded = false
                for node in workspace.nodes {
                    if let parent = node.parentID, closing.contains(parent), !closing.contains(node.id) {
                        closing.insert(node.id)
                        expanded = true
                    }
                }
            }
        }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        cancelAnimations()
        let snapshot = makeClosedSnapshot(closing: closing, labelOverride: labelOverride)
        let now = Date().timeIntervalSinceReferenceDate
        for nid in closing {
            minimizedIcons[nid]?.removeFromSuperview()
            minimizedIcons.removeValue(forKey: nid)
            guard let view = nodeViews[nid] else { continue }
            let screenFrom = screenFrame(fromLogical: view.frame)
            let destScreen: NSRect
            if let pid = workspace.nodes.first(where: { $0.id == nid })?.parentID,
               let pv = nodeViews[pid] {
                let parentScreen = screenFrame(fromLogical: pv.frame)
                destScreen = NSRect(x: parentScreen.maxX - 6,
                                    y: min(parentScreen.maxY - 38, parentScreen.minY + 48),
                                    width: 24, height: 32)
            } else {
                destScreen = NSRect(x: screenFrom.midX - 12, y: screenFrom.midY - 12,
                                    width: 24, height: 24)
            }
            cardAnimations[nid] = CardAnimation(from: view.frame,
                                                to: logicalFrame(fromScreen: destScreen),
                                                inStage: true,
                                                fromAlpha: view.alphaValue, toAlpha: 0,
                                                begin: now, duration: 0.24,
                                                removeOnFinish: true, ease: .easeInCubic)
        }
        workspace.nodes.removeAll { closing.contains($0.id) }
        selectedNodeIDs.subtract(closing)
        if let focused = focusedNodeID, closing.contains(focused) { focusedNodeID = nil }
        // 关闭卡片后立即按剩余同列卡片重算高度，随关闭动画一并过渡，无需等窗口重获焦点
        autoFitCardHeights()
        recomputePositions()
        let targets = currentTargetFrames()
        startAnimation(to: targets, duration: 0.30, glideEase: .easeOutCubic)
        // 先完整播放关闭 / 让位动画，全部结束后再按当前布局逻辑平滑移动画布回正
        if cardAnimations.isEmpty {
            pendingCloseRecenter = false
            recenterPanAfterClosing()
        } else {
            pendingCloseRecenter = true
        }
        suppressDoubleClicks()
        delegate?.canvasViewDidChange(self)
        delegate?.canvasViewStatusPathDidChange(self)
        onDirty?()
        if registerUndo {
            UndoStack.shared.push(UndoEntry(
                label: snapshot.label,
                workspaceID: snapshot.workspaceID,
                undo: { [weak self] in self?.restoreClosedCards(snapshot) ?? UndoResult() },
                redo: { [weak self] in self?.redoClosedCards(snapshot) ?? UndoResult() }
            ))
        }
        if presentToast {
            let text = snapshot.singleTitle.map { L10n.fmt("已关闭“%@”", $0) }
                ?? L10n.fmt("已关闭 %@ 张卡片", String(snapshot.count))
            showToast(text, actionTitle: "撤销".localized, duration: 5.0) { [weak self] in
                self?.dismissActionToast()
                self?.onUndoRequested?()
            }
        }
    }

    private func makeClosedSnapshot(closing: Set<UUID>, labelOverride: String?) -> ClosedCardsSnapshot {
        var items: [(index: Int, node: CanvasNode)] = []
        for (idx, node) in workspace.nodes.enumerated() where closing.contains(node.id) {
            items.append((idx, node))
        }
        let singleTitle = items.count == 1 ? cardTitle(for: items[0].node) : nil
        let label: String
        if let labelOverride {
            label = labelOverride
        } else if let singleTitle {
            label = L10n.fmt("关闭“%@”", singleTitle)
        } else {
            label = L10n.fmt("关闭 %@ 张卡片", String(items.count))
        }
        return ClosedCardsSnapshot(workspaceID: workspace.id, items: items,
                                   selectedNodeIDs: selectedNodeIDs,
                                   focusedNodeID: focusedNodeID,
                                   focusedCollectionID: focusedCollectionID,
                                   panX: workspace.panX, panY: workspace.panY, zoom: workspace.zoom,
                                   label: label, singleTitle: singleTitle)
    }

    private func cardTitle(for node: CanvasNode) -> String {
        if node.isSearchCard {
            let query = node.searchQuery ?? ""
            return query.isEmpty ? "搜索".localized : query
        }
        let name = (node.path as NSString).lastPathComponent
        return name.isEmpty ? node.path : name
    }

    /// 从关闭快照恢复卡片：按原顺序归位，保留位置、父子关系、收放状态、选中聚焦与视口
    private func restoreClosedCards(_ snapshot: ClosedCardsSnapshot) -> UndoResult {
        guard workspace.id == snapshot.workspaceID else {
            return UndoResult(errors: ["该操作属于其他工作区，无法在当前画布恢复。".localized])
        }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        cancelAnimations()

        var result = UndoResult()
        let existingIDs = Set(workspace.nodes.map(\.id))
        var restoredItems: [(index: Int, node: CanvasNode)] = []
        for item in snapshot.items.sorted(by: { $0.index < $1.index }) where !existingIDs.contains(item.node.id) {
            let node = item.node
            // 搜索卡与压缩包内卡片不依赖磁盘路径；普通目录卡在磁盘上已不存在时跳过并提示
            let pathAvailable = node.isSearchCard || node.archivePath != nil
                || FileManager.default.fileExists(atPath: node.path)
            if !pathAvailable {
                result.errors.append(L10n.fmt("“%@”已不存在，未能恢复卡片。", cardTitle(for: node)))
                continue
            }
            restoredItems.append(item)
        }
        guard !restoredItems.isEmpty else { return result }

        workspace.panX = snapshot.panX
        workspace.panY = snapshot.panY
        workspace.zoom = snapshot.zoom
        for item in restoredItems {
            let idx = max(0, min(item.index, workspace.nodes.count))
            workspace.nodes.insert(item.node, at: idx)
            // 关闭动画尚未结束就撤销时可能残留旧视图，先回收再重建
            if let old = nodeViews[item.node.id] {
                old.removeFromSuperview()
                nodeViews.removeValue(forKey: item.node.id)
            }
            minimizedIcons[item.node.id]?.removeFromSuperview()
            minimizedIcons.removeValue(forKey: item.node.id)
        }
        syncNodeRelations()
        let currentIDs = Set(workspace.nodes.map(\.id))
        selectedNodeIDs = snapshot.selectedNodeIDs.intersection(currentIDs)
        if let focused = snapshot.focusedNodeID, currentIDs.contains(focused) {
            focusedNodeID = focused
            focusedCollectionID = nil
        } else if let focusedCollection = snapshot.focusedCollectionID {
            focusedCollectionID = focusedCollection
            focusedNodeID = nil
        }
        for item in restoredItems { makeNodeView(for: item.node) }
        relayout()
        let targetFrames = currentTargetFrames()
        let visibleRestored = restoredItems.filter { !$0.node.minimized }
        for item in visibleRestored {
            guard let view = nodeViews[item.node.id] else { continue }
            let target = view.frame
            let side = max(24, min(target.width, target.height) * 0.18)
            view.frame = NSRect(x: target.midX - side / 2, y: target.midY - side / 2,
                                width: side, height: side)
            view.alphaValue = 0
            view.isHidden = false
        }
        if let primary = visibleRestored.first?.node.id {
            startAnimation(to: targetFrames, duration: 0.36, primaryID: primary,
                           primaryEase: .spring, glideEase: .easeOutCubic)
        }
        syncSelectionVisuals()
        delegate?.canvasViewDidChange(self)
        delegate?.canvasViewStatusPathDidChange(self)
        onDirty?()

        let count = restoredItems.count
        if count == 1 {
            showToast(L10n.fmt("已恢复“%@”", cardTitle(for: restoredItems[0].node)))
        } else {
            showToast(L10n.fmt("已恢复 %@ 张卡片", String(count)))
        }
        return result
    }

    /// 重做关闭：只关闭快照中的原卡片，不再压入新的撤销记录
    private func redoClosedCards(_ snapshot: ClosedCardsSnapshot) -> UndoResult {
        let ids = Set(snapshot.items.map { $0.node.id }).intersection(Set(workspace.nodes.map(\.id)))
        guard !ids.isEmpty else { return UndoResult() }
        closeCards(rootIDs: ids, includeDescendants: false, registerUndo: false)
        return UndoResult()
    }

    /// 关闭卡片完全收起后将视口回正：按当前可见卡片的整体水平范围居中，消除一侧被裁切、另一侧留大片空白的情况；
    /// 此时关闭与让位动画均已结束，直接以平滑平移过渡到新的 pan，避免与收起动画叠加造成晃动
    private func recenterPanAfterClosing() {
        guard maximizedNodeID == nil, workspace.layoutMode != .manual,
              !workspace.nodes.isEmpty, bounds.width > 120, zoom > 0 else { return }
        let frames = workspace.nodes.map { nodeFrame(for: $0) }
            .filter { $0.maxX > 0 && $0.minX < bounds.width }
        guard let minX = frames.map(\.minX).min(), let maxX = frames.map(\.maxX).max() else { return }
        guard maxX - minX < bounds.width - 32 else { return }
        let leftGap = minX
        let rightGap = bounds.width - maxX
        guard leftGap < 24 || rightGap < 24 || abs(rightGap - leftGap) > 80 else { return }
        let dx = bounds.width / 2 - (minX + maxX) / 2
        guard abs(dx) > 1 else { return }
        if reduceMotion {
            workspace.panX += Double(dx)
            syncViewport()
            delegate?.canvasViewDidChange(self)
            onDirty?()
            return
        }
        let from = pan
        panAnimation = PanAnimation(fromX: from.x, fromY: from.y,
                                   toX: from.x + dx, toY: from.y,
                                   begin: Date().timeIntervalSinceReferenceDate,
                                   duration: 0.32, ease: .easeOutCubic)
        ensureAnimationTimer()
    }

    func focus(on id: UUID) {
        guard maximizedNodeID == nil, let node = workspace.nodes.first(where: { $0.id == id }) else { return }
        cancelPanTransition()
        setFocused(nodeID: id, collectionID: nil)
        relayout()
        let r = nodeFrame(for: node)
        // nodeFrame 已含当前平移量，先换算回逻辑坐标再求视口中心，保证重复调用不会来回漂移
        let logicalMidX = r.midX - CGFloat(workspace.panX)
        let logicalMidY = r.midY - CGFloat(workspace.panY)
        workspace.panX = Double((bounds.width - trailingOverlayInset) / 2 - logicalMidX)
        workspace.panY = Double(bounds.height / 2 - logicalMidY)
        relayout()
        onDirty?()
    }

    /// 归一化磁盘路径：去除末尾斜杠（根目录除外）
    private func normalizedFS(_ path: String) -> String {
        var result = (path as NSString).standardizingPath
        while result.count > 1 && result.hasSuffix("/") { result.removeLast() }
        return result
    }

    /// 沿当前展示路径，取得从点击目录到其末端目录的完整目录链（展示为文件时取所在目录）
    private func directoryChain(from target: String, along displayed: String) -> [String] {
        let shown = normalizedFS(displayed)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: shown, isDirectory: &isDir)
        let endFolder = exists && isDir.boolValue ? shown : (shown as NSString).deletingLastPathComponent
        let base = target == "/" ? "/" : target + "/"
        guard endFolder == target || endFolder.hasPrefix(base) else { return [target] }
        var chain: [String] = []
        var cursor = endFolder
        while true {
            chain.append(cursor)
            if cursor == target { break }
            let parent = (cursor as NSString).deletingLastPathComponent
            if parent == cursor { break }
            cursor = parent
        }
        return chain.reversed()
    }

    /// 点击状态栏路径中的文件夹：已有卡片则聚焦；尚未展示则沿当前展示路径补全其上级目录卡片后聚焦
    func focus(onPathSegment rawTarget: String, along rawDisplayed: String) {
        let target = normalizedFS(rawTarget)
        var targetIsDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target, isDirectory: &targetIsDir), targetIsDir.boolValue else { return }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        let chain = directoryChain(from: target, along: rawDisplayed)
        var previousID: UUID?
        var targetID: UUID?
        for path in chain {
            if let existing = workspace.nodes.first(where: { !$0.isSearchCard && normalizedFS($0.path) == path }) {
                previousID = existing.id
                if path == target { targetID = existing.id }
                continue
            }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
            let added = addNode(at: path, parentID: previousID, focusNew: false)
            previousID = added.id
            if path == target { targetID = added.id }
        }
        // 按磁盘层级重新串起父子关系，使补全的目录卡片与既有下级卡片连成一条分枝
        syncNodeRelations()
        guard let id = targetID, workspace.nodes.contains(where: { $0.id == id }) else { return }
        let minimized = workspace.nodes.first(where: { $0.id == id })?.minimized ?? false
        focus(on: id)
        if minimized { restoreMinimized(nodeID: id) }
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    private func ensureNodeVisible(_ id: UUID) {
        relayout()
        guard let node = workspace.nodes.first(where: { $0.id == id }) else { return }
        let r = nodeFrame(for: node)
        var dx: CGFloat = 0, dy: CGFloat = 0
        if r.minX < 24 { dx = 24 - r.minX }
        else if r.maxX > bounds.width - 24 { dx = bounds.width - 24 - r.maxX }
        if r.minY < 24 { dy = 24 - r.minY }
        else if r.maxY > bounds.height - 24 { dy = bounds.height - 24 - r.maxY }
        if dx != 0 || dy != 0 {
            workspace.panX += Double(dx)
            workspace.panY += Double(dy)
            relayout()
        }
    }

    func ensureVisible() {
        guard !workspace.nodes.isEmpty, bounds.width > 120, bounds.height > 120 else { return }
        let anyVisible = workspace.nodes.contains { node in
            let r = nodeFrame(for: node)
            return r.maxX > 24 && r.minX < bounds.width - 24 && r.maxY > 24 && r.minY < bounds.height - 24
        }
        if !anyVisible { fitAll() }
    }

    func fitAll() {
        guard maximizedNodeID == nil, !workspace.nodes.isEmpty else { return }
        cancelPanTransition()
        relayout()
        func logicalBounds() -> (CGFloat, CGFloat, CGFloat, CGFloat) {
            var minX = CGFloat.greatestFiniteMagnitude, minY = CGFloat.greatestFiniteMagnitude
            var maxX = -CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
            for node in workspace.nodes {
                let r = nodeFrame(for: node)
                let lx = (r.minX - pan.x) / zoom
                let ly = (r.minY - pan.y) / zoom
                minX = min(minX, lx); minY = min(minY, ly)
                maxX = max(maxX, lx + r.width / zoom); maxY = max(maxY, ly + r.height / zoom)
            }
            return (minX, minY, maxX, maxY)
        }
        var (minX, minY, maxX, maxY) = logicalBounds()
        let w = max(1, maxX - minX + 80)
        let h = max(1, maxY - minY + 80)
        let z = min(1.0, min((bounds.width - 48) / w, (bounds.height - 48) / h))
        workspace.zoom = Double(max(0.24, min(1.6, z)))
        // 缩放改变了一屏对应的逻辑高度，重新适配卡片高度后再居中
        if autoFitCardHeights() { relayout() }
        (minX, minY, maxX, maxY) = logicalBounds()
        workspace.panX = Double((bounds.width - (maxX - minX) * zoom) / 2 - minX * zoom)
        workspace.panY = Double((bounds.height - (maxY - minY) * zoom) / 2 - minY * zoom)
        syncViewport()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func setZoom(_ newZoom: Double, around point: NSPoint? = nil) {
        guard maximizedNodeID == nil else { return }
        cancelPanTransition()
        let clamped = max(0.22, min(1.8, newZoom))
        let anchor = point ?? NSPoint(x: bounds.width / 2, y: bounds.height / 2)
        let logical = logicalPoint(for: anchor)
        workspace.zoom = clamped
        workspace.panX = Double(anchor.x - logical.x * zoom)
        workspace.panY = Double(anchor.y - logical.y * zoom)
        syncViewport()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func bringSearchPanelToFront() {
        guard let panel = searchResultsOverlay else { return }
        addSubview(panel)
    }

    /// 在画布中定位到文件所在目录卡片并选中该文件行；父目录未打开时补开卡片并接入已有祖先分支
    func reveal(url: URL) {
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        let parentPath = url.deletingLastPathComponent().path
        let hit: CanvasNode
        if let exact = workspace.nodes.first(where: { $0.path == parentPath && !$0.isSearchCard }) {
            hit = exact
        } else {
            // 只在真正包含父目录的已打开卡片中取最深一层作为父节点，避免落到祖先卡而选不中文件行
            let ancestors = workspace.nodes.filter { node in
                guard !node.isSearchCard else { return false }
                let base = node.path.hasSuffix("/") ? node.path : node.path + "/"
                return parentPath.hasPrefix(base) && parentPath != node.path
            }
            let parentID = ancestors.max(by: { $0.path.count < $1.path.count })?.id
            hit = addNode(at: parentPath, parentID: parentID)
        }
        if workspace.nodes.first(where: { $0.id == hit.id })?.minimized == true {
            restoreMinimized(nodeID: hit.id)
        }
        focus(on: hit.id)
        let nodeView = nodeViews[hit.id]
        if nodeView?.nodeURL.path != hit.path { nodeView?.updateNodeURL(hit.url) }
        _ = nodeView?.fileList.selectAndScroll(to: url)
    }

    // MARK: - 多卡框选与一键整理

    private func syncSelectionVisuals() {
        for (id, view) in nodeViews { view.isCanvasSelected = selectedNodeIDs.contains(id) }
    }

    func toggleSelectionMode() {
        selectionMode.toggle()
        needsDisplay = true
    }

    func selectAllCards() {
        selectedNodeIDs = Set(workspace.nodes.filter { !(nodeViews[$0.id]?.isHidden ?? true) }.map { $0.id })
        syncSelectionVisuals()
        needsDisplay = true
    }

    func clearCardSelection() {
        guard !selectedNodeIDs.isEmpty else { return }
        selectedNodeIDs.removeAll()
        syncSelectionVisuals()
        needsDisplay = true
    }

    private func updateSelection(at p: NSPoint, additive: Bool) {
        guard let start = selectionStart else { return }
        let rect = NSRect(x: min(start.x, p.x), y: min(start.y, p.y),
                          width: abs(p.x - start.x), height: abs(p.y - start.y))
        var hits = Set<UUID>()
        for node in workspace.nodes {
            guard let view = nodeViews[node.id], !view.isHidden else { continue }
            if rect.intersects(nodeFrame(for: node)) { hits.insert(node.id) }
        }
        selectedNodeIDs = additive ? selectedNodeIDs.union(hits) : hits
        syncSelectionVisuals()
        needsDisplay = true
    }

    func minimizeSelectedCards() {
        let ids = selectedNodeIDs
        guard !ids.isEmpty else { return }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        var targets: [UUID] = []
        var targetSet: Set<UUID> = []
        for id in ids {
            for target in minimizeTargetIDs(for: id) where targetSet.insert(target).inserted {
                targets.append(target)
            }
        }
        var froms: [UUID: NSRect] = [:]
        for id in targets {
            if let view = nodeViews[id], !view.isHidden { froms[id] = view.frame }
        }
        for i in workspace.nodes.indices where targetSet.contains(workspace.nodes[i].id) {
            workspace.nodes[i].minimized = true
        }
        clearCardSelection()
        relayout()
        for id in targets {
            if let from = froms[id] { animateMinimize(nodeID: id, from: from) }
        }
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func closeSelectedCards() {
        let ids = selectedNodeIDs
        guard !ids.isEmpty else { return }
        // 整批合并为一条撤销记录，选中状态在关闭前由快照保留
        closeCards(rootIDs: ids, includeDescendants: true, registerUndo: true)
    }

    func applyBranchColorToSelected(_ colorIndex: Int) {
        let ids = selectedNodeIDs
        guard !ids.isEmpty else { return }
        let color = Palette.color(colorIndex)
        for i in workspace.nodes.indices where ids.contains(workspace.nodes[i].id) {
            workspace.nodes[i].colorIndex = colorIndex
            nodeViews[workspace.nodes[i].id]?.updateBranchColor(color)
        }
        relayout()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    @objc private func applyBranchColorFromMenu(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int else { return }
        applyBranchColorToSelected(index)
    }

    /// 一键整理：按当前排布风格重算父子与兄弟卡片位置，消除重叠并对齐子卡（保留手动模式）
    func tidyCards() {
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        let savedMode = workspace.layoutMode
        workspace.layoutMode = (savedMode == .manual) ? .treeRight : savedMode
        recomputePositions()
        workspace.layoutMode = savedMode
        for i in workspace.nodes.indices {
            let p = logicalPosition(of: workspace.nodes[i])
            workspace.nodes[i].x = Double(p.x)
            workspace.nodes[i].y = Double(p.y)
        }
        clearCardSelection()
        relayout()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func nodeViewDidRequestCardMenu(_ view: NodeView) {
        if !selectedNodeIDs.contains(view.nodeID) {
            selectedNodeIDs = [view.nodeID]
            syncSelectionVisuals()
            needsDisplay = true
        }
        let count = selectedNodeIDs.count
        let menu = NSMenu()
        let minimize = NSMenuItem(title: count > 1 ? L10n.fmt("最小化所选 %@ 张卡片", String(count)) : "最小化此卡片".localized,
                                  action: #selector(minimizeSelectedFromMenu), keyEquivalent: "")
        minimize.target = self
        menu.addItem(minimize)
        let close = NSMenuItem(title: count > 1 ? L10n.fmt("关闭所选 %@ 张卡片", String(count)) : "关闭此卡片".localized,
                               action: #selector(closeSelectedFromMenu), keyEquivalent: "")
        close.target = self
        menu.addItem(close)

        let colorMenu = NSMenu(title: "分支颜色".localized)
        for (idx, pair) in Palette.colors.enumerated() {
            let item = NSMenuItem(title: pair.0.localized, action: #selector(applyBranchColorFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = idx
            colorMenu.addItem(item)
        }
        let colorItem = NSMenuItem()
        colorItem.title = count > 1 ? "设置所选分支颜色".localized : "设置分支颜色".localized
        colorItem.submenu = colorMenu
        menu.addItem(colorItem)
        if count == 1 {
            let noteItem = NSMenuItem(title: "编辑卡片便签…".localized, action: #selector(editNoteFromMenu), keyEquivalent: "")
            noteItem.target = self
            menu.addItem(noteItem)
            if let first = selectedNodeIDs.first, let targetView = nodeViews[first], !targetView.isSearchCard {
                let finderItem = NSMenuItem(title: "在 Finder 中显示此文件夹".localized,
                                            action: #selector(revealCardInFinder), keyEquivalent: "")
                finderItem.target = self
                menu.addItem(finderItem)
            }
        }
        menu.addItem(NSMenuItem.separator())
        let tidy = NSMenuItem(title: "一键整理画布".localized, action: #selector(tidyFromMenu), keyEquivalent: "")
        tidy.target = self
        menu.addItem(tidy)
        let selectAll = NSMenuItem(title: "全选卡片".localized, action: #selector(selectAllFromMenu), keyEquivalent: "a")
        selectAll.keyEquivalentModifierMask = .command
        selectAll.target = self
        menu.addItem(selectAll)
        guard let event = NSApp.currentEvent else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func minimizeSelectedFromMenu() { minimizeSelectedCards() }
    @objc private func closeSelectedFromMenu() { closeSelectedCards() }
    @objc private func tidyFromMenu() { tidyCards() }
    @objc private func selectAllFromMenu() { selectAllCards() }
    @objc private func editNoteFromMenu() {
        guard let id = selectedNodeIDs.first, let view = nodeViews[id] else { return }
        nodeViewDidRequestEditNote(view)
    }
    @objc private func revealCardInFinder() {
        guard let id = selectedNodeIDs.first, let view = nodeViews[id] else { return }
        NSWorkspace.shared.activateFileViewerSelecting([view.nodeURL])
    }

    // MARK: - 鼠标与滚轮

    override func mouseDown(with event: NSEvent) {
        if maximizedNodeID != nil { return }
        let p = canvasPoint(from: event)
        if miniMapRect().contains(p) {
            miniMapDragging = true
            jumpFromMiniMap(p)
            return
        }
        if let capsule = levelCapsules.first(where: { $0.rect.contains(p) }) {
            expandIntermediateLevels(parentID: capsule.parentID, childID: capsule.childID, paths: capsule.paths)
            return
        }
        // 画布为 flipped 坐标系，NSView.hitTest 使用左下原点，容易命中镜像位置；
        // 直接按 flipped 坐标判断卡片与浮层，确保空白处按下必定启动平移
        let onCard = workspace.nodes.contains { node in
            guard let v = nodeViews[node.id], !v.isHidden else { return false }
            return nodeFrame(for: node).contains(p)
        } || minimizedIcons.values.contains { $0.frame.contains(p) }
        let onOverlay = (!(searchResultsOverlay?.isHidden ?? true) && (searchResultsOverlay?.frame.contains(p) ?? false))
            || (!(shortcutOverlayView?.isHidden ?? true) && (shortcutOverlayView?.frame.contains(p) ?? false))
            || (!stagingCard.isHidden && stagingCard.frame.contains(p))
            || collectionCards.values.contains { !$0.isHidden && screenFrame(fromLogical: $0.frame).contains(p) }
            || minimizedCollectionIcons.values.contains { $0.frame.contains(p) }
            || (!trashCapsule.isHidden && trashCapsule.frame.contains(p))
            || (!toastView.isHidden && toastView.frame.contains(p))
            || levelCapsules.contains { $0.rect.contains(p) }
        if !onCard && !onOverlay {
            if selectionMode || event.modifierFlags.contains(.shift) {
                selectionStart = p
                selectionCurrent = p
                if !event.modifierFlags.contains(.command) { clearCardSelection() }
                needsDisplay = true
            } else {
                clearCardSelection()
                cancelPanTransition()
                panStart = p
            }
        } else if !onOverlay && !selectionMode {
            let hit = workspace.nodes.first { node in
                guard let v = nodeViews[node.id], !v.isHidden else { return false }
                return nodeFrame(for: node).contains(p)
            }
            if let hit = hit, !selectedNodeIDs.contains(hit.id) { clearCardSelection() }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if maximizedNodeID != nil { return }
        let p = canvasPoint(from: event)
        if miniMapDragging { jumpFromMiniMap(p); return }
        if selectionStart != nil {
            selectionCurrent = p
            updateSelection(at: p, additive: event.modifierFlags.contains(.command))
            return
        }
        guard let start = panStart else { return }
        workspace.panX += Double(p.x - start.x)
        workspace.panY += Double(p.y - start.y)
        panStart = p
        syncViewport()
    }

    override func mouseUp(with event: NSEvent) {
        let hadSelection = selectionStart != nil
        if panStart != nil || miniMapDragging || hadSelection { onDirty?() }
        panStart = nil
        miniMapDragging = false
        selectionStart = nil
        selectionCurrent = nil
        if hadSelection { needsDisplay = true }
    }

    override func scrollWheel(with event: NSEvent) {
        if maximizedNodeID != nil { return }
        cancelPanTransition()
        if event.modifierFlags.contains(.control) || event.modifierFlags.contains(.command) {
            let factor = exp(-event.deltaY * 0.008)
            setZoom(workspace.zoom * factor, around: canvasPoint(from: event))
        } else {
            // 画布 y 向下：滚轮向上（deltaY > 0）应让内容下移以露出上方区域
            workspace.panX -= Double(event.deltaX)
            workspace.panY += Double(event.deltaY)
            syncViewport()
            onDirty?()
        }
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        canvasBackgroundColor.setFill()
        bounds.fill()
        drawPattern()
        if let start = selectionStart, let cur = selectionCurrent {
            let r = NSRect(x: min(start.x, cur.x), y: min(start.y, cur.y),
                           width: abs(cur.x - start.x), height: abs(cur.y - start.y))
            NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
            r.fill()
            NSColor.controlAccentColor.withAlphaComponent(0.85).setStroke()
            let path = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
            path.lineWidth = 1.2
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.stroke()
        }
        drawMiniMap()
    }

    private func drawPattern() {
        let spacing = CGFloat(max(14, Int((26 * zoom).rounded())))
        let half = spacing / 2
        let offsetX = pan.x.truncatingRemainder(dividingBy: spacing)
        let offsetY = pan.y.truncatingRemainder(dividingBy: spacing)
        let dot = canvasDotColor
        let rgb = dot.usingColorSpace(.deviceRGB) ?? dot
        let colorKey = String(format: "%.2f,%.2f,%.2f,%.2f",
                              rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent)
        let key = "\(workspace.pattern)|\(Int(spacing))|\(colorKey)" as NSString
        let patternColor: NSColor
        if let cached = patternCache.object(forKey: key) {
            patternColor = cached
        } else {
            let tile = NSImage(size: NSSize(width: spacing, height: spacing))
            tile.lockFocus()
            dot.setFill()
            dot.setStroke()
            switch workspace.pattern {
            case .dots:
                NSBezierPath(ovalIn: NSRect(x: half - 1, y: half - 1, width: 2, height: 2)).fill()
            case .grid:
                NSBezierPath(lineFrom: NSPoint(x: half, y: 0), to: NSPoint(x: half, y: spacing)).stroke()
                NSBezierPath(lineFrom: NSPoint(x: 0, y: half), to: NSPoint(x: spacing, y: half)).stroke()
            case .crosses:
                NSBezierPath(lineFrom: NSPoint(x: half - 2.5, y: half),
                             to: NSPoint(x: half + 2.5, y: half)).stroke()
                NSBezierPath(lineFrom: NSPoint(x: half, y: half - 2.5),
                             to: NSPoint(x: half, y: half + 2.5)).stroke()
            }
            tile.unlockFocus()
            patternColor = NSColor(patternImage: tile)
            patternCache.setObject(patternColor, forKey: key)
        }
        patternColor.setFill()
        NSGraphicsContext.current?.patternPhase = NSPoint(
            x: offsetX - half,
            y: (bounds.height - offsetY).truncatingRemainder(dividingBy: spacing) - half)
        bounds.fill()
    }

    /// 只标记轻量导线层重绘，不牵动画布点阵、小地图与卡片布局
    private func updateConnections() {
        if connectionOverlay.frame != bounds { connectionOverlay.frame = bounds }
        connectionOverlay.needsDisplay = true
    }

    private func drawConnections() {
        levelCapsules = []
        for node in workspace.nodes {
            guard let pid = node.parentID,
                  let parent = workspace.nodes.first(where: { $0.id == pid }),
                  connectionEndpointVisible(for: parent),
                  connectionEndpointVisible(for: node) else { continue }
            let parentFrame = visualFrame(for: parent)
            let childFrame = visualFrame(for: node)
            let p1 = parentFrame.origin
            let p2 = childFrame.origin
            let ps = parentFrame.size
            let cs = childFrame.size
            let start: NSPoint, end: NSPoint, c1: NSPoint, c2: NSPoint
            switch workspace.layoutMode {
            case .treeDown:
                start = NSPoint(x: p1.x + ps.width / 2, y: p1.y + ps.height)
                end = NSPoint(x: p2.x + cs.width / 2, y: p2.y)
                let dy = end.y - start.y
                c1 = NSPoint(x: start.x, y: start.y + dy * 0.55)
                c2 = NSPoint(x: end.x, y: end.y - dy * 0.55)
            case .radial:
                start = NSPoint(x: p1.x + ps.width / 2, y: p1.y + ps.height / 2)
                end = NSPoint(x: p2.x + cs.width / 2, y: p2.y + cs.height / 2)
                let mx = (start.x + end.x) / 2
                c1 = NSPoint(x: mx, y: start.y)
                c2 = NSPoint(x: mx, y: end.y)
            default:
                if !parent.minimized,
                   let parentView = nodeViews[pid], !parentView.isHidden,
                   let rowY = parentView.fileList.rowCenterY(for: node.path) {
                    // rowCenterY 为卡片逻辑坐标，需按当前画布缩放换算到屏幕坐标
                    let scale = ps.height / max(1, parentView.bounds.height)
                    let tableTop = p1.y + (36 + 32) * scale
                    let tableBottom = p1.y + ps.height - 8 * scale
                    let y = min(tableBottom, max(tableTop, p1.y + (36 + rowY) * scale))
                    start = NSPoint(x: p1.x + ps.width, y: y)
                } else {
                    start = NSPoint(x: p1.x + ps.width, y: p1.y + ps.height / 2)
                }
                end = NSPoint(x: p2.x, y: p2.y + cs.height / 2)
                // 控制点沿起止方向水平伸展，避免间距收窄或反向时曲线回折
                let span = end.x - start.x
                let handle = max(24, min(abs(span) * 0.5, 96))
                let sign: CGFloat = span >= 0 ? 1 : -1
                c1 = NSPoint(x: start.x + handle * sign, y: start.y)
                c2 = NSPoint(x: end.x - handle * sign, y: end.y)
            }
            let missing = missingIntermediatePaths(parent: parent, child: node)
            if !missing.isEmpty {
                let mid = cubicBezierMidpoint(start, c1, c2, end)
                let label = L10n.fmt("展开 %d 层", missing.count)
                let font = AppFonts.font(max(10, min(12, 11 * zoom)))
                let textSize = (label as NSString).size(withAttributes: [.font: font])
                let cw = max(62, textSize.width + 18)
                let ch = max(22, 24 * zoom)
                let rect = NSRect(x: mid.x - cw / 2, y: mid.y - ch / 2, width: cw, height: ch)
                levelCapsules.append((rect, pid, node.id, missing))
            }
            let path = NSBezierPath()
            path.move(to: start)
            path.curve(to: end, controlPoint1: c1, controlPoint2: c2)
            path.lineCapStyle = .round
            let color = nodeViews[node.id]?.branchColor
                ?? minimizedIcons[node.id]?.accent
                ?? branchColor(for: node)
            color.withAlphaComponent(colors.connectionAlpha).setStroke()
            let baseWidth: CGFloat = workspace.appearance == .crisp ? 2.0 : 2.4
            path.lineWidth = max(workspace.appearance == .crisp ? 1.5 : 1.8,
                                 min(3.2, baseWidth * zoom))
            path.stroke()
        }
        // 省略层级胶囊绘制在全部导线之上，避免被相邻分支覆盖
        for cap in levelCapsules {
            let label = L10n.fmt("展开 %d 层", cap.paths.count)
            let font = AppFonts.font(max(10, min(12, 11 * zoom)))
            let textSize = (label as NSString).size(withAttributes: [.font: font])
            let r = cap.rect
            let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
            colors.card.withAlphaComponent(0.96).setFill()
            pill.fill()
            capsuleBorderColor(for: colors, strong: false).setStroke()
            pill.lineWidth = 1
            pill.stroke()
            (label as NSString).draw(
                in: NSRect(x: r.minX, y: r.minY + (r.height - textSize.height) / 2,
                           width: r.width, height: textSize.height),
                withAttributes: [.font: font, .foregroundColor: colors.primary])
        }
        drawCollectionSourceRelation()
    }

    /// 仅在用户主动点击「显示来源关系」后，才为当前选中的选集条目画一条细浅虚线
    private func drawCollectionSourceRelation() {
        guard showSourceRelation, let rel = selectedCollectionItem,
              let card = collectionCards[rel.collectionID], !card.isHidden,
              let node = sourceNode(for: rel.item) else { return }
        let from = screenFrame(fromLogical: card.frame)
        let to: NSRect
        if let nv = nodeViews[node.id], !nv.isHidden { to = nodeFrame(for: node) }
        else if let icon = minimizedIcons[node.id] { to = icon.frame }
        else { return }
        // 从选集卡左侧绕向来源卡右侧，控制点外扩，避免路径压在卡片下方被遮住
        let start = NSPoint(x: from.minX, y: from.minY + 26)
        let end = NSPoint(x: to.maxX, y: to.maxY - 26)
        let dx = abs(end.x - start.x)
        let dy = abs(end.y - start.y)
        let outward = max(42, min(dx * 0.5 + 28, 120))
        let path = NSBezierPath()
        path.move(to: start)
        path.curve(to: end,
                   controlPoint1: NSPoint(x: start.x - outward, y: start.y + dy * 0.28),
                   controlPoint2: NSPoint(x: end.x + outward, y: end.y - dy * 0.28))
        path.setLineDash([5, 4], count: 2, phase: 0)
        path.lineCapStyle = .round
        Palette.color(0).withAlphaComponent(0.75).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }

    /// 来源文件对应的已打开卡片：优先精确匹配来源目录，其次取最深已打开祖先
    private func sourceNode(for item: CollectionItem) -> CanvasNode? {
        let dir = item.sourceDirectory
        let opened = workspace.nodes.filter { !$0.isSearchCard }
        if let exact = opened.first(where: { $0.path == dir }) { return exact }
        return opened.filter { node in
            let base = node.path.hasSuffix("/") ? node.path : node.path + "/"
            return dir.hasPrefix(base) && dir != node.path
        }.max(by: { $0.path.count < $1.path.count })
    }

    /// 祖先卡与子卡路径之间缺失的目录层级（不含子卡自身目录）
    private func missingIntermediatePaths(parent: CanvasNode, child: CanvasNode) -> [String] {
        let parentPath = parent.path.hasSuffix("/") ? parent.path : parent.path + "/"
        guard child.path.hasPrefix(parentPath), child.path != parent.path else { return [] }
        let rest = String(child.path.dropFirst(parentPath.count))
        let components = rest.split(separator: "/").map(String.init)
        guard components.count > 1 else { return [] }
        var result: [String] = []
        var acc = parent.path.hasSuffix("/") ? String(parent.path.dropLast()) : parent.path
        for comp in components.dropLast() {
            acc += "/" + comp
            result.append(acc)
        }
        return result
    }

    private func cubicBezierMidpoint(_ p0: NSPoint, _ c1: NSPoint, _ c2: NSPoint, _ p3: NSPoint) -> NSPoint {
        let a = (p0.x + 3 * c1.x + 3 * c2.x + p3.x) / 8
        let b = (p0.y + 3 * c1.y + 3 * c2.y + p3.y) / 8
        return NSPoint(x: a, y: b)
    }

    /// 点击导线胶囊：按路径顺序补开中间所有层级卡片，并重新串起父子连线
    private func expandIntermediateLevels(parentID: UUID, childID: UUID, paths: [String]) {
        guard !paths.isEmpty else { return }
        var previousID = parentID
        for path in paths {
            let targetID: UUID
            if let existing = workspace.nodes.first(where: { $0.path == path && !$0.isSearchCard }) {
                targetID = existing.id
                if let idx = workspace.nodes.firstIndex(where: { $0.id == targetID }),
                   workspace.nodes[idx].parentID != previousID {
                    workspace.nodes[idx].parentID = previousID
                }
            } else {
                targetID = addNode(at: path, parentID: previousID, focusNew: false).id
            }
            previousID = targetID
        }
        if let idx = workspace.nodes.firstIndex(where: { $0.id == childID }),
           workspace.nodes[idx].parentID != previousID {
            workspace.nodes[idx].parentID = previousID
        }
        relayout()
        updateConnections()
        onDirty?()
        ensureNodeFullyVisible(childID)
    }

    private func miniMapRect() -> NSRect {
        NSRect(x: bounds.width - miniMapSize.width - 16, y: bounds.height - miniMapSize.height - 16,
               width: miniMapSize.width, height: miniMapSize.height)
    }

    private func miniMapMetrics() -> (minX: CGFloat, minY: CGFloat, scale: CGFloat, ox: CGFloat, oy: CGFloat)? {
        guard !workspace.nodes.isEmpty else { return nil }
        var minX = CGFloat.greatestFiniteMagnitude, minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for node in workspace.nodes {
            let r = nodeFrame(for: node)
            let lx = (r.minX - pan.x) / zoom, ly = (r.minY - pan.y) / zoom
            minX = min(minX, lx); minY = min(minY, ly)
            maxX = max(maxX, lx + r.width / zoom); maxY = max(maxY, ly + r.height / zoom)
        }
        let rect = miniMapRect()
        let scale = min((rect.width - 12) / max(1, maxX - minX + 160),
                        (rect.height - 12) / max(1, maxY - minY + 160))
        return (minX, minY, scale, rect.minX + 6 - minX * scale, rect.minY + 6 - minY * scale)
    }

    private func drawMiniMap() {
        let rect = miniMapRect()
        colors.card.withAlphaComponent(0.86).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        colors.separator.setStroke()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).stroke()
        guard let m = miniMapMetrics() else { return }
        for node in workspace.nodes {
            // 按逻辑布局绘制，最大化期间的临时大卡片帧不参与小地图计算
            let frame = nodeFrame(for: node)
            let lf = NSRect(x: (frame.minX - pan.x) / zoom, y: (frame.minY - pan.y) / zoom,
                            width: frame.width / zoom, height: frame.height / zoom)
            let r = NSRect(x: m.ox + lf.origin.x * m.scale, y: m.oy + lf.origin.y * m.scale,
                           width: max(4, lf.width * m.scale),
                           height: max(3, lf.height * m.scale))
            Palette.color(node.colorIndex).withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: r, xRadius: 1.5, yRadius: 1.5).fill()
        }
        let viewport = NSRect(
            x: m.ox + (-pan.x / zoom) * m.scale,
            y: m.oy + (-pan.y / zoom) * m.scale,
            width: bounds.width / zoom * m.scale,
            height: bounds.height / zoom * m.scale
        )
        NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7).addClip()
        colors.primary.withAlphaComponent(0.8).setStroke()
        NSBezierPath(rect: viewport).stroke()
    }

    private func jumpFromMiniMap(_ p: NSPoint) {
        guard let m = miniMapMetrics() else { return }
        cancelPanTransition()
        let logicalX = (p.x - m.ox) / m.scale
        let logicalY = (p.y - m.oy) / m.scale
        workspace.panX = Double(bounds.width / 2 - logicalX * zoom)
        workspace.panY = Double(bounds.height / 2 - logicalY * zoom)
        syncViewport()
        onDirty?()
    }

    // MARK: - NodeViewDelegate

    func nodeView(_ view: NodeView, didMoveBy delta: NSPoint) {
        if workspace.layoutMode != .manual {
            recomputePositions()
            for idx in workspace.nodes.indices {
                let pos = logicalPosition(of: workspace.nodes[idx])
                workspace.nodes[idx].x = Double(pos.x)
                workspace.nodes[idx].y = Double(pos.y)
            }
            workspace.layoutMode = .manual
        }
        guard workspace.nodes.contains(where: { $0.id == view.nodeID }) else { return }
        let ids = selectedNodeIDs.contains(view.nodeID) ? selectedNodeIDs : [view.nodeID]
        for idx in workspace.nodes.indices where ids.contains(workspace.nodes[idx].id) {
            workspace.nodes[idx].x += Double(delta.x / zoom)
            workspace.nodes[idx].y += Double(-delta.y / zoom)
        }
        relayout()
    }

    func nodeViewDidEndDrag(_ view: NodeView) {
        onDirty?()
    }

    func nodeView(_ view: NodeView, didResizeTo size: NSSize) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == view.nodeID }) else { return }
        // 缩放时固定当前排布，避免树状重排导致卡片跳动
        if workspace.layoutMode != .manual {
            recomputePositions()
            for i in workspace.nodes.indices {
                let pos = logicalPosition(of: workspace.nodes[i])
                workspace.nodes[i].x = Double(pos.x)
                workspace.nodes[i].y = Double(pos.y)
            }
            workspace.layoutMode = .manual
        }
        workspace.nodes[idx].width = Double(size.width)
        workspace.nodes[idx].height = Double(size.height)
        workspace.nodes[idx].autoHeight = false
        relayout()
    }

    func nodeViewDidEndResize(_ view: NodeView) {
        onDirty?()
    }

    func nodeViewDidClose(_ view: NodeView) { removeNode(view.nodeID) }

    func nodeView(_ view: NodeView, didOpenFolder url: URL) {
        // 独立窗口中的目录卡片：双击子文件夹在窗口内直接进入（类 Finder 导航），不在画布开新卡
        if standaloneMaximized, view.nodeID == maximizedNodeID, !view.isSearchCard {
            // 导航历史：截断前进分支后入栈，供快捷按钮栏后退/前进
            if standaloneNavIndex < standaloneNavURLs.count - 1 {
                standaloneNavURLs.removeSubrange((standaloneNavIndex + 1)...)
            }
            standaloneNavURLs.append(url)
            standaloneNavIndex = standaloneNavURLs.count - 1
            view.updateNodeURL(url)
            standaloneWindowController?.navigate(to: url)
            syncStandaloneChrome()
            return
        }
        // 从搜索结果卡片打开的文件夹独立成卡，不建立父子连线
        addNode(at: url.path, parentID: view.isSearchCard ? nil : view.nodeID)
    }

    func nodeView(_ view: NodeView, didRequestRevealInCanvas url: URL) {
        reveal(url: url)
    }

    func nodeView(_ view: NodeView, didOpenArchive url: URL) {
        let result = ArchiveBrowser.cachedRoot(for: url)
        guard let root = result.url else {
            let alert = NSAlert()
            alert.messageText = "无法展开压缩包".localized
            alert.informativeText = result.error ?? "无法展开压缩包".localized
            alert.addButton(withTitle: "确定".localized)
            if let win = self.window {
                alert.beginSheetModal(for: win, completionHandler: nil)
            } else {
                alert.runModal()
            }
            return
        }
        addNode(at: root.path, parentID: view.isSearchCard ? nil : view.nodeID, archivePath: url.path)
    }

    func nodeViewDidTogglePin(_ view: NodeView) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == view.nodeID }) else { return }
        workspace.nodes[idx].pinned.toggle()
        view.isPinned = workspace.nodes[idx].pinned
        view.header.needsDisplay = true
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func nodeViewDidRequestEditNote(_ view: NodeView) {
        CardNoteEditor.shared.show(from: view.noteAnchorView, text: view.noteText, colorHex: view.noteColorHex) { [weak view] text, colorHex in
            view?.updateNote(text: text, colorHex: colorHex)
        }
    }

    func nodeView(_ view: NodeView, didStageURLs urls: [URL]) {
        addStagingItems(urls)
    }

    func nodeViewAvailableCollections(_ view: NodeView) -> [(id: UUID, name: String)] {
        availableCollections()
    }

    func nodeView(_ view: NodeView, didRequestAddToCollection urls: [URL], collectionID: UUID?) {
        addURLsToCollection(urls, collectionID: collectionID)
    }

    func nodeView(_ view: NodeView, didDropFiles urls: [URL], into dest: URL,
                  from sourceNodeID: UUID?, stagedIDs: [UUID], copy: Bool) {
        guard !view.isArchiveCard, !view.isSearchCard else { return }
        let risk = DropSafety.risk(for: dest)
        let riskNote = DropSafety.confirmNote(for: risk)
        let destName = dest.path == "/" ? "Macintosh HD"
            : (dest.lastPathComponent.isEmpty ? dest.path : dest.lastPathComponent)

        if !stagedIDs.isEmpty {
            let place = { [weak self] in self?.placeStaging(ids: stagedIDs, into: dest) }
            guard risk.isWarning else { place(); return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.fmt("确定将 %@ 个待放置项移动到“%@”吗？",
                                         String(stagedIDs.count), destName)
            alert.informativeText = ["移动后原位置不再保留这些项目。".localized, riskNote]
                .compactMap { $0 }.joined(separator: "\n\n")
            alert.addButton(withTitle: "取消".localized)
            alert.addButton(withTitle: "移动".localized)
            // 延迟到下一次事件循环弹出，避免与拖拽会话冲突
            DispatchQueue.main.async {
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                place()
            }
            return
        }

        let perform: ([URL]) -> Void = { [weak self] items in
            guard let self = self else { return }
            // 目录被移动时同步改写已打开卡片及其子卡片的路径，避免卡片指向失效位置
            var relocations: [(from: String, to: String)] = []
            if !copy {
                for url in items {
                    var isDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                          isDir.boolValue else { continue }
                    let target = Store.shared.uniqueDestination(for: url, in: dest)
                    relocations.append((url.path, target.path))
                }
            }
            let failures = copy
                ? Store.shared.copy(urls: items, into: dest)
                : Store.shared.move(urls: items, into: dest)
            if !failures.isEmpty {
                let failedPaths = Set(failures.map { $0.0.path })
                relocations.removeAll { failedPaths.contains($0.from) }
            }
            if !relocations.isEmpty {
                self.migrateCardNotes(relocations)
                for i in self.workspace.nodes.indices {
                    var path = self.workspace.nodes[i].path
                    for (from, to) in relocations where path == from || path.hasPrefix(from + "/") {
                        path = to + path.dropFirst(from.count)
                        break
                    }
                    guard path != self.workspace.nodes[i].path else { continue }
                    self.workspace.nodes[i].path = path
                    self.nodeViews[self.workspace.nodes[i].id]?.updateNodeURL(URL(fileURLWithPath: path))
                }
            }
            self.syncFileMarksToViews()
            self.syncNodeRelations()
            self.refreshAll()
            self.relayout()
            if !failures.isEmpty {
                let alert = NSAlert()
                alert.messageText = "部分文件操作失败".localized
                let verb = L10n.isChinese ? (copy ? "复制" : "移动") : (copy ? "copied" : "moved")
                alert.informativeText = L10n.fmt("%@ 个项目未能%@到“%@”。", String(failures.count), verb, String(dest.lastPathComponent))
                alert.runModal()
            }
            self.delegate?.canvasViewDidChange(self)
            self.onDirty?()
        }

        if copy {
            guard let riskNote else { perform(urls); return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.fmt("确定将 %@ 个项目复制到“%@”吗？",
                                         String(urls.count), destName)
            alert.informativeText = riskNote
            alert.addButton(withTitle: "取消".localized)
            alert.addButton(withTitle: "复制".localized)
            DispatchQueue.main.async {
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                perform(urls)
            }
            return
        }

        let moving = urls.filter { url in
            guard url.deletingLastPathComponent().path != dest.path else { return false }
            let prefix = url.path.hasSuffix("/") ? url.path : url.path + "/"
            return !(dest.path == url.path || dest.path.hasPrefix(prefix))
        }
        guard !moving.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = moving.count == 1
            ? L10n.fmt("确定将“%@”移动到“%@”吗？", String(moving[0].lastPathComponent), destName)
            : L10n.fmt("确定将 %@ 个项目移动到“%@”吗？", String(moving.count), destName)
        alert.informativeText = ["移动后原位置不再保留这些项目。".localized, riskNote]
            .compactMap { $0 }.joined(separator: "\n\n")
        alert.addButton(withTitle: "取消".localized)
        alert.addButton(withTitle: "移动".localized)
        // 延迟到下一次事件循环弹出，避免与拖拽会话冲突
        DispatchQueue.main.async {
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            perform(moving)
        }
    }

    func nodeView(_ view: NodeView, didSetFileMarks urls: [URL], mark: String?) {
        guard !urls.isEmpty else { return }
        for url in urls {
            if let mark {
                workspace.fileMarks[url.path] = mark
            } else {
                workspace.fileMarks.removeValue(forKey: url.path)
            }
        }
        syncFileMarksToViews()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func nodeView(_ view: NodeView, didToggleThumbnailMode enabled: Bool) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == view.nodeID }) else { return }
        workspace.nodes[idx].thumbnailMode = enabled
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func nodeViewDidChange(_ view: NodeView) {
        if minimizedIcons[view.nodeID] != nil { syncMinimizedIcons() }
        let relationsChanged = syncNodeRelations()
        let heightsChanged = autoFitCardHeights()
        if relationsChanged || heightsChanged {
            relayout()
        } else {
            syncOpenBranchColors()
            updateConnections()
            needsDisplay = true
        }
        delegate?.canvasViewDidChange(self)
    }

    func nodeViewDidScroll(_ view: NodeView) {
        updateConnections()
        needsDisplay = true
    }

    func nodeView(_ view: NodeView, didSelect urls: [URL]) {
        setFocused(nodeID: view.nodeID, collectionID: nil, notify: false)
        delegate?.canvasViewDidSelect(urls)
        delegate?.canvasViewStatusPathDidChange(self)
    }

    func nodeView(_ view: NodeView, didRequestSort field: SortField) {
        if workspace.sortField == field {
            workspace.sortAscending.toggle()
        } else {
            workspace.sortField = field
            workspace.sortAscending = (field == .name)
        }
        applySort()
        relayout()
        onDirty?()
    }

    func nodeView(_ view: NodeView, didChangeFilter kind: FileFilterKind, ext: String?) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == view.nodeID }) else { return }
        workspace.nodes[idx].filterKind = kind
        workspace.nodes[idx].filterExtension = ext
        onDirty?()
    }

    func nodeView(_ view: NodeView, didResizeColumns sizeWidth: CGFloat?, dateWidth: CGFloat?) {
        guard let idx = workspace.nodes.firstIndex(where: { $0.id == view.nodeID }) else { return }
        workspace.nodes[idx].sizeColumnWidth = sizeWidth.map { Double($0) }
        workspace.nodes[idx].dateColumnWidth = dateWidth.map { Double($0) }
        onDirty?()
    }

    func nodeView(_ view: NodeView, didRenamePaths changes: [(String, String)]) {
        applyPathRelocations(changes)
    }

    /// 磁盘路径变化后同步已打开卡片及其子卡片路径、父子关系与导线
    func applyPathRelocations(_ changes: [(String, String)]) {
        guard !changes.isEmpty else { return }
        migrateCardNotes(changes)
        for i in workspace.nodes.indices {
            var path = workspace.nodes[i].path
            for (from, to) in changes where path == from || path.hasPrefix(from + "/") {
                path = to + path.dropFirst(from.count)
                break
            }
            if let archivePath = workspace.nodes[i].archivePath {
                for (from, to) in changes where archivePath == from || archivePath.hasPrefix(from + "/") {
                    workspace.nodes[i].archivePath = to + archivePath.dropFirst(from.count)
                    break
                }
            }
            guard path != workspace.nodes[i].path else { continue }
            workspace.nodes[i].path = path
            nodeViews[workspace.nodes[i].id]?.updateNodeURL(URL(fileURLWithPath: path))
        }
        syncNodeRelations()
        refreshAll()
        relayout()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }
}

// MARK: - 虚拟选集

extension CanvasView: CollectionCardDelegate {
    func collectionCardDidChange(_ view: CollectionCardView) {
        guard let idx = workspace.collections.firstIndex(where: { $0.id == view.collection.id }) else { return }
        workspace.collections[idx] = view.collection
        syncCollectionCardFrames()
        syncCollectionMinimizedIcons()
        updateConnections()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    /// 拖动选集卡片时实时刷新导线层，避免按需来源关系虚线滞留在旧位置
    func collectionCardDidMove(_ view: CollectionCardView) {
        updateConnections()
    }

    func collectionCard(_ view: CollectionCardView, revealInCanvas url: URL) {
        reveal(url: url)
    }

    func collectionCard(_ view: CollectionCardView, didSelectItem item: CollectionItem?) {
        selectedCollectionItem = item.map { (view.collection.id, $0) }
        showSourceRelation = false
        updateSourceHighlights(for: item)
        updateConnections()
        setFocused(nodeID: nil, collectionID: view.collection.id, notify: false)
        delegate?.canvasViewStatusPathDidChange(self)
    }

    func collectionCard(_ view: CollectionCardView, didRequestRevealSourceFor item: CollectionItem) {
        reveal(url: item.url)
        updateSourceHighlights(for: item)
        updateConnections()
    }

    func collectionCardDidToggleSourceRelations(_ view: CollectionCardView) {
        showSourceRelation.toggle()
        updateConnections()
    }

    func collectionCardIsSourceRelationShown(_ view: CollectionCardView) -> Bool { showSourceRelation }

    private func updateSourceHighlights(for item: CollectionItem?) {
        for view in nodeViews.values { view.isSourceHighlighted = false }
        guard let item, let node = sourceNode(for: item) else { return }
        nodeViews[node.id]?.isSourceHighlighted = true
        nodeViews[node.id]?.fileList.flashHighlight(for: item.url)
    }

    /// 从选集移除仅删除路径引用，原文件不动；压入撤销栈并给出轻提示
    func collectionCard(_ view: CollectionCardView, didRemoveItems items: [CollectionItem]) {
        let ids = Set(items.map(\.id))
        guard let idx = workspace.collections.firstIndex(where: { $0.id == view.collection.id }) else { return }
        let removed = workspace.collections[idx].items.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return }
        let cid = view.collection.id
        workspace.collections[idx].items.removeAll { ids.contains($0.id) }
        if let sel = selectedCollectionItem, sel.collectionID == cid, ids.contains(sel.item.id) {
            selectedCollectionItem = nil
            showSourceRelation = false
            updateSourceHighlights(for: nil)
            updateConnections()
        }
        syncCollectionCards()
        delegate?.canvasViewDidChange(self)
        onDirty?()
        UndoStack.shared.push(UndoEntry(
            label: "从选集移除".localized,
            undo: { [weak self] in
                guard let self, let i = self.workspace.collections.firstIndex(where: { $0.id == cid }) else {
                    return UndoResult()
                }
                for item in removed where !self.workspace.collections[i].items.contains(where: { $0.id == item.id }) {
                    self.workspace.collections[i].items.append(item)
                }
                self.syncCollectionCards()
                self.delegate?.canvasViewDidChange(self)
                self.onDirty?()
                return UndoResult()
            },
            redo: { [weak self] in
                guard let self, let i = self.workspace.collections.firstIndex(where: { $0.id == cid }) else {
                    return UndoResult()
                }
                self.workspace.collections[i].items.removeAll { ids.contains($0.id) }
                self.syncCollectionCards()
                self.delegate?.canvasViewDidChange(self)
                self.onDirty?()
                return UndoResult()
            }))
        showToast("已从选集移除，原文件未改动".localized)
    }

    /// 选集卡里的「移到废纸篓」才操作原文件，沿用统一确认与撤销机制
    func collectionCard(_ view: CollectionCardView, didRequestTrashItems items: [CollectionItem]) {
        let urls = items.filter(\.exists).map(\.url)
        guard !urls.isEmpty else { return }
        if confirmAndTrash(urls) {
            for col in workspace.collections {
                collectionCards[col.id]?.collection = col
            }
            delegate?.canvasViewDidChange(self)
            onDirty?()
        }
    }

    private func showToast(_ text: String, actionTitle: String? = nil, duration: TimeInterval = 2.2,
                           onAction: (() -> Void)? = nil) {
        toastView.text = text
        toastView.actionTitle = actionTitle
        toastView.onAction = onAction
        toastView.colors = colors
        let width = toastView.preferredWidth(for: text, actionTitle: actionTitle)
        toastView.isHidden = false
        toastView.frame = NSRect(x: (bounds.width - width) / 2, y: bounds.height - 62,
                                 width: width, height: 34)
        toastView.needsDisplay = true
        toastView.window?.invalidateCursorRects(for: toastView)
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.toastView.isHidden = true
            self?.toastView.onAction = nil
        }
    }

    /// 撤销栈变化时收起带操作按钮的关闭提示，避免提示条上的「撤销」指向了后面的操作
    func dismissActionToast() {
        guard toastView.hasAction else { return }
        toastTimer?.invalidate()
        toastTimer = nil
        toastView.isHidden = true
        toastView.onAction = nil
        toastView.actionTitle = nil
    }

    func collectionCardNote(for id: UUID) -> (text: String, colorHex: String) {
        guard let note = workspace.cardNotes["collection:\(id.uuidString)"] else { return ("", "") }
        return (note.text, note.colorHex)
    }

    func collectionCard(_ view: CollectionCardView, didEditNote text: String, colorHex: String) {
        let key = "collection:\(view.collection.id.uuidString)"
        if text.isEmpty && colorHex.isEmpty {
            workspace.cardNotes.removeValue(forKey: key)
        } else {
            workspace.cardNotes[key] = CardNoteData(text: text, colorHex: colorHex, updatedAt: Date())
        }
        syncCollectionCardFrames()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func collectionCardDidRequestMinimize(_ view: CollectionCardView) {
        let id = view.collection.id
        guard let idx = workspace.collections.firstIndex(where: { $0.id == id }) else { return }
        let from = view.frame
        collectionAnimations.removeValue(forKey: id)
        view.suppressFrameAutosize = false
        workspace.collections[idx].minimized = true
        workspace.collections[idx].maximized = false
        syncCollectionCards()
        if !reduceMotion, let card = collectionCards[id], let icon = minimizedCollectionIcons[id] {
            let dest = logicalFrame(fromScreen: icon.frame)
            card.isHidden = false
            card.suppressFrameAutosize = true
            card.frame = from
            card.alphaValue = 1
            card.needsLayout = true
            if card.window != nil { card.layoutSubtreeIfNeeded() }
            collectionAnimations[id] = CardAnimation(from: from, to: dest, inStage: true,
                                                     fromAlpha: 1, toAlpha: 0,
                                                     begin: Date().timeIntervalSinceReferenceDate,
                                                     duration: 0.26, removeOnFinish: true,
                                                     ease: .easeInCubic)
            ensureAnimationTimer()
            icon.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                icon.animator().alphaValue = 1
            }
        }
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func collectionCardDidRequestMaximize(_ view: CollectionCardView) {
        let id = view.collection.id
        guard let idx = workspace.collections.firstIndex(where: { $0.id == id }) else { return }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        if let other = workspace.collections.firstIndex(where: { $0.maximized }) {
            let otherID = workspace.collections[other].id
            workspace.collections[other].maximized = false
            collectionAnimations.removeValue(forKey: otherID)
            collectionCards[otherID]?.suppressFrameAutosize = false
        }
        let from = view.frame
        collectionAnimations.removeValue(forKey: id)
        view.suppressFrameAutosize = false
        workspace.collections[idx].restoreX = workspace.collections[idx].x
        workspace.collections[idx].restoreY = workspace.collections[idx].y
        workspace.collections[idx].maximized = true
        // 最大化尺寸已按可见区扣边计算，无需再平移视口，避免每次最大化造成 4pt 漂移
        syncCollectionCards()
        animateCollectionCard(id: id, from: from, duration: 0.36, ease: .easeOutQuint)
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func collectionCardDidRequestRestore(_ view: CollectionCardView) {
        let id = view.collection.id
        guard let idx = workspace.collections.firstIndex(where: { $0.id == id }) else { return }
        let from = view.frame
        collectionAnimations.removeValue(forKey: id)
        view.suppressFrameAutosize = false
        workspace.collections[idx].maximized = false
        workspace.collections[idx].x = workspace.collections[idx].restoreX
        workspace.collections[idx].y = workspace.collections[idx].restoreY
        syncCollectionCards()
        animateCollectionCard(id: id, from: from, duration: 0.40, ease: .spring)
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    private func restoreCollectionIcon(id: UUID) {
        guard let idx = workspace.collections.firstIndex(where: { $0.id == id }),
              workspace.collections[idx].minimized else { return }
        let iconFrame = minimizedCollectionIcons[id]?.frame
        collectionAnimations.removeValue(forKey: id)
        collectionCards[id]?.suppressFrameAutosize = false
        workspace.collections[idx].minimized = false
        syncCollectionCards()
        if let frame = collectionCards[id]?.frame {
            adjustPanToReveal(screenFrame(fromLogical: frame))
        }
        if let iconFrame {
            let from = logicalFrame(fromScreen: iconFrame)
            animateCollectionCard(id: id, from: from, duration: 0.40, ease: .spring,
                                  fromAlpha: 0, toAlpha: 1)
        }
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    private func moveCollectionIcon(id: UUID, by delta: NSPoint) {
        guard let idx = workspace.collections.firstIndex(where: { $0.id == id }) else { return }
        workspace.collections[idx].x += Double(delta.x / zoom)
        workspace.collections[idx].y += Double(-delta.y / zoom)
        syncCollectionMinimizedIcons()
        onDirty?()
    }

    func collectionCardDidRequestDelete(_ view: CollectionCardView) {
        let col = view.collection
        let alert = NSAlert()
        alert.messageText = "删除选集".localized
        alert.informativeText = L10n.fmt("确认删除选集“%@”？仅移除选集引用，不改动原文件。", col.name)
        alert.addButton(withTitle: "删除".localized)
        alert.addButton(withTitle: "取消".localized)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        removeCollection(id: col.id)
    }

    /// 右键「加入选集 ▸」按最近使用排序，最多列出 8 个，再附「新建选集…」
    func availableCollections() -> [(id: UUID, name: String)] {
        workspace.collections
            .sorted { a, b in
                switch (a.lastUsedAt, b.lastUsedAt) {
                case let (x?, y?): return x > y
                case (nil, _?): return false
                case (_?, nil): return true
                default: return false
                }
            }
            .prefix(8)
            .map { ($0.id, $0.name) }
    }

    func removeCollection(id: UUID) {
        collectionAnimations.removeValue(forKey: id)
        collectionCards[id]?.suppressFrameAutosize = false
        workspace.collections.removeAll { $0.id == id }
        syncCollectionCards()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    /// 工具栏入口：不弹命名框，直接以「选集1、选集2…」在空白处建卡
    func createQuickCollection() {
        _ = createCollection(name: nextCollectionName(), urls: [], at: findBlankCollectionOrigin())
    }

    /// 按已有选集名的最大序号递增，避免删除后重名
    private func nextCollectionName() -> String {
        let base = "选集".localized
        let pattern = try? NSRegularExpression(pattern: "^\(NSRegularExpression.escapedPattern(for: base))\\s*(\\d+)$")
        var maxNum = 0
        for col in workspace.collections {
            guard let regex = pattern,
                  let match = regex.firstMatch(in: col.name, range: NSRange(col.name.startIndex..., in: col.name)),
                  let range = Range(match.range(at: 1), in: col.name),
                  let num = Int(col.name[range]) else { continue }
            maxNum = max(maxNum, num)
        }
        return "\(base) \(maxNum + 1)"
    }

    /// 在可见画布内寻找不与现有目录卡、选集卡重叠的空白处
    private func findBlankCollectionOrigin() -> NSPoint {
        let w = CollectionCardView.defaultWidth
        let h = CollectionCardView.headerHeight + 74
        let pad: CGFloat = 22
        let visible = logicalFrame(fromScreen: bounds)
        var occupied: [NSRect] = []
        for node in workspace.nodes where !node.minimized {
            let p = logicalPosition(of: node)
            occupied.append(NSRect(x: p.x, y: p.y, width: CGFloat(node.width), height: CGFloat(node.height)))
        }
        for col in workspace.collections {
            occupied.append(NSRect(x: CGFloat(col.x), y: CGFloat(col.y), width: w, height: 240))
        }
        func isFree(_ origin: NSPoint) -> Bool {
            let probe = NSRect(x: origin.x - pad, y: origin.y - pad,
                               width: w + pad * 2, height: h + pad * 2)
            return !occupied.contains { $0.intersects(probe) }
        }
        let x0 = floor(visible.minX / 20) * 20 + 20
        let y0 = floor(visible.minY / 20) * 20 + 20
        let stepX = w + 40
        let stepY: CGFloat = 84
        // 优先找整卡落在可见区域内的空位
        for row in 0..<10 {
            for col in 0..<8 {
                let p = NSPoint(x: x0 + CGFloat(col) * stepX, y: y0 + CGFloat(row) * stepY)
                if visible.contains(NSRect(x: p.x, y: p.y, width: w, height: h)) && isFree(p) {
                    return p
                }
            }
        }
        // 可见区放不下整卡时，找中心点可见的空位
        for row in 0..<10 {
            for col in 0..<8 {
                let p = NSPoint(x: x0 + CGFloat(col) * stepX, y: y0 + CGFloat(row) * stepY)
                if visible.contains(NSPoint(x: p.x + w / 2, y: p.y + h / 2)) && isFree(p) {
                    return p
                }
            }
        }
        // 当前视口无空位：放在最右卡片之后，再由 adjustPanToReveal 纯平移带出
        let baseX = occupied.map(\.maxX).max() ?? visible.minX + 20
        var p = NSPoint(x: baseX + pad + 16, y: y0)
        for _ in 0..<60 where !isFree(p) { p.x += stepX }
        return p
    }

    func createCollection(name: String, urls: [URL] = [], at origin: NSPoint? = nil) -> UUID {
        let fallback = logicalPoint(for: NSPoint(x: bounds.width / 2 - CollectionCardView.defaultWidth / 2,
                                                 y: bounds.height / 2 - 120))
        let pos = origin ?? fallback
        var col = VirtualCollection(name: name, items: [], x: Double(pos.x), y: Double(pos.y))
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            if ArchiveBrowser.archiveURL(forCachedPath: url.path) != nil { continue }
            if !col.items.contains(where: { $0.sourcePath == url.path }) {
                col.items.append(CollectionItem(sourcePath: url.path))
            }
        }
        if !col.items.isEmpty { col.lastUsedAt = Date() }
        workspace.collections.append(col)
        syncCollectionCards()
        if let frame = collectionCards[col.id]?.frame {
            adjustPanToReveal(screenFrame(fromLogical: frame))
        }
        setFocused(nodeID: nil, collectionID: col.id, notify: false)
        delegate?.canvasViewDidChange(self)
        onDirty?()
        return col.id
    }

    /// 弹出命名对话框新建选集，可同时登记初始文件引用
    func promptNewCollection(urls: [URL] = []) {
        let alert = NSAlert()
        alert.messageText = "新建虚拟选集".localized
        alert.informativeText = "只保存路径引用，不移动、不复制原文件。".localized
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        let suggested = nextCollectionName()
        field.stringValue = suggested
        alert.accessoryView = field
        alert.addButton(withTitle: "创建".localized)
        alert.addButton(withTitle: "取消".localized)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = createCollection(name: typed.isEmpty ? suggested : typed, urls: urls)
    }

    /// 文件右键菜单入口：collectionID 为 nil 时新建选集并登记
    func addURLsToCollection(_ urls: [URL], collectionID: UUID?) {
        guard let id = collectionID else {
            promptNewCollection(urls: urls)
            return
        }
        guard let idx = workspace.collections.firstIndex(where: { $0.id == id }) else { return }
        workspace.collections[idx].lastUsedAt = Date()
        if let card = collectionCards[id] {
            card.collection.lastUsedAt = Date()
            card.add(urls: urls)
        } else {
            for url in urls where FileManager.default.fileExists(atPath: url.path) {
                if ArchiveBrowser.archiveURL(forCachedPath: url.path) != nil { continue }
                guard !workspace.collections[idx].items.contains(where: { $0.sourcePath == url.path }) else { continue }
                workspace.collections[idx].items.append(CollectionItem(sourcePath: url.path))
            }
            syncCollectionCards()
            delegate?.canvasViewDidChange(self)
            onDirty?()
        }
    }

    func focusCollection(id: UUID) {
        if workspace.collections.first(where: { $0.id == id })?.minimized == true {
            restoreCollectionIcon(id: id)
        }
        guard let card = collectionCards[id] else { return }
        setFocused(nodeID: nil, collectionID: id)
        adjustPanToReveal(screenFrame(fromLogical: card.frame))
    }
}

// MARK: - 待放置中转

extension CanvasView: StagingCardDelegate {
    func stagingCardDidChange(_ view: StagingCardView) {
        workspace.stagingItems = view.items
        workspace.stagingCollapsed = view.collapsed
        updateDragAids()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    func stagingCardDidDropURLs(_ view: StagingCardView, urls: [URL]) {
        addStagingItems(urls)
    }

    func stagingCard(_ view: StagingCardView, populatePlaceAllMenu menu: NSMenu) {
        populatePlacementMenu(menu, ids: workspace.stagingItems.map(\.id))
    }

    func stagingCard(_ view: StagingCardView, chooseTargetForIDs ids: [UUID]) {
        choosePlacementTarget(ids: ids)
    }

    /// 登记待放置项：只记源路径，不创建中转目录、不改动磁盘
    func addStagingItems(_ urls: [URL]) {
        var added = 0
        var skippedCache = false
        for url in urls {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            if ArchiveBrowser.archiveURL(forCachedPath: url.path) != nil {
                skippedCache = true
                continue
            }
            let path = url.path
            guard !workspace.stagingItems.contains(where: { $0.sourcePath == path }) else { continue }
            workspace.stagingItems.append(StagingItem(sourcePath: path))
            added += 1
        }
        guard added > 0 else {
            if skippedCache {
                let alert = NSAlert()
                alert.messageText = "无法加入待放置".localized
                alert.informativeText = "压缩包内容位于只读缓存中，请先将文件解压到磁盘。".localized
                alert.addButton(withTitle: "确定".localized)
                alert.runModal()
            }
            return
        }
        stagingCard.items = workspace.stagingItems
        stagingCard.collapsed = false
        workspace.stagingCollapsed = false
        updateDragAids()
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    /// 填充放置目标菜单：列出已打开的目录卡片与「选择其他文件夹…」
    private func populatePlacementMenu(_ menu: NSMenu, ids: [UUID]) {
        menu.title = "选择放置目标".localized
        for node in workspace.nodes where !node.isSearchCard && node.archivePath == nil {
            let item = NSMenuItem(title: node.name, action: #selector(placeStagedIntoCard(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (ids, node.url)
            menu.addItem(item)
        }
        if !menu.items.isEmpty { menu.addItem(NSMenuItem.separator()) }
        let other = NSMenuItem(title: "选择其他文件夹…".localized,
                               action: #selector(chooseFolderForStaged(_:)), keyEquivalent: "")
        other.target = self
        other.representedObject = ids
        menu.addItem(other)
    }

    private func choosePlacementTarget(ids: [UUID]) {
        let menu = NSMenu(title: "选择放置目标".localized)
        populatePlacementMenu(menu, ids: ids)
        guard let event = NSApp.currentEvent else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: stagingCard)
    }

    @objc private func placeStagedIntoCard(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? ([UUID], URL) else { return }
        placeStaging(ids: payload.0, into: payload.1)
    }

    @objc private func chooseFolderForStaged(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? [UUID] else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "放置到这里".localized
        panel.title = "选择放置目标".localized
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        placeStaging(ids: ids, into: dest)
    }

    /// 将选中的待放置项移动到目标目录（整批只压入一条撤销记录）
    private func placeStaging(ids: [UUID], into dest: URL) {
        let chosen = workspace.stagingItems.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        let valid = chosen.filter { item in
            guard item.exists else { return false }
            let prefix = item.sourcePath.hasSuffix("/") ? item.sourcePath : item.sourcePath + "/"
            return !(dest.path == item.sourcePath || dest.path.hasPrefix(prefix))
        }
        guard !valid.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "没有可放置的项目".localized
            alert.informativeText = "待放置项的源位置已失效，或目标位于源目录内部。".localized
            alert.addButton(withTitle: "确定".localized)
            alert.runModal()
            return
        }
        let conflicts = valid.filter {
            Store.shared.uniqueDestination(for: $0.url, in: dest).lastPathComponent != $0.name
        }
        let commit = { [weak self] in
            guard let self else { return }
            // 撤销/重做回调在用户触发时才执行，届时下面的变量已按实际成功项更新
            var placedItems = valid
            var placedIDs = Set(valid.map(\.id))
            let result = Store.shared.moveBatch(
                urls: valid.map(\.url), into: dest,
                onUndo: { [weak self] in
                    guard let self else { return }
                    for item in placedItems where !self.workspace.stagingItems.contains(where: { $0.id == item.id }) {
                        self.workspace.stagingItems.append(item)
                    }
                    self.stagingCard.items = self.workspace.stagingItems
                    self.stagingCard.collapsed = false
                    self.workspace.stagingCollapsed = false
                    self.updateDragAids()
                    self.delegate?.canvasViewDidChange(self)
                    self.onDirty?()
                },
                onRedo: { [weak self] in
                    guard let self else { return }
                    self.workspace.stagingItems.removeAll { placedIDs.contains($0.id) }
                    self.stagingCard.items = self.workspace.stagingItems
                    self.updateDragAids()
                    self.delegate?.canvasViewDidChange(self)
                    self.onDirty?()
                })
            let failedPaths = Set(result.failures.map { $0.0.path })
            placedItems = valid.filter { !failedPaths.contains($0.sourcePath) }
            placedIDs = Set(placedItems.map(\.id))
            guard !placedItems.isEmpty else {
                self.showStagingFailure(result.failures, dest: dest)
                return
            }
            self.workspace.stagingItems.removeAll { placedIDs.contains($0.id) }
            self.stagingCard.items = self.workspace.stagingItems
            if !result.relocations.isEmpty {
                self.applyPathRelocations(result.relocations)
            } else {
                self.refreshAll()
                self.relayout()
                self.delegate?.canvasViewDidChange(self)
                self.onDirty?()
            }
            self.showStagingFailure(result.failures, dest: dest)
        }
        if !conflicts.isEmpty {
            let alert = NSAlert()
            alert.messageText = "目标文件夹已有同名项目".localized
            alert.informativeText = L10n.fmt("%@ 个项目将自动改名后放入“%@”。", String(conflicts.count), String(dest.lastPathComponent))
            alert.addButton(withTitle: "取消".localized)
            alert.addButton(withTitle: "仍然放置".localized)
            // 延迟到下一事件循环弹出，避免与拖拽会话冲突
            DispatchQueue.main.async {
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                commit()
            }
        } else {
            commit()
        }
    }

    private func showStagingFailure(_ failures: [(URL, Error)], dest: URL) {
        guard !failures.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "部分项目未能放置".localized
        alert.informativeText = L10n.fmt("%@ 个项目未能移动到“%@”，已保留在待放置列表中。",
                                         String(failures.count), String(dest.lastPathComponent))
        alert.addButton(withTitle: "确定".localized)
        alert.runModal()
    }
}

// MARK: - 废纸篓胶囊投放

extension CanvasView: TrashCapsuleDelegate {
    func trashCapsule(_ view: TrashCapsuleView, confirmTrash urls: [URL]) -> Bool {
        confirmAndTrash(urls)
    }
}

private extension CanvasView {
    @discardableResult
    func confirmAndTrash(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = urls.count == 1
            ? L10n.fmt("确定将“%@”移到废纸篓吗？", String(urls[0].lastPathComponent))
            : L10n.fmt("确定将 %@ 个项目移到废纸篓吗？", String(urls.count))
        alert.informativeText = "所选文件或目录将被移入废纸篓，可从废纸篓恢复。".localized
        alert.addButton(withTitle: "取消".localized)
        alert.addButton(withTitle: "移到废纸篓".localized)
        guard alert.runModal() == .alertSecondButtonReturn else { return false }

        let ok = Store.shared.trash(urls)
        for v in nodeViews.values { v.fileList.reload() }
        syncFileMarksToViews()
        localDragging = false
        externalDragHover = false
        updateDragAids()
        delegate?.canvasViewDidChange(self)
        onDirty?()
        if !ok {
            let fail = NSAlert()
            fail.messageText = "无法移到废纸篓".localized
            fail.informativeText = "部分项目未能删除，请检查文件权限。".localized
            fail.addButton(withTitle: "确定".localized)
            fail.runModal()
        }
        return true
    }
}

/// 选集引用变动、关闭卡片撤销等轻量提示条；带操作按钮时可点击执行，超时自动隐去
final class ToastBannerView: NSView {
    var text: String = ""
    var actionTitle: String?
    var onAction: (() -> Void)?
    var colors: ThemeColors = Formatters.colorForTheme(.dark, palette: .paper, style: .classic)
    private var actionRect: NSRect = .zero
    var hasAction: Bool { actionTitle != nil }

    override var isFlipped: Bool { true }

    private var textAttributes: [NSAttributedString.Key: Any] {
        [.font: AppFonts.font(11.5, weight: .medium), .foregroundColor: colors.primary]
    }

    private var actionAttributes: [NSAttributedString.Key: Any] {
        [.font: AppFonts.font(11.5, weight: .semibold), .foregroundColor: Palette.color(0)]
    }

    func preferredWidth(for text: String, actionTitle: String?) -> CGFloat {
        let textW = (text as NSString).size(withAttributes: textAttributes).width
        if let actionTitle {
            let actionW = (actionTitle as NSString).size(withAttributes: actionAttributes).width
            return max(120, 16 + ceil(textW) + 10 + ceil(actionW) + 14)
        }
        return max(120, 16 + ceil(textW) + 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        actionRect = .zero
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        colors.cardHeader.withAlphaComponent(0.97).setFill()
        pill.fill()
        capsuleBorderColor(for: colors, strong: false).setStroke()
        pill.lineWidth = 1
        pill.stroke()
        let ns = text as NSString
        let sz = ns.size(withAttributes: textAttributes)
        ns.draw(at: NSPoint(x: 16, y: (bounds.height - sz.height) / 2), withAttributes: textAttributes)
        guard let actionTitle else { return }
        let ans = actionTitle as NSString
        let asz = ans.size(withAttributes: actionAttributes)
        let hit = NSRect(x: bounds.width - asz.width - 18, y: 3,
                         width: asz.width + 14, height: bounds.height - 6)
        actionRect = hit
        ans.draw(at: NSPoint(x: hit.minX + 7, y: (bounds.height - asz.height) / 2),
                 withAttributes: actionAttributes)
    }

    override func mouseDown(with event: NSEvent) {
        guard hasAction, actionRect.contains(convert(event.locationInWindow, from: nil)) else { return }
        onAction?()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if hasAction, actionRect != .zero {
            addCursorRect(actionRect, cursor: .pointingHand)
        }
    }
}

private extension NSBezierPath {
    convenience init(lineFrom p1: NSPoint, to p2: NSPoint) {
        self.init()
        move(to: p1)
        line(to: p2)
    }
}

// MARK: - 卡片便签抽屉支持

extension CanvasView {
    /// 汇总当前工作区的全部便签（含已关闭目录的遗留便签、已失效便签与选集便签），按最近编辑排序
    func cardNoteEntries() -> [CardNoteEntry] {
        var result: [CardNoteEntry] = []
        for (key, note) in workspace.cardNotes {
            if key.hasPrefix("collection:") {
                guard let uuid = UUID(uuidString: String(key.dropFirst("collection:".count))),
                      let col = workspace.collections.first(where: { $0.id == uuid }) else { continue }
                let state: CardNoteEntryState = col.minimized ? .minimized : .onCanvas
                result.append(CardNoteEntry(
                    key: key,
                    text: note.text,
                    colorHex: note.colorHex,
                    updatedAt: note.updatedAt,
                    title: col.name,
                    detail: L10n.fmt("选集 · %@ 个文件", String(col.items.count)),
                    path: nil,
                    isCollection: true,
                    state: state,
                    accent: colorFromHex(note.colorHex) ?? Palette.color(0)
                ))
            } else {
                let path = key
                var isDir: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
                let node = workspace.nodes.first(where: { $0.path == path && !$0.isSearchCard })
                let state: CardNoteEntryState
                if !exists {
                    state = .invalid
                } else if let node {
                    state = node.minimized ? .minimized : .onCanvas
                } else {
                    state = .notOpen
                }
                let title: String
                if path == "/" {
                    title = "Macintosh HD"
                } else if let node {
                    title = node.name
                } else {
                    title = (path as NSString).lastPathComponent
                }
                let accent = colorFromHex(note.colorHex)
                    ?? Palette.color(node?.colorIndex ?? 0)
                result.append(CardNoteEntry(
                    key: key,
                    text: note.text,
                    colorHex: note.colorHex,
                    updatedAt: note.updatedAt,
                    title: title,
                    detail: (path as NSString).abbreviatingWithTildeInPath,
                    path: path,
                    isCollection: false,
                    state: state,
                    accent: accent
                ))
            }
        }
        result.sort { a, b in
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            let aOpen = a.state == .onCanvas || a.state == .minimized
            let bOpen = b.state == .onCanvas || b.state == .minimized
            if aOpen != bOpen { return aOpen }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        return result
    }

    private func isNoteKeyInvalid(_ key: String) -> Bool {
        if key.hasPrefix("collection:") {
            guard let uuid = UUID(uuidString: String(key.dropFirst("collection:".count))) else { return true }
            return !workspace.collections.contains(where: { $0.id == uuid })
        }
        var isDir: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: key, isDirectory: &isDir) && isDir.boolValue)
    }

    /// 失效便签数量（目录已不存在/已不是目录，或对应选集已删除）
    func invalidCardNoteCount() -> Int {
        workspace.cardNotes.keys.filter { isNoteKeyInvalid($0) }.count
    }

    /// 一键清除所有失效便签，返回清除条数
    @discardableResult
    func clearInvalidCardNotes() -> Int {
        let keys = workspace.cardNotes.keys.filter { isNoteKeyInvalid($0) }
        guard !keys.isEmpty else { return 0 }
        for key in keys {
            workspace.cardNotes.removeValue(forKey: key)
            guard !key.hasPrefix("collection:") else { continue }
            let nodeIDs = workspace.nodes.filter { $0.path == key }.map(\.id)
            for nodeID in nodeIDs {
                if let idx = workspace.nodes.firstIndex(where: { $0.id == nodeID }) {
                    workspace.nodes[idx].note = ""
                    workspace.nodes[idx].noteColor = ""
                }
                nodeViews[nodeID]?.updateNote(text: "", colorHex: "")
            }
        }
        autoFitCardHeights()
        relayout()
        delegate?.canvasViewDidChange(self)
        onDirty?()
        return keys.count
    }

    /// 抽屉行内编辑：写回工作区便签并同步画布上对应卡片（节点卡片或选集卡片）
    func updateCardNote(key: String, text: String, colorHex: String) {
        let hasContent = !text.isEmpty || !colorHex.isEmpty
        let now = Date()
        if key.hasPrefix("collection:") {
            guard let uuid = UUID(uuidString: String(key.dropFirst("collection:".count))) else { return }
            if hasContent {
                workspace.cardNotes[key] = CardNoteData(text: text, colorHex: colorHex, updatedAt: now)
            } else {
                workspace.cardNotes.removeValue(forKey: key)
            }
            if let view = collectionCards[uuid] {
                view.noteText = text
                view.noteColorHex = colorHex
                syncCollectionCardFrames()
            }
            delegate?.canvasViewDidChange(self)
            onDirty?()
            return
        }
        // 路径便签：只更新已打开的同路径卡片，未打开的仅写工作区侧车
        for idx in workspace.nodes.indices where workspace.nodes[idx].path == key {
            let nodeID = workspace.nodes[idx].id
            if let view = nodeViews[nodeID] {
                // updateNote 触发 onNoteChanged，由其同步 node 字段、cardNotes 与高度
                view.updateNote(text: text, colorHex: colorHex)
            } else {
                workspace.nodes[idx].note = text
                workspace.nodes[idx].noteColor = colorHex
            }
        }
        if hasContent {
            workspace.cardNotes[key] = CardNoteData(text: text, colorHex: colorHex, updatedAt: now)
        } else {
            workspace.cardNotes.removeValue(forKey: key)
        }
        delegate?.canvasViewDidChange(self)
        onDirty?()
    }

    /// 从便签抽屉定位卡片：已打开则聚焦（最小化先展开）；未打开则接入最深祖先分支新开卡片
    func locateCardNote(key: String) {
        if key.hasPrefix("collection:") {
            guard let uuid = UUID(uuidString: String(key.dropFirst("collection:".count))),
                  workspace.collections.contains(where: { $0.id == uuid }) else { return }
            if maximizedNodeID != nil { restoreMaximized(animated: false) }
            focusCollection(id: uuid)
            return
        }
        let path = key
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return }
        if maximizedNodeID != nil { restoreMaximized(animated: false) }
        if let node = workspace.nodes.first(where: { $0.path == path && !$0.isSearchCard }) {
            if node.minimized {
                focus(on: node.id)
                restoreMinimized(nodeID: node.id)
            } else {
                focus(on: node.id)
            }
            return
        }
        let parentID = workspace.nodes.filter { n in
            guard !n.isSearchCard, n.path != path else { return false }
            let base = n.path.hasSuffix("/") ? n.path : n.path + "/"
            return path.hasPrefix(base)
        }.max(by: { $0.path.count < $1.path.count })?.id
        addNode(at: path, parentID: parentID, focusNew: true)
    }
}
