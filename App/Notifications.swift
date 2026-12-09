import AppKit
import SQLite3

/// One notification, from macOS Notification Center or from the local /notify endpoint.
struct NotificationItem: Identifiable, Hashable {
    let id: String
    let bundle: String
    let title: String
    let subtitle: String
    let body: String
    let date: Date
    var thread: String = ""   // conversation: the app's thread id, else the title (WhatsApp: chat name)
    var imagePath: String = ""  // picture the app attached (WhatsApp: the sender's photo)
    var isMessage = false       // the app marked it as a message from a person
    var groupName: String = ""   // group chats (WhatsApp): the group's name; the title is then the sender
    var mediaPath: String = ""  // a second attachment: the photo or sticker itself
    var seq: Int = 0            // delivery order (record id) to break ties between same-second messages

    /// WhatsApp says "Sticker", "Photo", "GIF"… (often with an emoji) when the message is media.
    var mediaKind: String? {
        let b = body.lowercased()
        for k in ["sticker", "photo", "gif", "video", "voice message", "audio", "document"] where b.contains(k) && b.count < 40 { return k }
        return nil
    }

    /// I2 inline glyph: an SF Symbol for what kind of message this is, and whether it's a missed call (shown red).
    var glyph: (symbol: String, missed: Bool)? {
        let b = (body.isEmpty ? subtitle : body).lowercased()
        if b.contains("missed") && b.contains("video") { return ("video.slash.fill", true) }
        if b.contains("missed") && (b.contains("call") || b.contains("voice")) { return ("phone.down.fill", true) }
        guard b.count < 60 else { return nil }
        if b.contains("video call") { return ("video.fill", false) }
        if b.contains("voice call") || b.contains("calling") { return ("phone.fill", false) }
        if b.contains("location") { return ("mappin.and.ellipse", false) }
        if b.contains("contact") { return ("person.crop.circle", false) }
        if b.contains("poll") { return ("chart.bar.fill", false) }
        switch mediaKind {
        case "sticker": return ("face.smiling", false)
        case "photo": return ("camera.fill", false)
        case "gif": return ("play.square.fill", false)
        case "video": return ("video.fill", false)
        case "voice message", "audio": return ("mic.fill", false)
        case "document": return ("doc.fill", false)
        default: return nil
        }
    }

    /// The text without the emoji apps put in front ("☎️ Missed voice call", "📷 Photo") when we show our own glyph.
    var glyphText: String {
        let t = body.isEmpty ? subtitle : body
        guard glyph != nil else { return t }
        var u = Substring(t)
        while let c = u.first, c.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000) }) || c == " " { u = u.dropFirst() }
        return u.isEmpty ? t : String(u)
    }

    /// Who sent it inside a chat: the sender in a group, else the subtitle apps sometimes use.
    var sender: String { groupName.isEmpty ? subtitle : title }

    var chatKey: String { thread.isEmpty ? title : thread }
}

/// Notifications grouped by app, newest group first.
struct NotificationGroup: Identifiable {
    let bundle: String
    var items: [NotificationItem]
    var id: String { bundle }
    var latest: Date { items.first?.date ?? .distantPast }
    var appName: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            let n = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            // "Google Chrome Helper (Aperitif Alerts)" → "Google Chrome"
            if let r = n.range(of: " Helper") { return String(n[..<r.lowerBound]) }
            return n
        }
        return bundle.components(separatedBy: ".").last?.capitalized ?? bundle
    }
}

/// Reads the macOS Notification Center database (needs Full Disk Access) and merges in
/// notifications posted by your own apps to localhost:7777/notify.
final class NotificationStore: ObservableObject {
    static let shared = NotificationStore()

    @Published private(set) var groups: [NotificationGroup] = []
    @Published private(set) var needsAccess = false
    @Published var lastError: String?
    private var local: [NotificationItem] = []
    private var hidden: Set<String>
    private var lastModified: Date?
    private var timer: Timer?
    private static let limit = 300

