import SwiftUI
import EventKit

/// C1: a meeting about to start. A ring counts down the last minutes in the calendar's colour,
/// with the title, time, who's coming and a glowing Join beside it.
struct MeetingCard: View {
    let activity: LiveActivity
    let event: EKEvent

    private var tint: Color { Color(cgColor: event.calendar.cgColor) }
    private var isGoogle: Bool {
        let t = event.calendar.source?.title.lowercased() ?? ""
        return t.contains("google") || t.hasSuffix("gmail.com")
    }
    private var link: URL? { CalendarStore.joinURL(event) }
    private var service: String? {
        guard let h = link?.host?.lowercased() else { return nil }
        if h.contains("zoom") { return "Zoom" }
        if h.contains("meet.google") { return "Google Meet" }
        if h.contains("teams") { return "Teams" }
        if h.contains("webex") { return "Webex" }
        if h.contains("facetime") { return "FaceTime" }
        return nil
    }
    private var people: [String] {
        (event.attendees ?? []).filter { !$0.isCurrentUser }.compactMap { p in
            p.name ?? p.url.absoluteString.replacingOccurrences(of: "mailto:", with: "").components(separatedBy: "@").first
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let left = event.startDate.timeIntervalSince(tl.date)
            HStack(alignment: .center, spacing: 20) {
                ring(left)
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title ?? "Meeting").font(.system(size: 21, weight: .bold)).lineLimit(1)
                    Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))" + (service.map { " · \($0)" } ?? (event.location.map { " · \($0)" } ?? "")))
                        .font(.system(size: 12)).foregroundStyle(Theme.ink2).lineLimit(1).padding(.top, 3)
                    if !people.isEmpty { attendees.padding(.top, 10) }
                    else { calendarLine.padding(.top, 10) }
                    Spacer(minLength: 12)
                    buttons
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .background(alignment: .topLeading) { AmbientGlow(color: tint, breathing: true).opacity(1.3) }
    }

    private func ring(_ left: TimeInterval) -> some View {
        let window: TimeInterval = Double(max(CalendarStore.shared.leadMinutes, 5)) * 60
        let p = left > 0 ? 1 - min(1, left / window) : 1
        let started = left <= 0
        let label: String = {
            if started { let m = Int(-left / 60); return m == 0 ? "Now" : "\(m)m" }
            let s = Int(left.rounded(.up))
            return s >= 3600 ? "\(s / 3600)h" : String(format: "%d:%02d", s / 60, s % 60)
        }()
        return ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 7)
            Circle().trim(from: 0, to: p)
                .stroke(LinearGradient(colors: [tint.opacity(0.7), tint], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.6), radius: 6)
                .animation(.linear(duration: 1), value: p)
            VStack(spacing: 1) {
                Text(label).font(.system(size: 24, weight: .bold)).monospacedDigit()
                    .contentTransition(.numericText()).animation(.spring(response: 0.35), value: label)
                Text(started ? (label == "Now" ? "starting" : "ago") : "to start").font(.system(size: 10)).foregroundStyle(Theme.ink2)
            }
        }
        .frame(width: 108, height: 108)
    }

    /// Which calendar, and the notes' first line if there is one.
    private var calendarLine: some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(event.calendar.title).foregroundStyle(Theme.ink2)
            if let n = event.notes?.split(separator: "\n").first, !n.isEmpty {
                Text("· " + n).foregroundStyle(Theme.ink3)
            }
        }
        .font(.system(size: 11)).lineLimit(1)
    }

    private var attendees: some View {
        HStack(spacing: 0) {
            ForEach(Array(people.prefix(3).enumerated()), id: \.offset) { i, n in
                Text(String(n.prefix(1)).uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill([Color(red: 0.89, green: 0.36, blue: 0.56), Color(red: 0.17, green: 0.7, blue: 0.64), Color(red: 1, green: 0.54, blue: 0.24)][i % 3]))
                    .overlay(Circle().strokeBorder(.black, lineWidth: 2))
                    .padding(.leading, i == 0 ? 0 : -7)
            }
            Text(people.prefix(2).joined(separator: ", ") + (people.count > 2 ? " +\(people.count - 2)" : ""))
                .font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1).padding(.leading, 6)
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if let link {
                Button { NSWorkspace.shared.open(link) } label: { Label("Join", systemImage: "video.fill") }
                    .buttonStyle(GlowPill(color: Theme.green))
            } else {
                Button { CalendarStore.open(event) } label: { Text(isGoogle ? "Open in Google Calendar" : "Open in Calendar") }
                    .buttonStyle(GlowPill(color: tint))
            }
            Button { CalendarStore.shared.snooze(activity.id) } label: { Text("Snooze 5m") }
                .buttonStyle(A1Pill(fill: Color.white.opacity(0.08), ink: Theme.ink.opacity(0.85)))
            Button { ActivityCenter.shared.remove(activity.id) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(A1Pill(fill: Color.white.opacity(0.08), ink: Theme.ink.opacity(0.85)))
                .help("Dismiss")
        }
    }
}
