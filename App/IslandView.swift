import SwiftUI
import UniformTypeIdentifiers

// MARK: - Design tokens (match the approved canvas)

enum Theme {
    static let card = Color.white.opacity(0.08)
    static let cardHi = Color.white.opacity(0.16)
    static let secondary = Color.white.opacity(0.55)
    static var accent: Color { Tint.shared.color }                    // adaptive tint
    static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.04)
}

struct PillButtonStyle: ButtonStyle {
    var fill: Color = Theme.card
    var fg: Color? = nil
    var height: CGFloat = 28
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height < 26 ? 11 : 12, weight: .semibold))
            .padding(.horizontal, height < 26 ? 9 : 12).frame(height: height)
            .background(fill.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
            .foregroundStyle(fg ?? (fill.isLight ? Color.black : Color.white))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct IconCircleStyle: ButtonStyle {
    var size: CGFloat = 40
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: primary ? 18 : 15, weight: .bold))
            .frame(width: size, height: size)
            .background(primary ? Color.white : Theme.card, in: Circle())
            .foregroundStyle(primary ? .black : .white)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(Circle())
    }
}

/// Clear, bright secondary button (not greyed out): lighter fill, white content, fine outline.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.24 : 0.14)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Springy press feedback for plain buttons.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Real macOS behind-window blur (frosted glass).
struct FrostedBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

enum Motion {
    /// Island morph: soft, slightly bouncy (iPhone Dynamic Island feel).
    static let morph = Animation.spring(response: 0.5, dampingFraction: 0.78, blendDuration: 0.1)
    /// Content inside the island.
    static let content = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static func stagger(_ i: Int) -> Animation { content.delay(0.06 + Double(i) * 0.05) }
}

// MARK: - Glass

extension View {
    /// A full-page card inside the open island: rounded, softly outlined, concentric with the island corners.
    func pageCard() -> some View {
        self.padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.045))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.06)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1))
            )
    }

    /// Frosted card: translucent fill + hairline border (Apple-native style).
    func glass(_ radius: CGFloat = 16, fill: Double = 0.05) -> some View {
        modifier(TintedCard(radius: radius, fill: fill))
    }
}

/// Solid card on the dark base with a faint tint wash and tinted hairline.
struct TintedCard: ViewModifier {
    var radius: CGFloat
    var fill: Double
    @ObservedObject private var tint = Tint.shared
    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(fill))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
        )
    }
}

struct ProgressRing<Inner: View>: View {
    var progress: Double?          // nil = spinning
    var color: Color
    var size: CGFloat
    var line: CGFloat
    @ViewBuilder var inner: Inner
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: line)
            Circle()
                .trim(from: 0, to: progress ?? 0.28)
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(progress == nil && spin ? 270 : -90))
                .animation(progress == nil ? .linear(duration: 1).repeatForever(autoreverses: false) : .spring(), value: spin)
                .animation(.spring(response: 0.5), value: progress)
            inner
        }
        .frame(width: size, height: size)
        .onAppear { spin = true }
    }
}

// MARK: - Root

struct IslandView: View {
    let geometry: NotchGeometry
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var music = MusicController.shared
    @ObservedObject var tint = Tint.shared
    @State private var collapseWork: DispatchWorkItem?
    @State private var breathe = false

    /// Something worth colouring the pill for: media playing or a running task.
    private var isActive: Bool { music.playing || (live.top.map { !$0.finished } ?? false) }

    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    static let liveStripHeight: CGFloat = 38

    private var size: CGSize {
        if state.expanded {
            return NotchGeometry.expandedSize
        }
        // The pill widens when an agent needs you.
        let extra: CGFloat = live.top?.needsInput == true ? 90 : 0
        return CGSize(width: geometry.collapsedSize.width + extra, height: geometry.notchHeight)
    }

    /// Colour of the soft glow: whatever is most important right now.
    private var glow: Color {
        if let t = live.top, !t.finished { return t.color }
        return music.playing ? Color(red: 0.86, green: 0.35, blue: 0.31) : .clear
    }

