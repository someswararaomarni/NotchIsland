import AppKit
import SwiftUI

/// A little character beside the closed island that reacts to what's happening on the Mac.
final class Companion: ObservableObject {
    static let shared = Companion()
    enum Mood: Equatable { case wave, idle, sleep, music, cheer, worried, hop, yawn, curious }
    enum Species: String, CaseIterable, Identifiable {
        case cat, puppy, bird, robot, panda
        var id: String { rawValue }
        var name: String { ["Cat", "Puppy", "Little bird", "Tiny robot", "Sleepy panda"][Self.allCases.firstIndex(of: self)!] }
        var emoji: String { ["🐱", "🐶", "🐦", "🤖", "🐼"][Self.allCases.firstIndex(of: self)!] }
    }
    /// A new friend every day, or always the one you picked.
    @Published var daily: Bool { didSet { UserDefaults.standard.set(daily, forKey: "companionDaily") } }
    @Published var picked: Species { didSet { UserDefaults.standard.set(picked.rawValue, forKey: "companionSpecies") } }
    @Published private(set) var dayKey = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
    var species: Species { daily ? Species.allCases[dayKey % Species.allCases.count] : picked }

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "companion") } }
    @Published private(set) var mood: Mood = .wave
    private var override: (Mood, Date)?
    private var timer: Timer?
    private var lastYawn = Date.distantPast
    /// Birthday as "MM-dd" (Settings); the cat wears a party hat that day.
    @Published var birthday: String? { didSet { UserDefaults.standard.set(birthday, forKey: "companionBirthday") } }
    var isBirthday: Bool { birthday == Self.today() }
    static func today() -> String { let f = DateFormatter(); f.dateFormat = "MM-dd"; return f.string(from: Date()) }
    /// −1…1: where the pointer is, left/right of the notch (the cat's eyes follow it).
    @Published private(set) var look: CGFloat = 0
    var notchScreenMidX: CGFloat = 0

    private init() {
        birthday = UserDefaults.standard.string(forKey: "companionBirthday")
        daily = UserDefaults.standard.object(forKey: "companionDaily") as? Bool ?? true
        picked = Species(rawValue: UserDefaults.standard.string(forKey: "companionSpecies") ?? "") ?? .cat
        enabled = UserDefaults.standard.bool(forKey: "companion")
        override = (.wave, Date().addingTimeInterval(4))     // says hi at launch
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
        // Eyes follow the pointer; it gets curious when the pointer comes close to the notch.
        Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.track() }
        if isBirthday { override = (.cheer, Date().addingTimeInterval(5)) }
    }

    private func track() {
        guard enabled, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) else { return }
        let m = NSEvent.mouseLocation
        let dx = (m.x - screen.frame.midX) / (screen.frame.width / 2)
        let v = max(-1, min(1, dx * 1.6))
        if abs(v - look) > 0.04 { look = v }
        let nearTop = screen.frame.maxY - m.y < 90 && abs(m.x - screen.frame.midX) < 320
        if nearTop, mood == .idle || mood == .music { react(.curious, for: 1.2) }
    }

    /// Short reactions (they win over the steady mood for a few seconds).
    func react(_ m: Mood, for seconds: Double = 3) {
        guard enabled else { return }
        override = (m, Date().addingTimeInterval(seconds))
        update()
    }

    static var isNight: Bool { let h = Calendar.current.component(.hour, from: Date()); return h >= 23 || h < 6 }

    private func update() {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        if day != dayKey { dayKey = day; if daily { override = (.wave, Date().addingTimeInterval(4)) } }   // a new friend says hi
        let next: Mood
        if let (m, until) = override, until > Date() { next = m }
        else {
            override = nil
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            let b = SystemMonitor.shared.battery.present ? SystemMonitor.shared.battery : BatteryInfo.read()
            if b.present, !b.onAC, b.percent <= 20 { next = .worried }
            else if idle > (species == .panda ? 90 : 300) { next = .sleep }
            else if Self.isNight, Date().timeIntervalSince(lastYawn) > 150, Int.random(in: 0..<20) == 0 {
                lastYawn = Date(); override = (.yawn, Date().addingTimeInterval(2.2)); next = .yawn
            }
            else if MusicController.shared.playing { next = .music }
            else { next = .idle }
        }
        if next != mood { withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { mood = next } }
    }
}

