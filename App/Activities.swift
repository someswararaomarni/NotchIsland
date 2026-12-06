import AppKit
import SwiftUI
import Network

// MARK: - Model

struct ActivityStep: Identifiable, Equatable {
    enum State { case done, current, pending }
    let id = UUID()
    var text: String
    var state: State
}

struct LiveActivity: Identifiable, Equatable {
    enum Kind: String { case agent, download, timer, custom }

    var id: String
    var kind: Kind
    var title: String
    var subtitle: String = ""
    var icon: String = "sparkles"          // SF Symbol
    var color: Color = Theme.orange
    var progress: Double? = nil            // 0...1, nil = indeterminate
    var steps: [ActivityStep] = []
    var needsInput = false
    var detail: String? = nil              // e.g. the command an agent wants to run
    var finished = false
    var appBundleID: String? = nil         // app to bring forward from the card
    var fileURL: URL? = nil                // a result file (e.g. a saved recording)
    var updated = Date()

    /// Lower = more important (wins the closed pill).
    var priority: Int {
        if needsInput { return 0 }
        switch kind {
        case .agent: return finished ? 5 : 2
        case .timer: return 3
        case .download, .custom: return 4
        }
    }
}

// MARK: - Store

final class ActivityCenter: ObservableObject {
    static let shared = ActivityCenter()
    @Published private(set) var activities: [LiveActivity] = []
    /// Called when something starts needing the user, so the island can pop open.
    var onNeedsAttention: ((LiveActivity) -> Void)?
    private var sweeper: Timer?

    private init() {
        sweeper = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.sweep() }
    }

    var sorted: [LiveActivity] { activities.sorted { ($0.priority, $1.updated) < ($1.priority, $0.updated) } }
    var top: LiveActivity? { sorted.first }

    func upsert(_ a: LiveActivity) {
        var a = a
        a.updated = Date()
        let wasNeeding = activities.first { $0.id == a.id }?.needsInput ?? false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            if let i = activities.firstIndex(where: { $0.id == a.id }) { activities[i] = a }
            else { activities.append(a) }
        }
        if a.needsInput && !wasNeeding { onNeedsAttention?(a) }
    }

    func update(_ id: String, _ change: (inout LiveActivity) -> Void) {
        guard var a = activities.first(where: { $0.id == id }) else { return }
        change(&a)
        upsert(a)
    }

    func remove(_ id: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { activities.removeAll { $0.id == id } }
    }

    /// Finished items leave after 12 s; silent items after 30 min.
    private func sweep() {
        let now = Date()
        let stale = activities.filter {
            ($0.finished && now.timeIntervalSince($0.updated) > 12) || now.timeIntervalSince($0.updated) > 1800
        }
        stale.forEach { remove($0.id) }
    }
}

// MARK: - Claude Code hook events → activities

enum ClaudeHookMapper {
    /// Handles the JSON Claude Code sends to a hook on stdin.
    static func handle(_ json: [String: Any]) {
        let center = ActivityCenter.shared
        let event = json["hook_event_name"] as? String ?? ""
        let session = json["session_id"] as? String ?? "claude"
        let id = "claude-" + session
        let cwd = json["cwd"] as? String ?? ""
        let project = URL(fileURLWithPath: cwd).lastPathComponent

        func base() -> LiveActivity {
            center.activities.first { $0.id == id } ??
            LiveActivity(id: id, kind: .agent, title: "Claude Code", subtitle: project,
                         icon: "sparkle", color: Theme.orange,
                         appBundleID: (json["_app"] as? String) ?? terminalBundle())
        }

        switch event {
        case "SessionStart", "UserPromptSubmit":
            var a = base()
            a.finished = false; a.needsInput = false; a.detail = nil
            if event == "UserPromptSubmit" {
                a.steps = []
                if let p = json["prompt"] as? String { a.subtitle = "\(project) · \(p.prefix(60))" }
            }
            center.upsert(a)

        case "PreToolUse":
            var a = base()
            a.finished = false; a.needsInput = false
            a.steps.removeAll { $0.state == .current }
            a.steps.append(ActivityStep(text: describe(json), state: .current))
            a.steps = Array(a.steps.suffix(6))
            center.upsert(a)

        case "PostToolUse":
            var a = base()
            if let i = a.steps.lastIndex(where: { $0.state == .current }) { a.steps[i].state = .done }
            a.needsInput = false; a.detail = nil
            center.upsert(a)

        case "Notification":
            var a = base()
            let msg = json["message"] as? String ?? "Claude needs your input"
            a.needsInput = true
            a.detail = msg
            center.upsert(a)

        case "Stop", "SubagentStop":
            var a = base()
            a.steps = a.steps.map { var s = $0; if s.state == .current { s.state = .done }; return s }
            a.needsInput = false; a.finished = true; a.detail = nil; a.color = Theme.green
            center.upsert(a)

        case "SessionEnd":
            center.remove(id)

        default: break
        }
    }

