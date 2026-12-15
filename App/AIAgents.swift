import AppKit
import SwiftUI

// MARK: - Approval card (command / file edit / plan)

struct ApprovalCard: View {
    let activity: LiveActivity
    @ObservedObject private var tint = Tint.shared
    @State private var note = ""
    @State private var noting = false
    @FocusState private var focus: Bool

    private var ap: Approval { activity.approval ?? Approval(kind: .other, tool: "Tool") }
    private var accent: Color { activity.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if noting { noteField.transition(.opacity.combined(with: .move(edge: .bottom))) }
            actions
        }
    }

    // "Claude Code wants to edit · NotchIsland" + living dot
    private var header: some View {
        HStack(spacing: 9) {
            ZStack {
                if let icon = AppIcons.agentIcon(for: activity) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                else { Image(systemName: activity.icon).foregroundStyle(accent) }
            }
            .frame(width: 30, height: 30)
            .background(GlassTile(tint: accent, radius: 8))
            .overlay(alignment: .bottomTrailing) {
                if let host = AppIcons.hostIcon(for: activity) {
                    Image(nsImage: host).resizable().frame(width: 14, height: 14).offset(x: 4, y: 4)
                        .help("Running in \(FileManager.default.displayName(atPath: NSWorkspace.shared.urlForApplication(withBundleIdentifier: activity.appBundleID ?? "")?.path ?? "").replacingOccurrences(of: ".app", with: ""))")
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("\(activity.title) \(verb)").font(.system(size: 15 * Appearance.shared.textScale, weight: .bold)).lineLimit(1)
                Text(activity.subtitle.isEmpty ? ap.tool : "\(activity.subtitle) · \(ap.tool)").font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 5) {
                PulseDot(color: Theme.orange)
                Text("Waiting for you").font(Theme.sm(.semibold)).foregroundStyle(Theme.orange)
            }
        }
    }

    private var verb: String {
        switch ap.kind {
        case .command: return "wants to run a command"
        case .edit: return ap.added > 0 && ap.removed == 0 && ["Write", "write_file", "write_to_file"].contains(ap.tool) ? "wants to create a file" : "wants to edit a file"
        case .plan: return "has a plan"
        case .question: return "is asking"
        case .other: return "wants to use \(ap.tool)"
        }
    }

    @ViewBuilder private var content: some View {
        switch ap.kind {
        case .command:
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 8) {
                    Text("$").foregroundStyle(accent)
                    Text(ap.command ?? "").foregroundStyle(Color(white: 0.92)).lineLimit(3).textSelection(.enabled)
                }
                .font(.system(size: 12.5, design: .monospaced))
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.4)))
                .overlay(alignment: .leading) { Rectangle().fill(accent).frame(width: 2).padding(.vertical, 4) }
                if let r = ap.reason { Label(r, systemImage: "text.bubble").font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1) }
            }
        case .edit:
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                    Text(ap.file.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "file").font(.system(size: 11.5, weight: .medium, design: .monospaced)).lineLimit(1).truncationMode(.head)
                    Spacer()
                    Text("+\(ap.added)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Theme.green)
                    Text("−\(ap.removed)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(Theme.red)
                }
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(ap.diff.prefix(80).enumerated()), id: \.offset) { _, l in
                            HStack(spacing: 6) {
                                Text(String(l.sign)).frame(width: 10)
                                Text(l.text.isEmpty ? " " : l.text).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(l.sign == "+" ? Color(red: 0.6, green: 0.95, blue: 0.65) : Color(red: 1, green: 0.65, blue: 0.62))
                            .padding(.horizontal, 8).padding(.vertical, 1.5)
                            .background((l.sign == "+" ? Theme.green : Theme.red).opacity(0.14))
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.4)))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        case .plan:
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(ap.plan.prefix(12).enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1)").font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
                                .background(Circle().fill(accent.opacity(0.25))).foregroundStyle(accent)
                            Text(step).font(Theme.md(.regular)).foregroundStyle(Theme.ink).lineLimit(2)
                        }
                    }
                    if ap.plan.count > 12 { Text("+\(ap.plan.count - 12) more steps").font(Theme.sm()).foregroundStyle(Theme.ink3) }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(GlassTile(tint: nil, radius: 10))
        case .question:
            VStack(alignment: .leading, spacing: 8) {
                if let q = ap.reason, !q.isEmpty {
                    Text(q).font(Theme.md(.medium)).foregroundStyle(Theme.ink).lineLimit(3)
                }
                if !ap.plan.isEmpty {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(ap.plan, id: \.self) { opt in
                                Button { answer(.deny(opt)) } label: {
                                    HStack(spacing: 8) {
                                        Circle().strokeBorder(accent.opacity(0.8), lineWidth: 1.5).frame(width: 12, height: 12)
                                        Text(opt).font(Theme.md(.regular)).foregroundStyle(Theme.ink).lineLimit(2)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }
                }
            }
        case .other:
            Text(ap.reason ?? activity.detail ?? ap.tool).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.4)))
        }
    }

    private var noteField: some View {
        HStack(spacing: 6) {
            Image(systemName: "text.bubble.fill").font(.system(size: 11)).foregroundStyle(accent)
            TextField(ap.kind == .plan ? "What should \(activity.title) change in the plan?" : "Tell \(activity.title) what to do instead…", text: $note)
                .textFieldStyle(.plain).font(Theme.md(.regular)).focused($focus)
                .onSubmit { answer(.deny(note)) }
            Button { answer(.deny(note)) } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)).foregroundStyle(note.isEmpty ? Theme.ink3 : accent)
            }
            .buttonStyle(.plain).disabled(note.isEmpty)
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(accent.opacity(0.5)))
    }

    /// Design J: one Allow button plus one-tap reasons to say no (Claude gets the reason and tries again).
    private var actions: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                if ap.kind == .question {
                    chip(noting ? "Cancel" : "Type answer…", icon: noting ? "xmark" : "square.and.pencil", dashed: true) { toggleNote() }
                    Spacer(minLength: 0)
                    if let b = activity.appBundleID {
                        Button {
                            ActivityCenter.shared.answer(activity.id, .allow)
                            AppIcons.activate(b)
                        } label: {
                            Label("Open in Antigravity", systemImage: "sparkles")
                                .font(.system(size: 12, weight: .bold))
                                .padding(.horizontal, 13).frame(height: 30)
                                .background(Capsule().fill(LinearGradient(colors: [accent, accent.opacity(0.78)], startPoint: .top, endPoint: .bottom)))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(PressableStyle())
                    }
                } else {
                Button { answer(.allow) } label: {
                    Label(ap.kind == .plan ? "Approve plan" : (ap.kind == .edit ? "Allow edit" : "Allow"), systemImage: "checkmark")
                        .font(.system(size: 12.5, weight: .bold))
                        .padding(.horizontal, 15).frame(height: 30)
                        .background(Capsule().fill(LinearGradient(colors: [accent, accent.opacity(0.78)], startPoint: .top, endPoint: .bottom)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25)))
                        .shadow(color: accent.opacity(0.5), radius: 8, y: 2)
                        .foregroundStyle(.white)
                }
                .buttonStyle(PressableStyle()).keyboardShortcut(.defaultAction)
                if ap.canAlwaysAllow, ap.kind != .plan {
                    chip("Always allow", icon: "checkmark.seal", filled: true) { answer(.allowAlways) }
                        .help("Like \"Yes, and don't ask again\" in the terminal")
                }
                ForEach(reasons, id: \.self) { r in chip(r) { answer(.deny(r)) } }
                chip(noting ? "Cancel" : "Type…", icon: noting ? "xmark" : "square.and.pencil", dashed: true) { toggleNote() }
                Spacer(minLength: 0)
                if let b = activity.appBundleID {
                    if activity.id.hasPrefix("agy-") {
                        chip("Ask in app", icon: "sparkles") {
                            ActivityCenter.shared.answer(activity.id, .terminal)
                            AppIcons.activate(b)
                        }
                        .help("Ask in Antigravity instead")
                    } else {
                        Button {
                            ActivityCenter.shared.answer(activity.id, .terminal)
                            AppIcons.activate(b)
                        } label: { Image(systemName: "terminal") }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink2)
                        .help("Answer in \(activity.title) instead")
                    }
                }
                }
            }
            if !noting, ap.kind != .question {
                Button { answer(.deny(nil)) } label: {
                    Text("Deny · Esc").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.red.opacity(0.85))
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }
        }
    }

    /// Ready-made reasons that fit what Claude is asking for.
    private var reasons: [String] {
        let cmd = (ap.command ?? "").lowercased()
        switch ap.kind {
        case .command:
            if cmd.contains("git push") { return ["Push to a branch", "Run tests first"] }
            if cmd.contains("rm ") || cmd.contains("delete") { return ["Don't delete that", "Explain first"] }
            if cmd.contains("install") || cmd.contains("brew") || cmd.contains("npm i") { return ["Don't install that", "Not now"] }
            return ["Explain first", "Not now"]
        case .edit: return ["Smaller change", "Don't touch this file"]
        case .plan: return ["Simplify it", "Add tests", "Ask me first"]
        case .question: return []
        case .other: return ["Not now", "Explain first"]
        }
    }

    private func chip(_ t: String, icon: String? = nil, filled: Bool = false, dashed: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
                Text(t).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 11).frame(height: 28)
            .foregroundStyle(dashed ? Theme.ink2 : Theme.ink)
            .background(Capsule().fill(Color.white.opacity(filled ? 0.13 : (dashed ? 0.04 : 0.08))))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 3] : [])))
            .fixedSize()
        }
        .buttonStyle(PressableStyle())
    }

    private func toggleNote() {
        withAnimation(Motion.content) { noting.toggle() }
        if noting { DispatchQueue.main.async { focus = true } }
        else if !note.isEmpty { answer(.deny(note)) }
    }

    private func answer(_ a: ActivityCenter.PermissionAnswer) {
        if case .deny = a { Feedback.play(.tap) } else { Feedback.play(.done) }
        ActivityCenter.shared.answer(activity.id, a)
    }
}

