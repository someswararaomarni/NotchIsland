import AppKit
import EventKit
import SwiftUI

// MARK: - Calendar & reminders

final class CalendarStore: ObservableObject {
    static let shared = CalendarStore()
    let store = EKEventStore()

    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var reminders: [EKReminder] = []
    @Published private(set) var calendarAccess = false
    @Published private(set) var reminderAccess = false
    @Published var lastMessage = ""
    private var timer: Timer?
    private var syncTimer: Timer?
    private var alerted: Set<String> = []

    /// Asks macOS to fetch new data from calendar accounts now; changes then arrive via EKEventStoreChanged.
    func syncNow() {
        guard calendarAccess || reminderAccess else { return }
        store.refreshSourcesIfNecessary()
    }

    private static func hasAccess(_ type: EKEntityType) -> Bool {
        let s = EKEventStore.authorizationStatus(for: type)
        return s == .fullAccess || s.rawValue == 3   // 3 = legacy "authorized" on some systems
    }

    /// Calendar accounts macOS syncs (iCloud, Google, Outlook…), for the connect screen.
    var accounts: [String] { Array(Set(store.sources.filter { $0.sourceType != .birthdays }.map(\.title))).sorted() }

    static func openInternetAccounts() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
    }

    private init() {
        calendarAccess = Self.hasAccess(.event)
        reminderAccess = Self.hasAccess(.reminder)
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.reload(); self?.meetingAlerts()
        }
        // Ask macOS to sync accounts (Google, iCloud, Exchange) every 2 minutes so outside changes arrive sooner.
        syncTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in self?.syncNow() }
    }

    /// macOS won't ask again after a denial; send the person to the right Privacy page instead.
    var calendarDenied: Bool { EKEventStore.authorizationStatus(for: .event) == .denied }

    func requestAccess() {
        if calendarDenied {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            return
        }
        NSApp.activate(ignoringOtherApps: true)   // background apps must be frontmost for the prompt
        store.requestFullAccessToEvents { ok, _ in
            DispatchQueue.main.async { self.calendarAccess = ok; self.reload() }
        }
        store.requestFullAccessToReminders { ok, _ in
            DispatchQueue.main.async { self.reminderAccess = ok; self.reload() }
        }
    }

    func reload() {
        calendarAccess = Self.hasAccess(.event)
        reminderAccess = Self.hasAccess(.reminder)
        if calendarAccess {
            let start = Calendar.current.startOfDay(for: Date())
            let end = Calendar.current.date(byAdding: .day, value: 7, to: start)!
            let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            events = store.events(matching: pred)
                .filter { $0.endDate > Date() }
                .sorted { $0.startDate < $1.startDate }
                .prefix(30).map { $0 }
        }
        if reminderAccess {
            let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
            store.fetchReminders(matching: pred) { list in
                let sorted = (list ?? []).sorted {
                    ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
                }
                DispatchQueue.main.async { self.reminders = Array(sorted.prefix(20)) }
            }
        }
    }

    // MARK: Done / delete (deletions sync to Google/iCloud through macOS)

    @Published private(set) var doneEvents: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "doneEvents") ?? [])
    @Published var lastError: String?

    private static func key(_ e: EKEvent) -> String { (e.eventIdentifier ?? "") + "@" + String(e.startDate.timeIntervalSince1970) }
    func isDone(_ e: EKEvent) -> Bool { doneEvents.contains(Self.key(e)) }

    /// Hides the event from the island (it stays in the calendar).
    func markDone(_ e: EKEvent) {
        objectWillChange.send()                       // the Hub card and closed island refresh at once
        doneEvents.insert(Self.key(e))
        ActivityCenter.shared.remove(Self.rid(e))     // and its meeting reminder goes away
        UserDefaults.standard.set(Array(doneEvents.suffix(500)), forKey: "doneEvents")
        Haptics.tick()
    }
    func undoDone(_ e: EKEvent) {
        objectWillChange.send()
        doneEvents.remove(Self.key(e))
        UserDefaults.standard.set(Array(doneEvents), forKey: "doneEvents")
    }

    func delete(_ e: EKEvent, futureToo: Bool) {
        do {
            try store.remove(e, span: futureToo ? .futureEvents : .thisEvent, commit: true)
            lastMessage = "Deleted: \(e.title ?? "event")"
            Haptics.tick()
            reload()
        } catch { lastMessage = "Couldn't delete: \(error.localizedDescription)" }
    }

    func delete(_ r: EKReminder) {
        do {
            try store.remove(r, commit: true)
            Haptics.tick()
            reload()
        } catch { lastMessage = "Couldn't delete: \(error.localizedDescription)" }
    }

    func complete(_ r: EKReminder) {
        r.isCompleted = true
        try? store.save(r, commit: true)
        Haptics.tick()
        reload()
    }

    struct Draft { var title: String; var start: Date; var end: Date; var hasTime: Bool }

    /// Writable calendars, for the picker.
    var writableCalendars: [EKCalendar] { store.calendars(for: .event).filter(\.allowsContentModifications) }
    @Published var chosenCalendarID: String? = UserDefaults.standard.string(forKey: "eventCalendar")
    var chosenCalendar: EKCalendar? {
        chosenCalendarID.flatMap { id in writableCalendars.first { $0.calendarIdentifier == id } } ?? store.defaultCalendarForNewEvents
    }
    func choose(_ c: EKCalendar) { chosenCalendarID = c.calendarIdentifier; UserDefaults.standard.set(c.calendarIdentifier, forKey: "eventCalendar") }

    /// "Lunch with Rita tomorrow 1pm" → title "Lunch with Rita", tomorrow 13:00–14:00.
    func parse(_ text: String) -> Draft? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        let match = detector?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed))
        var title = trimmed
        var start = Calendar.current.date(byAdding: .hour, value: 1, to: Date())!
        var duration: TimeInterval = 3600
        if let m = match, let d = m.date {
            start = d
            if m.duration > 0 { duration = m.duration }
            if let r = Range(m.range, in: trimmed) {
                title = trimmed.replacingCharacters(in: r, with: "")
                    .replacingOccurrences(of: "  ", with: " ")
                    .trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
            }
        }
        return Draft(title: title.isEmpty ? trimmed : title, start: start, end: start.addingTimeInterval(duration), hasTime: match != nil)
    }

    func addEvent(from text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, calendarAccess, let draft = parse(trimmed) else { return }
        let e = EKEvent(eventStore: store)
        e.title = draft.title
        e.startDate = draft.start
        e.endDate = draft.end
        e.calendar = chosenCalendar
        do {
            try store.save(e, span: .thisEvent)
            lastMessage = "Added to \(e.calendar.title): \(draft.title) · \(draft.start.formatted(date: .abbreviated, time: .shortened))"
            Haptics.tick()
            reload()
        } catch { lastMessage = error.localizedDescription }
    }

    func legacyAddEvent(from text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, calendarAccess else { return }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        let match = detector?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed))
        var title = trimmed
        var start = Calendar.current.date(byAdding: .hour, value: 1, to: Date())!
        var duration: TimeInterval = 3600
        if let m = match, let d = m.date {
            start = d
            if m.duration > 0 { duration = m.duration }
            if let r = Range(m.range, in: trimmed) {
                title = trimmed.replacingCharacters(in: r, with: "")
                    .replacingOccurrences(of: "  ", with: " ")
                    .trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
            }
        }
        let e = EKEvent(eventStore: store)
        e.title = title.isEmpty ? trimmed : title
        e.startDate = start
        e.endDate = start.addingTimeInterval(duration)
        e.calendar = store.defaultCalendarForNewEvents
        do {
            try store.save(e, span: .thisEvent)
            lastMessage = "Added: \(e.title ?? "") · \(start.formatted(date: .abbreviated, time: .shortened))"
            Haptics.tick()
            reload()
        } catch { lastMessage = error.localizedDescription }
    }

    /// A join link from the event's URL, location or notes (Zoom, Meet, Teams, Webex).
    static func joinURL(_ e: EKEvent) -> URL? {
        if let u = e.url, isMeeting(u.absoluteString) { return u }
        let text = [e.location, e.notes].compactMap { $0 }.joined(separator: " ")
        let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let links = det?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
        return links.first { isMeeting($0.absoluteString) }
    }

    private static func isMeeting(_ s: String) -> Bool {
        ["zoom.us/", "meet.google.com/", "teams.microsoft.com/", "teams.live.com/", "webex.com/", "facetime.apple.com/"]
            .contains { s.contains($0) }
    }

    // MARK: Event reminders in the island

    static let reminderPrefix = "event-"
    /// Minutes before an event to remind (0 = off).
    @Published var leadMinutes: Int = UserDefaults.standard.object(forKey: "eventLead") as? Int ?? 30 {
        didSet { UserDefaults.standard.set(leadMinutes, forKey: "eventLead") }
    }
    private var popped: Set<String> = []          // "id@start#lead" / "#start"
    private var snoozedUntil: [String: Date] = [:]

    private static func rid(_ e: EKEvent) -> String { reminderPrefix + key(e) }
    /// The event behind a meeting reminder card.
    func event(forActivity id: String) -> EKEvent? { events.first { Self.rid($0) == id } }

    /// Every 30 s: pop the island `leadMinutes` before an event, keep a countdown pill until it starts,
    /// pop again at start (with Join for meetings), then clear 5 minutes in.
    private func meetingAlerts() {
        guard leadMinutes > 0 else { return }
        let now = Date()
        for e in events where !e.isAllDay && !isDone(e) {
            let id = Self.rid(e)
            let mins = e.startDate.timeIntervalSince(now) / 60
            guard mins > -5 else { ActivityCenter.shared.remove(id); continue }
            guard mins <= Double(leadMinutes) else { continue }
            if let until = snoozedUntil[id], until > now { continue }
            var a = ActivityCenter.shared.activities.first { $0.id == id } ??
                LiveActivity(id: id, kind: .custom, title: e.title ?? "Event", icon: "calendar",
                             color: Color(cgColor: e.calendar.cgColor))
            let span = "\(e.startDate.formatted(date: .omitted, time: .shortened))–\(e.endDate.formatted(date: .omitted, time: .shortened))"
            a.subtitle = (mins > 0.5 ? "In \(Int(mins.rounded())) min" : "Starting now") + " · " + span
            a.link = Self.joinURL(e)
            a.icon = a.link != nil ? "video.fill" : "calendar"
            // Pop open twice: at the lead time and at the start.
            let leadKey = id + "#lead", startKey = id + "#start"
            if !popped.contains(leadKey) { popped.insert(leadKey); a.needsInput = true }
            else if mins <= 0.5, !popped.contains(startKey) { popped.insert(startKey); a.needsInput = true; Feedback.play(.needsYou) }
            else { a.needsInput = false }
            ActivityCenter.shared.upsert(a)
            if a.needsInput {   // back to a quiet countdown pill after the pop
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    ActivityCenter.shared.update(id) { $0.needsInput = false }
                }
            }
        }
    }

    func snooze(_ activityID: String) {
        snoozedUntil[activityID] = Date().addingTimeInterval(300)
        popped.remove(activityID + "#lead")
        ActivityCenter.shared.remove(activityID)
        Haptics.tick()
    }

    /// Opens an event where it lives: Google Calendar (web, that day, that account) for Google events, else Apple Calendar.
    static func open(_ e: EKEvent) {
        let src = e.calendar.source
        let title = src?.title ?? ""
        let isGoogle = title.lowercased().contains("google") || title.lowercased().hasSuffix("gmail.com")
            || (src?.sourceIdentifier.lowercased().contains("google") ?? false)
        if isGoogle {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: e.startDate)
            var u = URLComponents(string: "https://calendar.google.com/calendar/r/day/\(c.year!)/\(c.month!)/\(c.day!)")!
            if title.contains("@") { u.queryItems = [.init(name: "authuser", value: title)] }   // the right account when signed in to several
            if let url = u.url { NSWorkspace.shared.open(url); return }
        }
        openCalendarApp()
    }

    static func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

