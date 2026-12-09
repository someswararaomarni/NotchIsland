import AppKit
import Quartz

/// Quick Look (like Finder's space-bar preview) for screenshots, recordings and vault files.
final class QuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLook()
    private var urls: [URL] = []
    private var index = 0
    /// The file under the pointer, so the space bar can preview it.
    var hovered: URL?
    private var monitors: [Any] = []

    override init() {
        super.init()
        let handler: (NSEvent) -> Bool = { [weak self] e in
            guard let self, e.keyCode == 49, e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
            if let p = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil, p.isVisible { p.orderOut(nil); return true }
            guard let u = self.hovered else { return false }
            self.show(u); return true
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { handler($0) ? nil : $0 }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { _ = handler($0) }) { monitors.append(m) }
    }

    func show(_ url: URL, in list: [URL] = []) {
        urls = list.isEmpty ? [url] : list
        index = urls.firstIndex(of: url) ?? 0
        guard let p = QLPreviewPanel.shared() else { return }
        p.dataSource = self
        p.delegate = self
        p.level = .init(Int(CGShieldingWindowLevel()) + 1)
        p.reloadData()
        p.currentPreviewItemIndex = index
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { urls[index] as NSURL }
}
