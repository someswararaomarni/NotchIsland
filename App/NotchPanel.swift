import AppKit
import SwiftUI
import Quartz

enum IslandTab: String, CaseIterable, Identifiable {
    case music = "Music", screenshots = "Screenshots", vault = "Vault", controls = "Controls", notifications = "Notifications", calendar = "Calendar", clipboard = "Clipboard"
    var id: String { rawValue }
}

final class IslandState: ObservableObject {
    @Published var expanded = false
    @Published var tab: IslandTab = .music
    @Published var focused: IslandTab? = nil   // nil = 4-part grid
    @Published var focusedActivity: String? = nil
    @Published var route: Route = .now
    /// Something is full screen on this display (a video, a game…): the closed island hides itself.
    @Published var fullscreen = false
    /// Files are being dragged over the closed island (Vault drop zone is showing).
    @Published var dropping = false
    var lastPage: Page?
    private var lastRoute: Route = .now
    private var closedAt = Date.distantPast
    var onExpandChange: ((Bool) -> Void)?
    var isTyping: (() -> Bool)?

    /// Page navigation requests from mouse wheel / keyboard: +1, -1, or a direct index (jump).
    enum Nav: Equatable { case step(Int), jump(Int) }
    @Published var nav: (Nav, UUID)? = nil
    func navigate(_ n: Nav) { nav = (n, UUID()) }

    func setExpanded(_ value: Bool) {
        guard value != expanded else { return }
        onExpandChange?(value)
        if value {
            Haptics.bump()
            // Reopen where you left off, unless it's been a while.
            route = Date().timeIntervalSince(closedAt) < 600 ? lastRoute : .now
        } else { lastRoute = route; closedAt = Date() }
        withAnimation(Motion.morph) { expanded = value }
    }
}

/// Geometry of the hardware notch (or a fake one on Macs without a notch).
struct NotchGeometry {
    let screen: NSScreen
    var notchWidth: CGFloat {
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return screen.frame.width - l.width - r.width
        }
        return 190
    }
    /// Real notch height, or the menu bar height on screens without a notch.
    var notchHeight: CGFloat {
        if screen.safeAreaInsets.top > 0 { return screen.safeAreaInsets.top }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return max(min(menuBar, 32), 24)
    }
    var hasNotch: Bool { screen.safeAreaInsets.top > 0 }
    static let expandedSize = LivingLayout.max
    var collapsedSize: CGSize { CGSize(width: notchWidth + 120, height: notchHeight) }
}

final class NotchPanel: NSPanel {
    let state: IslandState
    private var geometry: NotchGeometry

    private(set) var islandScreen: NSScreen

