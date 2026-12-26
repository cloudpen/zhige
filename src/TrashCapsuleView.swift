import AppKit

/// 拖拽期间在画布左上角临时出现的「废纸篓」投放胶囊
protocol TrashCapsuleDelegate: AnyObject {
    /// 用户确认删除后返回 true；取消则返回 false
    func trashCapsule(_ view: TrashCapsuleView, confirmTrash urls: [URL]) -> Bool
}

final class TrashCapsuleView: NSView {
    weak var delegate: TrashCapsuleDelegate?

    static let capsuleWidth: CGFloat = 124
    static let capsuleHeight: CGFloat = 38

    var colors: ThemeColors = Formatters.colorForTheme(.light, palette: .paper, style: .classic) {
        didSet { needsDisplay = true }
    }
    private var dropHighlight = false

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        registerForDraggedTypes([.fileURL, .string, internalDragType, stagingDragType])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = 14
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                   xRadius: radius, yRadius: radius)
        let tint = NSColor.systemRed

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = colors.primary.withAlphaComponent(0.07)
        shadow.shadowBlurRadius = 9
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        colors.card.setFill()
        outline.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        colors.cardHeader.setFill()
        bounds.fill()
        tint.withAlphaComponent(dropHighlight ? 0.16 : 0.07).setFill()
        bounds.fill()
        NSGraphicsContext.restoreGraphicsState()

        (dropHighlight ? tint.withAlphaComponent(0.85) : capsuleBorderColor(for: colors)).setStroke()
        outline.lineWidth = dropHighlight ? 1.5 : 1
        outline.stroke()

        let iconRect = NSRect(x: 10, y: 9, width: 20, height: 20)
        tint.withAlphaComponent(dropHighlight ? 0.26 : 0.14).setFill()
        NSBezierPath(roundedRect: iconRect, xRadius: 6, yRadius: 6).fill()
        if let icon = NSImage(systemSymbolName: "trash", accessibilityDescription: "废纸篓".localized) {
            let tinted = icon.copy() as? NSImage
            tinted?.isTemplate = true
            tint.withAlphaComponent(dropHighlight ? 0.95 : 0.78).setFill()
            tinted?.draw(in: iconRect.insetBy(dx: 3, dy: 3))
        }
        let title = "废纸篓".localized as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: AppFonts.font(12.5, weight: .semibold),
            .foregroundColor: dropHighlight ? tint : colors.primary
        ]
        title.draw(at: NSPoint(x: 36, y: 10), withAttributes: attrs)
    }

    private func extractDroppedURLs(from info: NSDraggingInfo) -> [URL] {
        var urls: [URL] = []
        for item in info.draggingPasteboard.pasteboardItems ?? [] {
            if let str = item.string(forType: .fileURL), let url = URL(string: str), url.isFileURL {
                urls.append(url)
            } else if let str = item.string(forType: .string),
                      str.hasPrefix("/"), FileManager.default.fileExists(atPath: str) {
                urls.append(URL(fileURLWithPath: str))
            }
        }
        return urls
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { validateDrop(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { validateDrop(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropHighlight = false
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHighlight = false
        needsDisplay = true
        let urls = extractDroppedURLs(from: sender)
        guard !urls.isEmpty else { return false }
        return delegate?.trashCapsule(self, confirmTrash: urls) ?? false
    }

    private func validateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingSourceOperationMask.contains(.move) {
            let ok = !extractDroppedURLs(from: sender).isEmpty
            if ok != dropHighlight {
                dropHighlight = ok
                needsDisplay = true
            }
            return ok ? .move : []
        }
        if dropHighlight {
            dropHighlight = false
            needsDisplay = true
        }
        return []
    }
}
