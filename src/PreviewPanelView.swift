import AppKit

/// 独立窗口右侧预览面板：参照 Finder 预览窗格——顶部通栏大预览区（贴面板顶端，
/// 文件图片、Quick Look 缩略图或大号文件图标按比例尽量放大），下方依次为名称、
/// 类型、属性信息与文本内容摘录。随列表选中、目录内容与主题变化实时刷新。
final class PreviewPanelView: NSView {
    /// 默认宽度（开启预览面板或拖动分隔线前的初始宽度）
    static let width: CGFloat = 320
    /// 拖动分隔线允许的最小宽度
    static let minWidth: CGFloat = 240

    var colors: ThemeColors {
        didSet {
            guard colors != oldValue else { return }
            applyTheme()
            needsDisplay = true
        }
    }

    // MARK: - 子视图

    private let scrollView = NSScrollView()
    private let doc = FlippedContainerView()
    private let thumbBox = NSView()
    private let thumbView = NSImageView()
    private let nameLabel = NSTextField(wrappingLabelWithString: "")
    private let kindLabel = NSTextField(labelWithString: "")
    private let divider = NSView()
    private let infoStack = NSStackView()
    private let excerptStack = NSStackView()
    private let excerptDivider = NSView()
    private let excerptCaption = NSTextField(labelWithString: "内容预览".localized)
    private let excerptLabel = NSTextField(wrappingLabelWithString: "")

    private var thumbHeightConstraint: NSLayoutConstraint!
    /// 顶部预览区宽高比（宽 / 高）；nil 表示图标型内容（文件夹、多选等），高度取固定值
    private var previewAspect: CGFloat?
    private var infoRows: [InfoRow] = []
    private var thumbToken = 0
    private var lastState: (selected: [URL], directory: URL, entryCount: Int)?

    private final class InfoRow {
        let title = NSTextField(labelWithString: "")
        let value = NSTextField(wrappingLabelWithString: "")
    }

    /// 可摘录正文的文本类扩展名白名单（排除富文本与网页源码，避免显示标记噪声）
    private static let textExtensions: Set<String> = [
        "txt", "text", "md", "markdown", "swift", "m", "mm", "h", "c", "cpp", "cc", "hpp",
        "py", "rb", "js", "ts", "jsx", "tsx", "json", "xml", "yml", "yaml", "toml", "ini",
        "conf", "css", "scss", "sh", "zsh", "bash", "sql", "log", "csv", "tsv", "plist"
    ]
    private static let excerptLimit = 1600
    private static let excerptMaxBytes = 400_000

    // MARK: - 初始化

    init(colors: ThemeColors) {
        self.colors = colors
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        setup()
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        doc.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = doc
        let clip = scrollView.contentView
        NSLayoutConstraint.activate([
            doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.topAnchor.constraint(equalTo: clip.topAnchor),
            doc.widthAnchor.constraint(equalTo: clip.widthAnchor)
        ])

        // 顶部预览区：通栏贴顶，高度随图片比例与面板高度自适应
        thumbBox.translatesAutoresizingMaskIntoConstraints = false
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbView.imageAlignment = .alignCenter
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbBox.addSubview(thumbView)
        doc.addSubview(thumbBox)
        thumbHeightConstraint = thumbBox.heightAnchor.constraint(equalToConstant: 240)

        nameLabel.maximumNumberOfLines = 2
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.isSelectable = false
        kindLabel.lineBreakMode = .byTruncatingTail
        kindLabel.isSelectable = false

        for line in [divider, excerptDivider] {
            line.translatesAutoresizingMaskIntoConstraints = false
            line.wantsLayer = true
        }

        infoStack.translatesAutoresizingMaskIntoConstraints = false
        infoStack.orientation = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 7

        excerptStack.translatesAutoresizingMaskIntoConstraints = false
        excerptStack.orientation = .vertical
        excerptStack.alignment = .leading
        excerptStack.spacing = 6
        excerptCaption.isSelectable = false
        excerptLabel.maximumNumberOfLines = 0
        excerptLabel.lineBreakMode = .byWordWrapping
        excerptLabel.isSelectable = false
        excerptStack.addArrangedSubview(excerptDivider)
        excerptStack.addArrangedSubview(excerptCaption)
        excerptStack.addArrangedSubview(excerptLabel)
        excerptStack.setCustomSpacing(10, after: excerptDivider)

        for sub in [nameLabel, kindLabel, divider, infoStack, excerptStack] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            doc.addSubview(sub)
        }

