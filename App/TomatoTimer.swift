import SwiftUI

/// A wind-up kitchen pomodoro: the top half (with the minute dial) turns as time runs down,
/// the bottom half stays still, and a pointer on the seam marks the minutes left.
/// Its colour follows the timer: green → orange → red over a focus round, gold for short breaks, purple for long ones.
struct TomatoTimer: View {
    /// Minutes left (drives the dial).
    var minutesLeft: Double
    /// Focus progress 0…1 (drives the ripening colour).
    var progress: Double
    var phase: Pomodoro.Phase
    var active: Bool
    var size: CGFloat
    /// Small sizes draw a plain tomato without the dial.
    var dial = true
    var running = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, sz in
                let s = sz.width / 150
                ctx.scaleBy(x: s, y: s)
                draw(&ctx, leafTwist: running ? sin(t * 2 * .pi / 6) * 0.14 : 0)
            }
        }
        .frame(width: size, height: size)
    }

    static func color(progress: Double, phase: Pomodoro.Phase, active: Bool) -> Color {
        let c = rgb(progress: progress, phase: phase, active: active)
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    private static func rgb(progress: Double, phase: Pomodoro.Phase, active: Bool) -> (Double, Double, Double) {
        if !active { return (0.47, 0.6, 0.38) }
        switch phase {
        case .short: return (0.96, 0.72, 0.16)
        case .long: return (0.44, 0.2, 0.36)
        case .focus:
            let stops: [(Double, Double, Double)] = [(0.46, 0.66, 0.24), (0.93, 0.67, 0.19), (0.91, 0.31, 0.18), (0.78, 0.13, 0.16)]
            let p = min(1, max(0, progress)) * Double(stops.count - 1)
            let i = min(stops.count - 2, Int(p)), f = p - Double(i)
            let a = stops[i], b = stops[i + 1]
            return (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, leafTwist: Double) {
        let c = Self.rgb(progress: progress, phase: phase, active: active)
        let base = Color(red: c.0, green: c.1, blue: c.2)
        let dark = Color(red: c.0 * 0.55, green: c.1 * 0.55, blue: c.2 * 0.55)
        let light = Color(red: c.0 + (1 - c.0) * 0.35, green: c.1 + (1 - c.1) * 0.35, blue: c.2 + (1 - c.2) * 0.35)

        // Shadow
        ctx.fill(Path(ellipseIn: CGRect(x: 31, y: 130, width: 88, height: 12)), with: .color(.black.opacity(0.45)))

        // Body
        var body = Path()
        body.move(to: CGPoint(x: 75, y: 42))
        body.addCurve(to: CGPoint(x: 22, y: 90), control1: CGPoint(x: 44, y: 38), control2: CGPoint(x: 20, y: 58))
        body.addCurve(to: CGPoint(x: 75, y: 134), control1: CGPoint(x: 24, y: 120), control2: CGPoint(x: 50, y: 134))
        body.addCurve(to: CGPoint(x: 128, y: 90), control1: CGPoint(x: 100, y: 134), control2: CGPoint(x: 126, y: 120))
        body.addCurve(to: CGPoint(x: 75, y: 42), control1: CGPoint(x: 130, y: 58), control2: CGPoint(x: 106, y: 38))
        ctx.fill(body, with: .radialGradient(Gradient(stops: [.init(color: light, location: 0), .init(color: base, location: 0.45), .init(color: dark, location: 1)]),
                                             center: CGPoint(x: 57, y: 74), startRadius: 0, endRadius: 82))

        // Soft lobes near the top
        for (a, b, c2) in [((68.0, 46.0), (58.0, 54.0), (54.0, 76.0)), ((82.0, 46.0), (92.0, 54.0), (96.0, 76.0))] {
            var l = Path(); l.move(to: CGPoint(x: a.0, y: a.1))
            l.addQuadCurve(to: CGPoint(x: c2.0, y: c2.1), control: CGPoint(x: b.0, y: b.1))
            ctx.stroke(l, with: .color(dark.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }

        let seam: CGFloat = 86
        if dial {
            // Dial on the turning top half: a 60-minute band wrapped round the tomato.
            var top = ctx
            top.clip(to: Path(CGRect(x: 0, y: 0, width: 150, height: seam)))
            for m in 0..<60 {
                let th = (Double(m) - min(minutesLeft, 60)) / 60 * 2 * .pi   // a kitchen timer tops out at 60
                let z = cos(th)
                guard z > 0.05 else { continue }
                let x = 75 + 52 * sin(th)
                let big = m % 5 == 0
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: seam - 3)); tick.addLine(to: CGPoint(x: x, y: seam - (big ? 11 : 7)))
                top.stroke(tick, with: .color(.white.opacity(z * 0.9)), style: StrokeStyle(lineWidth: (big ? 1.8 : 1) * z, lineCap: .round))
                if big {
                    var g = top
                    g.translateBy(x: x, y: seam - 18)
                    g.scaleBy(x: max(0.35, z), y: 1)
                    g.opacity = z * 0.95
                    g.draw(Text("\(m)").font(.system(size: 9, weight: .bold)).foregroundColor(.white), at: .zero)
                }
            }
            // Seam
            var sp = Path(); sp.move(to: CGPoint(x: 23, y: seam)); sp.addQuadCurve(to: CGPoint(x: 127, y: seam), control: CGPoint(x: 75, y: seam + 7))
            ctx.stroke(sp, with: .color(dark.opacity(0.8)), lineWidth: 2)
            var hl = Path(); hl.move(to: CGPoint(x: 23, y: seam - 1.5)); hl.addQuadCurve(to: CGPoint(x: 127, y: seam - 1.5), control: CGPoint(x: 75, y: seam + 5.5))
            ctx.stroke(hl, with: .color(.white.opacity(0.18)), lineWidth: 1)
            // Pointer on the still bottom half
            var ptr = Path(); ptr.move(to: CGPoint(x: 75, y: seam + 2)); ptr.addLine(to: CGPoint(x: 70, y: seam + 11)); ptr.addLine(to: CGPoint(x: 80, y: seam + 11)); ptr.closeSubpath()
            ctx.fill(ptr, with: .color(.white))
        }

        // Shine
        var shine = ctx
        shine.translateBy(x: 52, y: 66); shine.rotate(by: .degrees(-30))
        shine.fill(Path(ellipseIn: CGRect(x: -14, y: -9, width: 28, height: 18)),
                   with: .radialGradient(Gradient(colors: [.white.opacity(0.6), .white.opacity(0)]), center: .zero, startRadius: 0, endRadius: 14))
        ctx.fill(Path(ellipseIn: CGRect(x: 43, y: 79, width: 6, height: 10)), with: .color(.white.opacity(0.3)))

        // Stem and leaves (twist gently while running)
        var leaf = ctx
        leaf.translateBy(x: 75, y: 44); leaf.rotate(by: .radians(leafTwist)); leaf.translateBy(x: -75, y: -44)
        let green = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(red: 0.44, green: 0.81, blue: 0.35), Color(red: 0.17, green: 0.48, blue: 0.21)]),
                                                            startPoint: CGPoint(x: 42, y: 20), endPoint: CGPoint(x: 108, y: 62))
        let leaves: [[CGPoint]] = [
            [CGPoint(x: 75, y: 46), CGPoint(x: 64, y: 40), CGPoint(x: 50, y: 42), CGPoint(x: 42, y: 50), CGPoint(x: 54, y: 50), CGPoint(x: 64, y: 48)],
            [CGPoint(x: 75, y: 46), CGPoint(x: 86, y: 40), CGPoint(x: 100, y: 42), CGPoint(x: 108, y: 50), CGPoint(x: 96, y: 50), CGPoint(x: 86, y: 48)],
            [CGPoint(x: 75, y: 46), CGPoint(x: 70, y: 52), CGPoint(x: 62, y: 60), CGPoint(x: 56, y: 62), CGPoint(x: 62, y: 54), CGPoint(x: 68, y: 50)],
            [CGPoint(x: 75, y: 46), CGPoint(x: 80, y: 52), CGPoint(x: 88, y: 60), CGPoint(x: 94, y: 62), CGPoint(x: 88, y: 54), CGPoint(x: 82, y: 50)],
            [CGPoint(x: 75, y: 46), CGPoint(x: 72, y: 40), CGPoint(x: 70, y: 36), CGPoint(x: 72, y: 30), CGPoint(x: 76, y: 34), CGPoint(x: 77, y: 40)],
        ]
        for p in leaves {
            var l = Path(); l.move(to: p[0])
            l.addCurve(to: p[3], control1: p[1], control2: p[2])
            l.addCurve(to: p[0], control1: p[4], control2: p[5])
            leaf.fill(l, with: green)
        }
        var stem = Path(); stem.move(to: CGPoint(x: 75, y: 46)); stem.addCurve(to: CGPoint(x: 84, y: 20), control1: CGPoint(x: 76, y: 36), control2: CGPoint(x: 78, y: 26))
        leaf.stroke(stem, with: .color(Color(red: 0.23, green: 0.54, blue: 0.25)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }
}
