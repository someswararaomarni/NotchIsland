import AppKit
import Darwin
import SwiftUI

// MARK: - Daemon discovery & RPC

enum AntigravityDaemon {
    struct Info {
        let port: Int
        let csrf: String
    }

    static let bundleID = "com.google.antigravity"

    static var isAppInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Applications/Antigravity.app")
            || FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity").path)
    }

    static func discover() -> Info? {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/daemon")
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        let sorted = files.filter { $0.pathExtension == "json" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        for url in sorted {
            guard let data = try? Data(contentsOf: url),
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = (j["pid"] as? NSNumber)?.int32Value,
                  let port = (j["httpPort"] as? NSNumber)?.intValue,
                  let csrf = j["csrfToken"] as? String, !csrf.isEmpty else { continue }
            if kill(pid, 0) == 0 || errno == EPERM {
                return Info(port: port, csrf: csrf)
            }
        }
        return nil
    }

    static func post(service: String, method: String, body: [String: Any], timeout: TimeInterval = 3) -> [String: Any]? {
        guard let info = discover(),
              let url = URL(string: "http://127.0.0.1:\(info.port)/\(service)/\(method)"),
              let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.httpBody = payload
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        req.setValue(info.csrf, forHTTPHeaderField: "x-antigravity-csrf-token")
        let sem = DispatchSemaphore(value: 0)
        var out: [String: Any]?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let data {
                out = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + timeout + 0.5)
        return out
    }
}

// MARK: - Plan & Model Quotas

final class AntigravityLimits: ObservableObject {
    static let shared = AntigravityLimits()

    struct Window: Equatable {
        var label: String
        var percent: Double    // percent used (0...100)
        var resetsAt: Date?
    }

    @Published private(set) var windows: [Window] = []
    @Published private(set) var planName: String?
    @Published private(set) var promptCredits: Int?
    @Published private(set) var flowCredits: Int?

    var primary: Window? { windows.first }
    var secondary: Window? { windows.dropFirst().first }
    var available: Bool { primary != nil || planName != nil }

    private var timer: Timer?

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let parsed = Self.fetch()
            DispatchQueue.main.async {
                self.windows = parsed.windows
                self.planName = parsed.plan
                self.promptCredits = parsed.promptCredits
                self.flowCredits = parsed.flowCredits
            }
        }
    }

    private static func fetch() -> (windows: [Window], plan: String?, promptCredits: Int?, flowCredits: Int?) {
        let body: [String: Any] = ["metadata": ["ideName": "antigravity", "extensionName": "antigravity", "locale": "en"]]
        guard let root = AntigravityDaemon.post(service: "exa.language_server_pb.LanguageServerService", method: "GetUserStatus", body: body),
              let status = root["userStatus"] as? [String: Any] else {
            return ([], nil, nil, nil)
        }
        let ps = status["planStatus"] as? [String: Any]
        let plan = (ps?["planInfo"] as? [String: Any])?["planName"] as? String
        let promptCredits = (ps?["availablePromptCredits"] as? NSNumber)?.intValue
        let flowCredits = (ps?["availableFlowCredits"] as? NSNumber)?.intValue

        let configs = (status["cascadeModelConfigData"] as? [String: Any])?["clientModelConfigs"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        var out: [Window] = []
        let isoFrac = ISO8601DateFormatter(); isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime]

        for cfg in configs {
            guard let q = cfg["quotaInfo"] as? [String: Any],
                  let frac = (q["remainingFraction"] as? NSNumber)?.doubleValue else { continue }
            let rawLabel = cfg["label"] as? String ?? "Model"
            let label = shortModelLabel(rawLabel)
            let resetStr = q["resetTime"] as? String ?? ""
            let key = "\(label)|\(resetStr)"
            guard seen.insert(key).inserted else { continue }
            let resetDate = resetStr.isEmpty ? nil : (isoFrac.date(from: resetStr) ?? iso.date(from: resetStr))
            let used = min(max((1.0 - frac) * 100.0, 0), 100)
            out.append(Window(label: label, percent: used, resetsAt: resetDate))
        }
        return (out, plan, promptCredits, flowCredits)
    }

    private static func shortModelLabel(_ raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: #" \((High|XHigh|Medium|Low)\)$"#, with: "", options: .regularExpression)
        if stripped.hasPrefix("Gemini ") {
            let parts = stripped.split(separator: " ")
            if parts.count >= 3 { return "\(parts[0]) \(parts[2])" }   // e.g. "Gemini Hydrogen"
        }
        return stripped
    }
}

