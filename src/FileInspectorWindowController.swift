import AppKit
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// 选中即看的文件详情浮层：图片给出缩略图与 EXIF，文本/代码给出前几行，其余给出 Quick Look 缩略图与元数据
final class FileInspectorWindowController: NSWindowController {
    static let shared = FileInspectorWindowController()

    var enabled: Bool = true {
        didSet { if !enabled { hide() } }
    }

    private var currentURL: URL?
    private let contentStack = NSStackView()
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(wrappingLabelWithString: "")
    private let kindLabel = NSTextField(labelWithString: "")
    private let previewBox = NSView()
    private let previewImageView = NSImageView()
    private let previewTextView = NSTextView()
    private let metaStack = NSStackView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let copyButton = NSButton()
    private let revealButton = NSButton()
    private let panelWidth: CGFloat = 310

    private init() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 310, height: 420),
                            styleMask: [.nonactivatingPanel, .titled, .closable, .resizable],
                            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.minSize = NSSize(width: 280, height: 260)
        super.init(window: panel)
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        guard let window = window else { return }
        let visual = NSVisualEffectView()
        visual.material = .popover
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.wantsLayer = true
        visual.layer?.cornerRadius = 12
        visual.layer?.masksToBounds = true
        window.contentView = visual

        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        visual.addSubview(contentStack)

        let headerRow = NSView()
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        headerRow.addSubview(iconView)
        headerRow.addSubview(nameLabel)
        headerRow.addSubview(kindLabel)
        headerRow.addSubview(closeButton)

        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = AppFonts.font(13, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.maximumNumberOfLines = 2
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        kindLabel.font = AppFonts.font(10.5)
        kindLabel.textColor = .secondaryLabelColor
        kindLabel.translatesAutoresizingMaskIntoConstraints = false
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.title = "✕"
        closeButton.font = AppFonts.font(11)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            headerRow.heightAnchor.constraint(equalToConstant: 56),
            iconView.leadingAnchor.constraint(equalTo: headerRow.leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: headerRow.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 40),
            iconView.heightAnchor.constraint(equalToConstant: 40),
            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),
            nameLabel.topAnchor.constraint(equalTo: headerRow.topAnchor, constant: 8),
            kindLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            kindLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
            kindLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            closeButton.trailingAnchor.constraint(equalTo: headerRow.trailingAnchor, constant: -6),
            closeButton.topAnchor.constraint(equalTo: headerRow.topAnchor, constant: 4),
            closeButton.widthAnchor.constraint(equalToConstant: 20),
            closeButton.heightAnchor.constraint(equalToConstant: 20)
        ])
        contentStack.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        previewBox.wantsLayer = true
        previewBox.layer?.cornerRadius = 8
        previewBox.layer?.borderWidth = 1
        previewBox.layer?.borderColor = NSColor.separatorColor.cgColor
        previewBox.layer?.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.65).cgColor
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        previewBox.heightAnchor.constraint(equalToConstant: 158).isActive = true
        contentStack.addArrangedSubview(previewBox)
        previewBox.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        previewImageView.isHidden = true
        previewImageView.imageScaling = .scaleProportionallyDown
        previewImageView.translatesAutoresizingMaskIntoConstraints = false
        previewBox.addSubview(previewImageView)
        NSLayoutConstraint.activate([
            previewImageView.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 4),
            previewImageView.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -4),
            previewImageView.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 4),
            previewImageView.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -4)
        ])

        previewTextView.isHidden = true
        previewTextView.isEditable = false
        previewTextView.isSelectable = false
        previewTextView.drawsBackground = false
        previewTextView.textContainerInset = NSSize(width: 6, height: 6)
        previewTextView.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        previewTextView.textColor = .labelColor
        previewTextView.translatesAutoresizingMaskIntoConstraints = false
        previewBox.addSubview(previewTextView)
        NSLayoutConstraint.activate([
            previewTextView.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor),
            previewTextView.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor),
            previewTextView.topAnchor.constraint(equalTo: previewBox.topAnchor),
            previewTextView.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor)
        ])

        metaStack.orientation = .vertical
        metaStack.alignment = .leading
        metaStack.spacing = 5
        metaStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(metaStack)
        metaStack.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        let pathRow = NSView()
        pathRow.translatesAutoresizingMaskIntoConstraints = false
        pathRow.addSubview(pathLabel)
        pathRow.addSubview(copyButton)
        pathRow.addSubview(revealButton)
        pathLabel.font = AppFonts.font(10)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        for (btn, title, action) in [
            (copyButton, "拷贝路径".localized, #selector(copyPathTapped)),
            (revealButton, "在 Finder 中显示".localized, #selector(revealTapped))
        ] {
            btn.bezelStyle = .rounded
            btn.font = AppFonts.font(10.5)
            btn.title = title
            btn.target = self
            btn.action = action
            btn.translatesAutoresizingMaskIntoConstraints = false
            pathRow.addSubview(btn)
        }
        NSLayoutConstraint.activate([
            pathRow.heightAnchor.constraint(equalToConstant: 48),
            pathLabel.leadingAnchor.constraint(equalTo: pathRow.leadingAnchor, constant: 12),
            pathLabel.trailingAnchor.constraint(equalTo: pathRow.trailingAnchor, constant: -12),
            pathLabel.topAnchor.constraint(equalTo: pathRow.topAnchor, constant: 2),
            copyButton.leadingAnchor.constraint(equalTo: pathRow.leadingAnchor, constant: 12),
            copyButton.topAnchor.constraint(equalTo: pathLabel.bottomAnchor, constant: 6),
            revealButton.leadingAnchor.constraint(equalTo: copyButton.trailingAnchor, constant: 8),
            revealButton.topAnchor.constraint(equalTo: copyButton.topAnchor)
        ])
        contentStack.addArrangedSubview(pathRow)
        pathRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: visual.topAnchor, constant: 2),
            contentStack.leadingAnchor.constraint(equalTo: visual.leadingAnchor, constant: 2),
            contentStack.trailingAnchor.constraint(equalTo: visual.trailingAnchor, constant: -2),
            contentStack.bottomAnchor.constraint(equalTo: visual.bottomAnchor, constant: -8)
        ])
    }

    func show(for url: URL, near anchor: NSRect) {
        guard enabled, FileManager.default.fileExists(atPath: url.path) else { hide(); return }
        currentURL = url
        populate(url)
        guard let panel = window else { return }
        panel.alphaValue = 1
        if !panel.isVisible { panel.orderFront(nil) }
        let size = panel.frame.size
        let screen = (NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        var origin = NSPoint(x: anchor.maxX + 12, y: anchor.maxY - size.height)
        if origin.x + size.width > screen.maxX - 8 {
            origin.x = anchor.minX - size.width - 12
        }
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
        origin.y = min(max(origin.y, screen.minY + 8), screen.maxY - size.height - 8)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    func hide() {
        currentURL = nil
        window?.orderOut(nil)
    }

    @objc private func closeTapped() { hide() }

    @objc private func copyPathTapped() {
        guard let url = currentURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    @objc private func revealTapped() {
        guard let url = currentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - 内容填充

    private func populate(_ url: URL) {
        let entry = FileEntry(url: url)
        iconView.image = NSWorkspace.shared.icon(forFile: url.path)
        nameLabel.stringValue = entry.name
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let kind = (try? url.resourceValues(forKeys: [.typeIdentifierKey]))?.typeIdentifier
            .flatMap { UTType($0)?.localizedDescription } ?? (isDir.boolValue ? "文件夹".localized : "文件".localized)
        kindLabel.stringValue = kind

        let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        var rows: [(String, String)] = []
        if isDir.boolValue {
            if let children = try? FileManager.default.contentsOfDirectory(atPath: url.path) {
                rows.append(("项目".localized, "\(children.count)"))
            }
            rows.append(("位置".localized, url.deletingLastPathComponent().path))
        } else {
            rows.append(("大小".localized, entry.size.map { Formatters.byteCount($0) } ?? "--"))
            if let created = attrs[.creationDate] as? Date {
                rows.append(("创建时间".localized, Formatters.absoluteDate(created)))
            }
        }
        if let modified = entry.modified {
            rows.append(("修改时间".localized, Formatters.absoluteDate(modified)))
        }
        let tags = FinderColors.tagNames(for: url)
        if !tags.isEmpty {
            rows.append(("Finder 标签".localized, tags.joined(separator: "、")))
        }
        metaStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (label, value) in rows {
            let row = NSView()
            row.translatesAutoresizingMaskIntoConstraints = false
            let k = NSTextField(labelWithString: label + "：")
            k.font = AppFonts.font(10.5, weight: .medium)
            k.textColor = .secondaryLabelColor
            let v = NSTextField(labelWithString: value)
            v.font = AppFonts.font(10.5)
            v.textColor = .labelColor
            v.lineBreakMode = .byTruncatingMiddle
            k.translatesAutoresizingMaskIntoConstraints = false
            v.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(k)
            row.addSubview(v)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 17),
                k.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
                k.widthAnchor.constraint(equalToConstant: 76),
                k.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                v.leadingAnchor.constraint(equalTo: k.trailingAnchor, constant: 4),
                v.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
                v.centerYAnchor.constraint(equalTo: row.centerYAnchor)
            ])
            metaStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: metaStack.widthAnchor).isActive = true
        }
        pathLabel.stringValue = url.path

        previewImageView.isHidden = true
        previewTextView.isHidden = false
        previewTextView.string = "正在生成预览…".localized
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let image = self.loadPreviewImage(for: url)
            let snippet = image == nil ? self.loadTextSnippet(for: url) : nil
            DispatchQueue.main.async {
                guard self.currentURL?.path == url.path else { return }
                if let img = image {
                    self.previewImageView.image = img
                    self.previewImageView.isHidden = false
                    self.previewTextView.isHidden = true
                } else if let text = snippet {
                    self.previewTextView.string = text
                    self.previewTextView.isHidden = false
                    self.previewImageView.isHidden = true
                } else {
                    self.showQuickLookThumbnail(for: url)
                }
            }
        }
    }

    private func loadPreviewImage(for url: URL) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let h = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        guard w > 0, h > 0 else { return nil }
        let exif = props?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        var details = ["\(w) × \(h)"]
        if let model = exif?[kCGImagePropertyExifLensModel] as? String, !model.isEmpty { details.append(model) }
        if let iso = exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = iso.first {
            details.append("ISO \(first)")
        }
        if let f = exif?[kCGImagePropertyExifFNumber] as? NSNumber {
            details.append(String(format: "f/%.1f", f.doubleValue))
        }
        if let exp = exif?[kCGImagePropertyExifExposureTime] as? NSNumber, exp.doubleValue > 0 {
            let s = exp.doubleValue >= 1 ? String(format: "%.1fs", exp.doubleValue) : "1/\(Int((1 / exp.doubleValue).rounded()))s"
            details.append(s)
        }
        DispatchQueue.main.async { [weak self] in
            guard self?.currentURL?.path == url.path else { return }
            self?.kindLabel.stringValue = details.joined(separator: " · ")
        }
        guard let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private func loadTextSnippet(for url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        let textExts = ["swift", "m", "mm", "h", "c", "cpp", "hpp", "java", "kt", "py", "js", "jsx", "ts",
                        "tsx", "html", "htm", "css", "scss", "json", "jsonc", "xml", "plist", "yaml", "yml",
                        "toml", "ini", "conf", "sh", "zsh", "bash", "sql", "go", "rb", "php", "rs", "txt",
                        "md", "rtf", "csv", "log", "vue", "svelte", "lua", "r", "dart", "scala"]
        guard textExts.contains(ext) || ext.isEmpty,
              let data = try? Data(contentsOf: url),
              !data.isEmpty,
              let text = String(data: data.prefix(32768), encoding: .utf8),
              !text.contains("\0") else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).prefix(12)
        let joined = lines.joined(separator: "\n")
        return joined.count > 700 ? String(joined.prefix(700)) + "\n…" : joined
    }

    private func showQuickLookThumbnail(for url: URL) {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: NSSize(width: 280, height: 148),
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            DispatchQueue.main.async {
                guard let self = self, self.currentURL?.path == url.path else { return }
                self.previewImageView.image = rep?.nsImage ?? self.iconView.image
                self.previewImageView.isHidden = false
                self.previewTextView.isHidden = true
            }
        }
    }
}
