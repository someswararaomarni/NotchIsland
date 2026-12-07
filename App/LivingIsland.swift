import SwiftUI

// MARK: - Routes and sizes

/// What the open island shows.
enum Route: Equatable {
    case now            // the song or the most important running task
    case hub            // all tools as live tiles
    case detail(Page)   // one tool, full size
}

/// The island's open size depends on what it shows (the shape morphs between them).
enum LivingLayout {
    static func size(route: Route, now: NowContent?) -> CGSize {
        switch route {
        case .now:
            switch now {
            case .activity(let a): return a.permissionPending || a.detail != nil ? CGSize(width: 500, height: 236) : CGSize(width: 480, height: 200)
            case .music: return CGSize(width: 600, height: 212)
            case nil: return hubSize
            }
        case .hub: return hubSize
        case .detail: return CGSize(width: 640, height: 268)
        }
    }
    static let hubSize = CGSize(width: 640, height: 262)
    static let max = CGSize(width: 640, height: 268)
}

enum NowContent: Equatable {
    case activity(LiveActivity)
    case music
}

extension IslandState {
    /// The "Now" content: focused or most important unfinished activity, else playing music.
    func nowContent(live: ActivityCenter, music: MusicController) -> NowContent? {
        if let id = focusedActivity, let a = live.activities.first(where: { $0.id == id }) { return .activity(a) }
        if let a = live.top, !a.finished { return .activity(a) }
        if !music.title.isEmpty { return .music }
        if let a = live.top { return .activity(a) }   // recently finished
        return nil
    }
}

// MARK: - Open island

struct LivingExpanded: View {
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var music = MusicController.shared
    var artNS: Namespace.ID
    @State private var appeared = false

    private var now: NowContent? { state.nowContent(live: live, music: music) }
    private var route: Route { state.route == .now && now == nil ? .hub : state.route }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(notchWidth: notchWidth, route: route, hasNow: now != nil)
                .frame(height: notchHeight)
            Group {
                switch route {
                case .now:
                    switch now {
                    case .activity(let a): ActivityCard(activity: a) { go(.hub) }
                    case .music: NowMusic(artNS: artNS)
                    case nil: Hub(go: go)
                    }
                case .hub: Hub(go: go)
                case .detail(.allTools): AllToolsPage(go: go)
                case .detail(let p): DetailPage(page: p)
                }
            }
            .id(routeKey)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)).combined(with: .offset(y: -6)),
                removal: .opacity.animation(.easeOut(duration: 0.12))))
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(appeared ? 1 : 0)
            .blur(radius: appeared ? 0 : 6)
            .offset(y: appeared ? 0 : -8)
        }
        .onAppear {
            withAnimation(Motion.content.delay(0.12)) { appeared = true }   // content after the shape lands
        }
        .onChange(of: state.nav?.1) { _, _ in
            guard let n = state.nav?.0 else { return }
            switch n {
            case .step(let d):
                if d > 0 { go(route == .hub ? (now != nil ? .now : .hub) : .hub) } else { go(now != nil ? .now : .hub) }
            case .jump(let i):
                let tiles = HubConfig.shared.visible
                if tiles.indices.contains(i) { go(.detail(tiles[i])) }
            }
        }
    }

    private var routeKey: String {
        switch route {
        case .now: return "now-" + (now.map { if case .activity(let a) = $0 { return a.id } else { return "music" } } ?? "")
        case .hub: return "hub"
        case .detail(let p): return "detail-\(p.name)"
        }
    }

    private func go(_ r: Route) {
        guard r != state.route else { return }
        Haptics.tick()
        withAnimation(Motion.morph) { state.route = r }
    }
}

