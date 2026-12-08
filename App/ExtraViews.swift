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
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Tint.shared.color)
                TextField("Add an event, e.g. Lunch with Rita tomorrow 1pm", text: $text)
                    .textFieldStyle(.plain).font(Theme.md(.regular))
                    .onSubmit { cal.addEvent(from: text); text = "" }
                Text("⏎").font(.system(size: 10)).foregroundStyle(Theme.ink3)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.ink3.opacity(0.5)))
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(GlassTile(tint: nil, radius: 9))
            if let d = cal.parse(text) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.plus").font(.system(size: 10)).foregroundStyle(Tint.shared.color)
                    Text("\(d.title) · \(Self.when(d))").font(Theme.sm(.semibold)).foregroundStyle(Tint.shared.color).lineLimit(1)
                    Menu {
                        ForEach(cal.writableCalendars, id: \.calendarIdentifier) { c in
                            Button(c.title + " (\(c.source.title))") { cal.choose(c) }
                        }
                    } label: {
                        Text("in \(cal.chosenCalendar?.title ?? "Calendar") ▾").font(Theme.sm(.semibold))
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    Spacer(minLength: 0)
                }
                .padding(.leading, 4)
            } else if !cal.lastMessage.isEmpty {
                Text(cal.lastMessage).font(Theme.sm()).foregroundStyle(Theme.green).lineLimit(1).padding(.leading, 4)
            }
        }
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
        HStack(spacing: 8) {
            Capsule().fill(Color(cgColor: event.calendar.cgColor)).frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    .strikethrough(done, color: Theme.secondary)
                Text(when).font(.system(size: 10)).foregroundStyle(Theme.secondary)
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

    private var when: String {
        let cal = Calendar.current
        let day = cal.isDateInToday(event.startDate) ? "Today" : cal.isDateInTomorrow(event.startDate) ? "Tomorrow"
            : event.startDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        if event.isAllDay { return "\(day) · all day" }
        return "\(day) · \(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))"
    }
}

// MARK: - Clipboard & note

struct ClipboardTab: View {
    @ObservedObject var clip = ClipboardHistory.shared
    @AppStorage("quickNote") private var note = ""
    @State private var copiedID: UUID?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("CLIPBOARD · \(clip.items.count)").font(.system(size: 9, weight: .bold)).kerning(0.8)
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    if !clip.items.isEmpty {
                        Button("Clear") { clip.clear() }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        if clip.items.isEmpty {
                            Text("Things you copy appear here (kept in memory only)").font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                        }
                        ForEach(clip.items) { item in
                            Button { clip.copy(item); copiedID = item.id } label: {
                                HStack(spacing: 8) {
                                    if let img = item.image {
                                        Image(nsImage: img).resizable().scaledToFill().frame(width: 34, height: 24)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                        Text("Image").font(.system(size: 11))
                                    } else {
                                        Text(item.text ?? "").font(.system(size: 11)).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Text(copiedID == item.id ? "Copied" : item.date.formatted(date: .omitted, time: .shortened))
                                        .font(.system(size: 9))
                                        .foregroundStyle(copiedID == item.id ? Theme.green : Theme.secondary)
                                }
                                .padding(.horizontal, 8).frame(height: 28)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Remove") { clip.remove(item) } }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text("QUICK NOTE").font(.system(size: 9, weight: .bold)).kerning(0.8).foregroundStyle(Theme.secondary)
                TextEditor(text: $note)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
            }
            .frame(width: 200)
        }
    }
}
