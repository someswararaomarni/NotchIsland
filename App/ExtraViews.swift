import SwiftUI
import EventKit

// MARK: - Display controls

struct DisplaySection: View {
    @ObservedObject var d = DisplayController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(d.screens) { s in
                HStack(spacing: 10) {
                    Image(systemName: s.builtIn ? "laptopcomputer" : "display")
                        .font(.system(size: 13)).frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(s.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            if !s.builtIn {
                                Text(d.mode(for: s)).font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.secondary)
                                    .help(DDC.works ? "Changes the monitor's own brightness (DDC)"
                                                    : "This monitor doesn't accept brightness commands, so the picture is dimmed instead")
                            }
                            Spacer()
                            Text("\(Int((d.brightness[s.id] ?? 0) * 100))%").font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(Theme.secondary)
                        }
                        HStack(spacing: 6) {
                            Button { d.step(s.id, by: -0.1) } label: { Image(systemName: "sun.min.fill") }
                                .buttonStyle(IconCircleStyle(size: 22))
                                .accessibilityLabel("Dimmer")
                            BrightnessBar(value: Binding(get: { d.brightness[s.id] ?? 0.5 },
                                                         set: { d.setBrightness($0, for: s.id) }))
                            Button { d.step(s.id, by: 0.1) } label: { Image(systemName: "sun.max.fill") }
                                .buttonStyle(IconCircleStyle(size: 22))
                                .accessibilityLabel("Brighter")
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                if d.screens.count > 1 {
                    SelectPill(title: "Extend", icon: "rectangle.split.2x1", selected: !d.mirrored) { d.setMirrored(false) }
                    SelectPill(title: "Mirror", icon: "rectangle.on.rectangle", selected: d.mirrored) { d.setMirrored(true) }
                }
                SelectPill(title: "Night Shift", icon: "moon.stars", selected: d.nightShift, tint: Theme.orange) {
                    d.setNightShift(!d.nightShift)
                }
                SelectPill(title: "Dark mode", icon: "circle.lefthalf.filled", selected: d.darkMode) { d.setDarkMode(!d.darkMode) }
            }
        }
        .onAppear { d.refresh() }
    }
}

/// Native macOS slider: tracks the mouse itself, so it works inside the swipeable pages.
struct BrightnessBar: View {
    @Binding var value: Double
    @ObservedObject private var tint = Tint.shared
    var body: some View {
        Slider(value: $value, in: 0...1)
            .controlSize(.small)
            .tint(tint.color)
            .labelsHidden()
    }
}

// MARK: - Pomodoro

struct PomodoroSection: View {
    @ObservedObject var p = Pomodoro.shared
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer").font(.system(size: 14)).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text("Focus timer").font(.system(size: 12, weight: .bold))
                Text(p.isActive ? "\(p.phase.rawValue) · round \(p.round) of 4" : "Long break after every 4th round")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            if p.isActive {
                PomodoroButtons()
            } else {
                ForEach([15, 25, 50], id: \.self) { m in
                    SelectPill(title: "\(m) min", selected: false) { p.start(minutes: m) }
                }
            }
        }
    }
}

