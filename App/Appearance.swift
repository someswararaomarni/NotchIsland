import AppKit
import SwiftUI

// MARK: - Appearance (light mode, text size, spacing)

final class Appearance: ObservableObject {
    static let shared = Appearance()
    enum Mode: String, CaseIterable { case dark = "Dark", light = "Light", auto = "Auto" }
    enum TextSize: String, CaseIterable { case small = "Small", normal = "Default", large = "Large" }

    @Published var mode: Mode { didSet { save(); refresh() } }
    @Published var textSize: TextSize { didSet { save(); bump() } }
    @Published var comfortable: Bool { didSet { save(); bump() } }
    enum Surface: String, CaseIterable { case glass = "Glass", frosted = "Frosted" }
    enum Style: String, CaseIterable { case classic = "Classic", orbit = "Orbit" }
    @Published var style: Style { didSet { UserDefaults.standard.set(style.rawValue, forKey: "uiStyle"); bump() } }
    var orbit: Bool { style == .orbit }
    @Published var surface: Surface { didSet { UserDefaults.standard.set(surface.rawValue, forKey: "surface"); bump() } }
    /// Changes whenever anything visual changes, so the island rebuilds with the new tokens.
    @Published private(set) var revision = 0
    @Published private(set) var isLight = false

    private var observer: NSKeyValueObservation?

    private init() {
        let d = UserDefaults.standard
        mode = Mode(rawValue: d.string(forKey: "appearanceMode") ?? "") ?? .dark
        textSize = TextSize(rawValue: d.string(forKey: "textSize") ?? "") ?? .normal
        comfortable = d.bool(forKey: "comfortableSpacing")
        style = Style(rawValue: d.string(forKey: "uiStyle") ?? "") ?? .orbit
        surface = Surface(rawValue: d.string(forKey: "surface") ?? "") ?? .frosted
        observer = NSApp?.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.refresh() } }
        refresh()
    }

    var textScale: CGFloat { switch textSize { case .small: return 0.92; case .normal: return 1; case .large: return 1.12 } }
    var spacing: CGFloat { comfortable ? 1.3 : 1 }

    private func save() {
        let d = UserDefaults.standard
        d.set(mode.rawValue, forKey: "appearanceMode"); d.set(textSize.rawValue, forKey: "textSize")
        d.set(comfortable, forKey: "comfortableSpacing")
    }
    private func bump() { revision += 1 }
    func refresh() {
        let systemLight = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua
        _ = systemLight
        let light = false   // dark only
        if light != isLight { isLight = light }
        bump()
    }
}

/// Controls › Appearance.
struct AppearanceRow: View {
    @ObservedObject var a = Appearance.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Appearance").font(Theme.md(.semibold))
            HStack(spacing: 6) {
                Text("Style").font(Theme.sm()).foregroundStyle(Theme.ink2)
                ForEach(Appearance.Style.allCases, id: \.self) { st in
                    SelectPill(title: st.rawValue, selected: a.style == st) { Haptics.tick(); a.style = st }
                }
                Spacer()
            }
            HStack(spacing: 6) {
                Text("Surface").font(Theme.sm()).foregroundStyle(Theme.ink2)
                ForEach(Appearance.Surface.allCases, id: \.self) { s in
                    SelectPill(title: s.rawValue, selected: a.surface == s) { Haptics.tick(); a.surface = s }
                }
                Spacer().frame(width: 14)
                Text("Text size").font(Theme.sm()).foregroundStyle(Theme.ink2)
                ForEach(Appearance.TextSize.allCases, id: \.self) { t in
                    SelectPill(title: t.rawValue, selected: a.textSize == t) { Haptics.tick(); a.textSize = t }
                }
                Spacer()
            }
            HStack(spacing: 6) {
                Text("Spacing").font(Theme.sm()).foregroundStyle(Theme.ink2)
                SelectPill(title: "Compact", selected: !a.comfortable) { Haptics.tick(); a.comfortable = false }
                SelectPill(title: "Comfortable", selected: a.comfortable) { Haptics.tick(); a.comfortable = true }
                Spacer()
            }
        }
    }
}

// MARK: - Feedback: matching haptics + sounds

