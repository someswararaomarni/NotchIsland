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
    var lastPage: Page?
    var onExpandChange: ((Bool) -> Void)?

    func setExpanded(_ value: Bool) {
        guard value != expanded else { return }
        onExpandChange?(value)
        if value { Haptics.bump() }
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
    static let expandedSize = CGSize(width: 640, height: 236)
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