    private var island: some View {
        ZStack(alignment: .top) {
            if state.expanded {
                ExpandedView(notchWidth: geometry.notchWidth, notchHeight: geometry.notchHeight)
                    .padding(.top, 0)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .top)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else {
                CompactView(notchWidth: geometry.notchWidth)
                    .frame(height: geometry.notchHeight)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.2).delay(0.15)),
                                            removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background {
            ZStack {
                Color.black
                // Solid dark base, black under the hardware notch.
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: geometry.notchHeight / max(size.height, 1)),
                    .init(color: Color(red: 0.055, green: 0.055, blue: 0.07), location: min(1, (geometry.notchHeight + 50) / max(size.height, 1))),
                    .init(color: Color(red: 0.07, green: 0.07, blue: 0.085), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .opacity(state.expanded ? 1 : 0)
                // Adaptive tint glow.
                RadialGradient(colors: [tint.color.opacity(0.16), .clear], center: UnitPoint(x: 0.5, y: 0.0),
                               startRadius: 0, endRadius: 340)
                    .opacity(state.expanded ? 1 : 0)
            }
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 26 : 12,
                                          bottomTrailingRadius: state.expanded ? 26 : 12,
                                          style: .continuous))
        .overlay(alignment: .bottom) {
            // Collapsed + active: a thin glowing light line along the bottom edge, centred.
            if !state.expanded && isActive {
                Capsule()
                    .fill(LinearGradient(colors: [.clear, tint.color, .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: size.width * 0.7, height: live.top?.needsInput == true ? 2.5 : 1.5)
                    .shadow(color: tint.color.opacity(0.9), radius: 4)
                    .opacity(breathe ? 1 : 0.55)
                    .padding(.bottom, 0.5)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .shadow(color: state.expanded ? .black.opacity(0.5)
                                      : tint.color.opacity(isActive ? (breathe ? 0.45 : 0.22) : 0),
                radius: state.expanded ? 18 : (breathe ? 12 : 8), y: state.expanded ? 8 : 5)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { breathe = true }
        }
        .foregroundStyle(.white)
        .animation(Motion.morph, value: size)
        .onHover { inside in
            collapseWork?.cancel()
            if inside {
                state.setExpanded(true)
            } else {
                // Debug: NI_PIN=1 keeps the island open (for screenshots).
                guard ProcessInfo.processInfo.environment["NI_PIN"] == nil else { return }
                let work = DispatchWorkItem { state.setExpanded(false) }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        }
    }
}

// MARK: - Compact pill

struct CompactView: View {
    let notchWidth: CGFloat
    @ObservedObject var music = MusicController.shared
    @ObservedObject var awake = KeepAwake.shared
    @ObservedObject var vault = VaultStore.shared
    @ObservedObject var live = ActivityCenter.shared

    var body: some View {
        let acts = live.sorted
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if let a = acts.first {
                    ActivityGlyph(activity: a, size: 20)
                    Text(a.needsInput ? (a.kind == .agent ? "Needs you" : (a.id.hasPrefix(AudioOutputs.suggestPrefix) ? "Switch sound?" : String(a.title.prefix(16))))
                                      : shortStatus(a))
                        .foregroundStyle(a.needsInput && a.kind == .agent ? Theme.orange : a.color)
                        .lineLimit(1)
                } else if music.playing {
                    Artwork(url: music.artworkURL, size: 22, radius: 6, site: music.site)
                } else if awake.isOn {
                    Image(systemName: "cup.and.saucer.fill").foregroundStyle(Theme.orange)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Spacer().frame(width: notchWidth)
            HStack(spacing: 6) {
                if acts.first?.needsInput == true {
                    Circle().fill(Theme.red).frame(width: 7, height: 7).shadow(color: Theme.red, radius: 4)
                } else if acts.count > 1 {
                    ActivityGlyph(activity: acts[1], size: 20)
                    if acts.count > 2 { Text("+\(acts.count - 2)").foregroundStyle(Theme.secondary) }
                } else if music.playing {
                    Equalizer()
                } else if vault.exists {
                    Image(systemName: "tray.full.fill").foregroundStyle(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .padding(.horizontal, 6)
        .font(.system(size: 11, weight: .semibold))
    }

    private func shortStatus(_ a: LiveActivity) -> String {
        if a.finished { return "Done" }
        if a.id == ScreenRecorder.activityID { return String(a.subtitle.prefix(while: { $0 != " " })) }
        if let p = a.progress { return "\(Int(p * 100))%" }
        let done = a.steps.filter { $0.state == .done }.count
        return a.steps.isEmpty ? "Working" : "\(done)/\(a.steps.count)"
    }
}

/// Small ring with the icon of the app the activity runs in (or its symbol when there's no app).
struct ActivityGlyph: View {
    let activity: LiveActivity
    var size: CGFloat
    var body: some View {
        // Spin only for running work (agents, recording); simple prompts get a still ring.
        let spins = activity.kind == .agent || activity.id == ScreenRecorder.activityID
        ProgressRing(progress: activity.finished ? 1 : (activity.progress ?? (spins ? nil : 0)), color: activity.color,
                     size: size, line: max(2, size / 9)) {
            if !activity.finished, let icon = AppIcons.icon(for: activity.appBundleID) {
                Image(nsImage: icon).resizable().interpolation(.high)
                    .frame(width: size * 0.72, height: size * 0.72)
            } else {
                Image(systemName: activity.finished ? "checkmark" : activity.icon)
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(activity.color)
            }
        }
    }
}

/// Cached app icons by bundle id.
enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    static func icon(for bundle: String?) -> NSImage? {
        guard let bundle else { return nil }
        if let hit = cache[bundle] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundle] = img
        return img
    }
}

struct Equalizer: View {
    @State private var phase = false
    @ObservedObject private var tint = Tint.shared
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4) { i in
                Capsule().fill(tint.color)
                    .frame(width: 3, height: phase ? [10, 14, 7, 12][i] : [5, 8, 12, 6][i])
            }
        }
        .frame(height: 14)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { phase = true }
        }
    }
}

// MARK: - Expanded: chip row + horizontally paged cards

enum Page: Hashable {
    case activity(String), music, notifications, calendar, screenshots, vault, clipboard, controls
    static let tools: [Page] = [.music, .notifications, .calendar, .screenshots, .vault, .clipboard, .controls]
    var icon: String {
        switch self {
        case .music: return "music.note"
        case .screenshots: return "camera.viewfinder"
        case .vault: return "tray.full"
        case .controls: return "slider.horizontal.3"
        case .notifications: return "bell"
        case .calendar: return "calendar"
        case .clipboard: return "doc.on.clipboard"
        case .activity: return "sparkle"
        }
    }
    var name: String {
        switch self {
        case .music: return "Music"
        case .screenshots: return "Screenshots"
        case .vault: return "Vault"
        case .controls: return "Controls"
        case .notifications: return "Notifications"
        case .calendar: return "Calendar"
        case .clipboard: return "Clipboard & Note"
        case .activity(let id): return id
        }
    }
}

struct ExpandedView: View {
    var notchWidth: CGFloat = 200
    var notchHeight: CGFloat = 32
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var music = MusicController.shared
    @State private var page: Page?
    @State private var appeared = false

    private var pages: [Page] { live.sorted.map { .activity($0.id) } + Page.tools }

    /// Most important card: agent needing you → running activity → playing music → last viewed.
    private var bestPage: Page {
        if let id = state.focusedActivity, live.activities.contains(where: { $0.id == id }) { return .activity(id) }
        if let top = live.top, !top.finished { return .activity(top.id) }
        if music.playing { return .music }
        return state.lastPage ?? .music
    }

