import SwiftUI

/// Updates, design U1 "Horizon": night sky when up to date; a sun rises when a new version is waiting.
struct UpdatesPage: View {
    @ObservedObject var u = Updater.shared
    @State private var showNotes = false
    private var rising: Bool { u.available != nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                Canvas { g, size in HorizonSky.draw(&g, size, ctx.date.timeIntervalSinceReferenceDate, rising: rising, checking: u.checking) }
            }
            .bleedIntoIsland()

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(rising ? "UPDATE AVAILABLE" : (u.checking ? "CHECKING…" : "YOU'RE ON"))
                            .font(.system(size: 9, weight: .semibold)).tracking(1.2)
                            .foregroundStyle(rising ? Color(red: 1, green: 0.84, blue: 0.6) : .white.opacity(0.55))
                        Text(u.available ?? u.version).font(.system(size: 40, weight: .semibold)).tracking(-0.8).monospacedDigit()
                        Text(subline).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.72))
                    }
                    Spacer()
                    if rising { notesCard }
                }
                Spacer(minLength: 6)
                HStack(spacing: 10) {
                    if rising {
                        Button { u.checkNow() } label: { Label("Update now", systemImage: "arrow.down") }
                            .buttonStyle(HorizonButton(primary: true))
                        Button { Haptics.tick() } label: { Text("Later") }.buttonStyle(HorizonButton())
                    } else {
                        Button { u.checkSilently(force: true) } label: { Label(u.checking ? "Checking…" : "Check now", systemImage: "arrow.clockwise") }
                            .buttonStyle(HorizonButton()).disabled(u.checking)
                        Button { withAnimation(.easeOut(duration: 0.25)) { showNotes = true } } label: { Text("Release notes") }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer()
                    Text("Check automatically").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                    GlassSwitch(isOn: $u.autoCheck)
                }
            }
            .padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 2)
            .foregroundStyle(.white)

            if showNotes {
                ReleaseNotesPanel(installed: u.version, available: u.available, availableNotes: u.notes,
                                  update: { u.checkNow() }, close: { withAnimation(.easeOut(duration: 0.2)) { showNotes = false } })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear { u.checkSilently() }
        .onExitCommand { if showNotes { withAnimation { showNotes = false } } }
    }

    private var subline: String {
        if rising { return "You have \(u.version) · keeps your settings" }
        if let r = u.lastResult, r.hasPrefix("Couldn") { return r }
        return "Up to date" + (u.lastChecked.map { " · checked \($0.formatted(.relative(presentation: .named)))" } ?? "")
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("What's new").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("NEW").font(.system(size: 8.5, weight: .bold)).tracking(0.6)
                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color(red: 1, green: 0.82, blue: 0.48).opacity(0.25)))
                    .foregroundStyle(Color(red: 1, green: 0.85, blue: 0.6))
            }
            ForEach(Array(ReleaseNotesPanel.lines(u.notes).prefix(3).enumerated()), id: \.offset) { _, l in
                HStack(alignment: .top, spacing: 6) { Text("•"); Text(l).lineLimit(1) }
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.85))
            }
            Button { withAnimation(.easeOut(duration: 0.25)) { showNotes = true } } label: {
                Text("See all changes ›").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.6))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(width: 250, alignment: .leading)
        .background(FrostCard())
    }
}

struct FrostCard: View {
    var radius: CGFloat = 14
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial).opacity(0.9)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(red: 0.05, green: 0.06, blue: 0.1).opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5))
    }
}

/// Buttons that stay readable on a dark animated sky.
struct HorizonButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(primary ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
            .padding(.horizontal, primary ? 16 : 14).frame(height: 30)
            .background {
                if primary {
                    Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.89, blue: 0.64), Color(red: 1, green: 0.78, blue: 0.42)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(red: 1, green: 0.72, blue: 0.3).opacity(0.6), radius: 9, y: 3)
                } else {
                    Capsule().fill(.ultraThinMaterial).opacity(0.9)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5))
                }
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

/// Full release notes over the dimmed sky: newest first, two columns, scrolls.
struct ReleaseNotesPanel: View {
    let installed: String
    let available: String?
    let availableNotes: String?
    var update: () -> Void
    var close: () -> Void

