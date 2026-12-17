import SwiftUI
import UniformTypeIdentifiers

// MARK: - Design tokens (match the approved canvas)

enum Theme {
    // Design A tokens
    private static var light: Bool { Appearance.shared.isLight }
    static var island: Color { light ? Color(red: 0.957, green: 0.957, blue: 0.97) : .black }
    static var ink: Color { light ? Color(red: 0.11, green: 0.11, blue: 0.13) : Color(red: 0.90, green: 0.90, blue: 0.93) }
    static var ink2: Color { light ? Color(red: 0.42, green: 0.42, blue: 0.46) : Color(red: 0.59, green: 0.59, blue: 0.62) }
    static var ink3: Color { light ? Color(red: 0.56, green: 0.56, blue: 0.6) : Color(red: 0.43, green: 0.43, blue: 0.47) }
    static var chip: Color { light ? .white : Color(red: 0.08, green: 0.08, blue: 0.094) }
    static var btnSec: Color { light ? Color(red: 0.89, green: 0.89, blue: 0.91) : Color(red: 0.145, green: 0.145, blue: 0.17) }
    static var surface: Color { light ? .white : Color(red: 0.094, green: 0.094, blue: 0.11) }
    static var hairline: Color { light ? Color.black.opacity(0.1) : Color(red: 0.165, green: 0.165, blue: 0.185) }
    // Legacy names kept for existing views
    static var card: Color { light ? Color.black.opacity(0.05) : Color.white.opacity(0.06) }
    static var cardHi: Color { btnSec }
    static var secondary: Color { ink2 }
    static var accent: Color { Tint.shared.color }                       // adaptive accent
    static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let red = Color(red: 1.0, green: 0.31, blue: 0.31)            // #ff5050
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.04)
    // Type scale (design C): 14 / 12 / 10.5
    static func lg(_ w: Font.Weight = .semibold) -> Font { .system(size: 14 * Appearance.shared.textScale, weight: w) }
    static func md(_ w: Font.Weight = .medium) -> Font { .system(size: 12 * Appearance.shared.textScale, weight: w) }
    static func sm(_ w: Font.Weight = .regular) -> Font { .system(size: 10.5 * Appearance.shared.textScale, weight: w) }
    static var gap: CGFloat { 8 * Appearance.shared.spacing }
}

