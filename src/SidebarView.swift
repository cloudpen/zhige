import AppKit

protocol SidebarDelegate: AnyObject {
    func sidebarDidSelectWorkspace(_ index: Int)
    func sidebarDidCreateWorkspace()
    func sidebarDidCloseWorkspace(_ index: Int)
    func sidebarDidRequestRenameWorkspace(_ index: Int)
    func sidebarDidRenameWorkspace(_ index: Int, to name: String)
    func sidebarDidOpenFolder(_ path: String)
    func sidebarDidFocusNode(_ id: UUID)
    func sidebarDidCloseNode(_ id: UUID)
    func sidebarDidToggleFinderColors()
    func sidebarDidSelectFinderTag(_ name: String)
    func sidebarDidOpenAllTags()
    func sidebarDidOpenTrash()
    func sidebarDidRequestItemSettings()
    func sidebarDidEjectVolume(_ path: String)
    func sidebarDidHideRecoveryVolume()
    func sidebarDidDeleteFavorite(_ path: String)
    func sidebarDidRequestRemoteConnection()
    func sidebarDidSelectRemoteConnection(_ id: UUID)
    func sidebarDidDisconnectRemoteConnection(_ id: UUID)
    func sidebarDidEditRemoteConnection(_ id: UUID)
    func sidebarDidDeleteRemoteConnection(_ id: UUID)
    func sidebarDidSyncRemoteConnection(_ id: UUID)
    func sidebarDidPullRemoteConnection(_ id: UUID)
    func sidebarDidSelectCollection(_ id: UUID)
    func sidebarDidCreateCollection()
    func sidebarDidToggleCardNotes()
}

enum SidebarTrailingAction {
    case none
    case close
    case eject
}

enum SidebarRow {
    case section(String)
    case collectionSection
    case collection(UUID, String, Int)
    case workspace(Int, String, Bool)
    case newWorkspace
    case newFolderView
    case folderView(CanvasNode, Bool)
    case cardNotes(Int, Bool)
    case shared
    case favorite(String, String, UUID?, String, Bool) // title, path, openedNodeID, symbol, isCustom
    case locations(String, String, String)       // title, path, symbol
    case ejectableVolume(String, String, String) // title, path, symbol
    case trash
    case finderColorsToggle(Bool)
    case finderTag(String, NSColor)
    case allTags
    case remoteConnection(RemoteConnection, RemoteSession)
    case newRemoteConnection

    var isSelectable: Bool {
        switch self {
        case .section, .collectionSection, .shared: return false
        default: return true
        }
    }

    var trailingAction: SidebarTrailingAction {
        switch self {
        case .workspace(let idx, _, _): return idx >= 0 ? .close : .none
        case .folderView: return .close
        case .favorite(_, _, _, _, true): return .close
        case .ejectableVolume(_, let path, _): return path == "/Volumes/Recovery" ? .none : .eject
        case .remoteConnection(_, let session): return session.isConnected ? .eject : .close
        default: return .none
        }
    }

    var hasCloseButton: Bool { trailingAction == .close }
}

final class SidebarView: NSView {
    weak var delegate: SidebarDelegate?
    var colors: ThemeColors {
        didSet {
            iconCache.removeAllObjects()
            invalidate()
        }
    }
    var rows: [SidebarRow] = []
    var activeWorkspaceIndex: Int = 0
    var activeNodeID: UUID?
    var activeCollectionID: UUID?
    private var hoverRow: Int = -1
    private var pressedRow: Int = -1
    private let rowHeight: CGFloat = 30
    private let sectionHeight: CGFloat = 26
    /// 侧栏图标按“符号名＋着色＋尺寸”缓存，避免每次重绘都做 CoreUI 符号查找与着色
    private let iconCache = NSCache<NSString, NSImage>()
    /// 侧栏整块渲染结果缓存：仅在行数据、选中态、悬停态或尺寸变化时重建
    private var cachedSidebar: NSImage?
    private var cachedSize: NSSize = .zero
    private var cachedScale: CGFloat = 0
    private var contentDirty = true

