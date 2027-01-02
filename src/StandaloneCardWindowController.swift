import AppKit

extension Notification.Name {
    /// 卡片独立窗口快捷按钮栏触发的撤销/重做，由主窗口控制器以统一撤销栈执行
    static let zhigeUndoRequested = Notification.Name("zhigeUndoRequested")
    static let zhigeRedoRequested = Notification.Name("zhigeRedoRequested")
    /// 独立窗口快捷按钮栏触发的显示/隐藏文件切换，由主窗口控制器以工作区设置执行
    static let zhigeHiddenFilesToggleRequested = Notification.Name("zhigeHiddenFilesToggleRequested")
}

/// 卡片独立窗口：点击目录卡片的「最大化」时，卡片从画布托出为类似 Finder 的独立窗口，
/// 主窗口随之隐藏（侧栏、工具栏、状态栏与其他卡片一并隐去）；关闭窗口即还原回画布。
final class StandaloneCardWindowController: NSWindowController, NSWindowDelegate {
    /// 由画布注入：点击关闭（红绿灯红点 / ⌘W）= 取消最大化，把卡片送回画布
    var onRequestRestore: (() -> Void)?
    /// 由画布注入：窗口内发生交互（点击、松开）后同步按钮可用状态与状态栏
    var onChromeNeedsUpdate: (() -> Void)?

    private let card: NodeView
    private let statusBar: StatusBarView
    /// 窗口右侧预览面板：按钮栏最右预览开关控制显隐
    private let previewPanel: PreviewPanelView
    private let splitHandle = PreviewSplitHandleView()
    private var previewWidthConstraint: NSLayoutConstraint?
    /// 预览面板当前记忆宽度：拖动分隔线可调整，关闭再打开沿用
    private var preferredPreviewWidth: CGFloat = PreviewPanelView.width
    /// 预览面板与卡片列表之间允许的最小卡片宽度
    private static let minCardWidth: CGFloat = 360
    private(set) var isPreviewVisible = false
    private var frameBeforePreview: NSRect?
    private var targetFrame: NSRect = .zero
    private var animateIn = false
    private var isTearingDown = false
    private var themeObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var activityMonitor: Any?