    static var dbURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    }

    private init() {
        // Old-style ids ("sys-73") could hide new notifications that reused the number: drop them.
        hidden = Set((UserDefaults.standard.stringArray(forKey: "hiddenNotifications") ?? []).filter { $0.split(separator: "-").count >= 3 || !$0.hasPrefix("sys-") })
        reload(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.reload(force: false) }
    }

    var total: Int { groups.reduce(0) { $0 + $1.items.count } }

    // MARK: Actions

    func add(local item: NotificationItem) {
        local.insert(item, at: 0)
        local = Array(local.prefix(100))
        reload(force: true)
    }

    func dismiss(_ item: NotificationItem) { hide([item.id]) }
    func clear(_ group: NotificationGroup) { hide(group.items.map(\.id)) }
    func clearAll() {
        hide(groups.flatMap { $0.items.map(\.id) })
        if UserDefaults.standard.object(forKey: "clearInMacOS") as? Bool ?? true { SystemNotificationCenter.clearAll() }
    }
    func clear(chat key: String, in group: NotificationGroup) {
        hide(group.items.filter { $0.chatKey == key }.map(\.id))
    }

    private func hide(_ ids: [String]) {
        hidden.formUnion(ids)
        UserDefaults.standard.set(Array(hidden.suffix(3000)), forKey: "hiddenNotifications")
        reload(force: true)
    }

    func open(_ item: NotificationItem) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    /// Chat apps (and anything the app marks as a message from a person) go under "People".
    static let chatApps: Set<String> = ["net.whatsapp.WhatsApp", "desktop.WhatsApp", "com.apple.MobileSMS", "com.tinyspeck.slackmacgap",
                                        "ru.keepcoder.Telegram", "org.whispersystems.signal-desktop", "com.hnc.Discord", "com.facebook.archon"]
    static func isPerson(_ bundle: String, _ items: [NotificationItem]) -> Bool {
        chatApps.contains(bundle) || items.contains { $0.isMessage }
    }
    private static var imageCache: [String: NSImage] = [:]
    /// Finds `intents-remote-image-proxy:?proxyIdentifier=X` in a communication context and maps it to its file.
    /// The conversation's name when it's a group (more than one recipient), from the communication context.
    static func groupName(_ ctx: Data) -> String? {
        guard let pl = try? PropertyListSerialization.propertyList(from: ctx, format: nil),
              let objs = (pl as? [String: Any])?["$objects"] as? [Any] else { return nil }
        func deref(_ v: Any?) -> Any? {
            guard let v else { return nil }
            let d = "\(v)"   // CFKeyedArchiverUID prints as "<CFKeyedArchiverUID …>{value = N}"
            if let r = d.range(of: "value = "), let n = Int(d[r.upperBound...].prefix { $0.isNumber }), n < objs.count { return objs[n] }
            return v
        }
        for case let o as [String: Any] in objs where o["recipientCount"] != nil && o["sender"] != nil {
            let count = (deref(o["recipientCount"]) as? NSNumber)?.intValue ?? 0
            guard count > 1, let name = deref(o["displayName"]) as? String, !name.isEmpty, name != "$null" else { return nil }
            return name
        }
        return nil
    }

    static func proxiedImage(_ ctx: Data) -> String? {
        guard let pl = try? PropertyListSerialization.propertyList(from: ctx, format: nil),
              let objs = (pl as? [String: Any])?["$objects"] as? [Any] else { return nil }
        for case let u as String in objs where u.hasPrefix("intents-remote-image-proxy:") {
            guard let id = URLComponents(string: u)?.queryItems?.first(where: { $0.name == "proxyIdentifier" })?.value,
                  !id.contains("/") else { continue }
            let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Intents/Images/\(id)").path
            if FileManager.default.fileExists(atPath: path) { return path }
        }
        return nil
    }

    static func image(at path: String) -> NSImage? {
        guard !path.isEmpty else { return nil }
        if let c = imageCache[path] { return c }
        let p = path.hasPrefix("file://") ? (URL(string: path)?.path ?? path) : path
        guard let img = NSImage(contentsOfFile: p) else { return nil }
        imageCache[path] = img
        return img
    }

    static func openAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    // MARK: Loading

    func reload(force: Bool) {
        let mod = (try? FileManager.default.attributesOfItem(atPath: Self.dbURL.path + "-wal")[.modificationDate] as? Date)
            ?? (try? FileManager.default.attributesOfItem(atPath: Self.dbURL.path)[.modificationDate] as? Date)
        if !force, mod != nil, mod == lastModified { return }
        lastModified = mod
        let localItems = local
        let hiddenIDs = hidden
        DispatchQueue.global(qos: .utility).async {
            let (system, denied) = Self.readSystem()
            let all = (system + localItems).filter { !hiddenIDs.contains($0.id) }
            var byApp: [String: [NotificationItem]] = [:]
            for n in all { byApp[n.bundle, default: []].append(n) }
            let groups = byApp.map { NotificationGroup(bundle: $0.key, items: $0.value.sorted { abs($0.date.timeIntervalSince($1.date)) < 1 ? $0.seq > $1.seq : $0.date > $1.date }) }
                .sorted { $0.latest > $1.latest }
            DispatchQueue.main.async {
                self.needsAccess = denied
                self.groups = groups
            }
        }
    }

    /// Returns (items, accessDenied).
    private static func readSystem() -> ([NotificationItem], Bool) {
        guard FileManager.default.isReadableFile(atPath: dbURL.path) else { return ([], true) }
        var db: OpaquePointer?
        let uri = "file:\(dbURL.path)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db); return ([], true)
        }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT r.rec_id, a.identifier, r.data, COALESCE(r.delivered_date, r.request_date, 0)
        FROM record r JOIN app a ON a.app_id = r.app_id
        ORDER BY 4 DESC LIMIT \(limit)
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return ([], false) }
        defer { sqlite3_finalize(stmt) }
        var out: [NotificationItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let rec = sqlite3_column_int64(stmt, 0)
            let bundle = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "unknown"
            var title = "", subtitle = "", body = "", thread = "", image = "", media = "", group = "", message = false
            if let blob = sqlite3_column_blob(stmt, 2) {
                let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 2)))
                if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                    title = find("titl", in: plist) ?? ""
                    subtitle = find("subt", in: plist) ?? ""
                    body = find("body", in: plist) ?? ""
                    thread = find("thre", in: plist) ?? ""
                    if let req = (plist as? [String: Any])?["req"] as? [String: Any] {
                        let atts = (req["atta"] as? [[String: Any]] ?? []).compactMap { $0["pat"] as? String }
                        message = ((req["unct"] as? String) ?? "").contains("Messaging")
                        // Messaging apps (WhatsApp) pass the sender's photo through the system image proxy;
                        // then every attachment is the message's own media (sticker, photo), never the avatar.
                        if let ctx = req["uncc"] as? Data { group = groupName(ctx) ?? "" }
                        if let ctx = req["uncc"] as? Data, let p = proxiedImage(ctx) {
                            image = p
                            media = atts.first ?? ""
                        } else if message || req["uncc"] != nil {
                            if atts.count > 1 { image = atts[0]; media = atts[1] } else { media = atts.first ?? "" }
                        } else {
                            if let first = atts.first { image = first }
                            if atts.count > 1 { media = atts[1] }
                        }
                    }
                }
            }
            let date = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 3))
            guard !(title.isEmpty && body.isEmpty) else { continue }
            // rec_id alone is reused by macOS after notifications are cleared, so add the delivery time.
            out.append(NotificationItem(id: "sys-\(rec)-\(Int(date.timeIntervalSinceReferenceDate))", bundle: bundle, title: title,
                                        subtitle: subtitle, body: body, date: date, thread: thread,
                                        imagePath: image, isMessage: message, groupName: group, mediaPath: media, seq: Int(rec)))
        }
        return (out, false)
    }

    /// Finds a string value for `key` anywhere in a decoded property list.
    private static func find(_ key: String, in obj: Any) -> String? {
        if let d = obj as? [String: Any] {
            if let v = d[key] as? String { return v }
            for v in d.values { if let r = find(key, in: v) { return r } }
        } else if let a = obj as? [Any] {
            for v in a { if let r = find(key, in: v) { return r } }
        }
        return nil
    }
}