/// The strip beside the notch: what's showing on the left, navigation on the right.
struct TopBar: View {
    var notchWidth: CGFloat
    var route: Route
    var hasNow: Bool
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if case .detail = route {
                    Button { withAnimation(Motion.morph) { state.route = .hub }; Haptics.tick() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .accessibilityLabel("Back")
                }
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    .contentTransition(.opacity)
                if live.activities.count > 1, route == .now {
                    Text("+\(live.activities.count - 1)").font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill(.white.opacity(0.12)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)

            Spacer().frame(width: notchWidth + 12)

            HStack(spacing: 6) {
                if route != .hub {
                    Button { withAnimation(Motion.morph) { state.route = .hub }; Haptics.tick() } label: {
                        Image(systemName: "square.grid.2x2.fill").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .help("All tools")
                } else if hasNow {
                    Button { withAnimation(Motion.morph) { state.route = .now }; Haptics.tick() } label: {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .help("Now")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 16)
        }
    }

    private var title: String {
        switch route {
        case .now: return "Now"
        case .hub: return "NotchIsland"
        case .detail(let p): return p.name
        }
    }
}

/// Icon-only button: no box, just a soft circle on hover/press.
struct PlainIconStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 0.85))
            .frame(width: 26, height: 26)
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.2 : (hover ? 0.12 : 0))))
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .onHover { hover = $0 }
            .contentShape(Circle())
    }
}

// MARK: - Now: music

struct NowMusic: View {
    var artNS: Namespace.ID
    @ObservedObject var music = MusicController.shared
    @ObservedObject private var tint = Tint.shared

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Artwork(url: music.artworkURL, size: 136, radius: 20, site: music.site)
                .matchedGeometryEffect(id: "art", in: artNS)
                .shadow(color: tint.color.opacity(0.35), radius: 18, y: 8)
                .scaleEffect(music.playing ? 1 : 0.94)
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: music.playing)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let icon = AppIcons.icon(for: music.sourceBundle) {
                        Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                    }
                    Text(music.app).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
                    Spacer()
                    if music.playing { Equalizer() }
                }
                Text(music.title).font(.system(size: 19, weight: .bold)).lineLimit(1).padding(.top, 4)
                Text(music.artist).font(.system(size: 14)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 6)
                SongProgress()
                HStack(spacing: 30) {
                    Spacer()
                    transport("backward.fill", 18) { music.command("previous track") }
                    transport(music.playing ? "pause.fill" : "play.fill", 28) { music.command("playpause") }
                    transport("forward.fill", 18) { music.command("next track") }
                    Spacer()
                }
                .padding(.top, 4)
                if music.isBrowser || music.system != nil { BrowserExtras().frame(maxWidth: .infinity) }
            }
        }
    }

    private func transport(_ icon: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            Image(systemName: icon).font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 16, height: size + 10)
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.white)
    }
}

// MARK: - Hub (pinned tiles) + All tools

/// Which tools are pinned to the Hub, in order (stored). Everything else lives in "All tools".
final class HubConfig: ObservableObject {
    static let shared = HubConfig()
    static let maxTiles = 8
    @Published private(set) var pinned: [Page]

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: "hubPinned") ?? []
        let all = Page.tools
        let restored = saved.compactMap { n in all.first { $0.name == n } }
        // New tools added in a later version show up pinned only if there's room.
        var p = restored.isEmpty ? Array(all.prefix(Self.maxTiles)) : restored
        if saved.isEmpty == false {
            for t in all where !p.contains(t) && !(UserDefaults.standard.stringArray(forKey: "hubKnown") ?? []).contains(t.name) {
                if p.count < Self.maxTiles { p.append(t) }
            }
        }
        pinned = p
        save()
    }

    var unpinned: [Page] { Page.tools.filter { !pinned.contains($0) } }
    /// Tiles shown: pinned ones; if anything is unpinned, the last slot is "All tools".
    var visible: [Page] {
        let room = unpinned.isEmpty ? Self.maxTiles : Self.maxTiles - 1
        return Array(pinned.prefix(room)) + (unpinned.isEmpty ? [] : [.allTools])
    }

    func pin(_ p: Page) { guard !pinned.contains(p) else { return }; pinned.append(p); save() }
    func unpin(_ p: Page) { pinned.removeAll { $0 == p }; save() }
    func move(_ p: Page, by d: Int) {
        guard let i = pinned.firstIndex(of: p) else { return }
        let j = min(max(i + d, 0), pinned.count - 1)
        pinned.swapAt(i, j); save()
    }
    private func save() {
        UserDefaults.standard.set(pinned.map(\.name), forKey: "hubPinned")
        UserDefaults.standard.set(Page.tools.map(\.name), forKey: "hubKnown")
    }
}