    static func lines(_ notes: String?) -> [String] {
        (notes ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " •-*\t")) }
            .filter { !$0.isEmpty }
    }

    private var entries: [(version: String, items: [String], isNew: Bool)] {
        var out: [(String, [String], Bool)] = []
        if let a = available, !TourContent.whatsNew.contains(where: { $0.version == a }) {
            out.append((a, Self.lines(availableNotes), true))
        }
        out += TourContent.whatsNew.map { ($0.version, $0.items.map { $0.1 }, $0.version == available) }
        return out
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.45).padding(-40).onTapGesture(perform: close)
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(entries, id: \.version) { e in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(e.version).font(.system(size: 12.5, weight: .semibold))
                                if e.isNew {
                                    Text("NEW").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.6))
                                } else if e.version == installed {
                                    Text("● installed").font(.system(size: 10)).foregroundStyle(Theme.green)
                                }
                            }
                            ForEach(Array(e.items.enumerated()), id: \.offset) { _, l in
                                HStack(alignment: .top, spacing: 6) { Text("•"); Text(l).fixedSize(horizontal: false, vertical: true) }
                                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.82))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 44)
            }
            HStack {
                Spacer()
                if let a = available {
                    Button(action: update) { Label("Update to \(a)", systemImage: "arrow.down") }.buttonStyle(HorizonButton(primary: true))
                }
            }
            .padding(12)
            .frame(maxHeight: .infinity, alignment: .bottom)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.8))
                    .frame(width: 24, height: 24).background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain).padding(10)
        }
        .background(FrostCard(radius: 16))
        .foregroundStyle(.white)
    }
}

enum HorizonSky {
    private static let stars: [(CGFloat, CGFloat, CGFloat, Double)] = (0..<90).map { _ in
        (.random(in: 0...1), .random(in: 0...0.75), .random(in: 0.3...1.2), .random(in: 0...6))
    }

    static func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double, rising: Bool, checking: Bool) {
        let rect = CGRect(origin: .zero, size: size)
        let sky = rising
            ? Gradient(stops: [.init(color: Color(red: 0.04, green: 0.05, blue: 0.12), location: 0), .init(color: Color(red: 0.29, green: 0.16, blue: 0.31), location: 0.55),
                               .init(color: Color(red: 0.88, green: 0.53, blue: 0.35), location: 0.85), .init(color: Color(red: 0.96, green: 0.76, blue: 0.48), location: 1)])
            : Gradient(stops: [.init(color: Color(red: 0.01, green: 0.02, blue: 0.04), location: 0), .init(color: Color(red: 0.05, green: 0.07, blue: 0.19), location: 0.7),
                               .init(color: Color(red: 0.11, green: 0.15, blue: 0.31), location: 1)])
        g.fill(Path(rect), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        for s in stars {
            let a = (rising ? 0.12 : 0.3) + 0.3 * sin(t * 0.75 + s.3)
            g.fill(Path(CGRect(x: s.0 * size.width, y: s.1 * size.height, width: s.2, height: s.2)), with: .color(.white.opacity(max(0, a))))
        }
        let horizonY = size.height * 0.93
        if rising {
            let c = CGPoint(x: size.width * 0.44, y: horizonY - 20 + CGFloat(sin(t * 0.6)) * 2)
            g.fill(Path(ellipseIn: CGRect(x: c.x - 180, y: c.y - 180, width: 360, height: 360)),
                   with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.85), Color(red: 1, green: 0.82, blue: 0.48).opacity(0.7),
                                                           Color(red: 1, green: 0.6, blue: 0.35).opacity(0.25), .clear]), center: c, startRadius: 0, endRadius: 180))
            g.fill(Path(ellipseIn: CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)), with: .color(Color(red: 1, green: 0.95, blue: 0.81)))
        } else if checking || true {
            let span = size.width + 600
            let sx = CGFloat((t * (checking ? 260 : 90)).truncatingRemainder(dividingBy: Double(span))) - 300
            g.fill(Path(CGRect(x: 0, y: horizonY - 50, width: size.width, height: 70)),
                   with: .linearGradient(Gradient(colors: [.clear, Color(red: 0.48, green: 0.64, blue: 1).opacity(checking ? 0.3 : 0.12), .clear]),
                                         startPoint: CGPoint(x: sx - 140, y: 0), endPoint: CGPoint(x: sx + 140, y: 0)))
        }
        // hills
        var hill = Path(); hill.move(to: CGPoint(x: 0, y: horizonY))
        var x: CGFloat = 0
        while x <= size.width { hill.addLine(to: CGPoint(x: x, y: horizonY - 4 + sin(x / 70) * 6 + sin(x / 23) * 2)); x += 10 }
        hill.addLine(to: CGPoint(x: size.width, y: size.height)); hill.addLine(to: CGPoint(x: 0, y: size.height)); hill.closeSubpath()
        g.fill(hill, with: .color(.black))
        // left scrim for text
        g.fill(Path(rect), with: .linearGradient(Gradient(colors: [.black.opacity(0.4), .clear]), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.55, y: 0)))
    }
}