enum Feedback {
    enum Kind: String, CaseIterable {
        case tap = "Tap", done = "Done", needsYou = "Needs you", error = "Error"
        var sound: String? { switch self { case .tap: return nil; case .done: return "Pop"; case .needsYou: return "Glass"; case .error: return "Basso" } }
    }
    static func enabled(_ k: Kind) -> Bool { UserDefaults.standard.object(forKey: "fb.\(k.rawValue)") as? Bool ?? true }
    static func set(_ k: Kind, _ on: Bool) { UserDefaults.standard.set(on, forKey: "fb.\(k.rawValue)") }
    static var soundsOn: Bool {
        get { UserDefaults.standard.object(forKey: "fb.sounds") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "fb.sounds") }
    }

    static func play(_ k: Kind) {
        guard enabled(k) else { return }
        switch k {
        case .tap: Haptics.tick()
        case .done: Haptics.bump()
        case .needsYou: Haptics.alert()
        case .error: Haptics.triple()
        }
        if soundsOn, let name = k.sound, let s = NSSound(named: name) { s.volume = 0.35; s.play() }
    }
}

struct FeedbackRow: View {
    @State private var sounds = Feedback.soundsOn
    @State private var kinds = Dictionary(uniqueKeysWithValues: Feedback.Kind.allCases.map { ($0, Feedback.enabled($0)) })
    var body: some View {
        HStack(spacing: 6) {
            Text("Feedback for").font(Theme.sm()).foregroundStyle(Theme.ink2)
            ForEach(Feedback.Kind.allCases, id: \.self) { k in
                SelectPill(title: k.rawValue, selected: kinds[k] ?? true) {
                    let v = !(kinds[k] ?? true); kinds[k] = v; Feedback.set(k, v); if v { Feedback.play(k) }
                }
            }
            Spacer()
            Text("Sounds").font(Theme.sm()).foregroundStyle(Theme.ink2)
            GlassSwitch(isOn: Binding(get: { sounds }, set: { sounds = $0; Feedback.soundsOn = $0 }))
        }
    }
}

// MARK: - Shortcuts

final class ShortcutsStore: ObservableObject {
    static let shared = ShortcutsStore()
    static let maxPinned = 6
    @Published private(set) var all: [String] = []
    @Published var pinned: [String] { didSet { UserDefaults.standard.set(pinned, forKey: "pinnedShortcuts") } }
    @Published private(set) var running: String?
    @Published private(set) var result: [String: String] = [:]   // name → "✓" / output / error

    private init() {
        pinned = UserDefaults.standard.stringArray(forKey: "pinnedShortcuts") ?? []
        reload()
    }

    func reload() {
        DispatchQueue.global().async {
            let names = Self.cli(["list"]).out.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            DispatchQueue.main.async { let n = names.sorted(); if n != self.all { self.all = n } }
        }
    }

    /// What the page shows: pinned first, then the rest of your shortcuts.
    var ordered: [String] { pinned.filter(all.contains) + all.filter { !pinned.contains($0) } }

    func toggle(_ name: String) {
        if let i = pinned.firstIndex(of: name) { pinned.remove(at: i) }
        else if pinned.count < Self.maxPinned { pinned.append(name) }
    }

    func run(_ name: String) {
        guard running == nil else { return }
        running = name; result[name] = nil
        Feedback.play(.tap)
        DispatchQueue.global().async {
            let r = Self.cli(["run", name])
            DispatchQueue.main.async {
                self.running = nil
                let out = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
                self.result[name] = r.ok ? (out.isEmpty ? "✓ Done" : String(out.prefix(60))) : "Failed"
                Feedback.play(r.ok ? .done : .error)
            }
        }
    }

    private static func cli(_ args: [String]) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = args
        let pipe = Pipe(), err = Pipe(); p.standardOutput = pipe; p.standardError = err
        do { try p.run() } catch { return (false, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let out = String(data: data, encoding: .utf8) ?? ""
        return (p.terminationStatus == 0, out)
    }
}

struct ShortcutsPage: View {
    @ObservedObject var store = ShortcutsStore.shared
    @ObservedObject private var tint = Tint.shared
    private let refresh = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if store.all.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bolt.fill").font(.system(size: 24)).foregroundStyle(tint.color)
                    Text("No shortcuts yet").font(Theme.lg())
                    Text("Make one in the Shortcuts app and it appears here automatically.").font(Theme.sm()).foregroundStyle(Theme.ink2)
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")) } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(store.ordered, id: \.self) { name in tile(name) }
                        Button { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app")) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink2)
                                Spacer(minLength: 2)
                                Text("New shortcut").font(Theme.md(.semibold)).foregroundStyle(Theme.ink2)
                                Text("Opens Shortcuts").font(Theme.sm()).foregroundStyle(Theme.ink3)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4])))
                        }
                        .buttonStyle(TileStyle())
                    }
                }
            }
        }
        .onAppear { store.reload() }
        .onReceive(refresh) { _ in store.reload() }
    }

    /// A steady colour for each shortcut (same name → same colour).
    static func color(for name: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.20, green: 0.78, blue: 0.35), Color(red: 1.0, green: 0.62, blue: 0.04), Color(red: 0.37, green: 0.36, blue: 0.90),
            Color(red: 1.0, green: 0.27, blue: 0.23), Color(red: 0.04, green: 0.52, blue: 1.0), Color(red: 0.75, green: 0.35, blue: 0.95),
            Color(red: 0.19, green: 0.69, blue: 0.78), Color(red: 1.0, green: 0.22, blue: 0.37), Color(red: 0.64, green: 0.52, blue: 0.37)]
        let h = name.unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) }
        return palette[abs(h % palette.count)]
    }

    private func tile(_ name: String) -> some View { ShortcutTile(name: name) }
}