// MARK: - Usage (from Claude Code's own session logs on this Mac)

final class AIUsage: ObservableObject {
    static let shared = AIUsage()
    struct Snapshot: Equatable {
        var windowStart: Date?          // current 5-hour window
        var windowTokens = 0
        var windowMessages = 0
        var todayTokens = 0
        var weekTokens = 0
        var perDay: [Int] = Array(repeating: 0, count: 7)      // oldest → today
        var perHour: [Int] = Array(repeating: 0, count: 24)    // last 24 h, oldest → now
        var topProjects: [(String, Int)] = []
        var model: String?
        static func == (a: Snapshot, b: Snapshot) -> Bool { a.windowTokens == b.windowTokens && a.weekTokens == b.weekTokens && a.windowStart == b.windowStart }
        var resetsAt: Date? { windowStart.map { $0.addingTimeInterval(5 * 3600) } }
    }
    @Published private(set) var snap = Snapshot()
    @Published private(set) var codexSnap = Snapshot()
    @Published private(set) var agySnap = Snapshot()
    @Published private(set) var loaded = false
    private var timer: Timer?
    private var watching = 0

    func snapshot(for provider: String) -> Snapshot {
        switch provider {
        case "codex": return codexSnap
        case "antigravity": return agySnap
        default: return snap
        }
    }

