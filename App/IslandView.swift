import SwiftUI
import UniformTypeIdentifiers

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
    }

    private var island: some View {
        ZStack(alignment: .top) {
            if state.expanded {
                ExpandedView()
                    .padding(.top, geometry.notchHeight + 6)
                    .padding([.horizontal, .bottom], 22)
                    .transition(.opacity)
            } else {
                CompactView(notchWidth: geometry.notchWidth)
                    .frame(height: geometry.notchHeight)
            }
        }
        .frame(width: state.expanded ? NotchGeometry.expandedSize.width : geometry.collapsedSize.width,
               height: state.expanded ? NotchGeometry.expandedSize.height : geometry.notchHeight,
               alignment: .top)
        .background(Color.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 36 : 12,
                                          bottomTrailingRadius: state.expanded ? 36 : 12))
        .foregroundStyle(.white)
        .onHover { inside in
            collapseWork?.cancel()
            if inside {
                state.setExpanded(true)
            } else {
                // Small delay so moving the pointer across the edge doesn't flicker.
                let work = DispatchWorkItem { state.setExpanded(false) }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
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
            HStack(spacing: 6) {
                if music.playing { Image(systemName: "waveform").foregroundStyle(.green) }
                else if awake.isOn { Image(systemName: "cup.and.saucer.fill").foregroundStyle(.orange) }
            }
            .frame(width: 60)
            Spacer().frame(width: notchWidth)
            HStack(spacing: 6) {
                if vault.exists { Image(systemName: "tray.full.fill").foregroundStyle(.cyan) }
            }
            .frame(width: 60)
        }
        .font(.system(size: 13, weight: .semibold))
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @EnvironmentObject var state: IslandState

    var body: some View {
        VStack(spacing: 14) {
            Picker("", selection: $state.tab) {
                ForEach(IslandTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch state.tab {
                case .music: MusicTab()
                case .screenshots: ScreenshotsTab()
                case .vault: VaultTab()
                case .controls: ControlsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

struct MusicTab: View {
    @ObservedObject var music = MusicController.shared

    var body: some View {
        if music.app.isEmpty {
            Text("Open Music or Spotify to see what's playing.").foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                Text(music.app.uppercased()).font(.caption).foregroundStyle(.secondary)
                Text(music.title.isEmpty ? "Not playing" : music.title).font(.title2.bold()).lineLimit(1)
                Text(music.artist).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 18) {
                    roundButton("backward.fill") { music.command("previous track") }
                    roundButton(music.playing ? "pause.fill" : "play.fill", big: true) { music.command("playpause") }
                    roundButton("forward.fill") { music.command("next track") }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func roundButton(_ icon: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .frame(width: big ? 56 : 46, height: big ? 56 : 46)
                .background(big ? Color.white : Color.white.opacity(0.12), in: Circle())
                .foregroundStyle(big ? .black : .white)
        }
        .buttonStyle(.plain)
    }
}

struct ScreenshotsTab: View {
    @EnvironmentObject var state: IslandState
    @ObservedObject var store = ScreenshotStore.shared
    @State private var mode: CaptureMode = .area
    @State private var showRecent = true
    @State private var toast = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: $mode) {
                    ForEach(CaptureMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Button("Capture") {
                    state.setExpanded(false) // get the island out of the shot
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        store.capture(mode) { toast = "Saved & copied" }
                    }
                }
                .keyboardShortcut(.defaultAction)
                Button(showRecent ? "Hide recent" : "Recent (\(store.recent.count))") { showRecent.toggle() }
            }
            if showRecent {
                HStack {
                    Text("RECENT (\(store.recent.count)/\(ScreenshotStore.limit)) · drag into any app")
                    Spacer()
                    Text(toast)
                }
                .font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(store.recent, id: \.self) { url in
                            ShotThumb(url: url) { toast = "Copied, paste with ⌘V" }
                        }
                    }
                }
                .frame(height: 150)
            }
        }
    }
}

struct ShotThumb: View {
    let url: URL
    var onCopy: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            AsyncThumb(url: url)
                .frame(width: 150, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
            HStack(spacing: 4) {
                Button("Copy") { ScreenshotStore.copy(url); onCopy() }
                Button("Open") { NSWorkspace.shared.open(url) }
                Button(role: .destructive) { ScreenshotStore.shared.delete(url) } label: { Image(systemName: "trash") }
            }
            .controlSize(.small)
        }
    }
}

struct AsyncThumb: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.08)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
        }
        .task(id: url) {
            image = await Task.detached(priority: .utility) { NSImage(contentsOf: url) }.value
        }
    }
}

struct VaultTab: View {
    @ObservedObject var vault = VaultStore.shared
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !vault.exists {
                VStack(spacing: 10) {
                    Text("Temporary vault").font(.headline)
                    Text("Park files for uploads. Everything is deleted after 24 hours.")
                        .foregroundStyle(.secondary)
                    Button("Create vault") { vault.create() }
                }
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                HStack {
                    Text("Vault · \(vault.files.count) files").bold()
                    Spacer()
                    Text("Auto-clears in \(Self.format(vault.remaining))").foregroundStyle(.orange)
                    Button("Clear now", role: .destructive) { vault.clear() }
                }
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(vault.files, id: \.self) { url in
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 28, height: 28)
                                Text(url.lastPathComponent).lineLimit(1)
                                Spacer()
                                Button { vault.remove(url) } label: { Image(systemName: "xmark") }
                                    .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
                .foregroundStyle(targeted ? Color.cyan : Color.clear)
        )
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

struct ControlsTab: View {
    @ObservedObject var awake = KeepAwake.shared
    private let options: [(String, Int?)] = [("30 min", 30), ("1 hour", 60), ("Until I turn off", nil)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Keep awake").font(.headline)
                Spacer()
                Text(status).foregroundStyle(awake.isOn ? .green : .secondary)
            }
            HStack {
                Button("Off") { awake.disable() }
                ForEach(options, id: \.0) { opt in
                    Button(opt.0) { awake.enable(minutes: opt.1) }
                }
            }
            Text("Display, video media, sounds and haptics come in the next phase.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var status: String {
        guard let u = awake.until else { return "Off" }
        if u == .distantFuture { return "On" }
        return "On until \(u.formatted(date: .omitted, time: .shortened))"
    }
}