/// Gradient tile; while running it fills left to right, then a ✓ pops.
struct ShortcutTile: View {
    let name: String
    @ObservedObject var store = ShortcutsStore.shared
    @State private var fill: CGFloat = 0
    @State private var pop = false
    private var c: Color { ShortcutsPage.color(for: name) }
    private var running: Bool { store.running == name }
    private var pinned: Bool { store.pinned.contains(name) }

    var body: some View {
        Button { store.run(name) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    ZStack {
                        if running { ProgressView().controlSize(.small).tint(.white) }
                        else if pop { Image(systemName: "checkmark.circle.fill").font(.system(size: 15, weight: .bold)).transition(.scale.combined(with: .opacity)) }
                        else { Image(systemName: "bolt.fill").font(.system(size: 13, weight: .bold)) }
                    }
                    .foregroundStyle(.white)
                    Spacer()
                    if pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)) }
                }
                Spacer(minLength: 2)
                Text(name).font(Theme.md(.bold)).foregroundStyle(.white).lineLimit(1)
                Text(running ? "Running…" : (store.result[name] ?? "Click to run")).font(Theme.sm(.medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
            .background {
                ZStack(alignment: .leading) {
                    LinearGradient(colors: [c, c.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    GeometryReader { g in Rectangle().fill(Color.white.opacity(0.22)).frame(width: g.size.width * fill) }
                    LinearGradient(colors: [Color.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.22)))
            .shadow(color: c.opacity(running ? 0.6 : 0.25), radius: running ? 12 : 6, y: 3)
        }
        .buttonStyle(TileStyle())
        .onChange(of: running) { _, r in
            if r { fill = 0; withAnimation(.easeInOut(duration: 2.5)) { fill = 0.85 } }
            else {
                withAnimation(.easeOut(duration: 0.25)) { fill = 1 }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.5).delay(0.2)) { pop = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(.easeOut(duration: 0.4)) { fill = 0; pop = false } }
            }
        }
        .contextMenu {
            Button(pinned ? "Unpin" : "Pin to front") { store.toggle(name) }
                .disabled(!pinned && store.pinned.count >= ShortcutsStore.maxPinned)
            Button("Edit in Shortcuts") { NSWorkspace.shared.open(URL(string: "shortcuts://open-shortcut?name=\(name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name)")!) }
        }
    }
}

// MARK: - Small views

/// A pulsing dot: something needs you.
struct PulseDot: View {
    var color: Color = Theme.orange
    @State private var on = false
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .overlay(Circle().stroke(color, lineWidth: 2).scaleEffect(on ? 2.2 : 1).opacity(on ? 0 : 0.8))
            .onAppear { withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { on = true } }
    }
}

