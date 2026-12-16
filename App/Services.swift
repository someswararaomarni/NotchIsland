import AppKit
import SwiftUI
import IOKit.pwr_mgt
import UniformTypeIdentifiers

// MARK: - Screenshots

enum CaptureMode: String, CaseIterable, Identifiable {
    case full = "Full screen", area = "Partial area", window = "Window"
    // Scrolling capture is on hold: ScrollCapture.swift is ready; add `scrolling` here to enable it.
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
    /// Screenshots taken with macOS (⌘⇧3/4/5, Screenshot app), found via Spotlight's "is screen capture" flag.
    private var systemShots: [(URL, Date)] = []
    private let query = NSMetadataQuery()

    private init() {
        folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/NotchIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
        watchSystemScreenshots()
    }

    func isOwn(_ url: URL) -> Bool { url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        let pngs = urls.filter { $0.pathExtension.lowercased() == "png" }
        let dated = pngs.map { url -> (URL, Date) in
            (url, (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }
        // Keep only the newest 20 of NotchIsland's own captures on disk (never touches macOS screenshots).
        for (old, _) in dated.dropFirst(Self.limit) { try? FileManager.default.removeItem(at: old) }
        let system = systemShots.filter { FileManager.default.fileExists(atPath: $0.0.path) && !isOwn($0.0) }
        recent = (Array(dated.prefix(Self.limit)) + system)
            .sorted { $0.1 > $1.1 }
            .prefix(Self.limit).map(\.0)
    }

    private func watchSystemScreenshots() {
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1")
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSCreationDateKey, ascending: false)]
        let update: (Notification) -> Void = { [weak self] _ in self?.collectSystemShots() }
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main, using: update)
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main, using: update)
        query.start()
    }

    private func collectSystemShots() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        var out: [(URL, Date)] = []
        for i in 0..<min(query.resultCount, 60) {
            guard let item = query.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            let date = item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date ?? .distantPast
            out.append((URL(fileURLWithPath: path), date))
        }
        systemShots = out
        reload()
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

    /// NotchIsland's own captures are deleted; macOS screenshots go to the Trash (recoverable).
    func delete(_ url: URL) {
        if isOwn(url) { try? FileManager.default.removeItem(at: url) }
        else { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        systemShots.removeAll { $0.0 == url }
        reload()
    }
}

// MARK: - Temporary vault (auto-clears after 24h)

final class VaultStore: ObservableObject {
    static let shared = VaultStore()
    static let lifetime: TimeInterval = 24 * 60 * 60
    @Published private(set) var files: [URL] = []
    @Published private(set) var createdAt: Date?
    /// Files from the latest drop on the notch (for the "Added to Vault" card).
    @Published private(set) var lastAdded: [URL] = []
    @Published private(set) var lastAddedBytes: Int64 = 0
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

    /// Copies files in the background and shows it as a live activity: a progress ring while copying,
    /// then "Added to Vault".
    func addLive(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !exists { create() }
        let id = "vault-add"
        let names = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
        var a = LiveActivity(id: id, kind: .custom, title: "Adding to Vault", subtitle: names,
                             icon: "tray.and.arrow.down.fill", color: Color(red: 0.39, green: 0.82, blue: 1))
        a.progress = 0
        ActivityCenter.shared.upsert(a)
        let folder = self.folder
        lastAdded = []
        DispatchQueue.global(qos: .userInitiated).async {
            var dests: [URL] = []
            let sizes = urls.map { Self.size(of: $0) }
            let total = max(sizes.reduce(0, +), 1)
            var copied: Int64 = 0, added = 0
            for (i, src) in urls.enumerated() {
                var dest = folder.appendingPathComponent(src.lastPathComponent)
                var n = 1
                while FileManager.default.fileExists(atPath: dest.path) {
                    dest = folder.appendingPathComponent("\(src.deletingPathExtension().lastPathComponent) \(n)" + (src.pathExtension.isEmpty ? "" : ".\(src.pathExtension)"))
                    n += 1
                }
                if (try? FileManager.default.copyItem(at: src, to: dest)) != nil { added += 1; dests.append(dest) }
                copied += sizes[i]
                let p = Double(copied) / Double(total), name = src.lastPathComponent
                DispatchQueue.main.async { ActivityCenter.shared.update(id) { $0.progress = p; $0.subtitle = name } }
            }
            DispatchQueue.main.async {
                self.reload()
                self.lastAdded = dests
                self.lastAddedBytes = total
                var done = LiveActivity(id: id, kind: .custom,
                                        title: added == urls.count ? "Added to Vault" : "Added \(added) of \(urls.count)",
                                        subtitle: "\(names) · clears in \(VaultTab.format(self.remaining))",
                                        icon: "checkmark", color: Theme.green)
                done.progress = 1
                done.finished = true
                SystemActivities.flash(done, seconds: 5)
            }
        }
    }

