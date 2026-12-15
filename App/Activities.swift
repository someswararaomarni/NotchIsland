import CoreGraphics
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

/// What an agent is asking to do, shown in full on the approval card.
struct Approval: Equatable {
    enum Kind: Equatable { case command, edit, plan, question, other }
    var kind: Kind
    var tool: String
    var command: String?          // Bash
    var reason: String?           // the agent's description of why
    var file: String?             // Edit / Write path
    var diff: [DiffLine] = []
    var added = 0, removed = 0
    var plan: [String] = []       // plan steps
    var canAlwaysAllow = false
    struct DiffLine: Equatable { let sign: Character; let text: String }
}

struct LiveActivity: Identifiable, Equatable {
    enum Kind: String { case agent, download, timer, custom }
    var approval: Approval? = nil
    var prompt: String? = nil          // what you asked the agent
    var started: Date? = nil
    var toolCount = 0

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
    var permissionPending = false          // Claude is waiting for Allow/Deny from the island
    var link: URL? = nil                   // e.g. a meeting's Join link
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
        let old = activities.first { $0.id == a.id }
        let wasNeeding = old?.needsInput ?? false
        if a.finished, old != nil, old?.finished == false { Feedback.play(.done); Companion.shared.react(.cheer, for: 3) }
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

    // MARK: Claude permission requests answered from the island

    enum PermissionAnswer: Equatable { case allow, allowAlways, deny(String?), terminal }
    private var pendingPermissions: [String: (PermissionAnswer) -> Void] = [:]

    func hold(permissionFor id: String, respond: @escaping (PermissionAnswer) -> Void) {
        pendingPermissions[id]?(.terminal)       // an older request for the same session falls back to the terminal
        pendingPermissions[id] = respond
    }

    /// You answered in the terminal (or host app): close the island's card without sending anything.
    func resolvedElsewhere(_ id: String, label: String = "Answered in app, card closed") {
        if let respond = pendingPermissions.removeValue(forKey: id) {
            respond(.terminal)
            ApprovalLog.shared.add(label)
        }
        update(id) { $0.permissionPending = false; $0.needsInput = false; $0.approval = nil; $0.detail = nil }
    }
    var hasPending: Set<String> { Set(pendingPermissions.keys) }