    func watch() { watching += 1; if timer == nil { refresh(); timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() } } }
    func unwatch() { watching = max(0, watching - 1); if watching == 0 { timer?.invalidate(); timer = nil } }

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let (claude, codex, agy) = Self.scanLock.withLock {
                (Self.scan(), Self.scanCodex(), Self.scanAntigravity())
            }
            DispatchQueue.main.async {
                if claude != self.snap || !self.loaded { self.snap = claude }
                if codex != self.codexSnap || !self.loaded { self.codexSnap = codex }
                if agy != self.agySnap || !self.loaded { self.agySnap = agy }
                self.loaded = true
            }
        }
    }

    private struct Event { let date: Date; let tokens: Int; let project: String; let id: String; let model: String? }
    /// Per-file cache: how far we've read and what we found, so each refresh only parses new lines.
    private static var cache: [String: (offset: UInt64, events: [Event])] = [:]
    private static let scanLock = NSLock()

    private static func scan() -> Snapshot {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let files = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "jsonl" && ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > weekAgo }
        let usageKey = Data("\"usage\"".utf8), assistantKey = Data("\"assistant\"".utf8)
        var live = Set<String>()
        for f in files {
            live.insert(f.path)
            let size = UInt64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            var entry = cache[f.path] ?? (0, [])
            if size < entry.offset { entry = (0, []) }              // file was rewritten
            guard size > entry.offset, let h = try? FileHandle(forReadingFrom: f) else { cache[f.path] = entry; continue }
            try? h.seek(toOffset: entry.offset)
            let data = (try? h.readToEnd()) ?? Data()
            try? h.close()
            guard let lastNL = data.lastIndex(of: 0x0A) else { cache[f.path] = entry; continue }   // wait for a complete line
            let rel = f.path.replacingOccurrences(of: root.path + "/", with: "")
            let folder = rel.components(separatedBy: "/").first ?? "?"
            let project = folder.components(separatedBy: "-").filter { !$0.isEmpty }.last ?? folder
            var start = data.startIndex
            while start <= lastNL {
                let end = data[start...lastNL].firstIndex(of: 0x0A) ?? lastNL
                let line = data[start..<end]
                start = end + 1
                guard line.range(of: usageKey) != nil, line.range(of: assistantKey) != nil,
                      let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let msg = d["message"] as? [String: Any], let u = msg["usage"] as? [String: Any],
                      let ts = (d["timestamp"] as? String).flatMap(iso.date) else { continue }
                let tokens = (u["input_tokens"] as? Int ?? 0) + (u["output_tokens"] as? Int ?? 0) + (u["cache_creation_input_tokens"] as? Int ?? 0)
                let mid = (msg["id"] as? String) ?? (d["uuid"] as? String) ?? UUID().uuidString
                entry.events.append(Event(date: ts, tokens: tokens, project: project, id: mid, model: msg["model"] as? String))
            }
            entry.offset += UInt64(lastNL - data.startIndex + 1)
            entry.events.removeAll { $0.date < weekAgo }
            cache[f.path] = entry
        }
        cache = cache.filter { live.contains($0.key) }

        var events: [(Date, Int, String, String?)] = []
        var seen = Set<String>()
        for e in cache.values.flatMap(\.events) where e.date > weekAgo {
            guard seen.insert(e.id).inserted else { continue }
            events.append((e.date, e.tokens, e.project, e.model))
        }
        return buildSnapshot(events: events, filterHexProjects: true)
    }

    private static func scanCodex() -> Snapshot {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        let isoFrac = ISO8601DateFormatter(); isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime]
        let files = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "jsonl" && ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > weekAgo }
        var events: [(Date, Int, String, String?)] = []
        for f in files {
            guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
            var project = "Codex"
            var model: String?
            for line in text.split(separator: "\n") {
                guard let d = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                let type = d["type"] as? String ?? ""
                let p = d["payload"] as? [String: Any] ?? [:]
                if type == "session_meta" || type == "turn_context" {
                    if let cwd = p["cwd"] as? String, !cwd.isEmpty { project = URL(fileURLWithPath: cwd).lastPathComponent }
                    if let m = p["model"] as? String, !m.isEmpty { model = m }
                } else if type == "event_msg", (p["type"] as? String) == "token_count",
                          let tsStr = d["timestamp"] as? String,
                          let ts = isoFrac.date(from: tsStr) ?? iso.date(from: tsStr),
                          ts > weekAgo,
                          let info = p["info"] as? [String: Any],
                          let last = info["last_token_usage"] as? [String: Any] {
                    let tokens = (last["total_tokens"] as? Int)
                        ?? ((last["input_tokens"] as? Int ?? 0) + (last["output_tokens"] as? Int ?? 0))
                    if tokens > 0 { events.append((ts, tokens, project, model)) }
                }
            }
        }
        return buildSnapshot(events: events, filterHexProjects: false)
    }

    private static func scanAntigravity() -> Snapshot {
        let brain = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/brain")
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        let isoFrac = ISO8601DateFormatter(); isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime]

        var titles: [String: String] = [:]
        if let root = AntigravityDaemon.post(service: "product.v1.ConversationService", method: "ListConversations", body: ["pageSize": 50, "includeArchived": true]),
           let convs = root["conversations"] as? [[String: Any]] {
            for c in convs {
                guard let id = c["id"] as? String else { continue }
                let ann = (c["annotations"] as? [String: Any])?["title"] as? String ?? ""
                let sum = (c["state"] as? [String: Any])?["summary"] as? String ?? ""
                let label = ann.isEmpty ? String(sum.prefix(36)) : ann
                if !label.isEmpty { titles[id] = label }
            }
        }

        let dirs = (try? FileManager.default.contentsOfDirectory(at: brain, includingPropertiesForKeys: nil)) ?? []
        var events: [(Date, Int, String, String?)] = []
        for dir in dirs {
            let log = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
            let mod = (try? log.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            guard mod > weekAgo, let text = try? String(contentsOf: log, encoding: .utf8) else { continue }
            let convID = dir.lastPathComponent
            let label = titles[convID] ?? "Session \(convID.prefix(6))"
            for line in text.split(separator: "\n") where line.contains("\"input_tokens\"") {
                guard let d = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let tsStr = d["created_at"] as? String,
                      let ts = iso.date(from: tsStr) ?? isoFrac.date(from: tsStr),
                      ts > weekAgo else { continue }
                let tokens = (d["input_tokens"] as? Int ?? 0) + (d["output_tokens"] as? Int ?? 0)
                if tokens > 0 { events.append((ts, tokens, label, d["model"] as? String)) }
            }
        }
        return buildSnapshot(events: events, filterHexProjects: false)
    }

    private static func buildSnapshot(events raw: [(Date, Int, String, String?)], filterHexProjects: Bool) -> Snapshot {
        let sorted = raw.sorted { $0.0 < $1.0 }
        var models: [String: Int] = [:]
        let fiveHoursAgo = Date().addingTimeInterval(-5 * 3600)
        for e in sorted {
            if let m = e.3, !m.hasPrefix("<"), e.0 > fiveHoursAgo { models[m, default: 0] += e.1 }
        }
        var s = Snapshot(); s.model = models.max { $0.value < $1.value }?.key
        var start: Date?
        for e in sorted { if start == nil || e.0 >= start!.addingTimeInterval(5 * 3600) { start = e.0 } }
        if let st = start, st.addingTimeInterval(5 * 3600) > Date() { s.windowStart = st }
        let cal = Calendar.current, now = Date(), today = cal.startOfDay(for: now)
        var proj: [String: Int] = [:]
        for e in sorted {
            s.weekTokens += e.1
            if let st = s.windowStart, e.0 >= st { s.windowTokens += e.1; s.windowMessages += 1 }
            if e.0 >= today { s.todayTokens += e.1 }
            let dayIdx = 6 - (cal.dateComponents([.day], from: cal.startOfDay(for: e.0), to: today).day ?? 7)
            if (0..<7).contains(dayIdx) { s.perDay[dayIdx] += e.1 }
            let hrs = Int(now.timeIntervalSince(e.0) / 3600)
            if hrs < 24 { s.perHour[23 - hrs] += e.1 }
            proj[e.2, default: 0] += e.1
        }
        let filtered = filterHexProjects
            ? proj.filter { $0.key.range(of: "^[0-9a-f]{5,}$", options: .regularExpression) == nil }
            : proj
        s.topProjects = filtered.sorted { $0.value > $1.value }.prefix(3).map { ($0.key, $0.value) }
        return s
    }

    static func fmt(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000) : (n >= 1000 ? String(format: "%.0fK", Double(n) / 1000) : "\(n)")
    }
}