// MARK: - Clipboard history (in memory only; skips password managers' concealed items)

final class ClipboardHistory: ObservableObject {
    static let shared = ClipboardHistory()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let text: String?
        let image: NSImage?
        let date: Date
        static func == (a: Item, b: Item) -> Bool { a.id == b.id }
    }

    @Published private(set) var items: [Item] = []
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var ignoreNext = false
    static let limit = 30

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        if ignoreNext { ignoreNext = false; return }
        let types = pb.types ?? []
        let concealed = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        if types.contains(where: { concealed.contains($0.rawValue) }) { return }
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.removeAll { $0.text == s }
            items.insert(Item(text: s, image: nil, date: Date()), at: 0)
        } else if let img = NSImage(pasteboard: pb) {
            items.insert(Item(text: nil, image: img, date: Date()), at: 0)
        }
        items = Array(items.prefix(Self.limit))
    }

    func copy(_ item: Item) {
        ignoreNext = true
        let pb = NSPasteboard.general
        pb.clearContents()
        if let t = item.text { pb.setString(t, forType: .string) }
        else if let i = item.image { pb.writeObjects([i]) }
        Haptics.tick()
    }

    func remove(_ item: Item) { items.removeAll { $0.id == item.id } }
    func clear() { items.removeAll() }
}
