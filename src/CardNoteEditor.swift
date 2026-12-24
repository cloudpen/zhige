import AppKit

/// 卡片底部的便签条：仅在有便签内容时显示，点击即可重新编辑
final class CardNoteBarView: NSView {
    var text: String = "" {
        didSet { needsDisplay = true }
    }
    var accent: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }
    var colors: ThemeColors = Formatters.colorForTheme(.system) {
        didSet { needsDisplay = true }
    }
    var onTapped: (() -> Void)?

    static let barHeight: CGFloat = 28

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        onTapped?()
    }

    override func draw(_ dirtyRect: NSRect) {
        accent.withAlphaComponent(0.14).setFill()
        bounds.fill()
        colors.separator.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()

        let dotX: CGFloat = 10
        let dotY: CGFloat = (bounds.height - 9) / 2
        accent.setFill()
        NSBezierPath(ovalIn: NSRect(x: dotX, y: dotY, width: 9, height: 9)).fill()

        let label = text.replacingOccurrences(of: "\n", with: " ")
        let attrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(11.5, weight: .medium),
            .foregroundColor: colors.primary
        ]
        (label as NSString).draw(
            in: NSRect(x: 26, y: (bounds.height - 17) / 2, width: max(20, bounds.width - 46), height: 17),
            withAttributes: attrs
        )
    }
}

/// 便签编辑浮窗：文字与标记色仅写入工作区配置，不触碰目录中的文件
final class CardNoteEditor: NSObject, NSTextViewDelegate, NSWindowDelegate {
    static let shared = CardNoteEditor()
    static let noteButtonIdentifier = NSUserInterfaceItemIdentifier("zhige.cardNoteButton")

    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 256),
                                styleMask: [.titled, .closable],
                                backing: .buffered, defer: false)
    private let textView = NSTextView()
    private let swatchRow = NSStackView()
    private var swatchButtons: [NSButton] = []
    private var onChange: ((String, String) -> Void)?
    private var currentColorHex: String = ""
    private var outsideMonitor: Any?
    private var keyMonitor: Any?

    override init() {
        super.init()
        panel.title = "卡片便签".localized
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        panel.contentView = buildContent()
    }

    private func buildContent() -> NSView {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 256))
        root.wantsLayer = true

        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.textColor = NSColor.textColor
        textView.font = AppFonts.font(12)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.delegate = self
        textView.wantsLayer = true
        textView.layer?.cornerRadius = 6
        textView.layer?.borderWidth = 1
        textView.layer?.borderColor = NSColor.separatorColor.cgColor
        textView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(textView)

        swatchRow.orientation = .horizontal
        swatchRow.spacing = 8
        swatchRow.alignment = .centerY
        swatchRow.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(swatchRow)

        let defaultBtn = makeSwatch(color: nil, hex: "", toolTip: "跟随分支色".localized)
        swatchRow.addArrangedSubview(defaultBtn)
        swatchButtons.append(defaultBtn)
        for (name, color) in Palette.colors.prefix(8) {
            let btn = makeSwatch(color: color, hex: hexFromColor(color), toolTip: name.localized)
            swatchRow.addArrangedSubview(btn)
            swatchButtons.append(btn)
        }

        let hint = NSTextField(wrappingLabelWithString: "便签仅保存在枝格工作区中，不会写入文件夹。".localized)
        hint.font = AppFonts.font(10.5)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 0
        hint.lineBreakMode = .byWordWrapping
        hint.preferredMaxLayoutWidth = 292
        hint.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(hint)

        let clear = NSButton(title: "清除便签".localized, target: self, action: #selector(clearNote))
        clear.bezelStyle = .rounded
        clear.font = AppFonts.font(11)
        clear.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(clear)

        let done = NSButton(title: "关闭".localized, target: self, action: #selector(close))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        done.font = AppFonts.font(11)
        done.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(done)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            textView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            textView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            textView.heightAnchor.constraint(equalToConstant: 112),

            swatchRow.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: 10),
            swatchRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            swatchRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            hint.topAnchor.constraint(equalTo: swatchRow.bottomAnchor, constant: 12),
            hint.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            hint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            clear.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            clear.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
            done.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            done.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8)
        ])
        return root
    }

    private func makeSwatch(color: NSColor?, hex: String, toolTip: String) -> NSButton {
        let btn = NSButton()
        btn.bezelStyle = .inline
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 9
        btn.layer?.backgroundColor = (color ?? NSColor.controlAccentColor).cgColor
        btn.layer?.borderWidth = 2
        btn.toolTip = toolTip
        btn.target = self
        btn.action = #selector(swatchTapped(_:))
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.widthAnchor.constraint(equalToConstant: 18).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 18).isActive = true
        btn.identifier = NSUserInterfaceItemIdentifier(hex)
        return btn
    }

    func show(from anchor: NSView, text: String, colorHex: String,
              onChange: @escaping (String, String) -> Void) {
        self.onChange = onChange
        currentColorHex = colorHex
        textView.string = text
        syncSwatches()
        installMonitors()
        position(near: anchor)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    /// 以锚点视图在屏幕上的实际位置定位浮窗，兼容缩放后的画布容器
    private func position(near anchor: NSView) {
        guard let win = anchor.window, let screen = win.screen ?? NSScreen.main else { return }
        let anchorRect = win.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let size = panel.frame.size
        let visible = screen.visibleFrame
        var x = anchorRect.minX - 40
        var y = anchorRect.maxY + 10
        if y + size.height > visible.maxY - 8 {
            y = anchorRect.minY - size.height - 10
        }
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func installMonitors() {
        removeMonitors()
        outsideMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.panel.isVisible, event.window !== self.panel else { return event }
            if let hit = event.window?.contentView?.hitTest(event.locationInWindow),
               hit.identifier == CardNoteEditor.noteButtonIdentifier {
                return event
            }
            self.close()
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, NSApp.keyWindow === self.panel else { return event }
            if event.keyCode == 53 { // Esc
                self.close()
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let m = outsideMonitor { NSEvent.removeMonitor(m); outsideMonitor = nil }
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }

    private func syncSwatches() {
        for btn in swatchButtons {
            let hex = btn.identifier?.rawValue ?? ""
            let selected = hex == currentColorHex
            btn.layer?.borderColor = selected ? NSColor.white.cgColor : NSColor.clear.cgColor
            btn.layer?.shadowColor = NSColor.black.cgColor
            btn.layer?.shadowOpacity = selected ? 0.35 : 0
            btn.layer?.shadowRadius = selected ? 2 : 0
        }
    }

    private func emit() {
        onChange?(textView.string, currentColorHex)
    }

    func textDidChange(_ notification: Notification) {
        emit()
    }

    @objc private func swatchTapped(_ sender: NSButton) {
        currentColorHex = sender.identifier?.rawValue ?? ""
        syncSwatches()
        emit()
    }

    @objc private func clearNote() {
        textView.string = ""
        currentColorHex = ""
        syncSwatches()
        emit()
        close()
    }

    @objc func close() {
        removeMonitors()
        panel.close()
        onChange = nil
    }

    func windowWillClose(_ notification: Notification) {
        removeMonitors()
        onChange = nil
    }
}
