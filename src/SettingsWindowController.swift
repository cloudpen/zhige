import AppKit

/// 设置窗口与主窗口之间的桥接协议：所有改动都经由主窗口统一应用与持久化
protocol SettingsHost: AnyObject {
    var settingsCollection: WorkspaceCollection { get }
    var settingsWorkspace: Workspace { get }
    var settingsAutoCheckUpdates: Bool { get }

    func settingsSetAutoCheckUpdates(_ on: Bool)
    func settingsApplyFontSize(_ size: Double)
    func settingsSetTheme(_ raw: String)
    func settingsSetAppearance(_ raw: String)
    func settingsSetCardPalette(_ raw: String)
    func settingsSetPattern(_ raw: String)
    func settingsSetCanvasBackground(_ raw: String)
    func settingsChooseCanvasBackgroundColor()
    func settingsSetTintSubfolders(_ on: Bool)
    func settingsSetAutoCardHeight(_ on: Bool)
    func settingsSetSidebarVisible(_ on: Bool)
    func settingsSetLayoutMode(_ raw: String)
    func settingsSetLogFileOperations(_ on: Bool)
    func settingsSetSidebarItem(_ key: String, _ on: Bool)
    func settingsResetSidebarItems()
    func settingsAddFavorite()
    func settingsRemoveFavorite(_ path: String)
    func settingsSaveSnapshot()
    func settingsRestoreSnapshot(_ id: UUID)
    func settingsDeleteSnapshot(_ id: UUID)
    func settingsShowOperationLog()
    func settingsCheckForUpdates()
}