struct PillButtonStyle: ButtonStyle {
    var fill: Color = Theme.btnSec
    var fg: Color? = nil
    var height: CGFloat = 32
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.lineLimit(1).fixedSize()
            .font(.system(size: height < 28 ? 10.5 : 12, weight: .semibold))
            .padding(.horizontal, height < 28 ? 10 : 14).frame(height: height)
            .background(fill.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(fg ?? (fill.isLight && fill != Theme.btnSec ? Color.black : Color.white))
            .shadow(color: fill == Theme.btnSec ? .clear : fill.opacity(0.35), radius: 8, y: 2)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
        configuration.label.lineLimit(1).fixedSize()
            .font(Theme.sm(.medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(configuration.isPressed ? Color(white: 0.21) : Theme.btnSec))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
    @State private var openWork: DispatchWorkItem?
    @State private var breathe = false
    @Namespace private var artNS

    /// Something worth colouring the pill for: media playing or a running task.
    @ObservedObject private var ambient = Ambient.shared
    private var isActive: Bool {
        music.playing || Pomodoro.shared.isActive || live.top != nil
            || (ambient.showMeeting && ambient.nextMeeting != nil) || (ambient.showWeather && ambient.weather != nil)
    }
    @ObservedObject private var appearance = Appearance.shared
    @ObservedObject private var controlsNav = ControlsNav.shared
    @ObservedObject private var companionState = Companion.shared
    @ObservedObject private var audioLevels = AudioLevels.shared
    @ObservedObject private var lyricsState = LyricsStore.shared   // island grows for lyrics
    @AppStorage("captureKind") private var captureRecordMode = false   // so the island resizes for the recording options

    var body: some View {
        VStack(spacing: 0) {
            island
                // Full screen (video, slides, games): the closed island vanishes; hovering the top edge still opens it.
                .opacity(state.fullscreen && !state.expanded && !state.dropping ? 0.001 : 1)
                .animation(.easeInOut(duration: 0.25), value: state.fullscreen)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, appearance.isLight ? .light : .dark)
        .id(appearance.revision)
    }

    static let liveStripHeight: CGFloat = 38
    /// Current width of the visible island, so the window can let clicks beside it through to menu-bar icons.
    static var pillWidth: CGFloat = 0

    private var size: CGSize {
        if state.dropping && !state.expanded { return CGSize(width: 440, height: geometry.notchHeight + 96) }
        if state.expanded {
            let now = state.nowContent(live: live, music: music)
            let route: Route = state.route == .now && now == nil ? .hub : state.route
            return LivingLayout.size(route: route, now: now)
        }
        // Room for a name + status on each side when something is active (design A pill).
        let extra: CGFloat = (isActive ? 110 : 0) + (Companion.shared.enabled ? (isActive ? 44 : 64) : 0)
        return CGSize(width: geometry.collapsedSize.width + extra, height: geometry.notchHeight)
    }

    /// Colour of the soft glow: whatever is most important right now.
    private var glow: Color {
        if let t = live.top, !t.finished { return t.color }
        return music.playing ? Color(red: 0.86, green: 0.35, blue: 0.31) : .clear
    }

    private var island: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 28 : 15,
                                           bottomTrailingRadius: state.expanded ? 28 : 15,
                                           style: .continuous)
        return ZStack(alignment: .top) {
            if state.dropping && !state.expanded {
                VaultDropZone(notchHeight: geometry.notchHeight)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            } else if state.expanded {
                LivingExpanded(notchWidth: geometry.notchWidth, notchHeight: geometry.notchHeight, artNS: artNS)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .top)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else {
                CompactView(notchWidth: geometry.notchWidth, artNS: artNS)
                    .frame(height: geometry.notchHeight)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.2).delay(0.15)),
                                            removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background {
            ZStack {
                Color.black
                if state.expanded {
                    // Liquid Obsidian glass with soft adaptive tint wash from the bottom edge.
                    if appearance.surface == .frosted {
                        Rectangle().fill(.ultraThinMaterial).opacity(0.72)
                        Color.black.opacity(0.42)
                    } else {
                        Rectangle().fill(.ultraThinMaterial).opacity(0.24)
                        Color.black.opacity(0.32)
                        LinearGradient(colors: [.white.opacity(0.05), .clear], startPoint: .bottom, endPoint: .center)
                    }
                    RadialGradient(colors: [tint.color.opacity(0.22), tint.color.opacity(0.06), .clear],
                                   center: .init(x: 0.5, y: 1.15), startRadius: 10, endRadius: 340)
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.18))  // keeps the notch area solid
                }
            }
        }
        .clipShape(shape)
        .overlay {
            // Specular edge rim: keeps the island crisp against both dark and light wallpapers.
            shape.strokeBorder(
                LinearGradient(
                    colors: state.expanded
                        ? [Color.white.opacity(0.14), Color.white.opacity(0.06), tint.color.opacity(0.32)]
                        : [Color.white.opacity(0.12), isActive ? tint.color.opacity(0.38) : Color.white.opacity(0.10)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: state.expanded ? 1 : 0.5
            )
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            // Tapered diffused light bar along the bottom edge.
            if state.expanded || isActive {
                Capsule()
                    .fill(LinearGradient(colors: [.clear, tint.color.opacity(0.95), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, size.width - 56), height: state.expanded ? 2 : 1.5)
                    .shadow(color: tint.color.opacity(0.85), radius: state.expanded ? 7 : 5)
                    .opacity(audioLevels.active ? Double(0.55 + 0.45 * audioLevels.bass) : (breathe ? 0.95 : 0.6))
                    .shadow(color: tint.color.opacity(audioLevels.active ? Double(audioLevels.bass) : 0), radius: 12)
                    .padding(.bottom, 0.5)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .shadow(color: state.expanded ? .black.opacity(0.62)
                                      : tint.color.opacity(isActive ? (breathe ? 0.42 : 0.20) : 0),
                radius: state.expanded ? 22 : (breathe ? 12 : 8), y: state.expanded ? 10 : 5)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { breathe = true }
        }
        .foregroundStyle(Theme.ink)
        .animation(Motion.morph, value: size)
        .onAppear { IslandView.pillWidth = size.width }
        .onChange(of: size) { _, s in IslandView.pillWidth = s.width }
        .onHover { inside in
            collapseWork?.cancel()
            openWork?.cancel()
            if inside {
                guard !state.expanded else { return }
                // Hover intent: only open if the pointer rests on the island, not when it passes by on the way to menu-bar icons.
                let work = DispatchWorkItem { state.setExpanded(true) }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
            } else {
                // Debug: NI_PIN=1 keeps the island open (for screenshots).
                guard ProcessInfo.processInfo.environment["NI_PIN"] == nil else { return }
                let work = DispatchWorkItem {
                    // Typing hides the cursor, which macOS reports as the mouse leaving: stay open while a text field has focus.
                    // (Clicking elsewhere or Esc still closes it.)
                    if state.isTyping?() == true { return }
                    state.setExpanded(false)
                }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        }
    }
}

// MARK: - Compact pill

struct CompactView: View {
    let notchWidth: CGFloat
    var artNS: Namespace.ID
    @ObservedObject var music = MusicController.shared
    @ObservedObject var awake = KeepAwake.shared
    @ObservedObject var vault = VaultStore.shared
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject private var tint = Tint.shared
    @ObservedObject private var pomo = Pomodoro.shared
    @ObservedObject private var companion = Companion.shared
    @ObservedObject private var ambient = Ambient.shared

    var body: some View {
        let acts = live.sorted
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                if let a = acts.first {
                    ActivityGlyph(activity: a, size: 18)
                    (Text(a.id == "vault-add" ? (a.finished ? "Added" : "Vault") : (a.title.components(separatedBy: " ").first ?? a.title)).foregroundStyle(Theme.ink)
                     + Text(shortStatus(a).isEmpty ? "" : " · " + shortStatus(a)).foregroundStyle(Theme.ink3))
                        .lineLimit(1)
                } else if pomo.isActive {
                    ProgressRing(progress: pomo.progress, color: tint.color, size: 16, line: 2.5) { EmptyView() }
                    Text("Focus").foregroundStyle(Theme.ink2)
                } else if music.playing {
                    Artwork(url: music.artworkURL, size: 20, radius: 5, site: music.site)
                        .matchedGeometryEffect(id: "art", in: artNS)   // flies into the player when opening
                    Text(music.title).foregroundStyle(Theme.ink).lineLimit(1)
                } else if awake.isOn {
                    Image(systemName: "cup.and.saucer.fill").foregroundStyle(tint.color)
                } else {
                    AmbientMeeting()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)
            Spacer().frame(width: notchWidth)
            HStack(spacing: 6) {
                if let a = acts.first, a.needsInput {
                    if acts.count > 1 { Text("+\(acts.count - 1)").foregroundStyle(Theme.ink3) }
                    Text(a.kind == .agent ? "needs you" : "Now")
                    PulseDot(color: Theme.orange)
                } else if ambient.joinNow != nil {
                    AmbientRight()
                } else if acts.isEmpty, pomo.isActive {
                    Text(pomo.clock).font(Theme.sm(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                } else if acts.count > 1 {
                    ActivityGlyph(activity: acts[1], size: 18)
                    if acts.count > 2 { Text("+\(acts.count - 2)").foregroundStyle(Theme.ink3) }
                } else if music.playing {
                    Equalizer()
                } else if vault.exists {
                    Image(systemName: "tray.full.fill")
                } else if acts.isEmpty {
                    AmbientRight()
                }
                if companion.enabled { CompanionView(size: 18) }
            }
            .foregroundStyle(tint.color)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 14)
        }
        .font(Theme.sm(.medium))
    }

    private func shortStatus(_ a: LiveActivity) -> String {
        if a.id == "vault-add" { return a.finished ? "" : "\(Int((a.progress ?? 0) * 100))%" }
        if a.finished { return "Done" }
        if a.id == ScreenRecorder.activityID { return String(a.subtitle.prefix(while: { $0 != " " })) }
        if a.id.hasPrefix(CalendarStore.reminderPrefix) {
            let mins = a.subtitle.components(separatedBy: " ").dropFirst().first ?? ""
            return a.subtitle.hasPrefix("Starting") ? "now" : "\(mins)m"
        }
        if a.needsInput && a.kind == .agent { return "needs you" }
        if let p = a.progress { return "\(Int(p * 100))%" }
        let done = a.steps.filter { $0.state == .done }.count
        return a.steps.isEmpty ? "working" : "\(done)/\(a.steps.count)"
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
            if !activity.finished, let icon = AppIcons.agentIcon(for: activity) {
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
    /// Agents show their own icon (Codex / Claude), not the terminal they run in.
    static func agentIcon(for a: LiveActivity) -> NSImage? {
        guard a.kind == .agent else { return icon(for: a.appBundleID) }
        if a.title.hasPrefix("Codex") { return icon(for: "com.openai.codex") ?? icon(for: a.appBundleID) }
        if a.title.hasPrefix("Claude") { return icon(for: "com.anthropic.claudefordesktop") ?? icon(for: a.appBundleID) }
        if a.id.hasPrefix("agy-") || a.title.hasPrefix("Antigravity") { return icon(for: AntigravityDaemon.bundleID) ?? icon(for: a.appBundleID) }
        return icon(for: a.appBundleID)
    }
    /// The app the agent runs in (Terminal, iTerm, VS Code…), when it isn't the agent's own app.
    static func hostIcon(for a: LiveActivity) -> NSImage? {
        guard a.kind == .agent, let b = a.appBundleID, !["com.openai.codex", "com.anthropic.claudefordesktop", AntigravityDaemon.bundleID].contains(b) else { return nil }
        return icon(for: b)
    }
    private static var cache: [String: NSImage] = [:]
    static func icon(for bundle: String?) -> NSImage? {
        guard let bundle else { return nil }
        if let hit = cache[bundle] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundle] = img
        return img
    }

    static func activate(_ bundle: String?) {
        guard let bundle else { return }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
            app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        }
    }
}

struct Equalizer: View {
    @State private var phase = false
    @ObservedObject private var tint = Tint.shared
    @ObservedObject private var audio = AudioLevels.shared
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            if audio.active {
                // Real sound: one bar per frequency band.
                ForEach(0..<4) { i in
                    Capsule().fill(tint.color)
                        .frame(width: 3, height: 3 + 11 * CGFloat(audio.bands[[0, 1, 2, 3][i]]))
                }
                .animation(.easeOut(duration: 0.08), value: audio.bands)
            } else {
                ForEach(0..<4) { i in
                    Capsule().fill(tint.color)
                        .frame(width: 3, height: phase ? [10, 14, 7, 12][i] : [5, 8, 12, 6][i])
                }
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
    case activity(String), music, notifications, calendar, screenshots, vault, clipboard, focus, controls, updates, shortcuts, system, ai, allTools
    /// Every tool, in default order. New tools are added here (they appear in "All tools"; users pin what they want).
    static let tools: [Page] = [.music, .notifications, .calendar, .screenshots, .vault, .clipboard, .focus, .controls, .shortcuts, .system, .ai, .updates]
    var icon: String {
        switch self {
        case .music: return "music.note"
        case .screenshots: return "camera.viewfinder"
        case .vault: return "tray.full"
        case .controls: return "slider.horizontal.3"
        case .notifications: return "bell"
        case .calendar: return "calendar"
        case .clipboard: return "doc.on.clipboard"
        case .focus: return "timer"
        case .updates: return "arrow.down.circle"
        case .shortcuts: return "bolt.fill"
        case .system: return "cpu"
        case .ai: return "sparkle"
        case .allTools: return "square.grid.3x3.fill"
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
        case .focus: return "Focus"
        case .updates: return "Updates"
        case .shortcuts: return "Shortcuts"
        case .system: return "System"
        case .ai: return "AI agents"
        case .allTools: return "All tools"
        case .activity(let id): return id
        }
    }
}

struct ActivityCard: View {
    let activity: LiveActivity
    var onBack: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
            if showsRing {
                ProgressRing(progress: activity.finished ? 1 : (activity.progress ?? stepProgress),
                             color: activity.color, size: 78, line: 6) {
                    VStack(spacing: 0) {
                        Text(centerText).font(.system(size: 20, weight: .bold)).monospacedDigit()
                        Text(centerLabel).font(.system(size: 9)).foregroundStyle(Theme.secondary)
                    }
                }
            } else {
                // Simple prompt / event: a large icon instead of an empty progress ring.
                Image(systemName: activity.icon).font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(activity.color)
                    .shadow(color: activity.color.opacity(0.5), radius: 10)
            }
            }
            .frame(width: 104, height: 104)
            .background(GlassTile(tint: activity.color, radius: 20))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(activity.title).font(.system(size: 17 * Appearance.shared.textScale, weight: .bold)).lineLimit(1)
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
                    Text(activity.subtitle).font(Theme.md()).foregroundStyle(Theme.secondary).lineLimit(2)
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
                    if activity.id.hasPrefix(CalendarStore.reminderPrefix) {
                        Button { if let e = CalendarStore.shared.event(forActivity: activity.id) { CalendarStore.open(e) } else { CalendarStore.openCalendarApp() } } label: { Label("Calendar", systemImage: "calendar") }
                            .buttonStyle(SecondaryButtonStyle())
                        Button { CalendarStore.shared.snooze(activity.id) } label: { Label("Snooze 5m", systemImage: "zzz") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    if activity.id == Updater.activityID {
                        Button { Updater.shared.checkNow() } label: { Label("Update", systemImage: "arrow.down.circle.fill") }
                            .buttonStyle(PillButtonStyle(fill: Theme.accent, height: 26))
                        Button("Later") { Updater.shared.later() }.buttonStyle(SecondaryButtonStyle())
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
                        Button { ActivityCenter.shared.answer(activity.id, .deny(nil)) } label: {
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
                    Button { ActivityCenter.shared.remove(activity.id); onBack() } label: {
                        Label("Dismiss", systemImage: "xmark")
                    }
                    .buttonStyle(SecondaryButtonStyle())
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
        AppIcons.activate(bundle)
    }
}

/// Refined expanded card for active and completed Downloads.
struct DownloadCard: View {
    let activity: LiveActivity
    var onBack: () -> Void

    private var accent: Color { activity.finished ? Theme.green : Theme.accent }
    private var ext: String {
        let e = URL(fileURLWithPath: activity.title).pathExtension.uppercased()
        return e.isEmpty ? "FILE" : e
    }
    private var fileIcon: NSImage {
        if let u = activity.fileURL { return NSWorkspace.shared.icon(forFile: u.path) }
        let e = URL(fileURLWithPath: activity.title).pathExtension
        if #available(macOS 11.0, *), !e.isEmpty, let ut = UTType(filenameExtension: e) {
            return NSWorkspace.shared.icon(for: ut)
        }
        return NSWorkspace.shared.icon(forFile: "/tmp")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                ProgressRing(progress: activity.finished ? 1 : activity.progress, color: accent, size: 78, line: 5) {
                    Image(nsImage: fileIcon).resizable().interpolation(.high)
                        .frame(width: 40, height: 40)
                }
            }
            .frame(width: 104, height: 104)
            .background(GlassTile(tint: accent, radius: 20))

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Text(activity.title)
                        .font(.system(size: 16 * Appearance.shared.textScale, weight: .bold))
                        .lineLimit(1)
                    Text(ext)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .foregroundStyle(Theme.ink2)
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        if !activity.finished { PulseDot(color: accent) }
                        Text(activity.finished ? "Downloaded" : "Downloading")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(accent)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(accent.opacity(0.16), in: Capsule())
                }

                HStack(spacing: 12) {
                    Label(activity.subtitle.isEmpty ? "0 KB" : activity.subtitle, systemImage: "arrow.down.circle")
                    if let speed = activity.detail, !activity.finished {
                        Label(speed, systemImage: "gauge.with.needle")
                            .foregroundStyle(accent)
                    }
                    if let started = activity.started {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let t = max(0, Int((activity.finished ? activity.updated : Date()).timeIntervalSince(started)))
                            Label(t >= 60 ? "\(t / 60)m \(t % 60)s" : "\(t)s", systemImage: "clock")
                        }
                    }
                }
                .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(Theme.ink2)

                if !activity.finished {
                    if let p = activity.progress {
                        ProgressView(value: p)
                            .progressViewStyle(.linear)
                            .tint(accent)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(accent)
                    }
                } else {
                    Text("Saved in ~/Downloads")
                        .font(.system(size: 11)).foregroundStyle(Theme.ink3)
                }

                Spacer(minLength: 0)

                HStack(spacing: 7) {
                    if let file = activity.fileURL {
                        Button("Open") { NSWorkspace.shared.open(file) }
                            .buttonStyle(PillButtonStyle(fill: .white, fg: .black, height: 26))
                        Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                            Label("Finder", systemImage: "folder")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Button { QuickLook.shared.show(file) } label: {
                            Label("Preview", systemImage: "eye")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        Button {
                            VaultStore.shared.addLive([file])
                            Haptics.tick()
                        } label: {
                            Label("Add to Vault", systemImage: "tray.and.arrow.down")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button {
                            NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
                        } label: {
                            Label("Open Downloads", systemImage: "folder")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    Spacer()
                    Button { ActivityCenter.shared.remove(activity.id); onBack() } label: {
                        Label("Dismiss", systemImage: "xmark")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Refined expanded card for Low Battery, Slow Charger, and Charging alerts.
struct PowerCard: View {
    let activity: LiveActivity
    var onSystem: () -> Void
    var onBack: () -> Void

    @State private var info = BatteryInfo.read()
    private var isLow: Bool { activity.title.localizedCaseInsensitiveContains("low") }
    private var accent: Color { activity.color }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                ProgressRing(progress: activity.progress ?? (Double(info.percent) / 100),
                             color: accent, size: 78, line: 6) {
                    VStack(spacing: 0) {
                        Text("\(info.present ? info.percent : Int((activity.progress ?? 0) * 100))%")
                            .font(.system(size: 20, weight: .bold)).monospacedDigit()
                        Text(info.charging ? "CHARGING" : "BATTERY")
                            .font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Theme.ink2)
                    }
                }
            }
            .frame(width: 104, height: 104)
            .background(GlassTile(tint: accent, radius: 20))

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: activity.icon).font(.system(size: 14, weight: .bold)).foregroundStyle(accent)
                    Text(activity.title)
                        .font(.system(size: 17 * Appearance.shared.textScale, weight: .bold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        if isLow { PulseDot(color: Theme.red) }
                        Text(isLow ? "Plug in soon" : (info.charging ? "Charging" : "Power"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(accent)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(accent.opacity(0.16), in: Capsule())
                }

                HStack(spacing: 12) {
                    if let m = info.minutesLeft {
                        let t = m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
                        Label(info.charging ? "\(t) to full" : "\(t) left", systemImage: "clock")
                    } else if !activity.subtitle.isEmpty {
                        Label(activity.subtitle, systemImage: "bolt")
                    }
                    if let w = info.chargingWatts {
                        Label(String(format: "+%.0fW in", w), systemImage: "bolt.fill").foregroundStyle(Theme.green)
                    } else if let w = info.drawWatts {
                        Label(String(format: "%.1fW draw", w), systemImage: "flame").foregroundStyle(isLow ? Theme.orange : Theme.ink2)
                    }
                    if let h = info.health {
                        Label("\(h)% health", systemImage: "heart")
                    }
                }
                .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(Theme.ink2)

                if isLow {
                    Text("Dimming the display or closing heavy apps will stretch remaining battery.")
                        .font(.system(size: 11)).foregroundStyle(Theme.ink3).lineLimit(1)
                }

                Spacer(minLength: 0)

                HStack(spacing: 7) {
                    if isLow {
                        Button {
                            DisplayController.shared.step(CGMainDisplayID(), by: -0.25)
                            Haptics.tick()
                        } label: {
                            Label("Dim display", systemImage: "sun.min.fill")
                        }
                        .buttonStyle(PillButtonStyle(fill: Theme.orange, fg: .black, height: 26))
                    }
                    Button { onSystem() } label: {
                        Label("Battery details", systemImage: "battery.75")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Button { ActivityCenter.shared.remove(activity.id); onBack() } label: {
                        Label("Dismiss", systemImage: "xmark")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { info = BatteryInfo.read() }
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
                    .font(.system(size: size * (mark.count == 1 ? 0.55 : 0.17), weight: .black))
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
    @Namespace private var detailNS

    var body: some View {
        if !music.title.isEmpty {
            NowMusic(artNS: detailNS, showDetails: true)   // same player as "Now", plus details
        } else {
            picker
        }
    }

    @ViewBuilder private var picker: some View {
        if music.app.isEmpty || music.title.isEmpty {
            HStack(alignment: .top, spacing: 16) {
                Artwork(url: nil, size: 148, radius: 14)
                    .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nothing playing").font(.system(size: 17 * Appearance.shared.textScale, weight: .bold))
                    if let hint = music.browserHint, source == .youtube || source == .youtubeMusic {
                        Label("To control the browser, turn on: \(hint)", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 10)).foregroundStyle(Theme.orange).lineLimit(2)
                    } else {
                        Text(source == nil ? "Choose where you listen:" : "Open \(source!.name), or pick another:")
                            .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    if let r = music.resumable {
                        Button { Haptics.tick(); music.resume() } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Tint.shared.color)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Resume").font(Theme.sm(.semibold)).foregroundStyle(Theme.ink2)
                                    Text(r.title).font(Theme.md(.medium)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(GlassTile(tint: nil, radius: 8))
                        }
                        .buttonStyle(PressableStyle())
                        .help("Paused in \(r.app)")
                    }
                    Spacer(minLength: 0)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 148, alignment: .top)
            }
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
                        if music.playing { Equalizer() }
                    }
                    Text(music.title.isEmpty ? "Not playing" : music.title)
                        .font(.system(size: 17, weight: .bold)).lineLimit(1)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                actionTile(.full, icon: "rectangle.inset.filled", title: "Full screen", sub: "Saved & copied", key: "⇧⌘3")
                actionTile(.area, icon: "rectangle.dashed", title: "Area", sub: "Drag a box", key: "⇧⌘4")
                actionTile(.window, icon: "macwindow", title: "Window", sub: "Click a window", key: nil)
                Button { Haptics.tick(); withAnimation(Motion.content) { recordMode.toggle() } } label: {
                    tileBody(icon: rec.isRecording ? "stop.circle.fill" : "record.circle", iconColor: Theme.red, title: "Record",
                             sub: recordMode ? "Hide options" : "\(rec.quality.label)\(rec.systemAudio ? " · sound" : "")\(rec.microphone ? " · mic" : "")",
                             key: nil, tint: recordMode || rec.isRecording ? Theme.red : nil)
                }
                .buttonStyle(TileStyle())
            }
            if recordMode {
                RecordPanel()
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(GlassTile(tint: nil, radius: 12))
                    .transition(.opacity)
            } else {
                shelf.transition(.opacity)
            }
        }
    }

    private func actionTile(_ m: CaptureMode, icon: String, title: String, sub: String, key: String?) -> some View {
        Button {
            Haptics.tick()
            mode = m
            state.setExpanded(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.capture(m) { toast = "Saved & copied" } }
        } label: {
            tileBody(icon: icon, iconColor: Tint.shared.color, title: title, sub: sub, key: key, tint: mode == m ? Tint.shared.color : nil)
        }
        .buttonStyle(TileStyle())
    }

    private func tileBody(icon: String, iconColor: Color, title: String, sub: String, key: String?, tint: Color?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(iconColor)
                Spacer()
                if let key {
                    Text(key).font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.ink3)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.ink3.opacity(0.5)))
                }
            }
            Spacer(minLength: 4)
            Text(title).font(Theme.md(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            Text(sub).font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 70, maxHeight: 70, alignment: .leading)
        .background(GlassTile(tint: tint, radius: 12))
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("RECENT · \(store.recent.count)  ·  DRAG INTO ANY APP")
                    .font(.system(size: 9.5, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.ink3)
                Spacer()
                if !toast.isEmpty { Text(toast).font(Theme.sm(.semibold)).foregroundStyle(Theme.green) }
                Button { NSWorkspace.shared.open(store.folder) } label: { Label("Open folder", systemImage: "folder") }
                    .buttonStyle(.plain).font(Theme.sm(.medium)).foregroundStyle(Theme.ink2)
            }
            if store.recent.isEmpty {
                Text("No screenshots yet. Click a tile above, or press ⇧⌘4.")
                    .font(Theme.md()).foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4])))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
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

    private var age: String {
        let d = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        let a = Relative.ago(d)
        return ScreenshotStore.shared.isOwn(url) ? a : "⇧⌘ · " + a
    }

    var body: some View {
        AsyncThumb(url: url)
            .frame(width: 124, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                if !hover {
                    Text(age).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.55)))
                        .padding(5)
                }
            }
            .overlay {
                if hover {
                    ZStack {
                        Color.black.opacity(0.45)
                        HStack(spacing: 5) {
                            thumbButton("doc.on.doc", "Copy") { ScreenshotStore.copy(url); onCopy() }
                            thumbButton("pencil", "Edit") { EditorWindow.show(url) }
                            thumbButton("trash", "Delete") { ScreenshotStore.shared.delete(url) }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.opacity)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(hover ? 0.3 : 0.12)))
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h }; QuickLook.shared.hovered = h ? url : (QuickLook.shared.hovered == url ? nil : QuickLook.shared.hovered) }
            .onTapGesture { QuickLook.shared.show(url, in: ScreenshotStore.shared.recent) }
            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
    }

    private func thumbButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.2)))
        }
        .buttonStyle(PressableStyle()).help(help)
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
                    HStack(spacing: 8) {
                        Text("\(vault.files.count) files").font(.system(size: 13, weight: .bold))
                        Text("· clears in \(Self.format(vault.remaining))")
                            .font(.system(size: 12)).foregroundStyle(Theme.orange)
                        Spacer()
                        if vault.files.count > 1 {
                            if selecting {
                                Button(allSelected ? "Deselect all" : "Select all") {
                                    selected = allSelected ? [] : Set(vault.files)
                                }
                                .buttonStyle(SecondaryButtonStyle())
                                if !selected.isEmpty {
                                    Button { deleteSelected() } label: { Label("Delete \(selected.count)", systemImage: "trash") }
                                        .buttonStyle(PillButtonStyle(fill: Theme.red.opacity(0.85), fg: .white, height: 26))
                                }
                                Button("Done") { selecting = false; selected = [] }
                                    .buttonStyle(SecondaryButtonStyle())
                            } else {
                                Button { selecting = true } label: { Label("Select", systemImage: "checkmark.circle") }
                                    .buttonStyle(SecondaryButtonStyle())
                            }
                        }
                        if !selecting {
                            Button("Clear now") { vault.clear() }.buttonStyle(PillButtonStyle(fg: Theme.red))
                        }
                    }
                    if vault.files.isEmpty {
                        Text("Drop files here")
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6])).foregroundStyle(.white.opacity(0.25)))
                    } else {
                        if selecting {
                            Text(selected.isEmpty ? "Tap files to select them" : "Drag any selected file to move all \(selected.count) at once")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.ink3)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(vault.files, id: \.self) { url in
                                    let isOn = selected.contains(url)
                                    VStack(spacing: 6) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                            .resizable().frame(width: 48, height: 48)
                                        Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(2)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(width: 96, height: 104)
                                    .glass(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isOn ? Theme.accent : .clear, lineWidth: 2))
                                    .overlay {
                                        // AppKit drag source: drags every selected file at once (SwiftUI's onDrag carries only one).
                                        FileDragSource(urls: { dragURLs(for: url) }, onTap: { tap(url) })
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        if selecting {
                                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundStyle(isOn ? Theme.accent : Theme.ink2)
                                                .padding(6).allowsHitTesting(false)
                                        } else {
                                            Button { vault.remove(url) } label: { Image(systemName: "xmark") }
                                                .buttonStyle(IconCircleStyle(size: 20)).padding(4)
                                        }
                                    }
                                    .onHover { h in QuickLook.shared.hovered = h ? url : (QuickLook.shared.hovered == url ? nil : QuickLook.shared.hovered) }
                                }
                            }
                        }
                    }
                }
                .onChange(of: vault.files) { _, files in
                    selected = selected.intersection(files)
                    if files.count < 2 { selecting = false; selected = [] }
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

    @State private var selecting = false
    @State private var selected: Set<URL> = []
    private var allSelected: Bool { !vault.files.isEmpty && selected.count == vault.files.count }

    private func tap(_ url: URL) {
        if selecting {
            if selected.contains(url) { selected.remove(url) } else { selected.insert(url) }
            Haptics.tick()
        } else {
            QuickLook.shared.show(url, in: vault.files)
        }
    }

    /// Dragging a selected file carries the whole selection; otherwise just that file.
    private func dragURLs(for url: URL) -> [URL] {
        if selecting, selected.contains(url) { return vault.files.filter { selected.contains($0) } }
        return [url]
    }

    private func deleteSelected() {
        for u in selected { vault.remove(u) }
        selected = []
        Feedback.play(.tap)
    }
}

