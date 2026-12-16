import AppKit
import IOKit.ps
import IOBluetooth

/// Starts every automatic live-activity source.
enum SystemActivities {
    static func start() {
        DownloadWatcher.shared.start()
        PowerWatcher.shared.start()
        AirPodsWatcher.shared.start()
        CallWatcher.shared.start()
    }

    /// Shows an activity for a few seconds, then removes it.
    static func flash(_ a: LiveActivity, seconds: Double = 6) {
        ActivityCenter.shared.upsert(a)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if ActivityCenter.shared.activities.first(where: { $0.id == a.id })?.updated ?? .distantFuture < Date().addingTimeInterval(-seconds + 0.5) {
                ActivityCenter.shared.remove(a.id)
            }
        }
    }
}

// MARK: - Downloads (Chrome .crdownload, Safari .download, Firefox .part)

final class DownloadWatcher {
    static let shared = DownloadWatcher()
    private var timer: Timer?
    private var active: [String: (url: URL, size: Int64, finalName: String, started: Date, lastAt: Date, speed: Double)] = [:]
    private let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    private static let partial = ["crdownload", "download", "part", "opdownload"]

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.scan() }
    }

    private func scan() {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey])) ?? []
        let now = Date()
        var seen = Set<String>()
        for url in items where Self.partial.contains(url.pathExtension.lowercased()) {
            let key = url.lastPathComponent
            seen.insert(key)
            let size = Self.size(of: url)
            let finalName = url.deletingPathExtension().lastPathComponent
            let prev = active[key]
            let dt = prev.map { now.timeIntervalSince($0.lastAt) } ?? 0
            let instant = (dt > 0.2 && prev != nil) ? max(0, Double(size - prev!.size) / dt) : (prev?.speed ?? 0)
            let speed = prev.map { $0.speed > 0 ? ($0.speed * 0.6 + instant * 0.4) : instant } ?? 0
            let started = prev?.started ?? now
            active[key] = (url, size, finalName, started, now, speed)
            let total = Self.expectedTotal(of: url)
            var a = ActivityCenter.shared.activities.first { $0.id == "dl-" + key } ??
                LiveActivity(id: "dl-" + key, kind: .download, title: finalName, icon: "arrow.down", color: Theme.accent)
            a.title = Self.displayName(finalName)
            a.started = started
            let fmt = { (n: Int64) in ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
            if let total, total > 0 {
                a.progress = min(1, Double(size) / Double(total))
                a.subtitle = "\(fmt(size)) of \(fmt(total))"
            } else {
                a.progress = nil
                a.subtitle = fmt(size)
            }
            if speed > 1024 {
                var d = fmt(Int64(speed)) + "/s"
                if let total, total > size {
                    let secs = Int(Double(total - size) / speed)
                    d += secs >= 60 ? " · \(secs / 60)m \(secs % 60)s left" : " · \(secs)s left"
                }
                a.detail = d
            } else {
                a.detail = nil
            }
            a.appBundleID = nil
            ActivityCenter.shared.upsert(a)
        }
        // Partial file gone → finished (or cancelled).
        for (key, info) in active where !seen.contains(key) {
            active.removeValue(forKey: key)
            var done = folder.appendingPathComponent(info.finalName)
            if !FileManager.default.fileExists(atPath: done.path) {
                // Chrome's "Unconfirmed 1234.crdownload" is renamed to the real name at the end: take the newest new file.
                done = Self.newestFile(in: folder, since: info.started.addingTimeInterval(-2)) ?? done
            }
            if FileManager.default.fileExists(atPath: done.path) {
                var a = LiveActivity(id: "dl-" + key, kind: .download, title: done.lastPathComponent,
                                     subtitle: ByteCountFormatter.string(fromByteCount: Self.size(of: done), countStyle: .file),
                                     icon: "checkmark", color: Theme.green)
                a.started = info.started
                a.finished = true
                a.progress = 1
                a.fileURL = done
                ActivityCenter.shared.upsert(a)
            } else {
                ActivityCenter.shared.remove("dl-" + key)
            }
        }
    }

    /// Safari keeps the total size in the .download bundle's Info.plist; Chrome/Firefox don't record it.
    private static func expectedTotal(of url: URL) -> Int64? {
        let plist = url.appendingPathComponent("Info.plist")
        guard let d = NSDictionary(contentsOf: plist) as? [String: Any] else { return nil }
        return (d["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
    }

    /// "Unconfirmed 123456" is Chrome's placeholder until it knows the name.
    private static func displayName(_ name: String) -> String {
        name.hasPrefix("Unconfirmed ") ? "Downloading…" : name
    }

    private static func newestFile(in folder: URL, since: Date) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey])) ?? []
        return items
            .filter { !partial.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
            .compactMap { u -> (URL, Date)? in
                let v = try? u.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                let d = max(v?.creationDate ?? .distantPast, v?.contentModificationDate ?? .distantPast)
                return d >= since ? (u, d) : nil
            }
            .max { $0.1 < $1.1 }?.0
    }

    private static func size(of url: URL) -> Int64 {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if !isDir.boolValue { return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        // Safari .download bundles hold the partial file inside.
        let inner = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return inner.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}

// MARK: - Charging

final class PowerWatcher {
    static let shared = PowerWatcher()
    private var wasOnAC: Bool?
    private var warnedLow = false
    private var timer: Timer?

    func start() {
        check()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.check() }
    }

    private func check() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let src = list.first,
              let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any] else { return }
        let percent = d[kIOPSCurrentCapacityKey] as? Int ?? 0
        let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let charging = d[kIOPSIsChargingKey] as? Bool ?? false
        defer { wasOnAC = onAC }

        if let was = wasOnAC, !was, onAC {
            let b = BatteryInfo.read()
            var sub = "\(percent)%"
            if b.adapterWatts != nil { sub += " · " + b.chargerTitle }
            if let t = b.timeLine, b.charging { sub += " · " + t.lowercased() }
            var a = LiveActivity(id: "power", kind: .custom,
                                 title: b.slowCharger && b.adapterWatts != nil ? "Slow charger" : (charging ? "Charging" : "Connected to power"),
                                 subtitle: sub, icon: b.slowCharger && b.adapterWatts != nil ? "tortoise.fill" : "bolt.fill",
                                 color: b.slowCharger && b.adapterWatts != nil ? Theme.orange : Theme.green)
            a.progress = Double(percent) / 100
            SystemActivities.flash(a, seconds: 5)
            Haptics.tick()
        }
        if !onAC && percent <= 15 && !warnedLow {
            warnedLow = true
            var a = LiveActivity(id: "power", kind: .custom, title: "Low battery", subtitle: "\(percent)% left",
                                 icon: "battery.25", color: Theme.red)
            a.progress = Double(percent) / 100
            SystemActivities.flash(a, seconds: 8)
            Feedback.play(.error)
        }
        if onAC { warnedLow = false }
    }
}