    private static func size(of url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 1 }
        if !isDir.boolValue { return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 1) }
        var sum: Int64 = 0
        if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in e { sum += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
        return max(sum, 1)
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
    @Published var album = ""
    @Published var playing = false
    @Published var app = ""                  // "Music", "Spotify", "YouTube", "YT Music", "Netflix"
    @Published var artworkURL: URL?
    @Published var position: Double = 0      // seconds
    @Published var duration: Double = 0      // seconds
    @Published var positionStamp = Date()    // when `position` was read, to animate between polls
    /// While you drag the timeline: where you're dragging to (lyrics follow it live).
    @Published var scrubPreview: Double?
    /// The time to show: the drag position while scrubbing, else the live playhead.
    var shownPosition: Double { scrubPreview ?? livePosition }
    @Published var adShowing = false
    @Published var browserHint: String?      // set when a browser blocks JavaScript from Apple Events
    @Published private(set) var browser: BrowserMedia.State?
    @Published private(set) var sourceBundle: String?   // app the media plays in (for its icon)
    @Published private(set) var resumable: (title: String, app: String)?   // old paused media, offered as "Resume"
    private var lastPlayed: [String: Date] = [:]
    private static let staleAfter: TimeInterval = 600     // paused longer than 10 min → not "now playing"
    @Published private(set) var system: NowPlaying.Info?
    private var timer: Timer?
    private var busy = false

    var isBrowser: Bool { browser != nil }
    var site: BrowserMedia.Site? { browser?.site }

    private init() {
        NowPlaying.shared.onChange = { [weak self] info in
            self?.system = info
            self?.refresh()
        }
        NowPlaying.shared.start()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private func running(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    private var nativeTargets: [String] {
        var t: [String] = []
        if running("com.spotify.client") { t.append("Spotify") }
        if running("com.apple.Music") { t.append("Music") }
        return t
    }

    private struct Snapshot {
        var app = "", title = "", artist = "", playing = false, artwork: URL?, position = 0.0, duration = 0.0
        var browser: BrowserMedia.State?
    }

    func refresh() {
        guard !busy else { return }
        busy = true
        let targets = nativeTargets
        let sys = system
        DispatchQueue.global(qos: .utility).async {
            // 0. System Now Playing (any app or website) is the main source when the bridge works.
            var sysInfo = sys
            var b: BrowserMedia.State?
            if let n = sysInfo, BrowserMedia.isBrowser(n.bundle) {
                b = BrowserMedia.poll(prefer: sys?.title)   // the tab that's actually playing (or matches)
                // Browser "now playing" without any media tab is a ghost from a closed/left tab: ignore it.
                // (If the browser blocks our check, we can't verify, so keep it only while actually playing.)
                let browserName = BrowserMedia.browsers.first { $0.bundle == n.bundle }?.name ?? ""
                let canVerify = !BrowserMedia.blocked.contains(browserName)
                if b == nil && (canVerify || !n.playing) { sysInfo = nil }
            }
            if let n = sysInfo, !n.title.isEmpty {
                let hint = BrowserMedia.blocked.first.map { BrowserMedia.enableHint(for: $0) }
                // OTT sites (Netflix, Prime, Hotstar) give macOS only a generic title and the browser icon:
                // use the title read from the page, and drop the browser icon as artwork.
                let norm = { (x: String) in x.lowercased().filter { $0.isLetter || $0.isNumber } }
                let titleMismatch = b.map { pb in
                    let a = norm(n.title), c = norm(pb.title)
                    return !(a.isEmpty || c.isEmpty || a.contains(c) || c.contains(a))
                } ?? false
                // If macOS Now Playing is actively playing, never let an unrelated paused tab overwrite it.
                if let pb = b, n.playing, !pb.playing, titleMismatch {
                    b = nil
                }
                let appName = b?.site.rawValue
                    ?? NSRunningApplication(processIdentifier: n.pid)?.localizedName
                    ?? "Now Playing"
                let ott = b.map { [.netflix, .prime, .hotstar].contains($0.site) } ?? false
                let pageTitle = b?.title ?? ""
                let mismatch = b.map { pb in
                    let a = norm(n.title), c = norm(pb.title)
                    let diffTitle = !(a.isEmpty || c.isEmpty || a.contains(c) || c.contains(a))
                    return pb.playing && (diffTitle || !n.playing)
                } ?? false
                let usepage = b != nil && !pageTitle.isEmpty && (ott || n.title == b?.site.rawValue || mismatch)
                DispatchQueue.main.async {
                    self.busy = false
                    self.app = appName
                    self.title = usepage ? pageTitle : n.title
                    self.artist = usepage ? (b?.artist ?? "") : (n.artist.isEmpty ? n.album : n.artist)
                    self.album = usepage ? "" : (n.artist.isEmpty ? "" : n.album)
                    self.playing = usepage ? (b?.playing ?? n.playing) : n.playing
                    self.artworkURL = (ott || mismatch) ? b?.artwork : (n.artwork ?? b?.artwork)
                    self.position = usepage && (b?.duration ?? 0) > 0 ? (b?.position ?? n.position) : n.position
                    self.duration = usepage && (b?.duration ?? 0) > 0 ? (b?.duration ?? n.duration) : n.duration
                    self.positionStamp = Date()
                    self.browser = b
                    self.adShowing = b?.adShowing ?? false
                    self.sourceBundle = n.bundle
                    self.browserHint = b == nil && BrowserMedia.isBrowser(n.bundle) ? hint : nil
                    self.applyStaleRule()
                }
                return
            }
            var snap = Snapshot()
            // 1. Native apps: a playing one wins.
            for t in targets {
                let s = Self.native(t)
                if s.playing { snap = s; break }
                if snap.app.isEmpty { snap = s }
            }
            // 2. Browser tabs, when no native app is playing.
            if !snap.playing, let b = BrowserMedia.poll(), b.playing || snap.title.isEmpty {
                snap = Snapshot(app: b.site.rawValue, title: b.title, artist: b.artist, playing: b.playing,
                                artwork: b.artwork, position: b.position, duration: b.duration, browser: b)
            }
            let hint = BrowserMedia.blocked.first.map { BrowserMedia.enableHint(for: $0) }
            DispatchQueue.main.async {
                self.busy = false
                self.app = snap.app
                self.title = snap.title
                self.artist = snap.artist
                self.playing = snap.playing
                self.artworkURL = snap.artwork
                self.position = snap.position
                self.duration = snap.duration
                self.positionStamp = Date()
                self.browser = snap.browser
                self.adShowing = snap.browser?.adShowing ?? false
                self.browserHint = hint
                self.sourceBundle = snap.browser?.browser.bundle
                    ?? (snap.app == "Spotify" ? "com.spotify.client" : snap.app == "Music" ? "com.apple.Music" : nil)
                self.applyStaleRule()
            }
        }
    }

    private static func native(_ t: String) -> Snapshot {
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
        let p = (run(script) ?? "").components(separatedBy: "|")
        func num(_ i: Int) -> Double { p.count > i ? Double(p[i].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0 }
        return Snapshot(app: t, title: p.first ?? "", artist: p.count > 1 ? p[1] : "",
                        playing: p.count > 2 && p[2] == "playing",
                        artwork: p.count > 3 ? URL(string: p[3]) : nil, position: num(4), duration: num(5))
    }

    /// "playpause", "next track", "previous track" for native apps; mapped for browser tabs.
    func command(_ cmd: String) {
        if system != nil && !title.isEmpty {
            let map: [String: NowPlaying.Command] = ["playpause": .toggle, "next track": .next, "previous track": .previous]
            if let c = map[cmd] {
                if c == .toggle { playing.toggle() }
                NowPlaying.shared.send(c)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.refresh() }
                return
            }
        }
        if let b = browser {
            let map: [String: BrowserMedia.Command] = ["playpause": .toggle, "next track": .next, "previous track": .previous]
            if let c = map[cmd] { browserCommand(c, b) }
            return
        }
        guard !app.isEmpty else { return }
        let t = app
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.run("tell application \"\(t)\" to \(cmd)")
            DispatchQueue.main.async { self.refresh() }
        }
    }

    /// Paused media that hasn't played for a while (or not since launch) is shown as "Resume", not as now playing.
    private func applyStaleRule() {
        guard !title.isEmpty else { resumable = nil; return }
        let key = app + "|" + title
        if playing { lastPlayed[key] = Date(); resumable = nil; return }
        let stale = lastPlayed[key].map { Date().timeIntervalSince($0) > Self.staleAfter } ?? true
        if stale {
            resumable = (title, app)
            title = ""; artist = ""; artworkURL = nil; duration = 0; position = 0
        } else {
            resumable = nil
        }
    }

    /// Resumes the old paused media offered on the picker.
    func resume() {
        guard let r = resumable else { return }
        lastPlayed[r.app + "|" + r.title] = Date()
        if system != nil { NowPlaying.shared.send(.play) }
        else if let b = browser { browserCommand(.toggle, b) }
        else if !app.isEmpty { _ = Self.run("tell application \"\(app)\" to play") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refresh() }
    }

    /// Current position, extrapolated between polls.
    var livePosition: Double { position + (playing ? Date().timeIntervalSince(positionStamp) : 0) }

    func seek(by delta: Double) { seek(to: livePosition + delta) }

    /// Jump to a time. Browser tabs: set the <video> position in the page (Chrome ignores macOS seek requests).
    /// Apps: macOS Now Playing seek.
    func seek(to seconds: Double) {
        let t = min(max(0, seconds), max(duration, 0))
        position = t; positionStamp = Date()            // move the bar right away
        if let b = browser {
            DispatchQueue.global(qos: .userInitiated).async {
                BrowserMedia.seek(to: t, in: b)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.refresh() }
            }
        } else {
            NowPlaying.shared.seek(to: t)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.refresh() }
        }
    }

    func browserCommand(_ c: BrowserMedia.Command, _ b: BrowserMedia.State? = nil) {
        if c == .back10 || c == .forward10 { seek(by: c == .back10 ? -10 : 10); return }
        guard let b = b ?? browser else { return }
        if c == .toggle { playing.toggle() }   // feel instant
        DispatchQueue.global(qos: .userInitiated).async {
            BrowserMedia.send(c, to: b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.refresh() }
        }
    }

    func showSource() {
        if let b = browser { BrowserMedia.show(b); return }
        if let bundle = sourceBundle {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.activate(); return
        }
        let bundle = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.activate()
    }

    @discardableResult
    static func run(_ source: String) -> String? {
        var err: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&err).stringValue
    }
}