    func answer(_ id: String, _ a: PermissionAnswer) {
        guard let respond = pendingPermissions.removeValue(forKey: id) else { return }
        respond(a)
        switch a {
        case .allow: ApprovalLog.shared.add("Allowed from the island")
        case .allowAlways: ApprovalLog.shared.add("Always allowed from the island")
        case .deny(let n): ApprovalLog.shared.add(n.map { "Sent back: \($0)" } ?? "Denied from the island")
        case .terminal: ApprovalLog.shared.add("Handed to the terminal")
        }
        update(id) {
            $0.permissionPending = false
            $0.needsInput = false
            if case .deny = a { $0.detail = "Denied from the island" } else { $0.detail = nil }
            $0.approval = nil
        }
        Haptics.tick()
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
        let id = prefix(json) + session
        let cwd = json["cwd"] as? String ?? ""
        let project = URL(fileURLWithPath: cwd).lastPathComponent

        func base() -> LiveActivity {
            center.activities.first { $0.id == id } ??
            LiveActivity(id: id, kind: .agent, title: isCodex(json) ? "Codex" : "Claude Code", subtitle: project,
                         icon: "sparkle", color: Theme.orange,
                         appBundleID: (json["_app"] as? String) ?? terminalBundle())
        }

        // Any new activity from this session means the pending prompt was answered in the terminal.
        if ["PreToolUse", "PostToolUse", "Stop", "SubagentStop", "UserPromptSubmit", "SessionEnd"].contains(event),
           center.hasPending.contains(id) {
            center.resolvedElsewhere(id)
        }
        switch event {
        case "SessionStart", "UserPromptSubmit":
            var a = base()
            a.finished = false; a.needsInput = false; a.detail = nil
            a.subtitle = project
            if event == "UserPromptSubmit" {
                a.steps = []; a.toolCount = 0; a.started = Date(); a.color = Theme.orange
                if let p = json["prompt"] as? String { a.prompt = p.replacingOccurrences(of: "\n", with: " ") }
            }
            if a.started == nil { a.started = Date() }
            center.upsert(a)

        case "PreToolUse":
            var a = base()
            a.finished = false; a.needsInput = false
            a.steps.removeAll { $0.state == .current }
            a.steps.append(ActivityStep(text: describe(json), state: .current))
            a.toolCount += 1
            if a.started == nil { a.started = Date() }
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

    /// PermissionRequest hook: show Allow/Deny on the island and answer Claude with the choice.
    static func handlePermission(_ json: [String: Any], respond: @escaping (Data) -> Void) {
        let center = ActivityCenter.shared
        let session = json["session_id"] as? String ?? "claude"
        let id = prefix(json) + session
        let project = URL(fileURLWithPath: json["cwd"] as? String ?? "").lastPathComponent
        var a = center.activities.first { $0.id == id } ??
            LiveActivity(id: id, kind: .agent, title: isCodex(json) ? "Codex" : "Claude Code", subtitle: project, icon: "sparkle",
                         color: Theme.orange, appBundleID: (json["_app"] as? String) ?? terminalBundle())
        a.needsInput = true
        a.permissionPending = true
        a.finished = false
        a.detail = "Wants to run: " + describe(json)
        a.approval = approval(json)
        let suggestions = json["permission_suggestions"] as? [Any]
        center.hold(permissionFor: id) { answer in
            let body: [String: Any]
            switch answer {
            case .allow:
                body = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]]
            case .allowAlways:
                // Same as choosing "Yes, and don't ask again" in the terminal: Claude's own suggested rule.
                var d: [String: Any] = ["behavior": "allow"]
                if let s = suggestions, !s.isEmpty { d["updatedPermissions"] = s }
                body = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]]
            case .deny(let note):
                // A reason is guidance, not a stop: tell Claude what to do and keep it working.
                let msg = (note?.isEmpty == false) ? ClaudeHookMapper.guidance(for: note!) : "The user declined this from NotchIsland. Don't retry it; continue with another approach or ask what they'd prefer."
                body = ["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                               "decision": ["behavior": "deny", "message": msg, "interrupt": false]]]
            case .terminal:
                body = [:]   // no decision: Claude shows its normal prompt in the terminal
            }
            respond((try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8))
        }
        center.upsert(a)
    }

    static func isCodex(_ j: [String: Any]) -> Bool { (j["_agent"] as? String) == "codex" }
    static func prefix(_ j: [String: Any]) -> String { isCodex(j) ? "codexcli-" : "claude-" }

    /// Quick-reply reasons become clear instructions so Claude carries on instead of stopping.
    static func guidance(for reason: String) -> String {
        switch reason {
        case "Explain first":
            return "Not approved yet. Explain in one or two sentences what this does and why it's needed, then request it again so the user can approve it. Keep working on the task."
        case "Run tests first":
            return "Not approved yet. Run the project's tests first, report the result, then request this again."
        case "Push to a branch":
            return "Don't push to main. Create or use a feature branch, push that instead, and continue."
        case "Not now":
            return "The user declined this for now. Skip this step, continue with the rest of the task, and mention it at the end."
        case "Don't delete that":
            return "Don't delete those files. Find another way that keeps them, and continue."
        case "Don't install that":
            return "Don't install new packages. Use what's already available, and continue."
        case "Smaller change":
            return "Not approved: make a smaller, more focused change, then request it again."
        case "Don't touch this file":
            return "Don't modify this file. Make the change elsewhere or explain why it's needed, and continue."
        case "Simplify it":
            return "Simplify the plan: fewer steps, smallest change that works. Then present it again."
        case "Add tests":
            return "Add a step to write or run tests to the plan, then present it again."
        case "Ask me first":
            return "Ask the user any open questions before planning further, then present the plan again."
        default:
            return "The user declined with this note: \"\(reason)\". Follow it and continue with the task."
        }
    }

    /// Turns the hook's tool input into something readable: the command, a diff, or the plan's steps.
    private static func approval(_ json: [String: Any]) -> Approval {
        let tool = json["tool_name"] as? String ?? "Tool"
        let input = json["tool_input"] as? [String: Any] ?? [:]
        var a = Approval(kind: .other, tool: tool)
        a.canAlwaysAllow = !isCodex(json) && !((json["permission_suggestions"] as? [Any]) ?? []).isEmpty
        switch tool {
        case "Bash":
            a.kind = .command; a.command = input["command"] as? String; a.reason = input["description"] as? String
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            a.kind = .edit
            a.file = (input["file_path"] as? String) ?? (input["notebook_path"] as? String)
            var pairs: [(String, String)] = []
            if let o = input["old_string"] as? String, let n = input["new_string"] as? String { pairs.append((o, n)) }
            if let edits = input["edits"] as? [[String: Any]] {
                for e in edits { pairs.append((e["old_string"] as? String ?? "", e["new_string"] as? String ?? "")) }
            }
            if let c = input["content"] as? String { pairs.append(("", c)) }
            for (o, n) in pairs {
                let ol = o.isEmpty ? [] : o.components(separatedBy: "\n"), nl = n.isEmpty ? [] : n.components(separatedBy: "\n")
                let common = Set(ol).intersection(nl)
                for l in ol where !common.contains(l) { a.diff.append(.init(sign: "-", text: l)); a.removed += 1 }
                for l in nl where !common.contains(l) { a.diff.append(.init(sign: "+", text: l)); a.added += 1 }
            }
        case "ExitPlanMode":
            a.kind = .plan
            let plan = input["plan"] as? String ?? ""
            a.plan = plan.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.range(of: #"^(\d+[.)]|[-*•])\s+"#, options: .regularExpression) != nil }
                .map { $0.replacingOccurrences(of: #"^(\d+[.)]|[-*•])\s+"#, with: "", options: .regularExpression)
                          .replacingOccurrences(of: "**", with: "") }
            if a.plan.isEmpty { a.plan = plan.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(8).map { $0.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespaces) } }
        default:
            a.reason = input.compactMap { k, v in (v as? String).map { "\(k): \($0)" } }.first
        }
        return a
    }

    private static func describe(_ json: [String: Any]) -> String {
        let tool = json["tool_name"] as? String ?? "Tool"
        let input = json["tool_input"] as? [String: Any] ?? [:]
        // Commands come with a short plain-English description ("Build the app"): show that, not the shell text.
        if let d = input["description"] as? String, !d.isEmpty { return d }
        if let path = input["file_path"] as? String { return "\(tool) \(URL(fileURLWithPath: path).lastPathComponent)" }
        if let cmd = input["command"] as? String { return "\(tool): \(cmd.prefix(50))" }
        if let pattern = input["pattern"] as? String { return "\(tool) \(pattern.prefix(40))" }
        // MCP tools: "mcp__server__open_page" → "Open page"
        if tool.hasPrefix("mcp__"), let name = tool.components(separatedBy: "__").last, !name.isEmpty {
            let words = name.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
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
        listener.start(queue: .global(qos: .userInteractive))
        self.listener = listener
    }

    private func serve(_ conn: NWConnection) {
        conn.start(queue: .global(qos: .userInteractive))
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let req = Self.parse(buf) {
                var sent = false
                let reply: (Data) -> Void = { body in
                    guard !sent else { return }
                    sent = true
                    var resp = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
                    resp.append(body)
                    conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
                }
                if !self.route(req.method, req.path, req.body, reply: reply) { reply(Data("ok".utf8)) }
                else if req.path.hasPrefix("/hook/claude-permission") {
                    // Held approval: if Claude hangs up (you answered in the terminal), close the island's card right away.
                    let session = ((try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any])?["session_id"] as? String ?? "claude"
                    let pre = req.path.contains("agent=codex") ? "codexcli-" : "claude-"
                    let label = req.path.contains("agent=codex") ? "Answered in Codex, card closed" : "Answered in Claude, card closed"
                    Self.watchHangUp(conn) {
                        guard !sent else { return }
                        sent = true
                        DispatchQueue.main.async { ActivityCenter.shared.resolvedElsewhere(pre + session, label: label) }
                    }
                } else if req.path.hasPrefix("/hook/antigravity-permission") {
                    let convID = ((try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any])?["conversationId"] as? String ?? "antigravity"
                    let id = "agy-" + convID
                    Self.watchHangUp(conn) {
                        guard !sent else { return }
                        sent = true
                        DispatchQueue.main.async { ActivityCenter.shared.resolvedElsewhere(id, label: "Answered in Antigravity, card closed") }
                    }
                }
            } else if done || error != nil || buf.count > (1 << 20) {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    /// Calls `closed` once the other side closes the connection.
    private static func watchHangUp(_ conn: NWConnection, closed: @escaping () -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { _, _, done, error in
            if done || error != nil { closed() } else { watchHangUp(conn, closed: closed) }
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

    /// Returns true when the route answers later through `reply` (held requests).
    private func route(_ method: String, _ fullPath: String, _ body: Data, reply: @escaping (Data) -> Void) -> Bool {
        guard method == "POST",
              var json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
        let comps = URLComponents(string: fullPath)
        let path = comps?.path ?? fullPath
        if let app = comps?.queryItems?.first(where: { $0.name == "app" })?.value, !app.isEmpty {
            json["_app"] = app
        }
        if comps?.queryItems?.first(where: { $0.name == "agent" })?.value == "codex" { json["_agent"] = "codex" }
        if path == "/debug/update-check", ProcessInfo.processInfo.environment["NI_PIN"] != nil {
            DispatchQueue.main.async { Updater.shared.checkInBackground() }
            return false
        }
        if path == "/debug/seek", ProcessInfo.processInfo.environment["NI_PIN"] != nil {
            DispatchQueue.main.async { MusicController.shared.seek(by: 10) }
            return false
        }
        // Debug only (NI_PIN set): simulate pressing Allow/Deny.
        if path == "/debug/pending", ProcessInfo.processInfo.environment["NI_PIN"] != nil {
            let ids = DispatchQueue.main.sync { Array(ActivityCenter.shared.hasPending) }
            reply((try? JSONSerialization.data(withJSONObject: ids)) ?? Data("[]".utf8))
            return true
        }
        if path == "/debug/answer", ProcessInfo.processInfo.environment["NI_PIN"] != nil {
            let id = json["id"] as? String ?? ""
            let a: ActivityCenter.PermissionAnswer = (json["a"] as? String) == "deny" ? .deny(json["note"] as? String) : (json["a"] as? String) == "terminal" ? .terminal : ((json["a"] as? String) == "always" ? .allowAlways : .allow)
            DispatchQueue.main.async { ActivityCenter.shared.answer(id, a) }
            return false
        }
        // Debug only: drive display controls the same way the buttons do.
        if path == "/debug/display", ProcessInfo.processInfo.environment["NI_PIN"] != nil {
            DispatchQueue.main.async {
                let d = DisplayController.shared
                if let step = json["step"] as? Double { d.step(CGMainDisplayID(), by: step) }
            }
            return false
        }
        if path == "/hook/antigravity-permission" {
            let j = json
            let id = AntigravityHookMapper.activityID(j)
            DispatchQueue.main.async {
                AntigravityHookMapper.handlePermission(j) { data in reply(data) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 540) {
                ActivityCenter.shared.answer(id, .terminal)
            }
            return true
        }
        if path == "/hook/claude-permission" {
            let j = json
            DispatchQueue.main.async {
                ClaudeHookMapper.handlePermission(j) { data in reply(data) }
            }
            // Safety net: if nobody answers in ~9 minutes, let Claude ask in the terminal.
            DispatchQueue.main.asyncAfter(deadline: .now() + 540) {
                let id = ClaudeHookMapper.prefix(j) + (j["session_id"] as? String ?? "claude")
                ActivityCenter.shared.answer(id, .terminal)
            }
            return true
        }
        DispatchQueue.main.async {
            switch path {
            case "/hook/claude": ClaudeHookMapper.handle(json)
            case "/hook/codex": CodexWatcher.shared.turnComplete(json)
            case "/hook/antigravity": AntigravityHookMapper.handle(json)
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
        return false
    }
}

// MARK: - Installing Claude Code hooks

enum ClaudeHookInstaller {
    /// Held until you press Allow/Deny on the island; its reply (stdout) is Claude's decision.
    static let permissionCommand = "curl -s -m 590 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/claude-permission?app=${__CFBundleIdentifier}\" 2>/dev/null || true"

    static let events = ["PermissionRequest", "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                         "Notification", "Stop", "SubagentStop", "SessionEnd"]
    /// `__CFBundleIdentifier` is set by macOS to the app that launched the shell (Terminal, Ghostty, VS Code, Claude…).
    static let command = "curl -s -m 1 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/claude?app=${__CFBundleIdentifier}\" >/dev/null 2>&1 || true"
    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static var isInstalled: Bool {
        // JSONSerialization writes "/" as "\/", so check both spellings.
        guard let t = try? String(contentsOf: settingsURL) else { return false }
        return t.contains("/hook/claude-permission") || t.contains("\\/hook\\/claude-permission")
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
        for event in events {
            let entry: [String: Any] = event == "PermissionRequest"
                ? ["type": "command", "command": permissionCommand, "timeout": 600]
                : ["type": "command", "command": command]
            var groups = hooks[event] as? [[String: Any]] ?? []
            let already = groups.contains { g in
                (g["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains("/hook/claude") == true } == true
            }
            if !already {
                var group: [String: Any] = ["hooks": [entry]]
                if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(event) { group["matcher"] = "*" }
                groups.append(group)
            }
            hooks[event] = groups
        }
        root["hooks"] = hooks
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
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
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try out.write(to: settingsURL, options: .atomic)
    }
}
