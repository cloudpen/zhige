import AppKit

final class FlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

/// 侧栏纯色容器：不使用 layer 与毛玻璃，避免系统更新周期每帧标脏侧栏子树
final class SidebarBackdropView: NSView {
    var fillColor: NSColor = .clear
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        fillColor.setFill()
        bounds.fill()
    }
}

/// 无可见标题栏窗口的内容视图：顶部留白区单击拖动、双击最大化/恢复
final class MainWindowContentView: NSView {
    private var savedFrame: NSRect?
    var onLayout: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func mouseDown(with event: NSEvent) {
        if let win = window {
            let p = convert(event.locationInWindow, from: nil)
            if p.x > 80 && p.y > bounds.height - 48 {
                if event.clickCount == 2 {
                    toggleZoom(win)
                } else {
                    win.performDrag(with: event)
                }
                return
            }
        }
        super.mouseDown(with: event)
    }

    private func toggleZoom(_ win: NSWindow) {
        if let saved = savedFrame {
            savedFrame = nil
            win.setFrame(saved, display: true, animate: true)
        } else {
            savedFrame = win.frame
            let target = (win.screen ?? NSScreen.main)?.visibleFrame ?? win.frame
            win.setFrame(target, display: true, animate: true)
        }
    }
}

final class MainWindowController: NSWindowController, NSWindowDelegate, CanvasViewDelegate, SidebarDelegate, NSTextFieldDelegate, NSSearchFieldDelegate {
    private var collection: WorkspaceCollection
    private let canvas: CanvasView
    private let sidebar = SidebarView(colors: Formatters.colorForTheme(.dark))
    private let statusBar = StatusBarView(colors: Formatters.colorForTheme(.dark))
    private let sideContainer = SidebarBackdropView()
    private let sideScroll = NSScrollView()
    private let toolbar = NSView()
    private let toolbarDivider = NSView()
    private var toolbarLeadingConstraint: NSLayoutConstraint?
    private var toolbarSeparators: [NSView] = []
    private var layoutBtn = NSButton()
    private var selectionModeBtn = NSButton()
    private var hiddenFilesBtn = NSButton()
    private var snapshotBtn = NSButton()
    private var openFolderBtn = NSButton()
    private var remoteBtn = NSButton()
    private var remoteConnectionWC: RemoteConnectionWindowController?
    private var remoteStatusObserver: NSObjectProtocol?
    private var tidyBtn = NSButton()
    private var collectionBtn = NSButton()
    private var undoBtn = NSButton()
    private var redoBtn = NSButton()
    private var settingsBtn = NSButton()
    private var searchBtn = NSButton()
    private let searchField = NSSearchField()
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let sidebarBtn = NSButton()
    private var zoomOutBtn = NSButton()
    private var zoomInBtn = NSButton()
    private var fitBtn = NSButton()
    private var helpBtn = NSButton()
    private var sideWidthConstraint: NSLayoutConstraint?
    private var sidebarMenuItem: NSMenuItem?
    private var statusBarMenuItem: NSMenuItem?
    private var undoRequestObserver: NSObjectProtocol?
    private var redoRequestObserver: NSObjectProtocol?
    private var hiddenFilesRequestObserver: NSObjectProtocol?
    private var statusBarHeightConstraint: NSLayoutConstraint?
    private var statusBarMouseMonitor: Any?
    private var notesDrawer: CardNotesDrawer?
    private var cardNotesMenuItem: NSMenuItem?
    private var isCardNotesDrawerOpen = false
    private var hiddenFilesMenuItem: NSMenuItem?
    private var operationLogMenuItem: NSMenuItem?
    private var undoMenuItem: NSMenuItem?
    private var redoMenuItem: NSMenuItem?
    private var snapshotSubmenu: NSMenu?
    private var autoCardHeightMenuItem: NSMenuItem?
    private var autoCheckMenuItem: NSMenuItem?
    private let searchResults = FlippedContainerView()
    private let searchHeader = FlippedContainerView()
    private let searchScopeControl = NSSegmentedControl(
        labels: FileSearchScope.allCases.map { $0.rawValue.localized },
        trackingMode: .selectOne, target: nil, action: nil
    )
    private let searchContentBtn = NSButton()
    private let searchPinBtn = NSButton()
    private let searchStatusLabel = NSTextField(labelWithString: "")
    private let searchCloseBtn = NSButton()
    private let searchScroll = NSScrollView()
    private let searchTableView = SearchPanelTableView()
    private var searchHits: [FileSearchHit] = []
    private var searchDebounce: Timer?
    private var persistDebounce: Timer?
    private var searchScope: FileSearchScope = .openCards
    private var includeSearchContent = false
    private let shortcutOverlay = NSView()
    private var controlMonitor: Any?
    private var keyMonitor: Any?
    private var appearanceObserver: NSObjectProtocol?
    private var lastSyncedDarkAppearance: Bool?
    private var volumeObservers: [NSObjectProtocol] = []
    private var activeNodeID: UUID?
    private var activeCollectionID: UUID?