/// Transparent AppKit view that starts a multi-file drag (Finder, Mail, browsers…) and reports plain clicks.
struct FileDragSource: NSViewRepresentable {
    var urls: () -> [URL]
    var onTap: () -> Void

    func makeNSView(context: Context) -> DragView { let v = DragView(); v.urls = urls; v.onTap = onTap; return v }
    func updateNSView(_ v: DragView, context: Context) { v.urls = urls; v.onTap = onTap }

    final class DragView: NSView, NSDraggingSource {
        var urls: () -> [URL] = { [] }
        var onTap: () -> Void = {}
        private var downAt: NSPoint?
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { downAt = e.locationInWindow; dragging = false }
        override func mouseDragged(with e: NSEvent) {
            guard let d = downAt, !dragging, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > 4 else { return }
            dragging = true
            let list = urls()
            guard !list.isEmpty else { return }
            let items: [NSDraggingItem] = list.enumerated().map { i, u in
                let item = NSDraggingItem(pasteboardWriter: u as NSURL)
                let icon = NSWorkspace.shared.icon(forFile: u.path)
                let off = CGFloat(min(i, 4)) * 6
                item.setDraggingFrame(NSRect(x: bounds.midX - 24 + off, y: bounds.midY - 24 - off, width: 48, height: 48), contents: icon)
                return item
            }
            beginDraggingSession(with: items, event: e, source: self)
        }
        override func mouseUp(with e: NSEvent) {
            if !dragging, downAt != nil { onTap() }
            downAt = nil; dragging = false
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? .copy : []
        }
    }
}

