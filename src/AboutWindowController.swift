import AppKit

/// 可点击的单行链接标签，固有宽度贴合文字，不会撑宽滚动内容
private final class LinkTextField: NSTextField {
    var linkURL: URL?

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func mouseDown(with event: NSEvent) {
        guard let url = linkURL else { return }
        NSWorkspace.shared.open(url)
    }
}

/// 「关于枝格」窗口：应用标识、题诗与作者信息
final class AboutWindowController: NSWindowController {
    static let shared = AboutWindowController()

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 880),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "关于枝格".localized
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: 480, height: 420)
        super.init(window: win)
        win.contentView = buildContent()
        win.center()
        NotificationCenter.default.addObserver(
            self, selector: #selector(syncAppearance),
            name: .zhigeThemeDidChange, object: nil
        )
        DistributedNotificationCenter.default.addObserver(
            self, selector: #selector(syncAppearance),
            name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func syncAppearance() {
        ZhigeThemeSync.apply(to: window)
    }

    func show() {
        syncAppearance()
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildContent() -> NSView {
        let root = ThemeWindowBackgroundView()

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        root.addSubview(scroll)

        let doc = FlippedContainerView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 12
        doc.addSubview(stack)

        // 应用标识
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 22
        let icon = NSImageView()
        icon.image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 112).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 112).isActive = true
        header.addArrangedSubview(icon)

        let titleBox = NSStackView()
        titleBox.orientation = .vertical
        titleBox.alignment = .leading
        titleBox.spacing = 3
        let name = NSTextField(labelWithString: "枝格")
        name.font = AppFonts.font(26, weight: .semibold)
        name.textColor = Palette.color(0)
        let subtitle = NSTextField(labelWithString: "画布式树状文件管理器".localized)
        subtitle.font = AppFonts.font(13)
        subtitle.textColor = .secondaryLabelColor
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let meta = NSTextField(labelWithString: L10n.fmt("版本 %@ · 原生 macOS 应用", version))
        meta.font = AppFonts.font(11)
        meta.textColor = .tertiaryLabelColor
        titleBox.addArrangedSubview(name)
        titleBox.addArrangedSubview(subtitle)
        titleBox.addArrangedSubview(meta)
        header.addArrangedSubview(titleBox)
        stack.addArrangedSubview(header)

        stack.addArrangedSubview(separator())

        // 题诗
        let poemHeading = NSTextField(labelWithString: "小诗 · 枝格".localized)
        poemHeading.font = AppFonts.font(14, weight: .semibold)
        poemHeading.textColor = .labelColor
        let headingBox = NSStackView(views: [poemHeading])
        headingBox.orientation = .vertical
        headingBox.alignment = .leading
        headingBox.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(headingBox)

        let poem = NSTextField(wrappingLabelWithString: L10n.poem)
        poem.font = AppFonts.font(13)
        poem.textColor = .labelColor
        poem.maximumNumberOfLines = 0
        poem.lineBreakMode = .byWordWrapping
        let poemBox = NSStackView(views: [poem])
        poemBox.orientation = .vertical
        poemBox.alignment = .leading
        poemBox.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(poemBox)

        stack.addArrangedSubview(separator())

        // 作者信息
        let authorHeading = NSTextField(labelWithString: "作者信息".localized)
        authorHeading.font = AppFonts.font(14, weight: .semibold)
        authorHeading.textColor = .labelColor
        let authorBox = NSStackView(views: [authorHeading])
        authorBox.orientation = .vertical
        authorBox.alignment = .leading
        authorBox.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(authorBox)

        let author = NSTextField(labelWithString: L10n.fmt("作者：%@", "大麦先生"))
        author.font = AppFonts.font(12)
        author.textColor = .labelColor

        let emailRow = NSStackView()
        emailRow.orientation = .horizontal
        emailRow.alignment = .centerY
        emailRow.spacing = 6
        let emailLabel = NSTextField(labelWithString: "邮箱：".localized)
        emailLabel.font = AppFonts.font(12)
        emailLabel.textColor = .secondaryLabelColor
        emailRow.addArrangedSubview(emailLabel)
        emailRow.addArrangedSubview(linkView(text: "ntzyl@outlook.com", url: "mailto:ntzyl@outlook.com"))

        let githubRow = NSStackView()
        githubRow.orientation = .horizontal
        githubRow.alignment = .centerY
        githubRow.spacing = 6
        let githubLabel = NSTextField(labelWithString: "GitHub：".localized)
        githubLabel.font = AppFonts.font(12)
        githubLabel.textColor = .secondaryLabelColor
        githubRow.addArrangedSubview(githubLabel)
        githubRow.addArrangedSubview(linkView(text: "https://github.com/cloudpen/zhige",
                                             url: "https://github.com/cloudpen/zhige"))

        let infoBox = NSStackView(views: [author, emailRow, githubRow])
        infoBox.orientation = .vertical
        infoBox.alignment = .leading
        infoBox.spacing = 6
        infoBox.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(infoBox)

        stack.addArrangedSubview(separator())

        let hint = NSTextField(wrappingLabelWithString: "按住 Control 查看快捷键一览；⌘Z 撤销，⇧⌘P 命令面板，⇧⌘L 查看操作记录。".localized)
        hint.font = AppFonts.font(11)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 0
        let hintBox = NSStackView(views: [hint])
        hintBox.orientation = .vertical
        hintBox.alignment = .leading
        hintBox.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(hintBox)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -28),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -24),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            headingBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
            poemBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
            authorBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
            infoBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hintBox.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return root
    }

    private func separator() -> NSView {
        let line = ThemeSeparatorView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private func linkView(text: String, url: String) -> LinkTextField {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(12),
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        let field = LinkTextField(labelWithAttributedString: NSAttributedString(string: text, attributes: attrs))
        field.linkURL = URL(string: url)
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.required, for: .horizontal)
        return field
    }
}
