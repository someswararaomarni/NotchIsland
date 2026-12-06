import AppKit
import SwiftUI
import IOKit.pwr_mgt
import UniformTypeIdentifiers

// MARK: - Screenshots

enum CaptureMode: String, CaseIterable, Identifiable {
    case full = "Full screen", area = "Partial area", window = "Window"
    var id: String { rawValue }
    var args: [String] {
        switch self {
        case .full: return []
        case .area: return ["-i", "-s"]
        case .window: return ["-i", "-w"]
        }
    }
}

final class ScreenshotStore: ObservableObject {
    static let shared = ScreenshotStore()
    static let limit = 20
    @Published private(set) var recent: [URL] = []
    let folder: URL

    private init() {
        folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/NotchIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        let pngs = urls.filter { $0.pathExtension.lowercased() == "png" }
        let dated = pngs.map { url -> (URL, Date) in
            (url, (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }
        // Keep only the newest 20 on disk.
        for (old, _) in dated.dropFirst(Self.limit) { try? FileManager.default.removeItem(at: old) }
        recent = dated.prefix(Self.limit).map(\.0)
    }

    /// Runs the system `screencapture` tool. Calls back on main when done.
    func capture(_ mode: CaptureMode, delay: Int = 0, completion: @escaping () -> Void = {}) {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let out = folder.appendingPathComponent("Shot \(stamp).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        var args = mode.args + ["-x"]
        if delay > 0 { args += ["-T", String(delay)] }
        p.arguments = args + [out.path]
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                if FileManager.default.fileExists(atPath: out.path) { Self.copy(out) }
                self?.reload()
                completion()
            }
        }
        try? p.run()
    }

    static func copy(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        if let img = NSImage(contentsOf: url) { pb.writeObjects([img]) }
    }

    func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        reload()
    }
}

// MARK: - Temporary vault (auto-clears after 24h)

final class VaultStore: ObservableObject {
    static let shared = VaultStore()
    static let lifetime: TimeInterval = 24 * 60 * 60
    @Published private(set) var files: [URL] = []
    @Published private(set) var createdAt: Date?
    let folder: URL
    private let stampFile: URL
    private var timer: Timer?

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("NotchIsland/Vault", isDirectory: true)
        stampFile = support.appendingPathComponent("NotchIsland/vault-created")
        if let s = try? String(contentsOf: stampFile), let t = TimeInterval(s) {
            createdAt = Date(timeIntervalSince1970: t)
        }
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.cleanupExpired()
            self?.objectWillChange.send() // refresh countdown
        }
    }

    var exists: Bool { createdAt != nil }
    var remaining: TimeInterval {
        guard let c = createdAt else { return 0 }
        return max(0, Self.lifetime - Date().timeIntervalSince(c))
    }

    func create() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let now = Date()
        try? String(now.timeIntervalSince1970).write(to: stampFile, atomically: true, encoding: .utf8)
        createdAt = now
        reload()
    }

    func add(_ urls: [URL]) {
        if !exists { create() }
        for src in urls {
            var dest = folder.appendingPathComponent(src.lastPathComponent)
            var n = 1
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = folder.appendingPathComponent("\(src.deletingPathExtension().lastPathComponent) \(n).\(src.pathExtension)")
                n += 1
            }
            try? FileManager.default.copyItem(at: src, to: dest)
        }
        reload()
    }

    func remove(_ url: URL) { try? FileManager.default.removeItem(at: url); reload() }

    func clear() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: stampFile)
        createdAt = nil
        reload()
    }

    func cleanupExpired() {
        if exists && remaining <= 0 { clear() }
    }

    private func reload() {
        files = ((try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

// MARK: - Keep awake

final class KeepAwake: ObservableObject {
    static let shared = KeepAwake()
    @Published private(set) var until: Date?     // nil = off; .distantFuture = indefinitely
    @Published private(set) var selectedMinutes: Int? = nil   // which option is active (-1 = until off)
    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?

    var isOn: Bool { until != nil }

    func enable(minutes: Int?) {
        disable()
        selectedMinutes = minutes ?? -1
        let ok = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                             IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                             "NotchIsland keep awake" as CFString, &assertion)
        guard ok == kIOReturnSuccess else { return }
        if let m = minutes {
            until = Date().addingTimeInterval(TimeInterval(m * 60))
            timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(m * 60), repeats: false) { [weak self] _ in
                self?.disable()
            }
        } else {
            until = .distantFuture
        }
    }

    func disable() {
        timer?.invalidate(); timer = nil
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        until = nil
        selectedMinutes = nil
    }
}

// MARK: - Preferred music source

enum MusicSource: String, CaseIterable, Identifiable {
    case appleMusic, spotify, youtubeMusic, youtube
    var id: String { rawValue }
    var name: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        case .youtubeMusic: return "YT Music"
        case .youtube: return "YouTube"
        }
    }
    var icon: String {
        switch self {
        case .appleMusic: return "music.note"
        case .spotify: return "dot.radiowaves.left.and.right"
        case .youtubeMusic: return "play.circle.fill"
        case .youtube: return "play.rectangle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .appleMusic: return Color(red: 0.98, green: 0.24, blue: 0.35)
        case .spotify: return Color(red: 0.12, green: 0.84, blue: 0.38)
        case .youtubeMusic, .youtube: return Color(red: 1, green: 0.1, blue: 0.1)
        }
    }

    static var preferred: MusicSource? {
        get { UserDefaults.standard.string(forKey: "musicSource").flatMap(MusicSource.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "musicSource") }
    }

    /// Native apps open directly; YouTube options open in the default browser.
    func open() {
        switch self {
        case .appleMusic: Self.openApp("com.apple.Music", fallback: "https://music.apple.com")
        case .spotify: Self.openApp("com.spotify.client", fallback: "https://open.spotify.com")
        case .youtubeMusic: NSWorkspace.shared.open(URL(string: "https://music.youtube.com")!)
        case .youtube: NSWorkspace.shared.open(URL(string: "https://www.youtube.com")!)
        }
    }

    private static func openApp(_ bundle: String, fallback: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else {
            NSWorkspace.shared.open(URL(string: fallback)!)
        }
    }
}