    var body: some View {
        VStack(spacing: 8) {
            ChipRow(pages: pages, selection: $page, notchWidth: notchWidth)
                .frame(height: notchHeight)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : -6)
                .animation(Motion.stagger(0), value: appeared)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(pages, id: \.self) { p in
                        card(p)
                            .padding(.horizontal, 1)
                            .containerRelativeFrame(.horizontal)
                            .scrollTransition(.interactive, axis: .horizontal) { view, phase in
                                view.scaleEffect(1 - abs(phase.value) * 0.1)
                                    .opacity(1 - abs(phase.value) * 0.6)
                                    .blur(radius: abs(phase.value) * 4)
                                    .rotation3DEffect(.degrees(phase.value * -8), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                            }
                            .id(p)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .overlay { PageArrows(pages: pages, page: $page) }
            .overlay(alignment: .bottom) {
                PageDots(pages: pages, current: page).offset(y: 7)
                    .opacity(appeared ? 1 : 0)
                    .animation(Motion.stagger(2), value: appeared)
            }
            .opacity(appeared ? 1 : 0)
            .blur(radius: appeared ? 0 : 10)
            .scaleEffect(appeared ? 1 : 0.94, anchor: .top)
            .offset(y: appeared ? 0 : -10)
            .animation(Motion.stagger(1), value: appeared)
        }
        .onAppear {
            page = bestPage
            appeared = true
        }
        .onChange(of: page) { old, new in
            if old != nil, new != nil, old != new { Haptics.tick() }
            if let new, case .activity = new {} else if let new { state.lastPage = new }
        }
        .onChange(of: state.nav?.1) { _, _ in
            guard let n = state.nav?.0 else { return }
            let list = pages
            let idx = page.flatMap { list.firstIndex(of: $0) } ?? 0
            let target: Int
            switch n {
            case .step(let d): target = min(max(idx + d, 0), list.count - 1)
            case .jump(let i): target = min(max(i + list.count - Page.tools.count, 0), list.count - 1)  // 1 = Music…
            }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { page = list[target] }
        }
        .onChange(of: state.focusedActivity) { _, id in
            if let id { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { page = .activity(id) } }
        }
    }

    @ViewBuilder private func card(_ p: Page) -> some View {
        Group {
            switch p {
            case .activity(let id):
                if let a = live.activities.first(where: { $0.id == id }) {
                    ActivityCard(activity: a) {}.pageCard()
                } else { Color.clear }
            case .music: MusicTab().pageCard()
            case .screenshots: ScreenshotsTab().pageCard()
            case .vault: VaultTab().pageCard()
            case .controls: ControlsTab().pageCard()
            case .notifications: NotificationsTab().pageCard()
            case .calendar: CalendarTab().pageCard()
            case .clipboard: ClipboardTab().pageCard()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// ‹ › buttons at the card edges while the pointer is over the island (for mouse users).
struct PageArrows: View {
    let pages: [Page]
    @Binding var page: Page?
    @State private var hovering = false

    private var index: Int { page.flatMap { pages.firstIndex(of: $0) } ?? 0 }

    var body: some View {
        HStack {
            arrow("chevron.left", enabled: index > 0) { go(-1) }
            Spacer()
            arrow("chevron.right", enabled: index < pages.count - 1) { go(1) }
        }
        .padding(.horizontal, 2)
        .opacity(hovering ? 1 : 0)
        .animation(.easeInOut(duration: 0.18), value: hovering)
        .onHover { hovering = $0 }
    }

    private func go(_ d: Int) {
        let t = min(max(index + d, 0), pages.count - 1)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { page = pages[t] }
    }

    private func arrow(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 44)
                .background(Capsule().fill(Color.black.opacity(0.55)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
                .foregroundStyle(.white)
        }
        .buttonStyle(PressableStyle())
        .opacity(enabled ? 1 : 0)
        .allowsHitTesting(enabled)
        .accessibilityLabel(icon == "chevron.left" ? "Previous card" : "Next card")
    }
}

struct PageDots: View {
    let pages: [Page]
    let current: Page?
    var body: some View {
        HStack(spacing: 4) {
            ForEach(pages, id: \.self) { p in
                Capsule()
                    .fill(Color.white.opacity(p == current ? 0.9 : 0.25))
                    .frame(width: p == current ? 14 : 5, height: 5)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: current)
        .allowsHitTesting(false)
    }
}

/// Activities first (with progress rings), then the tool icons. Doubles as the page indicator.
struct ChipRow: View {
    let pages: [Page]
    @Binding var selection: Page?
    var notchWidth: CGFloat
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject private var notes = NotificationStore.shared
    @ObservedObject private var tint = Tint.shared
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            // Left of the notch: running activities, or the current card's name.
            Group {
                if live.activities.isEmpty {
                    Text(selection.map { title($0) } ?? "")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: selection)
                        .padding(.leading, 6)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(live.sorted) { a in
                                chip(.activity(a.id)) {
                                    HStack(spacing: 6) {
                                        ActivityGlyph(activity: a, size: 20)
                                        Text(a.needsInput && a.kind == .agent ? "Needs you"
                                             : a.id.hasPrefix(AudioOutputs.suggestPrefix) ? "Switch sound?" : a.title).lineLimit(1)
                                        if a.needsInput {
                                            Circle().fill(Theme.red).frame(width: 6, height: 6)
                                                .shadow(color: Theme.red, radius: 3)
                                        }
                                    }
                                    .padding(.leading, 3).padding(.trailing, 10)
                                }
                                .overlay(Capsule().strokeBorder(a.needsInput ? Theme.red.opacity(0.6) : .clear))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer().frame(width: notchWidth + 16)

            // Right of the notch: the tools.
            HStack(spacing: 3) {
                ForEach(Page.tools, id: \.self) { p in
                    chip(p) { Image(systemName: p.icon).font(.system(size: 11, weight: .semibold)).frame(width: 25) }
                        .overlay(alignment: .topTrailing) {
                            if p == .notifications, notes.total > 0 {
                                Text(notes.total > 99 ? "99+" : "\(notes.total)")
                                    .font(.system(size: 8, weight: .bold)).padding(.horizontal, 4).frame(height: 13)
                                    .background(Theme.red, in: Capsule()).foregroundStyle(.white)
                                    .offset(x: 4, y: -4)
                            }
                        }
                        .help(p.name)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func title(_ p: Page) -> String {
        if case .activity(let id) = p { return live.activities.first { $0.id == id }?.title ?? "" }
        return p.name
    }

    private func chip<L: View>(_ p: Page, @ViewBuilder label: () -> L) -> some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { selection = p }
        } label: {
            label()
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selection == p ? .white : Theme.secondary)
                .frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .background {
                    if selection == p {
                        Capsule().fill(Theme.accent.opacity(0.3)).matchedGeometryEffect(id: "chip", in: ns)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

struct ActivityCard: View {
    let activity: LiveActivity
    var onBack: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            if showsRing {
                ProgressRing(progress: activity.finished ? 1 : (activity.progress ?? stepProgress),
                             color: activity.color, size: 92, line: 7) {
                    VStack(spacing: 0) {
                        Text(centerText).font(.system(size: 20, weight: .bold)).monospacedDigit()
                        Text(centerLabel).font(.system(size: 9)).foregroundStyle(Theme.secondary)
                    }
                }
            } else {
                // Simple prompt / event: a large icon instead of an empty progress ring.
                ZStack {
                    Circle().fill(activity.color.opacity(0.18))
                    Circle().strokeBorder(activity.color.opacity(0.4), lineWidth: 1.5)
                    Image(systemName: activity.icon).font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(activity.color)
                }
                .frame(width: 92, height: 92)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(activity.title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    if showsRing {
                        Text(activity.subtitle).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if showsRing || activity.finished {
                    Text(status.0)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(status.1.opacity(0.18), in: Capsule())
                        .foregroundStyle(status.1)
                    }
                }
                if !showsRing && !activity.subtitle.isEmpty {
                    Text(activity.subtitle).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(2)
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(activity.steps.suffix(4)) { step in
                        HStack(spacing: 6) {
                            Image(systemName: step.state == .done ? "checkmark" : step.state == .current ? "circle.fill" : "circle")
                                .font(.system(size: 8, weight: .bold))
                            Text(step.text).lineLimit(1)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(step.state == .done ? Theme.green : step.state == .current ? .white : Theme.secondary)
                    }
                }
                if let d = activity.detail {
                    Text(d).font(.system(size: 11, design: .monospaced)).lineLimit(2)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(Color(red: 1, green: 0.82, blue: 0.54))
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if activity.id == ScreenRecorder.activityID && !activity.finished {
                        Button { ScreenRecorder.shared.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                            .buttonStyle(PillButtonStyle(fill: Theme.red, fg: .white, height: 26))
                    }
                    if let file = activity.fileURL {
                        Button("Open") { NSWorkspace.shared.open(file) }
                            .buttonStyle(PillButtonStyle(fill: .white, fg: .black, height: 26))
                        Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                            Label("Show in Finder", systemImage: "folder")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    if let link = activity.link {
                        Button { NSWorkspace.shared.open(link) } label: { Label("Join", systemImage: "video.fill") }
                            .buttonStyle(PillButtonStyle(fill: Theme.green, fg: .black, height: 26))
                    }
                    if activity.id.hasPrefix(AudioOutputs.suggestPrefix) {
                        Button { AudioOutputs.shared.acceptSuggestion(activity.id) } label: {
                            Label("Switch", systemImage: "speaker.wave.2.fill")
                        }
                        .buttonStyle(PillButtonStyle(fill: Theme.accent, height: 26))
                        Button("Not now") { ActivityCenter.shared.remove(activity.id) }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    if activity.id == Pomodoro.activityID {
                        PomodoroButtons()
                    }
                    if activity.permissionPending {
                        Button { ActivityCenter.shared.answer(activity.id, .allow) } label: {
                            Label("Allow", systemImage: "checkmark")
                        }
                        .buttonStyle(PillButtonStyle(fill: Theme.green, fg: .black, height: 26))
                        .keyboardShortcut(.defaultAction)
                        Button { ActivityCenter.shared.answer(activity.id, .deny) } label: {
                            Label("Deny", systemImage: "xmark")
                        }
                        .buttonStyle(PillButtonStyle(fill: Theme.red.opacity(0.85), fg: .white, height: 26))
                        Button("In terminal") {
                            ActivityCenter.shared.answer(activity.id, .terminal)
                            if let b = activity.appBundleID { focus(b) }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    } else if let bundle = activity.appBundleID {
                        if activity.needsInput {
                            Button { focus(bundle) } label: { Label("Answer in terminal", systemImage: "terminal") }
                                .buttonStyle(PillButtonStyle(fill: .white, fg: .black, height: 26))
                        } else {
                            Button { focus(bundle) } label: { Label("Open", systemImage: "arrow.up.forward.app") }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                    if !activity.id.hasPrefix(AudioOutputs.suggestPrefix) {
                        Button { ActivityCenter.shared.remove(activity.id); onBack() } label: {
                            Label("Dismiss", systemImage: "xmark")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Progress ring for things that progress (agents, downloads, timers, recording); a big icon for prompts.
    private var showsRing: Bool {
        activity.kind == .agent || activity.progress != nil || !activity.steps.isEmpty
            || activity.id == ScreenRecorder.activityID
    }

    private var stepProgress: Double? {
        guard !activity.steps.isEmpty else { return nil }
        return Double(activity.steps.filter { $0.state == .done }.count) / Double(activity.steps.count)
    }
    private var centerText: String {
        if activity.finished { return "✓" }
        if let p = activity.progress { return "\(Int(p * 100))%" }
        if activity.steps.isEmpty { return "…" }
        return "\(activity.steps.filter { $0.state == .done }.count)/\(activity.steps.count)"
    }
    private var centerLabel: String {
        if activity.finished || activity.steps.isEmpty && activity.progress == nil { return "" }
        return activity.progress != nil ? "done" : "steps"
    }
    private var status: (String, Color) {
        if activity.needsInput { return ("Waiting for you", Theme.red) }
        if activity.finished { return ("Finished", Theme.green) }
        return ("Running", Theme.green)
    }
    private func focus(_ bundle: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.activate()
    }
}

// MARK: - Music

struct Artwork: View {
    let url: URL?
    var size: CGFloat
    var radius: CGFloat
    var site: BrowserMedia.Site? = nil
    var body: some View {
        ZStack {
            LinearGradient(colors: brandColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if url == nil, let site, let mark = brandMark(site) {
                Text(mark)
                    .font(.system(size: size * (mark.count == 1 ? 0.55 : 0.17), weight: .black, design: .rounded))
                    .foregroundStyle(site == .netflix ? Color(red: 0.9, green: 0.04, blue: 0.08) : .white)
                    .minimumScaleFactor(0.5).padding(6)
            } else if let url {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private var brandColors: [Color] {
        switch url == nil ? site : nil {
        case .netflix: return [Color(white: 0.08), .black]
        case .prime: return [Color(red: 0.0, green: 0.55, blue: 0.95), Color(red: 0.0, green: 0.2, blue: 0.45)]
        case .hotstar: return [Color(red: 0.06, green: 0.1, blue: 0.3), Color(red: 0.02, green: 0.04, blue: 0.14)]
        default: return [Color(red: 0.82, green: 0.35, blue: 0.29), Color(red: 0.36, green: 0.2, blue: 0.55)]
        }
    }

    private func brandMark(_ s: BrowserMedia.Site) -> String? {
        switch s {
        case .netflix: return "N"
        case .prime: return "prime video"
        case .hotstar: return "hotstar"
        default: return nil
        }
    }
}

struct MusicTab: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject private var tint = Tint.shared
    @State private var source = MusicSource.preferred

    var body: some View {
        if music.app.isEmpty || music.title.isEmpty {
            HStack(spacing: 16) {
                Artwork(url: nil, size: 96, radius: 18)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nothing playing").font(.system(size: 18, weight: .bold, design: .rounded))
                    if let hint = music.browserHint, source == .youtube || source == .youtubeMusic {
                        Label("To control the browser, turn on: \(hint)", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 10)).foregroundStyle(Theme.orange).lineLimit(2)
                    } else {
                        Text(source == nil ? "Choose where you listen:" : "Open \(source!.name), or pick another:")
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    if let r = music.resumable {
                        Button { Haptics.tick(); music.resume() } label: {
                            Label("Resume: \(r.title)", systemImage: "play.fill").lineLimit(1)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .help("Paused in \(r.app)")
                    }
                    HStack(spacing: 6) {
                        ForEach(MusicSource.allCases) { src in
                            SelectPill(title: src.name, icon: src.icon, selected: source == src, tint: src.tint) {
                                Haptics.tick()
                                source = src
                                MusicSource.preferred = src
                                src.open()
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 16) {
                // Artwork fills the card height so its top and bottom line up with the text column.
                GeometryReader { g in
                    Artwork(url: music.artworkURL, size: g.size.height, radius: 16, site: music.site)
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
                        .scaleEffect(music.playing ? 1 : 0.94)
                        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: music.playing)
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let icon = AppIcons.icon(for: music.sourceBundle) {
                            Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                        }
                        Text(music.app.uppercased())
                            .font(.system(size: 9, weight: .bold)).kerning(1)
                            .foregroundStyle(Theme.secondary)
                        Spacer()
                        AudioOutputMenu()
                        if music.playing { Equalizer() }
                    }
                    Text(music.title.isEmpty ? "Not playing" : music.title)
                        .font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1)
                    Text(music.artist).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                    if music.isBrowser || music.system != nil { BrowserExtras() }
                    Spacer(minLength: 4)
                    SongProgress()
                    HStack(spacing: 22) {
                        Spacer()
                        Button { Haptics.tick(); music.command("previous track") } label: {
                            Image(systemName: "backward.fill").font(.system(size: 17))
                        }
                        .buttonStyle(PressableStyle())
                        Button { Haptics.tick(); music.command("playpause") } label: {
                            Image(systemName: music.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 17, weight: .bold))
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 38, height: 38)
                                .background(Theme.accent, in: Circle())
                                .foregroundStyle(Tint.shared.onAccent)
                                .shadow(color: Theme.accent.opacity(0.5), radius: 8, y: 2)
                        }
                        .buttonStyle(PressableStyle())
                        Button { Haptics.tick(); music.command("next track") } label: {
                            Image(systemName: "forward.fill").font(.system(size: 17))
                        }
                        .buttonStyle(PressableStyle())
                        Spacer()
                    }
                    .foregroundStyle(.white)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func open(_ bundle: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

/// Recording options: area, quality, audio sources, start/stop.
struct RecordPanel: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var rec = ScreenRecorder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                ForEach(RecordArea.allCases) { a in
                    SelectPill(title: a.rawValue, icon: a.icon, selected: rec.area == a) { rec.area = a }
                }
                Spacer()
                ForEach(RecordQuality.allCases) { q in
                    SelectPill(title: q.label, selected: rec.quality == q) { rec.quality = q }
                }
            }
            HStack(spacing: 5) {
                Text("AUDIO").font(.system(size: 9, weight: .bold)).kerning(0.8).foregroundStyle(Theme.secondary)
                SelectPill(title: "System sound", icon: "speaker.wave.2.fill", selected: rec.systemAudio) {
                    rec.systemAudio.toggle()
                }
                SelectPill(title: "Microphone", icon: "mic.fill", selected: rec.microphone) {
                    rec.microphone.toggle()
                }
                Text(audioSummary).font(.system(size: 10)).foregroundStyle(Theme.secondary)
                Spacer()
                Button {
                    Haptics.tick()
                    if rec.isRecording { rec.stop() } else {
                        state.setExpanded(false)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { rec.start() }
                    }
                } label: {
                    Label(rec.isRecording ? "Stop" : "Record", systemImage: rec.isRecording ? "stop.fill" : "record.circle")
                }
                .buttonStyle(PillButtonStyle(fill: Theme.red, fg: .white))
            }
            if let err = rec.lastError {
                Text(err).font(.system(size: 10)).foregroundStyle(Theme.orange).lineLimit(2)
            } else {
                Text("Saved to Movies › NotchIsland as MP4. Area: drag a box after pressing Record.")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
        }
    }

    private var audioSummary: String {
        switch (rec.systemAudio, rec.microphone) {
        case (true, true): return "both"
        case (true, false): return "system only"
        case (false, true): return "mic only"
        default: return "no audio"
        }
    }
}

/// Site-specific buttons for YouTube / YT Music / Netflix tabs.
struct BrowserExtras: View {
    @ObservedObject var music = MusicController.shared
    var body: some View {
        HStack(spacing: 5) {
            if music.site != .netflix || music.system != nil {
                small("gobackward.10") { music.browserCommand(.back10) }
                small("goforward.10") { music.browserCommand(.forward10) }
            }
            if music.adShowing {
                Button("Skip ad") { Haptics.tick(); music.browserCommand(.skipAd) }
                    .buttonStyle(PillButtonStyle(fill: Theme.orange, fg: .black, height: 22))
            }
            if music.site == .netflix || music.site == .prime || music.site == .hotstar {
                Button("Skip intro") { Haptics.tick(); music.browserCommand(.skipIntro) }
                    .buttonStyle(SecondaryButtonStyle())
                // Only for TV episodes (subtitle like "S1:E4 · …" or "E4 · …"), not movies.
                if music.artist.range(of: #"^(S\d+:)?E\d+"#, options: .regularExpression) != nil {
                    Button("Next episode") { Haptics.tick(); music.browserCommand(.next) }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            Button { music.showSource() } label: {
                Label(music.isBrowser ? "Tab" : "Open", systemImage: "arrow.up.forward.app")
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.top, 3)
    }

    private func small(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).frame(width: 20)
        }
        .buttonStyle(SecondaryButtonStyle())
    }
}

/// Song progress bar that moves smoothly between the 2-second polls.
struct SongProgress: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject private var tint = Tint.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let elapsed = music.playing ? ctx.date.timeIntervalSince(music.positionStamp) : 0
            let pos = min(music.position + elapsed, max(music.duration, 0.01))
            VStack(spacing: 3) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Theme.accent)
                            .frame(width: music.duration > 0 ? g.size.width * pos / music.duration : 0)
                    }
                }
                .frame(height: 4)
                HStack {
                    Text(Self.time(pos))
                    Spacer()
                    Text("-" + Self.time(max(music.duration - pos, 0)))
                }
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.secondary)
            }
        }
        .opacity(music.duration > 0 ? 1 : 0)
    }

    static func time(_ t: Double) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Screenshots

struct ScreenshotsTab: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var store = ScreenshotStore.shared
    @ObservedObject var rec = ScreenRecorder.shared
    @State private var mode: CaptureMode = .area
    @State private var toast = ""
    @AppStorage("captureKind") private var recordMode = false

    private func icon(_ m: CaptureMode) -> String {
        switch m {
        case .full: return "rectangle.inset.filled"
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                SelectPill(title: "Screenshot", icon: "camera", selected: !recordMode) { recordMode = false }
                SelectPill(title: "Record", icon: "record.circle", selected: recordMode, tint: Theme.red) { recordMode = true }
            }
            if recordMode { RecordPanel() } else { shots }
        }
    }

    private var shots: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(CaptureMode.allCases) { m in
                    Button { mode = m } label: {
                        Label(m.rawValue, systemImage: icon(m))
                    }
                    .buttonStyle(PillButtonStyle(fill: mode == m ? Theme.cardHi : Theme.card,
                                                 fg: mode == m ? .white : Theme.secondary))
                    .overlay(Capsule().strokeBorder(mode == m ? Theme.accent : .clear, lineWidth: 1.5))
                }
                Spacer()
                Button {
                    state.setExpanded(false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        store.capture(mode) { toast = "Saved & copied" }
                    }
                } label: { Label("Capture", systemImage: "camera.fill") }
                .buttonStyle(PillButtonStyle(fill: Theme.accent))
            }

            HStack {
                Text("RECENT · \(store.recent.count)/\(ScreenshotStore.limit)")
                    .font(.system(size: 10, weight: .semibold)).kerning(0.6)
                Text("drag into any app").font(.system(size: 10))
                Spacer()
                Text(toast).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.green)
            }
            .foregroundStyle(Theme.secondary)

            if store.recent.isEmpty {
                Text("No screenshots yet. Press Capture.")
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .glass(14)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(store.recent, id: \.self) { url in
                            ShotThumb(url: url) { toast = "Copied, paste with ⌘V" }
                        }
                    }
                }
            }
        }
    }
}

struct ShotThumb: View {
    let url: URL
    var onCopy: () -> Void
    @State private var hover = false

    var body: some View {
        AsyncThumb(url: url)
            .frame(width: 112, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottom) {
                if hover {
                    HStack(spacing: 4) {
                        Button("Copy") { ScreenshotStore.copy(url); onCopy() }
                        Button("Edit") { EditorWindow.show(url) }
                        Button { ScreenshotStore.shared.delete(url) } label: { Image(systemName: "trash") }
                    }
                    .buttonStyle(PillButtonStyle(fill: .black.opacity(0.7)))
                    .padding(6)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12)))
            .onHover { hover = $0 }
            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
    }
}

struct AsyncThumb: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Theme.card
            if let image { Image(nsImage: image).resizable().scaledToFill() }
        }
        .task(id: url) {
            image = await Task.detached(priority: .utility) { () -> NSImage? in
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 400] as CFDictionary)
                else { return nil }
                return NSImage(cgImage: cg, size: .zero)
            }.value
        }
    }
}

// MARK: - Vault

struct VaultTab: View {
    @ObservedObject var vault = VaultStore.shared
    @State private var targeted = false

    var body: some View {
        Group {
            if !vault.exists {
                VStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 28)).foregroundStyle(Theme.accent)
                    Text("Temporary vault").font(.system(size: 16, weight: .bold))
                    Text("Park files for uploads. Everything is deleted after 24 hours.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    Button("Create vault") { vault.create() }.buttonStyle(PillButtonStyle(fill: Theme.accent))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(vault.files.count) files").font(.system(size: 13, weight: .bold))
                        Text("· clears in \(Self.format(vault.remaining))")
                            .font(.system(size: 12)).foregroundStyle(Theme.orange)
                        Spacer()
                        Button("Clear now") { vault.clear() }.buttonStyle(PillButtonStyle(fg: Theme.red))
                    }
                    if vault.files.isEmpty {
                        Text("Drop files here")
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6])).foregroundStyle(.white.opacity(0.25)))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(vault.files, id: \.self) { url in
                                    VStack(spacing: 6) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                            .resizable().frame(width: 48, height: 48)
                                        Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(2)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(width: 96, height: 104)
                                    .glass(12)
                                    .overlay(alignment: .topTrailing) {
                                        Button { vault.remove(url) } label: { Image(systemName: "xmark") }
                                            .buttonStyle(IconCircleStyle(size: 20)).padding(4)
                                    }
                                    .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(targeted ? Theme.accent : .clear, lineWidth: 2))
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { vault.add([url]) } }
                }
            }
            return true
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        return "\(m / 60)h \(m % 60)m"
    }
}

// MARK: - Controls

struct ControlsTab: View {
    @ObservedObject var awake = KeepAwake.shared
    private let options: [(String, Int?)] = [("30 min", 30), ("1 hour", 60), ("Until off", nil)]

    var body: some View {
        ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: 10) {
            DisplaySection()
            Divider().overlay(Color.white.opacity(0.1))
            PomodoroSection()
            Divider().overlay(Color.white.opacity(0.1))
            HStack(spacing: 12) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 18))
                    .frame(width: 40, height: 40)
                    .background(awake.isOn ? Theme.accent : Theme.card, in: Circle())
                    .foregroundStyle(awake.isOn ? Tint.shared.onAccent : .white)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep awake").font(.system(size: 14, weight: .bold))
                    Text(status).font(.system(size: 12)).foregroundStyle(awake.isOn ? Theme.green : Theme.secondary)
                }
                Spacer()
            }
            HStack(spacing: 6) {
                SelectPill(title: "Off", selected: !awake.isOn) { Haptics.tick(); awake.disable() }
                ForEach(options, id: \.0) { opt in
                    SelectPill(title: opt.0, selected: awake.selectedMinutes == (opt.1 ?? -1)) {
                        Haptics.tick(); awake.enable(minutes: opt.1)
                    }
                }
            }
            Divider().overlay(Color.white.opacity(0.1))
            HapticsRow()
            ClaudeSetupRow()
            CodexSetupRow()
        }
        }
    }

    private var status: String {
        guard let u = awake.until else { return "Off" }
        if u == .distantFuture { return "On until you turn it off" }
        return "On until \(u.formatted(date: .omitted, time: .shortened))"
    }
}

