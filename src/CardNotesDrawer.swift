import AppKit

/// 便签目标卡片当前状态
enum CardNoteEntryState: Equatable {
    case onCanvas
    case minimized
    case notOpen
    case invalid
}

/// 便签抽屉中的一条记录
struct CardNoteEntry {
    let key: String
    let text: String
    let colorHex: String
    let updatedAt: Date
    let title: String
    let detail: String
    let path: String?
    let isCollection: Bool
    let state: CardNoteEntryState
    let accent: NSColor
}

private final class NotesFlippedView: NSView {
    override var isFlipped: Bool { true }
    var onMouseDown: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }
}

/// 卡片便签浮动抽屉：默认隐藏，从右侧浮出，列出当前工作区全部便签并支持行内编辑与定位卡片
final class CardNotesDrawer: NSView, NSSearchFieldDelegate {
    var onClose: (() -> Void)?
    var onLocate: ((String) -> Void)?
    var onUpdateNote: ((String, String, String) -> Void)?
    var onClearNote: ((String) -> Void)?
    var onClearInvalid: (() -> Void)?
    var onEditingEnded: (() -> Void)?

    private enum Filter: Int {
        case all = 0
        case canvas = 1
        case notOpen = 2
        case invalid = 3
    }

    private var allEntries: [CardNoteEntry] = []
    private var filter: Filter = .all
    private var query: String = ""
    private var invalidCount: Int = 0
    private(set) var colors: ThemeColors = Formatters.colorForTheme(.light, palette: .paper, style: .classic)

    private let titleLabel = NSTextField(labelWithString: "卡片便签".localized)
    private let countLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let searchField = NSSearchField()
    private let filterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let scrollView = NSScrollView()
    private let rowsContainer = NotesFlippedView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let footerHint = NSTextField(labelWithString: "点击便签文字直接编辑 · 定位后抽屉保持打开".localized)
    private let clearInvalidButton = NSButton()
    private let leftLine = NSView()
    private var rowViews: [CardNoteRowView] = []

    private let headerHeight: CGFloat = 78
    private let footerHeight: CGFloat = 34