// MARK: - Controls

final class ControlsNav: ObservableObject {
    static let shared = ControlsNav()
    @Published var settings = false
}

struct ControlsTab: View {
    @ObservedObject var awake = KeepAwake.shared
    @ObservedObject var d = DisplayController.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject private var tint = Tint.shared
    @ObservedObject private var nav = ControlsNav.shared
    @State private var loginOn = SMAppService.mainApp.status == .enabled
    private var settings: Bool { nav.settings }

    var body: some View {
        Group { if settings { settingsPage } else { controls } }
            .onDisappear { nav.settings = false }
            .onAppear { loginOn = SMAppService.mainApp.status == .enabled }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top Bento Row: Displays (left) + Keep Awake with inline durations (right)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("DISPLAYS")
                            .font(.system(size: 9, weight: .semibold)).tracking(1.1)
                            .foregroundStyle(Theme.ink3)
                        Spacer()
                        if d.screens.count > 1 {
                            Button { Haptics.tick(); d.setMirrored(!d.mirrored) } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: d.mirrored ? "rectangle.on.rectangle" : "rectangle.split.2x1")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(d.mirrored ? "Mirroring" : "Extended · \(d.screens.count)")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(d.mirrored ? tint.color : Color.white.opacity(0.09)))
                                .foregroundStyle(d.mirrored ? tint.onAccent : Theme.ink)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    ForEach(d.screens) { scr in
                        GlassSlider(value: Binding(get: { d.brightness[scr.id] ?? 0.5 }, set: { d.setBrightness($0, for: scr.id) }),
                                    title: scr.name, detail: scr.builtIn ? nil : d.mode(for: scr))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(GlassTile(tint: nil, radius: 14))

                // Keep Awake Bento Card
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(awake.isOn ? Theme.orange : Color.white.opacity(0.09)))
                            .foregroundStyle(awake.isOn ? .black : Theme.ink2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Keep Awake").font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                            Text(awakeSubtitle).font(.system(size: 10.5)).foregroundStyle(Theme.ink2).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button {
                            Haptics.tick()
                            awake.isOn ? awake.disable() : awake.enable(minutes: nil)
                        } label: {
                            Text(awake.isOn ? "On" : "Off")
                                .font(.system(size: 10.5, weight: .bold))
                                .padding(.horizontal, 9).frame(height: 22)
                                .background(Capsule().fill(awake.isOn ? Theme.orange : Color.white.opacity(0.10)))
                                .foregroundStyle(awake.isOn ? .black : Theme.ink)
                        }
                        .buttonStyle(PressableStyle())
                    }
                    HStack(spacing: 5) {
                        ForEach([("30m", 30 as Int?), ("1h", 60), ("2h", 120), ("∞", nil)], id: \.0) { label, mins in
                            let active = awake.isOn && awake.selectedMinutes == mins
                            Button {
                                Haptics.tick()
                                awake.enable(minutes: mins)
                            } label: {
                                Text(label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(maxWidth: .infinity).frame(height: 26)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? Color.white : Color.white.opacity(0.07)))
                                    .foregroundStyle(active ? .black : Theme.ink2)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(10)
                .frame(width: 248, alignment: .topLeading)
                .background(GlassTile(tint: awake.isOn ? Theme.orange : nil, radius: 14))
            }

            // Bottom Quick Toggles + Settings Pill
            HStack(spacing: 8) {
                bentoToggle(icon: "moon.fill", title: "Night Shift", sub: d.nightShift ? "Warm" : "Off",
                            on: d.nightShift, accent: Theme.orange) { d.setNightShift(!d.nightShift) }
                bentoToggle(icon: "circle.lefthalf.filled", title: "Dark Mode", sub: d.darkMode ? "On" : "Light",
                            on: d.darkMode, accent: .white) { d.setDarkMode(!d.darkMode) }
                bentoToggle(icon: "arrow.up.right.circle.fill", title: "At Login", sub: loginOn ? "Auto-start" : "Manual",
                            on: loginOn, accent: Theme.green) { toggleLogin() }
                Button {
                    Haptics.tick()
                    withAnimation(Motion.morph) { nav.settings = true }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(updater.available != nil ? Theme.green : tint.color))
                            .foregroundStyle(.white)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Settings").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink)
                            Text(updater.available != nil ? "Update ready" : "v\(updater.version)")
                                .font(.system(size: 10.5)).foregroundStyle(updater.available != nil ? Theme.green : Theme.ink2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink3)
                    }
                    .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 46)
                    .background(GlassTile(tint: updater.available != nil ? Theme.green : tint.color, radius: 12))
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private var awakeSubtitle: String {
        guard awake.isOn else { return "Mac sleeps normally" }
        guard let m = awake.selectedMinutes else { return "Until turned off" }
        return m >= 60 ? "Active · \(m / 60)h" : "Active · \(m)m"
    }

    private func toggleLogin() {
        let next = !loginOn
        do {
            if next { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginOn = next
        } catch {
            loginOn = SMAppService.mainApp.status == .enabled
        }
    }

    private func bentoToggle(icon: String, title: String, sub: String, on: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? accent : Color.white.opacity(0.09)))
                    .foregroundStyle(on ? (accent.isLight ? .black : .white) : Theme.ink2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 46)
            .background(GlassTile(tint: on ? accent : nil, radius: 12))
        }
        .buttonStyle(PressableStyle())
    }

    private var settingsPage: some View {
        SettingsSidebarPage(back: { Haptics.tick(); withAnimation(Motion.morph) { nav.settings = false } })
    }
}

