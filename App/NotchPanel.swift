import AppKit
import SwiftUI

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
    var lastPage: Page?
    var onExpandChange: ((Bool) -> Void)?

    /// Page navigation requests from mouse wheel / keyboard: +1, -1, or a direct index (jump).
    enum Nav: Equatable { case step(Int), jump(Int) }
    @Published var nav: (Nav, UUID)? = nil
    func navigate(_ n: Nav) { nav = (n, UUID()) }

    func setExpanded(_ value: Bool) {
        guard value != expanded else { return }
        onExpandChange?(value)
        if value { Haptics.bump(); route = .now }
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
        contentView = NSHostingView(rootView: root)
        state.onExpandChange = { [weak self] expanded in self?.resize(expanded: expanded) }
        reposition()
    }

    override var canBecomeKey: Bool { true } // allow text fields / clicks

    private var lastWheel = Date.distantPast

    /// Opened with the keyboard and you clicked elsewhere → close (like Spotlight).
    override func resignKey() {
        super.resignKey()
        if state.expanded, !frame.contains(NSEvent.mouseLocation) { state.setExpanded(false) }
    }

    /// Mouse wheel (not trackpad) over the top row flips cards; elsewhere it scrolls normally.
    private var stackAcc: CGFloat = 0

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
    override func scrollWheel(with e: NSEvent) {
        let topRow = (contentView?.bounds.height ?? 0) - 40
        let p = e.locationInWindow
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

    /// ← / → switch cards, 1–9 jump, Esc closes. Text fields keep their own keys.
    override func keyDown(with e: NSEvent) {
        if firstResponder is NSTextView { super.keyDown(with: e); return }
        switch e.keyCode {
        case 123: state.navigate(.step(-1))          // ←
        case 124: state.navigate(.step(1))           // →
        case 126: state.navigate(.step(-2))          // ↑ previous in the Now stack
        case 125: state.navigate(.step(2))           // ↓ next in the Now stack
        case 53:                                     // Esc: back from a tool, else close
            if case .detail = state.route { withAnimation(Motion.morph) { state.route = .hub } }
            else { state.setExpanded(false) }
        default:
            if let c = e.charactersIgnoringModifiers, let n = Int(c), (1...9).contains(n) {
                state.navigate(.jump(n - 1))
            } else { super.keyDown(with: e) }
        }
    }

    func reposition(on newScreen: NSScreen? = nil) {
        if let newScreen { islandScreen = newScreen }
        geometry = NotchGeometry(screen: islandScreen)
        resize(expanded: state.expanded)
    }

    private func resize(expanded: Bool) {
        // Keep the window at expanded size while open; shrink after the collapse animation.
        let size = expanded ? CGSize(width: NotchGeometry.expandedSize.width, height: NotchGeometry.expandedSize.height + IslandView.liveStripHeight)
                            : CGSize(width: geometry.collapsedSize.width + 90, height: geometry.collapsedSize.height)
        let sf = geometry.screen.frame
        let frame = NSRect(x: sf.midX - size.width / 2, y: sf.maxY - size.height,
                           width: size.width, height: size.height)
        if expanded {
            setFrame(frame, display: true)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                guard let self, !self.state.expanded else { return }
                self.setFrame(frame, display: true)
            }
        }
    }
}
