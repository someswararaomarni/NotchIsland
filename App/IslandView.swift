import SwiftUI
import UniformTypeIdentifiers

// MARK: - Design tokens (match the approved canvas)

enum Theme {
    static let card = Color.white.opacity(0.08)
    static let cardHi = Color.white.opacity(0.16)
    static let secondary = Color.white.opacity(0.55)
    static let accent = Color(red: 0.39, green: 0.82, blue: 1.0)      // #64d2ff
    static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.04)
}

struct PillButtonStyle: ButtonStyle {
    var fill: Color = Theme.card
    var fg: Color = .white
    var height: CGFloat = 28
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height < 26 ? 11 : 12, weight: .semibold))
            .padding(.horizontal, height < 26 ? 9 : 12).frame(height: height)
            .background(fill.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
            .foregroundStyle(fg)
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
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .contentShape(Circle())
    }
}

// MARK: - Glass

extension View {
    /// Frosted card: translucent fill + hairline border (Apple-native style).
    func glass(_ radius: CGFloat = 16, fill: Double = 0.07) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(fill))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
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
    @State private var collapseWork: DispatchWorkItem?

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
            let base = NotchGeometry.expandedSize
            return CGSize(width: base.width, height: base.height + (live.activities.isEmpty ? 0 : Self.liveStripHeight))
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
                RadialGradient(colors: [glow.opacity(0.35), .clear], center: .top, startRadius: 0, endRadius: 320)
                    .allowsHitTesting(false)
                ExpandedView()
                    .padding(.top, geometry.notchHeight + 2)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                CompactView(notchWidth: geometry.notchWidth)
                    .frame(height: geometry.notchHeight)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 26 : 12,
                                          bottomTrailingRadius: state.expanded ? 26 : 12,
                                          style: .continuous))
        .overlay(
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous)
                .strokeBorder(Theme.orange.opacity(!state.expanded && live.top?.needsInput == true ? 0.8 : 0), lineWidth: 1)
        )
        .shadow(color: state.expanded ? .black.opacity(0.5) : glow.opacity(live.top?.needsInput == true ? 0.6 : 0),
                radius: 18, y: 8)
        .foregroundStyle(.white)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: size)
        .onHover { inside in
            collapseWork?.cancel()
            if inside {
                state.setExpanded(true)
            } else {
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
                    Text(a.needsInput ? "Needs you" : shortStatus(a))
                        .foregroundStyle(a.needsInput ? Theme.orange : .white)
                        .lineLimit(1)
                } else if music.playing {
                    Artwork(url: music.artworkURL, size: 20, radius: 5)
                } else if awake.isOn {
                    Image(systemName: "cup.and.saucer.fill").foregroundStyle(Theme.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 10)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
        }
        .font(.system(size: 11, weight: .semibold))
    }

    private func shortStatus(_ a: LiveActivity) -> String {
        if a.finished { return "Done" }
        if let p = a.progress { return "\(Int(p * 100))%" }
        let done = a.steps.filter { $0.state == .done }.count
        return a.steps.isEmpty ? "Working" : "\(done)/\(a.steps.count)"
    }
}

/// Small ring with the activity's icon inside.
struct ActivityGlyph: View {
    let activity: LiveActivity
    var size: CGFloat
    var body: some View {
        ProgressRing(progress: activity.finished ? 1 : activity.progress, color: activity.color,
                     size: size, line: max(2, size / 9)) {
            Image(systemName: activity.finished ? "checkmark" : activity.icon)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(activity.color)
        }
    }
}

