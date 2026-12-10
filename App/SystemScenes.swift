import SwiftUI

/// System tab views: Solar system (Y5), Weather (Y9) and the original Details page.
enum SystemView: String, CaseIterable { case solar = "Solar", weather = "Weather", charging = "Charging" }

struct SystemSwitcher: View {
    @Binding var mode: String
    var plugged = false
    var body: some View {
        HStack(spacing: 2) {
            // "Charging" is offered only while the Mac is plugged in.
            ForEach(SystemView.allCases.filter { $0 != .charging || plugged }, id: \.self) { v in
                let on = mode == v.rawValue
                Button { Haptics.tick(); withAnimation(.easeInOut(duration: 0.2)) { mode = v.rawValue } } label: {
                    HStack(spacing: 3) {
                        if v == .charging { Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.green) }
                        Text(v.rawValue)
                    }
                    .font(.system(size: 10.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.white : Color.white.opacity(0.6))
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(Color.white.opacity(on ? 0.2 : 0)))
                        .contentShape(Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(.ultraThinMaterial).opacity(0.8))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
    }
}

/// Lets a scene fill the whole open island (behind the page padding and header) and melt into the black at the top.
extension View {
    func bleedIntoIsland() -> some View {
        Color.clear.background(alignment: .center) {
            GeometryReader { g in
                self.frame(width: g.size.width + 60, height: g.size.height + 104)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.6), location: 0.22), .init(color: .black, location: 0.42)],
                                         startPoint: .top, endPoint: .bottom))
                    .position(x: g.size.width / 2, y: g.size.height / 2 - 12)
                    .allowsHitTesting(false)   // it reaches under the page header: never block the back button
            }
        }
    }
}

private let label = Font.system(size: 8.5, weight: .semibold)
private func cap(_ s: String) -> some View {
    Text(s.uppercased()).font(label).tracking(1.1).foregroundStyle(Color.white.opacity(0.5))
}

// MARK: - Solar system

private final class Orbits {
    var angle: [String: Double] = [:]
    var last: Date?
    var hits: [(id: String, p: CGPoint, r: CGFloat)] = []
}

struct SolarScene: View {
    @ObservedObject var m = SystemMonitor.shared
    @State private var orbits = Orbits()
    @State private var hoverID: String?
    @State private var mouse: CGPoint?
    private let stars: [(CGFloat, CGFloat, CGFloat, Double)] = (0..<80).map { _ in
        (.random(in: 0...1), .random(in: 0...1), .random(in: 0.3...1.2), .random(in: 0...6))
    }
    private static let palette: [Color] = [Color(red: 0.31, green: 0.55, blue: 1), Color(red: 0.35, green: 0.78, blue: 0.98),
                                          Color(red: 0.19, green: 0.82, blue: 0.35), Color(red: 1, green: 0.22, blue: 0.37),
                                          Color(red: 0.75, green: 0.35, blue: 0.95), Color(white: 0.8)]

