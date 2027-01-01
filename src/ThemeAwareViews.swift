import AppKit

/// 枝格明暗外观变更通知（系统切换或设置里手动切换主题时发出）
extension Notification.Name {
    static let zhigeThemeDidChange = Notification.Name("ZhigeThemeDidChange")
}

/// 主窗口当前的窗口级外观；nil 表示跟随系统。
/// 辅助窗口据此同步，避免主窗口已切主题而关于/命令面板等窗口仍停留在旧外观。
enum ZhigeThemeSync {
    static var windowAppearance: NSAppearance?

    static func apply(to window: NSWindow?) {
        guard let window else { return }
        window.appearance = windowAppearance
        window.invalidateThemeColors()
    }
}

extension NSWindow {
    /// 递归标脏整棵视图树，使动态系统色按当前外观重新解析
    func invalidateThemeColors() {
        guard let root = contentView else { return }
        var stack: [NSView] = [root]
        while let v = stack.popLast() {
            v.needsDisplay = true
            stack.append(contentsOf: v.subviews)
        }
    }
}

/// 按当前外观动态绘制窗口底色的视图，避免 layer 固化创建时的明暗颜色
final class ThemeWindowBackgroundView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
}

/// 按当前外观动态绘制分隔线
final class ThemeSeparatorView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }
}