    init() {
        let loaded = Store.shared.loadCollection()
        AppFonts.set(loaded.fontSize)
        OperationLog.shared.enabled = loaded.logFileOperations
        Store.shared.showsHiddenFiles = loaded.showsHiddenFiles
        self.collection = loaded
        let canvas = CanvasView(workspace: loaded.workspaces[loaded.activeIndex])
        canvas.autoCardHeightEnabled = loaded.autoCardHeight
        canvas.checkboxSelectionEnabled = loaded.checkboxSelection
        canvas.minimizeIncludesSubcardsEnabled = loaded.minimizeIncludesSubcards
        canvas.setStandaloneMaximizeEnabled(loaded.standaloneMaximizeEnabled)
        self.canvas = canvas
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1400, height: 860),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentView = MainWindowContentView(frame: NSRect(x: 0, y: 0, width: 1400, height: 860))
        window.title = ""
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 980, height: 600)
        window.isMovableByWindowBackground = false
        super.init(window: window)
        (window.contentView as? MainWindowContentView)?.onLayout = { [weak self] in
            self?.alignTrafficLights()
        }
        window.delegate = self
        canvas.delegate = self
        sidebar.delegate = self
        canvas.onDirty = { [weak self] in
            guard let self = self else { return }
            self.persistDebounce?.invalidate()
            self.persistDebounce = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: false) { [weak self] _ in
                self?.persistDebounce = nil
                self?.persist()
            }
        }
        canvas.onUndoRequested = { [weak self] in self?.undoFromToast() }
        canvas.repairNodeRelations()
        setupUI()
        setupStatusBarMonitor()
        statusBar.onSelectPath = { [weak self] segmentPath, fullPath in
            self?.canvas.focus(onPathSegment: segmentPath, along: fullPath)
        }
        DispatchQueue.main.async { [weak self] in self?.alignTrafficLights() }
        setupMenus()
        SettingsWindowController.shared.host = self
        rebuildSnapshotMenu()
        UndoStack.shared.onChange = { [weak self] in self?.syncUndoMenu() }
        syncUndoMenu()
        setupShortcutMonitor()
        setupAppearanceMonitor()
        setupVolumeMonitor()
        setupRemoteMonitor()
        syncControls()
        refreshSidebar()
        RemoteConnectionManager.shared.autoConnect(connections: collection.remoteConnections)
        if let screen = NSScreen.screens.first(where: { $0.frame.origin.x >= 0 }) ?? NSScreen.main {
            let f = screen.visibleFrame
            let width = min(window.frame.width, f.width - 40)
            let height = min(window.frame.height, f.height - 40)
            window.setFrame(NSRect(x: f.minX + (f.width - width) / 2, y: f.minY + (f.height - height) / 2, width: width, height: height), display: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard self != nil else { return }
            UpdateChecker.shared.checkAutomatically()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        DispatchQueue.main.async { [weak self] in
            self?.canvas.refitCardHeights()
            self?.canvas.ensureVisible()
            self?.refreshSidebar()
            self?.updateStatusBar()
        }
    }

    deinit {
        persistDebounce?.invalidate()
        if let monitor = controlMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = keyMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = statusBarMouseMonitor { NSEvent.removeMonitor(monitor) }
        if let observer = appearanceObserver { DistributedNotificationCenter.default.removeObserver(observer) }
        for observer in volumeObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let observer = remoteStatusObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = undoRequestObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = redoRequestObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = hiddenFilesRequestObserver { NotificationCenter.default.removeObserver(observer) }
    }

    /// 点击任意卡片时切换状态栏的“当前卡片”；点击后的选中项由下一轮事件循环再刷新
    private func setupStatusBarMonitor() {
        statusBarMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self = self else { return event }
            self.canvas.updateFocusedCard(for: event)
            DispatchQueue.main.async { [weak self] in self?.updateStatusBar() }
            return event
        }
    }

    private func updateStatusBar() {
        guard collection.statusBarVisible else { return }
        let info = canvas.statusBarPath()
        if statusBar.pathInfo != info { statusBar.pathInfo = info }
    }

    private func applyStatusBarVisibility() {
        let on = collection.statusBarVisible
        statusBar.isHidden = !on
        statusBarHeightConstraint?.constant = on ? StatusBarView.height : 0
        window?.contentView?.layoutSubtreeIfNeeded()
        if on { updateStatusBar() }
        canvas.needsDisplay = true
    }

    private func setupRemoteMonitor() {
        remoteStatusObserver = NotificationCenter.default.addObserver(
            forName: .remoteConnectionChanged, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshSidebar()
        }
        // 卡片独立窗口的快捷按钮栏触发撤销/重做：与「编辑」菜单共用同一实现
        undoRequestObserver = NotificationCenter.default.addObserver(
            forName: .zhigeUndoRequested, object: nil, queue: .main
        ) { [weak self] _ in
            self?.undoFileOperation()
        }
        redoRequestObserver = NotificationCenter.default.addObserver(
            forName: .zhigeRedoRequested, object: nil, queue: .main
        ) { [weak self] _ in
            self?.redoFileOperation()
        }
        // 独立窗口快捷按钮栏触发的显示/隐藏文件切换：与「视图」菜单、工具栏按钮同一实现
        hiddenFilesRequestObserver = NotificationCenter.default.addObserver(
            forName: .zhigeHiddenFilesToggleRequested, object: nil, queue: .main
        ) { [weak self] _ in
            self?.toggleHiddenFiles()
        }
    }

    /// 将系统红绿灯按钮垂直对齐到顶部工具栏内容的中心
    private func alignTrafficLights() {
        guard let win = window else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
            .compactMap { win.standardWindowButton($0) }
        guard let first = buttons.first, let superview = first.superview else { return }
        let targetInWindow = toolbar.convert(NSPoint(x: toolbar.bounds.midX, y: toolbar.bounds.midY), to: nil)
        let currentInWindow = superview.convert(NSPoint(x: first.frame.midX, y: first.frame.midY), to: nil)
        // 计算 superview 中 y 轴方向（系统标题栏视图为正向，防御性处理 flipped 情况）
        let p0 = superview.convert(NSPoint(x: 0, y: 0), to: nil)
        let p1 = superview.convert(NSPoint(x: 0, y: 1), to: nil)
        let direction = p1.y - p0.y
        guard abs(direction) > 0.01 else { return }
        let dy = (targetInWindow.y - currentInWindow.y) / direction
        guard abs(dy) > 0.5 else { return }
        for btn in buttons {
            var f = btn.frame
            f.origin.y += dy
            btn.frame = f
        }
    }

    func windowDidResize(_ notification: Notification) {
        sidebar.recalculateHeight()
        syncSidebarScroller()
        canvas.refitCardHeights()
        alignTrafficLights()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        canvas.refitCardHeights()
        alignTrafficLights()
    }

    func windowDidResignKey(_ notification: Notification) {
        alignTrafficLights()
    }

    func windowWillClose(_ notification: Notification) {
        persistDebounce?.invalidate()
        persistDebounce = nil
        persist()
    }

    private func persist() {
        collection.workspaces[collection.activeIndex] = canvas.workspace
        Store.shared.saveCollection(collection)
        refreshSidebar()
        rebuildSnapshotMenu()
    }

    private func setupUI() {
        guard let content = window?.contentView else { return }
        sideContainer.translatesAutoresizingMaskIntoConstraints = false
        sideContainer.wantsLayer = false
        sideContainer.fillColor = Formatters.colorForTheme(
            canvas.workspace.theme, style: canvas.workspace.appearance).sidebar
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(canvas)
        content.addSubview(toolbar)
        content.addSubview(sideContainer)
        content.addSubview(statusBar)
        statusBar.colors = Formatters.colorForTheme(
            canvas.workspace.theme, style: canvas.workspace.appearance)
        statusBar.isHidden = !collection.statusBarVisible

        sideScroll.translatesAutoresizingMaskIntoConstraints = false
        sideScroll.drawsBackground = false
        sideScroll.hasVerticalScroller = true
        sideScroll.autohidesScrollers = true
        sideScroll.scrollerStyle = .overlay
        sideScroll.borderType = .noBorder
        sideScroll.documentView = sidebar
        sideContainer.addSubview(sideScroll)
        sidebar.widthAnchor.constraint(equalTo: sideScroll.widthAnchor).isActive = true

        let sideWidth = sideContainer.widthAnchor.constraint(equalToConstant: collection.sidebarVisible ? 218 : 0)
        sideWidthConstraint = sideWidth
        let sbHeight = statusBar.heightAnchor.constraint(
            equalToConstant: collection.statusBarVisible ? StatusBarView.height : 0)
        statusBarHeightConstraint = sbHeight
        NSLayoutConstraint.activate([
            sideContainer.topAnchor.constraint(equalTo: content.topAnchor),
            sideContainer.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sideContainer.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sideWidth,

            // 无标题栏窗口：顶部预留 36pt 给系统红黄绿按钮，避免遮挡内容
            sideScroll.topAnchor.constraint(equalTo: sideContainer.topAnchor, constant: 36),
            sideScroll.leadingAnchor.constraint(equalTo: sideContainer.leadingAnchor),
            sideScroll.trailingAnchor.constraint(equalTo: sideContainer.trailingAnchor),
            sideScroll.bottomAnchor.constraint(equalTo: sideContainer.bottomAnchor),

            toolbar.topAnchor.constraint(equalTo: content.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: sideContainer.trailingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            // 与 Trellis 一致：按钮栏紧贴窗口顶端，画布紧接其下，不留大片空白
            toolbar.heightAnchor.constraint(equalToConstant: 48),

            canvas.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: sideContainer.trailingAnchor),
            canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            // 状态栏只铺在画布下方，不占用左侧边栏底部
            statusBar.leadingAnchor.constraint(equalTo: sideContainer.trailingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sbHeight
        ])
        buildToolbar()
        buildSearchResults()
        buildShortcutOverlay()
        canvas.searchResultsOverlay = searchResults
        canvas.shortcutOverlayView = shortcutOverlay
        setupNotesDrawer(in: content)
        applySidebarVisibility()
    }

    /// 右侧浮动便签抽屉：默认隐藏，不参与画布约束，不影响卡片排布
    private func setupNotesDrawer(in content: NSView) {
        let drawer = CardNotesDrawer()
        drawer.translatesAutoresizingMaskIntoConstraints = false
        drawer.isHidden = true
        content.addSubview(drawer)
        NSLayoutConstraint.activate([
            drawer.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            drawer.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            drawer.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            drawer.widthAnchor.constraint(equalToConstant: 360)
        ])
        drawer.onClose = { [weak self] in self?.setCardNotesDrawer(visible: false) }
        drawer.onLocate = { [weak self] key in
            guard let self = self else { return }
            self.window?.makeKeyAndOrderFront(nil)
            self.canvas.locateCardNote(key: key)
            self.refreshSidebar()
        }
        drawer.onUpdateNote = { [weak self] key, text, colorHex in
            self?.canvas.updateCardNote(key: key, text: text, colorHex: colorHex)
        }
        drawer.onClearNote = { [weak self] key in
            guard let self = self else { return }
            self.canvas.updateCardNote(key: key, text: "", colorHex: "")
            self.refreshSidebar()
        }
        drawer.onClearInvalid = { [weak self] in
            guard let self = self else { return }
            self.canvas.clearInvalidCardNotes()
            self.refreshSidebar()
        }
        drawer.onEditingEnded = { [weak self] in
            // 延后一拍重载，避免点击定位/清除按钮时同步重建行导致按钮动作丢失
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.refreshSidebar()
                if self.isCardNotesDrawerOpen { self.reloadNotesDrawer(force: false) }
            }
        }
        notesDrawer = drawer
    }

    @objc private func toggleCardNotesDrawer() {
        setCardNotesDrawer(visible: !isCardNotesDrawerOpen)
    }

    private func setCardNotesDrawer(visible: Bool) {
        guard let drawer = notesDrawer, visible != isCardNotesDrawerOpen else {
            if visible { reloadNotesDrawer(force: true) }
            return
        }
        isCardNotesDrawerOpen = visible
        canvas.trailingOverlayInset = visible ? 360 : 0
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if visible {
            drawer.isHidden = false
            reloadNotesDrawer(force: true)
            drawer.layer?.removeAnimation(forKey: "drawerSlideIn")
            if reduceMotion {
                drawer.alphaValue = 1
            } else {
                drawer.alphaValue = 0
                let slide = CABasicAnimation(keyPath: "transform.translation.x")
                slide.fromValue = 26
                slide.toValue = 0
                slide.duration = 0.2
                slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
                drawer.layer?.add(slide, forKey: "drawerSlideIn")
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    drawer.animator().alphaValue = 1
                }
            }
        } else {
            drawer.endEditing()
            if reduceMotion {
                drawer.alphaValue = 1
                drawer.isHidden = true
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.14
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    drawer.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    guard let self = self, !self.isCardNotesDrawerOpen else { return }
                    self.notesDrawer?.isHidden = true
                    self.notesDrawer?.alphaValue = 1
                })
            }
        }
        refreshSidebar()
    }

    private func reloadNotesDrawer(force: Bool) {
        guard let drawer = notesDrawer, isCardNotesDrawerOpen else { return }
        if !force && drawer.isEditingText { return }
        let c = Formatters.colorForTheme(canvas.workspace.theme, style: canvas.workspace.appearance)
        drawer.reload(entries: canvas.cardNoteEntries(),
                      colors: c,
                      invalidCount: canvas.invalidCardNoteCount())
    }

    /// 统一图标按钮：无边框，使用 SF Symbols 渲染
    private func makeIconButton(_ symbol: String, action: Selector, toolTip: String,
                                isToggle: Bool = false, width: CGFloat = 26) -> NSButton {
        let btn = HoldButton()
        btn.title = ""
        btn.setButtonType(isToggle ? .toggle : .momentaryPushIn)
        btn.bezelStyle = .inline
        btn.isBordered = false
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            btn.image = img.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14.5, weight: .regular))
            btn.imageScaling = .scaleProportionallyDown
        }
        btn.contentTintColor = .secondaryLabelColor
        btn.toolTip = toolTip
        btn.target = self
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.widthAnchor.constraint(equalToConstant: width).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return btn
    }

    private func buildToolbar() {
        let brand = NSTextField(labelWithString: "枝格")
        brand.font = AppFonts.font(16, weight: .semibold)
        brand.textColor = Palette.color(0)
        brand.translatesAutoresizingMaskIntoConstraints = false

        sidebarBtn.setButtonType(.toggle)
        sidebarBtn.bezelStyle = .inline
        sidebarBtn.isBordered = false
        sidebarBtn.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .regular))
        sidebarBtn.imageScaling = .scaleProportionallyDown
        sidebarBtn.contentTintColor = .secondaryLabelColor
        sidebarBtn.target = self
        sidebarBtn.action = #selector(toggleSidebar)
        sidebarBtn.translatesAutoresizingMaskIntoConstraints = false
        sidebarBtn.widthAnchor.constraint(equalToConstant: 26).isActive = true
        sidebarBtn.heightAnchor.constraint(equalToConstant: 26).isActive = true
        sidebarBtn.toolTip = "显示或隐藏左侧面板（⌘\\）".localized

        func separator() -> NSView {
            let v = NSView()
            v.wantsLayer = true
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalToConstant: 1).isActive = true
            v.heightAnchor.constraint(equalToConstant: 18).isActive = true
            toolbarSeparators.append(v)
            return v
        }

        openFolderBtn = makeIconButton("folder.badge.plus", action: #selector(showOpenMenu),
                                       toolTip: "打开文件夹或指定路径…".localized)
        remoteBtn = makeIconButton("server.rack", action: #selector(showRemoteMenu),
                                   toolTip: "连接远程服务器…".localized)
        collectionBtn = makeIconButton("square.stack.3d.up.badge.plus", action: #selector(createQuickCollection),
                                       toolTip: "新建虚拟选集".localized)
        if collectionBtn.image == nil {
            collectionBtn.image = NSImage(systemSymbolName: "square.stack",
                                          accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14.5, weight: .regular))
        }
        layoutBtn = makeIconButton("arrow.triangle.branch", action: #selector(showLayoutMenu),
                                   toolTip: "排布方式".localized)
        tidyBtn = makeIconButton("square.grid.2x2", action: #selector(tidyCards),
                                 toolTip: "一键整理画布".localized)
        selectionModeBtn = makeIconButton("rectangle.dashed", action: #selector(toggleSelectionMode),
                                          toolTip: "框选多张卡片（或按住 Shift 在空白处拖动）".localized, isToggle: true)
        hiddenFilesBtn = makeIconButton("eye.slash", action: #selector(toggleHiddenFiles),
                                        toolTip: "显示隐藏文件（⌘.）".localized, isToggle: true)
        snapshotBtn = makeIconButton("camera", action: #selector(showSnapshotMenu),
                                     toolTip: "画布快照：保存或恢复".localized)
        undoBtn = makeIconButton("arrow.uturn.backward", action: #selector(undoFileOperation),
                                 toolTip: "撤销（⌘Z）".localized)
        if let hold = undoBtn as? HoldButton {
            hold.onLongPress = { [weak self] in self?.showUndoHistory() }
        }
        redoBtn = makeIconButton("arrow.uturn.forward", action: #selector(redoFileOperation),
                                 toolTip: "重做（⇧⌘Z）".localized)

        searchBtn = makeIconButton("magnifyingglass", action: #selector(focusSearch),
                                   toolTip: "搜索文件…（⇧⌘F）".localized)
        searchField.placeholderString = "搜索文件…（回车检索，⇧⌘F）".localized
        searchField.font = AppFonts.font(12)
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(runSearchFromField)

        zoomOutBtn = makeIconButton("minus.magnifyingglass", action: #selector(zoomOut), toolTip: "缩小画布（⌘－）".localized)
        zoomLabel.font = .systemFont(ofSize: 11.5)
        zoomLabel.alignment = .center
        zoomLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true
        zoomLabel.textColor = .secondaryLabelColor
        zoomInBtn = makeIconButton("plus.magnifyingglass", action: #selector(zoomIn), toolTip: "放大画布（⌘＋）".localized)
        fitBtn = makeIconButton("viewfinder", action: #selector(fitCanvas), toolTip: "适配全部节点（⌘0）".localized)
        settingsBtn = makeIconButton("gearshape", action: #selector(showSettings),
                                     toolTip: "设置…（⌘,）".localized)
        helpBtn = makeIconButton("questionmark.circle", action: #selector(toggleShortcuts),
                                 toolTip: "快捷键一览（按住 Control）".localized)

        // 按「导航 → 打开与连接 → 编辑历史 → 视图与排布 → 工具 | 搜索与画布视图 → 设置」分组
        let stack = NSStackView(views: [
            brand, sidebarBtn,
            separator(),
            openFolderBtn, remoteBtn, collectionBtn,
            separator(),
            undoBtn, redoBtn,
            separator(),
            hiddenFilesBtn, selectionModeBtn, layoutBtn, tidyBtn, snapshotBtn,
            NSView(),
            searchBtn,
            separator(),
            zoomOutBtn, zoomLabel, zoomInBtn, fitBtn,
            separator(),
            settingsBtn, helpBtn
        ])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        toolbar.addSubview(stack)
        let stackLeading = stack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 14)
        toolbarLeadingConstraint = stackLeading
        NSLayoutConstraint.activate([
            stackLeading,
            stack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -14),
            // 垂直居中于 48pt 顶栏，与左侧红绿灯处于同一水平线
            stack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor)
        ])
        toolbar.wantsLayer = true

        toolbarDivider.wantsLayer = true
        toolbarDivider.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarDivider)
        NSLayoutConstraint.activate([
            toolbarDivider.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            toolbarDivider.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            toolbarDivider.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),
            toolbarDivider.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    private func buildSearchResults() {
        searchResults.isHidden = true
        searchResults.wantsLayer = true
        searchResults.layer?.cornerRadius = 10
        searchResults.layer?.borderWidth = 1
        searchResults.layer?.borderColor = NSColor.separatorColor.cgColor
        searchResults.translatesAutoresizingMaskIntoConstraints = true
        canvas.addSubview(searchResults)

        searchHeader.wantsLayer = true
        searchResults.addSubview(searchHeader)
        searchHeader.addSubview(searchField)

        searchScopeControl.font = AppFonts.font(11.5)
        searchScopeControl.selectedSegment = FileSearchScope.allCases.firstIndex(of: searchScope) ?? 0
        searchScopeControl.target = self
        searchScopeControl.action = #selector(searchScopeChanged)
        for (i, scope) in FileSearchScope.allCases.enumerated() {
            searchScopeControl.setWidth(scope == .wholeDisk ? 124 : (scope == .openCards ? 104 : 84), forSegment: i)
        }
        searchHeader.addSubview(searchScopeControl)

        searchContentBtn.setButtonType(.toggle)
        searchContentBtn.bezelStyle = .inline
        searchContentBtn.isBordered = false
        searchContentBtn.image = NSImage(systemSymbolName: "doc.text.magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        searchContentBtn.imageScaling = .scaleProportionallyDown
        searchContentBtn.state = .off
        searchContentBtn.toolTip = "含内容检索".localized
        searchContentBtn.target = self
        searchContentBtn.action = #selector(toggleSearchContent)
        searchHeader.addSubview(searchContentBtn)

        searchPinBtn.setButtonType(.momentaryPushIn)
        searchPinBtn.bezelStyle = .inline
        searchPinBtn.isBordered = false
        searchPinBtn.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        searchPinBtn.imageScaling = .scaleProportionallyDown
        searchPinBtn.toolTip = "将当前检索结果固定为画布上的独立卡片".localized
        searchPinBtn.target = self
        searchPinBtn.action = #selector(pinSearchResults)
        searchHeader.addSubview(searchPinBtn)

        searchStatusLabel.font = AppFonts.font(11)
        searchStatusLabel.alignment = .right
        searchStatusLabel.lineBreakMode = .byTruncatingMiddle
        searchHeader.addSubview(searchStatusLabel)

        searchCloseBtn.bezelStyle = .inline
        searchCloseBtn.isBordered = false
        searchCloseBtn.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .medium))
        searchCloseBtn.imageScaling = .scaleProportionallyDown
        searchCloseBtn.contentTintColor = .secondaryLabelColor
        searchCloseBtn.toolTip = "关闭检索结果".localized
        searchCloseBtn.target = self
        searchCloseBtn.action = #selector(closeSearchPanel)
        searchHeader.addSubview(searchCloseBtn)

        searchScroll.drawsBackground = false
        searchScroll.hasVerticalScroller = true
        searchScroll.autohidesScrollers = true
        searchScroll.borderType = .noBorder
        searchScroll.documentView = searchTableView
        searchResults.addSubview(searchScroll)

        searchTableView.headerView = nil
        searchTableView.rowHeight = 34
        searchTableView.intercellSpacing = NSSize(width: 0, height: 0)
        searchTableView.selectionHighlightStyle = .none
        searchTableView.dataSource = self
        searchTableView.delegate = self
        searchTableView.target = self
        searchTableView.doubleAction = #selector(openSelectedSearchHit)
        searchTableView.onCommand = { [weak self] action in
            switch action {
            case .open: self?.openSelectedSearchHit()
            case .quickLook: self?.quickLookSelectedSearchHit()
            case .revealInCanvas: self?.revealSearchHitParentInCanvas()
            case .close: self?.closeSearchPanel()
            }
        }
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "hit"))
        col.width = 760
        searchTableView.addTableColumn(col)
    }

    private func buildShortcutOverlay() {
        shortcutOverlay.isHidden = true
        shortcutOverlay.wantsLayer = true
        shortcutOverlay.layer?.cornerRadius = 14
        shortcutOverlay.layer?.backgroundColor = NSColor(srgbRed: 0.12, green: 0.125, blue: 0.135, alpha: 0.92).cgColor
        shortcutOverlay.layer?.borderWidth = 1
        shortcutOverlay.layer?.borderColor = NSColor(white: 1, alpha: 0.12).cgColor
        shortcutOverlay.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(shortcutOverlay)

        let title = NSTextField(labelWithString: "快捷键一览".localized)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false

        let items = [
            ("⇧⌘ R", "重命名当前工作区（也可在侧栏双击或右键工作区）".localized),
            ("⌘ O", "打开文件夹到画布".localized),
            ("⌘ Z / ⇧⌘ Z", "撤销 / 重做文件操作（移动、复制、新建、重命名、移到废纸篓）".localized),
            ("⇧⌘ P", "命令面板：搜索并直达各项功能".localized),
            ("⇧ 拖动空白处 / 工具栏框选按钮".localized, "框选多张卡片；⌘A 全选，Delete 关闭所选，Esc 取消选择".localized),
            ("卡片标题栏右键".localized, "批量最小化、关闭、改分支色；一键整理画布".localized),
            ("⇧⌘ F", "聚焦文件搜索（当前卡片 / 已打开目录 / 全盘 Spotlight）".localized),
            ("搜索语法".localized, "ext:pdf  kind:image  size:>10mb  dm:7d  -关键词".localized),
            ("搜索结果右键 / ⌥回车".localized, "在画布中显示所在目录并选中该行".localized),
            ("导线上的「展开 N 层」胶囊".localized, "展开祖先卡与当前卡之间的全部目录层级".localized),
            ("工具栏「新建虚拟选集」".localized, "在空白处直接建立选集卡，默认依次命名「选集1、选集2…」；双击选集名或右键卡片可改名".localized),
            ("文件右键「加入选集 ▸」".localized, "把跨目录文件登记为路径引用，不移动、不复制原文件".localized),
            ("⌘ 1 / 2 / 3 / 4", "向右 / 向下 / 星形 / 手动排布".localized),
            ("⌘ 0", "缩放至适合全部节点".localized),
            ("⌘ ＋ / －", "放大 / 缩小画布".localized),
            ("滚轮 / 触控板".localized, "平移画布；捏合或 ⌘ 滚轮缩放".localized),
            ("拖动卡片标题栏".localized, "手动移动节点（自动切换手动排布）".localized),
            ("拖动卡片右下角".localized, "自由调节卡片宽高（手动调整后该卡不再自动适配高度，可在「显示 → 自动调整卡片高度」统一恢复）".localized),
            ("拖动文件到节点".localized, "移动文件；按住 ⌥ 复制".localized),
            ("双击文件夹 / 文件".localized, "展开为新分支 / 默认打开；压缩包在卡片中浏览".localized),
            ("回车 / F2（选中文件）".localized, "按回车就地重命名".localized),
            ("空格（选中文件）".localized, "Quick Look 快速查看，再按空格或 Esc 关闭".localized),
            ("⌘ , 或工具栏「设置」".localized, "主题、卡片样式、配色、底纹、画布背景色、字号与侧栏项目".localized),
            ("卡片右上角筛选按钮".localized, "按扩展名、文件夹或类别筛选，支持按名称筛选".localized),
            ("拖动表头列分隔线".localized, "调整 Name / Size / Date Modified 列宽".localized),
            ("文件右键菜单".localized, "打开方式、压缩 / 解压缩、在此处打开终端".localized),
            ("⌘ \\", "显示或隐藏左侧面板".localized),
            ("设置 → 侧栏 / 侧栏右键".localized, "编辑侧栏项目、添加或删除自定义收藏（也可悬停收藏行点 ✕）".localized),
            ("侧栏「⏏」按钮".localized, "退出已挂载的 U 盘或 DMG 安装包".localized),
            ("按住 Control".localized, "显示或隐藏本表".localized)
        ]
        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.columnSpacing = 18
        grid.rowSpacing = 7
        for (key, desc) in items {
            let k = NSTextField(wrappingLabelWithString: key)
            k.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
            k.textColor = NSColor(srgbRed: 0.78, green: 0.66, blue: 0.56, alpha: 1)
            k.maximumNumberOfLines = 0
            k.lineBreakMode = .byWordWrapping
            k.widthAnchor.constraint(equalToConstant: 268).isActive = true
            let d = NSTextField(wrappingLabelWithString: desc)
            d.font = .systemFont(ofSize: 12)
            d.textColor = NSColor(white: 0.88, alpha: 1)
            d.maximumNumberOfLines = 0
            d.lineBreakMode = .byWordWrapping
            d.preferredMaxLayoutWidth = 560
            d.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            grid.addRow(with: [k, d])
        }

        let box = NSStackView(views: [title, grid])
        box.orientation = .vertical
        box.alignment = .leading
        box.spacing = 14
        box.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(box)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = container
        shortcutOverlay.addSubview(scroll)

        let widthConstraint = shortcutOverlay.widthAnchor.constraint(equalToConstant: 900)
        widthConstraint.priority = .defaultHigh
        let heightConstraint = shortcutOverlay.heightAnchor.constraint(equalToConstant: 760)
        heightConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: shortcutOverlay.topAnchor, constant: 20),
            scroll.leadingAnchor.constraint(equalTo: shortcutOverlay.leadingAnchor, constant: 24),
            scroll.trailingAnchor.constraint(equalTo: shortcutOverlay.trailingAnchor, constant: -24),
            scroll.bottomAnchor.constraint(equalTo: shortcutOverlay.bottomAnchor, constant: -20),
            container.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            container.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
            box.topAnchor.constraint(equalTo: container.topAnchor),
            box.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            grid.widthAnchor.constraint(equalTo: box.widthAnchor),
            shortcutOverlay.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            shortcutOverlay.centerYAnchor.constraint(equalTo: canvas.centerYAnchor),
            widthConstraint,
            heightConstraint,
            shortcutOverlay.widthAnchor.constraint(lessThanOrEqualTo: canvas.widthAnchor, constant: -32),
            shortcutOverlay.heightAnchor.constraint(lessThanOrEqualTo: canvas.heightAnchor, constant: -32)
        ])
    }

    private func setupShortcutMonitor() {
        controlMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.shortcutOverlay.isHidden = !event.modifierFlags.contains(.control)
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.window?.isKeyWindow == true, !self.isTextEditingActive else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == .command && event.charactersIgnoringModifiers?.lowercased() == "a" {
                self.canvas.selectAllCards()
                return nil
            }
            if event.keyCode == 51 || event.keyCode == 117 {
                if self.canvas.hasCardSelection {
                    self.canvas.closeSelectedCards()
                    return nil
                }
            }
            if event.keyCode == 53 {
                if self.canvas.isSelectionMode {
                    self.canvas.toggleSelectionMode()
                    self.syncSelectionModeControl()
                    return nil
                }
                if self.canvas.hasCardSelection {
                    self.canvas.clearCardSelection()
                    return nil
                }
            }
            return event
        }
    }

    private func setupAppearanceMonitor() {
        appearanceObserver = DistributedNotificationCenter.default.addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.canvas.workspace.theme == .system else { return }
                self.canvas.applyAppearance()
                self.syncControls()
                self.refreshSidebar()
            }
        }
    }

    /// U 盘、DMG 安装包等卷挂载或卸载时实时更新侧栏
    private func setupVolumeMonitor() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            volumeObservers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshSidebar()
            })
        }
    }

    private func syncControls() {
        zoomLabel.stringValue = "\(Int(canvas.workspace.zoom * 100))%"
        zoomLabel.font = AppFonts.font(11.5)
        let theme = canvas.workspace.theme
        let isDark = theme.resolvedIsDark
        let c = Formatters.colorForTheme(theme, style: canvas.workspace.appearance)
        sidebarBtn.state = collection.sidebarVisible ? .on : .off
        sidebarBtn.contentTintColor = collection.sidebarVisible ? Palette.color(0) : c.primary
        for btn in [openFolderBtn, remoteBtn, layoutBtn, tidyBtn, selectionModeBtn, snapshotBtn,
                    undoBtn, redoBtn, searchBtn, zoomOutBtn, zoomInBtn, fitBtn, settingsBtn, helpBtn] {
            btn.contentTintColor = c.primary
        }
        for sep in toolbarSeparators { sep.layer?.backgroundColor = c.separator.cgColor }
        syncSelectionModeControl()
        let hiddenOn = collection.showsHiddenFiles
        hiddenFilesBtn.state = hiddenOn ? .on : .off
        hiddenFilesBtn.image = NSImage(systemSymbolName: hiddenOn ? "eye" : "eye.slash", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14.5, weight: .regular))
        hiddenFilesBtn.toolTip = (hiddenOn ? "隐藏隐藏文件（⌘.）" : "显示隐藏文件（⌘.）").localized
        hiddenFilesBtn.contentTintColor = hiddenOn ? Palette.color(0) : c.primary
        for btn in [searchPinBtn, searchCloseBtn] {
            btn.contentTintColor = c.primary
        }
        searchContentBtn.contentTintColor = includeSearchContent ? Palette.color(0) : c.primary
        sidebarMenuItem?.title = collection.sidebarVisible ? "隐藏左侧面板".localized : "显示左侧面板".localized
        hiddenFilesMenuItem?.state = collection.showsHiddenFiles ? .on : .off
        autoCardHeightMenuItem?.state = collection.autoCardHeight ? .on : .off
        window?.appearance = theme == .system ? nil : NSAppearance(named: isDark ? .darkAqua : .aqua)
        ZhigeThemeSync.windowAppearance = window?.appearance
        if lastSyncedDarkAppearance != isDark {
            lastSyncedDarkAppearance = isDark
            NotificationCenter.default.post(name: .zhigeThemeDidChange, object: nil)
        }
        toolbar.layer?.backgroundColor = c.cardHeader.cgColor
        toolbarDivider.layer?.backgroundColor = c.separator.cgColor
        sideContainer.fillColor = c.sidebar
        sideContainer.needsDisplay = true
        sidebar.colors = c
        if statusBar.colors != c { statusBar.colors = c }
        statusBar.refresh()
        statusBarMenuItem?.state = collection.statusBarVisible ? .on : .off
        searchResults.layer?.backgroundColor = c.card.cgColor
        searchResults.layer?.borderColor = Palette.color(0).withAlphaComponent(0.55).cgColor
        searchHeader.layer?.backgroundColor = c.cardHeader.cgColor
        searchStatusLabel.textColor = c.secondary
        searchTableView.reloadData()
        updateStatusBar()
    }

    // MARK: - 侧边栏数据

    private func refreshSidebar() {
        let c = Formatters.colorForTheme(canvas.workspace.theme, style: canvas.workspace.appearance)
        if sidebar.colors != c { sidebar.colors = c }
        RemoteConnectionManager.shared.updateConfiguredConnections(collection.remoteConnections)
        let home = NSHomeDirectory()
        let show = collection.sidebarItems
        let allowFinder = canvas.workspace.allowFinderColors
        FinderColors.enabled = allowFinder
        var rows: [SidebarRow] = []

        if show["workspaces"] {
            rows.append(.section("工作区".localized))
            for (idx, ws) in collection.workspaces.enumerated() {
                rows.append(.workspace(idx, ws.name, idx == collection.activeIndex))
            }
            rows.append(.newWorkspace)
        }

        if show["folderViews"] {
            rows.append(.section("文件夹视图".localized))
            for node in canvas.workspace.nodes {
                rows.append(.folderView(node, node.id == activeNodeID))
            }
            rows.append(.newFolderView)
        }

        if show["shared"] {
            rows.append(.section("共享".localized))
            rows.append(.shared)
        }

        if show["favorites"] {
            var group: [SidebarRow] = []
            if show["recents"] {
                group.append(.favorite("最近使用".localized, canvas.workspace.recents.first ?? home, nil, "clock", false))
            }
            let common: [(String, String, String, String)] = [
                ("家目录".localized, home, "house", "favHome"),
                ("桌面".localized, home + "/Desktop", "desktopcomputer", "favDesktop"),
                ("文稿".localized, home + "/Documents", "doc", "favDocuments"),
                ("下载".localized, home + "/Downloads", "arrow.down.circle.fill", "favDownloads"),
                ("图片".localized, home + "/Pictures", "photo.fill", "favPictures"),
                ("影片".localized, home + "/Movies", "film", "favMovies"),
                ("音乐".localized, home + "/Music", "music.note", "favMusic"),
                ("应用程序".localized, "/Applications", "square.grid.2x2", "favApplications")
            ]
            for (title, path, sym, key) in common
                where show[key] && FileManager.default.fileExists(atPath: path) {
                let opened = canvas.workspace.nodes.first(where: { $0.path == path })?.id
                group.append(.favorite(title, path, opened, sym, false))
            }
            if show["customFavorites"] {
                for path in canvas.workspace.favorites {
                    let opened = canvas.workspace.nodes.first(where: { $0.path == path })?.id
                    group.append(.favorite((path as NSString).lastPathComponent, path, opened, "folder.fill", true))
                }
            }
            if !group.isEmpty {
                rows.append(.section("收藏".localized))
                rows.append(contentsOf: group)
            }
        }

        // 选集分区仅负责「找到选集」：尚无选集时收起，避免空界面噪声
        if show["collections"], !canvas.workspace.collections.isEmpty {
            rows.append(.collectionSection)
            for col in canvas.workspace.collections {
                rows.append(.collection(col.id, col.name, col.items.count))
            }
        }

        if show["locations"] {
            var group: [SidebarRow] = []
            let cloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
            if show["locICloud"] && FileManager.default.fileExists(atPath: cloud) {
                group.append(.locations("iCloud 云盘".localized, cloud, "icloud"))
            }
            if show["locHome"] { group.append(.locations("家目录".localized, home, "house")) }
            if show["locDisks"] {
                group.append(.locations("Macintosh HD", "/", "internaldrive"))
                if let volumes = try? FileManager.default.contentsOfDirectory(atPath: "/Volumes") {
                    for v in volumes where v != "Macintosh HD" && !v.hasPrefix(".") {
                        if v == "Recovery" && !show["locRecovery"] { continue }
                        let p = "/Volumes/" + v
                        var isDir: ObjCBool = false
                        if FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue {
                            group.append(.ejectableVolume(v, p, "externaldrive"))
                        }
                    }
                }
            }
            if show["locTrash"] { group.append(.trash) }
            if !group.isEmpty {
                rows.append(.section("位置".localized))
                rows.append(contentsOf: group)
            }
        }

        if show["remoteServers"] {
            rows.append(.section("远程服务器".localized))
            for conn in collection.remoteConnections {
                let session = RemoteConnectionManager.shared.session(for: conn.id)
                    ?? RemoteSession(state: .disconnected, localPath: conn.localPath)
                rows.append(.remoteConnection(conn, session))
            }
            rows.append(.newRemoteConnection)
        }

        if show["tags"] {
            rows.append(.section("标签".localized))
            rows.append(.finderColorsToggle(allowFinder))
            if allowFinder {
                for (name, color) in FinderColors.definedTags {
                    rows.append(.finderTag(name, color))
                }
            }
            rows.append(.allTags)
            rows.append(.cardNotes(canvas.workspace.cardNotes.count, isCardNotesDrawerOpen))
        }

        sidebar.refresh(rows: rows, activeWorkspaceIndex: collection.activeIndex,
                        activeNodeID: activeNodeID, activeCollectionID: activeCollectionID)
        syncSidebarScroller()
        DispatchQueue.main.async { [weak self] in self?.syncSidebarScroller() }
        cardNotesMenuItem?.state = isCardNotesDrawerOpen ? .on : .off
        reloadNotesDrawer(force: false)
    }

    /// 内容足以滚动时才显示侧栏滚动条，并清除不再需要滚动时的残留偏移
    private func syncSidebarScroller() {
        let clip = sideScroll.contentView
        let needsScroll = sidebar.frame.height > clip.bounds.height + 1
        if !needsScroll && clip.bounds.origin != .zero {
            clip.setBoundsOrigin(.zero)
        }
        sideScroll.reflectScrolledClipView(clip)
        sideScroll.verticalScroller?.isHidden = !needsScroll
    }

    // MARK: - SidebarDelegate

    func sidebarDidSelectWorkspace(_ index: Int) {
        guard index != collection.activeIndex, index < collection.workspaces.count else { return }
        UndoStack.shared.removeEntries(boundTo: canvas.workspace.id)
        collection.workspaces[collection.activeIndex] = canvas.workspace
        collection.activeIndex = index
        activeNodeID = nil
        activeCollectionID = nil
        canvas.replaceWorkspace(collection.workspaces[index])
        Store.shared.saveCollection(collection)
        syncControls()
        refreshSidebar()
    }

    func sidebarDidCreateWorkspace() {
        UndoStack.shared.removeEntries(boundTo: canvas.workspace.id)
        collection.workspaces[collection.activeIndex] = canvas.workspace
        var ws = Workspace()
        ws.name = "Workspace \(collection.workspaces.count + 1)"
        ws.nodes = [CanvasNode(path: NSHomeDirectory(), x: 80, y: 120, colorIndex: 0, parentID: nil)]
        collection.workspaces.append(ws)
        collection.activeIndex = collection.workspaces.count - 1
        activeNodeID = nil
        activeCollectionID = nil
        canvas.replaceWorkspace(ws)
        Store.shared.saveCollection(collection)
        syncControls()
        refreshSidebar()
    }

    func sidebarDidCloseWorkspace(_ index: Int) {
        guard collection.workspaces.count > 1, index < collection.workspaces.count else { return }
        UndoStack.shared.removeEntries(boundTo: collection.workspaces[index].id)
        collection.workspaces.remove(at: index)
        if index < collection.activeIndex { collection.activeIndex -= 1 }
        else if index == collection.activeIndex { collection.activeIndex = max(0, index - 1) }
        activeNodeID = nil
        canvas.replaceWorkspace(collection.workspaces[collection.activeIndex])
        Store.shared.saveCollection(collection)
        syncControls()
        refreshSidebar()
    }

    func sidebarDidOpenFolder(_ path: String) {
        let node = canvas.addNode(at: path, parentID: nil)
        activeNodeID = node.id
        recordRecent(path)
        syncControls()
        refreshSidebar()
    }

    func sidebarDidFocusNode(_ id: UUID) {
        activeNodeID = id
        activeCollectionID = nil
        canvas.focus(on: id)
        refreshSidebar()
    }

    func sidebarDidSelectCollection(_ id: UUID) {
        activeCollectionID = id
        activeNodeID = nil
        canvas.focusCollection(id: id)
        refreshSidebar()
    }

    func sidebarDidCreateCollection() {
        canvas.createQuickCollection()
    }

    func sidebarDidToggleCardNotes() {
        setCardNotesDrawer(visible: !isCardNotesDrawerOpen)
    }

    func sidebarDidCloseNode(_ id: UUID) {
        canvas.removeNode(id)
        if activeNodeID == id { activeNodeID = nil }
        refreshSidebar()
    }

    func sidebarDidToggleFinderColors() {
        canvas.workspace.allowFinderColors.toggle()
        FinderColors.enabled = canvas.workspace.allowFinderColors
        canvas.applyFinderColors()
        persist()
        refreshSidebar()
    }

    func sidebarDidSelectFinderTag(_ name: String) {
        _ = canvas.addSearchCard(query: "tag:\(name)", scope: FileSearchScope.wholeDisk.rawValue,
                                 roots: [], includeContent: false, pinned: true)
    }

    func sidebarDidOpenAllTags() {
        let menu = NSMenu(title: "All Tags")
        for (name, color) in FinderColors.definedTags {
            let item = NSMenuItem(title: name, action: #selector(selectFinderTag(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = name
            let dot = NSImage(size: NSSize(width: 12, height: 12))
            dot.lockFocus()
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: 10, height: 10)).fill()
            dot.unlockFocus()
            item.image = dot
            menu.addItem(item)
        }
        if menu.items.isEmpty {
            menu.addItem(withTitle: "无可用标签".localized, action: nil, keyEquivalent: "")
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func selectFinderTag(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        sidebarDidSelectFinderTag(name)
    }

    func sidebarDidOpenTrash() {
        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
    }

    /// 退出已挂载的 U 盘或 DMG 安装包
    func sidebarDidEjectVolume(_ path: String) {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        let confirm = NSAlert()
        confirm.messageText = L10n.fmt("退出“%@”？", String(name))
        confirm.informativeText = "系统将卸载该卷，请先保存其中的文件。".localized
        confirm.addButton(withTitle: "退出".localized)
        confirm.addButton(withTitle: "取消".localized)
        guard let win = window else { return }
        confirm.beginSheetModal(for: win) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                } catch {
                    DispatchQueue.main.async {
                        let failure = NSAlert()
                        failure.messageText = L10n.fmt("无法退出“%@”", String(name))
                        failure.informativeText = error.localizedDescription
                        failure.addButton(withTitle: "好".localized)
                        failure.beginSheetModal(for: win) { _ in }
                    }
                }
                DispatchQueue.main.async { [weak self] in self?.refreshSidebar() }
            }
        }
    }

    func sidebarDidRequestRenameWorkspace(_ index: Int) {
        guard index >= 0, index < collection.workspaces.count else { return }
        collection.workspaces[collection.activeIndex] = canvas.workspace
        let current = collection.workspaces[index].name
        let alert = NSAlert()
        alert.messageText = "重命名工作区".localized
        alert.informativeText = "工作区名称用于侧栏显示，不会改动磁盘上的文件。".localized
        alert.addButton(withTitle: "确定".localized)
        alert.addButton(withTitle: "取消".localized)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = current
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        sidebarDidRenameWorkspace(index, to: field.stringValue)
    }

    func sidebarDidRenameWorkspace(_ index: Int, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, index >= 0, index < collection.workspaces.count else { return }
        collection.workspaces[collection.activeIndex] = canvas.workspace
        guard trimmed != collection.workspaces[index].name else { return }
        collection.workspaces[index].name = trimmed
        if index == collection.activeIndex { canvas.workspace.name = trimmed }
        persist()
    }

    func sidebarDidRequestItemSettings() {
        SettingsWindowController.shared.show(tab: .sidebar)
    }

    func sidebarDidDeleteFavorite(_ path: String) {
        removeFavorite(path)
    }

    /// 从收藏列表移除（不触碰磁盘上的文件）
    func removeFavorite(_ path: String) {
        guard canvas.workspace.favorites.contains(path) else { return }
        canvas.workspace.favorites.removeAll { $0 == path }
        persist()
        SettingsWindowController.shared.refreshIfVisible()
    }

    private func recordRecent(_ path: String) {
        canvas.workspace.recents.removeAll { $0 == path }
        canvas.workspace.recents.insert(path, at: 0)
        if canvas.workspace.recents.count > 12 { canvas.workspace.recents.removeLast() }
        persist()
    }

    // MARK: - 远程服务器连接

    func sidebarDidRequestRemoteConnection() {
        showRemoteConnectionWindow(editing: nil)
    }

    private func showRemoteConnectionWindow(editing: RemoteConnection?) {
        let wc = RemoteConnectionWindowController(editing: editing)
        wc.onConnected = { [weak self] conn in
            guard let self else { return }
            let idx = self.collection.remoteConnections.firstIndex(where: { $0.id == conn.id })
            if let idx { self.collection.remoteConnections[idx] = conn }
            else { self.collection.remoteConnections.append(conn) }
            self.persist()
            self.openRemoteRoot(conn)
        }
        remoteConnectionWC = wc
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func openRemoteRoot(_ conn: RemoteConnection) {
        let path = conn.localPath
        if let existing = canvas.workspace.nodes.first(where: { $0.path == path }) {
            sidebarDidFocusNode(existing.id)
        } else {
            sidebarDidOpenFolder(path)
        }
    }

    func sidebarDidSelectRemoteConnection(_ id: UUID) {
        guard let conn = collection.remoteConnections.first(where: { $0.id == id }) else { return }
        if RemoteConnectionManager.shared.isConnected(id) {
            openRemoteRoot(conn)
            return
        }
        RemoteConnectionManager.shared.connect(conn) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.openRemoteRoot(conn)
                case .failure(let failure):
                    let alert = NSAlert()
                    alert.messageText = L10n.fmt("无法连接“%@”", conn.name)
                    alert.informativeText = failure.message
                    alert.addButton(withTitle: "好".localized)
                    alert.runModal()
                }
            }
        }
    }

    func sidebarDidDisconnectRemoteConnection(_ id: UUID) {
        guard let conn = collection.remoteConnections.first(where: { $0.id == id }) else { return }
        let session = RemoteConnectionManager.shared.session(for: id)
        if session?.mode == .sftpMirror {
            let alert = NSAlert()
            alert.messageText = L10n.fmt("断开“%@”？", conn.name)
            alert.informativeText = "断开后本地镜像目录会保留；若此前有改动，请先在右键菜单中上传。".localized
            alert.addButton(withTitle: "断开".localized)
            alert.addButton(withTitle: "取消".localized)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        RemoteConnectionManager.shared.disconnect(conn)
    }

    func sidebarDidEditRemoteConnection(_ id: UUID) {
        guard let conn = collection.remoteConnections.first(where: { $0.id == id }) else { return }
        showRemoteConnectionWindow(editing: conn)
    }

    func sidebarDidDeleteRemoteConnection(_ id: UUID) {
        guard let conn = collection.remoteConnections.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L10n.fmt("删除连接“%@”？", conn.name)
        alert.informativeText = "仅移除保存的连接配置，不会删除服务器或本地缓存中的文件。".localized
        alert.addButton(withTitle: "删除".localized)
        alert.addButton(withTitle: "取消".localized)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        RemoteConnectionManager.shared.disconnect(conn)
        RemoteKeychain.deletePassword(for: id)
        collection.remoteConnections.removeAll { $0.id == id }
        persist()
    }

    func sidebarDidSyncRemoteConnection(_ id: UUID) {
        guard let conn = collection.remoteConnections.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L10n.fmt("上传本地更改到“%@”？", conn.name)
        alert.informativeText = "服务器目录将与本地镜像保持一致，本地已删除的文件也会在服务器上删除。".localized
        alert.addButton(withTitle: "上传".localized)
        alert.addButton(withTitle: "取消".localized)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        RemoteConnectionManager.shared.syncToServer(conn) { [weak self] result in
            guard let self else { return }
            self.showRemoteResult(result, success: "已将本地更改上传到服务器".localized)
        }
    }

    func sidebarDidPullRemoteConnection(_ id: UUID) {
        guard let conn = collection.remoteConnections.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L10n.fmt("从“%@”重新拉取？", conn.name)
        alert.informativeText = "本地镜像将与服务器保持一致，未上传的本地改动会被覆盖。".localized
        alert.addButton(withTitle: "拉取".localized)
        alert.addButton(withTitle: "取消".localized)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        RemoteConnectionManager.shared.pullFromServer(conn) { [weak self] result in
            guard let self else { return }
            self.showRemoteResult(result, success: "已从服务器拉取最新文件".localized)
        }
    }

    private func showRemoteResult(_ result: Result<Void, RemoteFailure>, success: String) {
        DispatchQueue.main.async {
        switch result {
        case .success:
            let alert = NSAlert()
            alert.messageText = success
            alert.addButton(withTitle: "好".localized)
            alert.runModal()
        case .failure(let failure):
            let alert = NSAlert()
            alert.messageText = "远程操作失败".localized
            alert.informativeText = failure.message
            alert.addButton(withTitle: "好".localized)
            alert.runModal()
        }
        }
    }

    @objc private func openRemoteConnectionDialog() {
        sidebarDidRequestRemoteConnection()
    }

    @objc private func showRemoteMenu(_ sender: NSButton) {
        let menu = NSMenu(title: "远程服务器".localized)
        for conn in collection.remoteConnections {
            let item = NSMenuItem(title: conn.name, action: #selector(selectRemoteFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = conn.id
            item.image = NSImage(systemSymbolName:
                RemoteConnectionManager.shared.isConnected(conn.id) ? "network" : "server.rack",
                accessibilityDescription: nil)
            menu.addItem(item)
        }
        if !collection.remoteConnections.isEmpty { menu.addItem(NSMenuItem.separator()) }
        let add = NSMenuItem(title: "连接远程服务器…".localized, action: #selector(openRemoteConnectionDialog), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height - 4), in: sender)
    }

    @objc private func selectRemoteFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        sidebarDidSelectRemoteConnection(id)
    }

    // MARK: - 菜单

    private func menuItem(_ title: String, _ action: Selector, _ key: String = "",
                          modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        return item
    }

    private func setupMenus() {
        let main = NSMenu()

        // 应用
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(menuItem("关于枝格".localized, #selector(showAbout)))
        appMenu.addItem(menuItem("设置…".localized, #selector(showSettings), ","))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(menuItem("检查更新…".localized, #selector(checkForUpdates)))
        let autoItem = menuItem("启动时自动检查更新".localized, #selector(toggleAutoCheckUpdates))
        autoItem.state = UpdateChecker.shared.autoCheckEnabled ? .on : .off
        autoCheckMenuItem = autoItem
        appMenu.addItem(autoItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "隐藏枝格".localized, action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出枝格".localized, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        main.addItem(appMenuItem)

        // 文件
        let fileMenu = NSMenu(title: "文件".localized)
        fileMenu.addItem(menuItem("打开文件夹…".localized, #selector(openFolders), "o"))
        fileMenu.addItem(menuItem("打开指定路径…".localized, #selector(openSpecifiedPath), "o",
                                  modifiers: [.command, .shift]))
        fileMenu.addItem(menuItem("连接远程服务器…".localized, #selector(openRemoteConnectionDialog)))
        fileMenu.addItem(menuItem("搜索文件…".localized, #selector(focusSearch), "F", modifiers: [.command, .shift]))
        fileMenu.addItem(menuItem("添加收藏…".localized, #selector(addFavorite)))
        fileMenu.addItem(menuItem("在 Finder 中显示所选".localized, #selector(revealSelectedInFinder), "r"))
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(menuItem("重命名工作区…".localized, #selector(renameWorkspace), "R", modifiers: [.command, .shift]))
        fileMenu.addItem(menuItem("清空画布（不删除文件）".localized, #selector(clearCanvas)))
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(menuItem("操作记录…".localized, #selector(showOperationLog), "L", modifiers: [.command, .shift]))
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        // 编辑
        let editMenu = NSMenu(title: "编辑".localized)
        let undoItem = menuItem("撤销".localized, #selector(undoFileOperation), "z")
        editMenu.addItem(undoItem)
        undoMenuItem = undoItem
        let redoItem = menuItem("重做".localized, #selector(redoFileOperation), "Z", modifiers: [.command, .shift])
        editMenu.addItem(redoItem)
        redoMenuItem = redoItem
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(menuItem("全选卡片".localized, #selector(selectAllCards), "a"))
        editMenu.addItem(menuItem("框选模式".localized, #selector(toggleSelectionMode)))
        editMenu.addItem(menuItem("批量重命名所选…".localized, #selector(batchRenameSelectedFiles)))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(menuItem("最小化所选卡片".localized, #selector(minimizeSelectedCards)))
        editMenu.addItem(menuItem("关闭所选卡片".localized, #selector(closeSelectedCards)))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(menuItem("一键整理画布".localized, #selector(tidyCards)))
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        main.addItem(editItem)

        // 显示
        let viewMenu = NSMenu(title: "显示".localized)
        let layoutSub = NSMenu(title: "排布方式".localized)
        for (title, key, sel) in [
            ("向右展开".localized, "1", #selector(setModeRight)),
            ("向下展开".localized, "2", #selector(setModeDown)),
            ("星形放射".localized, "3", #selector(setModeRadial)),
            ("手动摆放".localized, "4", #selector(setModeManual))
        ] {
            layoutSub.addItem(menuItem(title, sel, key))
        }
        let layoutSubItem = NSMenuItem(title: "排布方式".localized, action: nil, keyEquivalent: "")
        layoutSubItem.submenu = layoutSub
        viewMenu.addItem(layoutSubItem)
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(menuItem("放大".localized, #selector(zoomIn), "+"))
        viewMenu.addItem(menuItem("缩小".localized, #selector(zoomOut), "-"))
        viewMenu.addItem(menuItem("适配全部".localized, #selector(fitCanvas), "0"))
        let autoHeightItem = menuItem("自动调整卡片高度".localized, #selector(toggleAutoCardHeight))
        autoHeightItem.state = collection.autoCardHeight ? .on : .off
        viewMenu.addItem(autoHeightItem)
        autoCardHeightMenuItem = autoHeightItem
        viewMenu.addItem(NSMenuItem.separator())
        let sideItem = menuItem("隐藏左侧面板".localized, #selector(toggleSidebar), "\\")
        viewMenu.addItem(sideItem)
        sidebarMenuItem = sideItem
        let hiddenFilesItem = menuItem("显示隐藏文件".localized, #selector(toggleHiddenFiles), ".")
        hiddenFilesItem.state = collection.showsHiddenFiles ? .on : .off
        viewMenu.addItem(hiddenFilesItem)
        hiddenFilesMenuItem = hiddenFilesItem
        let statusItem = menuItem("显示状态栏".localized, #selector(toggleStatusBar))
        statusItem.state = collection.statusBarVisible ? .on : .off
        viewMenu.addItem(statusItem)
        statusBarMenuItem = statusItem
        let cardNotesItem = menuItem("卡片便签…".localized, #selector(toggleCardNotesDrawer))
        cardNotesItem.state = .off
        viewMenu.addItem(cardNotesItem)
        cardNotesMenuItem = cardNotesItem
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(menuItem("新建虚拟选集…".localized, #selector(createVirtualCollection)))
        let snapshotSub = NSMenu(title: "画布快照".localized)
        snapshotSubmenu = snapshotSub
        let snapshotItem = NSMenuItem(title: "画布快照".localized, action: nil, keyEquivalent: "")
        snapshotItem.submenu = snapshotSub
        viewMenu.addItem(snapshotItem)
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(menuItem("设置…".localized, #selector(showSettings), ","))
        viewMenu.addItem(menuItem("命令面板…".localized, #selector(showCommandPalette), "P", modifiers: [.command, .shift]))
        let viewItem = NSMenuItem()
        viewItem.submenu = viewMenu
        main.addItem(viewItem)

        // 窗口
        let windowMenu = NSMenu(title: "窗口".localized)
        windowMenu.addItem(withTitle: "最小化".localized, action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放".localized, action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "前置全部窗口".localized, action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        // 帮助：仅保留本应用独有项；「检查更新…」「关于枝格」已在「应用」菜单中
        let helpMenu = NSMenu(title: "帮助".localized)
        helpMenu.addItem(menuItem("快捷键一览".localized, #selector(toggleShortcuts), "/", modifiers: []))
        let helpItem = NSMenuItem()
        helpItem.submenu = helpMenu
        main.addItem(helpItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
        // 将系统自动追加的「搜索」与「发送反馈」项引导至不显示在菜单栏的菜单
        NSApp.helpMenu = NSMenu(title: "UnusedHelpMenu")
    }

    private func rebuildSnapshotMenu() {
        guard let menu = snapshotSubmenu else { return }
        menu.removeAllItems()
        let save = NSMenuItem(title: "保存当前快照…".localized, action: #selector(saveSnapshot), keyEquivalent: "")
        save.target = self
        menu.addItem(save)
        menu.addItem(NSMenuItem.separator())
        for snap in collection.snapshots {
            let item = NSMenuItem(title: L10n.fmt("恢复“%@”", String(snap.name)), action: #selector(restoreSnapshot(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = snap.id
            item.toolTip = L10n.fmt("%@ · %@ 张卡片", String(Formatters.absoluteDate(snap.createdAt)), String(snap.nodes.count))
            menu.addItem(item)
        }
        if !collection.snapshots.isEmpty { menu.addItem(NSMenuItem.separator()) }
        let delete = NSMenuItem(title: "删除快照…".localized, action: #selector(deleteSnapshot), keyEquivalent: "")
        delete.target = self
        delete.isEnabled = !collection.snapshots.isEmpty
        menu.addItem(delete)
    }

    @objc private func showSnapshotMenu() {
        rebuildSnapshotMenu()
        snapshotSubmenu?.popUp(positioning: nil,
                               at: NSPoint(x: 0, y: snapshotBtn.bounds.height - 4),
                               in: snapshotBtn)
    }

    // MARK: - 动作

    private func syncUndoMenu() {
        let stack = UndoStack.shared
        canvas.dismissActionToast()
        undoMenuItem?.title = stack.undoLabel.map { L10n.fmt("撤销：%@", String($0)) } ?? "撤销".localized
        undoMenuItem?.isEnabled = stack.canUndo
        undoBtn.isEnabled = stack.canUndo
        undoBtn.toolTip = stack.undoLabel.map { L10n.fmt("撤销：%@（⌘Z）", String($0)) } ?? "撤销（⌘Z）".localized
        redoMenuItem?.title = stack.redoLabel.map { L10n.fmt("重做：%@", String($0)) } ?? "重做".localized
        redoMenuItem?.isEnabled = stack.canRedo
        redoBtn.isEnabled = stack.canRedo
        redoBtn.toolTip = stack.redoLabel.map { L10n.fmt("重做：%@（⇧⌘Z）", String($0)) } ?? "重做（⇧⌘Z）".localized
    }

    /// 长按或右键撤销按钮：列出最近可撤销的操作，点击某项可一次退到该步之前
    private func showUndoHistory() {
        let history = UndoStack.shared.undoHistory
        let menu = NSMenu()
        let header = NSMenuItem(title: "最近操作".localized, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if history.isEmpty {
            let empty = NSMenuItem(title: "暂无可撤销的操作".localized, action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for item in history.prefix(10) {
                let entry = NSMenuItem(title: item.label, action: #selector(undoToHistoryItem(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = item.index
                menu.addItem(entry)
            }
            menu.addItem(NSMenuItem.separator())
            let hint = NSMenuItem(title: "点击某项，撤销该操作及其后的全部操作".localized,
                                  action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: undoBtn.bounds.height - 4), in: undoBtn)
    }

    @objc private func undoToHistoryItem(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int else { return }
        if isTextEditingActive {
            NSApp.sendAction(NSSelectorFromString("undo:"), to: nil, from: nil)
            return
        }
        let entries = UndoStack.shared.undo(downTo: index)
        guard !entries.isEmpty else { return }
        var errors: [String] = []
        var relocations: [(from: String, to: String)] = []
        for entry in entries {
            let result = entry.undo()
            errors.append(contentsOf: result.errors)
            relocations.append(contentsOf: result.relocations)
        }
        canvas.applyPathRelocations(relocations)
        showUndoErrors(errors)
    }

    /// 关闭提示条上的「撤销」：直接回退撤销栈顶一步，不受输入框焦点影响
    private func undoFromToast() {
        guard let entry = UndoStack.shared.popUndo() else { return }
        let result = entry.undo()
        canvas.applyPathRelocations(result.relocations)
        showUndoErrors(result.errors)
    }

    private var isTextEditingActive: Bool {
        guard let fr = window?.firstResponder else { return false }
        return fr is NSText || fr is NSSearchField
    }

    private func syncSelectionModeControl() {
        selectionModeBtn.state = canvas.isSelectionMode ? .on : .off
        selectionModeBtn.contentTintColor = canvas.isSelectionMode
            ? Palette.color(0) : Formatters.colorForTheme(canvas.workspace.theme).primary
    }

    @objc private func toggleSelectionMode() {
        canvas.toggleSelectionMode()
        syncSelectionModeControl()
    }

    @objc private func selectAllCards() { canvas.selectAllCards() }
    @objc private func minimizeSelectedCards() { canvas.minimizeSelectedCards() }
    @objc private func closeSelectedCards() { canvas.closeSelectedCards() }
    @objc private func tidyCards() { canvas.tidyCards() }

    private func showUndoErrors(_ errors: [String]) {
        guard !errors.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = errors.count == 1 ? "操作未能完成".localized : "部分操作未能完成".localized
        alert.informativeText = errors.joined(separator: "\n")
        alert.runModal()
    }

    @objc private func renameWorkspace() {
        sidebarDidRequestRenameWorkspace(collection.activeIndex)
    }

    @objc private func saveSnapshot() {
        let alert = NSAlert()
        alert.messageText = "保存画布快照".localized
        alert.informativeText = "记录当前打开的卡片、位置、缩放与排布，不会改动实际文件。".localized
        alert.addButton(withTitle: "保存".localized)
        alert.addButton(withTitle: "取消".localized)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        field.stringValue = L10n.fmt("快照 %@", String(f.string(from: Date())))
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let ws = canvas.workspace
        let snap = CanvasSnapshot(name: name, createdAt: Date(), nodes: ws.nodes,
                                  collections: ws.collections,
                                  panX: ws.panX, panY: ws.panY, zoom: ws.zoom,
                                  layoutMode: ws.layoutMode)
        collection.snapshots.insert(snap, at: 0)
        persist()
    }

    @objc private func restoreSnapshot(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        restoreSnapshot(id: id)
    }

    private func restoreSnapshot(id: UUID) {
        guard let snap = collection.snapshots.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "恢复画布快照".localized
        alert.informativeText = L10n.fmt("将当前画布替换为“%@”（%@ 张卡片），不会删除或修改任何实际文件。", String(snap.name), String(snap.nodes.count))
        alert.addButton(withTitle: "取消".localized)
        alert.addButton(withTitle: "恢复".localized)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        var ws = canvas.workspace
        ws.nodes = snap.nodes
        ws.collections = snap.collections
        for node in snap.nodes where !node.isSearchCard {
            if !node.note.isEmpty || !node.noteColor.isEmpty {
                ws.cardNotes[node.path] = CardNoteData(text: node.note, colorHex: node.noteColor)
            }
        }
        ws.panX = snap.panX
        ws.panY = snap.panY
        ws.zoom = snap.zoom
        ws.layoutMode = snap.layoutMode
        ws.updatedAt = Date()
        UndoStack.shared.removeEntries(boundTo: canvas.workspace.id)
        canvas.replaceWorkspace(ws)
        persist()
    }

    @objc private func deleteSnapshot() {
        guard !collection.snapshots.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "删除画布快照".localized
        alert.informativeText = "选择要删除的快照，不影响当前画布与实际文件。".localized
        alert.addButton(withTitle: "取消".localized)
        alert.addButton(withTitle: "删除".localized)
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 280, height: 24), pullsDown: false)
        for snap in collection.snapshots {
            let item = NSMenuItem(title: "\(snap.name)（\(Formatters.absoluteDate(snap.createdAt))）",
                                  action: nil, keyEquivalent: "")
            item.representedObject = snap.id
            popup.menu?.addItem(item)
        }
        alert.accessoryView = popup
        guard alert.runModal() == .alertSecondButtonReturn,
              let id = popup.selectedItem?.representedObject as? UUID else { return }
        removeSnapshot(id: id)
    }

    private func removeSnapshot(id: UUID) {
        collection.snapshots.removeAll { $0.id == id }
        persist()
    }

    @objc private func undoFileOperation() {
        if isTextEditingActive {
            NSApp.sendAction(NSSelectorFromString("undo:"), to: nil, from: nil)
            return
        }
        guard let entry = UndoStack.shared.popUndo() else { return }
        let result = entry.undo()
        canvas.applyPathRelocations(result.relocations)
        showUndoErrors(result.errors)
    }

    @objc private func redoFileOperation() {
        if isTextEditingActive {
            NSApp.sendAction(NSSelectorFromString("redo:"), to: nil, from: nil)
            return
        }
        guard let entry = UndoStack.shared.popRedo() else { return }
        let result = entry.redo()
        canvas.applyPathRelocations(result.relocations)
        showUndoErrors(result.errors)
    }

    @objc private func showAbout() {
        AboutWindowController.shared.show()
    }

    @objc private func showSettings() {
        SettingsWindowController.shared.show(tab: .general)
    }

    @objc private func showAppearanceSettings() {
        SettingsWindowController.shared.show(tab: .appearance)
    }

    @objc private func showSidebarSettings() {
        SettingsWindowController.shared.show(tab: .sidebar)
    }

    @objc private func checkForUpdates() {
        UpdateChecker.shared.check(manual: true) { result in
            switch result {
            case .success(.available(let info)):
                UpdateWindowController.shared.show(info: info, checker: UpdateChecker.shared)
            case .success(.upToDate(let current)):
                let alert = NSAlert()
                alert.messageText = "已是最新版本".localized
                alert.informativeText = L10n.fmt("当前版本 %@，无需更新。", String(current))
                alert.addButton(withTitle: "好".localized)
                alert.runModal()
            case .failure(let error):
                let alert = NSAlert()
                alert.messageText = "检查更新失败".localized
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "好".localized)
                alert.runModal()
            }
        }
    }

    @objc private func toggleAutoCheckUpdates() {
        UpdateChecker.shared.autoCheckEnabled.toggle()
        autoCheckMenuItem?.state = UpdateChecker.shared.autoCheckEnabled ? .on : .off
    }

    @objc private func showCommandPalette() {
        typealias Cmd = CommandPaletteWindowController.Command
        var cmds: [Cmd] = []
        func add(_ title: String, _ category: String, _ shortcut: String, _ action: @escaping () -> Void) {
            cmds.append(Cmd(title: title, category: category, shortcut: shortcut, action: action))
        }

        add("向右展开".localized, "排布".localized, "⌘1", setModeRight)
        add("向下展开".localized, "排布".localized, "⌘2", setModeDown)
        add("星形放射".localized, "排布".localized, "⌘3", setModeRadial)
        add("手动摆放".localized, "排布".localized, "⌘4", setModeManual)
        add("一键整理画布".localized, "画布".localized, "", tidyCards)
        add(collection.autoCardHeight ? "关闭自动调整卡片高度".localized : "自动调整卡片高度".localized, "画布".localized, "", toggleAutoCardHeight)
        add("全选卡片".localized, "画布".localized, "⌘A", selectAllCards)
        add("框选模式".localized, "画布".localized, "", toggleSelectionMode)
        add("最小化所选卡片".localized, "画布".localized, "", minimizeSelectedCards)
        add("关闭所选卡片".localized, "画布".localized, "Delete", closeSelectedCards)
        add("新建虚拟选集…".localized, "选集".localized, "", createVirtualCollection)
        for col in canvas.availableCollections() {
            let id = col.id
            add(L10n.fmt("在画布中显示选集“%@”", col.name), "选集".localized, "", { [weak self] in
                self?.canvas.focusCollection(id: id)
            })
        }
        add("保存当前快照".localized, "快照".localized, "", saveSnapshot)
        for snap in collection.snapshots {
            let id = snap.id
            add(L10n.fmt("恢复快照“%@”", String(snap.name)), "快照".localized, "", { [weak self] in
                guard let self = self,
                      let item = self.snapshotSubmenu?.items.first(where: { $0.representedObject as? UUID == id })
                else { return }
                self.restoreSnapshot(item)
            })
        }
        if !collection.snapshots.isEmpty { add("删除快照…".localized, "快照".localized, "", deleteSnapshot) }
        add("放大画布".localized, "视图".localized, "⌘＋", zoomIn)
        add("缩小画布".localized, "视图".localized, "⌘－", zoomOut)
        add("适配全部节点".localized, "视图".localized, "⌘0", fitCanvas)
        add("显示或隐藏左侧面板".localized, "视图".localized, "⌘\\", toggleSidebar)
        add("显示或隐藏隐藏文件".localized, "视图".localized, "⌘.", toggleHiddenFiles)
        add("外观设置…".localized, "设置".localized, "", showAppearanceSettings)
        add("侧栏项目…".localized, "设置".localized, "", showSidebarSettings)
        add("快捷键一览".localized, "视图".localized, "按住 Control".localized, toggleShortcuts)
        add("重命名工作区…".localized, "工作区".localized, "⇧⌘R", renameWorkspace)
        add("检查更新…".localized, "应用".localized, "", checkForUpdates)
        add(UpdateChecker.shared.autoCheckEnabled ? "关闭启动时自动检查更新".localized : "开启启动时自动检查更新".localized,
            "应用".localized, "", toggleAutoCheckUpdates)
        add("打开文件夹…".localized, "文件".localized, "⌘O", openFolders)
        add("打开指定路径…".localized, "文件".localized, "⇧⌘O", openSpecifiedPath)
        add("搜索文件…".localized, "文件".localized, "⇧⌘F", focusSearch)
        add("操作记录…".localized, "文件".localized, "⇧⌘L", showOperationLog)
        add(collection.logFileOperations ? "关闭文件操作记录".localized : "开启文件操作记录".localized,
            "文件".localized, "", { [weak self] in
                guard let self = self, let item = self.operationLogMenuItem else { return }
                self.toggleOperationLog(item)
            })
        add("清空画布（不删除文件）".localized, "文件".localized, "", clearCanvas)
        if let label = UndoStack.shared.undoLabel {
            add(L10n.fmt("撤销：%@", String(label)), "编辑".localized, "⌘Z", undoFileOperation)
        }
        if let label = UndoStack.shared.redoLabel {
            add(L10n.fmt("重做：%@", String(label)), "编辑".localized, "⇧⌘Z", redoFileOperation)
        }
        CommandPaletteWindowController.shared.show(commands: cmds, anchor: window)
    }

    @objc private func createVirtualCollection() {
        canvas.promptNewCollection()
    }

    @objc private func createQuickCollection() {
        canvas.createQuickCollection()
    }

    @objc private func toggleOperationLog(_ sender: NSMenuItem) {
        collection.logFileOperations.toggle()
        OperationLog.shared.enabled = collection.logFileOperations
        sender.state = collection.logFileOperations ? .on : .off
        OperationLogWindowController.shared.syncEnabled(collection.logFileOperations)
        persist()
    }

    @objc private func showOperationLog() {
        let wc = OperationLogWindowController.shared
        wc.onToggleEnabled = { [weak self] on in
            guard let self = self else { return }
            self.collection.logFileOperations = on
            OperationLog.shared.enabled = on
            self.operationLogMenuItem?.state = on ? .on : .off
            self.persist()
        }
        wc.show(enabled: collection.logFileOperations)
    }

    @objc func openFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.title = "选择要铺到画布上的文件夹".localized
        if panel.runModal() == .OK {
            for url in panel.urls {
                let node = canvas.addNode(at: url.path, parentID: nil)
                recordRecent(url.path)
                activeNodeID = node.id
            }
            canvas.fitAll()
        }
    }

    @objc func openSpecifiedPath() {
        OpenPathWindowController.shared.show(anchor: window, recents: canvas.workspace.recents) { [weak self] path in
            guard let self = self else { return }
            let node = self.canvas.addNode(at: path, parentID: nil)
            self.recordRecent(path)
            self.activeNodeID = node.id
            self.canvas.fitAll()
            self.syncControls()
            self.persist()
        }
    }

    @objc private func addFavorite() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.title = "选择要收藏的文件夹".localized
        if panel.runModal() == .OK, let url = panel.url {
            if !canvas.workspace.favorites.contains(url.path) {
                canvas.workspace.favorites.append(url.path)
                persist()
                SettingsWindowController.shared.refreshIfVisible()
            }
        }
    }

    @objc private func batchRenameSelectedFiles() {
        let selected = canvas.visibleNodeViews.flatMap { $0.fileList.selectedURLs() }
        guard selected.count > 1 else {
            let alert = NSAlert()
            alert.messageText = "请先选择多个文件".localized
            alert.informativeText = "在卡片中按住 ⌘ 或 Shift 多选文件后，再进行批量重命名。".localized
            alert.addButton(withTitle: "确定".localized)
            alert.runModal()
            return
        }
        BatchRenameWindowController.shared.run(with: selected, completion: { [weak self] changes in
            guard let self = self else { return }
            self.canvas.applyPathRelocations(changes.map { ($0.from.path, $0.to.path) })
        })
    }

    @objc private func revealSelectedInFinder() {
        let selected = canvas.visibleNodeViews.flatMap { $0.fileList.selectedURLs() }
        NSWorkspace.shared.activateFileViewerSelecting(selected.isEmpty ? [URL(fileURLWithPath: NSHomeDirectory())] : selected)
    }

    /// 供 Finder 服务菜单、URL Scheme 与「打开方式」调用：把外部传入的目录铺到画布上
    func openPathsInCanvas(_ paths: [String]) {
        showWindow(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        var lastID: UUID?
        for path in paths {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            let dir = isDir.boolValue ? path : (path as NSString).deletingLastPathComponent
            let node = canvas.addNode(at: dir, parentID: nil, focusNew: lastID == nil)
            lastID = node.id
            if !isDir.boolValue {
                _ = canvas.nodeView(for: node.id)?.fileList.selectAndScroll(to: URL(fileURLWithPath: path))
            }
        }
        if let id = lastID {
            canvas.focus(on: id)
            // 冷启动时窗口与约束尚未完成布局，待首轮布局后再对一次中心
            DispatchQueue.main.async { [weak self] in self?.canvas.focus(on: id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.canvas.focus(on: id) }
        }
        syncControls()
        persist()
    }

    @objc private func clearCanvas() {
        canvas.closeAllCards()
        activeNodeID = nil
        refreshSidebar()
    }

    /// 合并后的打开按钮：选择文件夹或输入指定路径
    @objc private func showOpenMenu() {
        let menu = NSMenu(title: "打开文件夹或指定路径…".localized)
        let folder = NSMenuItem(title: "打开文件夹…".localized, action: #selector(openFolders), keyEquivalent: "o")
        folder.keyEquivalentModifierMask = .command
        folder.target = self
        menu.addItem(folder)
        let path = NSMenuItem(title: "打开指定路径…".localized, action: #selector(openSpecifiedPath), keyEquivalent: "o")
        path.keyEquivalentModifierMask = [.command, .shift]
        path.target = self
        menu.addItem(path)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: openFolderBtn.bounds.height - 4), in: openFolderBtn)
    }

    /// 合并后的排布按钮：向右 / 向下 / 星形 / 手动 + 打开文件夹
    @objc private func showLayoutMenu() {
        let menu = NSMenu(title: "排布方式".localized)
        let modes: [(String, String, LayoutMode)] = [
            ("向右展开".localized, "1", .treeRight),
            ("向下展开".localized, "2", .treeDown),
            ("星形放射".localized, "3", .radial),
            ("手动摆放".localized, "4", .manual)
        ]
        for (title, key, mode) in modes {
            let item = NSMenuItem(title: title, action: #selector(setModeFromMenu(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = .command
            item.representedObject = mode.rawValue
            item.state = canvas.workspace.layoutMode == mode ? .on : .off
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        let open = NSMenuItem(title: "打开文件夹…".localized, action: #selector(openFolders), keyEquivalent: "o")
        open.keyEquivalentModifierMask = .command
        open.target = self
        menu.addItem(open)
        let openPath = NSMenuItem(title: "打开指定路径…".localized, action: #selector(openSpecifiedPath), keyEquivalent: "o")
        openPath.keyEquivalentModifierMask = [.command, .shift]
        openPath.target = self
        menu.addItem(openPath)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: layoutBtn.bounds.height - 4), in: layoutBtn)
    }

    @objc private func setModeFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = LayoutMode(rawValue: raw) else { return }
        setMode(mode)
    }

    private func setMode(_ mode: LayoutMode) {
        canvas.workspace.layoutMode = mode
        canvas.relayout()
        persist()
        syncControls()
    }

    @objc private func setModeRight() { setMode(.treeRight) }
    @objc private func setModeDown() { setMode(.treeDown) }
    @objc private func setModeRadial() { setMode(.radial) }
    @objc private func setModeManual() { setMode(.manual) }

    @objc private func zoomIn() {
        canvas.setZoom(canvas.workspace.zoom + 0.12)
        canvas.refitCardHeights()
        syncControls()
    }
    @objc private func zoomOut() {
        canvas.setZoom(canvas.workspace.zoom - 0.12)
        canvas.refitCardHeights()
        syncControls()
    }
    @objc func fitCanvas() { canvas.fitAll(); syncControls() }

    @objc private func toggleAutoCardHeight() {
        collection.autoCardHeight.toggle()
        canvas.autoCardHeightEnabled = collection.autoCardHeight
        if collection.autoCardHeight {
            for idx in canvas.workspace.nodes.indices { canvas.workspace.nodes[idx].autoHeight = true }
        }
        canvas.refitCardHeights()
        syncControls()
        persist()
    }

    @objc private func toggleShortcuts() { shortcutOverlay.isHidden.toggle() }

    @objc private func toggleStatusBar() {
        collection.statusBarVisible.toggle()
        applyStatusBarVisibility()
        statusBarMenuItem?.state = collection.statusBarVisible ? .on : .off
        Store.shared.saveCollection(collection)
    }

    private func applySidebarVisibility() {
        sideWidthConstraint?.constant = collection.sidebarVisible ? 218 : 0
        sideContainer.isHidden = !collection.sidebarVisible
        // 侧栏隐藏时让出左上角红绿灯区域，避免品牌与按钮被系统按钮遮挡
        toolbarLeadingConstraint?.constant = collection.sidebarVisible ? 14 : 84
        syncControls()
        window?.contentView?.needsLayout = true
        // 侧栏占用宽度变化后，待画布完成布局再按实际可用宽度校正视口
        DispatchQueue.main.async { [weak self] in
            self?.canvas.ensureCardsFitInViewport()
        }
    }

    @objc private func toggleSidebar() {
        collection.sidebarVisible.toggle()
        applySidebarVisibility()
        Store.shared.saveCollection(collection)
    }

    @objc private func toggleHiddenFiles() {
        collection.showsHiddenFiles.toggle()
        Store.shared.showsHiddenFiles = collection.showsHiddenFiles
        canvas.refreshAll()
        syncControls()
        Store.shared.saveCollection(collection)
    }

    func sidebarDidHideRecoveryVolume() {
        collection.sidebarItems["locRecovery"] = false
        Store.shared.saveCollection(collection)
        refreshSidebar()
    }

    private func applyFontSize(_ size: Double) {
        collection.fontSize = size
        AppFonts.set(size)
        canvas.applyAppearance()
        canvas.refreshAll()
        sidebar.needsDisplay = true
        searchTableView.reloadData()
        syncControls()
        persist()
    }

    @objc private func chooseCanvasBackgroundColor() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = colorFromHex(canvas.workspace.customCanvasColor) ?? canvas.canvasBackgroundColor
        panel.setTarget(self)
        panel.setAction(#selector(canvasBackgroundColorChanged(_:)))
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func canvasBackgroundColorChanged(_ sender: NSColorPanel) {
        canvas.workspace.customCanvasColor = hexFromColor(sender.color)
        canvas.workspace.canvasBackground = .custom
        canvas.needsDisplay = true
        canvas.onDirty?()
    }

    // MARK: - 搜索


    @objc func focusSearch() {
        window?.makeKeyAndOrderFront(nil)
        searchResults.isHidden = false
        if searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            searchStatusLabel.stringValue = "输入关键词后按回车检索".localized
        }
        layoutSearchPanel(rows: searchHits.count)
        canvas.bringSearchPanelToFront()
        searchField.becomeFirstResponder()
        searchField.selectText(nil)
    }

    func controlTextDidChange(_ obj: Notification) {
        // 仅在按下回车后检索：输入过程中取消旧检索、清空旧结果，但保持搜索界面打开
        searchDebounce?.invalidate()
        FileSearchEngine.shared.cancel()
        searchTableView.deselectAll(nil)
        searchHits = []
        searchTableView.reloadData()
        searchStatusLabel.stringValue = "输入关键词后按回车检索".localized
        if !searchResults.isHidden { layoutSearchPanel(rows: 0) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // 输入法候选阶段的回车、方向键、Esc 交还给输入法，不触发搜索动作
        let mr = textView.markedRange()
        if mr.location != NSNotFound && mr.length > 0 { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            runSearch()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closeSearchPanel()
            return true
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            guard !searchHits.isEmpty else { return false }
            focusSearchResults()
            return true
        }
        return false
    }

    @objc private func runSearchFromField() { runSearch() }

    /// 仅将焦点移入结果列表（供用户继续选择），不执行打开
    @objc private func focusSearchResults() {
        guard !searchHits.isEmpty, !searchResults.isHidden else { return }
        if searchTableView.selectedRow < 0 {
            searchTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        window?.makeFirstResponder(searchTableView)
    }

    private func searchRoots() -> [URL] {
        let nodes = canvas.workspace.nodes.filter { !$0.isSearchCard }
        switch searchScope {
        case .currentCard:
            let node = nodes.first(where: { $0.id == activeNodeID }) ?? nodes.first
            return node.map { [URL(fileURLWithPath: $0.path)] } ?? []
        case .openCards:
            var seen = Set<String>()
            return nodes.compactMap { n -> URL? in
                guard !seen.contains(n.path) else { return nil }
                seen.insert(n.path)
                return URL(fileURLWithPath: n.path)
            }
        case .wholeDisk:
            return []
        }
    }

    private func runSearch() {
        let q = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let roots = searchRoots()
        if searchScope != .wholeDisk && roots.isEmpty {
            searchStatusLabel.stringValue = "请先打开文件夹".localized
            searchResults.isHidden = false
            canvas.bringSearchPanelToFront()
            layoutSearchPanel(rows: 0)
            return
        }
        searchStatusLabel.stringValue = "检索中…".localized
        FileSearchEngine.shared.search(query: q, scope: searchScope, roots: roots,
                                       includeContent: includeSearchContent,
                                       cancelPrevious: false) { [weak self] hits, elapsed in
            guard let self = self,
                  self.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
            self.searchHits = hits
            self.searchTableView.reloadData()
            // 结果只展示，不自动选中任何行；须由用户显式选择后才能打开
            if self.searchTableView.selectedRow >= hits.count {
                self.searchTableView.deselectAll(nil)
            }
            self.searchStatusLabel.stringValue = hits.isEmpty
                ? L10n.fmt("无匹配结果 · %@ 秒", String(String(format: "%.2f", elapsed)))
                : L10n.fmt("找到 %@ 项 · %@ 秒", String(hits.count), String(String(format: "%.2f", elapsed)))
            self.layoutSearchPanel(rows: hits.count)
            self.searchResults.isHidden = false
            self.canvas.bringSearchPanelToFront()
        }
    }

    private func layoutSearchPanel(rows: Int) {
        let headerH: CGFloat = 78
        let width = min(880, max(520, canvas.bounds.width - 40))
        let height = min(520, headerH + 40 + CGFloat(max(1, rows)) * 34 + 4)
        searchResults.frame = NSRect(x: 20, y: 12, width: width, height: height)
        searchHeader.frame = NSRect(x: 0, y: 0, width: width, height: headerH)
        // 第一行：搜索输入框与关闭按钮
        searchField.frame = NSRect(x: 10, y: 8, width: width - 52, height: 26)
        searchCloseBtn.frame = NSRect(x: width - 34, y: 9, width: 24, height: 24)
        // 第二行：检索范围、含内容、固定卡片与状态
        // 与 buildSearchResults 中的分段宽度保持一致，并为分段控件的圆角阴影留出间距
        let scopeW: CGFloat = 84 + 104 + 124
        searchScopeControl.frame = NSRect(x: 10, y: 44, width: scopeW, height: 22)
        searchContentBtn.frame = NSRect(x: searchScopeControl.frame.maxX + 18, y: 43, width: 24, height: 24)
        searchPinBtn.frame = NSRect(x: searchContentBtn.frame.maxX + 10, y: 43, width: 24, height: 24)
        let statusX = searchPinBtn.frame.maxX + 12
        searchStatusLabel.frame = NSRect(x: statusX, y: 44,
                                         width: max(60, width - statusX - 10), height: 22)
        searchScroll.frame = NSRect(x: 0, y: headerH, width: width, height: height - headerH)
        if let col = searchTableView.tableColumns.first { col.width = width }
    }

    @objc private func searchScopeChanged(_ sender: NSSegmentedControl) {
        guard let scope = FileSearchScope.allCases[safe: sender.selectedSegment] else { return }
        searchScope = scope
        runSearch()
    }

    @objc private func toggleSearchContent() {
        includeSearchContent = searchContentBtn.state == .on
        syncControls()
        runSearch()
    }

    @objc private func closeSearchPanel() {
        searchDebounce?.invalidate()
        FileSearchEngine.shared.cancel()
        searchResults.isHidden = true
        searchHits = []
        searchTableView.reloadData()
        if window?.firstResponder === searchField { window?.makeFirstResponder(nil) }
    }

    private func selectedSearchHit() -> FileSearchHit? {
        let row = searchTableView.selectedRow
        guard row >= 0, row < searchHits.count else { return nil }
        return searchHits[row]
    }

    @objc private func openSelectedSearchHit() {
        guard let hit = selectedSearchHit() else { return }
        if hit.isDirectory {
            // 由搜索打开的文件夹独立成卡，不描述与上层卡片的关系
            let node = canvas.addNode(at: hit.url.path, parentID: nil)
            canvas.focus(on: node.id)
        } else {
            canvas.reveal(url: hit.url)
            NSWorkspace.shared.open(hit.url)
        }
        closeSearchPanel()
    }

    /// 在画布中显示命中文件所在目录并选中该文件行，不调用系统默认程序打开
    @objc private func revealSearchHitParentInCanvas() {
        guard let hit = selectedSearchHit(), !hit.isDirectory else { return }
        closeSearchPanel()
        canvas.reveal(url: hit.url)
    }

    /// 将当前检索结果固定为画布上的独立卡片
    @objc private func pinSearchResults() {
        let q = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let scope = searchScope
        let node = canvas.addSearchCard(query: q, scope: scope.rawValue,
                                        roots: searchRoots().map(\.path),
                                        includeContent: includeSearchContent, pinned: true)
        closeSearchPanel()
        canvas.nodeView(for: node.id)?.refresh()
    }

    @objc private func quickLookSelectedSearchHit() {
        guard let hit = selectedSearchHit() else { return }
        QuickLookCenter.shared.present([hit.url], toggle: true)
    }

    @objc private func revealSearchHitInFinder() {
        guard let hit = selectedSearchHit() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([hit.url])
    }

    @objc private func copySearchHitPath() {
        guard let hit = selectedSearchHit() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hit.path, forType: .string)
    }

    // MARK: - CanvasViewDelegate

    func canvasViewDidChange(_ canvas: CanvasView) {
        syncControls()
        refreshSidebar()
        // 卡片内容或条目数量变化后刷新状态栏统计
        updateStatusBar()
    }

    func canvasViewDidSelect(_ urls: [URL]) {
        updateStatusBar()
    }

    func canvasViewStatusPathDidChange(_ canvas: CanvasView) {
        updateStatusBar()
    }
}

// MARK: - 设置窗口桥接

extension MainWindowController: SettingsHost {
    var settingsCollection: WorkspaceCollection { collection }
    var settingsWorkspace: Workspace { canvas.workspace }
    var settingsAutoCheckUpdates: Bool { UpdateChecker.shared.autoCheckEnabled }
    var settingsFinderContextMenu: Bool { collection.finderContextMenu }
    var settingsCheckboxSelection: Bool { collection.checkboxSelection }

    func settingsSetFinderContextMenu(_ on: Bool) {
        collection.finderContextMenu = on
        persist()
        DispatchQueue.global(qos: .utility).async {
            FinderSyncBridge.apply(enabled: on)
        }
    }

    func settingsSetCheckboxSelection(_ on: Bool) {
        collection.checkboxSelection = on
        canvas.checkboxSelectionEnabled = on
        persist()
    }

    func settingsSetAutoCheckUpdates(_ on: Bool) {
        UpdateChecker.shared.autoCheckEnabled = on
        autoCheckMenuItem?.state = on ? .on : .off
    }

    func settingsApplyFontSize(_ size: Double) { applyFontSize(size) }

    func settingsSetTheme(_ raw: String) {
        guard let t = CanvasTheme(rawValue: raw) else { return }
        canvas.workspace.theme = t
        canvas.applyAppearance()
        syncControls()
        persist()
    }

    func settingsSetAppearance(_ raw: String) {
        guard let s = AppearanceStyle(rawValue: raw) else { return }
        canvas.workspace.appearance = s
        canvas.applyAppearance()
        syncControls()
        persist()
    }

    func settingsSetCardPalette(_ raw: String) {
        guard let p = CardPalette(rawValue: raw) else { return }
        canvas.workspace.cardPalette = p
        canvas.applyAppearance()
        persist()
    }

    func settingsSetPattern(_ raw: String) {
        guard let p = BackgroundPattern(rawValue: raw) else { return }
        canvas.workspace.pattern = p
        canvas.needsDisplay = true
        persist()
    }

    func settingsSetCanvasBackground(_ raw: String) {
        guard let b = CanvasBackground(rawValue: raw), b != .custom else { return }
        canvas.workspace.canvasBackground = b
        canvas.needsDisplay = true
        persist()
    }

    func settingsChooseCanvasBackgroundColor() { chooseCanvasBackgroundColor() }

    func settingsSetTintSubfolders(_ on: Bool) {
        canvas.workspace.tintSubfolders = on
        persist()
    }

    func settingsSetMinimizeIncludesSubcards(_ on: Bool) {
        collection.minimizeIncludesSubcards = on
        canvas.minimizeIncludesSubcardsEnabled = on
        persist()
    }

    func settingsSetStandaloneMaximizeEnabled(_ on: Bool) {
        collection.standaloneMaximizeEnabled = on
        canvas.setStandaloneMaximizeEnabled(on)
        persist()
    }

    func settingsSetAutoCardHeight(_ on: Bool) {
        collection.autoCardHeight = on
        canvas.autoCardHeightEnabled = on
        if on {
            for idx in canvas.workspace.nodes.indices { canvas.workspace.nodes[idx].autoHeight = true }
        }
        canvas.refitCardHeights()
        syncControls()
        persist()
    }

    func settingsSetSidebarVisible(_ on: Bool) {
        collection.sidebarVisible = on
        applySidebarVisibility()
        Store.shared.saveCollection(collection)
    }

    func settingsSetLayoutMode(_ raw: String) {
        guard let m = LayoutMode(rawValue: raw) else { return }
        setMode(m)
    }

    func settingsSetLogFileOperations(_ on: Bool) {
        collection.logFileOperations = on
        OperationLog.shared.enabled = on
        operationLogMenuItem?.state = on ? .on : .off
        OperationLogWindowController.shared.syncEnabled(on)
        persist()
    }

    func settingsSetSidebarItem(_ key: String, _ on: Bool) {
        collection.sidebarItems[key] = on
        Store.shared.saveCollection(collection)
        refreshSidebar()
    }

    func settingsResetSidebarItems() {
        collection.sidebarItems.reset()
        Store.shared.saveCollection(collection)
        refreshSidebar()
    }

    func settingsAddFavorite() { addFavorite() }
    func settingsRemoveFavorite(_ path: String) { removeFavorite(path) }
    func settingsSaveSnapshot() { saveSnapshot() }
    func settingsRestoreSnapshot(_ id: UUID) { restoreSnapshot(id: id) }
    func settingsDeleteSnapshot(_ id: UUID) { removeSnapshot(id: id) }
    func settingsShowOperationLog() { showOperationLog() }
    func settingsCheckForUpdates() { checkForUpdates() }

    func settingsSetNewFileNameRule(_ rule: String) {
        collection.newFileNameRule = rule
        persist()
    }

    func settingsSetNewFolderNameRule(_ rule: String) {
        collection.newFolderNameRule = rule
        persist()
    }

    func settingsSetNewFileMenuShowsIcons(_ on: Bool) {
        collection.newFileMenuShowsIcons = on
        persist()
    }

    func settingsSetNewFileMenuExpanded(_ on: Bool) {
        collection.newFileMenuExpanded = on
        persist()
    }

    func settingsSetNewFileTemplates(_ templates: [NewFileTemplate]) {
        collection.newFileTemplates = templates
        persist()
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension MainWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { searchHits.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rv = SearchPanelRowView()
        rv.colors = Formatters.colorForTheme(canvas.workspace.theme)
        rv.stripe = row % 2 == 1
        return rv
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < searchHits.count else { return nil }
        let hit = searchHits[row]
        let id = NSUserInterfaceItemIdentifier(rawValue: "SearchResultCell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? SearchResultCellView) ?? {
            let c = SearchResultCellView(frame: .zero)
            c.identifier = id
            return c
        }()
        let colors = Formatters.colorForTheme(canvas.workspace.theme)
        cell.apply(hit, colors: colors, accent: Palette.color(0))
        return cell
    }

    func tableView(_ tableView: NSTableView, menuForTableColumn tableColumn: NSTableColumn?, row: Int) -> NSMenu? {
        guard row < searchHits.count else { return nil }
        let hit = searchHits[row]
        let menu = NSMenu()
        menu.addItem(withTitle: hit.isDirectory ? "在画布中展开".localized : "打开并定位到卡片".localized,
                     action: #selector(openSelectedSearchHit), keyEquivalent: "")
        if !hit.isDirectory {
            menu.addItem(withTitle: "在画布中显示所在目录".localized,
                         action: #selector(revealSearchHitParentInCanvas), keyEquivalent: "")
        }
        menu.addItem(withTitle: "快速查看".localized, action: #selector(quickLookSelectedSearchHit), keyEquivalent: "")
        menu.addItem(withTitle: "在 Finder 中显示".localized, action: #selector(revealSearchHitInFinder), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "复制完整路径".localized, action: #selector(copySearchHitPath), keyEquivalent: "")
        for item in menu.items { item.target = self }
        return menu
    }
}