    init(colors: ThemeColors) {
        self.colors = colors
        super.init(frame: .zero)
        iconCache.countLimit = 400
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.isOpaque = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    func refresh(rows: [SidebarRow], activeWorkspaceIndex: Int, activeNodeID: UUID?,
                 activeCollectionID: UUID? = nil) {
        self.rows = rows
        self.activeWorkspaceIndex = activeWorkspaceIndex
        self.activeNodeID = activeNodeID
        self.activeCollectionID = activeCollectionID
        recalculateHeight()
        invalidate()
    }

    /// 仅在行数据、选中态、悬停态、主题或尺寸变化时主动触发重绘
    private func invalidate() {
        contentDirty = true
        needsDisplay = true
        layer?.setNeedsDisplay()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if cachedSize != newSize { invalidate() }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
        if let clip = superview {
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(clipFrameDidChange(_:)),
                                                   name: NSView.frameDidChangeNotification, object: clip)
        }
        // 滚动容器完成布局后才有真实高度，补算一次，避免文档视图矮于可视区而被压到底部
        DispatchQueue.main.async { [weak self] in self?.recalculateHeight() }
    }

    @objc private func clipFrameDidChange(_ note: Notification) {
        recalculateHeight()
    }

    /// 按实际可见区域重算 documentView 高度；用 clipView 高度而非自身 bounds.height，
    /// 避免曾经出现滚动条后 documentView 无法缩回、滚动条一直残留。
    func recalculateHeight() {
        var total: CGFloat = 8
        for row in rows { total += height(for: row) }
        total += 12
        let visibleHeight = (superview as? NSClipView)?.bounds.height ?? bounds.height
        let newHeight = max(total, visibleHeight)
        if abs(frame.height - newHeight) > 0.5 {
            frame.size = NSSize(width: frame.width, height: newHeight)
        }
    }

    private func height(for row: SidebarRow) -> CGFloat {
        if case .section = row { return sectionHeight }
        return rowHeight
    }

    private func rowIndex(at y: CGFloat) -> Int {
        var cursor: CGFloat = 8
        for (idx, row) in rows.enumerated() {
            let h = height(for: row)
            if y >= cursor && y < cursor + h { return idx }
            cursor += h
        }
        return -1
    }

