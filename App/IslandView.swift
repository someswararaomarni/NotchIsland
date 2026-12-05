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
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 28)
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

// MARK: - Root

struct IslandView: View {
    let geometry: NotchGeometry
    @EnvironmentObject var state: IslandState
    @State private var collapseWork: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var size: CGSize {
        state.expanded ? NotchGeometry.expandedSize
                       : CGSize(width: geometry.collapsedSize.width, height: geometry.notchHeight)
    }

    private var island: some View {
        ZStack(alignment: .top) {
            if state.expanded {
                ExpandedView()
                    .padding(.top, geometry.notchHeight + 4)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                CompactView(notchWidth: geometry.notchWidth)
                    .frame(height: geometry.notchHeight)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 30 : 10,
                                          bottomTrailingRadius: state.expanded ? 30 : 10,
                                          style: .continuous))
        .shadow(color: .black.opacity(state.expanded ? 0.45 : 0), radius: 18, y: 8)
        .foregroundStyle(.white)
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

    var body: some View {
        HStack(spacing: 0) {
            HStack {
                if music.playing {
                    Artwork(url: music.artworkURL, size: 20, radius: 5)
                } else if awake.isOn {
                    Image(systemName: "cup.and.saucer.fill").foregroundStyle(Theme.orange)
                }
            }
            .frame(width: 60)
            Spacer().frame(width: notchWidth)
            HStack {
                if music.playing { Equalizer() }
                else if vault.exists { Image(systemName: "tray.full.fill").foregroundStyle(Theme.accent) }
            }
            .frame(width: 60)
        }
        .font(.system(size: 12, weight: .semibold))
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

    var body: some View {
        Group {
            if let f = state.focused {
                VStack(spacing: 10) {
                    HStack {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { state.focused = nil }
                        } label: { Label("All", systemImage: "chevron.left") }
                        .buttonStyle(PillButtonStyle())
                        Text(f.rawValue).font(.system(size: 14, weight: .bold))
                        Spacer()
                    }
                    detail(f).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .transition(.opacity)
            } else {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        Quadrant(.music, "music.note") { MusicMini() }
                        Quadrant(.screenshots, "camera.viewfinder") { ShotsMini() }
                    }
                    GridRow {
                        Quadrant(.vault, "tray.full") { VaultMini() }
                        Quadrant(.controls, "slider.horizontal.3") { ControlsMini() }
                    }
                }
                .transition(.opacity)
            }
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

/// One of the four cards in the grid. The ⤢ button opens the full view.
struct Quadrant<Content: View>: View {
    @EnvironmentObject var state: IslandState
    let tab: IslandTab
    let icon: String
    @ViewBuilder let content: Content

    init(_ tab: IslandTab, _ icon: String, @ViewBuilder content: () -> Content) {
        self.tab = tab; self.icon = icon; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(tab.rawValue.uppercased()).kerning(0.6)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { state.focused = tab }
                } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(IconCircleStyle(size: 22))
                .help("Open \(tab.rawValue)")
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.secondary)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Grid cards

struct MusicMini: View {
    @ObservedObject var music = MusicController.shared
    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: music.artworkURL, size: 72, radius: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(music.title.isEmpty ? "Nothing playing" : music.title)
                    .font(.system(size: 14, weight: .bold)).lineLimit(1)
                Text(music.artist.isEmpty ? (music.app.isEmpty ? "Music or Spotify" : music.app) : music.artist)
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    Button { music.command("previous track") } label: { Image(systemName: "backward.fill") }
                        .buttonStyle(IconCircleStyle(size: 30))
                    Button { music.command("playpause") } label: {
                        Image(systemName: music.playing ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(IconCircleStyle(size: 36, primary: true))
                    Button { music.command("next track") } label: { Image(systemName: "forward.fill") }
                        .buttonStyle(IconCircleStyle(size: 30))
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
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
                            .frame(width: 66, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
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
        .buttonStyle(PillButtonStyle())
    }
}

struct VaultMini: View {
    @ObservedObject var vault = VaultStore.shared
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 4) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 20))
                    .foregroundStyle(Theme.accent)
                Text("Drop files").font(.system(size: 11, weight: .semibold))
            }
            .frame(width: 92).frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                .foregroundStyle(targeted ? Theme.accent : .white.opacity(0.25)))
            VStack(alignment: .leading, spacing: 4) {
                if vault.exists {
                    Text("\(vault.files.count) files").font(.system(size: 14, weight: .bold))
                    Text("Clears in \(VaultTab.format(vault.remaining))")
                        .font(.system(size: 11)).foregroundStyle(Theme.orange)
                    HStack(spacing: -10) {
                        ForEach(vault.files.prefix(5), id: \.self) { url in
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().frame(width: 30, height: 30)
                                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                        }
                    }
                } else {
                    Text("Temp vault").font(.system(size: 14, weight: .bold))
                    Text("Files auto-delete after 24h").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    Button("Create") { vault.create() }.buttonStyle(PillButtonStyle(fill: Theme.accent, fg: .black))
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
                    .frame(width: 32, height: 32)
                    .background(awake.isOn ? Theme.orange : Theme.cardHi, in: Circle())
                    .foregroundStyle(awake.isOn ? .black : .white)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Keep awake").font(.system(size: 13, weight: .bold))
                    Text(awake.isOn ? "On" : "Off").font(.system(size: 11))
                        .foregroundStyle(awake.isOn ? Theme.green : Theme.secondary)
                }
            }
            HStack(spacing: 6) {
                Button("Off") { awake.disable() }.buttonStyle(PillButtonStyle())
                Button("1 hour") { awake.enable(minutes: 60) }.buttonStyle(PillButtonStyle())
                Button("Until off") { awake.enable(minutes: nil) }.buttonStyle(PillButtonStyle())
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
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            Spacer()
            Text("Display, video, sounds & haptics arrive in phase 3.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var status: String {
        guard let u = awake.until else { return "Off" }
        if u == .distantFuture { return "On until you turn it off" }
        return "On until \(u.formatted(date: .omitted, time: .shortened))"
    }
}