    /// 是否正有抽屉里的便签文字处于编辑状态（不含搜索框的字段编辑器）
    var isEditingText: Bool {
        rowViews.contains { $0.isEditingNoteText }
    }

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        endEditing()
        super.mouseDown(with: event)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.16
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: -2, height: 0)
        buildUI()
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        titleLabel.font = AppFonts.font(15, weight: .semibold)
        addSubview(titleLabel)

        countLabel.font = AppFonts.font(11.5)
        addSubview(countLabel)

        closeButton.isBordered = false
        closeButton.bezelStyle = .inline
        closeButton.setButtonType(.momentaryChange)
        closeButton.title = ""
        if let img = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭".localized) {
            closeButton.image = img.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium))
        }
        closeButton.imageScaling = .scaleProportionallyDown
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.toolTip = "关闭".localized
        addSubview(closeButton)

        searchField.translatesAutoresizingMaskIntoConstraints = true
        searchField.font = AppFonts.font(12)
        searchField.placeholderString = "搜索便签、卡片或路径".localized
        searchField.sendsSearchStringImmediately = true
        searchField.sendsWholeSearchString = false
        searchField.delegate = self
        addSubview(searchField)

        filterPopup.controlSize = .small
        filterPopup.font = AppFonts.font(11.5)
        filterPopup.addItems(withTitles: [
            "全部".localized, "画布中".localized, "未打开".localized, "已失效".localized
        ])
        filterPopup.selectItem(at: 0)
        filterPopup.target = self
        filterPopup.action = #selector(filterChanged)
        addSubview(filterPopup)

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.documentView = rowsContainer
        rowsContainer.onMouseDown = { [weak self] in self?.endEditing() }
        addSubview(scrollView)

        emptyLabel.font = AppFonts.font(12)
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        addSubview(emptyLabel)

        footerHint.font = AppFonts.font(11)
        footerHint.lineBreakMode = .byTruncatingTail
        addSubview(footerHint)

        clearInvalidButton.bezelStyle = .rounded
        clearInvalidButton.controlSize = .small
        clearInvalidButton.font = AppFonts.font(11)
        clearInvalidButton.target = self
        clearInvalidButton.action = #selector(clearInvalidTapped)
        addSubview(clearInvalidButton)

        leftLine.wantsLayer = true
        addSubview(leftLine)
    }

    func applyTheme(_ newColors: ThemeColors? = nil) {
        if let c = newColors { colors = c }
        let isDark = colors.canvas.brightnessComponent < 0.5
        appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        layer?.backgroundColor = colors.card.cgColor
        leftLine.layer?.backgroundColor = colors.separator.cgColor
        titleLabel.textColor = colors.primary
        countLabel.textColor = colors.secondary
        closeButton.contentTintColor = colors.secondary
        emptyLabel.textColor = colors.secondary
        footerHint.textColor = colors.secondary
        for row in rowViews { row.applyTheme(colors) }
        needsLayout = true
    }

    /// 外部入口刷新列表；编辑便签文字期间不重建行，待结束编辑后由 onEditingEnded 触发重载
    func reload(entries: [CardNoteEntry], colors: ThemeColors, invalidCount: Int) {
        self.allEntries = entries
        self.invalidCount = invalidCount
        applyTheme(colors)
        updateHeaderAndFooter()
        if isEditingText { return }
        applyFilter()
    }

    /// 结束正在进行的行内编辑
    func endEditing() {
        if isEditingText { window?.makeFirstResponder(nil) }
    }

    private func updateHeaderAndFooter() {
        countLabel.stringValue = L10n.fmt("共 %@ 条", String(allEntries.count))
        countLabel.sizeToFit()
        clearInvalidButton.isHidden = invalidCount == 0
        clearInvalidButton.title = L10n.fmt("清除失效便签（%@）", String(invalidCount))
        clearInvalidButton.sizeToFit()
        needsLayout = true
    }

    private func applyFilter() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = allEntries.filter { entry in
            let stateOK: Bool
            switch filter {
            case .all: stateOK = true
            case .canvas: stateOK = entry.state == .onCanvas || entry.state == .minimized
            case .notOpen: stateOK = entry.state == .notOpen
            case .invalid: stateOK = entry.state == .invalid
            }
            guard stateOK else { return false }
            guard !q.isEmpty else { return true }
            if entry.text.lowercased().contains(q) { return true }
            if entry.title.lowercased().contains(q) { return true }
            if entry.detail.lowercased().contains(q) { return true }
            if let p = entry.path, p.lowercased().contains(q) { return true }
            return false
        }
        rebuildRows(filtered)
    }

    private func rebuildRows(_ entries: [CardNoteEntry]) {
        for row in rowViews { row.removeFromSuperview() }
        rowViews.removeAll()
        for entry in entries {
            let row = CardNoteRowView(entry: entry, colors: colors)
            row.onEdit = { [weak self, weak row] text in
                guard let self = self, let row = row else { return }
                self.layoutContent()
                self.onUpdateNote?(row.entry.key, text, row.entry.colorHex)
            }
            row.onHeightChange = { [weak self] in self?.layoutContent() }
            row.onEditEnded = { [weak self] in
                guard let self = self else { return }
                if self.onEditingEnded != nil {
                    self.onEditingEnded?()
                } else {
                    self.applyFilter()
                }
            }
            row.onLocate = { [weak self] in
                self?.endEditing()
                self?.onLocate?(entry.key)
            }
            row.onClear = { [weak self] in
                self?.endEditing()
                self?.onClearNote?(entry.key)
            }
            rowsContainer.addSubview(row)
            rowViews.append(row)
        }
        emptyLabel.isHidden = !entries.isEmpty
        if entries.isEmpty {
            emptyLabel.stringValue = allEntries.isEmpty
                ? "当前工作区还没有卡片便签".localized
                : "没有匹配的便签".localized
        }
        layoutContent()
    }

    override func layout() {
        super.layout()
        layoutContent()
    }

    private func layoutContent() {
        let W = bounds.width
        guard W > 40, bounds.height > 80 else { return }

        titleLabel.sizeToFit()
        titleLabel.frame = NSRect(x: 14, y: 12, width: titleLabel.frame.width, height: 20)
        countLabel.frame = NSRect(x: titleLabel.frame.maxX + 8, y: 15, width: max(20, countLabel.frame.width), height: 16)
        closeButton.frame = NSRect(x: W - 12 - 24, y: 9, width: 24, height: 24)

        let popupW: CGFloat = 78
        let popupX = W - 12 - popupW
        filterPopup.frame = NSRect(x: popupX, y: headerHeight - 34, width: popupW, height: 24)
        searchField.frame = NSRect(x: 12, y: headerHeight - 34, width: popupX - 12 - 8, height: 24)

        let footerY = bounds.height - footerHeight
        let contentH = max(0, footerY - headerHeight)
        scrollView.frame = NSRect(x: 0, y: headerHeight, width: W, height: contentH)
        emptyLabel.frame = NSRect(x: 24, y: headerHeight + max(0, contentH / 2 - 10), width: W - 48, height: 20)

        let docW = max(220, scrollView.contentSize.width)
        var y: CGFloat = 0
        for row in rowViews {
            let h = row.applyLayout(width: docW)
            row.frame = NSRect(x: 0, y: y, width: docW, height: h)
            y += h
        }
        rowsContainer.frame = NSRect(x: 0, y: 0, width: docW,
                                     height: max(y, scrollView.contentSize.height))

        if clearInvalidButton.isHidden {
            footerHint.frame = NSRect(x: 14, y: footerY + (footerHeight - 16) / 2, width: W - 28, height: 16)
        } else {
            let bw = clearInvalidButton.frame.width
            clearInvalidButton.frame = NSRect(x: W - 12 - bw, y: footerY + (footerHeight - 22) / 2, width: bw, height: 22)
            footerHint.frame = NSRect(x: 14, y: footerY + (footerHeight - 16) / 2,
                                      width: max(20, W - 12 - bw - 10 - 14), height: 16)
        }
        leftLine.frame = NSRect(x: 0, y: 0, width: 1, height: bounds.height)
        if rowsContainer.frame.height > scrollView.contentSize.height {
            rowsContainer.needsLayout = true
        }
    }

    // MARK: - 控件动作

    @objc private func closeTapped() { onClose?() }

    @objc private func filterChanged() {
        endEditing()
        filter = Filter(rawValue: filterPopup.indexOfSelectedItem) ?? .all
        applyFilter()
    }

    @objc private func clearInvalidTapped() {
        endEditing()
        onClearInvalid?()
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSSearchField) === searchField else { return }
        query = searchField.stringValue
        if !isEditingText { applyFilter() }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSSearchField) === searchField else { return }
        query = searchField.stringValue
        if !isEditingText { applyFilter() }
    }
}