/// Settings, Bento Deck: full-width top pill bar + spacious content area (3-card AI grid, no cramped sidebar).
struct SettingsSidebarPage: View {
    var back: () -> Void
    enum Section: String, CaseIterable, Identifiable {
        case appearance = "Appearance", companion = "Companion", music = "Music", feedback = "Feedback", ai = "AI", updates = "Updates"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .appearance: return "circle.lefthalf.filled"
            case .companion: return "pawprint.fill"
            case .music: return "music.note"
            case .feedback: return "waveform"
            case .ai: return "sparkles"
            case .updates: return "arrow.triangle.2.circlepath"
            }
        }
        var color: Color {
            switch self {
            case .appearance: return Color(red: 0.37, green: 0.36, blue: 0.90)
            case .companion: return Color(red: 1.0, green: 0.62, blue: 0.04)
            case .music: return Color(red: 1.0, green: 0.22, blue: 0.37)
            case .feedback: return Color(red: 0.19, green: 0.82, blue: 0.35)
            case .ai: return Tint.antigravity
            case .updates: return Color(red: 0.04, green: 0.52, blue: 1.0)
            }
        }
    }
    @AppStorage("settingsSection") private var selectedRaw = Section.appearance.rawValue
    @AppStorage("agyPromptForTools") private var agyPromptForTools = false
    @State private var claudeInstalled = ClaudeHookInstaller.isInstalled
    @State private var codexInstalled = CodexSetup.isInstalled
    @State private var agyInstalled = AntigravitySetup.isInstalled
    @State private var aiError: String?
    private var selected: Section {
        if selectedRaw == "AI agents" { return .ai }
        return Section(rawValue: selectedRaw) ?? .appearance
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top Pill Bar
            HStack(spacing: 6) {
                Button(action: back) {
                    Label("Controls", systemImage: "chevron.left")
                }
                .buttonStyle(SecondaryButtonStyle())

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Section.allCases) { sec in
                            let on = sec == selected
                            Button {
                                Haptics.tick()
                                withAnimation(.easeInOut(duration: 0.15)) { selectedRaw = sec.rawValue }
                            } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(sec.color).frame(width: 6, height: 6)
                                    Text(sec.rawValue).font(.system(size: 11.5, weight: on ? .bold : .medium))
                                }
                                .padding(.horizontal, 10).frame(height: 26)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(on ? Color.white : Color.white.opacity(0.06)))
                                .foregroundStyle(on ? .black : Theme.ink2)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }

                Button { NSApp.terminate(nil) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "power").font(.system(size: 10, weight: .bold))
                        Text("Quit").font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 9).frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.red.opacity(0.16)))
                    .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.42))
                }
                .buttonStyle(PressableStyle())
                .help("Quit NotchIsland (⌘Q while the island is open)")
            }

            // Full-width Content Card
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    content(selected)
                }
                .padding(12)
                .id(selected)
                .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
        }
        .onAppear {
            claudeInstalled = ClaudeHookInstaller.isInstalled
            codexInstalled = CodexSetup.isInstalled
            agyInstalled = AntigravitySetup.isInstalled
        }
    }

    @ViewBuilder private func content(_ sec: Section) -> some View {
        switch sec {
        case .appearance:
            HStack {
                Text("Appearance").font(Theme.md(.semibold))
                Spacer()
                LoginToggle()
            }
            AppearanceRow()
        case .companion:
            VStack(alignment: .leading, spacing: 14) { CompanionRow(); AmbientRow() }
        case .music:
            MusicExtrasRow()
        case .feedback:
            HapticsRow(); FeedbackRow()
        case .ai:
            aiSection
        case .updates:
            UpdatesRow(); TourRow()
        }
    }

    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 3 Side-by-Side Agent Cards
            HStack(spacing: 8) {
                agentCard(
                    title: "Claude Code",
                    color: Tint.claude,
                    desc: "Hooks, Allow / Deny & 5h/7d plan limits.",
                    installed: claudeInstalled
                ) {
                    do {
                        if claudeInstalled { try ClaudeHookInstaller.uninstall() } else { try ClaudeHookInstaller.install() }
                        claudeInstalled = ClaudeHookInstaller.isInstalled; aiError = nil
                    } catch { aiError = error.localizedDescription }
                }
                agentCard(
                    title: "Codex CLI",
                    color: .white,
                    desc: "Hooks in ~/.codex & rate-limit rings.",
                    installed: codexInstalled
                ) {
                    do {
                        if codexInstalled { try CodexSetup.uninstall() } else { try CodexSetup.install() }
                        codexInstalled = CodexSetup.isInstalled; aiError = nil
                    } catch { aiError = error.localizedDescription }
                }
                agentCard(
                    title: "Antigravity",
                    color: Tint.antigravity,
                    desc: "Auto-mode questions, quotas & sessions.",
                    installed: agyInstalled
                ) {
                    do {
                        if agyInstalled { try AntigravitySetup.uninstall() } else { try AntigravitySetup.install() }
                        agyInstalled = AntigravitySetup.isInstalled; aiError = nil
                    } catch { aiError = error.localizedDescription }
                }
            }
            if let err = aiError {
                Text(err).font(.system(size: 11)).foregroundStyle(Theme.orange)
            }
            if agyInstalled {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Antigravity command & edit prompts").font(.system(size: 12, weight: .semibold))
                        Text("Off in Auto mode; unsandboxed commands still prompt in the island")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.ink3)
                    }
                    Spacer()
                    Toggle("", isOn: $agyPromptForTools).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.05)))
            }
            Divider().overlay(Theme.hairline)
            PlanLimitsRow()
            ApprovalLogRow()
            Divider().overlay(Theme.hairline)
            ReplyTestRow()
        }
    }

    private func agentCard(title: String, color: Color, desc: String, installed: Bool, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 12, weight: .bold)).foregroundStyle(color).lineLimit(1)
                Spacer(minLength: 4)
                Circle().fill(installed ? Theme.green : Color.white.opacity(0.22)).frame(width: 7, height: 7)
            }
            Text(desc).font(.system(size: 10.5)).foregroundStyle(Theme.ink2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Button(action: action) {
                Text(installed ? "Remove" : "Set Up")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(installed ? Color.white.opacity(0.09) : color))
                    .foregroundStyle(installed ? Theme.ink : (color.isLight ? .black : .white))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(GlassTile(tint: installed ? color : nil, radius: 12))
    }
}