    private func rowRect(_ idx: Int) -> NSRect {
        var cursor: CGFloat = 8
        for i in 0..<idx { cursor += height(for: rows[i]) }
        return NSRect(x: 6, y: cursor, width: bounds.width - 12, height: height(for: rows[idx]))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        // 使用 .inVisibleRect，避免视图初始 bounds 为零时跟踪区域失效、悬停删除按钮不出现
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = rowIndex(at: p.y)
        if idx != hoverRow {
            hoverRow = idx
            invalidate()
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverRow = -1
        invalidate()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        pressedRow = rowIndex(at: p.y)
        if event.clickCount == 2, pressedRow >= 0, pressedRow < rows.count,
           case .workspace(let wsIdx, _, _) = rows[pressedRow], wsIdx >= 0 {
            delegate?.sidebarDidRequestRenameWorkspace(wsIdx)
            pressedRow = -1
        }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = rowIndex(at: p.y)
        guard idx == pressedRow, idx >= 0, idx < rows.count else { pressedRow = -1; return }
        pressedRow = -1
        let row = rows[idx]
        let r = rowRect(idx)
        if case .collectionSection = row {
            // 避开侧栏右侧滚动条，与绘制的 ＋ 按钮位置对齐
            if p.x >= r.maxX - 42 && p.x <= r.maxX - 14 {
                delegate?.sidebarDidCreateCollection()
            }
            return
        }
        if p.x > r.maxX - 26 {
            if row.trailingAction == .eject {
                if case .ejectableVolume(_, let path, _) = row {
                    delegate?.sidebarDidEjectVolume(path)
                }
                return
            }
            if row.trailingAction != .none {
                handle(row, closeHit: true)
                return
            }
        }
        handle(row, closeHit: false)
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = rowIndex(at: p.y)
        if idx >= 0, idx < rows.count,
           case .workspace(let wsIdx, _, _) = rows[idx], wsIdx >= 0 {
            let menu = NSMenu()
            let rename = NSMenuItem(title: "重命名工作区…".localized, action: #selector(contextRenameWorkspace(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = wsIdx
            menu.addItem(rename)
            let close = NSMenuItem(title: "关闭工作区".localized, action: #selector(contextCloseWorkspace(_:)), keyEquivalent: "")
            close.target = self
            close.representedObject = wsIdx
            menu.addItem(close)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return
        }
        if idx >= 0, idx < rows.count, case .remoteConnection(let conn, let session) = rows[idx] {
            let menu = NSMenu()
            let toggle = NSMenuItem(title: (session.isConnected ? "断开连接".localized : "连接".localized),
                                    action: #selector(contextToggleRemote(_:)), keyEquivalent: "")
            toggle.target = self
            toggle.representedObject = conn.id
            menu.addItem(toggle)
            if session.mode == .sftpMirror {
                let push = NSMenuItem(title: "上传本地更改到服务器".localized,
                                      action: #selector(contextSyncRemote(_:)), keyEquivalent: "")
                push.target = self
                push.representedObject = conn.id
                menu.addItem(push)
                let pull = NSMenuItem(title: "从服务器重新拉取".localized,
                                      action: #selector(contextPullRemote(_:)), keyEquivalent: "")
                pull.target = self
                pull.representedObject = conn.id
                menu.addItem(pull)
            }
            menu.addItem(NSMenuItem.separator())
            let edit = NSMenuItem(title: "编辑连接…".localized, action: #selector(contextEditRemote(_:)), keyEquivalent: "")
            edit.target = self
            edit.representedObject = conn.id
            menu.addItem(edit)
            let del = NSMenuItem(title: "删除连接".localized, action: #selector(contextDeleteRemote(_:)), keyEquivalent: "")
            del.target = self
            del.representedObject = conn.id
            menu.addItem(del)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return
        }
        if idx >= 0, idx < rows.count, case .favorite(_, let path, _, _, let isCustom) = rows[idx] {
            let menu = NSMenu()
            let open = NSMenuItem(title: "在 Finder 中显示".localized, action: #selector(contextRevealFavorite(_:)), keyEquivalent: "")
            open.target = self
            open.representedObject = path
            menu.addItem(open)
            let reveal = NSMenuItem(title: "打开文件夹到画布".localized, action: #selector(contextOpenFavorite(_:)), keyEquivalent: "")
            reveal.target = self
            reveal.representedObject = path
            menu.addItem(reveal)
            if isCustom {
                menu.addItem(NSMenuItem.separator())
                let remove = NSMenuItem(title: "删除收藏".localized, action: #selector(contextDeleteFavorite(_:)), keyEquivalent: "")
                remove.target = self
                remove.representedObject = path
                menu.addItem(remove)
            }
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return
        }
        if idx >= 0, idx < rows.count,
           case .ejectableVolume(_, let path, _) = rows[idx], path == "/Volumes/Recovery" {
            let menu = NSMenu()
            let hide = NSMenuItem(title: "隐藏恢复卷".localized,
                                  action: #selector(contextHideRecovery(_:)), keyEquivalent: "")
            hide.target = self
            menu.addItem(hide)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return
        }
        delegate?.sidebarDidRequestItemSettings()
    }

    @objc private func contextHideRecovery(_ sender: NSMenuItem) {
        delegate?.sidebarDidHideRecoveryVolume()
    }

    @objc private func contextRevealFavorite(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func contextOpenFavorite(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        delegate?.sidebarDidOpenFolder(path)
    }

    @objc private func contextDeleteFavorite(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        delegate?.sidebarDidDeleteFavorite(path)
    }

    @objc private func contextRenameWorkspace(_ sender: NSMenuItem) {
        guard let idx = sender.representedObject as? Int else { return }
        delegate?.sidebarDidRequestRenameWorkspace(idx)
    }

    @objc private func contextCloseWorkspace(_ sender: NSMenuItem) {
        guard let idx = sender.representedObject as? Int else { return }
        delegate?.sidebarDidCloseWorkspace(idx)
    }

    @objc private func contextToggleRemote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        if RemoteConnectionManager.shared.isConnected(id) {
            delegate?.sidebarDidDisconnectRemoteConnection(id)
        } else {
            delegate?.sidebarDidSelectRemoteConnection(id)
        }
    }

    @objc private func contextSyncRemote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        delegate?.sidebarDidSyncRemoteConnection(id)
    }

    @objc private func contextPullRemote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        delegate?.sidebarDidPullRemoteConnection(id)
    }

    @objc private func contextEditRemote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        delegate?.sidebarDidEditRemoteConnection(id)
    }

    @objc private func contextDeleteRemote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        delegate?.sidebarDidDeleteRemoteConnection(id)
    }

    private func handle(_ row: SidebarRow, closeHit: Bool) {
        switch row {
        case .workspace(let idx, _, _):
            if closeHit { delegate?.sidebarDidCloseWorkspace(idx) }
            else { delegate?.sidebarDidSelectWorkspace(idx) }
        case .newWorkspace:
            delegate?.sidebarDidCreateWorkspace()
        case .newFolderView:
            delegate?.sidebarDidOpenFolder(NSHomeDirectory())
        case .folderView(let node, _):
            if closeHit { delegate?.sidebarDidCloseNode(node.id) }
            else { delegate?.sidebarDidFocusNode(node.id) }
        case .favorite(_, let path, let nodeID, _, let isCustom):
            if closeHit {
                if isCustom { delegate?.sidebarDidDeleteFavorite(path) }
            } else if let nodeID = nodeID {
                delegate?.sidebarDidFocusNode(nodeID)
            } else {
                delegate?.sidebarDidOpenFolder(path)
            }
        case .locations(_, let path, _), .ejectableVolume(_, let path, _):
            delegate?.sidebarDidOpenFolder(path)
        case .remoteConnection(let conn, let session):
            if closeHit {
                if session.isConnected { delegate?.sidebarDidDisconnectRemoteConnection(conn.id) }
                else { delegate?.sidebarDidDeleteRemoteConnection(conn.id) }
            } else {
                delegate?.sidebarDidSelectRemoteConnection(conn.id)
            }
        case .newRemoteConnection:
            delegate?.sidebarDidRequestRemoteConnection()
        case .trash:
            delegate?.sidebarDidOpenTrash()
        case .finderColorsToggle:
            delegate?.sidebarDidToggleFinderColors()
        case .finderTag(let name, _):
            delegate?.sidebarDidSelectFinderTag(name)
        case .allTags:
            delegate?.sidebarDidOpenAllTags()
        case .collection(let id, _, _):
            delegate?.sidebarDidSelectCollection(id)
        case .cardNotes:
            delegate?.sidebarDidToggleCardNotes()
        case .section, .collectionSection, .shared:
            break
        }
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        let scale = window?.backingScaleFactor ?? 2
        if contentDirty || cachedSidebar == nil || cachedSize != bounds.size || cachedScale != scale {
            if let img = renderSidebar(scale: scale) {
                cachedSidebar = img
                cachedSize = bounds.size
                cachedScale = scale
                contentDirty = false
            }
        }
        cachedSidebar?.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1,
                            respectFlipped: true, hints: nil)
    }

    /// 把整块侧栏渲染进一张位图。
    /// 关键：用 NSGraphicsContext(cgContext:flipped:true) 明确告知 AppKit 为翻转坐标系，
    /// 文本与 SF Symbol 才会按正立方向绘制；直接翻 CGContext 会让 NSGraphicsContext 仍以为未翻转，字和图标上下颠倒。
    private func renderSidebar(scale: CGFloat) -> NSImage? {
        let size = bounds.size
        let pw = Int((size.width * scale).rounded())
        let ph = Int((size.height * scale).rounded())
        guard pw > 0, ph > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let base = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = size
        let cg = base.cgContext
        // 位图上下文默认按像素计量，先放大到点位再翻转 y，内容才会铺满 Retina 位图并贴顶
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)
        let flippedCtx = NSGraphicsContext(cgContext: cg, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = flippedCtx
        drawContent(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: size)
        img.addRepresentation(rep)
        return img
    }

    private func drawContent(in bounds: NSRect) {
        // 不透明底色：侧栏只在行数据、选中态或悬停态变化时重建缓存，不参与毛玻璃实时合成
        let isDarkSidebar = colors.sidebar.brightnessComponent < 0.5
        colors.sidebar.setFill()
        bounds.fill()

        // 顶部薄薄一层高光，保留通透的玻璃质感
        let sheen = isDarkSidebar ? 0.06 : 0.24
        if let gradient = NSGradient(starting: NSColor.white.withAlphaComponent(sheen),
                                     ending: NSColor.white.withAlphaComponent(0)) {
            gradient.draw(in: bounds, angle: 270)
        }

        // 与画布之间的柔和发丝分隔线
        colors.primary.withAlphaComponent(0.10).setFill()
        NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()

        for (idx, row) in rows.enumerated() {
            let r = rowRect(idx)
            let sectionAttrs: [NSAttributedString.Key: Any] = [
                .font: AppFonts.font(11, weight: .semibold),
                .foregroundColor: colors.secondary
            ]
            if case .section(let title) = row {
                (title as NSString).draw(in: NSRect(x: 14, y: r.minY + 7, width: r.width - 20, height: 16), withAttributes: sectionAttrs)
                continue
            }
            if case .collectionSection = row {
                ("选集".localized as NSString).draw(
                    in: NSRect(x: 14, y: r.minY + 7, width: r.width - 42, height: 16),
                    withAttributes: sectionAttrs)
                let plusRect = NSRect(x: r.maxX - 32, y: r.minY + 5, width: 16, height: 16)
                if hoverRow == idx {
                    colors.rowHover.setFill()
                    NSBezierPath(roundedRect: plusRect, xRadius: 4, yRadius: 4).fill()
                }
                drawIcon(symbol: "plus", tint: hoverRow == idx ? colors.primary : colors.secondary, in: plusRect)
                continue
            }

            let selected = isSelected(row)
            if selected || hoverRow == idx {
                let bg = selected ? colors.sidebarSelected : colors.rowHover
                bg.setFill()
                NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            }

            let (title, symbol, tint) = display(for: row)
            let ir = NSRect(x: r.minX + 8, y: r.minY + 6, width: 18, height: 18)
            if case .finderTag(_, let color) = row {
                let d: CGFloat = 11
                let dot = NSRect(x: ir.minX + 2, y: ir.midY - d / 2, width: d, height: d)
                color.setFill()
                NSBezierPath(ovalIn: dot).fill()
            } else {
                drawIcon(symbol: symbol, tint: tint, in: ir)
            }

            let textAttrs: [NSAttributedString.Key: Any] = [
                .font: AppFonts.font(13, weight: selected ? .medium : .regular),
                .foregroundColor: colors.primary
            ]
            let badgeCount: Int? = {
                if case .collection(_, _, let count) = row { return count }
                if case .cardNotes(let count, _) = row, count > 0 { return count }
                return nil
            }()
            let maxW = r.width - (row.trailingAction == .none ? 36 : 58) - (badgeCount == nil ? 0 : 26)
            (title as NSString).draw(in: NSRect(x: r.minX + 33, y: r.minY + 6, width: maxW, height: 18), withAttributes: textAttrs)
            if let badgeCount {
                let cnt = "\(badgeCount)" as NSString
                let cattrs: [NSAttributedString.Key: Any] = [
                    .font: AppFonts.font(11),
                    .foregroundColor: colors.secondary
                ]
                let cw = cnt.size(withAttributes: cattrs).width
                cnt.draw(in: NSRect(x: r.maxX - cw - 12, y: r.minY + 7, width: cw + 4, height: 16),
                         withAttributes: cattrs)
            }

            if row.trailingAction == .eject {
                // 挂载卷的退出按钮常显，避免悬停才能发现
                let tint = hoverRow == idx ? Palette.color(0) : colors.primary.withAlphaComponent(0.55)
                let er = NSRect(x: r.maxX - 23, y: r.minY + 7, width: 16, height: 16)
                if let icon = cachedIcon(symbol: "eject", palette: [tint], size: er.size) {
                    NSGraphicsContext.saveGraphicsState()
                    icon.draw(in: er, from: .zero, operation: .sourceOver, fraction: 1,
                              respectFlipped: true, hints: nil)
                    NSGraphicsContext.restoreGraphicsState()
                }
            } else if row.hasCloseButton {
                // 自定义收藏的删除按钮常显，其余行在选中或悬停时显示
                let customFavorite: Bool = {
                    if case .favorite(_, _, _, _, true) = row { return true }
                    return false
                }()
                let emphasized = selected || hoverRow == idx
                if customFavorite || emphasized {
                    let tint = colors.secondary.withAlphaComponent(emphasized ? 1 : 0.72)
                    let xr = NSRect(x: r.maxX - 22, y: r.minY + 7, width: 14, height: 14)
                    if let icon = cachedIcon(symbol: "xmark", palette: [tint], size: xr.size,
                                             pointSize: 10, weight: .semibold) {
                        NSGraphicsContext.saveGraphicsState()
                        icon.draw(in: xr, from: .zero, operation: .sourceOver, fraction: 1,
                                  respectFlipped: true, hints: nil)
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
            }
        }
    }

    /// 参照 macOS Finder / Trellis 侧栏的彩色、描边双色图标
    private func drawIcon(symbol: String, tint: NSColor?, in rect: NSRect) {
        let orange = NSColor(srgbRed: 1.000, green: 0.584, blue: 0.000, alpha: 1)
        let blue = NSColor(srgbRed: 0.000, green: 0.478, blue: 1.000, alpha: 1)
        let green = NSColor(srgbRed: 0.204, green: 0.784, blue: 0.349, alpha: 1)
        let red = NSColor(srgbRed: 1.000, green: 0.231, blue: 0.188, alpha: 1)
        let outline = colors.primary.withAlphaComponent(0.78)
        let palette: [NSColor]
        switch symbol {
        case "house", "house.fill": palette = [orange]
        case "arrow.down.circle.fill": palette = [.white, blue]
        case "photo.fill": palette = [.white, green]
        case "music.note": palette = [red]
        case "folder", "folder.fill": palette = [blue]
        case "checkmark.circle.fill": palette = [.white, NSColor.controlAccentColor]
        default: palette = [tint ?? outline]
        }
        guard let icon = cachedIcon(symbol: symbol, palette: palette, size: rect.size) else { return }
        NSGraphicsContext.saveGraphicsState()
        icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                  respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func colorKey(_ color: NSColor) -> String {
        let rgb = color.usingColorSpace(.deviceRGB) ?? color
        return String(format: "%.2f,%.2f,%.2f,%.2f",
                      rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent)
    }

    private func cachedIcon(symbol: String, palette: [NSColor], size: NSSize,
                            pointSize: CGFloat? = nil,
                            weight: NSFont.Weight = .regular) -> NSImage? {
        let w = Int(size.width.rounded()), h = Int(size.height.rounded())
        let key = "\(symbol)|\(palette.map(colorKey).joined(separator: ";"))|\(w)x\(h)|\(pointSize ?? -1)|\(weight.rawValue)" as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        guard let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else { return nil }
        let cfg: NSImage.SymbolConfiguration
        if let pointSize {
            cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
                .applying(NSImage.SymbolConfiguration(paletteColors: palette))
        } else {
            cfg = NSImage.SymbolConfiguration(paletteColors: palette)
        }
        let colored = img.withSymbolConfiguration(cfg) ?? img
        colored.size = size
        iconCache.setObject(colored, forKey: key)
        return colored
    }

    private func isSelected(_ row: SidebarRow) -> Bool {
        switch row {
        case .workspace(let idx, _, _): return idx == activeWorkspaceIndex
        case .folderView(let node, _): return node.id == activeNodeID
        case .collection(let id, _, _): return id == activeCollectionID
        case .cardNotes(_, let open): return open
        default: return false
        }
    }

    private func display(for row: SidebarRow) -> (String, String, NSColor?) {
        switch row {
        case .section, .collectionSection: return ("", "", nil)
        case .collection(_, let name, _): return (name, "square.stack", nil)
        case .workspace(_, let name, _): return (name, "square.grid.2x2", nil)
        case .newWorkspace: return ("新建工作区".localized, "plus", nil)
        case .newFolderView: return ("新建文件夹视图".localized, "plus", nil)
        case .folderView(let node, _): return (node.name, "folder", nil)
        case .cardNotes: return ("卡片便签".localized, "note.text", nil)
        case .shared: return ("共享".localized, "person.2", nil)
        case .favorite(let title, _, _, let symbol, _): return (title, symbol, nil)
        case .locations(let title, _, let symbol): return (title, symbol, nil)
        case .ejectableVolume(let title, _, let symbol): return (title, symbol, nil)
        case .trash: return ("废纸篓".localized, "trash", nil)
        case .finderColorsToggle(let on):
            return ("允许 Finder 颜色…".localized, on ? "checkmark.circle.fill" : "tag", nil)
        case .finderTag(let name, let color): return (name, "circle.fill", color)
        case .allTags: return ("所有标签…".localized, "tag", nil)
        case .remoteConnection(let conn, let session):
            switch session.state {
            case .connected:
                return (conn.name, conn.protocolKind == .smb ? "network" : "server.rack", Palette.color(0))
            case .connecting:
                return (conn.name, "arrow.triangle.2.circlepath", colors.secondary)
            case .error:
                return (conn.name, "exclamationmark.triangle", .systemRed)
            case .disconnected:
                return (conn.name, "server.rack", colors.secondary)
            }
        case .newRemoteConnection: return ("连接服务器…".localized, "plus", nil)
        }
    }
}