// MARK: - 单条便签行

private final class CardNoteRowView: NSView, NSTextViewDelegate {
    let entry: CardNoteEntry
    var colors: ThemeColors

    var onEdit: ((String) -> Void)?
    var onHeightChange: (() -> Void)?
    var onEditEnded: (() -> Void)?
    var onLocate: (() -> Void)?
    var onClear: (() -> Void)?

    private let accentBar = NSView()
    private let textView = NSTextView(frame: .zero)
    private let placeholderLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton()
    private var hovered = false
    private var trackingArea: NSTrackingArea?
    private var currentWidth: CGFloat = 300

    private let leftPad: CGFloat = 14
    private let gap: CGFloat = 8
    private let buttonWidth: CGFloat = 46
    private let rightPad: CGFloat = 12
    private let topPad: CGFloat = 10
    private let bottomPad: CGFloat = 10
    private let metaGap: CGFloat = 5
    private let metaHeight: CGFloat = 16
    private let noteFontSize: CGFloat = 12.5

    override var isFlipped: Bool { true }

    var isEditingNoteText: Bool {
        window?.firstResponder === textView
    }

    init(entry: CardNoteEntry, colors: ThemeColors) {
        self.entry = entry
        self.colors = colors
        super.init(frame: .zero)

        accentBar.wantsLayer = true
        addSubview(accentBar)

        textView.isRichText = false
        textView.importsGraphics = false
        textView.drawsBackground = false
        textView.isEditable = entry.state != .invalid
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.font = AppFonts.font(noteFontSize)
        textView.textColor = colors.primary
        textView.string = entry.text
        textView.delegate = self
        addSubview(textView)

        placeholderLabel.font = AppFonts.font(noteFontSize)
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.isHidden = true
        addSubview(placeholderLabel)

        actionButton.bezelStyle = .rounded
        actionButton.controlSize = .small
        actionButton.font = AppFonts.font(11.5, weight: .medium)
        actionButton.setButtonType(.momentaryPushIn)
        actionButton.title = entry.state == .invalid ? "清除".localized : "定位".localized
        actionButton.target = self
        actionButton.action = #selector(actionTapped)
        addSubview(actionButton)

        applyTheme(colors)
        syncPlaceholder()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyTheme(_ c: ThemeColors) {
        colors = c
        accentBar.layer?.backgroundColor = entry.accent.cgColor
        textView.textColor = entry.state == .invalid ? colors.secondary : colors.primary
        textView.insertionPointColor = colors.primary
        placeholderLabel.textColor = colors.secondary
        needsDisplay = true
    }

    private var placeholderText: String {
        entry.state == .invalid ? "（仅标记色）".localized : "（仅标记色，点击添加文字…）".localized
    }

    private func syncPlaceholder() {
        placeholderLabel.stringValue = entry.text.isEmpty && textView.string.isEmpty ? placeholderText : ""
        placeholderLabel.isHidden = !textView.string.isEmpty
    }

    private var textWidth: CGFloat {
        max(80, currentWidth - leftPad - gap - buttonWidth - rightPad)
    }

    private func measuredTextHeight(_ text: String) -> CGFloat {
        let display = text.isEmpty ? " " : text
        let attr = NSAttributedString(string: display, attributes: [.font: AppFonts.font(noteFontSize)])
        let rect = attr.boundingRect(with: NSSize(width: textWidth, height: 4000),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
        return max(18, ceil(rect.height) + 2)
    }

    /// 按给定宽度计算并应用布局，返回行高
    func applyLayout(width: CGFloat) -> CGFloat {
        currentWidth = width
        let th = measuredTextHeight(textView.string)
        let rowH = topPad + th + metaGap + metaHeight + bottomPad
        if frame.width != width || frame.height != rowH {
            frame = NSRect(x: frame.minX, y: frame.minY, width: width, height: rowH)
        }
        accentBar.frame = NSRect(x: 0, y: 0, width: 3, height: rowH)
        textView.frame = NSRect(x: leftPad, y: topPad, width: textWidth, height: th)
        textView.textContainer?.containerSize = NSSize(width: textWidth, height: CGFloat.greatestFiniteMagnitude)
        placeholderLabel.frame = NSRect(x: leftPad, y: topPad, width: textWidth, height: 18)
        let btnW = max(buttonWidth, ceil(actionButton.intrinsicContentSize.width) + 4)
        actionButton.frame = NSRect(x: width - rightPad - btnW, y: (rowH - 22) / 2, width: btnW, height: 22)
        needsDisplay = true
        return rowH
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        trackingArea = t
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    @objc private func actionTapped() {
        if entry.state == .invalid {
            onClear?()
        } else {
            onLocate?()
        }
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        if hovered {
            colors.rowHover.setFill()
            bounds.fill()
        }
        // 行底部分隔线
        colors.separator.withAlphaComponent(0.55).setFill()
        NSRect(x: leftPad, y: bounds.height - 0.5, width: bounds.width - leftPad, height: 0.5).fill()

        let metaY = topPad + measuredTextHeight(textView.string) + metaGap
        let metaRight = bounds.width - rightPad - buttonWidth - gap
        let chipText: String
        let chipFg: NSColor
        let chipBg: NSColor
        switch entry.state {
        case .onCanvas:
            chipText = "已在画布".localized
            chipFg = NSColor.systemGreen
            chipBg = NSColor.systemGreen.withAlphaComponent(0.16)
        case .minimized:
            chipText = "已最小化".localized
            chipFg = NSColor.systemOrange
            chipBg = NSColor.systemOrange.withAlphaComponent(0.16)
        case .notOpen:
            chipText = "未打开".localized
            chipFg = colors.secondary
            chipBg = colors.secondary.withAlphaComponent(0.14)
        case .invalid:
            chipText = "路径已失效".localized
            chipFg = NSColor.systemRed
            chipBg = NSColor.systemRed.withAlphaComponent(0.16)
        }
        let chipFont = AppFonts.font(10.5, weight: .medium)
        let chipAttrs: [NSAttributedString.Key: Any] = [.font: chipFont, .foregroundColor: chipFg]
        let chipW = ceil((chipText as NSString).size(withAttributes: chipAttrs).width) + 12
        let chipRect = NSRect(x: metaRight - chipW, y: metaY - 1, width: chipW, height: 17)
        chipBg.setFill()
        NSBezierPath(roundedRect: chipRect, xRadius: 4, yRadius: 4).fill()
        (chipText as NSString).draw(in: NSRect(x: chipRect.minX + 6, y: metaY + 1, width: chipW - 12, height: 14),
                                    withAttributes: chipAttrs)

        let availW = max(20, chipRect.minX - 6 - leftPad)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let meta = NSMutableAttributedString()
        meta.append(NSAttributedString(string: entry.title, attributes: [
            .font: AppFonts.font(12, weight: .medium),
            .foregroundColor: entry.state == .invalid ? colors.secondary : colors.primary,
            .paragraphStyle: para
        ]))
        meta.append(NSAttributedString(string: " · ", attributes: [
            .font: AppFonts.font(11.5),
            .foregroundColor: colors.secondary,
            .paragraphStyle: para
        ]))
        meta.append(NSAttributedString(string: entry.detail, attributes: [
            .font: AppFonts.font(11.5),
            .foregroundColor: colors.secondary,
            .paragraphStyle: para
        ]))
        meta.draw(with: NSRect(x: leftPad, y: metaY, width: availW, height: 16),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // MARK: 右键菜单

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ sel: Selector, enabled: Bool) {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
            menu.addItem(item)
        }
        add("定位卡片".localized, #selector(contextLocate), enabled: entry.state != .invalid)
        add("复制便签文字".localized, #selector(contextCopyText), enabled: !textView.string.isEmpty)
        add("复制路径".localized, #selector(contextCopyPath), enabled: entry.path != nil && entry.state != .invalid)
        add("在 Finder 中显示".localized, #selector(contextReveal), enabled: entry.path != nil && entry.state != .invalid)
        add("清除便签".localized, #selector(contextClear), enabled: true)
        return menu
    }

    @objc private func contextLocate() { onLocate?() }
    @objc private func contextClear() { onClear?() }

    @objc private func contextCopyText() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(textView.string, forType: .string)
    }

    @objc private func contextCopyPath() {
        guard let p = entry.path else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(p, forType: .string)
    }

    @objc private func contextReveal() {
        guard let p = entry.path else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)])
    }

    // MARK: 行内编辑

    func textDidBeginEditing(_ notification: Notification) {
        needsDisplay = true
    }

    func textDidChange(_ notification: Notification) {
        syncPlaceholder()
        onHeightChange?()
        onEdit?(textView.string)
    }

    func textDidEndEditing(_ notification: Notification) {
        needsDisplay = true
        onEditEnded?()
    }
}
