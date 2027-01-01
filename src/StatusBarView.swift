import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// 状态栏路径描述：把磁盘路径拆成「磁盘名 › 各级目录 › 文件名」的面包屑分段，附带右侧统计信息
struct StatusBarPath: Equatable {
    let components: [String]
    /// 附加说明，例如「等 N 项」或失效条目标记
    let trailing: String?
    /// 完整路径（纯文本），用于悬浮提示与右键复制
    let fullPath: String
    /// 右侧统计信息：选中文件的大小、类型、修改时间，或文件夹项目数与占用空间
    let stats: String?
    /// 与 components 一一对应的磁盘路径；虚拟路径（搜索结果、虚拟选集）为空
    let componentPaths: [String]

    init(path: String, trailing: String? = nil, stats: String? = nil) {
        let displayPath = (path as NSString).standardizingPath
        self.components = StatusBarPath.breadcrumb(for: displayPath)
        self.componentPaths = StatusBarPath.componentPaths(for: displayPath, components: components)
        self.trailing = trailing
        self.fullPath = displayPath
        self.stats = stats
    }

    /// 虚拟对象（搜索结果卡片、未选中条目的选集卡片）没有单一磁盘路径，以名称作两级面包屑
    init(virtualTitle: String, detail: String, trailing: String? = nil, stats: String? = nil) {
        self.components = detail.isEmpty ? [virtualTitle] : [virtualTitle, detail]
        self.componentPaths = Array(repeating: "", count: components.count)
        self.trailing = trailing
        self.fullPath = detail.isEmpty ? virtualTitle : "\(virtualTitle)：\(detail)"
        self.stats = stats
    }

    private static let rootVolumeName: String = {
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? "Macintosh HD"
    }()

    /// 根卷以卷名（如 Macintosh HD）开头；/Volumes 下的外接卷直接以卷名开头
    static func breadcrumb(for path: String) -> [String] {
        guard path != "/" else { return [rootVolumeName] }
        var parts = (path as NSString).pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if parts.first == "Volumes", parts.count >= 2 {
            parts.removeFirst()
            return parts
        }
        if parts.isEmpty { return [rootVolumeName] }
        return [rootVolumeName] + parts
    }

    /// 把面包屑各分段还原为磁盘路径：根卷对应「/」，外接卷以 /Volumes/<卷名> 开头
    static func componentPaths(for path: String, components: [String]) -> [String] {
        guard !components.isEmpty else { return [] }
        if path == "/" { return ["/"] }
        var result: [String] = []
        if path.hasPrefix("/Volumes/") {
            var current = "/Volumes/" + components[0]
            result.append(current)
            for component in components.dropFirst() {
                current = (current as NSString).appendingPathComponent(component)
                result.append(current)
            }
        } else {
            result.append("/")
            var current = ""
            for component in components.dropFirst() {
                current = current.isEmpty ? "/" + component : (current as NSString).appendingPathComponent(component)
                result.append(current)
            }
        }
        return result.count == components.count ? result : Array(repeating: "", count: components.count)
    }
}

/// 状态栏右侧统计文本：选中项属性与文件夹概况
enum StatusBarSummary {
    private static let zhTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    private static let zhFullDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private static let enTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d, HH:mm"
        return f
    }()

    private static let enFullDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d, yyyy, HH:mm"
        return f
    }()

    static func formattedDate(_ date: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        if L10n.isChinese { return (sameYear ? zhTime : zhFullDate).string(from: date) }
        return (sameYear ? enTime : enFullDate).string(from: date)
    }

    static func typeDescription(for url: URL, isDirectory: Bool, contentType: UTType?) -> String {
        if isDirectory { return L10n.isChinese ? "文件夹" : "Folder" }
        if let contentType, let desc = contentType.localizedDescription, !desc.isEmpty { return desc }
        let ext = url.pathExtension
        if !ext.isEmpty { return L10n.fmt("%@ 文件", ext.uppercased()) }
        return L10n.isChinese ? "文件" : "File"
    }

    /// 选中项统计：单选给大小、类型、修改时间；多选给数量与合计大小（含文件夹时给文件夹数）
    static func selectionText(for urls: [URL]) -> String? {
        guard !urls.isEmpty else { return nil }
        if urls.count == 1 {
            let url = urls[0]
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentTypeKey, .contentModificationDateKey]
            let values = try? url.resourceValues(forKeys: keys)
            let isDir = values?.isDirectory ?? false
            var parts: [String] = []
            if !isDir, let size = values?.fileSize { parts.append(Formatters.byteCount(Int64(size))) }
            parts.append(typeDescription(for: url, isDirectory: isDir, contentType: values?.contentType))
            if let date = values?.contentModificationDate { parts.append(formattedDate(date)) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        // 多选：数量过大时只报数量，避免逐项读取拖慢界面
        if urls.count <= 200 {
            var total: Int64 = 0
            var dirCount = 0
            var sizeKnown = true
            for url in urls {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory ?? false {
                    dirCount += 1
                    continue
                }
                if let size = values?.fileSize { total += Int64(size) } else { sizeKnown = false }
            }
            if dirCount == 0 && sizeKnown {
                return L10n.fmt("已选 %@ 项 · 合计 %@", String(urls.count), Formatters.byteCount(total))
            }
            if dirCount > 0 {
                return L10n.fmt("已选 %@ 项 · 含 %@ 个文件夹", String(urls.count), String(dirCount))
            }
        }
        return L10n.fmt("已选 %@ 项", String(urls.count))
    }

    /// 未选中任何条目时的当前卡片概况：项目数 + 文件夹占用空间（计算完成后才出现）
    static func folderText(count: Int, sizeBytes: Int64?) -> String {
        var text = count == 0 ? "空文件夹".localized : L10n.fmt("共 %@ 项", String(count))
        if let sizeBytes {
            text += " · " + L10n.fmt("占用 %@", Formatters.byteCount(sizeBytes))
        }
        return text
    }
}