/// "in 25 min" / "now" / "4:30 PM".
enum Relative {
    static func ago(_ d: Date) -> String {
        let m = Int(-d.timeIntervalSinceNow / 60)
        if m < 1 { return "now" }
        if m < 60 { return "\(m)m" }
        if m < 60 * 24 { return "\(m / 60)h" }
        return "\(m / 1440)d"
    }
    static func until(_ d: Date) -> String {
        let m = Int(d.timeIntervalSinceNow / 60)
        if m <= 0 { return "now" }
        if m < 60 { return "in \(m) min" }
        if m < 60 * 12 { return "in \(m / 60) h \(m % 60) m" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

/// Liquid-glass card: translucent fill, light top edge, soft tint when live.
struct GlassTile: View {
    var tint: Color?
    var radius: CGFloat = 10
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glass = Appearance.shared.surface == .glass
        ZStack {
            if glass {
                // Liquid glass: clear body, bright specular top edge
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.02), Color.white.opacity(0.05)],
                                          startPoint: .top, endPoint: .bottom))
            } else {
                // Frosted: milky blur
                shape.fill(.ultraThinMaterial).opacity(0.75)
                shape.fill(Color.white.opacity(0.05))
            }
            if let tint { shape.fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [(tint ?? .white).opacity(tint == nil ? 0.18 : 0.7), (tint ?? .white).opacity(0.04)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// Shown while files are dragged over the closed notch.
struct VaultDropZone: View {
    var notchHeight: CGFloat
    @ObservedObject var vault = VaultStore.shared
    @ObservedObject private var tint = Tint.shared
    @State private var pulse = false
    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: notchHeight)
            HStack(spacing: 12) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(tint.color)
                    .offset(y: pulse ? 3 : -2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Drop to add to Vault").font(Theme.lg())
                    Text("\(vault.files.count) files · clears in \(VaultTab.format(vault.remaining))").font(Theme.sm()).foregroundStyle(Theme.ink2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.color.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.color.opacity(pulse ? 0.9 : 0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 18)
        }
        .frame(width: 440, height: notchHeight + 96)
        .onAppear { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true } }
    }
}

/// Now card for files dropped on the notch: copying (ring fills around the file icon) → Added.
struct VaultAddCard: View {
    let activity: LiveActivity
    var openVault: () -> Void
    @ObservedObject var vault = VaultStore.shared
    @ObservedObject private var tint = Tint.shared
    @State private var pop = false

    private var done: Bool { activity.finished }
    private var accent: Color { done ? Theme.green : Color(red: 0.39, green: 0.82, blue: 1) }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                ProgressRing(progress: activity.progress ?? 0, color: accent, size: 92, line: 5) {
                    ZStack {
                        if let f = vault.lastAdded.first {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().interpolation(.high)
                                .frame(width: 46, height: 46)
                        } else {
                            Image(systemName: "doc.fill").font(.system(size: 30)).foregroundStyle(Theme.ink2)
                        }
                        if done {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.white, Theme.green)
                                .offset(x: 22, y: 20)
                                .scaleEffect(pop ? 1 : 0.2).opacity(pop ? 1 : 0)
                        }
                    }
                }
            }
            .frame(width: 112, height: 112)
            .background(GlassTile(tint: accent, radius: 20))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(done ? "Added to Vault" : "Adding to Vault…")
                        .font(.system(size: 17 * Appearance.shared.textScale, weight: .bold))
                    Spacer()
                    Text(done ? "Clears in \(VaultTab.format(vault.remaining))" : "\(Int((activity.progress ?? 0) * 100))%")
                        .font(Theme.sm(.semibold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(accent.opacity(0.16), in: Capsule()).foregroundStyle(accent)
                }
                Text(detail).font(Theme.md()).foregroundStyle(Theme.ink2).lineLimit(1).truncationMode(.middle)
                if !done {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.ink.opacity(0.1))
                            Capsule().fill(accent).frame(width: g.size.width * (activity.progress ?? 0))
                        }
                    }
                    .frame(height: 4)
                    .animation(.easeOut(duration: 0.25), value: activity.progress)
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button { openVault() } label: { Label("Open Vault", systemImage: "tray.full") }
                        .buttonStyle(PillButtonStyle(fill: tint.color, height: 26))
                    if let f = vault.lastAdded.first {
                        Button { NSWorkspace.shared.activateFileViewerSelecting(vault.lastAdded.isEmpty ? [f] : vault.lastAdded) } label: {
                            Label("Show in Finder", systemImage: "folder")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    Button { ActivityCenter.shared.remove(activity.id) } label: { Label("Dismiss", systemImage: "xmark") }
                        .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                }
            }
            .frame(height: 112)
        }
        .onChange(of: done) { _, d in if d { withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { pop = true } } }
        .onAppear { if done { withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { pop = true } } }
    }

    private var detail: String {
        let size = ByteCountFormatter.string(fromByteCount: vault.lastAddedBytes, countStyle: .file)
        if done {
            let n = vault.lastAdded.count
            let name = n == 1 ? vault.lastAdded[0].lastPathComponent : "\(n) files"
            return "\(name) · \(size) · \(vault.files.count) in Vault"
        }
        return activity.subtitle
    }
}