    init(card: NodeView, from initialFrame: NSRect, to finalFrame: NSRect, animate: Bool) {
        self.card = card
        self.statusBar = StatusBarView(colors: card.colors)
        self.previewPanel = PreviewPanelView(colors: card.colors)
        let window = NSWindow(contentRect: initialFrame,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 480, height: 320)
        window.title = card.nodeURL.lastPathComponent
        super.init(window: window)
        window.delegate = self

        targetFrame = finalFrame
        animateIn = animate

        let container = NSView()
        container.wantsLayer = true
        card.translatesAutoresizingMaskIntoConstraints = false
        previewPanel.isHidden = true
        container.addSubview(card)
        container.addSubview(previewPanel)
        splitHandle.translatesAutoresizingMaskIntoConstraints = false
        splitHandle.isHidden = true
        container.addSubview(splitHandle)
        container.addSubview(statusBar)
        let previewWidth = previewPanel.widthAnchor.constraint(equalToConstant: 0)
        previewWidthConstraint = previewWidth
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: container.topAnchor),
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: previewPanel.leadingAnchor),
            previewPanel.topAnchor.constraint(equalTo: container.topAnchor),
            previewPanel.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            previewPanel.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            previewWidth,
            // 分隔线拖动手柄：覆盖面板左缘 1px 分隔线两侧各 4pt，顶部让出标题栏区域以免拦截窗口拖动
            splitHandle.leadingAnchor.constraint(equalTo: previewPanel.leadingAnchor, constant: -4),
            splitHandle.widthAnchor.constraint(equalToConstant: 8),
            splitHandle.topAnchor.constraint(equalTo: previewPanel.topAnchor, constant: 36),
            splitHandle.bottomAnchor.constraint(equalTo: previewPanel.bottomAnchor),
            statusBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: StatusBarView.height),
            card.bottomAnchor.constraint(equalTo: statusBar.topAnchor)
        ])
        splitHandle.onDragBegin = { [weak self] in self?.previewWidthConstraint?.constant ?? 0 }
        splitHandle.onDrag = { [weak self] width in self?.applyPreviewWidth(width) }
        splitHandle.onDragEnd = { [weak self] in self?.commitPreviewWidth() }
        window.contentView = container
        ZhigeThemeSync.apply(to: window)

        themeObserver = NotificationCenter.default.addObserver(
            forName: .zhigeThemeDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            ZhigeThemeSync.apply(to: self.window)
            if self.statusBar.colors != self.card.colors { self.statusBar.colors = self.card.colors }
            self.statusBar.refresh()
            if self.previewPanel.colors != self.card.colors { self.previewPanel.colors = self.card.colors }
            self.refreshPreviewPanel()
        }

        // 应用菜单未注册 ⌘W（主窗口无标题栏），独立窗口在此自行接管 ⌘W 关闭还原
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self, self.window?.isKeyWindow == true,
                  ev.keyCode == 13, ev.modifierFlags.contains(.command),
                  !ev.modifierFlags.contains(.shift),
                  !ev.modifierFlags.contains(.option),
                  !ev.modifierFlags.contains(.control)
            else { return ev }
            self.requestRestore()
            return nil
        }

        // 窗口内的点击操作（如列表右键菜单里执行的文件操作）会改变撤销栈，
        // 在松开鼠标后同步一次快捷按钮栏的可用状态
        activityMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] ev in
            guard let self, ev.window === self.window else { return ev }
            DispatchQueue.main.async { [weak self] in self?.onChromeNeedsUpdate?() }
            return ev
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let themeObserver {
            NotificationCenter.default.removeObserver(themeObserver)
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let activityMonitor {
            NSEvent.removeMonitor(activityMonitor)
        }
    }

    /// 以卡片原屏幕位置弹出，再过渡到适配后的目标尺寸
    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        if animateIn, let window {
            window.setFrame(targetFrame, display: true, animate: true)
        } else {
            window?.setFrame(targetFrame, display: true)
        }
        refreshStatusBar()
        refreshPreviewPanel()
    }

    /// 双击标题栏：在窗口最大化（铺满屏幕可用区域）与原尺寸之间切换
    func toggleZoom() {
        window?.zoom(nil)
    }

    /// 卡片在独立窗口内进入子目录时同步窗口标题（用于窗口菜单与调度中心）
    func navigate(to url: URL) {
        window?.title = url.lastPathComponent
        refreshStatusBar()
        refreshPreviewPanel()
    }

    // MARK: - 右侧预览面板

    /// 按钮栏预览开关：切换右侧预览面板
    func togglePreview() {
        setPreviewVisible(!isPreviewVisible)
    }

    /// 显示/隐藏右侧预览面板；显示时按需向右扩展窗口，隐藏时恢复原窗口帧
    func setPreviewVisible(_ visible: Bool) {
        guard visible != isPreviewVisible, let window else { return }
        isPreviewVisible = visible
        previewPanel.isHidden = !visible
        splitHandle.isHidden = !visible
        previewWidthConstraint?.constant = visible ? preferredPreviewWidth : 0
        if visible {
            previewPanel.colors = card.colors
            refreshPreviewPanel()
            expandWindowForPreview()
        } else {
            restoreWindowAfterPreview()
        }
        window.layoutIfNeeded()
    }

    /// 同步预览面板内容：列表选中、当前目录或条目数量变化时刷新
    func refreshPreviewPanel() {
        guard isPreviewVisible else { return }
        if previewPanel.colors != card.colors { previewPanel.colors = card.colors }
        previewPanel.update(selected: card.fileList.selectedURLs(),
                            directory: card.nodeURL,
                            entryCount: card.fileList.entries.count)
    }

    /// 预览面板占用的宽度由窗口向右让出：尽可能保持左侧卡片宽度不变；
    /// 若窗口已缩放（铺满屏幕）或已贴近屏幕右缘无处可让，则由卡片让出宽度
    private func expandWindowForPreview() {
        guard let window, !window.isZoomed, !window.styleMask.contains(.fullScreen) else { return }
        let frame = window.frame
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? frame
        let targetWidth = min(frame.width + preferredPreviewWidth, visible.width)
        let delta = targetWidth - frame.width
        guard delta > 1 else { return }
        frameBeforePreview = frame
        var x = frame.origin.x
        if x + targetWidth > visible.maxX { x = max(visible.minX, visible.maxX - targetWidth) }
        let target = NSRect(x: x, y: frame.origin.y, width: targetWidth, height: frame.height)
        window.minSize = NSSize(width: 480 + preferredPreviewWidth, height: 320)
        window.setFrame(target, display: true, animate: true)
    }

    // MARK: - 分隔线拖动

    /// 拖动分隔线时按给定宽度重新分配卡片与预览面板（窗口总宽不变），
    /// 面板不窄于其最小宽度，卡片不窄于 `minCardWidth`
    private func applyPreviewWidth(_ width: CGFloat) {
        guard isPreviewVisible, let container = window?.contentView else { return }
        let maxWidth = max(PreviewPanelView.minWidth, container.bounds.width - Self.minCardWidth)
        let clamped = min(max(width, PreviewPanelView.minWidth), maxWidth)
        guard let constraint = previewWidthConstraint else { return }
        if abs(constraint.constant - clamped) > 0.5 {
            constraint.constant = clamped
            container.layoutSubtreeIfNeeded()
        }
        preferredPreviewWidth = clamped
    }

    /// 拖动结束：记下用户设定的宽度，便于关闭再打开时沿用
    private func commitPreviewWidth() {
        if let constant = previewWidthConstraint?.constant, constant >= PreviewPanelView.minWidth {
            preferredPreviewWidth = constant
        }
    }

    private func restoreWindowAfterPreview() {
        guard let window else { return }
        window.minSize = NSSize(width: 480, height: 320)
        guard let saved = frameBeforePreview else { return }
        frameBeforePreview = nil
        if !window.isZoomed, !window.styleMask.contains(.fullScreen) {
            window.setFrame(saved, display: true, animate: true)
        }
    }

    /// 窗口底部状态栏：内容与主窗口状态栏一致——选中时显示选中项路径与属性，
    /// 未选中时显示当前目录路径与「共 N 项 · 占用空间」统计
    func refreshStatusBar() {
        let selected = card.fileList.selectedURLs()
        if let first = selected.first {
            statusBar.pathInfo = StatusBarPath(path: first.path,
                                               stats: StatusBarSummary.selectionText(for: selected))
            return
        }
        let folderPath = card.nodeURL.path
        let lookup = FolderSizeCache.shared.lookup(for: folderPath) { [weak self] in
            self?.refreshStatusBar()
        }
        let sizeBytes: Int64?
        if case .ready(let bytes) = lookup { sizeBytes = bytes } else { sizeBytes = nil }
        statusBar.pathInfo = StatusBarPath(path: folderPath,
                                           stats: StatusBarSummary.folderText(count: card.fileList.entries.count,
                                                                              sizeBytes: sizeBytes))
    }

    private func requestRestore() {
        guard !isTearingDown else { return }
        onRequestRestore?()
    }

    /// 还原开始：摘除代理、键盘与主题监听，防止关闭过程再次触发还原
    func tearDown() {
        isTearingDown = true
        window?.delegate = nil
        onRequestRestore = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// 卡片已回到画布后关闭窗口
    func dismiss() {
        window?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !isTearingDown else { return true }
        onRequestRestore?()
        return false
    }
}

/// 预览面板左侧分隔线的拖动手柄：按下后左右拖动调整卡片列表与预览面板的宽度分配
private final class PreviewSplitHandleView: NSView {
    /// 拖动开始：返回当前预览面板宽度作为基准
    var onDragBegin: (() -> CGFloat)?
    /// 拖动中：回调新的预览面板宽度（左拖变宽、右拖变窄）
    var onDrag: ((CGFloat) -> Void)?
    /// 拖动结束
    var onDragEnd: (() -> Void)?

    private var dragStartX: CGFloat = 0
    private var startWidth: CGFloat = 0

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartX = event.locationInWindow.x
        startWidth = onDragBegin?() ?? 0
    }

    override func mouseDragged(with event: NSEvent) {
        let dx = event.locationInWindow.x - dragStartX
        onDrag?(startWidth - dx)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnd?()
    }
}