/// Live tile content for each tool.
struct ToolTile {
    let icon: String
    let color: Color
    let title: String
    let sub: String

    static func make(_ p: Page) -> ToolTile {
        let music = MusicController.shared, notes = NotificationStore.shared, cal = CalendarStore.shared
        let shots = ScreenshotStore.shared, vault = VaultStore.shared, clip = ClipboardHistory.shared
        let pomo = Pomodoro.shared, display = DisplayController.shared
        switch p {
        case .music:
            return ToolTile(icon: "music.note", color: Color(red: 1, green: 0.42, blue: 0.36), title: "Now playing",
                            sub: music.title.isEmpty ? "Nothing playing" : music.title)
        case .notifications:
            return ToolTile(icon: "bell.fill", color: Theme.red, title: "Notifications",
                            sub: notes.total == 0 ? "All clear" : "\(notes.total) new")
        case .calendar:
            let next = cal.events.first.map { "\($0.title ?? "") · \($0.startDate.formatted(date: .omitted, time: .shortened))" }
            return ToolTile(icon: "calendar", color: Color(red: 0.04, green: 0.52, blue: 1), title: "Calendar",
                            sub: !cal.calendarAccess ? "Tap to connect" : (next ?? "Nothing upcoming"))
        case .screenshots:
            return ToolTile(icon: "camera.viewfinder", color: Color(red: 0.35, green: 0.78, blue: 0.98), title: "Capture",
                            sub: shots.recent.isEmpty ? "Screenshot · Record" : "\(shots.recent.count) recent")
        case .vault:
            return ToolTile(icon: "tray.full.fill", color: Color(red: 0.39, green: 0.82, blue: 1), title: "Vault",
                            sub: vault.exists ? "\(vault.files.count) files · \(VaultTab.format(vault.remaining))" : "Drop files here")
        case .clipboard:
            return ToolTile(icon: "doc.on.clipboard.fill", color: Color(red: 0.75, green: 0.35, blue: 0.95), title: "Clipboard",
                            sub: clip.items.isEmpty ? "Copy something" : "\(clip.items.count) items")
        case .focus:
            let m = Int(pomo.remaining) / 60, s = Int(pomo.remaining) % 60
            return ToolTile(icon: "timer", color: Theme.green, title: "Focus",
                            sub: pomo.isActive ? "\(pomo.phase.rawValue) · \(String(format: "%d:%02d", m, s))" : "Start a session")
        case .controls:
            let b = display.screens.first(where: \.builtIn).map { Int((display.brightness[$0.id] ?? 0) * 100) }
            return ToolTile(icon: "sun.max.fill", color: Color(red: 1, green: 0.84, blue: 0.04), title: "Controls",
                            sub: b.map { "Brightness \($0)%" } ?? "Display · Keep awake")
        case .allTools:
            return ToolTile(icon: "square.grid.3x3.fill", color: .white, title: "All tools",
                            sub: "\(HubConfig.shared.unpinned.count) more")
        case .activity:
            return ToolTile(icon: "sparkle", color: .white, title: "", sub: "")
        }
    }
}

struct ToolTileView: View {
    let page: Page
    let index: Int
    let appeared: Bool
    var compact = false
    let open: () -> Void
    @ObservedObject var config = HubConfig.shared

    var body: some View {
        let t = ToolTile.make(page)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Circle().fill(t.color.opacity(0.2))
                    Image(systemName: t.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(t.color)
                }
                .frame(width: 30, height: 30)
                Spacer(minLength: 8)
                Text(t.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(t.sub).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: compact ? 80 : 92, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(TileStyle())
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 10)
        .animation(Motion.content.delay(0.04 * Double(index)), value: appeared)   // tiles cascade in
        .contextMenu {
            if page != .allTools {
                if config.pinned.contains(page) {
                    Button("Unpin from Hub") { withAnimation(Motion.content) { config.unpin(page) } }
                    Button("Move left") { withAnimation(Motion.content) { config.move(page, by: -1) } }
                    Button("Move right") { withAnimation(Motion.content) { config.move(page, by: 1) } }
                } else {
                    Button("Pin to Hub") { withAnimation(Motion.content) { config.pin(page) } }
                        .disabled(config.pinned.count >= HubConfig.maxTiles)
                }
            }
        }
    }
}