struct CompanionView: View {
    @ObservedObject var c = Companion.shared
    @ObservedObject private var tint = Tint.shared
    var size: CGFloat = 22
    @State private var t: Double = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let time = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                switch c.species {
                case .cat: body(time)
                case .puppy: puppy(time)
                case .bird: bird(time)
                case .robot: robot(time)
                case .panda: panda(time)
                }
                extras(time)
            }
            .frame(width: size + 8, height: size + 4)
        }
        .contentShape(Rectangle())
        .onTapGesture { Haptics.tick(); c.react(.hop, for: 0.7) }
        .help("Your companion")
    }

    private func bob(_ time: Double) -> CGFloat {
        switch c.mood {
        case .music: return CGFloat(sin(time * 7)) * 2           // nods to the music
        case .hop, .cheer: return -abs(CGFloat(sin(time * 9))) * 5
        case .sleep: return 1
        case .worried: return CGFloat(sin(time * 30)) * 0.6      // a little shiver
        default: return CGFloat(sin(time * 2)) * 0.8              // breathing
        }
    }

    /// The cat: round head with ears that twitch, eyes that blink, whiskers and a tail that swishes.
    private func body(_ time: Double) -> some View {
        let blink = c.mood == .sleep ? 0.15 : (fmod(time, 4) < 0.12 ? 0.1 : 1)
        let fur = c.mood == .worried ? Theme.orange : tint.color
        let dark = Color(red: 0.08, green: 0.06, blue: 0.14)
        let twitch = fmod(time, 5) < 0.25 ? 12.0 : 0
        let tail = c.mood == .music ? sin(time * 7) * 28 : (c.mood == .sleep ? 8 : sin(time * 1.6) * 14)
        return ZStack {
            Capsule().fill(fur.opacity(0.85)).frame(width: size * 0.14, height: size * 0.6)
                .rotationEffect(.degrees(40 + tail), anchor: .bottom)
                .offset(x: size * 0.48, y: size * 0.02)
            ForEach([-1.0, 1.0], id: \.self) { side in
                Triangle().fill(fur).frame(width: size * 0.32, height: size * 0.34)
                    .overlay(Triangle().fill(Color.pink.opacity(0.55)).frame(width: size * 0.16, height: size * 0.17).offset(y: size * 0.05))
                    .rotationEffect(.degrees(side * (18 + (side > 0 ? twitch : 0))))
                    .offset(x: side * size * 0.26, y: -size * 0.34)
            }
            Ellipse()
                .fill(LinearGradient(colors: [fur, fur.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                .overlay(Ellipse().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.7))
                .frame(width: size * 0.92, height: size * 0.78)
            HStack(spacing: size * 0.24) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(dark).frame(width: size * 0.12, height: size * 0.2 * blink)
                }
            }
            .offset(x: c.mood == .music ? CGFloat(sin(time * 3.5)) * 1.2 : c.look * size * 0.07, y: -size * 0.05)
            .scaleEffect(c.mood == .curious ? 1.25 : 1)
            Triangle().fill(Color.pink).frame(width: size * 0.09, height: size * 0.06).rotationEffect(.degrees(180)).offset(y: size * 0.08)
            ForEach([-1.0, 1.0], id: \.self) { side in
                VStack(spacing: size * 0.05) {
                    Capsule().fill(Color.white.opacity(0.55)).frame(width: size * 0.26, height: 0.7)
                    Capsule().fill(Color.white.opacity(0.55)).frame(width: size * 0.26, height: 0.7)
                }
                .rotationEffect(.degrees(side * -8))
                .offset(x: side * size * 0.5, y: size * 0.12)
            }
            mouth.offset(y: size * 0.18)
            if c.isBirthday {
                ZStack(alignment: .top) {
                    Triangle().fill(LinearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom))
                        .frame(width: size * 0.36, height: size * 0.42)
                    Circle().fill(Color.yellow).frame(width: size * 0.12, height: size * 0.12).offset(y: -size * 0.05)
                }
                .rotationEffect(.degrees(-14))
                .offset(x: -size * 0.08, y: -size * 0.66)
            }
            if c.mood == .wave {
                Capsule().fill(fur).frame(width: size * 0.16, height: size * 0.32)
                    .rotationEffect(.degrees(sin(time * 12) * 25), anchor: .bottom)
                    .offset(x: -size * 0.58, y: -size * 0.06)
            }
        }
        .offset(x: c.mood == .curious ? c.look * size * 0.12 : 0, y: bob(time))
        .rotationEffect(.degrees(c.mood == .music ? sin(time * 7) * 5 : (c.mood == .curious ? Double(c.look) * 10 : 0)))
    }

    private func eyes(_ time: Double, color: Color, w: CGFloat = 0.11, h: CGFloat = 0.18, gap: CGFloat = 0.22) -> some View {
        let blink = c.mood == .sleep ? 0.15 : (fmod(time, 4) < 0.12 ? 0.1 : 1)
        return HStack(spacing: size * gap) {
            ForEach(0..<2, id: \.self) { _ in Capsule().fill(color).frame(width: size * w, height: size * h * blink) }
        }
        .offset(x: c.look * size * 0.07)
        .scaleEffect(c.mood == .curious ? 1.2 : 1)
    }

    /// Puppy: floppy ears, a wagging tail (faster when happy), a tongue out when cheering.
    private func puppy(_ time: Double) -> some View {
        let fur = c.mood == .worried ? Theme.orange : Color(red: 0.85, green: 0.63, blue: 0.4)
        let ear = Color(red: 0.6, green: 0.41, blue: 0.23)
        let dark = Color(red: 0.1, green: 0.07, blue: 0.05)
        let happy = c.mood == .cheer || c.mood == .hop || c.mood == .wave || c.mood == .curious
        let wag = sin(time * (happy ? 22 : (c.mood == .sleep ? 1 : 8))) * (c.mood == .sleep ? 4 : 26)
        return ZStack {
            Capsule().fill(fur).frame(width: size * 0.14, height: size * 0.42)
                .rotationEffect(.degrees(50 + wag), anchor: .bottom).offset(x: size * 0.46, y: size * 0.02)
            Ellipse().fill(LinearGradient(colors: [fur, fur.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.9, height: size * 0.8)
            ForEach([-1.0, 1.0], id: \.self) { side in
                Ellipse().fill(ear).frame(width: size * 0.26, height: size * 0.5)
                    .rotationEffect(.degrees(side * (22 + (c.mood == .curious ? -14 : 0) + sin(time * 3) * 3)), anchor: .top)
                    .offset(x: side * size * 0.42, y: -size * 0.12)
            }
            eyes(time, color: dark).offset(y: -size * 0.08)
            Ellipse().fill(Color.white.opacity(0.85)).frame(width: size * 0.42, height: size * 0.28).offset(y: size * 0.16)
            Ellipse().fill(dark).frame(width: size * 0.14, height: size * 0.09).offset(y: size * 0.08)
            if happy {
                Capsule().fill(Color.pink).frame(width: size * 0.1, height: size * 0.16).offset(y: size * 0.27)
            } else { mouth.offset(y: size * 0.2).scaleEffect(0.8) }
        }
        .offset(y: bob(time))
    }

    /// Bird: perched, wings flutter on cheer and a quick flap now and then.
    private func bird(_ time: Double) -> some View {
        let body = c.mood == .worried ? Theme.orange : Color(red: 0.35, green: 0.66, blue: 1)
        let wing = Color(red: 0.23, green: 0.51, blue: 0.84)
        let beak = Color(red: 1, green: 0.69, blue: 0.18)
        let flutter = c.mood == .cheer || c.mood == .hop || c.mood == .wave || fmod(time, 6) < 0.5
        let flap = flutter ? abs(sin(time * 24)) : 1
        return ZStack {
            Triangle().fill(wing).frame(width: size * 0.22, height: size * 0.3).rotationEffect(.degrees(-110)).offset(x: -size * 0.48, y: size * 0.1)
            Ellipse().fill(LinearGradient(colors: [body, body.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.82, height: size * 0.74)
            Ellipse().fill(wing).frame(width: size * 0.42, height: size * 0.3 * flap)
                .rotationEffect(.degrees(-18)).offset(x: -size * 0.1, y: size * 0.08)
            Ellipse().fill(Color.white.opacity(0.7)).frame(width: size * 0.32, height: size * 0.26).offset(x: size * 0.14, y: size * 0.14)
            eyes(time, color: Color(red: 0.05, green: 0.05, blue: 0.08), w: 0.1, h: 0.12, gap: 0.2).offset(x: size * 0.1, y: -size * 0.1)
            Triangle().fill(beak).frame(width: size * 0.14, height: size * 0.16).rotationEffect(.degrees(90)).offset(x: size * 0.44, y: -size * 0.02)
            ForEach([-1.0, 1.0], id: \.self) { side in
                Capsule().fill(beak).frame(width: 1.4, height: size * 0.16).offset(x: side * size * 0.1, y: size * 0.42)
            }
        }
        .offset(y: bob(time))
        .rotationEffect(.degrees(c.mood == .music ? sin(time * 7) * 8 : 0))
    }

    /// Robot: its antenna light shows agent status (orange working, green done, blinking when it needs you).
    private func robot(_ time: Double) -> some View {
        let acts = ActivityCenter.shared.activities.filter { $0.kind == .agent }
        let light: Color = acts.contains { $0.needsInput } ? (fmod(time, 0.6) < 0.3 ? Theme.orange : .clear)
            : acts.contains { !$0.finished } ? Theme.orange.opacity(0.6 + 0.4 * abs(sin(time * 3)))
            : acts.contains { $0.finished } ? Theme.green : Color.cyan.opacity(0.5)
        let metal = Color(red: 0.78, green: 0.8, blue: 0.85)
        let eye = c.mood == .worried ? Theme.orange : Color(red: 0.37, green: 0.94, blue: 1)
        return ZStack {
            Capsule().fill(Color.gray).frame(width: 1.4, height: size * 0.22).offset(y: -size * 0.46)
            Circle().fill(light).frame(width: size * 0.18, height: size * 0.18).shadow(color: light, radius: 3).offset(y: -size * 0.58)
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(LinearGradient(colors: [metal, metal.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.92, height: size * 0.7)
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous).fill(Color(red: 0.1, green: 0.11, blue: 0.14))
                .frame(width: size * 0.68, height: size * 0.4)
            eyes(time, color: eye, w: 0.13, h: 0.13, gap: 0.2)
            ForEach([-1.0, 1.0], id: \.self) { side in
                Capsule().fill(metal.opacity(0.8)).frame(width: size * 0.1, height: size * 0.26).offset(x: side * size * 0.52)
            }
        }
        .offset(y: bob(time))
    }

    /// Panda: naps a lot, black eye patches, round ears.
    private func panda(_ time: Double) -> some View {
        let white = c.mood == .worried ? Color(red: 1, green: 0.9, blue: 0.8) : Color(white: 0.96)
        let black = Color(white: 0.1)
        return ZStack {
            ForEach([-1.0, 1.0], id: \.self) { side in
                Circle().fill(black).frame(width: size * 0.3, height: size * 0.3).offset(x: side * size * 0.32, y: -size * 0.32)
            }
            Ellipse().fill(LinearGradient(colors: [white, white.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.94, height: size * 0.8)
            ForEach([-1.0, 1.0], id: \.self) { side in
                Ellipse().fill(black).frame(width: size * 0.24, height: size * 0.2).rotationEffect(.degrees(side * 20)).offset(x: side * size * 0.17, y: -size * 0.04)
            }
            eyes(time, color: .white, w: 0.06, h: 0.08, gap: 0.3).offset(y: -size * 0.04)
            Ellipse().fill(black).frame(width: size * 0.12, height: size * 0.08).offset(y: size * 0.1)
            mouth.offset(y: size * 0.2).scaleEffect(0.8)
            if c.mood == .wave {
                Capsule().fill(black).frame(width: size * 0.16, height: size * 0.3)
                    .rotationEffect(.degrees(sin(time * 12) * 25), anchor: .bottom).offset(x: -size * 0.56, y: -size * 0.04)
            }
        }
        .offset(y: bob(time))
    }

    @ViewBuilder private var mouth: some View {
        let dark = Color(red: 0.08, green: 0.06, blue: 0.14)
        switch c.mood {
        case .cheer, .hop, .wave:
            Circle().trim(from: 0.05, to: 0.45).stroke(dark, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(width: size * 0.3, height: size * 0.3).offset(y: -size * 0.12)
        case .worried:
            Circle().trim(from: 0.6, to: 0.9).stroke(dark, style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                .frame(width: size * 0.28, height: size * 0.28).offset(y: size * 0.06)
        case .sleep:
            Capsule().fill(dark).frame(width: size * 0.12, height: size * 0.06)
        case .yawn:
            Ellipse().fill(dark).overlay(Ellipse().fill(Color.pink.opacity(0.7)).frame(width: size * 0.12, height: size * 0.08).offset(y: size * 0.04))
                .frame(width: size * 0.22, height: size * 0.24)
        case .curious:
            Circle().fill(dark).frame(width: size * 0.1, height: size * 0.1)
        default:
            Capsule().fill(dark).frame(width: size * 0.18, height: size * 0.05)
        }
    }

    @ViewBuilder private func extras(_ time: Double) -> some View {
        switch c.mood {
        case .sleep:
            let p = fmod(time, 2.4) / 2.4
            Text("z").font(.system(size: 7 + p * 3, weight: .bold)).foregroundStyle(Theme.ink2)
                .opacity(1 - p).offset(x: size * 0.5 + p * 4, y: -size * 0.3 - p * 6)
        case .cheer:
            ForEach(0..<5, id: \.self) { i in
                let a = Double(i) / 5 * .pi * 2 + time * 2
                let r = size * 0.65 + CGFloat(fmod(time * 1.5 + Double(i) * 0.3, 1)) * 4
                Circle().fill([Theme.green, Theme.orange, .pink, .yellow, .cyan][i]).frame(width: 3, height: 3)
                    .offset(x: CGFloat(cos(a)) * r, y: CGFloat(sin(a)) * r * 0.6 - 2)
            }
        case .music:
            let p = fmod(time, 1.6) / 1.6
            Image(systemName: "music.note").font(.system(size: 7, weight: .bold)).foregroundStyle(tint.color)
                .opacity(1 - p).offset(x: -size * 0.55 - p * 3, y: -size * 0.25 - p * 6)
        case .worried:
            Image(systemName: "drop.fill").font(.system(size: 5)).foregroundStyle(.cyan.opacity(0.8))
                .offset(x: size * 0.42, y: -size * 0.28 + CGFloat(fmod(time, 1)) * 3)
        default: EmptyView()
        }
    }
}

/// Controls › Settings › Appearance.
struct CompanionRow: View {
    @ObservedObject var c = Companion.shared
    @State private var picking = false
    @State private var month = Calendar.current.component(.month, from: Date())
    @ObservedObject private var tint = Tint.shared

    private var parts: (Int, Int)? {
        guard let b = c.birthday, let m = Int(b.prefix(2)), let d = Int(b.suffix(2)) else { return nil }
        return (m, d)
    }
    private static let months = Calendar.current.monthSymbols
    private static let short = Calendar.current.shortMonthSymbols

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CompanionView(size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Companion").font(Theme.md(.semibold))
                    Text("A little friend by the notch: follows your pointer, naps when you're away, nods to music, cheers when things finish")
                        .font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(2)
                }
                Spacer()
                GlassSwitch(isOn: Binding(get: { c.enabled }, set: { c.enabled = $0; if $0 { c.react(.wave, for: 3) } }))
            }
            if c.enabled {
                HStack(spacing: 6) {
                    SelectPill(title: "New every day", icon: "calendar", selected: c.daily) { c.daily = true; c.react(.wave, for: 2) }
                    ForEach(Companion.Species.allCases) { sp in
                        SelectPill(title: sp.emoji, selected: !c.daily && c.picked == sp) { c.daily = false; c.picked = sp; c.react(.wave, for: 2) }
                            .help("Always \(sp.name)")
                    }
                    Spacer(minLength: 0)
                }
                if c.daily {
                    Text("Today: \(c.species.emoji) \(c.species.name). Tomorrow a different friend visits.").font(.system(size: 10)).foregroundStyle(Theme.ink3)
                }
                HStack(spacing: 8) {
                    Text("Birthday").font(Theme.sm()).foregroundStyle(Theme.ink2)
                    Button { Haptics.tick(); if let p = parts { month = p.0 }; withAnimation(Motion.content) { picking.toggle() } } label: {
                        HStack(spacing: 6) {
                            Text("🎂").font(.system(size: 11))
                            Text(parts.map { "\($0.1) \(Self.months[$0.0 - 1])" } ?? "Set a date").font(.system(size: 11.5, weight: .semibold))
                            Image(systemName: picking ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                        }
                        .padding(.horizontal, 10).frame(height: 24)
                        .foregroundStyle(Theme.ink)
                        .background(Capsule().fill(Color.white.opacity(picking ? 0.16 : 0.08)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(PressableStyle())
                    if parts != nil {
                        Button("Clear") { c.birthday = nil; picking = false }.buttonStyle(.plain).font(Theme.sm()).foregroundStyle(Theme.ink3)
                    }
                    Text("The cat wears a party hat that day (the others cheer)").font(.system(size: 10)).foregroundStyle(Theme.ink3)
                    Spacer()
                }
                if picking { picker.transition(.opacity.combined(with: .move(edge: .top))) }
            }
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(1...12, id: \.self) { m in
                            Button { Haptics.tick(); withAnimation(Motion.content) { month = m } } label: {
                                Text(Self.short[m - 1]).font(.system(size: 11, weight: m == month ? .bold : .medium))
                                    .padding(.horizontal, 10).frame(height: 24)
                                    .foregroundStyle(m == month ? .white : Theme.ink2)
                                    .background(Capsule().fill(m == month ? tint.color : Color.white.opacity(0.06)))
                            }
                            .buttonStyle(PressableStyle()).id(m)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(month, anchor: .center) }
            }
            let days = Calendar.current.range(of: .day, in: .month, for: Calendar.current.date(from: DateComponents(year: 2024, month: month))!)?.count ?? 31
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 4), count: 16), alignment: .leading, spacing: 4) {
                ForEach(1...days, id: \.self) { d in
                    let on = parts.map { $0.0 == month && $0.1 == d } ?? false
                    Button {
                        Haptics.tick()
                        c.birthday = String(format: "%02d-%02d", month, d)
                        withAnimation(Motion.content) { picking = false }
                        if c.isBirthday { c.react(.cheer, for: 3) }
                    } label: {
                        Text("\(d)").font(.system(size: 11, weight: on ? .bold : .medium)).monospacedDigit()
                            .frame(width: 26, height: 24)
                            .foregroundStyle(on ? .white : Theme.ink)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? tint.color : Color.white.opacity(0.05)))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .padding(10)
        .background(GlassTile(tint: nil, radius: 10))
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath(); return p
    }
}