/// 窗口底部状态栏：左侧显示当前卡片目录或选中文件的路径，右侧显示统计信息与文件操作进度
final class StatusBarView: NSView {
    static let height: CGFloat = 26

    var colors: ThemeColors {
        didSet { if colors != oldValue { rebuild() } }
    }
    var pathInfo: StatusBarPath? {
        didSet { if pathInfo != oldValue { rebuild() } }
    }
    /// 点击路径中某个文件夹分段时触发：参数为该分段的磁盘目录路径与当前展示的完整路径
    var onSelectPath: ((String, String) -> Void)?
    /// 最近一次绘制得到的路径分段点击区域（与文字位置一致）
    private var segmentHitRects: [(rect: NSRect, path: String)] = []
    private var progressState: OperationProgressState?
    private var leftAttributed: NSAttributedString?
    private var rightAttributed: NSAttributedString?
    /// 进行中且可计算比例时非 nil，右侧会在文字后绘制细进度条
    private var rightFraction: Double?

    init(colors: ThemeColors) {
        self.colors = colors
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        NotificationCenter.default.addObserver(self, selector: #selector(progressDidChange(_:)),
                                               name: OperationProgressCenter.didChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { NotificationCenter.default.removeObserver(self) }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    /// 字体或主题变化后按当前内容重建显示
    func refresh() {
        rebuild()
    }

    @objc private func progressDidChange(_ note: Notification) {
        progressState = OperationProgressCenter.shared.state
        // 文件操作在主线程同步执行：立即绘制并提交图层，让进度在阻塞期间逐项可见
        if window != nil, !isHiddenOrHasHiddenAncestor {
            displayIfNeeded()
            CATransaction.flush()
        }
    }

    private func rebuild() {
        toolTip = pathInfo?.fullPath
        leftAttributed = buildLeft()
        rightAttributed = nil
        rightFraction = nil

        if let progress = progressState {
            rightAttributed = buildRight(progress.text, color: colors.primary)
            rightFraction = progress.fraction
        } else if let stats = pathInfo?.stats, !stats.isEmpty {
            rightAttributed = buildRight(stats, color: colors.secondary)
        }
        needsDisplay = true
    }

    private func buildLeft() -> NSAttributedString? {
        guard let info = pathInfo, !info.components.isEmpty else { return nil }
        let font = AppFonts.font(11.5)
        let lastFont = AppFonts.font(11.5, weight: .medium)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingHead
        style.alignment = .left

        let result = NSMutableAttributedString()
        let separatorAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: colors.secondary.withAlphaComponent(0.55),
            .paragraphStyle: style
        ]
        let noteAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: colors.secondary.withAlphaComponent(0.8),
            .paragraphStyle: style
        ]
        for (idx, component) in info.components.enumerated() {
            if idx > 0 {
                result.append(NSAttributedString(string: "  >  ", attributes: separatorAttrs))
            }
            let isLast = idx == info.components.count - 1
            let attrs: [NSAttributedString.Key: Any] = [
                .font: isLast ? lastFont : font,
                .foregroundColor: isLast ? colors.primary : colors.secondary,
                .paragraphStyle: style
            ]
            result.append(NSAttributedString(string: component, attributes: attrs))
            if isLast, let trailing = info.trailing, !trailing.isEmpty {
                result.append(NSAttributedString(string: "  \(trailing)", attributes: noteAttrs))
            }
        }
        return result
    }

    private func buildRight(_ text: String, color: NSColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .right
        return NSAttributedString(string: text, attributes: [
            .font: AppFonts.font(11.5),
            .foregroundColor: color,
            .paragraphStyle: style
        ])
    }