/// 「设置」：通用 / 外观 / 侧栏 / 画布与快照 四个选项卡
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    enum Tab: Int {
        case general = 0
        case appearance = 1
        case sidebar = 2
        case canvas = 3
    }

    weak var host: SettingsHost?
    private let tabView = NSTabView()

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "设置…".localized
        win.minSize = NSSize(width: 560, height: 440)
        win.isReleasedWhenClosed = false
        super.init(window: win)
        tabView.translatesAutoresizingMaskIntoConstraints = false
        tabView.tabViewType = .topTabsBezelBorder
        tabView.font = AppFonts.font(13, weight: .medium)
        win.contentView?.addSubview(tabView)
        if let content = win.contentView {
            NSLayoutConstraint.activate([
                tabView.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
                tabView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
                tabView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
                tabView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
            ])
        }
        win.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(tab: Tab = .general) {
        if host == nil {
            host = NSApplication.shared.windows.compactMap { $0.windowController as? SettingsHost }.first
        }
        rebuildInterface()
        tabView.selectTabViewItem(at: tab.rawValue)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refreshIfVisible() {
        guard window?.isVisible == true else { return }
        let selected = tabView.selectedTabViewItem?.identifier as? String
        rebuildInterface()
        if let selected = selected,
           let idx = tabView.tabViewItems.firstIndex(where: { ($0.identifier as? String) == selected }) {
            tabView.selectTabViewItem(at: idx)
        }
    }

    // MARK: - 界面构建

    private func rebuildInterface() {
        for item in tabView.tabViewItems { tabView.removeTabViewItem(item) }
        addTab("通用".localized, id: "general", build: buildGeneral)
        addTab("外观".localized, id: "appearance", build: buildAppearance)
        addTab("侧栏".localized, id: "sidebar", build: buildSidebar)
        addTab("画布与快照".localized, id: "canvas", build: buildCanvas)
    }

    private func addTab(_ title: String, id: String, build: (NSStackView) -> Void) {
        let item = NSTabViewItem(identifier: id)
        item.label = title
        let container = FlippedContainerView()
        container.autoresizingMask = [.width, .height]
        item.view = container

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        container.addSubview(scroll)

        let doc = FlippedContainerView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        doc.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -24),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -20),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        build(stack)
        for row in stack.arrangedSubviews {
            NSLayoutConstraint.activate([row.widthAnchor.constraint(equalTo: stack.widthAnchor)])
        }
        tabView.addTabViewItem(item)
    }

    private func buildGeneral(_ stack: NSStackView) {
        guard let host = host else { return }
        let c = host.settingsCollection

        stack.addArrangedSubview(sectionTitle("文字与画布"))
        let sizes = [9, 10, 11, 12, 13, 14, 15, 16]
        let currentSize = Int(c.fontSize.rounded())
        let fontRow = popupRow("字号".localized,
                               options: sizes.map { String(format: "%d pt", $0) },
                               selected: sizes.firstIndex(of: currentSize) ?? 2) { idx in
            guard sizes.indices.contains(idx) else { return }
            host.settingsApplyFontSize(Double(sizes[idx]))
            self.refreshIfVisible()
        }
        stack.addArrangedSubview(fontRow)
        stack.addArrangedSubview(actionButton("自定义字号…".localized) { [weak self] in
            guard let self = self, let host = self.host else { return }
            self.promptCustomFontSize(host: host)
        })

        stack.addArrangedSubview(checkRow("显示左侧面板".localized, on: c.sidebarVisible) { on in
            host.settingsSetSidebarVisible(on)
        })
        stack.addArrangedSubview(checkRow("自动调整卡片高度".localized, on: c.autoCardHeight) { on in
            host.settingsSetAutoCardHeight(on)
        })
        stack.addArrangedSubview(checkRow("记录文件操作".localized, on: c.logFileOperations) { on in
            host.settingsSetLogFileOperations(on)
        })
        stack.addArrangedSubview(actionButton("操作记录…".localized) {
            host.settingsShowOperationLog()
        })

        stack.addArrangedSubview(sectionTitle("更新"))
        stack.addArrangedSubview(checkRow("启动时自动检查更新".localized, on: host.settingsAutoCheckUpdates) { on in
            host.settingsSetAutoCheckUpdates(on)
        })
        stack.addArrangedSubview(actionButton("检查更新…".localized) {
            host.settingsCheckForUpdates()
        })
    }

    private func buildAppearance(_ stack: NSStackView) {
        guard let host = host else { return }
        let ws = host.settingsWorkspace

        stack.addArrangedSubview(sectionTitle("主题与卡片"))
        stack.addArrangedSubview(popupRow("主题".localized,
                                          options: CanvasTheme.allCases.map { $0.rawValue.localized },
                                          selected: CanvasTheme.allCases.firstIndex(of: ws.theme) ?? 0) { idx in
            guard let t = CanvasTheme.allCases[safe: idx] else { return }
            host.settingsSetTheme(t.rawValue)
        })
        stack.addArrangedSubview(popupRow("卡片样式".localized,
                                          options: AppearanceStyle.allCases.map { $0.rawValue.localized },
                                          selected: AppearanceStyle.allCases.firstIndex(of: ws.appearance) ?? 0) { idx in
            guard let s = AppearanceStyle.allCases[safe: idx] else { return }
            host.settingsSetAppearance(s.rawValue)
        })
        stack.addArrangedSubview(popupRow("卡片配色".localized,
                                          options: CardPalette.allCases.map { $0.rawValue.localized },
                                          selected: CardPalette.allCases.firstIndex(of: ws.cardPalette) ?? 0) { idx in
            guard let p = CardPalette.allCases[safe: idx] else { return }
            host.settingsSetCardPalette(p.rawValue)
        })

        stack.addArrangedSubview(sectionTitle("画布"))
        stack.addArrangedSubview(popupRow("画布底纹".localized,
                                          options: BackgroundPattern.allCases.map { $0.rawValue.localized },
                                          selected: BackgroundPattern.allCases.firstIndex(of: ws.pattern) ?? 0) { idx in
            guard let p = BackgroundPattern.allCases[safe: idx] else { return }
            host.settingsSetPattern(p.rawValue)
        })
        stack.addArrangedSubview(popupRow("画布背景色".localized,
                                          options: CanvasBackground.allCases.map { $0.rawValue.localized },
                                          selected: CanvasBackground.allCases.firstIndex(of: ws.canvasBackground) ?? 0) { idx in
            guard let b = CanvasBackground.allCases[safe: idx] else { return }
            if b == .custom {
                host.settingsChooseCanvasBackgroundColor()
            } else {
                host.settingsSetCanvasBackground(b.rawValue)
            }
            self.refreshIfVisible()
        })
        stack.addArrangedSubview(checkRow("子分支继承配色".localized, on: ws.tintSubfolders) { on in
            host.settingsSetTintSubfolders(on)
        })
    }

    private func buildSidebar(_ stack: NSStackView) {
        guard let host = host else { return }
        let show = host.settingsCollection.sidebarItems

        stack.addArrangedSubview(sectionTitle("分组显示"))
        let groups: [(String, String)] = [
            ("工作区".localized, "workspaces"),
            ("文件夹视图".localized, "folderViews"),
            ("共享".localized, "shared"),
            ("收藏".localized, "favorites"),
            ("位置".localized, "locations"),
            ("远程服务器".localized, "remoteServers"),
            ("标签".localized, "tags")
        ]
        stack.addArrangedSubview(checkGrid(groups, columns: 2, values: show) { key, on in
            host.settingsSetSidebarItem(key, on)
            self.refreshIfVisible()
        })

        stack.addArrangedSubview(sectionTitle("收藏项目"))
        let favKeys: [(String, String)] = [
            ("最近使用".localized, "recents"),
            ("家目录".localized, "favHome"),
            ("桌面".localized, "favDesktop"),
            ("文稿".localized, "favDocuments"),
            ("下载".localized, "favDownloads"),
            ("图片".localized, "favPictures"),
            ("影片".localized, "favMovies"),
            ("音乐".localized, "favMusic"),
            ("应用程序".localized, "favApplications"),
            ("自定义收藏".localized, "customFavorites")
        ]
        stack.addArrangedSubview(checkGrid(favKeys, columns: 2, values: show) { key, on in
            host.settingsSetSidebarItem(key, on)
            self.refreshIfVisible()
        })

        stack.addArrangedSubview(sectionTitle("位置项目"))
        let locKeys: [(String, String)] = [
            ("iCloud Drive", "locICloud"),
            ("家目录".localized, "locHome"),
            ("磁盘与卷".localized, "locDisks"),
            ("废纸篓".localized, "locTrash")
        ]
        stack.addArrangedSubview(checkGrid(locKeys, columns: 2, values: show) { key, on in
            host.settingsSetSidebarItem(key, on)
        })

        stack.addArrangedSubview(actionButton("恢复默认显示".localized) {
            host.settingsResetSidebarItems()
            self.refreshIfVisible()
        })

        stack.addArrangedSubview(sectionTitle("自定义收藏"))
        let favorites = host.settingsWorkspace.favorites
        if favorites.isEmpty {
            let empty = NSTextField(labelWithString: "暂无自定义收藏，可点击下方按钮添加。".localized)
            empty.font = AppFonts.font(12)
            empty.textColor = .secondaryLabelColor
            stack.addArrangedSubview(empty)
        } else {
            for path in favorites {
                stack.addArrangedSubview(favoriteRow(path) {
                    host.settingsRemoveFavorite(path)
                    self.refreshIfVisible()
                })
            }
        }
        stack.addArrangedSubview(actionButton("添加收藏…".localized) {
            host.settingsAddFavorite()
            self.refreshIfVisible()
        })
    }

    private func buildCanvas(_ stack: NSStackView) {
        guard let host = host else { return }
        let ws = host.settingsWorkspace

        stack.addArrangedSubview(sectionTitle("排布方式"))
        stack.addArrangedSubview(popupRow("默认排布".localized,
                                          options: LayoutMode.allCases.map { $0.rawValue.localized },
                                          selected: LayoutMode.allCases.firstIndex(of: ws.layoutMode) ?? 0) { idx in
            guard let m = LayoutMode.allCases[safe: idx] else { return }
            host.settingsSetLayoutMode(m.rawValue)
        })

        stack.addArrangedSubview(sectionTitle("画布快照"))
        stack.addArrangedSubview(actionButton("保存当前快照…".localized) {
            host.settingsSaveSnapshot()
            self.refreshIfVisible()
        })
        let snapshots = host.settingsCollection.snapshots
        if snapshots.isEmpty {
            let empty = NSTextField(labelWithString: "暂无快照。".localized)
            empty.font = AppFonts.font(12)
            empty.textColor = .secondaryLabelColor
            stack.addArrangedSubview(empty)
        } else {
            for snap in snapshots {
                stack.addArrangedSubview(snapshotRow(snap,
                    onRestore: {
                        host.settingsRestoreSnapshot(snap.id)
                        self.refreshIfVisible()
                    },
                    onDelete: {
                        host.settingsDeleteSnapshot(snap.id)
                        self.refreshIfVisible()
                    }))
            }
        }
    }

    private func promptCustomFontSize(host: SettingsHost) {
        let alert = NSAlert()
        alert.messageText = "自定义字号".localized
        alert.informativeText = "输入 8 至 20 之间的字号（pt）。".localized
        alert.addButton(withTitle: "确定".localized)
        alert.addButton(withTitle: "取消".localized)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 24))
        field.stringValue = "\(Int(host.settingsCollection.fontSize.rounded()))"
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let size = Double(field.stringValue), size >= 8, size <= 20 else { return }
        host.settingsApplyFontSize(size)
        refreshIfVisible()
    }

    // MARK: - 控件工厂

    private func sectionTitle(_ title: String) -> NSView {
        let box = NSStackView()
        box.orientation = .vertical
        box.alignment = .leading
        box.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: title)
        label.font = AppFonts.font(13, weight: .semibold)
        label.textColor = .labelColor
        box.addArrangedSubview(label)
        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.separatorColor.cgColor
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        box.addArrangedSubview(line)
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalTo: box.widthAnchor),
            line.widthAnchor.constraint(equalTo: box.widthAnchor)
        ])
        return box
    }

    private func popupRow(_ title: String, options: [String], selected: Int,
                          onChange: @escaping (Int) -> Void) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: title)
        label.font = AppFonts.font(12.5)
        label.textColor = .labelColor
        label.widthAnchor.constraint(equalToConstant: 132).isActive = true
        let popup = ActionPopup(options: options, selected: selected, onSelect: onChange)
        popup.font = AppFonts.font(12.5)
        row.addArrangedSubview(label)
        row.addArrangedSubview(popup)
        NSLayoutConstraint.activate([popup.widthAnchor.constraint(equalToConstant: 220)])
        return row
    }

    private func checkRow(_ title: String, on: Bool, onChange: @escaping (Bool) -> Void) -> NSView {
        let btn = ActionCheck(title: title, on: on, onChange: onChange)
        btn.font = AppFonts.font(12.5)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    private func checkGrid(_ items: [(String, String)], columns: Int,
                           values: SidebarItems, onChange: @escaping (String, Bool) -> Void) -> NSView {
        let grid = NSStackView()
        grid.orientation = .horizontal
        grid.alignment = .top
        grid.spacing = 24
        grid.translatesAutoresizingMaskIntoConstraints = false
        let perColumn = (items.count + columns - 1) / columns
        for col in 0..<columns {
            let column = NSStackView()
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = 7
            column.translatesAutoresizingMaskIntoConstraints = false
            for (title, key) in items.dropFirst(col * perColumn).prefix(perColumn) {
                column.addArrangedSubview(checkRow(title, on: values[key]) { on in onChange(key, on) })
            }
            grid.addArrangedSubview(column)
        }
        return grid
    }

    private func actionButton(_ title: String, onClick: @escaping () -> Void) -> NSView {
        let btn = ActionButton(title: title, onClick: onClick)
        btn.bezelStyle = .rounded
        btn.font = AppFonts.font(12)
        btn.contentTintColor = .controlAccentColor
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    private func favoriteRow(_ path: String, onDelete: @escaping () -> Void) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        row.layer?.cornerRadius = 6

        let title = NSTextField(labelWithString: (path as NSString).lastPathComponent)
        title.font = AppFonts.font(12.5, weight: .medium)
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = NSTextField(labelWithString: path)
        detail.font = AppFonts.font(10.5)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        text.translatesAutoresizingMaskIntoConstraints = false

        let del = actionButton("删除".localized, onClick: onDelete)
        row.addArrangedSubview(text)
        row.addArrangedSubview(del)
        NSLayoutConstraint.activate([text.widthAnchor.constraint(lessThanOrEqualToConstant: 440)])
        return row
    }

    private func snapshotRow(_ snap: CanvasSnapshot, onRestore: @escaping () -> Void,
                             onDelete: @escaping () -> Void) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        row.layer?.cornerRadius = 6

        let title = NSTextField(labelWithString: snap.name)
        title.font = AppFonts.font(12.5, weight: .medium)
        title.textColor = .labelColor
        let detail = NSTextField(labelWithString: L10n.fmt("%@ · %@ 张卡片",
                                                          String(Formatters.absoluteDate(snap.createdAt)),
                                                          String(snap.nodes.count)))
        detail.font = AppFonts.font(10.5)
        detail.textColor = .secondaryLabelColor
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        text.translatesAutoresizingMaskIntoConstraints = false

        let restore = actionButton("恢复".localized, onClick: onRestore)
        let del = actionButton("删除".localized, onClick: onDelete)
        row.addArrangedSubview(text)
        row.addArrangedSubview(restore)
        row.addArrangedSubview(del)
        return row
    }
}

