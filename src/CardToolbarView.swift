import AppKit

/// 卡片快捷按钮栏：仅独立窗口模式下显示于卡片标题栏与列表表头之间，
/// 左侧提供后退、前进、进入父目录（窗口内目录导航）、显示隐藏文件切换
/// 与撤销、重做（与主窗口共用文件操作撤销栈），最右侧为预览面板开关。
final class CardToolbarView: NSView {
    static let height: CGFloat = 32

    var colors: ThemeColors = Formatters.colorForTheme(.dark) {
        didSet {
            guard colors != oldValue else { return }
            syncButtonTints()
            needsDisplay = true
        }
    }
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onUp: (() -> Void)?
    var onToggleHidden: (() -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onTogglePreview: (() -> Void)?

    private let backButton = NSButton()
    private let forwardButton = NSButton()
    private let upButton = NSButton()
    private let hiddenButton = NSButton()
    private let undoButton = NSButton()
    private let redoButton = NSButton()
    private let previewButton = NSButton()
    private let divider = NSView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        setupButton(backButton, symbol: "chevron.left",
                    tooltip: "后退".localized, action: #selector(backTapped))
        setupButton(forwardButton, symbol: "chevron.right",
                    tooltip: "前进".localized, action: #selector(forwardTapped))
        setupButton(upButton, symbol: "chevron.up",
                    tooltip: "进入父目录".localized, action: #selector(upTapped))
        setupButton(hiddenButton, symbol: "eye.slash",
                    tooltip: "显示隐藏文件".localized, action: #selector(hiddenTapped))
        setupButton(undoButton, symbol: "arrow.uturn.backward",
                    tooltip: "撤销（⌘Z）".localized, action: #selector(undoTapped))
        setupButton(redoButton, symbol: "arrow.uturn.forward",
                    tooltip: "重做（⇧⌘Z）".localized, action: #selector(redoTapped))
        setupButton(previewButton, symbol: "sidebar.right",
                    tooltip: "显示预览面板".localized, action: #selector(previewTapped))
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)
        for button in [backButton, forwardButton, upButton, hiddenButton, undoButton, redoButton, previewButton] {
            addSubview(button)
        }
        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            backButton.widthAnchor.constraint(equalToConstant: 26),
            forwardButton.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 2),
            forwardButton.widthAnchor.constraint(equalToConstant: 26),
            upButton.leadingAnchor.constraint(equalTo: forwardButton.trailingAnchor, constant: 2),
            upButton.widthAnchor.constraint(equalToConstant: 26),
            hiddenButton.leadingAnchor.constraint(equalTo: upButton.trailingAnchor, constant: 2),
            hiddenButton.widthAnchor.constraint(equalToConstant: 26),
            divider.leadingAnchor.constraint(equalTo: hiddenButton.trailingAnchor, constant: 6),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            undoButton.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 6),
            undoButton.widthAnchor.constraint(equalToConstant: 26),
            redoButton.leadingAnchor.constraint(equalTo: undoButton.trailingAnchor, constant: 2),
            redoButton.widthAnchor.constraint(equalToConstant: 26),
            previewButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            previewButton.widthAnchor.constraint(equalToConstant: 26)
        ])
        for button in [backButton, forwardButton, upButton, hiddenButton, undoButton, redoButton, previewButton] {
            button.topAnchor.constraint(equalTo: topAnchor, constant: 3).isActive = true
            button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3).isActive = true
        }
        syncButtonTints()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupButton(_ button: NSButton, symbol: String, tooltip: String, action: Selector) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbol,
                               accessibilityDescription: tooltip)?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        button.setButtonType(.momentaryChange)
        button.toolTip = tooltip
        button.target = self
        button.action = action
        button.autoresizingMask = []
    }

    /// 按当前能力更新可用状态：无路可退/前进、已到根目录或撤销栈为空时置灰；
    /// hiddenOn 决定隐藏文件按钮的图标与提示；previewOn 决定预览按钮的高亮
    func updateState(back: Bool, forward: Bool, up: Bool, undo: Bool, redo: Bool,
                     hiddenOn: Bool, previewOn: Bool = false) {
        backButton.isEnabled = back
        forwardButton.isEnabled = forward
        upButton.isEnabled = up
        undoButton.isEnabled = undo
        redoButton.isEnabled = redo
        hiddenButton.image = NSImage(systemSymbolName: hiddenOn ? "eye" : "eye.slash",
                                     accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        hiddenButton.toolTip = (hiddenOn ? "隐藏隐藏文件" : "显示隐藏文件").localized
        previewButton.toolTip = (previewOn ? "隐藏预览面板" : "显示预览面板").localized
        previewButton.setAccessibilityLabel(previewButton.toolTip)
        syncButtonTints(previewOn: previewOn)
    }

    private func syncButtonTints(previewOn: Bool? = nil) {
        let previewActive = previewOn ?? (previewButton.contentTintColor == NSColor.controlAccentColor)
        for button in [backButton, forwardButton, upButton, hiddenButton, undoButton, redoButton, previewButton] {
            if button === previewButton {
                // 预览面板开关：开启时用主题强调色标示当前生效
                button.contentTintColor = previewActive && button.isEnabled
                    ? NSColor.controlAccentColor
                    : colors.secondary.withAlphaComponent(0.32)
                continue
            }
            // 其余按钮（含隐藏文件开关）：统一采用与普通按钮一致的次要文字色，开启与否由图标形态区分
            button.contentTintColor = button.isEnabled
                ? colors.secondary
                : colors.secondary.withAlphaComponent(0.32)
        }
        divider.layer?.backgroundColor = colors.separator.cgColor
        needsDisplay = true
    }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        colors.cardHeader.setFill()
        bounds.fill()
        // 底边分隔线（非翻转坐标：y = 0 为底边）
        colors.separator.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    @objc private func backTapped() { onBack?() }
    @objc private func forwardTapped() { onForward?() }
    @objc private func upTapped() { onUp?() }
    @objc private func hiddenTapped() { onToggleHidden?() }
    @objc private func undoTapped() { onUndo?() }
    @objc private func redoTapped() { onRedo?() }
    @objc private func previewTapped() { onTogglePreview?() }
}