/// Control Center style brightness bar: the fill is the value, drag anywhere.
struct GlassSlider: View {
    @Binding var value: Double
    var title: String
    var detail: String?
    @ObservedObject private var tint = Tint.shared
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                GlassTile(tint: nil, radius: 9)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [tint.color.opacity(0.55), Color.white.opacity(0.45)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(18, g.size.width * value))
                HStack(spacing: 7) {
                    Image(systemName: value < 0.3 ? "sun.min.fill" : "sun.max.fill").font(.system(size: 12, weight: .semibold))
                    Text(title).font(Theme.md(.semibold)).lineLimit(1)
                    Spacer()
                    if let detail { Text(detail).font(Theme.sm()).foregroundStyle(Theme.ink2) }
                    Text("\(Int(value * 100))%").font(Theme.sm(.semibold)).monospacedDigit().foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 10)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in value = min(max(v.location.x / g.size.width, 0), 1) })
        }
        .frame(height: 30)
    }
}

/// Control Center style toggle tile (tinted when on).
struct ToggleTile: View {
    let icon: String
    let title: String
    let sub: String
    let on: Bool
    let action: () -> Void
    @ObservedObject private var tint = Tint.shared
    var body: some View {
        Button { Haptics.tick(); action() } label: {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(on ? tint.color : Theme.ink2)
                Spacer(minLength: 4)
                Text(title).font(Theme.md(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(sub).font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 74, maxHeight: 74, alignment: .leading)
            .background(GlassTile(tint: on ? tint.color : nil, radius: 12))
        }
        .buttonStyle(TileStyle())
    }
}

/// Segmented control (design A): chip-coloured track, selected segment lifted.
struct SegmentedControl: View {
    let options: [String]
    let selected: Int
    let pick: (Int) -> Void
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                Button { Haptics.tick(); pick(i) } label: {
                    Text(options[i]).font(Theme.sm(.medium))
                        .foregroundStyle(i == selected ? Theme.ink : Theme.ink2)
                        .frame(maxWidth: .infinity).frame(height: 24)
                        .background {
                            if i == selected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.btnSec)
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.chip))
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selected)
    }
}

/// Compact "Open at login" label + switch for the Controls footer.
struct LoginToggle: View {
    @State private var on = SMAppService.mainApp.status == .enabled
    var body: some View {
        HStack(spacing: 8) {
            Text("Open at login").font(Theme.sm()).foregroundStyle(Theme.ink2)
            GlassSwitch(isOn: $on)
        }
        .onChange(of: on) { _, v in
            do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { on = SMAppService.mainApp.status == .enabled }
        }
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
    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.18)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? adaptive.color : Theme.btnSec)
                Circle().fill(isOn ? Color(white: 0.03) : .white).padding(2)
            }
            .frame(width: 34, height: 20)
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
    var tint: Color? = nil          // nil = adaptive accent
    let action: () -> Void
    @ObservedObject private var adaptive = Tint.shared
    private var accent: Color { tint ?? adaptive.color }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
                Text(title)
            }
            .font(Theme.md(.medium))
            .padding(.horizontal, 11).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? accent.opacity(0.85) : Theme.btnSec))
            .foregroundStyle(selected ? (accent.isLight ? .black : .white) : Theme.ink2)
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Notifications

struct NotificationsTab: View {
    @ObservedObject var store = NotificationStore.shared
    @State private var person: String? = nil      // photo strip selection (row id); nil = everyone
    @AppStorage("notifFilter") private var filter = 0            // 0 All, 1 People, 2 Apps
    @AppStorage("notifSeenAt") private var seenAt: Double = 0     // rows newer than this get the blue dot

    typealias Row = (id: String, group: NotificationGroup, key: String, items: [NotificationItem])

    /// One row per app + chat, newest first.
    private var rows: [Row] {
        var out: [Row] = []
        for g in store.groups {
            var order: [String] = []; var map: [String: [NotificationItem]] = [:]
            for n in g.items { if map[n.chatKey] == nil { order.append(n.chatKey) }; map[n.chatKey, default: []].append(n) }
            for k in order { out.append((g.bundle + "|" + k, g, k, map[k]!)) }
        }
        return out.sorted { ($0.items.first?.date ?? .distantPast) > ($1.items.first?.date ?? .distantPast) }
    }
    private var people: [Row] { rows.filter { NotificationStore.isPerson($0.group.bundle, $0.items) } }
    private var other: [Row] { rows.filter { !NotificationStore.isPerson($0.group.bundle, $0.items) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.needsAccess {
                Button { NotificationStore.openAccessSettings() } label: {
                    Label("Allow Full Disk Access to see every app's notifications", systemImage: "lock.fill").font(Theme.sm(.medium))
                }
                .buttonStyle(.plain).foregroundStyle(Tint.shared.color)
            }
            if let e = store.lastError {
                Label(e, systemImage: "exclamationmark.triangle.fill").font(Theme.sm(.medium)).foregroundStyle(Theme.orange)
                    .onTapGesture { store.lastError = nil }
            }
            filterBar
            let shown = filter == 0 ? rows : (filter == 1 ? people : other)
            if shown.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 20)).foregroundStyle(Theme.ink3)
                    Text(rows.isEmpty ? "You're all caught up" : "Nothing here").font(Theme.md()).foregroundStyle(Theme.ink2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let today = shown.filter { Calendar.current.isDateInToday($0.items.first?.date ?? .distantPast) }
                let earlier = shown.filter { !Calendar.current.isDateInToday($0.items.first?.date ?? .distantPast) }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        section("Today", today)
                        section("Earlier", earlier)
                    }
                }
            }
        }
        .onDisappear { seenAt = Date().timeIntervalSince1970 }
        .onChange(of: rows.map(\.id)) { _, ids in if let p = person, !ids.contains(p) { person = nil } }
    }

    /// N13: All / People / Apps, and Clear all.
    private var filterBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(Array(["All", "People", "Apps"].enumerated()), id: \.offset) { i, t in
                    Button { Haptics.tick(); withAnimation(Motion.content) { filter = i } } label: {
                        Text(t).font(.system(size: 11, weight: filter == i ? .semibold : .medium))
                            .foregroundStyle(filter == i ? Theme.ink : Theme.ink2)
                            .padding(.horizontal, 10).frame(height: 20)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(filter == i ? 0.14 : 0)))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
            Spacer()
            if !rows.isEmpty {
                Button { Haptics.tick(); withAnimation(Motion.content) { store.clearAll(); person = nil } } label: {
                    Text("Clear all").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ list: [Row]) -> some View {
        if !list.isEmpty {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink3)
                .padding(.leading, 8).padding(.top, 6).padding(.bottom, 2)
            ForEach(list, id: \.id) { r in
                FeedRow(group: r.group, key: r.key, items: r.items,
                        avatar: NotificationStore.isPerson(r.group.bundle, r.items), quiet: true,
                        unread: (r.items.first?.date.timeIntervalSince1970 ?? 0) > seenAt)
                    .padding(.horizontal, 6)
            }
        }
    }

    private func header(_ t: String, _ n: Int) -> some View {
        HStack {
            Text("\(t.uppercased()) · \(n)").font(.system(size: 9.5, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.ink3)
            Spacer()
            if t == "People" || people.isEmpty {
                Button { Haptics.tick(); withAnimation(Motion.content) { store.clearAll(); person = nil } } label: {
                    Label("Clear all", systemImage: "xmark.circle.fill").font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.ink2)
            }
        }
        .padding(.horizontal, 2)
    }

    /// Round photos of everyone with unread messages; tap one to see only their chat.
    private var photoStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                stripItem(id: nil, label: "All") {
                    ZStack {
                        Circle().fill(Color.white.opacity(0.1))
                        Image(systemName: "person.2.fill").font(.system(size: 15)).foregroundStyle(Theme.ink2)
                    }
                }
                ForEach(people.prefix(12), id: \.id) { r in
                    stripItem(id: r.id, label: Self.name(r)) {
                        PersonAvatar(items: r.items, bundle: r.group.bundle, name: Self.name(r), size: 44, badge: true)
                    }
                }
            }
            .padding(.horizontal, 2).padding(.vertical, 2)
        }
    }

    private func stripItem<C: View>(id: String?, label: String, @ViewBuilder _ c: () -> C) -> some View {
        let on = person == id
        return Button { Haptics.tick(); withAnimation(Motion.content) { person = on && id != nil ? nil : id } } label: {
            VStack(spacing: 4) {
                c()
                    .frame(width: 44, height: 44)
                    .padding(2.5)
                    .overlay(Circle().strokeBorder(
                        on ? AnyShapeStyle(Tint.shared.color)
                           : AnyShapeStyle(AngularGradient(colors: [Theme.green, Color(red: 0.3, green: 0.55, blue: 1), Theme.green], center: .center)),
                        lineWidth: on ? 2.5 : 2))
                Text(label).font(.system(size: 10, weight: on ? .bold : .medium)).foregroundStyle(on ? Theme.ink : Theme.ink2)
                    .lineLimit(1).frame(width: 58)
            }
        }
        .buttonStyle(PressableStyle())
    }

    static func name(_ r: Row) -> String { r.items.first?.title.isEmpty == false ? r.items.first!.title : r.key }
}