/// Clears macOS Notification Center by pressing its own Clear All / Close buttons (Accessibility).
/// macOS has no API to remove other apps' notifications; this is the same thing you'd click yourself.
enum SystemNotificationCenter {
    static func clearAll() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else { return }
        let script = """
        tell application "System Events"
          -- open Notification Center (click the clock in the menu bar)
          tell process "ControlCenter" to click (first menu bar item of menu bar 1 whose description contains "Clock")
          delay 0.8
          tell process "NotificationCenter"
            repeat 12 times
              set pressed to false
              try
                set els to entire contents of window 1
                repeat with e in els
                  try
                    repeat with a in actions of e
                      set n to name of a
                      if n contains "Clear All" or n contains "Close" then
                        perform a
                        set pressed to true
                        delay 0.3
                        exit repeat
                      end if
                    end repeat
                  end try
                  if pressed then exit repeat
                end repeat
              end try
              if not pressed then exit repeat
            end repeat
          end tell
          key code 53
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async { _ = MusicController.run(script) }
    }
}

import ApplicationServices


// MARK: - Replies

/// Replying from the island. macOS doesn't let apps answer other apps' notifications directly, so:
/// Messages sends through its own scripting; WhatsApp opens the chat with your text filled in (press Return to send);
/// any other app opens with your text copied, ready to paste.
enum ReplyService {
    enum Outcome { case sent, prefilled, copied, failed(String) }

    static func canSendDirectly(_ n: NotificationItem) -> Bool { n.bundle == "com.apple.MobileSMS" && !n.thread.isEmpty }

    static func reply(to n: NotificationItem, text: String, done: @escaping (Outcome) -> Void) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        switch n.bundle {
        case "com.apple.MobileSMS" where !n.thread.isEmpty:
            DispatchQueue.global(qos: .userInitiated).async {
                let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
                let src = "tell application \"Messages\" to send \"\(esc(t))\" to chat id \"\(esc(n.thread))\""
                var err: NSDictionary?
                NSAppleScript(source: src)?.executeAndReturnError(&err)
                DispatchQueue.main.async { done(err == nil ? .sent : .failed("Couldn't send. Allow NotchIsland to control Messages in System Settings › Privacy › Automation.")) }
            }
        case "net.whatsapp.WhatsApp", "desktop.WhatsApp":
            // WhatsApp's notifications only carry a private chat id, so do what a person would do:
            // open WhatsApp, search the chat by name, paste the reply, press Return, then come back.
            guard AXIsProcessTrusted() else {
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
                copyAndOpen(n, t)
                done(.failed("To send WhatsApp replies from the island, allow NotchIsland in System Settings › Privacy & Security › Accessibility, then try again."))
                return
            }
            sendViaWhatsApp(chat: n.title, text: t, bundle: n.bundle, done: done)
        default:
            copyAndOpen(n, t); done(.copied)
        }
    }

    /// Sends a WhatsApp reply the way a person would, but aimed straight at WhatsApp:
    /// the island lets go of the keyboard, WhatsApp comes forward, the chat is found by name,
    /// the reply goes into the message box and Return sends it. Keys are posted to WhatsApp's process only.
    private static func sendViaWhatsApp(chat: String, text: String, bundle: String, done: @escaping (Outcome) -> Void) {
        let previous = NSWorkspace.shared.frontmostApplication
        let pb = NSPasteboard.general
        let saved = pb.string(forType: .string)
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { done(.failed("WhatsApp isn't installed.")); return }

        // 1. Let go of the keyboard: close the island so its reply box can't catch the keystrokes.
        NotificationCenter.default.post(name: .niReleaseKeyboard, object: nil)

        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { app, _ in
            guard let app else { DispatchQueue.main.async { done(.failed("Couldn't open WhatsApp.")) }; return }
            let pid = app.processIdentifier
            let q = DispatchQueue.main
            func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
                let src = CGEventSource(stateID: .hidSystemState)
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down); e?.flags = flags
                    e?.postToPid(pid)
                }
            }
            func paste(_ s: String) { pb.clearContents(); pb.setString(s, forType: .string); key(9, .maskCommand) }
            let ax = AXUIElementCreateApplication(pid)

            q.asyncAfter(deadline: .now() + 1.0) {
                app.activate()
                // 2. Find the chat: WhatsApp's search field, filled directly; fall back to ⌘F + paste.
                if let search = AXFind.first(in: ax, where: { AXFind.isSearchField($0) }) {
                    AXUIElementSetAttributeValue(search, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                    AXUIElementSetAttributeValue(search, kAXValueAttribute as CFString, chat as CFString)
                } else {
                    key(3, .maskCommand); usleep(250_000); key(0, .maskCommand); paste(chat)
                }
                q.asyncAfter(deadline: .now() + 1.1) {
                    key(36)                                   // Return: open the top result
                    q.asyncAfter(deadline: .now() + 0.9) {
                        // 3. The message box: fill it directly when WhatsApp exposes it, else paste.
                        if let box = AXFind.first(in: ax, where: { AXFind.isMessageBox($0) }) {
                            AXUIElementSetAttributeValue(box, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                            AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, text as CFString)
                            if (AXFind.string(box, kAXValueAttribute) ?? "") != text { paste(text) }
                        } else {
                            paste(text)
                        }
                        q.asyncAfter(deadline: .now() + 0.4) {
                            if UserDefaults.standard.bool(forKey: "replyDryRun") {   // test mode: leave it typed, don't send
                                pb.clearContents(); if let saved { pb.setString(saved, forType: .string) }
                                done(.prefilled); return
                            }
                            key(36)                           // Return: send
                            q.asyncAfter(deadline: .now() + 0.5) {
                                pb.clearContents(); if let saved { pb.setString(saved, forType: .string) }
                                previous?.activate()
                                done(.sent)
                            }
                        }
                    }
                }
            }
        }
    }

    private static func copyAndOpen(_ n: NotificationItem, _ t: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(t, forType: .string)
        NotificationStore.shared.open(n)
    }
}

extension Notification.Name { static let niReleaseKeyboard = Notification.Name("niReleaseKeyboard") }

/// Small helpers to look through another app's on-screen controls (Accessibility).
enum AXFind {
    static func string(_ e: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success else { return nil }
        return v as? String
    }
    static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success else { return [] }
        return (v as? [AXUIElement]) ?? []
    }
    /// Breadth-first search, limited so a huge chat history can't stall us.
    static func first(in root: AXUIElement, where match: (AXUIElement) -> Bool) -> AXUIElement? {
        var queue = [root]; var seen = 0
        while !queue.isEmpty, seen < 4000 {
            let e = queue.removeFirst(); seen += 1
            if match(e) { return e }
            queue.append(contentsOf: children(e))
        }
        return nil
    }
    static func isSearchField(_ e: AXUIElement) -> Bool {
        let role = string(e, kAXRoleAttribute) ?? "", sub = string(e, kAXSubroleAttribute) ?? ""
        let label = ((string(e, kAXDescriptionAttribute) ?? "") + " " + (string(e, kAXPlaceholderValueAttribute as String) ?? "") + " " + (string(e, kAXTitleAttribute) ?? "")).lowercased()
        return (role == kAXTextFieldRole as String || sub == kAXSearchFieldSubrole as String) && (sub == kAXSearchFieldSubrole as String || label.contains("search"))
    }
    static func isMessageBox(_ e: AXUIElement) -> Bool {
        let role = string(e, kAXRoleAttribute) ?? ""
        guard role == kAXTextAreaRole as String || role == kAXTextFieldRole as String else { return false }
        let label = ((string(e, kAXDescriptionAttribute) ?? "") + " " + (string(e, kAXPlaceholderValueAttribute as String) ?? "")).lowercased()
        return label.contains("message") || label.contains("type")
    }
}