struct ClaudeSetupRow: View {
    @State private var installed = ClaudeHookInstaller.isInstalled
    @State private var error: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkle")
                .frame(width: 32, height: 32)
                .background(Theme.orange.opacity(installed ? 1 : 0.25), in: Circle())
                .foregroundStyle(installed ? .black : Theme.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Claude Code live activity").font(.system(size: 13, weight: .bold))
                Text(error ?? (installed ? "Connected: steps and prompts show in the island"
                                         : "Adds hooks to ~/.claude/settings.json (backup kept)"))
                    .font(.system(size: 11)).foregroundStyle(error == nil ? Theme.secondary : Theme.red)
            }
            Spacer()
            Button(installed ? "Remove" : "Set Up") {
                do {
                    if installed { try ClaudeHookInstaller.uninstall() } else { try ClaudeHookInstaller.install() }
                    installed = ClaudeHookInstaller.isInstalled; error = nil
                } catch { self.error = error.localizedDescription }
            }
            .buttonStyle(PillButtonStyle(fill: installed ? Theme.card : Theme.orange, fg: installed ? .white : .black))
        }
    }
}

struct HapticsRow: View {
    @State private var on = Haptics.enabled
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Haptics").font(.system(size: 13, weight: .bold))
                Text("Trackpad taps when cards snap, the island opens or an agent needs you")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            GlassSwitch(isOn: $on)
        }
        .onChange(of: on) { _, v in Haptics.enabled = v; if v { Haptics.bump() } }
    }
}