    init(state: IslandState, screen: NSScreen) {
        self.state = state
        self.islandScreen = screen
        self.geometry = NotchGeometry(screen: islandScreen)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar + 1
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false

        let root = IslandView(geometry: geometry).environmentObject(state)
        let host = DropHostingView(rootView: AnyView(root))
        host.panel = self
        host.registerForDraggedTypes([.fileURL])
        contentView = host
        state.onExpandChange = { [weak self] expanded in self?.resize(expanded: expanded) }
        state.isTyping = { [weak self] in
            guard let self else { return false }
            return self.isKeyWindow && self.firstResponder is NSTextView
        }
        reposition()
        // A WhatsApp reply is about to type into WhatsApp: close and stop being the key window first.
        NotificationCenter.default.addObserver(forName: .niReleaseKeyboard, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.makeFirstResponder(nil)
            self.state.setExpanded(false)
            self.resignKey()
        }
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkFullscreen() }
        // Backup for a missed hover exit (fast moves, resizing): close once the pointer has really left.
        if ProcessInfo.processInfo.environment["NI_PIN"] == nil {
            leaveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.checkLeft() }
        }
        if ProcessInfo.processInfo.environment["NI_DROP"] != nil {   // debug: show the Vault drop zone
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { _ = self.dragEntered() }
            if let files = ProcessInfo.processInfo.environment["NI_DROP_FILES"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    self.dropped(files.split(separator: ":").map { URL(fileURLWithPath: String($0)) })
                    if ProcessInfo.processInfo.environment["NI_PIN"] != nil {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.state.setExpanded(true) }
                    }
                }
            }
        }
    }

    override var canBecomeKey: Bool { true } // allow text fields / clicks

    private var leaveTimer: Timer?
    private var outsideTicks = 0
    private func checkLeft() {
        guard state.expanded, !state.dropping else { outsideTicks = 0; return }
        let inside = frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        let busy = state.isTyping?() == true || NSEvent.pressedMouseButtons != 0 || attachedSheet != nil
            || (QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible)
            || NSApp.windows.contains { $0.isVisible && $0.level == .popUpMenu }
        outsideTicks = inside || busy ? 0 : outsideTicks + 1
        if outsideTicks >= 3 { outsideTicks = 0; state.setExpanded(false) }
    }

    private var lastWheel = Date.distantPast

    /// Opened with the keyboard and you clicked elsewhere → close (like Spotlight).
    override func resignKey() {
        super.resignKey()
        if state.expanded, !frame.contains(NSEvent.mouseLocation) { state.setExpanded(false) }
    }

    /// Mouse wheel (not trackpad) over the top row flips cards; elsewhere it scrolls normally.
    private var stackAcc: CGFloat = 0
    private var fullscreenTimer: Timer?

    /// Is another app's window covering this whole screen (full-screen video, presentation, game)?
    private func checkFullscreen() {
        let screen = islandScreen
        guard let mainH = NSScreen.screens.first?.frame.height else { return }
        let f = screen.frame
        let cg = CGRect(x: f.minX, y: mainH - f.maxY, width: f.width, height: f.height)
        let me = ProcessInfo.processInfo.processIdentifier
        var full = false
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
                let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
                if abs(r.minX - cg.minX) < 2, abs(r.minY - cg.minY) < 2, abs(r.width - cg.width) < 2, abs(r.height - cg.height) < 2 {
                    full = true; break
                }
            }
        }
        if full != state.fullscreen { withAnimation(.easeInOut(duration: 0.25)) { state.fullscreen = full } }
    }

    /// Every event reaches the window here first, before SwiftUI can swallow it.
    override func sendEvent(_ e: NSEvent) {
        if e.type == .scrollWheel, handleStackScroll(e) { return }
        super.sendEvent(e)
    }

    private func handleStackScroll(_ e: NSEvent) -> Bool {
        let topRow = (contentView?.bounds.height ?? 0) - 40
        let p = e.locationInWindow
        guard e.momentumPhase.isEmpty else {
            return state.expanded && state.route == .now && NowStack.items.count > 1   // swallow trackpad momentum
        }
        // Now with several live activities: scrolling anywhere below the top bar (trackpad or mouse wheel) flips the stack.
        return false
    }
    private var gestureAcc: CGFloat = 0
    private var gestureStartedHere = false
    private var swipeAcc: CGFloat = 0
    private var gesturesOn: Bool { UserDefaults.standard.object(forKey: "notchGestures") as? Bool ?? true }

    override func scrollWheel(with e: NSEvent) {
        let topRow = (contentView?.bounds.height ?? 0) - 40
        let p = e.locationInWindow
        if gesturesOn, handleGestures(e, topRow: topRow, at: p) { return }
        if state.expanded, state.route == .now, p.y <= topRow, NowStack.items.count > 1 {
            let raw = abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX) ? e.scrollingDeltaY : e.scrollingDeltaX
            if e.phase == .began || e.phase == .mayBegin { stackAcc = 0 }
            stackAcc += e.hasPreciseScrollingDeltas ? raw : raw * 12
            if abs(stackAcc) > 14, Date().timeIntervalSince(lastWheel) > 0.3 {
                lastWheel = Date()
                NowStack.cycle(stackAcc < 0 ? 1 : -1, state: state)
                stackAcc = 0
            }
            return
        }
        if state.expanded, !e.hasPreciseScrollingDeltas, p.y > topRow,
           abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX), Date().timeIntervalSince(lastWheel) > 0.25 {
            lastWheel = Date()
            state.navigate(.step(e.scrollingDeltaY < 0 ? 1 : -1))
            return
        }
        super.scrollWheel(with: e)
    }

    /// Pull down on the closed notch to open, push up on the top bar to close, swipe sideways on the player to skip.
    private func handleGestures(_ e: NSEvent, topRow: CGFloat, at p: NSPoint) -> Bool {
        if e.phase == .began || e.phase == .mayBegin { gestureAcc = 0; swipeAcc = 0 }
        let fingersDown = e.isDirectionInvertedFromDevice ? e.scrollingDeltaY : -e.scrollingDeltaY   // + = fingers moving down
        let scale: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 10
        if !state.expanded {
            // Only a deliberate two-finger pull that starts on the island opens it: ignore momentum from
            // scrolling a page underneath and passes that drift in from the menu bar.
            guard e.momentumPhase.isEmpty else { return true }
            if e.phase == .began || e.phase == .mayBegin { gestureStartedHere = true }
            if e.phase == .ended || e.phase == .cancelled { gestureStartedHere = false; gestureAcc = 0; return true }
            guard gestureStartedHere || !e.hasPreciseScrollingDeltas else { return true }
            gestureAcc += fingersDown * scale
            if gestureAcc > 40 { gestureAcc = 0; gestureStartedHere = false; state.setExpanded(true) }
            return true
        }
        // Swipe sideways over the music player → next / previous track.
        // In Now with several cards, sideways swipes flip cards instead (track swipe stays on the Music page).
        let stacked = state.route == .now && NowStack.items.count > 1
        let musicShown = state.route == .detail(.music) ||
            (!stacked && state.route == .now && state.nowContent(live: ActivityCenter.shared, music: MusicController.shared) == .music)
        if musicShown, e.hasPreciseScrollingDeltas, abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) {
            swipeAcc += e.scrollingDeltaX
            if abs(swipeAcc) > 45, Date().timeIntervalSince(lastWheel) > 0.5 {
                lastWheel = Date()
                TrackSwipe.shared.skip(swipeAcc < 0 ? 1 : -1)   // fingers left → next
                swipeAcc = 0
            }
            return true
        }
        // Push up on the top bar to close.
        if p.y > topRow, e.hasPreciseScrollingDeltas {
            gestureAcc += fingersDown
            if gestureAcc < -28 { gestureAcc = 0; state.setExpanded(false); return true }
        }
        return false
    }

    /// ← / → switch cards, 1–9 jump, Esc closes. Text fields keep their own keys.
    override func keyDown(with e: NSEvent) {
        if firstResponder is NSTextView { super.keyDown(with: e); return }
        switch e.keyCode {
        case 123: state.navigate(.step(-1))          // ←
        case 124: state.navigate(.step(1))           // →
        case 126: state.navigate(.step(-2))          // ↑ previous in the Now stack
        case 125: state.navigate(.step(2))           // ↓ next in the Now stack
        case 49 where ClipboardUI.shared.isOpen:     // Space: preview the first / close preview
            let ui = ClipboardUI.shared
            withAnimation(Motion.content) { ui.previewID = ui.previewID == nil ? ClipboardHistory.shared.items.first?.id : nil }
        case 12 where e.modifierFlags.contains(.command):   // ⌘Q quits while the island has focus
            NSApp.terminate(nil)
        case 53 where ClipboardUI.shared.previewID != nil:
            withAnimation(Motion.content) { ClipboardUI.shared.previewID = nil }
        case 53:                                     // Esc: back from a tool, else close
            if case .detail = state.route { withAnimation(Motion.morph) { state.route = .hub } }
            else { state.setExpanded(false) }
        default:
            if let c = e.charactersIgnoringModifiers, let n = Int(c), (1...9).contains(n) {
                if ClipboardUI.shared.isOpen { ClipboardTab.copyIndex(n - 1) } else { state.navigate(.jump(n - 1)) }
            } else { super.keyDown(with: e) }
        }
    }

    func reposition(on newScreen: NSScreen? = nil) {
        if let newScreen { islandScreen = newScreen }
        geometry = NotchGeometry(screen: islandScreen)
        resize(expanded: state.expanded)
    }

    // MARK: Drop files on the closed notch → Vault

    func dragEntered() -> Bool {
        guard VaultStore.shared.exists, state.route != .detail(.vault) || !state.expanded else { return false }
        if state.expanded { state.setExpanded(false) }
        resize(expanded: true)
        Haptics.tick()
        withAnimation(Motion.morph) { state.dropping = true }
        return true
    }
    func dragExited() {
        guard state.dropping else { return }
        withAnimation(Motion.morph) { state.dropping = false }
        resize(expanded: false)
    }
    func dropped(_ urls: [URL]) {
        withAnimation(Motion.morph) { state.dropping = false }
        resize(expanded: false)
        Feedback.play(.tap)
        VaultStore.shared.addLive(urls)
    }

    private func resize(expanded: Bool) {
        // Keep the window at expanded size while open; shrink after the collapse animation.
        let size = expanded ? CGSize(width: NotchGeometry.expandedSize.width, height: NotchGeometry.expandedSize.height + IslandView.liveStripHeight)
                            : CGSize(width: geometry.collapsedSize.width + 200, height: geometry.collapsedSize.height)
        let sf = geometry.screen.frame
        let frame = NSRect(x: sf.midX - size.width / 2, y: sf.maxY - size.height,
                           width: size.width, height: size.height)
        if expanded {
            setFrame(frame, display: true)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                guard let self, !self.state.expanded, !self.state.dropping else { return }
                self.setFrame(frame, display: true)
            }
        }
    }
}

/// Hosting view that also accepts files dragged onto the closed island (for the Vault).
/// While the island is open, SwiftUI's own drop targets (e.g. the Vault page) handle drops.
final class DropHostingView: NSHostingView<AnyView> {
    weak var panel: NotchPanel?
    /// The island is never the active app, so take the very first click/drag (timeline scrubbing, sliders).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var ours = false

    /// Closed island: clicks/hovers beside the visible pill go to the menu-bar icons under it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let panel, !panel.state.expanded, !panel.state.dropping, IslandView.pillWidth > 0 {
            let half = IslandView.pillWidth / 2
            if abs(point.x - bounds.midX) > half { return nil }
        }
        return super.hitTest(point)
    }

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let panel, !urls(sender).isEmpty, panel.dragEntered() { ours = true; return .copy }
        if panel?.state.dropping == true { ours = true; return .copy }
        ours = false
        return super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        ours ? .copy : super.draggingUpdated(sender)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        if ours { ours = false; panel?.dragExited() } else { super.draggingExited(sender) }
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        ours ? true : super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard ours else { return super.performDragOperation(sender) }
        ours = false
        let list = urls(sender)
        DispatchQueue.main.async { self.panel?.dropped(list) }
        return !list.isEmpty
    }
}
