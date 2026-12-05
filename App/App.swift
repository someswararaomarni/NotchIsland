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
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.panel.reposition()
        }
    }
}
