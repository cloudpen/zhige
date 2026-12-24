import AppKit
import QuickLook
import QuickLookUI

final class QuickLookCenter: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCenter()
    private var urls: [URL] = []

    func present(_ urls: [URL], toggle: Bool = false) {
        guard !urls.isEmpty else { return }
        let panel = QLPreviewPanel.shared()!
        if toggle && panel.isVisible && self.urls == urls {
            panel.close()
            return
        }
        self.urls = urls
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        if !panel.isVisible { panel.makeKeyAndOrderFront(nil) }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
        urls[index] as QLPreviewItem
    }

    func previewPanel(_ panel: QLPreviewPanel, handle event: NSEvent) -> Bool {
        if event.type == .keyDown && (event.keyCode == 53 || event.keyCode == 49) {
            panel.close()
            return true
        }
        return false
    }
}