    private static func describe(_ json: [String: Any]) -> String {
        let tool = json["tool_name"] as? String ?? "Tool"
        let input = json["tool_input"] as? [String: Any] ?? [:]
        if let path = input["file_path"] as? String { return "\(tool) \(URL(fileURLWithPath: path).lastPathComponent)" }
        if let cmd = input["command"] as? String { return "\(tool): \(cmd.prefix(50))" }
        if let pattern = input["pattern"] as? String { return "\(tool) \(pattern.prefix(40))" }
        return tool
    }

    private static func terminalBundle() -> String? {
        let candidates = ["com.anthropic.claudefordesktop", "com.mitchellh.ghostty", "com.googlecode.iterm2",
                          "dev.warp.Warp-Stable", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
                          "com.microsoft.VSCode", "com.apple.Terminal"]
        return candidates.first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }
}

// MARK: - Generic JSON → activity (for scripts, CI, your own apps)

enum GenericActivityMapper {
    /// POST /activity  {"id":"build","title":"Deploy","subtitle":"…","progress":0.6,"icon":"hammer","color":"blue","done":false}
    static func handle(_ j: [String: Any]) {
        guard let id = j["id"] as? String else { return }
        if j["remove"] as? Bool == true { ActivityCenter.shared.remove(id); return }
        var a = ActivityCenter.shared.activities.first { $0.id == id } ??
            LiveActivity(id: id, kind: .custom, title: id, icon: "bolt.fill", color: Theme.accent)
        if let t = j["title"] as? String { a.title = t }
        if let s = j["subtitle"] as? String { a.subtitle = s }
        if let p = j["progress"] as? Double { a.progress = min(max(p, 0), 1) }
        if let i = j["icon"] as? String { a.icon = i }
        if let c = j["color"] as? String { a.color = color(c) }
        if let k = j["kind"] as? String, let kind = LiveActivity.Kind(rawValue: k) { a.kind = kind }
        if let n = j["needsInput"] as? Bool { a.needsInput = n }
        if let d = j["detail"] as? String { a.detail = d }
        if let app = j["app"] as? String { a.appBundleID = app }   // e.g. "com.google.Chrome"
        if j["done"] as? Bool == true { a.finished = true; a.progress = 1; a.color = Theme.green }
        ActivityCenter.shared.upsert(a)
    }

    private static func color(_ name: String) -> Color {
        switch name.lowercased() {
        case "green": return Theme.green
        case "red": return Theme.red
        case "orange": return Theme.orange
        case "purple": return .purple
        case "pink": return .pink
        default: return Theme.accent
        }
    }
}

// MARK: - Local server (127.0.0.1 only)

final class LocalServer {
    static let shared = LocalServer()
    static let port: UInt16 = 7777
    private var listener: NWListener?

