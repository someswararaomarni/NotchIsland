import AppKit
import SwiftUI

/// Codex CLI live activity.
/// 1. Follows the newest session log (~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl) for steps and approvals.
/// 2. Codex's official `notify` setting (config.toml) tells the island when a turn finishes.
final class CodexWatcher {
    static let shared = CodexWatcher()
    static let activityID = "codex"

    private let root: URL = ProcessInfo.processInfo.environment["NI_CODEX_DIR"].map { URL(fileURLWithPath: $0) }   // debug
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
    private var timer: Timer?
    private var file: URL?
    private var offset: UInt64 = 0
    private var buffer = Data()
    private var project = ""
    private var lastEvent = Date.distantPast

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        // Switch to the newest session file that changed in the last 2 minutes.
        if let newest = newestSession(), newest != file {
            file = newest
            offset = 0
            buffer.removeAll()
            project = ""
        }
        readNewLines()
        // Quiet for 10 minutes and finished → drop it.
        if Date().timeIntervalSince(lastEvent) > 600 { ActivityCenter.shared.remove(Self.activityID) }
    }

    private func newestSession() -> URL? {
        let cutoff = Date().addingTimeInterval(-120)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var best: (URL, Date)?
        for case let url as URL in e where url.pathExtension == "jsonl" {
            let d = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if d > cutoff, d > (best?.1 ?? .distantPast) { best = (url, d) }
        }
        return best?.0
    }

    private func readNewLines() {
        guard let file, let h = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? h.close() }
        // First look at a session: skip history older than the last ~200 KB.
        let size = (try? h.seekToEnd()) ?? 0
        if offset == 0 && size > 200_000 { offset = size - 200_000 }
        guard size > offset else { return }
        try? h.seek(toOffset: offset)
        let data = h.readDataToEndOfFile()
        offset += UInt64(data.count)
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { handle(j) }
        }
    }

    // MARK: Session events → activity

    private func handle(_ j: [String: Any]) {
        let type = j["type"] as? String ?? ""
        let p = j["payload"] as? [String: Any] ?? [:]
        let ptype = p["type"] as? String ?? ""
        lastEvent = Date()

        switch (type, ptype) {
        case ("session_meta", _):
            if let cwd = p["cwd"] as? String { project = URL(fileURLWithPath: cwd).lastPathComponent }
        case ("turn_context", _):
            if let cwd = p["cwd"] as? String { project = URL(fileURLWithPath: cwd).lastPathComponent }
        case ("event_msg", "task_started"), ("event_msg", "user_message"):
            update { a in
                if ptype == "user_message" { a.steps = []; if let m = p["message"] as? String { a.subtitle = self.sub(m) } }
                a.finished = false; a.needsInput = false; a.detail = nil; a.color = Theme.accent
            }
        case ("response_item", "function_call"), ("response_item", "local_shell_call"), ("response_item", "custom_tool_call"):
            update { a in
                a.steps.removeAll { $0.state == .current }
                a.steps.append(ActivityStep(text: Self.describe(p), state: .current))
                a.steps = Array(a.steps.suffix(6))
                a.needsInput = false; a.finished = false
            }
        case ("response_item", "function_call_output"), ("response_item", "custom_tool_call_output"),
             ("event_msg", "exec_command_end"), ("event_msg", "patch_apply_end"):
            update { a in
                if let i = a.steps.lastIndex(where: { $0.state == .current }) { a.steps[i].state = .done }
                a.needsInput = false; a.detail = nil
            }
        case ("event_msg", let t) where t.contains("approval_request"):
            update { a in
                a.needsInput = true
                a.detail = "Wants approval to " + Self.describe(p).lowercased()
            }
        case ("event_msg", "task_complete"), ("event_msg", "turn_aborted"):
            finish(aborted: ptype == "turn_aborted")
        default:
            break
        }
    }

    /// Called by Codex's `notify` command at the end of a turn.
    func turnComplete(_ json: [String: Any]) {
        if let cwd = json["cwd"] as? String { project = URL(fileURLWithPath: cwd).lastPathComponent }
        finish(aborted: false)
    }

    private func finish(aborted: Bool) {
        update { a in
            a.steps = a.steps.map { var s = $0; if s.state == .current { s.state = .done }; return s }
            a.finished = true; a.needsInput = false; a.detail = aborted ? "Stopped" : nil
            a.color = aborted ? Theme.orange : Theme.green
        }
    }

    private func update(_ change: @escaping (inout LiveActivity) -> Void) {
        DispatchQueue.main.async {
            var a = ActivityCenter.shared.activities.first { $0.id == Self.activityID } ??
                LiveActivity(id: Self.activityID, kind: .agent, title: "Codex", subtitle: self.project,
                             icon: "terminal", color: Theme.accent, appBundleID: Self.terminalBundle())
            if a.subtitle.isEmpty { a.subtitle = self.project }
            change(&a)
            ActivityCenter.shared.upsert(a)
        }
    }

    private func sub(_ prompt: String) -> String {
        project.isEmpty ? String(prompt.prefix(60)) : "\(project) · \(prompt.prefix(60))"
    }

    private static func describe(_ p: [String: Any]) -> String {
        let name = p["name"] as? String ?? (p["type"] as? String ?? "step")
        var args: [String: Any] = [:]
        if let s = p["arguments"] as? String, let d = s.data(using: .utf8),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { args = j }
        if let a = p["action"] as? [String: Any] { args.merge(a) { x, _ in x } }
        if args["command"] == nil, let c = p["command"] { args["command"] = c }   // approval requests carry it directly
        if let cmd = args["command"] as? [String] {
            // ["bash", "-lc", "real command"] → the real command
            return "Run: " + String((cmd.last ?? cmd.joined(separator: " ")).prefix(60))
        }
        if let cmd = args["command"] as? String { return "Run: " + String(cmd.prefix(60)) }
        if let input = p["input"] as? String, name.contains("patch") {
            let file = input.components(separatedBy: "\n").first { $0.contains("*** ") && $0.contains("File:") }?
                .components(separatedBy: "File:").last?.trimmingCharacters(in: .whitespaces) ?? ""
            return "Edit " + URL(fileURLWithPath: file).lastPathComponent
        }
        return name.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static func terminalBundle() -> String? {
        ["com.openai.codex", "com.mitchellh.ghostty", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
         "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.apple.Terminal"]
            .first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }
}