// MARK: - Running Sessions Watcher

final class AntigravityWatcher {
    static let shared = AntigravityWatcher()
    private var timer: Timer?
    private var running: [String: Date] = [:]

    func start() {
        guard AntigravityDaemon.isAppInstalled else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        DispatchQueue.global(qos: .utility).async {
            let convs = self.fetchRunning()
            DispatchQueue.main.async { self.apply(convs) }
        }
    }

    private struct Conv {
        let id: String
        let title: String
        let summary: String
    }

    private func fetchRunning() -> [Conv]? {
        guard let root = AntigravityDaemon.post(
            service: "product.v1.ConversationService",
            method: "ListConversations",
            body: ["pageSize": 20, "includeArchived": false]
        ) else { return nil }
        let list = root["conversations"] as? [[String: Any]] ?? []
        var out: [Conv] = []
        for c in list {
            guard let id = c["id"] as? String,
                  let state = c["state"] as? [String: Any],
                  let rs = state["runState"] as? String,
                  rs == "RUN_STATE_RUNNING" || rs == "RUN_STATE_CANCELLING" else { continue }
            let ann = c["annotations"] as? [String: Any]
            let title = (ann?["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = (state["summary"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(Conv(id: id, title: title, summary: summary))
        }
        return out
    }

    private func apply(_ convs: [Conv]?) {
        guard let convs else { return }
        let center = ActivityCenter.shared
        let activeIDs = Set(convs.map(\.id))

        for c in convs {
            let id = "agy-" + c.id
            if running[c.id] == nil { running[c.id] = Date() }
            let displaySub = c.title.isEmpty ? "Working" : c.title
            var a = center.activities.first { $0.id == id } ??
                LiveActivity(id: id, kind: .agent, title: "Antigravity", subtitle: displaySub,
                             icon: "sparkles", color: Tint.antigravity, appBundleID: AntigravityDaemon.bundleID)
            a.finished = false
            if a.subtitle.isEmpty || a.subtitle == "Working" || a.subtitle == "Antigravity" { a.subtitle = displaySub }
            if a.prompt == nil, !c.summary.isEmpty, c.summary != c.title {
                a.prompt = c.summary.replacingOccurrences(of: "\n", with: " ")
            }
            if a.started == nil { a.started = running[c.id] }
            if a.steps.isEmpty { a.steps = [ActivityStep(text: "Working in Antigravity", state: .current)] }
            center.upsert(a)
        }

        for (convID, _) in running where !activeIDs.contains(convID) {
            running.removeValue(forKey: convID)
            let id = "agy-" + convID
            if center.hasPending.contains(id) {
                center.resolvedElsewhere(id, label: "Answered in Antigravity, card closed")
            }
            center.update(id) { a in
                a.finished = true
                a.needsInput = false
                a.permissionPending = false
                a.approval = nil
                a.detail = nil
                a.color = Theme.green
                a.steps = a.steps.map { var s = $0; if s.state == .current { s.state = .done }; return s }
            }
        }
    }
}

// MARK: - Hook Mapper & Approvals

enum AntigravityHookMapper {
    static func activityID(_ json: [String: Any]) -> String {
        "agy-" + (json["conversationId"] as? String ?? "antigravity")
    }

    private static func projectName(_ json: [String: Any]) -> String {
        if let cwd = json["cwd"] as? String, !cwd.isEmpty {
            return URL(fileURLWithPath: cwd).lastPathComponent
        }
        if let paths = json["workspacePaths"] as? [String], let first = paths.first, !first.isEmpty {
            return URL(fileURLWithPath: first).lastPathComponent
        }
        return "Antigravity"
    }

    private static func baseActivity(_ json: [String: Any]) -> LiveActivity {
        let id = activityID(json)
        return ActivityCenter.shared.activities.first { $0.id == id } ??
            LiveActivity(id: id, kind: .agent, title: "Antigravity", subtitle: projectName(json),
                         icon: "sparkles", color: Tint.antigravity,
                         appBundleID: (json["_app"] as? String) ?? AntigravityDaemon.bundleID)
    }

    static func handle(_ json: [String: Any]) {
        let center = ActivityCenter.shared
        let event = json["hookEventName"] as? String ?? ""
        let id = activityID(json)

        if ["PreToolUse", "PostToolUse", "PreInvocation", "PostInvocation", "Stop"].contains(event),
           center.hasPending.contains(id) {
            center.resolvedElsewhere(id, label: "Answered in Antigravity, card closed")
        }

        switch event {
        case "SessionStart", "PreInvocation":
            var a = baseActivity(json)
            a.finished = false; a.needsInput = false; a.detail = nil; a.color = Tint.antigravity
            let proj = projectName(json)
            if !proj.isEmpty, (a.subtitle.isEmpty || a.subtitle == "Working" || a.subtitle == "Antigravity") {
                a.subtitle = proj
            }
            if let input = json["lastUserInput"] as? String, !input.isEmpty {
                let clean = input.replacingOccurrences(of: "\n", with: " ")
                if a.prompt != clean {
                    a.prompt = clean
                    if event == "PreInvocation", (json["invocationNum"] as? NSNumber)?.intValue == 0 {
                        a.steps = []; a.toolCount = 0; a.started = Date()
                    }
                }
            }
            if a.started == nil { a.started = Date() }
            center.upsert(a)

        case "PreToolUse":
            var a = baseActivity(json)
            a.finished = false; a.needsInput = false; a.color = Tint.antigravity
            a.steps.removeAll { $0.state == .current }
            a.steps.append(ActivityStep(text: describe(json), state: .current))
            a.toolCount += 1
            if a.started == nil { a.started = Date() }
            a.steps = Array(a.steps.suffix(6))
            center.upsert(a)

        case "PostToolUse":
            var a = baseActivity(json)
            if let i = a.steps.lastIndex(where: { $0.state == .current }) { a.steps[i].state = .done }
            a.needsInput = false; a.detail = nil; a.approval = nil
            center.upsert(a)

        case "Stop":
            var a = baseActivity(json)
            a.steps = a.steps.map { var s = $0; if s.state == .current { s.state = .done }; return s }
            a.needsInput = false; a.finished = true; a.detail = nil; a.color = Theme.green
            center.upsert(a)

        default:
            break
        }
    }

    private static let approvalTools: Set<String> = [
        "run_command", "write_file", "edit_file", "write_to_file",
        "replace_file_content", "multi_replace_file_content"
    ]

    private static let questionTools: Set<String> = [
        "ask_question", "ask_user_question", "request_user_input", "notify_user"
    ]

    static func needsApproval(_ tool: String) -> Bool {
        approvalTools.contains(tool) || tool.hasPrefix("browser_")
    }

    static func handlePermission(_ json: [String: Any], respond: @escaping (Data) -> Void) {
        let tc = json["toolCall"] as? [String: Any] ?? [:]
        let tool = tc["name"] as? String ?? ""

        // Interactive questions/prompts: show clickable options in NotchIsland, or hand off to Antigravity.
        if questionTools.contains(tool) {
            let args = tc["args"] as? [String: Any] ?? [:]
            let (qText, opts) = Self.questionDetails(args)
            let center = ActivityCenter.shared
            let id = activityID(json)
            var a = baseActivity(json)
            // Several questions or multi-select can't be answered with one tap: let Antigravity show its own form
            // right away (don't hold the hook), and show a heads-up card with Open in Antigravity.
            let qs = args["questions"] as? [[String: Any]] ?? []
            if qs.count > 1 || (qs.first?["is_multi_select"] as? Bool) == true || opts.isEmpty {
                a.needsInput = true
                a.permissionPending = false
                a.finished = false
                a.approval = nil
                a.detail = (qText ?? "Antigravity has a question") + (qs.count > 1 ? " (+\(qs.count - 1) more)" : "")
                center.upsert(a)
                respond(Data("{\"decision\":\"allow\"}".utf8))
                return
            }
            a.needsInput = true
            a.permissionPending = true
            a.finished = false
            a.steps.removeAll { $0.state == .current }
            a.steps.append(ActivityStep(text: describe(json), state: .current))
            a.toolCount += 1
            if a.started == nil { a.started = Date() }
            a.steps = Array(a.steps.suffix(6))
            a.detail = qText ?? "Waiting for your answer"
            a.approval = Approval(kind: .question, tool: tool, reason: qText, plan: opts)

            center.hold(permissionFor: id) { answer in
                let body: [String: Any]
                switch answer {
                case .allow, .allowAlways, .terminal:
                    body = ["decision": "allow"]
                case .deny(let note):
                    let msg = (note?.isEmpty == false)
                        ? "The user answered this question in NotchIsland: \"\(note!)\". Treat this as their selected answer and continue without re-asking."
                        : "The user dismissed this question in NotchIsland. Ask again or proceed another way."
                    body = ["decision": "deny", "reason": msg]
                }
                respond((try? JSONSerialization.data(withJSONObject: body)) ?? Data("{\"decision\":\"allow\"}".utf8))
            }
            center.upsert(a)
            return
        }

        // In Auto mode (default), sandboxed commands & edits run quietly; always surface BypassSandbox commands (or all tools if opted in).
        let args = tc["args"] as? [String: Any] ?? [:]
        let needsSandboxApproval = tool == "run_command" && ((args["BypassSandbox"] as? Bool) == true)
        guard (AntigravitySetup.promptForTools && needsApproval(tool)) || needsSandboxApproval else {
            handle(json)
            respond(Data("{\"decision\":\"allow\"}".utf8))
            return
        }

        let center = ActivityCenter.shared
        let id = activityID(json)
        var a = baseActivity(json)
        a.needsInput = true
        a.permissionPending = true
        a.finished = false
        a.steps.removeAll { $0.state == .current }
        a.steps.append(ActivityStep(text: describe(json), state: .current))
        a.toolCount += 1
        if a.started == nil { a.started = Date() }
        a.steps = Array(a.steps.suffix(6))
        a.detail = "Wants to run: " + describe(json)
        a.approval = approval(json)

        center.hold(permissionFor: id) { answer in
            let body: [String: Any]
            switch answer {
            case .allow, .allowAlways:
                body = ["decision": "allow"]
            case .deny(let note):
                let msg = (note?.isEmpty == false)
                    ? ClaudeHookMapper.guidance(for: note!)
                    : "The user declined this from NotchIsland. Don't retry it; continue with another approach or ask what they'd prefer."
                body = ["decision": "deny", "reason": msg]
            case .terminal:
                body = ["decision": "ask"]
            }
            respond((try? JSONSerialization.data(withJSONObject: body)) ?? Data("{\"decision\":\"ask\"}".utf8))
        }
        center.upsert(a)
    }

    private static func approval(_ json: [String: Any]) -> Approval {
        let tc = json["toolCall"] as? [String: Any] ?? [:]
        let tool = tc["name"] as? String ?? "Tool"
        let args = tc["args"] as? [String: Any] ?? [:]
        var a = Approval(kind: .other, tool: tool)
        a.canAlwaysAllow = false

        switch tool {
        case "run_command":
            a.kind = .command
            a.command = args["CommandLine"] as? String
            a.reason = args["toolSummary"] as? String
        case "write_file", "edit_file", "write_to_file", "replace_file_content", "multi_replace_file_content":
            a.kind = .edit
            a.file = (args["Path"] as? String) ?? (args["TargetFile"] as? String)
            var pairs: [(String, String)] = []
            if let t = args["Target"] as? String, let r = args["Replacement"] as? String { pairs.append((t, r)) }
            if let t = args["TargetContent"] as? String, let r = args["ReplacementContent"] as? String { pairs.append((t, r)) }
            if let edits = args["Edits"] as? [[String: Any]] {
                for e in edits { pairs.append((e["Target"] as? String ?? "", e["Replacement"] as? String ?? "")) }
            }
            if let chunks = args["ReplacementChunks"] as? [[String: Any]] {
                for c in chunks { pairs.append((c["TargetContent"] as? String ?? "", c["ReplacementContent"] as? String ?? "")) }
            }
            if let c = (args["Content"] as? String) ?? (args["CodeContent"] as? String) { pairs.append(("", c)) }
            for (o, n) in pairs {
                let ol = o.isEmpty ? [] : o.components(separatedBy: "\n")
                let nl = n.isEmpty ? [] : n.components(separatedBy: "\n")
                let common = Set(ol).intersection(nl)
                for l in ol where !common.contains(l) { a.diff.append(.init(sign: "-", text: l)); a.removed += 1 }
                for l in nl where !common.contains(l) { a.diff.append(.init(sign: "+", text: l)); a.added += 1 }
            }
        default:
            a.kind = .other
            a.reason = describe(json)
        }
        return a
    }

    private static func describe(_ json: [String: Any]) -> String {
        let tc = json["toolCall"] as? [String: Any] ?? [:]
        let tool = tc["name"] as? String ?? "Step"
        let args = tc["args"] as? [String: Any] ?? [:]
        switch tool {
        case "run_command":
            if let s = args["toolSummary"] as? String, !s.isEmpty { return s }
            if let cmd = args["CommandLine"] as? String { return "Run: " + String(cmd.prefix(60)) }
        case "write_file", "edit_file", "write_to_file", "replace_file_content", "multi_replace_file_content":
            if let p = (args["Path"] as? String) ?? (args["TargetFile"] as? String) {
                return (tool.hasPrefix("write") ? "Write " : "Edit ") + URL(fileURLWithPath: p).lastPathComponent
            }
        case "read_file", "view_file":
            if let p = (args["Path"] as? String) ?? (args["AbsolutePath"] as? String) {
                return "Read " + URL(fileURLWithPath: p).lastPathComponent
            }
        case "search_web":
            if let q = args["query"] as? String { return "Search: " + String(q.prefix(40)) }
        case "ask_question", "ask_user_question", "request_user_input", "notify_user":
            return "Waiting for your answer"
        default:
            break
        }
        return tool.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private static func questionDetails(_ args: [String: Any]) -> (String?, [String]) {
        if let qs = args["questions"] as? [[String: Any]], let first = qs.first {
            let q = first["question"] as? String
            let opts = (first["options"] as? [String]) ?? []
            return (q, opts)
        }
        let m = (args["Message"] as? String) ?? (args["question"] as? String)
        return (m, [])
    }
}

// MARK: - Setup (~/.gemini/config/hooks.json)

enum AntigravitySetup {
    static var hooksURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/config/hooks.json")
    }

    static var promptForTools: Bool {
        get { UserDefaults.standard.bool(forKey: "agyPromptForTools") }
        set { UserDefaults.standard.set(newValue, forKey: "agyPromptForTools") }
    }

    static var isInstalled: Bool {
        guard let t = try? String(contentsOf: hooksURL) else { return false }
        return t.contains("/hook/antigravity") || t.contains("\\/hook\\/antigravity")
    }

    static let eventCommand = "curl -s -m 1 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/antigravity?app=${__CFBundleIdentifier}\" >/dev/null 2>&1; echo '{}'"
    static let permissionCommand = "curl -s -m 590 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/antigravity-permission?app=${__CFBundleIdentifier}\" 2>/dev/null || echo '{\"decision\":\"ask\"}'"

    static func install() throws {
        try? uninstall()
        let fm = FileManager.default
        try fm.createDirectory(at: hooksURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: hooksURL) {
            try data.write(to: hooksURL.appendingPathExtension("notchisland-backup"))
            root = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
        let flatHook: [[String: Any]] = [["type": "command", "command": eventCommand]]
        let preTool: [[String: Any]] = [[
            "matcher": "*",
            "hooks": [["type": "command", "command": permissionCommand, "timeout": 600]]
        ]]
        let postTool: [[String: Any]] = [[
            "matcher": "*",
            "hooks": flatHook
        ]]
        root["notchisland"] = [
            "SessionStart": flatHook,
            "PreInvocation": flatHook,
            "PostInvocation": flatHook,
            "PreToolUse": preTool,
            "PostToolUse": postTool,
            "Stop": flatHook
        ]
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: hooksURL, options: .atomic)
    }

    static func uninstall() throws {
        guard let data = try? Data(contentsOf: hooksURL),
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        root.removeValue(forKey: "notchisland")
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: hooksURL, options: .atomic)
    }
}

struct AntigravitySetupRow: View {
    @State private var installed = AntigravitySetup.isInstalled
    @AppStorage("agyPromptForTools") private var promptForTools = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .frame(width: 32, height: 32)
                    .background(Tint.antigravity.opacity(installed ? 1 : 0.25), in: Circle())
                    .foregroundStyle(installed ? .white : Tint.antigravity)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Antigravity live activity").font(.system(size: 13, weight: .bold))
                    Text(message ?? (installed ? "Connected: shows live sessions, questions, and Open button"
                                               : AntigravityDaemon.isAppInstalled ? "Adds hooks to ~/.gemini/config/hooks.json (backup kept)"
                                                                                   : "Install Antigravity first; running sessions & limits still sync"))
                        .font(.system(size: 11)).foregroundStyle(message == nil ? Theme.secondary : Theme.orange).lineLimit(2)
                }
                Spacer()
                Button(installed ? "Remove" : "Set Up") {
                    do {
                        if installed { try AntigravitySetup.uninstall() } else { try AntigravitySetup.install() }
                        installed = AntigravitySetup.isInstalled; message = nil
                    } catch { message = error.localizedDescription }
                }
                .buttonStyle(PillButtonStyle(fill: installed ? Theme.card : Tint.antigravity))
            }
            if installed {
                Toggle("Also prompt for commands & file edits", isOn: $promptForTools)
                    .toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 11)).foregroundStyle(Theme.ink2)
                    .padding(.leading, 42)
            }
        }
    }
}