// MARK: - AirPods / headphones

final class AirPodsWatcher: NSObject {
    static let shared = AirPodsWatcher()
    private var connectNote: IOBluetoothUserNotification?

    func start() {
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? "Headphones"
        let isAudio = device.deviceClassMajor == 0x04     // kBluetoothDeviceClassMajorAudio
        guard isAudio || name.localizedCaseInsensitiveContains("airpods") || name.localizedCaseInsensitiveContains("buds") else { return }
        // Battery levels are private properties on newer macOS; read them only if present.
        func level(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)) else { return nil }
            let v = (device.value(forKey: key) as? NSNumber)?.intValue ?? 0
            return v > 0 ? v : nil
        }
        let parts = [("L", level("batteryPercentLeft")), ("R", level("batteryPercentRight")),
                     ("Case", level("batteryPercentCase")), ("", level("batteryPercentSingle"))]
            .compactMap { label, v in v.map { label.isEmpty ? "\($0)%" : "\(label) \($0)%" } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {   // give the device a moment to report battery
            var a = LiveActivity(id: "airpods", kind: .custom, title: name,
                                 subtitle: parts.isEmpty ? "Connected" : parts.joined(separator: " · "),
                                 icon: "airpodspro", color: .white)
            if let l = level("batteryPercentCombined") ?? level("batteryPercentLeft") { a.progress = Double(l) / 100 }
            SystemActivities.flash(a, seconds: 6)
            Haptics.tick()
        }
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
    }

    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        ActivityCenter.shared.remove("airpods")
        note.unregister()
    }
}

// MARK: - Calls (Zoom, Google Meet, FaceTime, Teams)

final class CallWatcher {
    static let shared = CallWatcher()
    private var timer: Timer?
    private var current: String?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.check() }
    }

    private func running(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    private func check() {
        DispatchQueue.global(qos: .utility).async {
            var call: (String, String, String?)?   // (title, bundle, url)
            // Zoom: the in-meeting helper process only exists during a meeting.
            let ps = Process(); let pipe = Pipe()
            ps.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); ps.arguments = ["-x", "CptHost"]
            ps.standardOutput = pipe; try? ps.run(); ps.waitUntilExit()
            if ps.terminationStatus == 0 { call = ("Zoom meeting", "us.zoom.xos", nil) }
            // Google Meet tab in a Chromium browser or Safari.
            if call == nil, let url = Self.meetTab() { call = ("Google Meet", "com.google.Chrome", url) }
            DispatchQueue.main.async { self.apply(call) }
        }
    }

    private func apply(_ call: (String, String, String?)?) {
        if let c = call {
            if current == nil { Haptics.tick() }
            current = c.0
            var a = ActivityCenter.shared.activities.first { $0.id == "call" } ??
                LiveActivity(id: "call", kind: .custom, title: c.0, subtitle: "In a call", icon: "video.fill", color: Theme.green)
            a.title = c.0
            a.appBundleID = c.1
            a.link = c.2.flatMap(URL.init(string:))
            ActivityCenter.shared.upsert(a)
        } else if current != nil {
            current = nil
            ActivityCenter.shared.remove("call")
        }
    }

    private static func meetTab() -> String? {
        for b in BrowserMedia.browsers where !NSRunningApplication.runningApplications(withBundleIdentifier: b.bundle).isEmpty {
            let src = """
            tell application "\(b.name)"
              repeat with w in windows
                repeat with t in tabs of w
                  set u to URL of t
                  if u contains "meet.google.com/" and (count of u) > 30 then return u
                end repeat
              end repeat
            end tell
            return ""
            """
            if let u = MusicController.run(src), !u.isEmpty { return u }
        }
        return nil
    }
}