    /// Planets are the top CPU users, or the top memory users (apps and background processes) when Memory is picked.
    @AppStorage("solarByMemory") private var byMemory = false
    private var apps: [SystemMonitor.AppUse] { Array((byMemory ? m.topMemory : m.topApps).prefix(5)) }
    private var selected: (SystemMonitor.AppUse, Color)? {
        let a = apps
        if let h = hoverID, let i = a.firstIndex(where: { $0.id == h }) { return (a[i], Self.palette[i]) }
        return a.first.map { ($0, Self.palette[0]) }
    }

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 40)) { ctx in
                Canvas { g, size in draw(&g, size, ctx.date) }
            }
            .bleedIntoIsland()
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let q):
                    let p = CGPoint(x: q.x + 30, y: q.y + 64)   // page → canvas coordinates
                    mouse = p
                    hoverID = orbits.hits.first(where: { hypot($0.p.x - p.x, $0.p.y - p.y) < max(12, $0.r + 5) })?.id ?? hoverID.flatMap { id in
                        orbits.hits.contains(where: { $0.id == id && hypot($0.p.x - p.x, $0.p.y - p.y) < 40 }) ? id : nil }
                case .ended: mouse = nil; hoverID = nil
                }
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        pick("Processor", on: !byMemory)
                        (Text("\(Int(m.cpu * 100))").font(.system(size: 32, weight: .semibold))
                         + Text("%").font(.system(size: 15, weight: .medium)).foregroundColor(.white.opacity(0.55)))
                            .monospacedDigit().contentTransition(.numericText())
                        Text("\(m.cores.count) cores · \(m.cores.filter { $0 > 0.25 }.count) active").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { Haptics.tick(); withAnimation(.easeInOut(duration: 0.25)) { byMemory = false } }
                    .help("Planets: apps using the most processor")
                    VStack(alignment: .leading, spacing: 2) {
                        pick("Memory", on: byMemory)
                        (Text(String(format: "%.1f", m.memUsed / 1_073_741_824)).font(.system(size: 20, weight: .semibold))
                         + Text(String(format: " of %.0f GB", m.memTotal / 1_073_741_824)).font(.system(size: 10.5, weight: .medium)).foregroundColor(.white.opacity(0.55)))
                            .monospacedDigit()
                        memBar.frame(width: 110, height: 3)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { Haptics.tick(); withAnimation(.easeInOut(duration: 0.25)) { byMemory = true } }
                    .help("Planets: what's using the most memory, background processes included")
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        chip("bolt.fill", "\(m.battery.percent)%" + (m.battery.charging ? " · charging" : ""))
                        chip("arrow.down", Fmt.rate(m.down))
                    }
                }
                Spacer()
                if let (a, c) = selected { appCard(a, c).padding(.top, 30) }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
        }
    }

    /// A section label that doubles as the planets' switch: the active one is bright with a dot.
    private func pick(_ s: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(on ? Color.white : .clear).frame(width: 4, height: 4)
            Text(s.uppercased()).font(.system(size: 8.5, weight: .semibold)).tracking(1.1)
                .foregroundStyle(Color.white.opacity(on ? 0.95 : 0.45))
            Image(systemName: "circle.grid.2x1").font(.system(size: 7)).foregroundStyle(.white.opacity(on ? 0.7 : 0))
        }
    }

    private var memBar: some View {
        GeometryReader { g in
            let t = max(m.memTotal, 1)
            HStack(spacing: 0) {
                Rectangle().fill(Color.orange).frame(width: g.size.width * m.memApp / t)
                Rectangle().fill(Color.purple).frame(width: g.size.width * m.memWired / t)
                Rectangle().fill(Color.cyan).frame(width: g.size.width * m.memCompressed / t)
                Spacer(minLength: 0)
            }
            .background(Color.white.opacity(0.12)).clipShape(Capsule())
        }
    }

    private func chip(_ icon: String, _ s: String) -> some View {
        HStack(spacing: 4) { Image(systemName: icon).font(.system(size: 8.5, weight: .bold)); Text(s).monospacedDigit() }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 8).frame(height: 19)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08)))
    }

    private func appCard(_ a: SystemMonitor.AppUse, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if let u = a.bundle { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 16, height: 16) }
                else { Circle().fill(c).frame(width: 9, height: 9).shadow(color: c, radius: 5) }
                Text(a.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    cap("CPU")
                    (Text(a.cpu < 1 && a.cpu > 0 ? "<1" : "\(Int(a.cpu.rounded()))").font(.system(size: 18, weight: .semibold)) + Text("%").font(.system(size: 10)).foregroundColor(.white.opacity(0.55))).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 0) {
                    cap("In RAM")
                    Text(Fmt.bytes(a.ram)).font(.system(size: 18, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            // The rest of what it holds is compressed or swapped to disk: say so, so the total isn't mistaken for RAM.
            if a.mem > a.ram * 1.3 {
                Text("\(Fmt.bytes(a.mem)) in all · rest compressed or on disk")
                    .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Haptics.tick()
                if let app = NSRunningApplication(processIdentifier: a.pid) { app.terminate() }
                else if let am = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") { NSWorkspace.shared.open(am) }
            } label: {
                Text(NSRunningApplication(processIdentifier: a.pid) != nil ? "Quit app" : "Open Activity Monitor").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                    .frame(maxWidth: .infinity).frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
            }.buttonStyle(.plain)
        }
        .padding(11)
        .frame(width: 160)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.ultraThinMaterial).opacity(0.85))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        .animation(.easeInOut(duration: 0.2), value: a.id)
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ now: Date) {
        let t = now.timeIntervalSinceReferenceDate
        let dt = min(0.1, orbits.last.map { now.timeIntervalSince($0) } ?? 0); orbits.last = now
        let cx = size.width * 0.47, cy = size.height * 0.56, tilt: CGFloat = 0.34
        // background
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [Color(red: 0.1, green: 0.07, blue: 0.03), Color(red: 0.03, green: 0.03, blue: 0.06), .black]),
            center: CGPoint(x: cx, y: cy), startRadius: 10, endRadius: size.width * 0.6))
        for s in stars {
            let a = 0.2 + 0.3 * sin(t * 0.7 + s.3)
            g.fill(Path(CGRect(x: s.0 * size.width, y: s.1 * size.height, width: s.2, height: s.2)), with: .color(.white.opacity(a)))
        }
        let list = apps
        let maxR = min(size.width * 0.32, (size.height * 0.48) / tilt)
        // orbits
        for (i, a) in list.enumerated() {
            let r = 62 + CGFloat(i) * (maxR - 62) / CGFloat(max(1, list.count - 1))
            let rect = CGRect(x: cx - r, y: cy - r * tilt, width: r * 2, height: r * 2 * tilt)
            g.stroke(Path(ellipseIn: rect), with: .color(a.id == hoverID ? Self.palette[i].opacity(0.45) : .white.opacity(0.07)), lineWidth: 0.8)
        }
        // planets
        var planets: [(i: Int, p: CGPoint, r: CGFloat, front: Bool, depth: CGFloat)] = []
        for (i, a) in list.enumerated() {
            let r = 62 + CGFloat(i) * (maxR - 62) / CGFloat(max(1, list.count - 1))
            let speed = 0.06 + min(1, a.cpu / 25) * 1.1           // rad/s
            let ang = (orbits.angle[a.id] ?? Double(i) * 1.7) + dt * speed
            orbits.angle[a.id] = ang
            let p = CGPoint(x: cx + cos(ang) * r, y: cy + sin(ang) * r * tilt)
            let depth = CGFloat(sin(ang))                           // -1 back … 1 front
            let gb = a.mem / 1_073_741_824
            let pr = CGFloat(2.6 + min(6, sqrt(max(gb, 0.02)) * 3.4)) * (0.85 + 0.2 * depth)
            planets.append((i, p, pr, depth > 0, depth))
        }
        orbits.hits = planets.map { (list[$0.i].id, $0.p, $0.r) }
        func planet(_ q: (i: Int, p: CGPoint, r: CGFloat, front: Bool, depth: CGFloat)) {
            let c = Self.palette[q.i]
            let lx = q.p.x + (cx - q.p.x) * 0.03 - q.r * 0.3, ly = q.p.y - q.r * 0.35
            var pg = g
            pg.opacity = 0.55 + 0.45 * Double((q.depth + 1) / 2)
            pg.fill(Path(ellipseIn: CGRect(x: q.p.x - q.r, y: q.p.y - q.r, width: q.r * 2, height: q.r * 2)),
                    with: .radialGradient(Gradient(stops: [.init(color: .white, location: 0), .init(color: c, location: 0.3), .init(color: .black, location: 1)]),
                                          center: CGPoint(x: lx, y: ly), startRadius: 0, endRadius: q.r * 1.3))
            if list[q.i].id == hoverID {
                g.stroke(Path(ellipseIn: CGRect(x: q.p.x - q.r - 4, y: q.p.y - q.r - 4, width: q.r * 2 + 8, height: q.r * 2 + 8)), with: .color(c), lineWidth: 1)
            }
        }
        planets.filter { !$0.front }.forEach(planet)
        // sun
        let R = 13 + CGFloat(m.cpu) * 16 + CGFloat(sin(t * 1.8)) * 1.2
        g.fill(Path(ellipseIn: CGRect(x: cx - R * 4.2, y: cy - R * 4.2, width: R * 8.4, height: R * 8.4)),
               with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.7, blue: 0.25).opacity(0.55), Color(red: 1, green: 0.42, blue: 0).opacity(0.12), .clear]),
                                     center: CGPoint(x: cx, y: cy), startRadius: R * 0.6, endRadius: R * 4.2))
        g.fill(Path(ellipseIn: CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2)),
               with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.98, blue: 0.91), Color(red: 1, green: 0.82, blue: 0.48), Color(red: 1, green: 0.6, blue: 0.16)]),
                                     center: CGPoint(x: cx - R * 0.3, y: cy - R * 0.3), startRadius: 0, endRadius: R * 1.1))
        planets.filter { $0.front }.forEach(planet)
        // label on the selected planet
        if let sel = selected, let q = planets.first(where: { list[$0.i].id == sel.0.id }) {
            g.draw(Text(sel.0.name).font(.system(size: 9.5, weight: .semibold)).foregroundColor(.white.opacity(0.85)),
                   at: CGPoint(x: q.p.x + q.r + 6, y: q.p.y), anchor: .leading)
        }
    }
}