struct PomodoroButtons: View {
    @ObservedObject var p = Pomodoro.shared
    var body: some View {
        HStack(spacing: 6) {
            Button { p.running ? p.pause() : p.start() } label: {
                Label(p.running ? "Pause" : "Resume", systemImage: p.running ? "pause.fill" : "play.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
            Button { p.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(SecondaryButtonStyle())
        }
    }
}

// MARK: - Calendar

struct CalendarTab: View {
    @ObservedObject var cal = CalendarStore.shared
    @State private var text = ""
    @State private var showDone = false
    @State private var confirmReminder: String?
    @State private var selectedDay = 0
    @State private var picking = false

    var body: some View {
        content.onAppear { cal.syncNow(); cal.reload() }   // fresh data whenever the page opens
    }

    @ViewBuilder private var content: some View {
        if !cal.calendarAccess {
            HStack(spacing: 14) {
                connectOption(icon: "calendar", color: Color(red: 0.04, green: 0.52, blue: 1),
                              title: "Mac Calendar", sub: "iCloud and any accounts already on this Mac",
                              button: cal.calendarDenied ? "Open Privacy Settings" : "Connect") { cal.requestAccess() }
                connectOption(icon: "g.circle.fill", color: Color(red: 0.26, green: 0.52, blue: 0.96),
                              title: "Google Calendar", sub: "Add your Google account in System Settings, then connect. Your password stays with macOS.",
                              button: "Add Google account") { CalendarStore.openInternetAccounts(); cal.requestAccess() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                dayStrip
                HStack(alignment: .top, spacing: 10) {
                    agenda
                    remindersCard.frame(width: 210)
                }
                .frame(maxHeight: .infinity)
                addBox
            }
        }
    }

    // MARK: K1 pieces

    private var days: [Date] {
        let start = Calendar.current.startOfDay(for: Date())
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }
    private var selectedDate: Date { days[min(selectedDay, days.count - 1)] }
    private func events(on d: Date) -> [EKEvent] {
        cal.events.filter { Calendar.current.isDate($0.startDate, inSameDayAs: d) || ($0.startDate < d && $0.endDate > d) }
    }

    private var dayStrip: some View {
        HStack(spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                let on = i == selectedDay
                let has = !events(on: d).filter { !cal.isDone($0) }.isEmpty
                Button { Haptics.tick(); withAnimation(Motion.content) { selectedDay = i } } label: {
                    VStack(spacing: 2) {
                        Text(i == 0 ? "TODAY" : d.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                            .font(.system(size: 9, weight: .semibold)).kerning(0.4)
                            .foregroundStyle(on ? Color.white.opacity(0.85) : Theme.ink3)
                        Text(d.formatted(.dateTime.day())).font(.system(size: 15 * Appearance.shared.textScale, weight: .bold))
                            .foregroundStyle(on ? .white : Theme.ink)
                        Circle().fill(on ? Color.white : Tint.shared.color).frame(width: 4, height: 4).opacity(has ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Tint.shared.color : Color.white.opacity(0.04)))
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private var agenda: some View {
        let list = events(on: selectedDate)
        let visible = list.filter { showDone || !cal.isDone($0) }
        let doneCount = list.filter { cal.isDone($0) }.count
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                cardLabel((selectedDay == 0 ? "Today" : selectedDate.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                          + " · \(visible.count) event\(visible.count == 1 ? "" : "s")")
                Spacer()
                if doneCount > 0 {
                    Button(showDone ? "Hide done" : "\(doneCount) done") { withAnimation(Motion.content) { showDone.toggle() } }
                        .buttonStyle(.plain).font(Theme.sm(.semibold)).foregroundStyle(Tint.shared.color)
                }
            }
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if visible.isEmpty {
                        Text(selectedDay == 0 ? "Nothing else today" : "Nothing planned")
                            .font(Theme.md()).foregroundStyle(Theme.ink2).padding(.top, 6)
                    }
                    ForEach(visible, id: \.eventIdentifier) { e in EventRow(event: e) }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassTile(tint: nil, radius: 12))
    }

    private var remindersCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                cardLabel("Reminders · \(cal.reminders.count)")
                Spacer()
                Menu {
                    Section("Island reminder before events") {
                        ForEach([0, 10, 15, 30, 60], id: \.self) { m in
                            Button((m == 0 ? "Off" : "\(m) min before") + (cal.leadMinutes == m ? "  ✓" : "")) { cal.leadMinutes = m }
                        }
                    }
                    Section("Calendars: " + cal.accounts.joined(separator: ", ")) {
                        Button("Add an account…") { CalendarStore.openInternetAccounts() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if cal.reminders.isEmpty {
                        Text("All done").font(Theme.md()).foregroundStyle(Theme.ink2).padding(.top, 6)
                    }
                    ForEach(cal.reminders, id: \.calendarItemIdentifier) { r in
                        HStack(alignment: .top, spacing: 7) {
                            Button { withAnimation(Motion.content) { cal.complete(r) } } label: {
                                HStack(alignment: .top, spacing: 7) {
                                    Circle().strokeBorder(Color(cgColor: r.calendar.cgColor), lineWidth: 1.5).frame(width: 13, height: 13).padding(.top, 1)
                                    Text(r.title ?? "").font(Theme.md(.regular)).foregroundStyle(Theme.ink).lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .help("Mark as completed")
                            if confirmReminder == r.calendarItemIdentifier {
                                Button("Delete?") { withAnimation(Motion.content) { cal.delete(r); confirmReminder = nil } }
                                    .buttonStyle(.plain).font(Theme.sm(.bold)).foregroundStyle(Theme.red)
                            } else {
                                Button { confirmReminder = r.calendarItemIdentifier } label: {
                                    Image(systemName: "trash").font(.system(size: 9))
                                }
                                .buttonStyle(.plain).foregroundStyle(Theme.ink3)
                                .help("Delete reminder")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(GlassTile(tint: nil, radius: 12))
    }

    private var addBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Tint.shared.color)
                TextField("Add an event, e.g. Lunch with Rita tomorrow 1pm", text: $text)
                    .textFieldStyle(.plain).font(Theme.md(.regular))
                    .onSubmit { add() }
                if !text.isEmpty {
                    Text("⏎ Add").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 6).frame(height: 18)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(GlassTile(tint: cal.parse(text) != nil ? Tint.shared.color : nil, radius: 9))
            if let d = cal.parse(text) {
                // Live preview: what Return will create, styled like the island's chips.
                HStack(spacing: 6) {
                    Text(d.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    previewChip(icon: "calendar", text: Self.dayText(d))
                    previewChip(icon: "clock", text: Self.timeText(d))
                    Button { withAnimation(Motion.content) { picking.toggle() } } label: {
                        HStack(spacing: 5) {
                            Circle().fill(cal.chosenCalendar.map { Color(cgColor: $0.cgColor) } ?? Tint.shared.color).frame(width: 7, height: 7)
                            Text(cal.chosenCalendar?.title ?? "Calendar").font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                            Image(systemName: picking ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                        }
                        .padding(.horizontal, 8).frame(height: 20)
                        .foregroundStyle(Theme.ink)
                        .background(Capsule().fill(Color.white.opacity(picking ? 0.16 : 0.08)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
                        .fixedSize()
                    }
                    .buttonStyle(PressableStyle())
                    Spacer(minLength: 0)
                }
                .padding(.leading, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
                if picking {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(cal.writableCalendars, id: \.calendarIdentifier) { c in
                                let on = c.calendarIdentifier == cal.chosenCalendar?.calendarIdentifier
                                Button { Haptics.tick(); cal.choose(c); withAnimation(Motion.content) { picking = false } } label: {
                                    HStack(spacing: 5) {
                                        Circle().fill(Color(cgColor: c.cgColor)).frame(width: 8, height: 8)
                                        Text(c.title).font(.system(size: 11, weight: on ? .bold : .medium))
                                        Text(c.source.title).font(.system(size: 9.5)).foregroundStyle(Theme.ink3)
                                        if on { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
                                    }
                                    .padding(.horizontal, 9).frame(height: 24)
                                    .foregroundStyle(Theme.ink)
                                    .background(Capsule().fill(on ? Color(cgColor: c.cgColor).opacity(0.25) : Color.white.opacity(0.06)))
                                    .overlay(Capsule().strokeBorder(on ? Color(cgColor: c.cgColor).opacity(0.7) : Color.white.opacity(0.12)))
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                        .padding(.leading, 4)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            } else if !cal.lastMessage.isEmpty {
                Label(cal.lastMessage, systemImage: "checkmark.circle.fill").font(Theme.sm(.semibold)).foregroundStyle(Theme.green).lineLimit(1).padding(.leading, 4)
            }
        }
    }

    private func add() { cal.addEvent(from: text); text = ""; picking = false }

    private func previewChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .semibold)).foregroundStyle(Tint.shared.color)
            Text(text).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, 8).frame(height: 20)
        .foregroundStyle(Theme.ink)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .fixedSize()
    }

    static func dayText(_ d: CalendarStore.Draft) -> String {
        let c = Calendar.current
        if c.isDateInToday(d.start) { return "Today" }
        if c.isDateInTomorrow(d.start) { return "Tomorrow" }
        return d.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
    static func timeText(_ d: CalendarStore.Draft) -> String {
        let t = "\(d.start.formatted(date: .omitted, time: .shortened)) – \(d.end.formatted(date: .omitted, time: .shortened))"
        return d.hasTime ? t : "in 1 hour"
    }

    private func cardLabel(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 9.5, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.ink3).lineLimit(1)
    }

    static func when(_ d: CalendarStore.Draft) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(d.start) ? "Today" : cal.isDateInTomorrow(d.start) ? "Tomorrow"
            : d.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let t = "\(d.start.formatted(date: .omitted, time: .shortened))–\(d.end.formatted(date: .omitted, time: .shortened))"
        return d.hasTime ? "\(day) \(t)" : "in 1 hour (\(t))"
    }
}

extension CalendarTab {
    func connectOption(icon: String, color: Color, title: String, sub: String, button: String,
                       action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack { Circle().fill(color.opacity(0.2)); Image(systemName: icon).foregroundStyle(color) }
                .frame(width: 34, height: 34)
            Text(title).font(.system(size: 14, weight: .bold))
            Text(sub).font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(button, action: action).buttonStyle(PillButtonStyle(fill: color))
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

struct EventRow: View {
    let event: EKEvent
    @ObservedObject var cal = CalendarStore.shared
    @State private var hover = false
    @State private var confirming = false

    var body: some View {
        let done = cal.isDone(event)
        HStack(spacing: 9) {
            // Time column, like Calendar's agenda: start in bold, end underneath.
            VStack(alignment: .trailing, spacing: 0) {
                Text(event.isAllDay ? "All day" : event.startDate.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                if !event.isAllDay {
                    Text(event.endDate.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Theme.ink3)
                }
            }
            .frame(width: 58, alignment: .trailing)
            Capsule().fill(Color(cgColor: event.calendar.cgColor)).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title ?? "").font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    .strikethrough(done, color: Theme.secondary)
                Text(subline).font(.system(size: 10.5)).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            .opacity(done ? 0.5 : 1)
            Spacer(minLength: 4)
            if confirming {
                if event.hasRecurrenceRules {
                    Button("This event") { withAnimation(Motion.content) { cal.delete(event, futureToo: false) } }
                        .buttonStyle(PillButtonStyle(fill: Theme.red, fg: .white, height: 22))
                    Button("All future") { withAnimation(Motion.content) { cal.delete(event, futureToo: true) } }
                        .buttonStyle(PillButtonStyle(fill: Theme.red.opacity(0.7), fg: .white, height: 22))
                } else {
                    Button("Delete?") { withAnimation(Motion.content) { cal.delete(event, futureToo: false) } }
                        .buttonStyle(PillButtonStyle(fill: Theme.red, fg: .white, height: 22))
                }
                Button("Cancel") { confirming = false }.buttonStyle(SecondaryButtonStyle())
            } else {
                if let link = CalendarStore.joinURL(event), !done {
                    Button("Join") { NSWorkspace.shared.open(link) }
                        .buttonStyle(PillButtonStyle(fill: Theme.green, fg: .black, height: 22))
                }
                if hover {
                    Button { withAnimation(Motion.content) { done ? cal.undoDone(event) : cal.markDone(event) } } label: {
                        Image(systemName: done ? "arrow.uturn.backward" : "checkmark").font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(IconCircleStyle(size: 22))
                    .help(done ? "Show again" : "Done (hide from the island; stays in your calendar)")
                    Button { confirming = true } label: { Image(systemName: "trash").font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(IconCircleStyle(size: 22))
                        .help("Delete from your calendar")
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { hover = $0; if !$0 { confirming = false } }
    }

    /// "in 25 min · Work" / "now · Google" / "Home"
    private var subline: String {
        var parts: [String] = []
        let now = Date()
        if event.startDate <= now && event.endDate > now { parts.append("now") }
        else if event.startDate > now, event.startDate.timeIntervalSince(now) < 12 * 3600 { parts.append(Relative.until(event.startDate)) }
        parts.append(event.calendar.title)
        if let loc = event.location, !loc.isEmpty { parts.append(loc) }
        return parts.joined(separator: " · ")
    }

    private var when: String {
        let cal = Calendar.current
        let day = cal.isDateInToday(event.startDate) ? "Today" : cal.isDateInTomorrow(event.startDate) ? "Tomorrow"
            : event.startDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        if event.isAllDay { return "\(day) · all day" }
        return "\(day) · \(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))"
    }
}

// MARK: - Clipboard & note

/// Shared so the panel's keys (Space, Esc, 1–9) can drive the Clipboard page.
final class ClipboardUI: ObservableObject {
    static let shared = ClipboardUI()
    @Published var previewID: UUID?
    @Published var copiedID: UUID?
    var isOpen = false
}

enum ClipKind: String, CaseIterable { case all = "All", text = "Text", link = "Links", image = "Images", code = "Code", color = "Colours" }

extension ClipboardHistory.Item {
    var kind: ClipKind {
        if image != nil { return .image }
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if t.range(of: #"^#?([0-9a-fA-F]{6}|[0-9a-fA-F]{3})$"#, options: .regularExpression) != nil { return .color }
        if let u = URL(string: t), let sc = u.scheme, ["http", "https"].contains(sc), !t.contains(" ") { return .link }
        let codeHints = ["{", "};", "=>", "func ", "def ", "import ", "const ", "git ", "npm ", "$ ", "</", "()"]
        if codeHints.contains(where: t.contains) || t.hasPrefix("cd ") || t.hasPrefix("curl ") { return .code }
        return .text
    }
    var hexColor: Color? {
        guard kind == .color else { return nil }
        var h = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard let v = Int(h, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
}

struct ClipboardTab: View {
    @ObservedObject var clip = ClipboardHistory.shared
    @ObservedObject var ui = ClipboardUI.shared
    @AppStorage("quickNote") private var note = ""
    @State private var query = ""
    @State private var filter: ClipKind = .all
    @State private var pinned: Set<UUID> = []

    private var items: [ClipboardHistory.Item] {
        let filtered = clip.items.filter { i in
            (filter == .all || i.kind == filter) &&
            (query.isEmpty || (i.text ?? "image").localizedCaseInsensitiveContains(query))
        }
        return filtered.sorted { (pinned.contains($0.id) ? 0 : 1) < (pinned.contains($1.id) ? 0 : 1) }
    }
    private var previewItem: ClipboardHistory.Item? { ui.previewID.flatMap { id in clip.items.first { $0.id == id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.ink3)
                    TextField("Filter \(clip.items.count) copies…", text: $query).textFieldStyle(.plain).font(Theme.md(.regular))
                }
                .padding(.horizontal, 11).frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(0.075)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5))
                ForEach(ClipKind.allCases.filter { $0 != .color }, id: \.self) { k in
                    SelectPill(title: k.rawValue, selected: filter == k) { Haptics.tick(); filter = k }
                }
                if !clip.items.isEmpty {
                    Button("Clear") {
                        for item in clip.items where !pinned.contains(item.id) { clip.remove(item) }
                        ui.previewID = nil
                    }.buttonStyle(SecondaryButtonStyle())
                }
            }
            if items.isEmpty {
                Text(clip.items.isEmpty ? "Things you copy appear here (kept in memory only)" : "No matches")
                    .font(Theme.md()).foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, minHeight: 96)
                    .background(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4])))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in card(item, index: i) }
                    }
                }
                .frame(height: 96)
            }
            if let p = previewItem { preview(p).transition(.opacity.combined(with: .move(edge: .bottom))) }
            else { noteView.transition(.opacity) }
        }
        .onAppear { ui.isOpen = true }
        .onDisappear { ui.isOpen = false; ui.previewID = nil }
    }

    // MARK: Cards

    private func card(_ item: ClipboardHistory.Item, index: Int) -> some View {
        let copied = ui.copiedID == item.id, selected = ui.previewID == item.id, isPinned = pinned.contains(item.id)
        return Button { copy(item) } label: {
            VStack(alignment: .leading, spacing: 5) {
                cardBody(item).padding(.trailing, item.kind == .image ? 0 : 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                HStack(spacing: 4) {
                    if isPinned {
                        Image(systemName: "star.fill").font(.system(size: 8.5)).foregroundStyle(Theme.orange)
                    }
                    Text(item.kind == .all ? "" : String(item.kind.rawValue.dropLast(item.kind == .code || item.kind == .text ? 0 : 1)))
                        .font(.system(size: 9, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                        .foregroundStyle(Theme.ink2)
                    Spacer()
                    Text(copied ? "Copied ✓" : (index < 9 ? "\(index + 1)" : Relative.ago(item.date)))
                        .font(.system(size: 9.5, weight: copied ? .bold : .regular))
                        .foregroundStyle(copied ? Theme.green : Theme.ink3)
                }
                .padding(.horizontal, item.kind == .image ? 8 : 0).padding(.bottom, item.kind == .image ? 6 : 0)
            }
            .padding(item.kind == .image ? 0 : 9)
            .frame(width: 142, height: 96)
            .background(GlassTile(tint: copied || selected ? Tint.shared.color : (isPinned ? Theme.orange : nil), radius: 13))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button { Haptics.tick(); withAnimation(Motion.content) { ui.previewID = selected ? nil : item.id } } label: {
                    Image(systemName: selected ? "xmark" : "arrow.up.left.and.arrow.down.right").font(.system(size: 8, weight: .bold))
                        .frame(width: 18, height: 18).background(Circle().fill(Color.black.opacity(0.45)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain).padding(6).help("Preview (Space)")
            }
        }
        .buttonStyle(TileStyle())
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin") {
                if isPinned { pinned.remove(item.id) } else { pinned.insert(item.id) }
            }
            Button("Preview") { ui.previewID = item.id }
            Button("Remove") { pinned.remove(item.id); clip.remove(item) }
        }
    }

    @ViewBuilder private func cardBody(_ item: ClipboardHistory.Item) -> some View {
        switch item.kind {
        case .image:
            if let img = item.image { Image(nsImage: img).resizable().scaledToFill().frame(width: 136, height: 70).clipped() }
        case .color:
            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 6).fill(item.hexColor ?? .gray).frame(height: 34)
                Text((item.text ?? "").uppercased()).font(.system(size: 10.5, design: .monospaced))
            }
        case .link:
            let u = URL(string: item.text ?? "")
            VStack(alignment: .leading, spacing: 2) {
                Text(u?.host?.replacingOccurrences(of: "www.", with: "") ?? "").font(Theme.md(.semibold)).lineLimit(1)
                Text(u?.path.isEmpty == false ? String(u!.absoluteString.dropFirst((u!.scheme?.count ?? 0) + 3 + (u!.host?.count ?? 0))) : "")
                    .font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(2)
            }
        case .code:
            Text(item.text ?? "").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Theme.ink).lineLimit(4)
        default:
            Text(item.text ?? "").font(Theme.md(.regular)).foregroundStyle(Theme.ink).lineLimit(4)
        }
    }

    // MARK: Preview / note

    private func preview(_ item: ClipboardHistory.Item) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let img = item.image {
                Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 200, maxHeight: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(info(item)).font(.system(size: 9.5, weight: .semibold)).kerning(0.5).foregroundStyle(Theme.ink3)
                    Spacer()
                    Text("copied " + Relative.ago(item.date)).font(Theme.sm()).foregroundStyle(Theme.ink3)
                }
                if item.image == nil {
                    ScrollView(showsIndicators: false) {
                        Text(item.text ?? "")
                            .font(item.kind == .code ? .system(size: 12, design: .monospaced) : Theme.md(.regular))
                            .foregroundStyle(Theme.ink).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else { Spacer(minLength: 0) }
                HStack(spacing: 6) {
                    Button("Copy") { copy(item) }.buttonStyle(PillButtonStyle(fill: Tint.shared.color, height: 26))
                    if item.image != nil {
                        Button("Save to Desktop") { save(item, toVault: false) }.buttonStyle(SecondaryButtonStyle())
                        Button("Add to Vault") { save(item, toVault: true) }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button("Plain text") { copy(item) }.buttonStyle(SecondaryButtonStyle())
                        if item.kind == .link, let u = URL(string: item.text ?? "") {
                            Button("Open") { NSWorkspace.shared.open(u) }.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                    Button("Remove") { withAnimation(Motion.content) { ui.previewID = nil; clip.remove(item) } }
                        .buttonStyle(SecondaryButtonStyle())
                    Spacer()
                    Text("Space / Esc to close").font(Theme.sm()).foregroundStyle(Theme.ink3)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassTile(tint: nil, radius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tint.shared.color.opacity(0.5)))
    }

    private var noteView: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "square.and.pencil").font(.system(size: 11)).foregroundStyle(Color(red: 0.95, green: 0.88, blue: 0.6)).padding(.top, 2)
            TextEditor(text: $note)
                .font(Theme.md(.regular))
                .foregroundStyle(Color(red: 0.95, green: 0.91, blue: 0.75))
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if note.isEmpty {
                        Text("Quick note… (autosaves)").font(Theme.md(.regular)).foregroundStyle(Color(red: 0.66, green: 0.61, blue: 0.43))
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(red: 1, green: 0.95, blue: 0.69).opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(red: 1, green: 0.88, blue: 0.4).opacity(0.2)))
    }

    // MARK: Actions

    private func copy(_ item: ClipboardHistory.Item) {
        clip.copy(item)
        withAnimation(Motion.content) { ui.copiedID = item.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if ui.copiedID == item.id { withAnimation { ui.copiedID = nil } } }
    }

    private func info(_ item: ClipboardHistory.Item) -> String {
        if let img = item.image {
            let rep = img.representations.first
            let w = rep?.pixelsWide ?? Int(img.size.width), h = rep?.pixelsHigh ?? Int(img.size.height)
            return "IMAGE · \(w) × \(h)"
        }
        let t = item.text ?? ""
        return "\(item.kind.rawValue.uppercased()) · \(t.count) CHARACTERS"
    }

    private func save(_ item: ClipboardHistory.Item, toVault: Bool) {
        guard let img = item.image, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let name = "Clipboard \(item.date.formatted(.dateTime.year().month().day().hour().minute().second())).png"
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        if toVault {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? png.write(to: tmp)
            VaultStore.shared.addLive([tmp])
        } else {
            let desk = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
            try? png.write(to: desk)
            NSWorkspace.shared.activateFileViewerSelecting([desk])
        }
        Feedback.play(.done)
    }

    /// Keys from the panel: 1–9 copy the visible items.
    static func copyIndex(_ i: Int) {
        let clip = ClipboardHistory.shared
        guard clip.items.indices.contains(i) else { return }
        clip.copy(clip.items[i])
        withAnimation(Motion.content) { ClipboardUI.shared.copiedID = clip.items[i].id }
    }
}