// MARK: - Setup: Codex `notify` in ~/.codex/config.toml

enum CodexSetup {
    static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/config.toml")
    }
    static let marker = "# NotchIsland"
    /// Codex passes the event JSON as the last argument; forward it to the island.
    static let notifyLine = #"notify = ["sh", "-c", "curl -s -m 1 -X POST --data-binary \"$1\" http://127.0.0.1:7777/hook/codex >/dev/null 2>&1 || true", "notchisland"] # NotchIsland"#

    static var isCodexInstalled: Bool {
        FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path)
            || ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"].contains { FileManager.default.fileExists(atPath: $0) }
    }
    /// Codex reads Claude-style hooks from ~/.codex/hooks.json; we add ours next to anything already there.
    static var hooksURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/hooks.json") }
    static var isInstalled: Bool {
        guard let t = try? String(contentsOf: hooksURL) else { return false }
        return t.contains("agent=codex")
    }
    static let events = ["PermissionRequest", "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "SessionEnd"]
    static let eventCommand = "curl -s -m 1 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/claude?agent=codex&app=${__CFBundleIdentifier}\" >/dev/null 2>&1 || true"
    static let permissionCommand = "curl -s -m 590 -X POST --data-binary @- \"http://127.0.0.1:\(LocalServer.port)/hook/claude-permission?agent=codex&app=${__CFBundleIdentifier}\" 2>/dev/null || true"

    /// Adds our hooks to ~/.codex/hooks.json (backup kept). Doesn't touch config.toml.
    static func install() throws {
        try? uninstall()
        let fm = FileManager.default
        try fm.createDirectory(at: hooksURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: hooksURL) {
            try data.write(to: hooksURL.appendingPathExtension("notchisland-backup"))
            root = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for e in events {
            let entry: [String: Any] = e == "PermissionRequest"
                ? ["type": "command", "command": permissionCommand, "timeout": 600]
                : ["type": "command", "command": eventCommand]
            var groups = hooks[e] as? [[String: Any]] ?? []
            var g: [String: Any] = ["hooks": [entry]]
            if ["PreToolUse", "PostToolUse", "PermissionRequest"].contains(e) { g["matcher"] = "*" }
            groups.append(g)
            hooks[e] = groups
        }
        root["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: hooksURL, options: .atomic)
    }

    static func uninstall() throws {
        guard let data = try? Data(contentsOf: hooksURL),
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any] else { return }
        for (e, v) in hooks {
            guard let groups = v as? [[String: Any]] else { continue }
            let kept = groups.filter { g in !((g["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains("agent=codex") == true } ?? false) }
            hooks[e] = kept.isEmpty ? nil : kept
        }
        root["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: hooksURL, options: .atomic)
    }
}

struct CodexSetupRow: View {
    @State private var installed = CodexSetup.isInstalled
    @State private var message: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "terminal")
                .frame(width: 32, height: 32)
                .background(Theme.accent.opacity(installed ? 1 : 0.25), in: Circle())
                .foregroundStyle(installed ? Tint.shared.onAccent : Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Codex live activity").font(.system(size: 13, weight: .bold))
                Text(message ?? (installed ? "Connected: steps, Allow / Deny and “done” show in the island"
                                           : CodexSetup.isCodexInstalled ? "Adds hooks to ~/.codex/hooks.json (backup kept)"
                                                                         : "Install the Codex CLI first; progress shows automatically"))
                    .font(.system(size: 11)).foregroundStyle(message == nil ? Theme.secondary : Theme.orange).lineLimit(2)
            }
            Spacer()
            Button(installed ? "Remove" : "Set Up") {
                do {
                    if installed { try CodexSetup.uninstall() } else { try CodexSetup.install() }
                    installed = CodexSetup.isInstalled; message = nil
                } catch { message = error.localizedDescription }
            }
            .buttonStyle(PillButtonStyle(fill: installed ? Theme.card : Theme.accent))
        }
    }
}