// MARK: - Music (Apple Music + Spotify via AppleScript)

final class MusicController: ObservableObject {
    static let shared = MusicController()
    @Published var title = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var app = ""
    @Published var artworkURL: URL?
    @Published var position: Double = 0      // seconds
    @Published var duration: Double = 0      // seconds
    @Published var positionStamp = Date()    // when `position` was read, to animate between polls
    private var timer: Timer?

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private func running(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    /// Which player to talk to: Spotify if running and playing, else Music.
    private var target: String? {
        if running("com.spotify.client") { return "Spotify" }
        if running("com.apple.Music") { return "Music" }
        return nil
    }

    func refresh() {
        guard let t = target else { title = ""; artist = ""; playing = false; app = ""; return }
        let script = """
        tell application "\(t)"
          if player state is stopped then return "||stopped"
          set extra to ""
          \(t == "Spotify" ? "set extra to artwork url of current track" : "")
          set dur to duration of current track
          \(t == "Spotify" ? "set dur to dur / 1000" : "")
          return (name of current track) & "|" & (artist of current track) & "|" & (player state as string) & "|" & extra & "|" & (player position as string) & "|" & (dur as string)
        end tell
        """
        DispatchQueue.global(qos: .utility).async {
            let out = Self.run(script) ?? ""
            let parts = out.components(separatedBy: "|")
            DispatchQueue.main.async {
                self.app = t
                self.title = parts.first ?? ""
                self.artist = parts.count > 1 ? parts[1] : ""
                self.playing = parts.count > 2 && parts[2] == "playing"
                self.artworkURL = parts.count > 3 ? URL(string: parts[3]) : nil
                self.position = parts.count > 4 ? Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0
                self.duration = parts.count > 5 ? Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0
                self.positionStamp = Date()
            }
        }
    }

    func command(_ cmd: String) {
        guard let t = target else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.run("tell application \"\(t)\" to \(cmd)")
            DispatchQueue.main.async { self.refresh() }
        }
    }

    @discardableResult
    static func run(_ source: String) -> String? {
        var err: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&err).stringValue
    }
}
