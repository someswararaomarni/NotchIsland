import AppKit
import SwiftUI

@main
struct NotchIslandMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // no Dock icon
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: NotchPanel!
    let state = IslandState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NotchPanel(state: state)
        panel.orderFrontRegardless()
        VaultStore.shared.cleanupExpired()
        // Debug: NI_EXPANDED=music|screenshots|vault|controls opens the island on launch.
        if let t = ProcessInfo.processInfo.environment["NI_EXPANDED"] {
            state.tab = IslandTab.allCases.first { $0.rawValue.lowercased() == t } ?? .music
            if t != "grid" { state.focused = state.tab }
            state.setExpanded(true)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.panel.reposition()
        }
    }
}