struct Hub: View {
    var go: (Route) -> Void
    @ObservedObject var config = HubConfig.shared
    // Observe sources so the live subtitles refresh.
    @ObservedObject var music = MusicController.shared
    @ObservedObject var notes = NotificationStore.shared
    @ObservedObject var cal = CalendarStore.shared
    @ObservedObject var pomo = Pomodoro.shared
    @ObservedObject var display = DisplayController.shared
    @State private var appeared = false

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(Array(config.visible.enumerated()), id: \.element) { i, p in
                ToolTileView(page: p, index: i, appeared: appeared) { go(.detail(p)) }
            }
        }
        .onAppear { appeared = true }
    }
}

/// Every tool, scrollable, with search. Right-click to pin / unpin.
struct AllToolsPage: View {
    var go: (Route) -> Void
    @ObservedObject var config = HubConfig.shared
    @State private var query = ""
    @State private var appeared = false

    private var results: [Page] {
        query.isEmpty ? Page.tools : Page.tools.filter { ToolTile.make($0).title.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                TextField("Search tools", text: $query).textFieldStyle(.plain).font(.system(size: 12))
                Text("Right-click a tile to pin it").font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(Array(results.enumerated()), id: \.element) { i, p in
                        ToolTileView(page: p, index: i, appeared: appeared, compact: true) { go(.detail(p)) }
                            .overlay(alignment: .topTrailing) {
                                if config.pinned.contains(p) {
                                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.secondary).padding(10)
                                }
                            }
                    }
                }
            }
        }
        .onAppear { appeared = true }
    }
}

// MARK: - Focus

struct FocusPage: View {
    @ObservedObject var p = Pomodoro.shared

    var body: some View {
        HStack(spacing: 22) {
            ProgressRing(progress: p.isActive ? progress : 0, color: Theme.green, size: 150, line: 10) {
                VStack(spacing: 2) {
                    Text(time).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(p.isActive ? p.phase.rawValue : "Ready").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(p.isActive ? "Round \(p.round) of 4" : "Focus session").font(.system(size: 18, weight: .bold))
                Text("5 min break after each round, 15 min after every 4th. You'll get a chime and a tap.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    ForEach(1...4, id: \.self) { i in
                        Capsule().fill(i < p.round || (i == p.round && p.isActive) ? Theme.green : Color.white.opacity(0.12))
                            .frame(width: 28, height: 5)
                    }
                }
                Spacer(minLength: 4)
                if p.isActive {
                    PomodoroButtons()
                } else {
                    HStack(spacing: 6) {
                        ForEach([15, 25, 50], id: \.self) { m in
                            Button { Haptics.tick(); p.start(minutes: m) } label: { Text("\(m) min") }
                                .buttonStyle(PillButtonStyle(fill: m == 25 ? Theme.green : Theme.cardHi, height: 32))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var progress: Double {
        let total = Double((p.phase == .focus ? p.focusMinutes : (p.phase == .short ? 5 : 15)) * 60)
        return total > 0 ? 1 - p.remaining / total : 0
    }
    private var time: String {
        let r = p.isActive ? p.remaining : Double(p.focusMinutes * 60)
        return String(format: "%d:%02d", Int(r) / 60, Int(r) % 60)
    }
}

/// Tile press: squeeze + brighten.
struct TileStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.08 : (hover ? 0.04 : 0))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
            .onHover { hover = $0 }
    }
}

// MARK: - Detail

struct DetailPage: View {
    let page: Page
    var body: some View {
        Group {
            switch page {
            case .music: MusicTab()
            case .notifications: NotificationsTab()
            case .calendar: CalendarTab()
            case .screenshots: ScreenshotsTab()
            case .vault: VaultTab()
            case .clipboard: ClipboardTab()
            case .controls: ControlsTab()
            case .focus: FocusPage()
            case .allTools: EmptyView()   // handled by LivingExpanded
            case .activity: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
