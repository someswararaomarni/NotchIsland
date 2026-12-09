import Foundation

/// Codex plan limits, read from the `rate_limits` Codex writes into its session logs (~/.codex/sessions).
final class CodexLimits: ObservableObject {
    static let shared = CodexLimits()
    struct Window: Equatable { var percent: Double; var minutes: Int; var resetsAt: Date? }
    @Published private(set) var primary: Window?
    @Published private(set) var secondary: Window?
    @Published private(set) var plan: String?
    private var timer: Timer?

    var available: Bool { primary != nil || secondary != nil }

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let r = Self.read()
            DispatchQueue.main.async {
                self.primary = r.0; self.secondary = r.1; self.plan = r.2
            }
        }
    }

    /// Window label: "5 hours", "Weekly", "Monthly"…
    static func name(_ w: Window) -> String {
        switch w.minutes {
        case ..<1440: return "\(max(1, w.minutes / 60)) hours"
        case 1440..<2880: return "Daily"
        case ..<20000: return "Weekly"
        default: return "Monthly"
        }
    }

    private static func read() -> (Window?, Window?, String?) {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return (nil, nil, nil) }
        var newest: (URL, Date)?
        for case let u as URL in en where u.pathExtension == "jsonl" {
            let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if newest == nil || d > newest!.1 { newest = (u, d) }
        }
        guard let file = newest?.0, let h = try? FileHandle(forReadingFrom: file) else { return (nil, nil, nil) }
        defer { try? h.close() }
        // The last 512 KB is plenty to find the latest token_count event.
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 524_288 ? size - 524_288 : 0)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return (nil, nil, nil) }
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)),
                  let rl = find(obj) else { continue }
            func win(_ k: String) -> Window? {
                guard let w = rl[k] as? [String: Any], let p = (w["used_percent"] as? NSNumber)?.doubleValue else { return nil }
                let mins = (w["window_minutes"] as? NSNumber)?.intValue ?? 0
                var at: Date?
                if let t = (w["resets_at"] as? NSNumber)?.doubleValue { at = Date(timeIntervalSince1970: t) }
                else if let s = (w["resets_in_seconds"] as? NSNumber)?.doubleValue { at = Date().addingTimeInterval(s) }
                return Window(percent: p, minutes: mins, resetsAt: at)
            }
            return (win("primary"), win("secondary"), rl["plan_type"] as? String)
        }
        return (nil, nil, nil)
    }

    private static func find(_ o: Any) -> [String: Any]? {
        if let d = o as? [String: Any] {
            if let r = d["rate_limits"] as? [String: Any] { return r }
            for v in d.values { if let r = find(v) { return r } }
        } else if let a = o as? [Any] { for v in a { if let r = find(v) { return r } } }
        return nil
    }
}
