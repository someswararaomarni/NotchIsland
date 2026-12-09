import AppKit
import SQLite3
import SwiftUI

/// Codex inside the ChatGPT app: shows a live card while a Codex task runs, and "Done" when it finishes.
/// Reads (read-only) the app's local task list in ~/.codex/sqlite/codex.db. Approvals stay in ChatGPT's window:
/// the app has no way for other apps to answer them.
final class CodexAppWatcher {
    static let shared = CodexAppWatcher()
    static let bundleID = "com.openai.codex"
    private let db = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sqlite/codex.db")
    private var timer: Timer?
    private var running: [String: Date] = [:]     // thread id → when we first saw it running

    func start() {
        guard FileManager.default.fileExists(atPath: db.path) else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        DispatchQueue.global(qos: .utility).async {
            let rows = self.activeTurns()
            DispatchQueue.main.async { self.apply(rows) }
        }
    }

    private struct Turn { let thread: String; let title: String; let cwd: String }

    private func activeTurns() -> [Turn]? {
        var h: OpaquePointer?
        guard sqlite3_open_v2("file:\(db.path)?mode=ro", &h, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { sqlite3_close(h); return nil }
        defer { sqlite3_close(h) }
        sqlite3_busy_timeout(h, 200)
        let sql = """
        SELECT t.thread_id, COALESCE(c.display_title, ''), COALESCE(c.cwd, '')
        FROM active_chat_turns t LEFT JOIN local_thread_catalog c ON c.thread_id = t.thread_id
        """
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(h, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(st) }
        var out: [Turn] = []
        while sqlite3_step(st) == SQLITE_ROW {
            func col(_ i: Int32) -> String { sqlite3_column_text(st, i).map { String(cString: $0) } ?? "" }
            out.append(Turn(thread: col(0), title: col(1), cwd: col(2)))
        }
        return out
    }

    private func apply(_ rows: [Turn]?) {
        guard let rows else { return }
        let center = ActivityCenter.shared
        let now = Set(rows.map(\.thread))
        for r in rows {
            let id = "codexapp-" + r.thread
            let project = r.cwd.isEmpty ? "ChatGPT" : URL(fileURLWithPath: r.cwd).lastPathComponent
            if running[r.thread] == nil { running[r.thread] = Date() }
            var a = center.activities.first { $0.id == id } ??
                LiveActivity(id: id, kind: .agent, title: "Codex", subtitle: project, icon: "chevron.left.forwardslash.chevron.right",
                             color: Color(red: 0.55, green: 0.6, blue: 1.0), appBundleID: Self.bundleID)
            a.finished = false
            a.subtitle = project
            if !r.title.isEmpty { a.prompt = r.title }
            a.started = running[r.thread]
            if a.steps.isEmpty { a.steps = [ActivityStep(text: "Working in ChatGPT", state: .current)] }
            center.upsert(a)
        }
        // Turns that just ended → Done.
        for (thread, _) in running where !now.contains(thread) {
            running.removeValue(forKey: thread)
            let id = "codexapp-" + thread
            center.update(id) { a in
                a.finished = true; a.needsInput = false; a.color = Theme.green
                a.steps = a.steps.map { var s = $0; if s.state == .current { s.state = .done }; return s }
            }
        }
    }
}