struct Equalizer: View {
    @State private var phase = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4) { i in
                Capsule().fill(Theme.green)
                    .frame(width: 3, height: phase ? [10, 14, 7, 12][i] : [5, 8, 12, 6][i])
            }
        }
        .frame(height: 14)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { phase = true }
        }
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared

    private let spring = Animation.spring(response: 0.32, dampingFraction: 0.85)

    var body: some View {
        VStack(spacing: 8) {
            if !live.activities.isEmpty { LiveStrip() }
            Group {
                if let id = state.focusedActivity, let a = live.activities.first(where: { $0.id == id }) {
                    ActivityCard(activity: a) { withAnimation(spring) { state.focusedActivity = nil } }
                } else if let f = state.focused {
                    VStack(spacing: 8) {
                        HStack {
                            Button { withAnimation(spring) { state.focused = nil } } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(IconCircleStyle(size: 24))
                            Text(f.rawValue).font(.system(size: 13, weight: .bold))
                            Spacer()
                        }
                        detail(f).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                } else {
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            Quadrant(.music) { MusicMini() }
                            Quadrant(.screenshots) { ShotsMini() }
                        }
                        GridRow {
                            Quadrant(.vault) { VaultMini() }
                            Quadrant(.controls) { ControlsMini() }
                        }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private func detail(_ t: IslandTab) -> some View {
        switch t {
        case .music: MusicTab()
        case .screenshots: ScreenshotsTab()
        case .vault: VaultTab()
        case .controls: ControlsTab()
        }
    }
}

// MARK: - Live strip + activity card

struct LiveStrip: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(live.sorted) { a in
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                            state.focusedActivity = state.focusedActivity == a.id ? nil : a.id
                        }
                    } label: {
                        HStack(spacing: 7) {
                            ActivityGlyph(activity: a, size: 22)
                            Text(a.needsInput ? "\(a.title) needs you" : a.title).lineLimit(1)
                            if a.needsInput {
                                Circle().fill(Theme.red).frame(width: 6, height: 6).shadow(color: Theme.red, radius: 3)
                            }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.leading, 5).padding(.trailing, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.white.opacity(state.focusedActivity == a.id ? 0.16 : 0.07)))
                        .overlay(Capsule().strokeBorder(a.needsInput ? Theme.red.opacity(0.6) : .white.opacity(0.09)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .frame(height: 30)
    }
}

struct ActivityCard: View {
    let activity: LiveActivity
    var onBack: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            ProgressRing(progress: activity.finished ? 1 : (activity.progress ?? stepProgress),
                         color: activity.color, size: 92, line: 7) {
                VStack(spacing: 0) {
                    Text(centerText).font(.system(size: 20, weight: .bold)).monospacedDigit()
                    Text(centerLabel).font(.system(size: 9)).foregroundStyle(Theme.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(activity.title).font(.system(size: 14, weight: .bold))
                    Text(activity.subtitle).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(status.0)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(status.1.opacity(0.18), in: Capsule())
                        .foregroundStyle(status.1)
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
                    if let bundle = activity.appBundleID {
                        Button(activity.needsInput ? "Answer in terminal" : "Open") { focus(bundle) }
                            .buttonStyle(PillButtonStyle(fill: activity.needsInput ? .white : Theme.cardHi,
                                                         fg: activity.needsInput ? .black : .white, height: 26))
                    }
                    Button("Dismiss") { ActivityCenter.shared.remove(activity.id); onBack() }
                        .buttonStyle(PillButtonStyle(height: 26))
                    Spacer()
                    Button(action: onBack) { Image(systemName: "chevron.left") }
                        .buttonStyle(IconCircleStyle(size: 26))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RadialGradient(colors: [activity.color.opacity(0.25), .clear], center: .topTrailing, startRadius: 0, endRadius: 220)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        )
        .glass(18)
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
    private var centerLabel: String { activity.progress != nil ? "done" : "steps" }
    private var status: (String, Color) {
        if activity.needsInput { return ("Waiting for you", Theme.red) }
        if activity.finished { return ("Finished", Theme.green) }
        return ("Running", Theme.green)
    }
    private func focus(_ bundle: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.activate()
    }
}

/// One of the four cards in the grid. The ⤢ button opens the full view.
struct Quadrant<Content: View>: View {
    @EnvironmentObject var state: IslandState
    let tab: IslandTab
    @ViewBuilder let content: Content

    init(_ tab: IslandTab, @ViewBuilder content: () -> Content) {
        self.tab = tab; self.content = content()
    }

    var body: some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .glass(16)
            .overlay(alignment: .topTrailing) {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { state.focused = tab }
                } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 8, weight: .bold)) }
                .buttonStyle(IconCircleStyle(size: 18))
                .help("Open \(tab.rawValue)")
                .padding(6)
            }
    }
}