// MARK: - 带闭包回调的轻量控件

private final class ActionButton: NSButton {
    var onClick: (() -> Void)?

    convenience init(title: String, onClick: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        self.onClick = onClick
        self.target = self
        self.action = #selector(fire)
        self.sizeToFit()
    }

    @objc private func fire() { onClick?() }
}

private final class ActionCheck: NSButton {
    var onChange: ((Bool) -> Void)?

    convenience init(title: String, on: Bool, onChange: @escaping (Bool) -> Void) {
        self.init(frame: .zero)
        self.title = title
        self.setButtonType(.switch)
        self.state = on ? .on : .off
        self.onChange = onChange
        self.target = self
        self.action = #selector(fire)
        self.sizeToFit()
    }

    @objc private func fire() { onChange?(state == .on) }
}

private final class ActionPopup: NSPopUpButton {
    var onSelect: ((Int) -> Void)?

    convenience init(options: [String], selected: Int, onSelect: @escaping (Int) -> Void) {
        self.init(frame: .zero, pullsDown: false)
        self.addItems(withTitles: options)
        self.selectItem(at: max(0, min(selected, options.count - 1)))
        self.onSelect = onSelect
        self.target = self
        self.action = #selector(fire)
        self.sizeToFit()
    }

    @objc private func fire() { onSelect?(indexOfSelectedItem) }
}