    func start() {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.acceptLocalOnly = true
        guard let listener = try? NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!) else {
            NSLog("NotchIsland: port \(Self.port) unavailable"); return
        }
        listener.newConnectionHandler = { [weak self] conn in self?.serve(conn) }
        listener.start(queue: .global(qos: .utility))
        self.listener = listener
    }

    private func serve(_ conn: NWConnection) {
        conn.start(queue: .global(qos: .utility))
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let req = Self.parse(buf) {
                self.route(req.method, req.path, req.body)
                let resp = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
                conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
            } else if done || error != nil || buf.count > (1 << 20) {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    /// Returns nil until the full request (headers + Content-Length body) has arrived.
    private static func parse(_ data: Data) -> (method: String, path: String, body: Data)? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<headerEnd.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let first = lines.first?.split(separator: " ") ?? []
        guard first.count >= 2 else { return ("", "", Data()) }
        let length = lines.compactMap { line -> Int? in
            let p = line.split(separator: ":", maxSplits: 1)
            return p.count == 2 && p[0].lowercased() == "content-length"
                ? Int(p[1].trimmingCharacters(in: .whitespaces)) : nil
        }.first ?? 0
        let body = data[headerEnd.upperBound...]
        guard body.count >= length else { return nil }
        return (String(first[0]), String(first[1]), Data(body.prefix(length)))
    }

    private func route(_ method: String, _ fullPath: String, _ body: Data) {
        guard method == "POST",
              var json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return }
        let comps = URLComponents(string: fullPath)
        let path = comps?.path ?? fullPath
        if let app = comps?.queryItems?.first(where: { $0.name == "app" })?.value, !app.isEmpty {
            json["_app"] = app
        }
        DispatchQueue.main.async {
            switch path {
            case "/hook/claude": ClaudeHookMapper.handle(json)
            case "/activity": GenericActivityMapper.handle(json)
            case "/notify":
                // {"app":"MyApp" or bundle id, "title":"…", "subtitle":"…", "body":"…"}
                let app = json["app"] as? String ?? "Local"
                NotificationStore.shared.add(local: NotificationItem(
                    id: "local-\(UUID().uuidString)", bundle: app,
                    title: json["title"] as? String ?? "", subtitle: json["subtitle"] as? String ?? "",
                    body: json["body"] as? String ?? "", date: Date()))
                Haptics.tick()
            default: break
            }
        }
    }
}

// MARK: - Installing Claude Code hooks

enum ClaudeHookInstaller {
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                         "Notification", "Stop", "SubagentStop", "SessionEnd"]
    /// `__CFBundleIdentifier` is set by macOS to the app that launched the shell (Terminal, Ghostty, VS Code, Claude…).
    static let command = "curl -s -m 1 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/claude?app=${__CFBundleIdentifier}\" >/dev/null 2>&1 || true"
    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static var isInstalled: Bool {
        (try? String(contentsOf: settingsURL))?.contains("/hook/claude?app=") ?? false
    }

    /// Adds our hook to ~/.claude/settings.json, keeping everything already there. Backs up first.
    static func install() throws {
        try? uninstall()   // replace any older version of our hook
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: settingsURL) {
            try data.write(to: settingsURL.appendingPathExtension("notchisland-backup"))
            root = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let entry: [String: Any] = ["type": "command", "command": command]
        for event in events {
            var groups = hooks[event] as? [[String: Any]] ?? []
            let already = groups.contains { g in
                (g["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains("/hook/claude") == true } == true
            }
            if !already {
                var group: [String: Any] = ["hooks": [entry]]
                if event == "PreToolUse" || event == "PostToolUse" { group["matcher"] = "*" }
                groups.append(group)
            }
            hooks[event] = groups
        }
        root["hooks"] = hooks
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: settingsURL, options: .atomic)
    }

    static func uninstall() throws {
        guard let data = try? Data(contentsOf: settingsURL),
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any] else { return }
        for (event, value) in hooks {
            guard var groups = value as? [[String: Any]] else { continue }
            groups = groups.compactMap { g in
                var g = g
                let kept = (g["hooks"] as? [[String: Any]] ?? []).filter { ($0["command"] as? String)?.contains("/hook/claude") != true }
                if kept.isEmpty { return nil }
                g["hooks"] = kept
                return g
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: settingsURL, options: .atomic)
    }
}