/// AI page: usage for the current 5-hour window and the week, plus every running agent session.
struct AIPageClassic: View {
    @ObservedObject var u = AIUsage.shared
    @ObservedObject var plan = PlanLimits.shared
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject private var tint = Tint.shared
    private let claude = Color(red: 0.85, green: 0.47, blue: 0.34)

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            windowTile.frame(width: 250)
            VStack(spacing: 8) {
                weekTile
                sessionsTile
            }
        }
        .onAppear { u.watch(); plan.watch() }
        .onDisappear { u.unwatch(); plan.unwatch() }
    }

    private var windowTile: some View {
        let s = u.snap
        let left = s.resetsAt.map { max(0, $0.timeIntervalSinceNow) } ?? 0
        let five = plan.five
        let progress = five.map { $0.percent / 100 } ?? (s.windowStart == nil ? 0 : 1 - left / (5 * 3600))
        let ringColor = five.map { PlanLimits.color($0.percent) } ?? claude
        return VStack(alignment: .leading, spacing: 8) {
            label("5-hour window", "clock.arrow.circlepath")
            HStack(spacing: 14) {
                ProgressRing(progress: progress, color: ringColor, size: 84, line: 8) {
                    VStack(spacing: 1) {
                        Text(five.map { "\(Int($0.percent.rounded()))%" } ?? (!u.loaded ? "…" : (s.windowStart == nil ? "–" : AIUsage.fmt(s.windowTokens))))
                            .font(.system(size: 21, weight: .bold)).monospacedDigit()
                            .contentTransition(.numericText())
                        Text(five == nil ? "tokens" : "used").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.ink2)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    if let f = five, let r = f.resetsAt {
                        Text("Resets in").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                        Text(PlanLimits.resetText(r, long: false)).font(.system(size: 19, weight: .bold)).monospacedDigit()
                        Text("at \(r.formatted(date: .omitted, time: .shortened)) · \(AIUsage.fmt(s.windowTokens)) tokens")
                            .font(.system(size: 11)).foregroundStyle(Theme.ink2)
                    } else if let r = s.resetsAt {
                        Text("Resets in").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                        Text(dur(left)).font(.system(size: 19, weight: .bold)).monospacedDigit()
                        Text("at \(r.formatted(date: .omitted, time: .shortened)) · \(s.windowMessages) replies")
                            .font(.system(size: 11)).foregroundStyle(Theme.ink2)
                    } else {
                        Text("No window running").font(.system(size: 15, weight: .bold))
                        Text("Starts with your next message").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                    }
                }
            }
            if !plan.enabled {
                Button { plan.enabled = true } label: {
                    Label("Show plan limits", systemImage: "gauge.with.dots.needle.67percent").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(claude)
                .help("Reads Claude Code's login from your Keychain (macOS asks once) to show your 5-hour and 7-day limits")
            } else if plan.state == .needsLogin || plan.state == .noCLILogin {
                Text("Sign in to Claude Code to see limits").font(.system(size: 10.5)).foregroundStyle(Theme.orange)
            }
            Spark(values: s.perHour.map(Double.init), color: claude, max: nil).frame(height: 26)
            HStack {
                Text("Last 24 h").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.ink3)
                Spacer()
                if let m = s.model {
                    Text(Self.prettyModel(m)).font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7).frame(height: 18)
                        .background(Capsule().fill(claude.opacity(0.2))).foregroundStyle(claude)
                }
            }
        }
        .padding(12).frame(maxHeight: .infinity, alignment: .topLeading)
        .background(GlassTile(tint: s.windowStart != nil ? claude : nil, radius: 12))
    }

    private var weekTile: some View {
        let s = u.snap
        let mx = max(s.perDay.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 6) {
            if let w = plan.seven {
                HStack(spacing: 8) {
                    Text("7-day limit").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.1))
                            Capsule().fill(PlanLimits.color(w.percent)).frame(width: g.size.width * w.percent / 100)
                        }
                    }
                    .frame(height: 6)
                    Text("\(Int(w.percent.rounded()))%").font(.system(size: 13, weight: .bold)).monospacedDigit()
                    if let r = w.resetsAt { Text("resets \(PlanLimits.resetText(r, long: true))").font(.system(size: 10.5)).foregroundStyle(Theme.ink3) }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                label("Last 7 days", "chart.bar.fill")
                Spacer()
                stat("Today", AIUsage.fmt(s.todayTokens))
                stat("Week", AIUsage.fmt(s.weekTokens))
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(i == 6 ? claude : claude.opacity(0.45))
                            .frame(height: max(3, 34 * CGFloat(s.perDay[i]) / CGFloat(mx)))
                        Text(dayLetter(i)).font(.system(size: 10, weight: i == 6 ? .bold : .medium)).foregroundStyle(i == 6 ? Theme.ink : Theme.ink3)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 48, alignment: .bottom)
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: s.weekTokens)
            if !s.topProjects.isEmpty {
                HStack(spacing: 5) {
                    ForEach(Array(s.topProjects.enumerated()), id: \.offset) { _, p in
                        Text("\(p.0) · \(AIUsage.fmt(p.1))").font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                            .padding(.horizontal, 7).frame(height: 19)
                            .background(Capsule().fill(Color.white.opacity(0.08))).foregroundStyle(Theme.ink2)
                    }
                }
            }
        }
        .padding(10).background(GlassTile(tint: nil, radius: 12))
    }

    private var sessionsTile: some View {
        let agents = live.sorted.filter { $0.kind == .agent }
        return VStack(alignment: .leading, spacing: 5) {
            label("Sessions · \(agents.count)", "terminal.fill")
            if agents.isEmpty { Text("No agent running right now").font(.system(size: 12)).foregroundStyle(Theme.ink3).padding(.top, 2) }
            ForEach(agents.prefix(3)) { a in
                HStack(spacing: 7) {
                    Circle().fill(a.needsInput ? Theme.orange : (a.finished ? Theme.green : claude)).frame(width: 7, height: 7)
                        .overlay(Circle().stroke(a.needsInput ? Theme.orange : claude, lineWidth: 1.5).scaleEffect(a.finished ? 1 : 1.8).opacity(a.finished ? 0 : 0.4))
                    Text(a.subtitle.isEmpty ? a.title : a.subtitle).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(a.needsInput ? "Waiting for you" : (a.finished ? "Done" : (a.steps.last?.text ?? "Working…")))
                        .font(.system(size: 11.5)).foregroundStyle(a.needsInput ? Theme.orange : Theme.ink2).lineLimit(1)
                    Spacer()
                    if let b = a.appBundleID {
                        Button("Open") { NSRunningApplication.runningApplications(withBundleIdentifier: b).first?.activate() }
                            .buttonStyle(.plain).font(Theme.sm(.semibold)).foregroundStyle(tint.color)
                    }
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassTile(tint: nil, radius: 12))
    }

    private func label(_ t: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(claude)
            Text(t).font(.system(size: 12 * Appearance.shared.textScale, weight: .semibold)).foregroundStyle(Theme.ink2)
        }
    }
    private func stat(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(k).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.ink3)
            Text(v).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .padding(.leading, 8)
    }
    static func prettyModel(_ m: String) -> String {
        if m.hasPrefix("gemini-") {
            let parts = m.replacingOccurrences(of: "gemini-", with: "").split(separator: "-")
                .filter { !["high", "xhigh", "medium", "low"].contains($0.lowercased()) }
            return "Gemini " + parts.map { $0.capitalized }.joined(separator: " ")
        }
        if m.hasPrefix("gpt-") {
            let parts = m.replacingOccurrences(of: "gpt-", with: "").split(separator: "-")
            return "GPT-" + parts.map { $0.capitalized }.joined(separator: " ")
        }
        let parts = m.replacingOccurrences(of: "claude-", with: "").split(separator: "-")
        guard let name = parts.first else { return m }
        let ver = parts.dropFirst().filter { $0.allSatisfy(\.isNumber) && $0.count <= 2 }.joined(separator: ".")
        return name.capitalized + (ver.isEmpty ? "" : " " + ver)
    }
    private func dur(_ t: TimeInterval) -> String { let m = Int(t / 60); return m >= 60 ? "\(m / 60) h \(m % 60) m" : "\(m) min" }
    private func dayLetter(_ i: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: i - 6, to: Date())!
        return i == 6 ? "Today" : d.formatted(.dateTime.weekday(.narrow))
    }
}