/// High-contrast switch that reads clearly on frosted glass.
struct GlassSwitch: View {
    @Binding var isOn: Bool
    @ObservedObject private var adaptive = Tint.shared
    private var tint: Color { adaptive.color }
    var body: some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? tint : Color.black.opacity(0.45))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(isOn ? 0 : 0.2)))
                Circle().fill(.white).padding(3).shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
            .frame(width: 46, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "On" : "Off")
    }
}

/// Option pill with an obvious selected state (filled tint + dark text).
struct SelectPill: View {
    let title: String
    var icon: String? = nil
    let selected: Bool
    var tint: Color? = nil          // nil = adaptive tint
    let action: () -> Void
    @ObservedObject private var adaptive = Tint.shared
    private var fillColor: Color { tint ?? adaptive.color }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(selected ? fillColor : Color.white.opacity(0.06)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0 : 0.1)))
            .foregroundStyle(selected ? (fillColor.isLight ? Color.black : Color.white) : Color.white.opacity(0.85))
            .shadow(color: selected ? fillColor.opacity(0.35) : .clear, radius: 6, y: 2)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Notifications

struct NotificationsTab: View {
    @ObservedObject var store = NotificationStore.shared
    @State private var expanded: Set<String> = []

    var body: some View {
        Group {
            if store.needsAccess && store.groups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bell.badge").font(.system(size: 24)).foregroundStyle(Theme.accent)
                    Text("Show all your notifications here").font(.system(size: 14, weight: .bold))
                    Text("NotchIsland needs Full Disk Access to read Notification Center. Nothing leaves your Mac.")
                        .font(.system(size: 11)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                    Button("Open Privacy Settings") { NotificationStore.openAccessSettings() }
                        .buttonStyle(PillButtonStyle(fill: Theme.accent))
                    Text("Turn on NotchIsland under Full Disk Access, then come back.")
                        .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.groups.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 22)).foregroundStyle(Theme.secondary)
                    Text("No notifications").font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    if store.needsAccess {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill").font(.system(size: 10))
                            Text("Only notifications from your own apps. Allow Full Disk Access to see all of them.")
                                .font(.system(size: 10)).lineLimit(1)
                            Spacer(minLength: 4)
                            Button("Allow") { NotificationStore.openAccessSettings() }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                        .foregroundStyle(Theme.orange)
                    }
                    HStack {
                        Text("\(store.total) notifications · \(store.groups.count) apps")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary)
                        Spacer()
                        Button("Clear all") { Haptics.tick(); withAnimation(Motion.content) { store.clearAll() } }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 6) {
                            ForEach(store.groups) { g in
                                NotificationGroupView(group: g, isOpen: expanded.contains(g.id)) {
                                    withAnimation(Motion.content) {
                                        if expanded.contains(g.id) { expanded.remove(g.id) } else { expanded.insert(g.id) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct NotificationGroupView: View {
    let group: NotificationGroup
    let isOpen: Bool
    let toggle: () -> Void
    @ObservedObject var store = NotificationStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Header: app icon, name, count, time, clear
            HStack(spacing: 8) {
                appIcon.frame(width: 22, height: 22)
                Text(group.appName).font(.system(size: 12, weight: .bold))
                Text("\(group.items.count)").font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).frame(height: 16)
                    .background(Color.white.opacity(0.12), in: Capsule())
                Spacer()
                Text(group.latest, style: .relative).font(.system(size: 10)).foregroundStyle(Theme.secondary)
                Button { Haptics.tick(); withAnimation(Motion.content) { store.clear(group) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(IconCircleStyle(size: 20))
                .help("Clear \(group.appName)")
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)

            // Collapsed: latest one. Expanded: per-chat sub-groups when the app has several conversations.
            if isOpen && chats.count > 1 {
                ForEach(chats, id: \.key) { chat in
                    ChatGroupView(key: chat.key, items: chat.items, group: group)
                }
            } else {
                ForEach(isOpen ? group.items : Array(group.items.prefix(1))) { n in
                    row(n)
                }
            }
            if !isOpen && group.items.count > 1 {
                Button(action: toggle) {
                    Text("+ \(group.items.count - 1) more").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .padding(.leading, 30)
            }
        }
        .padding(10)
        .background(
            ZStack {
                if !isOpen && group.items.count > 1 {   // stacked cards hint
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.03))
                        .offset(y: 4).padding(.horizontal, 8)
                }
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
            }
        )
    }

    /// Conversations in this app, newest first.
    private var chats: [(key: String, items: [NotificationItem])] {
        var order: [String] = []
        var map: [String: [NotificationItem]] = [:]
        for n in group.items {
            if map[n.chatKey] == nil { order.append(n.chatKey) }
            map[n.chatKey, default: []].append(n)
        }
        return order.map { ($0, map[$0]!) }
    }

    private var appIcon: some View {
        Group {
            if let icon = AppIcons.icon(for: group.bundle) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.badge").resizable().scaledToFit().foregroundStyle(Theme.accent)
            }
        }
    }

    private func row(_ n: NotificationItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                if !n.title.isEmpty { Text(n.title).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
                if !n.subtitle.isEmpty { Text(n.subtitle).font(.system(size: 11, weight: .medium)).lineLimit(1) }
                if !n.body.isEmpty {
                    Text(n.body).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(isOpen ? 3 : 2)
                }
            }
            Spacer(minLength: 4)
            if isOpen {
                Text(n.date, style: .time).font(.system(size: 9)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.leading, 30)
        .contentShape(Rectangle())
        .onTapGesture { store.open(n) }
        .contextMenu {
            Button("Open \(group.appName)") { store.open(n) }
            Button("Dismiss") { store.dismiss(n) }
        }
    }
}


/// One conversation (person or group chat) inside an app's notifications; expand to see every message.
struct ChatGroupView: View {
    let key: String
    let items: [NotificationItem]
    let group: NotificationGroup
    @State private var open = false
    @ObservedObject var store = NotificationStore.shared

    private var name: String { items.first?.title.isEmpty == false ? items.first!.title : key }
    private var isGroupChat: Bool { items.contains { !$0.subtitle.isEmpty } || items.contains { $0.body.contains(": ") } }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button { withAnimation(Motion.content) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: isGroupChat ? "person.3.fill" : "person.fill")
                        .font(.system(size: 9)).foregroundStyle(Theme.secondary).frame(width: 14)
                    Text(name).font(.system(size: 11, weight: .bold)).lineLimit(1)
                    if items.count > 1 {
                        Text("\(items.count)").font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).frame(height: 14)
                            .background(Theme.accent.opacity(0.3), in: Capsule())
                    }
                    Spacer(minLength: 4)
                    Text(items.first?.date ?? Date(), style: .time).font(.system(size: 9)).foregroundStyle(Theme.secondary)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(Theme.secondary)
                    Button { Haptics.tick(); withAnimation(Motion.content) { store.clear(chat: key, in: group) } } label: {
                        Image(systemName: "xmark").font(.system(size: 7, weight: .bold))
                    }
                    .buttonStyle(IconCircleStyle(size: 16))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ForEach(open ? items : Array(items.prefix(1))) { n in
                VStack(alignment: .leading, spacing: 1) {
                    if !n.subtitle.isEmpty { Text(n.subtitle).font(.system(size: 10, weight: .semibold)).lineLimit(1) }
                    Text(n.body).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(open ? 3 : 1)
                }
                .padding(.leading, 20)
                .contentShape(Rectangle())
                .onTapGesture { store.open(n) }
            }
            if !open && items.count > 1 {
                Text("+ \(items.count - 1) more").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.accent).padding(.leading, 20)
            }
        }
        .padding(.vertical, 5).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.04)))
        .padding(.leading, 24)
    }
}
