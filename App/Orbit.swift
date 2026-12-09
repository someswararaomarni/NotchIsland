import SwiftUI

/// "Orbit" style: a ring that hugs the hardware notch and shows how far along the main thing is.
/// Fill = progress, a spinning arc = waiting/working, colour = whose it is.
struct OrbitRing: View {
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let color: Color
    let expanded: Bool
    var pillSize: CGSize = .zero
    @ObservedObject private var music = MusicController.shared
    @ObservedObject private var live = ActivityCenter.shared
    @ObservedObject private var pomo = Pomodoro.shared
    @State private var spin = false

    /// nil = indeterminate (spins).
    private var progress: Double? {
        if let a = live.top, !a.finished {
            if a.needsInput || a.kind == .agent { return nil }
            if let p = a.progress { return p }
            return nil
        }
        if pomo.isActive { return pomo.progress }
        if music.playing, music.duration > 0 { return min(1, music.shownPosition / music.duration) }
        return 1
    }

    var body: some View {
        // Open: hugs the camera notch. Closed: the notch fills the pill's height, so trace the pill's own edge.
        let shape = NotchOutline(radius: expanded ? 10 : 13)
        let w = expanded ? notchWidth + 10 : pillSize.width - 3
        let h = expanded ? notchHeight + 5 : pillSize.height - 1.5
        ZStack {
            shape.stroke(Color.white.opacity(0.07), lineWidth: 2)
            if let p = progress {
                shape.trim(from: 0, to: max(0.001, p))
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .shadow(color: color, radius: 4)
                    .animation(.linear(duration: 0.5), value: p)
            } else {
                shape.trim(from: spin ? 1 : 0, to: spin ? 1.18 : 0.18)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .shadow(color: color, radius: 5)
                    .onAppear { withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { spin = true } }
                // second half of the wrap so the arc runs off the end smoothly
                shape.trim(from: 0, to: spin ? 0.18 : 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .opacity(spin ? 1 : 0)
            }
        }
        .frame(width: w, height: h)
        .allowsHitTesting(false)
    }
}

/// Path that runs down the left side of the notch, along its bottom and up the right side.
struct NotchOutline: Shape {
    var radius: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        let rad = min(radius, r.height)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - rad))
        p.addQuadCurve(to: CGPoint(x: r.minX + rad, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - rad, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - rad), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// Orbit's ink: the content colour spreading out from the camera, breathing slowly.
struct OrbitInk: View {
    let color: Color
    @State private var breathe = false
    var body: some View {
        RadialGradient(colors: [color.opacity(breathe ? 0.30 : 0.42), color.opacity(0.10), .clear],
                       center: .top, startRadius: 0, endRadius: breathe ? 340 : 300)
            .blur(radius: 14)
            .onAppear { withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) { breathe = true } }
            .allowsHitTesting(false)
    }
}