    override func draw(_ dirtyRect: NSRect) {
        colors.card.setFill()
        bounds.fill()
        colors.separator.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()

        let padding: CGFloat = 12
        let gap: CGFloat = 14
        let barWidth: CGFloat = 76
        let barGap: CGFloat = 10
        let available = max(0, bounds.width - padding * 2)

        let showBar = rightAttributed != nil && rightFraction != nil
        let barReserve = showBar ? barWidth + barGap : 0
        var rightTextWidth: CGFloat = 0
        if let right = rightAttributed {
            let natural = ceil(right.size().width)
            // 右侧最多占六成宽度，并给左侧路径留出至少 120pt
            let limit = max(0, min(available * 0.6, available - 120))
            rightTextWidth = min(natural, max(0, limit - barReserve))
        }
        let rightBlock = rightTextWidth + barReserve

        if rightTextWidth > 0, let right = rightAttributed {
            let lineHeight = ceil(right.size().height)
            let rect = NSRect(x: bounds.width - padding - rightBlock,
                              y: max(0, (bounds.height - lineHeight) / 2),
                              width: rightTextWidth, height: lineHeight)
            right.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
        if showBar, let fraction = rightFraction {
            let trackX = bounds.width - padding - barWidth
            let trackRect = NSRect(x: trackX, y: floor((bounds.height - 3) / 2), width: barWidth, height: 3)
            colors.secondary.withAlphaComponent(0.22).setFill()
            NSBezierPath(roundedRect: trackRect, xRadius: 1.5, yRadius: 1.5).fill()
            let clamped = max(0, min(1, fraction))
            if clamped > 0 {
                let width = min(barWidth, max(3, clamped * barWidth))
                colors.primary.withAlphaComponent(0.65).setFill()
                NSBezierPath(roundedRect: NSRect(x: trackX, y: trackRect.minY, width: width, height: 3),
                             xRadius: 1.5, yRadius: 1.5).fill()
            }
        }

        guard let left = leftAttributed, let info = pathInfo else {
            segmentHitRects = []
            return
        }
        let leftWidth = available - rightBlock - (rightBlock > 0 ? gap : 0)
        guard leftWidth > 8 else {
            segmentHitRects = []
            return
        }
        let lineHeight = ceil(left.size().height)
        let rect = NSRect(x: padding, y: max(0, (bounds.height - lineHeight) / 2),
                          width: leftWidth, height: lineHeight)
        let hits = computeSegmentHitRects(for: info, in: rect)
        let hitsChanged = hits.count != segmentHitRects.count
            || zip(hits, segmentHitRects).contains { !$0.rect.equalTo($1.rect) || $0.path != $1.path }
        if hitsChanged {
            segmentHitRects = hits
            window?.invalidateCursorRects(for: self)
        }
        left.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    /// 计算面包屑各分段（与 buildLeft 绘制顺序、字号、分隔符一致）的可点击区域
    private func computeSegmentHitRects(for info: StatusBarPath, in rect: NSRect) -> [(rect: NSRect, path: String)] {
        let font = AppFonts.font(11.5)
        let lastFont = AppFonts.font(11.5, weight: .medium)
        let separatorWidth = ceil(("  >  " as NSString).size(withAttributes: [.font: font]).width)
        let widths: [CGFloat] = info.components.enumerated().map { idx, text in
            let f = idx == info.components.count - 1 ? lastFont : font
            return ceil((text as NSString).size(withAttributes: [.font: f]).width)
        }
        let trailingWidth: CGFloat = {
            guard let trailing = info.trailing, !trailing.isEmpty else { return 0 }
            return ceil(("  \(trailing)" as NSString).size(withAttributes: [.font: font]).width)
        }()
        let total = widths.reduce(0, +) + separatorWidth * CGFloat(max(0, widths.count - 1)) + trailingWidth
        // 内容超宽时按尾部截断（与 .byTruncatingHead 一致）：末尾仍贴齐右侧边界
        var x = total > rect.width ? rect.maxX - total : rect.minX
        var hits: [(rect: NSRect, path: String)] = []
        for (idx, width) in widths.enumerated() {
            if idx > 0 { x += separatorWidth }
            defer { x += width }
            guard idx < info.componentPaths.count else { continue }
            let path = info.componentPaths[idx]
            guard !path.isEmpty else { continue }
            let candidate = NSRect(x: x, y: rect.minY, width: width, height: rect.height)
            let clipped = candidate.intersection(rect)
            guard !clipped.isNull, clipped.width >= 4, clipped.height > 0 else { continue }
            hits.append((NSRect(x: clipped.minX, y: clipped.minY - 3, width: clipped.width, height: clipped.height + 6), path))
        }
        return hits
    }

    private func directoryExists(at path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        for hit in segmentHitRects where directoryExists(at: hit.path) {
            addCursorRect(hit.rect, cursor: .pointingHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = segmentHitRects.first(where: { $0.rect.contains(point) }),
              directoryExists(at: hit.path) else {
            super.mouseDown(with: event)
            return
        }
        onSelectPath?(hit.path, pathInfo?.fullPath ?? "")
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let info = pathInfo, !info.fullPath.isEmpty else { return nil }
        let menu = NSMenu()
        let copy = NSMenuItem(title: "复制完整路径".localized, action: #selector(copyPath), keyEquivalent: "")
        copy.target = self
        menu.addItem(copy)
        return menu
    }

    @objc private func copyPath() {
        guard let full = pathInfo?.fullPath, !full.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(full, forType: .string)
    }
}
