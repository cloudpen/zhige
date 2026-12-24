import AppKit

/// 「关于枝格」窗口：应用信息与项目功能说明
final class AboutWindowController: NSWindowController {
    static let shared = AboutWindowController()

    private init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "关于枝格"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.minSize = NSSize(width: 480, height: 400)
        super.init(window: win)
        win.contentView = buildContent()
        win.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildContent() -> NSView {
        let root = FlippedContainerView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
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
        stack.spacing = 14
        doc.addSubview(stack)

        // 应用标识
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 16
        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        header.addArrangedSubview(icon)

        let titleBox = NSStackView()
        titleBox.orientation = .vertical
        titleBox.alignment = .leading
        titleBox.spacing = 3
        let name = NSTextField(labelWithString: "枝格")
        name.font = AppFonts.font(26, weight: .semibold)
        name.textColor = Palette.color(0)
        let subtitle = NSTextField(labelWithString: "画布式树状文件管理器")
        subtitle.font = AppFonts.font(13)
        subtitle.textColor = .secondaryLabelColor
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let meta = NSTextField(labelWithString: "版本 \(version) · 原生 macOS 应用")
        meta.font = AppFonts.font(11)
        meta.textColor = .tertiaryLabelColor
        titleBox.addArrangedSubview(name)
        titleBox.addArrangedSubview(subtitle)
        titleBox.addArrangedSubview(meta)
        header.addArrangedSubview(titleBox)
        stack.addArrangedSubview(header)

        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.separatorColor.cgColor
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        stack.addArrangedSubview(line)

        let heading = NSTextField(labelWithString: "功能说明")
        heading.font = AppFonts.font(14, weight: .semibold)
        heading.textColor = .labelColor
        let headingBox = NSStackView(views: [heading])
        headingBox.orientation = .vertical
        headingBox.alignment = .leading
        stack.addArrangedSubview(headingBox)

        let features: [(String, String)] = [
            ("画布树状浏览",
             "以卡片并排呈现目录的父子关系，分支导线、整行高亮与子卡边框同色；支持向右、向下、星形、手动四种排布，开合带缓动动画。"),
            ("文件直接操作",
             "双击文件夹展开分支、双击文件调用系统默认程序；空格快速查看，拖拽移动、按住 Option 复制；右键提供打开方式、压缩与解压缩、在此处打开终端；删除和移动前弹出确认。"),
            ("全文检索",
             "输入完毕按回车开始检索，支持文件名、目录名、文件内容与 tag: 标签语法，结果不设条数上限；结果须由用户选择后打开，也可固定为独立卡片并最小化。"),
            ("视图与外观",
             "卡片高度默认按内容自动适配：内容少时与内容等高，内容多时不超过一屏，同列多张卡片平均分配一屏高度；也可手动拖动卡片右下角自由调整大小，或在「显示」菜单关闭自动适应。支持调整列宽与字号（9–16 pt 或自定义）；主题跟随系统，另备多种卡片配色、16 色蓝起始分支色，并可联动 Finder 标签色。"),
            ("侧栏与卷管理",
             "工作区、文件夹视图、收藏、位置、标签分区可按需显隐；侧栏工作区可双击或右键重命名（也可用 ⇧⌘R）；外置磁盘、U 盘与 DMG 安装包挂载后自动出现，点击侧栏退出按钮即可安全卸载。"),
            ("文件操作记录",
             "在「文件」菜单中开启“记录文件操作”后，移动、复制、新建、重命名、移到废纸篓、压缩与解压缩均按时间留痕；“操作记录…”（⇧⌘L）可按类型与关键词查询，并写明条目完整位置，也可一键清空。"),
            ("便捷操作",
             "⌘Z / ⇧⌘Z 撤销与重做文件操作；画布快照保存并随时恢复卡片布局；按住 Shift 在空白处拖动或点击工具栏框选按钮可多选卡片，支持一起平移、最小化、关闭、改分支色与一键整理；⇧⌘P 打开命令面板直达各项功能。"),
            ("自动更新",
             "启动时自动向 GitHub 检查最新 Release（可在「枝格」菜单关闭）；发现新版本时显示更新说明，升级包直接自 GitHub 下载，确认后自动替换安装并重启应用。")
        ]
        for (title, body) in features {
            stack.addArrangedSubview(featureBlock(title, body))
        }

        let footer = NSView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.wantsLayer = true
        footer.layer?.backgroundColor = NSColor.separatorColor.cgColor
        footer.heightAnchor.constraint(equalToConstant: 1).isActive = true
        stack.addArrangedSubview(footer)

        let hint = NSTextField(wrappingLabelWithString: "按住 Control 查看快捷键一览；⌘Z 撤销，⇧⌘P 命令面板，⇧⌘L 查看操作记录。")
        hint.font = AppFonts.font(11)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 0
        let hintBox = NSStackView(views: [hint])
        hintBox.orientation = .vertical
        hintBox.alignment = .leading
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
            doc.widthAnchor.constraint(equalTo: scroll.widthAnchor)
        ])
        return root
    }

    private func featureBlock(_ title: String, _ body: String) -> NSStackView {
        let h = NSTextField(labelWithString: title)
        h.font = AppFonts.font(12.5, weight: .semibold)
        h.textColor = Palette.color(0)
        let b = NSTextField(wrappingLabelWithString: body)
        b.font = AppFonts.font(12)
        b.textColor = .labelColor
        b.maximumNumberOfLines = 0
        b.lineBreakMode = .byWordWrapping
        let box = NSStackView(views: [h, b])
        box.orientation = .vertical
        box.alignment = .leading
        box.spacing = 3
        return box
    }
}
