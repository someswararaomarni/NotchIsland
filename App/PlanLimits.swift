import Foundation
import Security
import SwiftUI

/// Your Claude plan's 5-hour and 7-day limits (percent used and when they reset).
/// Opt-in: reads Claude Code's own login from the Keychain (macOS asks once) and asks Anthropic's usage endpoint,
/// the same call Claude Code makes. The token is used only for that request and is never stored or logged by NotchIsland.
final class PlanLimits: ObservableObject {
    static let shared = PlanLimits()
    struct Window: Equatable { var percent: Double; var resetsAt: Date? }
    enum State: Equatable { case off, loading, ready, noCLILogin, needsLogin, noAccess, failed(String) }

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "planLimits")
            if enabled { refresh(force: true) } else { five = nil; seven = nil; state = .off; updated = nil }
        }
    }
    @Published private(set) var five: Window?
    @Published private(set) var seven: Window?
    @Published private(set) var state: State = .off
    @Published private(set) var updated: Date?

    private var timer: Timer?
    private var watching = 0
    private var inFlight = false

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "planLimits")
        if enabled { state = .loading }
    }

    /// Call from onAppear / onDisappear of anything that shows the limits.
    func watch() {
        watching += 1
        guard enabled else { return }
        refresh(force: false)
        if timer == nil { timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refresh(force: false) } }
    }
    func unwatch() {
        watching = max(0, watching - 1)
        if watching == 0 { timer?.invalidate(); timer = nil }
    }

    func refresh(force: Bool) {
        guard enabled, !inFlight else { return }
        if !force, let u = updated, Date().timeIntervalSince(u) < 120 { return }
        inFlight = true
        if five == nil { state = .loading }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.fetch()
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                switch result {
                case .success(let (f, s)):
                    self.warnIfNear(old: self.five, new: f, "5-hour")
                    self.warnIfNear(old: self.seven, new: s, "weekly")
                    self.five = f; self.seven = s; self.updated = Date(); self.state = .ready
                    if self.timer == nil, self.watching > 0 {
                        self.timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refresh(force: false) }
                    }
                case .failure(let e):
                    self.state = e.state
                }
            }
        }
    }

    // MARK: Keychain + request (runs off the main thread: the Keychain prompt blocks until you answer)

    private struct Failure: Error { let state: State }

    private static func token() -> Result<String, Failure> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        switch status {
        case errSecSuccess: break
        case errSecItemNotFound: return .failure(Failure(state: .noCLILogin))
        case errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed: return .failure(Failure(state: .noAccess))
        default: return .failure(Failure(state: .failed("Keychain error \(status)")))
        }
        guard let data = out as? Data,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return .failure(Failure(state: .needsLogin)) }
        if let exp = oauth["expiresAt"] as? Double, Date(timeIntervalSince1970: exp / 1000) < Date() {
            return .failure(Failure(state: .needsLogin))      // expired: Claude Code refreshes it the next time you use it
        }
        return .success(token)
    }

    private static func fetch() -> Result<(Window?, Window?), Failure> {
        let token: String
        switch Self.token() {
        case .success(let t): token = t
        case .failure(let f): return .failure(f)
        }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!, timeoutInterval: 12)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("NotchIsland", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var data: Data?, code = 0, err: Error?
        URLSession.shared.dataTask(with: req) { d, r, e in data = d; code = (r as? HTTPURLResponse)?.statusCode ?? 0; err = e; sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 14)
        if let err { return .failure(Failure(state: .failed(err.localizedDescription))) }
        if code == 401 || code == 403 { return .failure(Failure(state: .needsLogin)) }
        if code == 429 { return .failure(Failure(state: .failed("Too many requests, will retry"))) }
        guard code == 200, let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(Failure(state: .failed("Unexpected answer (\(code))")))
        }
        let f = window(json["five_hour"]), s = window(json["seven_day"])
        if f == nil && s == nil { return .failure(Failure(state: .failed("No limits in the answer"))) }
        return .success((f, s))
    }

    private static func window(_ any: Any?) -> Window? {
        guard let d = any as? [String: Any] else { return nil }
        let pct = (d["utilization"] as? Double) ?? (d["utilization"] as? Int).map(Double.init)
        guard let pct else { return nil }
        var date: Date?
        if let s = d["resets_at"] as? String {
            let a = ISO8601DateFormatter(); a.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let b = ISO8601DateFormatter(); b.formatOptions = [.withInternetDateTime]
            date = a.date(from: s) ?? b.date(from: s)
        }
        return Window(percent: min(max(pct, 0), 100), resetsAt: date)
    }

    // MARK: Text helpers

    /// One heads-up when a window first passes 90%.
    private func warnIfNear(old: Window?, new: Window?, _ name: String) {
        guard let n = new, n.percent >= 90, (old?.percent ?? 0) < 90, old != nil else { return }
        NotificationStore.shared.add(local: NotificationItem(
            id: "limit-\(name)-\(UUID().uuidString)", bundle: "NotchIsland",
            title: "Claude \(name) limit at \(Int(n.percent.rounded()))%", subtitle: "",
            body: "Resets " + Self.resetText(n.resetsAt, long: true), date: Date()))
    }

    static func resetText(_ d: Date?, long: Bool) -> String {
        guard let d else { return "" }
        let s = d.timeIntervalSinceNow
        if s <= 0 { return "resetting" }
        let m = Int(s / 60)
        if !long { return m >= 60 ? "\(m / 60) h \(m % 60) m" : "\(m) min" }
        return Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened)
            : d.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    static func color(_ pct: Double) -> Color { pct >= 90 ? Theme.red : (pct >= 70 ? Theme.orange : Color(red: 0.85, green: 0.47, blue: 0.34)) }
}

