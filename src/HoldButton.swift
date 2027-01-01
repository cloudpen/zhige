import AppKit

/// 工具栏按钮：单击照常触发 action；按住超过片刻或右键则弹出操作历史
final class HoldButton: NSButton {
    var onLongPress: (() -> Void)?

    private var holdTimer: Timer?
    private var pressActive = false
    private let holdDuration: TimeInterval = 0.45

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressActive = true
        highlight(true)
        holdTimer?.invalidate()
        let timer = Timer(timeInterval: holdDuration, repeats: false) { [weak self] _ in
            guard let self, self.pressActive, let handler = self.onLongPress else { return }
            // 长按已生效：结束本次按压，避免松开时再触发单击，也避免按钮跟踪循环卡住
            self.pressActive = false
            self.holdTimer = nil
            self.highlight(false)
            handler()
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressActive else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !bounds.contains(point) {
            pressActive = false
            holdTimer?.invalidate()
            holdTimer = nil
            highlight(false)
        }
    }

    override func mouseUp(with event: NSEvent) {
        holdTimer?.invalidate()
        holdTimer = nil
        highlight(false)
        guard pressActive else { return }
        pressActive = false
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        _ = sendAction(action, to: target)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        onLongPress?()
    }
}