// MARK: - Pomodoro

final class Pomodoro: ObservableObject {
    static let shared = Pomodoro()
    enum Phase: String { case focus = "Focus", short = "Short break", long = "Long break" }

    @Published private(set) var running = false
    @Published private(set) var phase: Phase = .focus
    @Published private(set) var round = 1
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published var focusMinutes = UserDefaults.standard.object(forKey: "focusMinutes") as? Int ?? 25 {
        didSet {
            UserDefaults.standard.set(focusMinutes, forKey: "focusMinutes")
            if !running && phase == .focus && round == 1 { total = TimeInterval(focusMinutes * 60); remaining = total }
        }
    }
    @Published var shortBreak = UserDefaults.standard.object(forKey: "shortBreak") as? Int ?? 5 {
        didSet { UserDefaults.standard.set(shortBreak, forKey: "shortBreak") }
    }
    @Published var longBreak = UserDefaults.standard.object(forKey: "longBreak") as? Int ?? 15 {
        didSet { UserDefaults.standard.set(longBreak, forKey: "longBreak") }
    }
    /// Start the next phase on its own when one ends; off = wait for you to press Resume.
    @Published var autoStart = UserDefaults.standard.object(forKey: "focusAutoStart") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoStart, forKey: "focusAutoStart") }
    }
    private var total: TimeInterval = 25 * 60
    private var endsAt: Date?
    private var timer: Timer?
    static let activityID = "pomodoro"

    var isActive: Bool { running || remaining < total }
    var progress: Double { total > 0 ? 1 - remaining / total : 0 }
    var clock: String { String(format: "%d:%02d", Int(remaining) / 60, Int(remaining) % 60) }

    func start(minutes: Int? = nil) {
        if let m = minutes { focusMinutes = m; phase = .focus; round = 1; setPhase(.focus) }
        if remaining <= 0 { setPhase(phase) }
        endsAt = Date().addingTimeInterval(remaining)
        running = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        publish()
    }

    func pause() {
        running = false
        timer?.invalidate()
        if let e = endsAt { remaining = max(0, e.timeIntervalSinceNow) }
        publish()
    }

    func stop() {
        running = false
        timer?.invalidate()
        round = 1
        setPhase(.focus)
        ActivityCenter.shared.remove(Self.activityID)
    }

    private func setPhase(_ p: Phase) {
        phase = p
        let mins: Int
        switch p {
        case .focus: mins = focusMinutes
        case .short: mins = shortBreak
        case .long: mins = longBreak
        }
        total = TimeInterval(mins * 60)
        remaining = total
    }

    private func tick() {
        guard let e = endsAt else { return }
        remaining = max(0, e.timeIntervalSinceNow)
        if remaining <= 0 { advance() } else { publish() }
    }

    private func advance() {
        // (The pop-open below plays the sound.)
        let finished = phase
        if phase == .focus {
            setPhase(round % 4 == 0 ? .long : .short)
        } else {
            round += 1
            setPhase(.focus)
        }
        NotificationStore.shared.add(local: NotificationItem(
            id: "pomo-\(UUID().uuidString)", bundle: "NotchIsland",
            title: "\(finished.rawValue) done", subtitle: "", body: "Next: \(phase.rawValue)", date: Date()))
        endsAt = Date().addingTimeInterval(remaining)
        if !autoStart { running = false; timer?.invalidate() }
        publish()
        // Pop the island open on the timer for a few seconds so the round end is hard to miss.
        if let a = ActivityCenter.shared.activities.first(where: { $0.id == Self.activityID }) {
            ActivityCenter.shared.onNeedsAttention?(a)
        }
    }

    private func publish() {
        let m = Int(remaining) / 60, s = Int(remaining) % 60
        var a = LiveActivity(id: Self.activityID, kind: .timer,
                             title: "\(phase.rawValue) \(String(format: "%d:%02d", m, s))",
                             subtitle: "Round \(round) of 4" + (running ? "" : " · paused"),
                             icon: phase == .focus ? "timer" : "cup.and.saucer.fill",
                             color: phase == .focus ? Theme.green : Color(red: 0.4, green: 0.7, blue: 1))
        a.progress = total > 0 ? 1 - remaining / total : 0
        ActivityCenter.shared.upsert(a)
    }
}

import SwiftUI
