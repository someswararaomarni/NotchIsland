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
    func applicationWillTerminate(_ notification: Notification) {
        CGDisplayRestoreColorSyncSettings()   // undo software dimming
    }

    /// One island per connected display, each with its own open/closed state.
    private var islands: [(panel: NotchPanel, state: IslandState)] = []

    /// The island on the main display (debug options and screenshots use it).
    private var state: IslandState { islands.first?.state ?? IslandState() }

    private func displayID(_ s: NSScreen) -> CGDirectDisplayID {
        s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }

    private func rebuildIslands() {
        let screens = NSScreen.screens.sorted { a, b in   // built-in / main first
            (a == NSScreen.screens.first ? 0 : 1) < (b == NSScreen.screens.first ? 0 : 1)
        }
        // Keep islands whose screen is still connected; add new ones; remove the rest.
        var kept: [(NotchPanel, IslandState)] = []
        for s in screens {
            if let existing = islands.first(where: { displayID($0.panel.islandScreen) == displayID(s) }) {
                existing.panel.reposition(on: s)
                kept.append(existing)
            } else {
                let st = IslandState()
                let p = NotchPanel(state: st, screen: s)
                p.orderFrontRegardless()
                kept.append((p, st))
            }
        }
        for old in islands where !kept.contains(where: { $0.0 === old.panel }) { old.panel.orderOut(nil) }
        islands = kept.map { (panel: $0.0, state: $0.1) }
    }

    var islandCount: Int { islands.count }

    /// The island on the screen the pointer is on.
    private var activeIsland: (panel: NotchPanel, state: IslandState)? {
        let mouse = NSEvent.mouseLocation
        return islands.first { $0.panel.islandScreen.frame.contains(mouse) } ?? islands.first
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        rebuildIslands()
        SoftwareDim.reapply()
        TourWindow.showIfNeeded()
        AudioLevels.shared.begin()
        CodexAppWatcher.shared.start()   // Codex tasks running in the ChatGPT app   // live music bars (only while music plays and screen-audio access is already granted)   // first launch → feature tour; after an update → What's new
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { AIUsage.shared.refresh() }   // warm the usage cache so the AI page opens with numbers
        // ⌥⌘N: open the island on the pointer's screen and give it keyboard focus (← → 1–7 Esc).
        HotKey.shared.onPress = { [weak self] in
            guard let island = self?.activeIsland else { return }
            if island.state.expanded {
                island.state.setExpanded(false)
            } else {
                island.state.setExpanded(true)
                NSApp.activate(ignoringOtherApps: true)
                island.panel.makeKeyAndOrderFront(nil)
            }
        }
        HotKey.shared.register()
        VaultStore.shared.cleanupExpired()
        LocalServer.shared.start()
        SystemActivities.start()
        CodexWatcher.shared.start()
        AntigravityWatcher.shared.start()
        _ = AntigravityLimits.shared
        _ = Updater.shared   // daily background update checks
        _ = CalendarStore.shared
        _ = ClipboardHistory.shared
        _ = ShortcutsStore.shared   // load the Shortcuts list early so the Hub tile and page are ready
        // Debug: NI_EDIT=/path/to.png opens the screenshot editor on launch.
        if let path = ProcessInfo.processInfo.environment["NI_EDIT"] { EditorWindow.show(URL(fileURLWithPath: path)) }
        // Upgrade an older NotchIsland hook (installed earlier via Set Up) to the version that reports the app.
        if let text = try? String(contentsOf: ClaudeHookInstaller.settingsURL),
           text.contains("/hook/claude"), !text.contains("/hook/claude-permission") {
            try? ClaudeHookInstaller.install()
        }
        // When an agent needs you, pop the island open on its card for a few seconds.
        var closeWork: DispatchWorkItem?
        ActivityCenter.shared.onNeedsAttention = { [weak self] activity in
            guard let self, let island = self.activeIsland, !island.state.fullscreen else { return }   // no pop-ups over full-screen video
            Feedback.play(.needsYou)
            island.state.focusedActivity = activity.id
            island.state.setExpanded(true)
            island.state.route = .now
            closeWork?.cancel()
            let work = DispatchWorkItem {
                let anyNeedsInput = ActivityCenter.shared.activities.contains { $0.needsInput && !$0.finished }
                if !anyNeedsInput, !(island.panel.frame.contains(NSEvent.mouseLocation)) {
                    island.state.setExpanded(false)
                }
            }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
        }
        // Debug: NI_EXPANDED=music|screenshots|vault|controls opens the island on launch.
        if let t = ProcessInfo.processInfo.environment["NI_EXPANDED"] {
            state.tab = IslandTab.allCases.first { $0.rawValue.lowercased() == t } ?? .music
            state.lastPage = [IslandTab.music: Page.music, .screenshots: .screenshots, .vault: .vault, .controls: .controls, .notifications: .notifications, .calendar: .calendar, .clipboard: .clipboard][state.tab]
            state.setExpanded(true)
            // Debug: NI_ROUTE=hub | now | <page name> (e.g. Controls)
            if let r = ProcessInfo.processInfo.environment["NI_ROUTE"] {
                if r == "hub" { state.route = .hub }
                else if let p = Page.tools.first(where: { $0.name.lowercased().hasPrefix(r.lowercased()) }) { state.route = .detail(p) }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.rebuildIslands()
            DisplayController.shared.refresh()
            SoftwareDim.reapply()
        }
    }
}