// MARK: - Grid cards

struct MusicMini: View {
    @ObservedObject var music = MusicController.shared
    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: music.artworkURL, size: 60, radius: 10)
                .shadow(color: Color(red: 0.86, green: 0.35, blue: 0.31).opacity(music.playing ? 0.5 : 0.25), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(music.title.isEmpty ? "Nothing playing" : music.title)
                    .font(.system(size: 13, weight: .bold)).lineLimit(1).padding(.trailing, 18)
                Text(music.artist.isEmpty ? (music.app.isEmpty ? "Music or Spotify" : music.app) : music.artist)
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 2)
                HStack(spacing: 6) {
                    Button { music.command("previous track") } label: { Image(systemName: "backward.fill") }
                        .buttonStyle(IconCircleStyle(size: 24))
                    Button { music.command("playpause") } label: {
                        Image(systemName: music.playing ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(IconCircleStyle(size: 30, primary: true))
                    Button { music.command("next track") } label: { Image(systemName: "forward.fill") }
                        .buttonStyle(IconCircleStyle(size: 24))
                    if music.playing { Equalizer() }
                }
            }
        }
    }
}

struct ShotsMini: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var store = ScreenshotStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                shot(.full, "rectangle.inset.filled")
                shot(.area, "rectangle.dashed")
                shot(.window, "macwindow")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if store.recent.isEmpty {
                        Text("No screenshots yet").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    }
                    ForEach(store.recent.prefix(8), id: \.self) { url in
                        AsyncThumb(url: url)
                            .frame(width: 50, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                            .onTapGesture { ScreenshotStore.copy(url) }
                            .help("Drag into an app, or click to copy")
                    }
                }
            }
        }
    }

    private func shot(_ m: CaptureMode, _ icon: String) -> some View {
        Button {
            state.setExpanded(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.capture(m) }
        } label: { Label(m == .area ? "Area" : m == .full ? "Full" : "Window", systemImage: icon) }
        .buttonStyle(PillButtonStyle(height: 24))
    }
}

struct VaultMini: View {
    @ObservedObject var vault = VaultStore.shared
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 4) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 15))
                    .foregroundStyle(Theme.accent)
                Text("Drop").font(.system(size: 10, weight: .semibold))
            }
            .frame(width: 58).frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                .foregroundStyle(targeted ? Theme.accent : .white.opacity(0.25)))
            VStack(alignment: .leading, spacing: 4) {
                if vault.exists {
                    Text("\(vault.files.count) files").font(.system(size: 13, weight: .bold))
                    Text("Clears in \(VaultTab.format(vault.remaining))")
                        .font(.system(size: 11)).foregroundStyle(Theme.orange)
                    HStack(spacing: -10) {
                        ForEach(vault.files.prefix(5), id: \.self) { url in
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().frame(width: 24, height: 24)
                                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                        }
                    }
                } else {
                    Text("Temp vault").font(.system(size: 13, weight: .bold))
                    Text("Auto-deletes after 24h").font(.system(size: 10)).foregroundStyle(Theme.secondary)
                    Button("Create") { vault.create() }.buttonStyle(PillButtonStyle(fill: Theme.accent, fg: .black, height: 22))
                }
            }
            Spacer(minLength: 0)
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { vault.add([url]) } }
                }
            }
            return true
        }
    }
}

struct ControlsMini: View {
    @ObservedObject var awake = KeepAwake.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 11))
                    .frame(width: 26, height: 26)
                    .background(awake.isOn ? Theme.orange : Theme.cardHi, in: Circle())
                    .foregroundStyle(awake.isOn ? .black : .white)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Keep awake").font(.system(size: 13, weight: .bold))
                    Text(awake.isOn ? "On" : "Off").font(.system(size: 11))
                        .foregroundStyle(awake.isOn ? Theme.green : Theme.secondary)
                }
            }
            HStack(spacing: 6) {
                Button("Off") { awake.disable() }.buttonStyle(PillButtonStyle(height: 24))
                Button("1 hour") { awake.enable(minutes: 60) }.buttonStyle(PillButtonStyle(height: 24))
                Button("Until off") { awake.enable(minutes: nil) }.buttonStyle(PillButtonStyle(height: 24))
            }
        }
    }
}