/// Controls › Settings: turn plan limits on, with an honest explanation.
struct PlanLimitsRow: View {
    @ObservedObject var p = PlanLimits.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "gauge.with.dots.needle.67percent").frame(width: 32, height: 32)
                    .background(Color(red: 0.85, green: 0.47, blue: 0.34).opacity(p.enabled ? 0.9 : 0.25), in: Circle())
                    .foregroundStyle(p.enabled ? .white : Color(red: 0.85, green: 0.47, blue: 0.34))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Claude plan limits").font(.system(size: 13, weight: .bold))
                    Text(status).font(.system(size: 11)).foregroundStyle(color)
                }
                Spacer()
                GlassSwitch(isOn: Binding(get: { p.enabled }, set: { p.enabled = $0 }))
            }
            if !p.enabled {
                Text("Shows how much of your 5-hour and 7-day limit you've used. Reads Claude Code's login from your Keychain (macOS asks once) and asks Anthropic, the same request Claude Code makes. Nothing is stored or sent anywhere else.")
                    .font(.system(size: 10.5)).foregroundStyle(Theme.ink3).padding(.leading, 42)
            }
        }
    }
    private var status: String {
        switch p.state {
        case .off: return "Off"
        case .loading: return "Loading…"
        case .ready: return "On · updated " + (p.updated.map { Relative.ago($0) + " ago" } ?? "now").replacingOccurrences(of: "now ago", with: "just now")
        case .noCLILogin: return "Needs Claude Code in Terminal: run claude, then /login"
        case .needsLogin: return "Login expired: run claude in Terminal once, then try again"
        case .noAccess: return "Keychain access was declined. Turn this off and on to be asked again"
        case .failed(let m): return m
        }
    }
    private var color: Color {
        switch p.state { case .noCLILogin, .needsLogin, .noAccess, .failed: return Theme.orange; default: return Theme.ink2 }
    }
}

/// Controls › Settings: how the last Claude approvals ended (so you can see terminal answers and quick reasons working).
final class ApprovalLog: ObservableObject {
    static let shared = ApprovalLog()
    struct Entry: Identifiable { let id = UUID(); let text: String; let date: Date }
    @Published private(set) var entries: [Entry] = []
    func add(_ text: String) {
        DispatchQueue.main.async { self.entries = Array(([Entry(text: text, date: Date())] + self.entries).prefix(4)) }
    }
}

struct ApprovalLogRow: View {
    @ObservedObject var log = ApprovalLog.shared
    var body: some View {
        if !log.entries.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Recent Claude approvals").font(Theme.sm(.semibold)).foregroundStyle(Theme.ink2)
                ForEach(log.entries) { e in
                    HStack(spacing: 6) {
                        Text(e.text).font(.system(size: 11)).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        Text(Relative.ago(e.date)).font(.system(size: 10)).foregroundStyle(Theme.ink3)
                    }
                }
            }
        }
    }
}

/// Controls › Settings: reply test mode.
struct ReplyTestRow: View {
    @State private var on = UserDefaults.standard.bool(forKey: "replyDryRun")
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Reply test mode").font(.system(size: 13, weight: .bold))
                Text("WhatsApp replies are typed into the chat but not sent, so you can check them first")
                    .font(.system(size: 11)).foregroundStyle(Theme.ink2)
            }
            Spacer()
            GlassSwitch(isOn: Binding(get: { on }, set: { on = $0; UserDefaults.standard.set($0, forKey: "replyDryRun") }))
        }
    }
}
