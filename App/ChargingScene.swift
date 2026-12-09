import SwiftUI

/// System › while plugged in: a dawn sky over hills, with a particle vortex rising along an arc to the charge level.
/// The sky brightens as the battery fills, sparks spiral faster with more watts, and the share of glowing sparks is the charge.
struct ChargingScene: View {
    @ObservedObject var m = SystemMonitor.shared

    private struct Spark { let a: Double; let r: Double; let s: Double }
    private static let sparks: [Spark] = (0..<260).map { _ in Spark(a: .random(in: 0..<(2 * .pi)), r: .random(in: 0...58), s: .random(in: 0.5...1.5)) }

    private var b: BatteryInfo { m.battery }
    private var p: Double { Double(b.percent) / 100 }
    private var held: Bool { b.onAC && !b.charging && b.percent < 99 }
    private var full: Bool { b.onAC && !b.charging && b.percent >= 99 }
    private var watts: Double { b.charging ? (b.chargingWatts ?? Double(b.adapterWatts ?? 30) * 0.6) : 0 }

    private var state: (String, String) {
        if full { return ("✓ Charged", "You can unplug") }
        if held { return ("⏸ On hold", b.notChargingReason ?? "Optimized Charging is holding it here") }
        if b.slowCharger { return ("⚡ Charging slowly", "A stronger charger would be faster") }
        return ("⚡ Charging", "")
    }
    private var readyBy: String? {
        guard b.charging, let mins = b.minutesLeft, mins > 0 else { return nil }
        return "Ready by " + Date().addingTimeInterval(Double(mins) * 60).formatted(date: .omitted, time: .shortened)
    }
    private var headline: String {
        if full { return "Fully charged" }
        if held { return "Holding at \(b.percent)%" }
        return b.timeLine ?? "Charging"
    }

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 40)) { ctx in
                Canvas { g, size in draw(&g, size, ctx.date) }
            }
            .bleedIntoIsland()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(state.0).font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9).frame(height: 20)
                            .background(Capsule().fill(.white.opacity(0.12)))
                            .padding(.bottom, 6)
                        Text("\(b.percent)%").font(.system(size: 36, weight: .heavy)).monospacedDigit()
                            .contentTransition(.numericText()).animation(.easeOut, value: b.percent)
                        Text(headline).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                        if !state.1.isEmpty { Text(state.1).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
                    }
                    .shadow(color: .black.opacity(0.5), radius: 8)
                }
                .padding(.top, 30).padding(.trailing, 6)
                Spacer(minLength: 6)
                HStack(spacing: 7) {
                    tile("Going in", watts > 0 ? "\(Int(watts.rounded())) W" : "—", bar: min(1, watts / Double(max(b.adapterWatts ?? 96, 1))),
                         barColor: watts > 0 && watts < 15 ? Theme.orange : Theme.green)
                    tile("Charger", b.adapterWatts.map { "\($0) W" } ?? "Connected", sub: b.magSafe ? "MagSafe" : "USB-C")
                    if let d = b.drawWatts { tile("Mac uses", "\(Int(d.rounded())) W") }
                    if let r = readyBy { tile("Ready by", String(r.dropFirst(9)), sub: b.timeLine.map { $0.replacingOccurrences(of: "Full in ", with: "in ") }) }
                    tile("Health", b.health.map { "\($0)%" } ?? "—", sub: b.cycles.map { "\($0) cycles" })
                    if let tp = b.temperature { tile("Temp", "\(Int(tp.rounded())) °C") }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.bottom, 10)
        }
    }

    private func tile(_ title: String, _ value: String, sub: String? = nil, bar: Double? = nil, barColor: Color = Theme.green) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(1.1).foregroundStyle(.white.opacity(0.62))
            Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if let bar {
                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.16)); Capsule().fill(barColor).frame(width: g.size.width * bar) } }.frame(height: 4)
            } else if let sub {
                Text(sub).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 78, maxHeight: 78, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.ultraThinMaterial).opacity(0.6))
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    // MARK: Drawing

    private func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }
    private func col(_ c: (Double, Double, Double), _ o: Double = 1) -> Color { Color(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255).opacity(o) }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ date: Date) {
        let W = size.width, H = size.height, t = date.timeIntervalSinceReferenceDate
        let day = min(1, p * 1.15)
        // Sky: night → dawn → day
        let top = p < 0.5 ? mix((6, 8, 20), (40, 28, 60), p * 2) : mix((40, 28, 60), (24, 70, 120), (p - 0.5) * 2)
        let bot = p < 0.5 ? mix((18, 14, 30), (220, 110, 70), p * 2) : mix((220, 110, 70), (120, 200, 160), (p - 0.5) * 2)
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [col(top), col(bot)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: H)))
        // Stars fade with the light
        let starA = max(0, 0.7 - day) * 0.8
        if starA > 0 { for i in 0..<40 { g.fill(Path(CGRect(x: CGFloat((i * 97) % Int(W)), y: CGFloat((i * 53) % 120) + 40, width: 1.2, height: 1.2)), with: .color(.white.opacity(starA))) } }

        // Arc the vortex climbs: from the left hills up toward the top middle.
        let cx = W * 0.24, cy = H * 0.8, R = H * 0.4
        func pos(_ q: Double) -> CGPoint {
            let a = Double.pi * (1 - q * 0.92) - 0.06
            return CGPoint(x: cx + R * 1.35 * cos(a), y: cy - R * 0.95 * sin(a))
        }
        var dots = Path()
        var q = p
        while q <= 1.0001 { let pt = pos(q); dots.addEllipse(in: CGRect(x: pt.x - 0.8, y: pt.y - 0.8, width: 1.6, height: 1.6)); q += 0.025 }
        g.fill(dots, with: .color(.white.opacity(0.35)))
        let fp = pos(1); g.fill(Path(ellipseIn: CGRect(x: fp.x - 3, y: fp.y - 3, width: 6, height: 6)), with: .color(.white.opacity(0.8)))

        let c = held ? (255.0, 206.0, 90.0) : mix((255, 150, 70), (110, 240, 150), min(1, p * 1.3))
        let s = pos(p)
        // Halo
        g.fill(Path(ellipseIn: CGRect(x: s.x - 95, y: s.y - 95, width: 190, height: 190)),
               with: .radialGradient(Gradient(colors: [col(c, 0.45), col(c, 0)]), center: s, startRadius: 6, endRadius: 95))
        // Vortex: sparks spiral in; the first p of them glow, the rest are faint.
        // Each spark spirals inward from the rim and starts again; its phase is a function of time, so nothing is stored.
        let speed = 0.1 + watts / 40
        let lit = Int(Double(Self.sparks.count) * p)
        var on = Path(), off = Path()
        for (i, sp) in Self.sparks.enumerated() {
            let travel = (sp.r + t * 3.2 * speed * sp.s).truncatingRemainder(dividingBy: 60)   // 0…60 of the way in
            let r = 66 - travel
            let a = sp.a + t * 0.4 * speed * sp.s * (70 / r) * 0.6
            let pt = CGPoint(x: s.x + cos(a) * r, y: s.y + sin(a) * r * 0.55)
            let rect = CGRect(x: pt.x, y: pt.y, width: 1.6, height: 1.6)
            if i < lit { on.addRect(rect) } else { off.addRect(rect) }
        }
        g.fill(off, with: .color(.white.opacity(0.12)))
        var glow = g
        glow.addFilter(.shadow(color: col(c, 0.9), radius: 3))
        glow.fill(on, with: .color(col(c, 0.95)))
        g.fill(Path(ellipseIn: CGRect(x: s.x - 14, y: s.y - 14, width: 28, height: 28)),
               with: .radialGradient(Gradient(colors: [.white, col(c, 0)]), center: s, startRadius: 0, endRadius: 14))
        if held {   // pause sign in the core
            g.fill(Path(roundedRect: CGRect(x: s.x - 5, y: s.y - 6, width: 3.5, height: 12), cornerRadius: 1), with: .color(.black.opacity(0.6)))
            g.fill(Path(roundedRect: CGRect(x: s.x + 1.5, y: s.y - 6, width: 3.5, height: 12), cornerRadius: 1), with: .color(.black.opacity(0.6)))
        }

        // Hills
        func hill(_ base: CGFloat, _ amp: CGFloat, _ color: Color, _ ph: Double) {
            var h = Path(); h.move(to: CGPoint(x: 0, y: H))
            var x: CGFloat = 0
            while x <= W { h.addLine(to: CGPoint(x: x, y: base + CGFloat(sin(Double(x) / 90 + ph)) * amp + CGFloat(sin(Double(x) / 37 + ph * 2)) * amp * 0.3)); x += 8 }
            h.addLine(to: CGPoint(x: W, y: H)); h.closeSubpath()
            g.fill(h, with: .color(color))
        }
        hill(H * 0.74, 10, col(mix((10, 14, 20), (22, 60, 40), day)), 0.5)
        hill(H * 0.82, 7, col(mix((4, 6, 10), (12, 34, 22), day)), 2.1)
    }
}