/// A person's photo (from the picture the app attached to the notification), else coloured initials; app badge on the corner.
struct PersonAvatar: View {
    let items: [NotificationItem]
    let bundle: String
    let name: String
    var size: CGFloat
    var badge = true
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let img = items.lazy.compactMap({ NotificationStore.image(at: $0.imagePath) }).first {
                    Image(nsImage: img).resizable().scaledToFill()
                } else {
                    ZStack {
                        Circle().fill(LinearGradient(colors: [color, color.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Text(initials).font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white)
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            if badge, let icon = AppIcons.icon(for: bundle) {
                Image(nsImage: icon).resizable().frame(width: size * 0.36, height: size * 0.36)
                    .background(Circle().fill(Color.black).padding(-1.5))
                    .offset(x: 2, y: 2)
            }
        }
    }
    private var initials: String {
        let parts = name.split(separator: " ").filter { $0.first?.isLetter == true }
        return String(parts.prefix(2).compactMap { $0.first }).uppercased().ifEmpty(String(name.prefix(1)))
    }
    private var color: Color {
        let palette: [Color] = [.pink, .purple, .blue, .teal, .orange, .green, .indigo, .mint]
        return palette[abs(name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % palette.count]
    }
}

private extension String { func ifEmpty(_ d: String) -> String { isEmpty ? d : self } }

/// "Other" (Mail, banks, apps): one compact line each; hover to clear.
struct OtherRow: View {
    let group: NotificationGroup
    let key: String
    let items: [NotificationItem]
    @ObservedObject var store = NotificationStore.shared
    @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let icon = AppIcons.icon(for: group.bundle) { Image(nsImage: icon).resizable() } else { RoundedRectangle(cornerRadius: 4).fill(Theme.btnSec) }
            }
            .frame(width: 18, height: 18)
            (Text(items[0].title.isEmpty ? group.appName : items[0].title).foregroundStyle(Theme.ink).fontWeight(.semibold)
             + Text("  " + (items[0].body.isEmpty ? items[0].subtitle : items[0].body)).foregroundStyle(Theme.ink2)
             + Text(items.count > 1 ? "  +\(items.count - 1)" : "").foregroundStyle(Theme.ink3))
                .font(.system(size: 11.5)).lineLimit(1)
            Spacer(minLength: 6)
            if hover {
                Button { Haptics.tick(); withAnimation(Motion.content) { store.clear(chat: key, in: group) } } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 18, height: 18)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.ink)
            } else {
                Text(Relative.ago(items[0].date)).font(.system(size: 10)).foregroundStyle(Theme.ink3)
            }
        }
        .frame(height: 24)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(hover ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { store.open(items[0]) }
        .onHover { hover = $0 }
        .contextMenu {
            Button("Open \(group.appName)") { store.open(items[0]) }
            Button("Clear all from \(group.appName)") { store.clear(group) }
        }
    }
}

/// Feed row: app icon, "App · chat", latest message (+N more), time; hover for Open / Clear; click to expand.
struct FeedRow: View {
    let group: NotificationGroup
    let key: String
    let items: [NotificationItem]
    var avatar = false
    var startOpen = false
    var quiet = false          // N13: small avatar, unread dot, count chip, white Reply
    var unread = false
    @ObservedObject var store = NotificationStore.shared
    @State private var open = false
    @State private var hover = false
    @State private var replying = false
    @State private var reply = ""
    @State private var sent: String?
    @FocusState private var focused: Bool

    private var name: String {
        if let g = items.first?.groupName, !g.isEmpty { return g }
        return items.first?.title.isEmpty == false ? items.first!.title : key
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: quiet && !open ? .center : .top, spacing: 10) {
                if quiet {
                    Circle().fill(Color(red: 0.04, green: 0.52, blue: 1)).frame(width: 6, height: 6).opacity(unread ? 1 : 0)
                }
                Group {
                    if avatar { PersonAvatar(items: items, bundle: group.bundle, name: name, size: quiet ? 28 : 34) }
                    else if let icon = AppIcons.icon(for: group.bundle) { Image(nsImage: icon).resizable() }
                    else { RoundedRectangle(cornerRadius: 7).fill(Theme.btnSec) }
                }
                .frame(width: quiet ? 28 : (avatar ? 34 : 30), height: quiet ? 28 : (avatar ? 34 : 30))
                .scaleEffect(hover && !quiet ? 1.08 : 1)
                .shadow(color: .black.opacity(hover && !quiet ? 0.35 : 0), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: quiet ? 1 : 2) {
                    HStack(spacing: 6) {
                        if quiet {
                            HStack(spacing: 5) {
                                Text(avatar || name == group.appName ? name : group.appName).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                if items.count > 1 {
                                    Text("\(items.count)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 5).frame(height: 15).background(Capsule().fill(Color.white.opacity(0.14)))
                                    Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Theme.ink3)
                                        .rotationEffect(.degrees(open ? 180 : 0))
                                }
                            }
                        } else {
                        (avatar ? (Text(name).foregroundStyle(Theme.ink) + Text(items.count > 1 ? "  \(items.count) new" : "").foregroundStyle(Theme.green).font(.system(size: 10.5, weight: .bold)))
                                : (Text(group.appName).foregroundStyle(Theme.ink2) + Text(" · ").foregroundStyle(Theme.ink3) + Text(name).foregroundStyle(Theme.ink)))
                            .font(Theme.md(.semibold)).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if let s = sent {
                            Text(s).font(Theme.sm(.semibold)).foregroundStyle(Theme.green).transition(.opacity)
                        } else if quiet && hover && !open {
                            Color.clear.frame(width: 1)   // buttons sit centred on the row (overlay below)
                        } else if hover || replying {
                            if !quiet { rowButton("Reply", "arrowshape.turn.up.left.fill") { withAnimation(Motion.content) { replying.toggle(); if replying { focused = true } } } }
                            rowButton("Open", nil, primary: quiet) { store.open(items[0]) }
                            rowButton(nil, "xmark") { Haptics.tick(); withAnimation(Motion.content) { store.clear(chat: key, in: group) } }
                                .help("Clear")
                        } else {
                            Text(ago(items[0].date)).font(Theme.sm()).foregroundStyle(Theme.ink3)
                        }
                    }
                    // Fixed height: the hover buttons replace the time without pushing the preview down.
                    .frame(height: 20)
                    if replying {
                        HStack(spacing: 6) {
                            TextField(ReplyService.canSendDirectly(items[0]) || group.bundle.lowercased().contains("whatsapp") ? "Reply to \(name)…" : "Reply to \(name) (opens \(group.appName))…", text: $reply)
                                .textFieldStyle(.plain).font(Theme.md(.regular)).focused($focused)
                                .onSubmit(send)
                            Button(action: send) {
                                Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).foregroundStyle(reply.isEmpty ? Theme.ink3 : Tint.shared.color)
                            }
                            .buttonStyle(.plain).disabled(reply.isEmpty)
                        }
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.3)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Tint.shared.color.opacity(0.5)))
                        .padding(.top, 4)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if quiet && !open {
                        // Latest few, in the order they arrived.
                        let g = items[0].glyph
                        HStack(spacing: 4) {
                            if let g { Image(systemName: g.symbol).font(.system(size: 10, weight: .semibold)) }
                            Text(g != nil ? items[0].glyphText
                                 : items.prefix(3).reversed().map { ($0.groupName.isEmpty ? "" : "\($0.title): ") + ($0.body.isEmpty ? $0.subtitle : $0.body) }.joined(separator: " · "))
                                .font(.system(size: 12)).lineLimit(1)
                        }
                        .foregroundStyle(g?.missed == true ? Color(red: 1, green: 0.36, blue: 0.37) : Theme.ink2)
                    } else if quiet {
                        // Expanded (E2): chat bubbles, oldest first; joined runs per sender, name above the first.
                        let older = Array(items.reversed())
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(older.enumerated()), id: \.element.id) { i, n in
                                let prevSame = i > 0 && older[i - 1].sender == n.sender
                                let nextSame = i < older.count - 1 && older[i + 1].sender == n.sender
                                if !n.sender.isEmpty, !n.body.isEmpty, !prevSame {
                                    Text(n.sender).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.ink2)
                                        .padding(.leading, 6).padding(.top, i == 0 ? 0 : 4)
                                }
                                ChatBubble(item: n, first: !prevSame, last: !nextSame)
                                    .onTapGesture { store.open(n) }
                            }
                            Text(older.last?.date ?? Date(), style: .time).font(.system(size: 10)).foregroundStyle(Theme.ink3).padding(.leading, 6)
                        }
                        .padding(.top, 4)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if !open {
                        (Text(items[0].body.isEmpty ? items[0].subtitle : items[0].body).foregroundStyle(Theme.ink2)
                         + Text(items.count > 1 ? "  +\(items.count - 1) more" : "").foregroundStyle(Theme.ink).fontWeight(.semibold))
                            .font(Theme.sm()).lineLimit(1)
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(items) { n in
                                HStack(alignment: .top) {
                                    Text(n.body.isEmpty ? n.subtitle : n.body).font(Theme.sm()).foregroundStyle(Theme.ink).lineLimit(3)
                                    Spacer(minLength: 6)
                                    Text(n.date, style: .time).font(.system(size: 10)).foregroundStyle(Theme.ink3)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture { store.open(n) }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
            // Collapsed quiet rows: Open and Clear centred vertically on the row's right edge.
            .overlay(alignment: .trailing) {
                if quiet && hover && !open && sent == nil {
                    HStack(spacing: 6) {
                        rowButton("Open", nil, primary: true) { store.open(items[0]) }
                        rowButton(nil, "xmark") { Haptics.tick(); withAnimation(Motion.content) { store.clear(chat: key, in: group) } }
                            .help("Clear")
                    }
                    .transition(.opacity)
                }
            }
        }
        .onAppear { if startOpen && items.count > 1 { open = true } }
        .padding(.vertical, quiet ? 6 : 8)
        .padding(.horizontal, quiet ? 8 : 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hover ? (quiet ? 0.055 : 0.07) : 0)))
        .padding(.horizontal, -6)
        .contentShape(Rectangle())
        .onTapGesture { if items.count > 1 { withAnimation(Motion.content) { open.toggle() } } else { store.open(items[0]) } }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .contextMenu {
            Button("Open \(group.appName)") { store.open(items[0]) }
            Button("Clear this chat") { store.clear(chat: key, in: group) }
            Button("Clear all from \(group.appName)") { store.clear(group) }
        }
    }

    /// Small 20pt-tall pill so hovering never changes the row's height.
    private func rowButton(_ title: String?, _ icon: String?, primary: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
                if let title { Text(title).font(.system(size: 10.5, weight: .semibold)) }
            }
            .padding(.horizontal, title == nil ? 6 : 9).frame(height: quiet ? 22 : 20)
            .foregroundStyle(primary ? Color.black : Theme.ink)
            .background(RoundedRectangle(cornerRadius: quiet ? 6 : 10, style: .continuous).fill(primary ? Color.white : Color.white.opacity(0.12)))
            .fixedSize()
        }
        .buttonStyle(PressableStyle())
        .transition(.opacity)
    }

    private func send() {
        let text = reply
        ReplyService.reply(to: items[0], text: text) { outcome in
            withAnimation(Motion.content) {
                switch outcome {
                case .sent: sent = "Sent to \(name) ✓"; reply = ""; replying = false; Feedback.play(.done)
                case .prefilled: sent = "Press Return in \(group.appName)"; reply = ""; replying = false
                case .copied: sent = "Copied, paste in \(group.appName)"; reply = ""; replying = false
                case .failed(let why): sent = nil; NotificationStore.shared.lastError = why; Feedback.play(.error)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withAnimation { sent = nil } }
        }
    }

    private func ago(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) && Date().timeIntervalSince(d) > 3 * 3600 ? d.formatted(date: .omitted, time: .shortened) : Relative.ago(d)
    }
}