// MARK: - Music

struct Artwork: View {
    let url: URL?
    var size: CGFloat
    var radius: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.82, green: 0.35, blue: 0.29), Color(red: 0.36, green: 0.2, blue: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let url {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct MusicTab: View {
    @ObservedObject var music = MusicController.shared

    var body: some View {
        if music.app.isEmpty {
            HStack(spacing: 16) {
                Artwork(url: nil, size: 96, radius: 16)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nothing playing").font(.system(size: 18, weight: .bold))
                    Text("Start a song in Music or Spotify.").foregroundStyle(Theme.secondary)
                    HStack {
                        Button("Open Music") { open("com.apple.Music") }.buttonStyle(PillButtonStyle())
                        Button("Open Spotify") { open("com.spotify.client") }.buttonStyle(PillButtonStyle())
                    }
                }
                Spacer()
            }
            .frame(maxHeight: .infinity)
        } else {
            HStack(spacing: 18) {
                Artwork(url: music.artworkURL, size: 112, radius: 18)
                VStack(alignment: .leading, spacing: 4) {
                    Text(music.app.uppercased())
                        .font(.system(size: 10, weight: .semibold)).kerning(0.8)
                        .foregroundStyle(Theme.secondary)
                    Text(music.title.isEmpty ? "Not playing" : music.title)
                        .font(.system(size: 18, weight: .bold)).lineLimit(1)
                    Text(music.artist).font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: 14) {
                        Button { music.command("previous track") } label: { Image(systemName: "backward.fill") }
                            .buttonStyle(IconCircleStyle())
                        Button { music.command("playpause") } label: {
                            Image(systemName: music.playing ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(IconCircleStyle(size: 48, primary: true))
                        Button { music.command("next track") } label: { Image(systemName: "forward.fill") }
                            .buttonStyle(IconCircleStyle())
                        Spacer()
                        if music.playing { Equalizer() }
                    }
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

// MARK: - Screenshots

struct ScreenshotsTab: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var store = ScreenshotStore.shared
    @State private var mode: CaptureMode = .area
    @State private var toast = ""

    private func icon(_ m: CaptureMode) -> String {
        switch m {
        case .full: return "rectangle.inset.filled"
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                .buttonStyle(PillButtonStyle(fill: Theme.accent, fg: .black))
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
            .frame(width: 136, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .bottom) {
                if hover {
                    HStack(spacing: 4) {
                        Button("Copy") { ScreenshotStore.copy(url); onCopy() }
                        Button("Open") { NSWorkspace.shared.open(url) }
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
                    Button("Create vault") { vault.create() }.buttonStyle(PillButtonStyle(fill: Theme.accent, fg: .black))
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 18))
                    .frame(width: 40, height: 40)
                    .background(awake.isOn ? Theme.orange : Theme.card, in: Circle())
                    .foregroundStyle(awake.isOn ? .black : .white)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep awake").font(.system(size: 14, weight: .bold))
                    Text(status).font(.system(size: 12)).foregroundStyle(awake.isOn ? Theme.green : Theme.secondary)
                }
                Spacer()
            }
            HStack(spacing: 6) {
                Button("Off") { awake.disable() }
                    .buttonStyle(PillButtonStyle(fill: awake.isOn ? Theme.card : Theme.cardHi))
                ForEach(options, id: \.0) { opt in
                    Button(opt.0) { awake.enable(minutes: opt.1) }.buttonStyle(PillButtonStyle())
                }
            }
            Divider().overlay(Color.white.opacity(0.1))
            ClaudeSetupRow()
            Spacer()
            Text("Display, video, sounds & haptics arrive in phase 3.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
        }
        .padding(14)
        .glass(16)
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
