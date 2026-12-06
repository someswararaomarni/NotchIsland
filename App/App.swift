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
        LocalServer.shared.start()
        SystemActivities.start()
        _ = CalendarStore.shared
        _ = ClipboardHistory.shared
        // Debug: NI_EDIT=/path/to.png opens the screenshot editor on launch.
        if let path = ProcessInfo.processInfo.environment["NI_EDIT"] { EditorWindow.show(URL(fileURLWithPath: path)) }
        // Upgrade an older NotchIsland hook (installed earlier via Set Up) to the version that reports the app.
        if let text = try? String(contentsOf: ClaudeHookInstaller.settingsURL),
           text.contains("/hook/claude"), !text.contains("/hook/claude-permission") {
            try? ClaudeHookInstaller.install()
        }
        // When an agent needs you, pop the island open on its card for a few seconds.
        ActivityCenter.shared.onNeedsAttention = { [weak self] activity in
            guard let self else { return }
            Haptics.alert()
            self.state.focusedActivity = activity.id
            self.state.setExpanded(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                if !(self.panel.frame.contains(NSEvent.mouseLocation)) { self.state.setExpanded(false) }
            }
        }
        // Debug: NI_EXPANDED=music|screenshots|vault|controls opens the island on launch.
        if let t = ProcessInfo.processInfo.environment["NI_EXPANDED"] {
            state.tab = IslandTab.allCases.first { $0.rawValue.lowercased() == t } ?? .music
            state.lastPage = [IslandTab.music: Page.music, .screenshots: .screenshots, .vault: .vault, .controls: .controls, .notifications: .notifications, .calendar: .calendar, .clipboard: .clipboard][state.tab]
            state.setExpanded(true)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.panel.reposition()
        }
    }
}