/// An app section: "WhatsApp · 3" header, then one row per chat.
struct NotificationGroupView: View {
    let group: NotificationGroup
    let isOpen: Bool
    let toggle: () -> Void
    @ObservedObject var store = NotificationStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    if let icon = AppIcons.icon(for: group.bundle) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
                    Text("\(group.appName) · \(group.items.count)").font(Theme.sm(.semibold)).foregroundStyle(Theme.ink2)
                    Spacer()
                    Button { Haptics.tick(); withAnimation(Motion.content) { store.clear(group) } } label: {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.ink3).help("Clear \(group.appName)")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.ink3)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                ForEach(chats, id: \.key) { chat in
                    ChatGroupView(key: chat.key, items: chat.items, group: group)
                }
            }
        }
    }

    private var chats: [(key: String, items: [NotificationItem])] {
        var order: [String] = []
        var map: [String: [NotificationItem]] = [:]
        for n in group.items {
            if map[n.chatKey] == nil { order.append(n.chatKey) }
            map[n.chatKey, default: []].append(n)
        }
        return order.map { ($0, map[$0]!) }
    }
}

/// One chat row: avatar, name, latest message, time; tap to see every message.
struct ChatGroupView: View {
    let key: String
    let items: [NotificationItem]
    let group: NotificationGroup
    @State private var open = false
    @ObservedObject var store = NotificationStore.shared

    private var name: String {
        if let g = items.first?.groupName, !g.isEmpty { return g }
        return items.first?.title.isEmpty == false ? items.first!.title : key
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(Motion.content) { open.toggle() } } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(avatarColor.opacity(0.25))
                        Text(String(name.prefix(1)).uppercased()).font(Theme.sm(.bold)).foregroundStyle(avatarColor)
                    }
                    .frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(name).font(Theme.md(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            if items.count > 1 {
                                Text("\(items.count)").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.ink2)
                                    .padding(.horizontal, 5).frame(height: 14).background(Capsule().fill(Theme.btnSec))
                            }
                        }
                        Text(open ? (items.first?.subtitle.isEmpty == false ? items.first!.subtitle : "") : (items.first?.body ?? ""))
                            .font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(relative(items.first?.date ?? Date())).font(Theme.sm()).foregroundStyle(Theme.ink3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Open \(group.appName)") { if let n = items.first { store.open(n) } }
                Button("Clear this chat") { store.clear(chat: key, in: group) }
            }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { n in
                        HStack(alignment: .top) {
                            Text(n.body).font(Theme.sm()).foregroundStyle(Theme.ink).lineLimit(3)
                            Spacer(minLength: 6)
                            Text(n.date, style: .time).font(.system(size: 10)).foregroundStyle(Theme.ink3)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.open(n) }
                    }
                }
                .padding(.leading, 34)
            }
        }
    }

    private var avatarColor: Color {
        let palette: [Color] = [.orange, .pink, .purple, .blue, .teal, .green, .yellow]
        return palette[abs(name.hashValue) % palette.count]
    }
    private func relative(_ d: Date) -> String {
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 1 { return "now" }; if m < 60 { return "\(m)m" }
        let h = m / 60; if h < 24 { return "\(h)h" }
        return "\(h / 24)d"
    }
}

import ServiceManagement

/// "Open at login" via SMAppService (macOS 13+). Off by default.
struct LoginItemRow: View {
    @State private var on = SMAppService.mainApp.status == .enabled
    @State private var error: String?
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Open at login").font(.system(size: 13, weight: .bold))
                Text(error ?? "Start NotchIsland automatically when you log in")
                    .font(.system(size: 11)).foregroundStyle(error == nil ? Theme.secondary : Theme.orange)
            }
            Spacer()
            GlassSwitch(isOn: $on)
        }
        .onChange(of: on) { _, v in
            do {
                if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                error = nil
            } catch {
                self.error = error.localizedDescription
                on = SMAppService.mainApp.status == .enabled
            }
        }
    }
}

/// One message as a grey bubble sized to its text; stickers and photos show the picture when the app attached it.
struct ChatBubble: View {
    let item: NotificationItem
    var first = true
    var last = true
    var body: some View {
        let text = item.body.isEmpty ? item.subtitle : item.body
        Group {
            if let img = NotificationStore.image(at: item.mediaPath) {
                Image(nsImage: img).resizable().scaledToFit()
                    .frame(maxWidth: item.mediaKind == "sticker" ? 84 : 150, maxHeight: item.mediaKind == "sticker" ? 84 : 110)
                    .clipShape(RoundedRectangle(cornerRadius: item.mediaKind == "sticker" ? 0 : 12, style: .continuous))
            } else if let g = item.glyph {
                HStack(spacing: 5) {
                    Image(systemName: g.symbol).font(.system(size: 11, weight: .semibold))
                    Text(item.glyphText).font(.system(size: 12.5))
                }
                .foregroundStyle(g.missed ? Color(red: 1, green: 0.36, blue: 0.37) : Theme.ink2)
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(shape.fill(Color(white: 0.15)))
            } else {
                Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .background(shape.fill(Color(white: 0.15)))
            }
        }
        .frame(maxWidth: 420, alignment: .leading)
        .contentShape(Rectangle())
    }
    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: first ? 15 : 5, bottomLeadingRadius: last ? 15 : 5,
                               bottomTrailingRadius: 15, topTrailingRadius: 15, style: .continuous)
    }
    private func icon(_ k: String) -> String {
        switch k {
        case "sticker": return "face.smiling"
        case "photo": return "photo"
        case "gif": return "play.square"
        case "video": return "video"
        case "voice message", "audio": return "waveform"
        default: return "doc"
        }
    }
}
