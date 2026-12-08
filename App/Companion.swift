import AppKit
import SwiftUI

/// A little character beside the closed island that reacts to what's happening on the Mac.
final class Companion: ObservableObject {
    static let shared = Companion()
    enum Mood: Equatable { case wave, idle, sleep, music, cheer, worried, hop }

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "companion") } }
    @Published private(set) var mood: Mood = .wave
    private var override: (Mood, Date)?
    private var timer: Timer?

    private init() {
        enabled = UserDefaults.standard.bool(forKey: "companion")
        override = (.wave, Date().addingTimeInterval(4))     // says hi at launch
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
    }

    /// Short reactions (they win over the steady mood for a few seconds).
    func react(_ m: Mood, for seconds: Double = 3) {
        guard enabled else { return }
        override = (m, Date().addingTimeInterval(seconds))
        update()
    }

    private func update() {
        let next: Mood
        if let (m, until) = override, until > Date() { next = m }
        else {
            override = nil
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            let b = SystemMonitor.shared.battery.present ? SystemMonitor.shared.battery : BatteryInfo.read()
            if b.present, !b.onAC, b.percent <= 20 { next = .worried }
            else if idle > 300 { next = .sleep }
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
                body(time)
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

    private func body(_ time: Double) -> some View {
        let blink = c.mood == .sleep ? 0.15 : (fmod(time, 4) < 0.12 ? 0.1 : 1)
        let color = c.mood == .worried ? Theme.orange : tint.color
        return ZStack {
            UnevenRoundedRectangle(topLeadingRadius: size * 0.55, bottomLeadingRadius: size * 0.4,
                                   bottomTrailingRadius: size * 0.4, topTrailingRadius: size * 0.55, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .overlay(UnevenRoundedRectangle(topLeadingRadius: size * 0.55, bottomLeadingRadius: size * 0.4,
                                                bottomTrailingRadius: size * 0.4, topTrailingRadius: size * 0.55, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
                .frame(width: size, height: size * 0.82)
            // eyes
            HStack(spacing: size * 0.22) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule().fill(Color(red: 0.08, green: 0.06, blue: 0.14))
                        .frame(width: size * 0.13, height: size * 0.2 * blink)
                }
            }
            .offset(x: c.mood == .music ? CGFloat(sin(time * 3.5)) * 1.2 : 0, y: -size * 0.06)
            // mouth
            mouth.offset(y: size * 0.16)
            // wave hand
            if c.mood == .wave {
                Capsule().fill(color).frame(width: size * 0.16, height: size * 0.34)
                    .rotationEffect(.degrees(sin(time * 12) * 25), anchor: .bottom)
                    .offset(x: size * 0.58, y: -size * 0.14)
            }
        }
        .offset(y: bob(time))
        .rotationEffect(.degrees(c.mood == .music ? sin(time * 7) * 5 : 0))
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
        default:
            Capsule().fill(dark).frame(width: size * 0.18, height: size * 0.05)
        }
    }

    @ViewBuilder private func extras(_ time: Double) -> some View {
        switch c.mood {
        case .sleep:
            let p = fmod(time, 2.4) / 2.4
            Text("z").font(.system(size: 7 + p * 3, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink2)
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
    var body: some View {
        HStack(spacing: 10) {
            CompanionView(size: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("Companion").font(Theme.md(.semibold))
                Text("A little friend by the notch: waves hello, naps when you're away, cheers when things finish")
                    .font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            Spacer()
            GlassSwitch(isOn: Binding(get: { c.enabled }, set: { c.enabled = $0; if $0 { c.react(.wave, for: 3) } }))
        }
    }
}