        let pad: CGFloat = 16
        NSLayoutConstraint.activate([
            thumbBox.topAnchor.constraint(equalTo: doc.topAnchor),
            thumbBox.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            thumbBox.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            thumbHeightConstraint,
            thumbView.topAnchor.constraint(equalTo: thumbBox.topAnchor, constant: 10),
            thumbView.bottomAnchor.constraint(equalTo: thumbBox.bottomAnchor, constant: -10),
            thumbView.leadingAnchor.constraint(equalTo: thumbBox.leadingAnchor, constant: 12),
            thumbView.trailingAnchor.constraint(equalTo: thumbBox.trailingAnchor, constant: -12),

            nameLabel.topAnchor.constraint(equalTo: thumbBox.bottomAnchor, constant: 8),
            nameLabel.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: pad),
            nameLabel.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -pad),
            kindLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),
            kindLabel.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: pad),
            kindLabel.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -pad),
            divider.topAnchor.constraint(equalTo: kindLabel.bottomAnchor, constant: 12),
            divider.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: pad),
            divider.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -pad),
            divider.heightAnchor.constraint(equalToConstant: 1),
            infoStack.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 11),
            infoStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: pad),
            infoStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -pad),
            excerptStack.topAnchor.constraint(equalTo: infoStack.bottomAnchor, constant: 12),
            excerptStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: pad),
            excerptStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -pad),
            doc.bottomAnchor.constraint(equalTo: excerptStack.bottomAnchor, constant: 18),
            excerptDivider.widthAnchor.constraint(equalTo: excerptStack.widthAnchor),
            excerptDivider.heightAnchor.constraint(equalToConstant: 1),
            excerptCaption.widthAnchor.constraint(equalTo: excerptStack.widthAnchor),
            excerptLabel.widthAnchor.constraint(equalTo: excerptStack.widthAnchor)
        ])

        setExcerpt(nil)
        configureFonts()
    }

    private func configureFonts() {
        nameLabel.font = AppFonts.font(14, weight: .semibold)
        kindLabel.font = AppFonts.font(12)
        excerptCaption.font = AppFonts.font(12, weight: .medium)
        excerptLabel.font = NSFont.monospacedSystemFont(ofSize: max(9, 11 * AppFonts.base / AppFonts.reference), weight: .regular)
        for row in infoRows {
            row.title.font = AppFonts.font(12)
            row.value.font = AppFonts.font(12)
        }
    }

    private func applyTheme() {
        divider.layer?.backgroundColor = colors.separator.cgColor
        excerptDivider.layer?.backgroundColor = colors.separator.cgColor
        nameLabel.textColor = colors.primary
        kindLabel.textColor = colors.secondary
        excerptCaption.textColor = colors.secondary
        excerptLabel.textColor = colors.primary
        for row in infoRows {
            row.title.textColor = colors.secondary
            row.value.textColor = colors.primary
        }
        configureFonts()
    }

    // MARK: - 对外更新

    /// 刷新预览内容：single 选中项、多选摘要，或未选中时的当前目录概况
    func update(selected: [URL], directory: URL, entryCount: Int) {
        lastState = (selected, directory, entryCount)
        thumbToken += 1
        let token = thumbToken
        setExcerpt(nil)
        if selected.count > 1 {
            renderMultiSelection(selected, directory: directory, token: token)
        } else {
            let target = selected.first ?? directory
            renderSingle(target, isSelection: !selected.isEmpty, directory: directory,
                         entryCount: entryCount, token: token)
        }
    }

    // MARK: - 单选 / 目录概况

    private func renderSingle(_ target: URL, isSelection: Bool, directory: URL,
                              entryCount: Int, token: Int) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
                                         .contentTypeKey, .contentModificationDateKey, .creationDateKey]
        let values = try? target.resourceValues(forKeys: keys)
        let isDir = values?.isDirectory ?? false
        let displayName = target.lastPathComponent.isEmpty ? target.path : target.lastPathComponent
        nameLabel.stringValue = displayName
        nameLabel.toolTip = target.path
        kindLabel.stringValue = StatusBarSummary.typeDescription(for: target, isDirectory: isDir,
                                                                 contentType: values?.contentType)

        var items: [(title: String, value: String, tip: String?)] = []
        if isDir {
            // 文件夹占用空间由缓存异步计算，完成后回填首行（只发起一次带回调的查询）
            let lookup = FolderSizeCache.shared.lookup(for: target.path) { [weak self] in
                guard let self, let state = self.lastState,
                      (state.selected.first ?? state.directory).path == target.path else { return }
                self.update(selected: state.selected, directory: state.directory,
                            entryCount: state.entryCount)
            }
            let sizeBytes: Int64?
            if case .ready(let bytes) = lookup { sizeBytes = bytes } else { sizeBytes = nil }
            let count = isSelection ? immediateChildCount(of: target) : entryCount
            items.append(("大小".localized, folderSummaryText(count: count, bytes: sizeBytes), nil))
        } else if let size = values?.fileSize {
            items.append(("大小".localized, Formatters.byteCount(Int64(size)), nil))
        }
        if let modified = values?.contentModificationDate {
            items.append(("修改时间".localized, StatusBarSummary.formattedDate(modified), nil))
        }
        if let created = values?.creationDate {
            items.append(("创建时间".localized, StatusBarSummary.formattedDate(created), nil))
        }
        let parentPath = target.deletingLastPathComponent().path
        items.append(("所在位置".localized, abbreviatedPath(parentPath), parentPath))
        setInfoItems(items)

        if isDir {
            showIcon(ThumbnailCache.shared.icon(for: target, isDirectory: true, size: 144))
            setExcerpt(nil)
        } else {
            requestThumbnail(for: target, token: token)
            setExcerpt(textExcerpt(for: target, values: values))
        }
    }

    private func immediateChildCount(of url: URL) -> Int? {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.count
    }

    private func folderSummaryText(count: Int?, bytes: Int64?) -> String {
        var parts: [String] = []
        if let count { parts.append(L10n.fmt("%@ 项", String(count))) }
        if let bytes { parts.append(L10n.fmt("占用 %@", Formatters.byteCount(bytes))) }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    // MARK: - 多选摘要

    private func renderMultiSelection(_ urls: [URL], directory: URL, token: Int) {
        nameLabel.stringValue = L10n.fmt("已选择 %@ 个项目", String(urls.count))
        nameLabel.toolTip = nil
        kindLabel.stringValue = StatusBarSummary.selectionText(for: urls) ?? ""
        showIcon(ThumbnailCache.shared.icon(for: urls[0], isDirectory: fileIsDirectory(urls[0]), size: 132))

        var items: [(title: String, value: String, tip: String?)] = []
        let parents = Set(urls.map { $0.deletingLastPathComponent().path })
        if parents.count == 1, let parent = parents.first {
            items.append(("所在位置".localized, abbreviatedPath(parent), parent))
        } else {
            items.append(("所在位置".localized, "多个位置".localized, nil))
        }
        setInfoItems(items)
        setExcerpt(nil)
    }

    private func fileIsDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    // MARK: - 预览区尺寸

    /// 按预览内容与面板尺寸计算顶部预览区高度：图片按宽高比铺满宽度并封顶于面板高度的一半左右，
    /// 图标型内容取固定高度；窗口缩放后同步重算
    private func updateThumbHeight() {
        let panelW = bounds.width > 0 ? bounds.width : Self.width
        let panelH = bounds.height > 0 ? bounds.height : 560
        let contentW = panelW - 24
        let maxH = min(460, max(200, panelH * 0.58))
        let h: CGFloat
        if let aspect = previewAspect {
            h = min(max(contentW / max(aspect, 0.2), 110), maxH)
        } else {
            h = min(236, maxH)
        }
        if abs(thumbHeightConstraint.constant - h) > 0.5 {
            thumbHeightConstraint.constant = h
        }
    }

    override func layout() {
        super.layout()
        updateThumbHeight()
    }

    // MARK: - 缩略图

    private func showIcon(_ image: NSImage) {
        thumbView.imageScaling = .scaleNone
        thumbView.image = image
        previewAspect = nil
        updateThumbHeight()
    }

    private func showThumbnail(_ image: NSImage) {
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.image = image
        previewAspect = image.size.height > 0 ? image.size.width / image.size.height : nil
        updateThumbHeight()
    }

    private func requestThumbnail(for url: URL, token: Int) {
        // 请求等待期间先以系统图标占位，生成完成后替换为真实缩略图
        let placeholder = { ThumbnailCache.shared.icon(for: url, isDirectory: false, size: 128) }
        showIcon(placeholder())
        let immediate = ThumbnailCache.shared.request(for: url, size: 480) { [weak self] image in
            guard let self, self.thumbToken == token else { return }
            if let image {
                self.showThumbnail(image)
            } else {
                self.showIcon(placeholder())
            }
        }
        if let immediate { showThumbnail(immediate) }
    }

    // MARK: - 文本内容摘录

    private func textExcerpt(for url: URL, values: URLResourceValues?) -> String? {
        let ext = url.pathExtension.lowercased()
        guard Self.textExtensions.contains(ext) else { return nil }
        if let size = values?.fileSize, size > Self.excerptMaxBytes { return nil }
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        if normalized.count <= Self.excerptLimit { return normalized }
        return String(normalized.prefix(Self.excerptLimit)) + "…"
    }

    private func setExcerpt(_ text: String?) {
        let hasText = !(text ?? "").isEmpty
        excerptDivider.isHidden = !hasText
        excerptCaption.isHidden = !hasText
        excerptLabel.isHidden = !hasText
        excerptLabel.stringValue = hasText ? (text ?? "") : ""
    }

    // MARK: - 属性信息行

    private func setInfoItems(_ items: [(title: String, value: String, tip: String?)]) {
        infoStack.arrangedSubviews.forEach { view in
            infoStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        infoRows.removeAll()
        for item in items {
            let row = InfoRow()
            row.title.translatesAutoresizingMaskIntoConstraints = false
            row.value.translatesAutoresizingMaskIntoConstraints = false
            row.title.stringValue = item.title
            row.title.font = AppFonts.font(12)
            row.title.textColor = colors.secondary
            row.title.isSelectable = false
            row.value.stringValue = item.value
            row.value.font = AppFonts.font(12)
            row.value.textColor = colors.primary
            row.value.maximumNumberOfLines = 2
            row.value.lineBreakMode = .byTruncatingMiddle
            row.value.isSelectable = false
            row.value.toolTip = item.tip
            row.title.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.title.setContentHuggingPriority(.required, for: .horizontal)
            let rowStack = NSStackView(views: [row.title, row.value])
            rowStack.translatesAutoresizingMaskIntoConstraints = false
            rowStack.orientation = .horizontal
            rowStack.alignment = .firstBaseline
            rowStack.spacing = 10
            rowStack.distribution = .fill
            infoStack.addArrangedSubview(rowStack)
            NSLayoutConstraint.activate([
                rowStack.widthAnchor.constraint(equalTo: infoStack.widthAnchor),
                row.title.widthAnchor.constraint(equalToConstant: 56)
            ])
            infoRows.append(row)
        }
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    // MARK: - 绘制

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        colors.card.setFill()
        bounds.fill()
        // 左侧竖向分隔线（非翻转坐标）
        colors.separator.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
    }
}