// MARK: - Weather

struct WeatherScene: View {
    @ObservedObject var m = SystemMonitor.shared
    private let drops: [(CGFloat, Double, Double)] = (0..<70).map { _ in (.random(in: 0...1), .random(in: 0...1), .random(in: 0.8...1.3)) }

    private var memRatio: Double { m.memUsed / max(m.memTotal, 1) }
    private var raining: Bool { m.pressure > 1 || memRatio > 0.9 }
    private var condition: String {
        let c = m.cpu
        if c > 0.9 { return "Thunderstorm" }
        if raining { return c > 0.5 ? "Heavy rain" : "Light rain" }
        if c > 0.75 { return "Overcast" }
        if c > 0.5 { return "Mostly cloudy" }
        if c > 0.2 { return "Partly cloudy" }
        return m.battery.present && m.battery.percent < 20 ? "Dusk" : "Clear"
    }
    private var forecast: String {
        let busy = m.topApps.first
        if let b = busy, b.cpu > 6 {
            let trend = (m.cpuHistory.suffix(6).first ?? m.cpu) > m.cpu + 0.05 ? "Clearing soon." : (m.cpu > 0.6 ? "Staying busy for now." : "Mostly steady.")
            return "\(b.name) is working hard. \(trend)"
        }
        if raining { return "Memory is tight. Closing a few apps will clear it." }
        return m.cpu < 0.2 ? "Your Mac is calm. Nothing is using much." : "A few apps are busy. Nothing to worry about."
    }

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 40)) { ctx in
                Canvas { g, size in draw(&g, size, ctx.date.timeIntervalSinceReferenceDate) }
            }
            .bleedIntoIsland()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 14) {
                    (Text("\(Int(m.cpu * 100))").font(.system(size: 58, weight: .thin))
                     + Text("%").font(.system(size: 26, weight: .light)).baselineOffset(24))
                        .monospacedDigit().contentTransition(.numericText())
                        .animation(.easeOut, value: Int(m.cpu * 100))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(condition).font(.system(size: 22, weight: .medium))
                        Text(forecast).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.78)).lineLimit(2).frame(maxWidth: 300, alignment: .leading)
                    }
                    .padding(.top, 8)
                    Spacer(minLength: 0)
                }
                .shadow(color: .black.opacity(0.25), radius: 6)
                Spacer(minLength: 6)
                HStack(spacing: 7) {
                    tile("cloud.fill", "Processor", "\(Int(m.cpu * 100))%", sub: "\(m.cores.count) cores · \(m.cores.filter { $0 > 0.25 }.count) busy")
                    tile("memorychip", "Memory", Fmt.bytes(m.memUsed), sub: m.pressure > 1 ? "pressure high" : "pressure normal")
                    tile("arrow.down", "Network", Fmt.rate(m.down), sub: "↑ " + Fmt.rate(m.up))
                    tile(m.battery.charging ? "bolt.fill" : "sun.max.fill", "Battery", m.battery.present ? "\(m.battery.percent)%" : "—",
                         sub: m.battery.timeLine ?? (m.battery.onAC ? "On power" : "On battery"))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10)
        }
    }

    private func tile(_ icon: String, _ title: String, _ value: String, sub: String? = nil, bar: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) { Image(systemName: icon).font(.system(size: 8, weight: .bold)); Text(title.uppercased()).tracking(1) }
                .font(label).foregroundStyle(.white.opacity(0.65))
            Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            if let bar {
                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.18)); Capsule().fill(.white).frame(width: g.size.width * bar) } }.frame(height: 3)
            } else if let sub {
                Text(sub).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial).opacity(0.7))
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let c = m.cpu
        let dusk = m.battery.present && m.battery.percent < 20 && !m.battery.charging
        let storm = c > 0.9
        // sky: blue when calm, greyer with load
        let grey = min(1, max(0, (c - 0.3) / 0.6)) + (raining ? 0.3 : 0)
        func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ k: Double) -> Color {
            let k = min(1, k); return Color(red: a.0 + (b.0 - a.0) * k, green: a.1 + (b.1 - a.1) * k, blue: a.2 + (b.2 - a.2) * k)
        }
        let top = dusk ? Color(red: 0.2, green: 0.15, blue: 0.35) : mix((0.17, 0.35, 0.55), (0.2, 0.23, 0.28), grey)
        let bottom = dusk ? Color(red: 0.85, green: 0.45, blue: 0.35) : mix((0.55, 0.71, 0.85), (0.42, 0.46, 0.52), grey)
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        // lightning flash
        if storm, sin(t * 0.9) > 0.985 { g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.35))) }
        // sun on its arc = battery
        let level = m.battery.present ? Double(m.battery.percent) / 100 : 0.5
        func arcPoint(_ k: Double) -> CGPoint {
            CGPoint(x: 70 + CGFloat(k) * (size.width - 140), y: size.height * 0.66 - CGFloat(sin(k * .pi)) * size.height * 0.5)
        }
        var arc = Path(); arc.move(to: arcPoint(0))
        for i in 1...40 { arc.addLine(to: arcPoint(Double(i) / 40)) }
        g.stroke(arc, with: .color(.white.opacity(0.2)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
        let sp = arcPoint(level)
        let halo: CGFloat = m.battery.charging ? 95 : 70
        g.fill(Path(ellipseIn: CGRect(x: sp.x - halo, y: sp.y - halo, width: halo * 2, height: halo * 2)),
               with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.75), Color(red: 1, green: 0.85, blue: 0.4).opacity(0.35), .clear]),
                                     center: sp, startRadius: 0, endRadius: halo))
        g.fill(Path(ellipseIn: CGRect(x: sp.x - 14, y: sp.y - 14, width: 28, height: 28)), with: .color(Color(red: 1, green: 0.97, blue: 0.82).opacity(1 - grey * 0.5)))
        // clouds: more and denser with load
        let count = c < 0.2 ? 2 : (c < 0.5 ? 4 : (c < 0.75 ? 6 : 8))
        for i in 0..<count {
            let layer = Double(i % 3)
            let speed = 6 + layer * 7
            let w = size.width + 220
            let x = CGFloat((Double(i) * 173 + t * speed).truncatingRemainder(dividingBy: Double(w))) - 140
            let y = size.height * (0.16 + 0.1 * CGFloat(layer)) + CGFloat(i % 2) * 10
            let sc = CGFloat(0.6 + layer * 0.22)
            let shade = 1 - grey * 0.35
            cloud(&g, CGPoint(x: x, y: y), sc, Color(white: shade), 0.35 + layer * 0.2)
        }
        // rain
        if raining || storm {
            for d in drops {
                let y = CGFloat((d.1 + t * 0.9 * d.2).truncatingRemainder(dividingBy: 1)) * size.height * 0.75 + size.height * 0.25
                let x = d.0 * size.width
                var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - 1.5, y: y + 8))
                g.stroke(p, with: .color(.white.opacity(0.4)), lineWidth: 1)
            }
        }
        // readability shade on the left and bottom
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [.black.opacity(0.35), .clear]), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.55, y: 0)))
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.35)]), startPoint: CGPoint(x: 0, y: size.height * 0.5), endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func cloud(_ g: inout GraphicsContext, _ o: CGPoint, _ sc: CGFloat, _ color: Color, _ alpha: Double) {
        var cg = g
        cg.opacity = alpha
        cg.addFilter(.blur(radius: 1.2))
        let parts: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, 30), (30, -14, 36), (68, -4, 30), (96, 6, 22), (40, 10, 30), (-24, 8, 20)]
        for (dx, dy, r) in parts {
            let c = CGPoint(x: o.x + dx * sc, y: o.y + dy * sc)
            cg.fill(Path(ellipseIn: CGRect(x: c.x - r * sc, y: c.y - r * sc, width: r * sc * 2, height: r * sc * 2)),
                    with: .radialGradient(Gradient(colors: [color, color.opacity(0.85), color.opacity(0)]),
                                          center: CGPoint(x: c.x, y: c.y - r * sc * 0.3), startRadius: 0, endRadius: r * sc))
        }
    }
}
