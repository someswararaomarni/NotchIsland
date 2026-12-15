import SwiftUI

/// AI agents, design A4 "Aurora" with full details: live sessions, plan limits, usage, projects, approvals.
struct AIPage: View {
    @ObservedObject var u = AIUsage.shared
    @ObservedObject var plan = PlanLimits.shared
    @ObservedObject var codex = CodexLimits.shared
    @ObservedObject var agy = AntigravityLimits.shared
    @AppStorage("limitsProvider") private var limitsProvider = "claude"
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var log = ApprovalLog.shared
    private let claude = Color(red: 0.85, green: 0.47, blue: 0.34)

    private var sessions: [LiveActivity] {
        live.activities.filter { $0.kind == .agent && !$0.finished }
            .sorted { ($0.needsInput ? 0 : 1, $0.started ?? .distantPast) < ($1.needsInput ? 0 : 1, $1.started ?? .distantPast) }
    }
    private var anyWorking: Bool { !sessions.isEmpty }
    private var anyWaiting: Bool { sessions.contains { $0.needsInput } }

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                Canvas { g, size in Aurora.draw(&g, size, ctx.date.timeIntervalSinceReferenceDate,
                                                energy: anyWaiting ? 1.4 : (anyWorking ? 1 : 0.35),
                                                hasCodex: sessions.contains { $0.id.hasPrefix("codex") || $0.id.hasPrefix("agy-") }) }
            }
            .bleedIntoIsland()

            HStack(alignment: .top, spacing: 10) {
                sessionsCard
                VStack(spacing: 10) {
                    limitsCard
                    usageCard
                    projectsCard
                }
                .frame(width: 262)
            }
            .foregroundStyle(.white)
        }
        .onAppear {
            u.watch(); plan.watch()
            if let top = sessions.first {
                let target = top.id.hasPrefix("agy-") ? "antigravity" : (top.id.hasPrefix("codex") ? "codex" : "claude")
                if providers.contains(target) { limitsProvider = target }
            }
        }
        .onDisappear { u.unwatch(); plan.unwatch() }
    }

    // MARK: Sessions

    private var sessionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                cap("Live sessions")
                Spacer()
                let today = log.entries.filter { Calendar.current.isDateInToday($0.date) }
                if !today.isEmpty {
                    cap("Approvals today · \(today.filter { $0.text.hasPrefix("Allowed") || $0.text.hasPrefix("Always") }.count) ✓ \(today.filter { $0.text.hasPrefix("Denied") || $0.text.hasPrefix("Sent back") }.count) ✕")
                }
            }
            .padding(.bottom, 4)
            if sessions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer()
                    Text("No agents running").font(.system(size: 15, weight: .semibold))
                    Text("Start Claude Code, Codex, or Antigravity and it shows up here, live.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                }
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(sessions.prefix(4).enumerated()), id: \.element.id) { i, a in
                            if i > 0 { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5) }
                            SessionRow(a: a)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if let last = log.entries.first {
                (Text("Last: ").foregroundColor(.white.opacity(0.45)) + Text(last.text).foregroundColor(.white.opacity(0.7))
                 + Text(" · " + last.date.formatted(.relative(presentation: .named))).foregroundColor(.white.opacity(0.45)))
                    .font(.system(size: 10.5)).lineLimit(1)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AuroraCard())
    }

    // MARK: Limits

    private var providers: [String] {
        var list = ["claude"]
        if codex.available || u.codexSnap.weekTokens > 0 { list.append("codex") }
        if agy.available || u.agySnap.weekTokens > 0 { list.append("antigravity") }
        return list
    }

    private var activeProvider: String {
        if providers.contains(limitsProvider) { return limitsProvider }
        return providers.first ?? "claude"
    }

    private var providerAccent: Color {
        switch activeProvider {
        case "codex": return .white
        case "antigravity": return Tint.antigravity
        default: return claude
        }
    }

    private func providerLabel(_ p: String) -> String {
        switch p {
        case "codex": return "Codex"
        case "antigravity": return "AGY"
        default: return "Claude"
        }
    }

    private var limitsCard: some View {
        HStack(spacing: 8) {
            limitsBody
            if providers.count > 1 {
                Button {
                    Haptics.tick()
                    let idx = providers.firstIndex(of: activeProvider) ?? 0
                    let next = providers[(idx + 1) % providers.count]
                    withAnimation(Motion.content) { limitsProvider = next }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 8, weight: .bold))
                        Text(providerLabel(activeProvider)).font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Showing \(providerLabel(activeProvider)) limits: click to switch")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AuroraCard())
    }

    @ViewBuilder private var limitsBody: some View {
        HStack(spacing: 10) {
            if activeProvider == "antigravity", agy.available {
                if let p = agy.primary {
                    limit(.init(percent: p.percent, resetsAt: p.resetsAt), p.label, Tint.antigravity)
                }
                if let s = agy.secondary {
                    limit(.init(percent: s.percent, resetsAt: s.resetsAt), s.label, .white)
                } else if agy.primary == nil {
                    VStack(alignment: .leading, spacing: 1) {
                        cap(agy.planName ?? "Antigravity")
                        if let c = agy.promptCredits {
                            Text("\(c) prompt credits").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }
            } else if activeProvider == "codex", codex.available {
                if let p = codex.primary { limit(.init(percent: p.percent, resetsAt: p.resetsAt), CodexLimits.name(p), .white) }
                if let s = codex.secondary { limit(.init(percent: s.percent, resetsAt: s.resetsAt), CodexLimits.name(s), .white) }
                if codex.secondary == nil { Spacer(minLength: 0) }
            } else if plan.enabled, plan.five != nil || plan.seven != nil {
                limit(plan.five, "5 hours", claude)
                limit(plan.seven, "Week", .white)
            } else if plan.enabled {
                VStack(alignment: .leading, spacing: 1) {
                    cap("Plan limits")
                    Text(planStatus).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                }
                Spacer()
                if plan.state != .loading { Button("Retry") { plan.refresh(force: true) }.buttonStyle(HorizonButton()) }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    cap("Plan limits")
                    Text("See how much of your plan is left").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Button("Show") { plan.enabled = true }.buttonStyle(HorizonButton())
            }
        }
    }

    static func shortReset(_ d: Date?) -> String {
        guard let d else { return "" }
        let m = Int(d.timeIntervalSinceNow / 60)
        if m <= 0 { return "resetting" }
        if m < 60 { return "\(m)m" }
        if m < 1440 { return "\(m / 60)h \(m % 60)m" }
        return "\(m / 1440)d \((m % 1440) / 60)h"
    }

    private func limit(_ w: PlanLimits.Window?, _ title: String, _ c: Color) -> some View {
        let p = (w?.percent ?? 0) / 100
        return HStack(spacing: 6) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 3.5)
                Circle().trim(from: 0, to: p).stroke(c, style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(w.map { "\(Int($0.percent.rounded()))%" } ?? "–").font(.system(size: 9.5, weight: .semibold)).monospacedDigit()
            }
            .frame(width: 34, height: 34)
            .modifier(NearLimitPulse(on: (w?.percent ?? 0) >= 90, color: c))
            VStack(alignment: .leading, spacing: 1) {
                cap(title).lineLimit(1).minimumScaleFactor(0.7)
                Text(Self.shortReset(w?.resetsAt)).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.white.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Usage

    private var usageCard: some View {
        let s = u.snapshot(for: activeProvider)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                cap("Usage")
                Spacer()
                Text([s.model.map(AIPageClassic.prettyModel), s.windowMessages > 0 ? "\(s.windowMessages) messages" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            }
            if !u.loaded {
                Text("Reading your \(providerLabel(activeProvider)) sessions…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).frame(height: 21)
            } else {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                (Text(tok(s.todayTokens)).font(.system(size: 17, weight: .semibold)) + Text(" today").font(.system(size: 10.5)).foregroundColor(.white.opacity(0.6))).monospacedDigit()
                (Text(tok(s.weekTokens)).font(.system(size: 17, weight: .semibold)) + Text(" this week").font(.system(size: 10.5)).foregroundColor(.white.opacity(0.6))).monospacedDigit()
            }
            }
            let mx = max(1, s.perDay.max() ?? 1)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(s.perDay.enumerated()), id: \.offset) { i, v in
                    RoundedRectangle(cornerRadius: 2).fill(i == s.perDay.count - 1 ? providerAccent : .white.opacity(0.25))
                        .frame(height: max(2, 24 * CGFloat(v) / CGFloat(mx)))
                }
            }
            .frame(height: 24, alignment: .bottom)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AuroraCard())
    }

    // MARK: Projects

    private var projectsCard: some View {
        let ps = Array(u.snapshot(for: activeProvider).topProjects.prefix(3))
        let mx = max(1, ps.first?.1 ?? 1)
        return VStack(alignment: .leading, spacing: 4) {
            cap(activeProvider == "antigravity" ? "Top sessions this week" : "Top projects this week")
            if ps.isEmpty { Text(u.loaded ? "Nothing yet" : "…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)) }
            ForEach(Array(ps.enumerated()), id: \.offset) { i, p in
                HStack(spacing: 8) {
                    Text(p.0).font(.system(size: 11)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.1))
                            Capsule().fill(i == 0 ? providerAccent : .white.opacity(0.75 - Double(i) * 0.2)).frame(width: g.size.width * CGFloat(p.1) / CGFloat(mx))
                        }
                    }
                    .frame(width: 56, height: 4)
                    Text(tok(p.1)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.65)).monospacedDigit().frame(width: 38, alignment: .trailing)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AuroraCard())
    }

    private var planStatus: String {
        switch plan.state {
        case .noCLILogin: return "Needs Claude Code in Terminal: run claude, then /login. The desktop app keeps its login private."
        case .needsLogin: return "Your Claude Code login expired: run claude in Terminal once to refresh it."
        case .noAccess: return "Allow NotchIsland to read Claude's login in Keychain."
        case .failed(let m): return "Couldn't read limits: \(m)"
        default: return "Reading plan limits…"
        }
    }

    private func cap(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 8.5, weight: .semibold)).tracking(1.1).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
    }

    private func tok(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return "\(n / 1_000)K" }
        return "\(n)"
    }
}

/// One live agent session with everything we know about it.
private struct SessionRow: View {
    let a: LiveActivity
    private var isCodex: Bool { a.id.hasPrefix("codex") }
    private var isAgy: Bool { a.id.hasPrefix("agy-") }
    private var accent: Color { isAgy ? Tint.antigravity : (isCodex ? .white : Color(red: 0.85, green: 0.47, blue: 0.34)) }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let img = AppIcons.agentIcon(for: a) { Image(nsImage: img).resizable() }
                    else { Image(systemName: a.icon).font(.system(size: 12, weight: .semibold)).frame(width: 26, height: 26).background(accent.opacity(0.3)) }
                }
                .frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                if let h = AppIcons.hostIcon(for: a) {
                    Image(nsImage: h).resizable().frame(width: 13, height: 13).offset(x: 4, y: 4)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(project).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if let host = hostName { Text("· " + host).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1) }
                }
                if a.needsInput {
                    Text(a.detail.map { "Wants to run " + $0 } ?? (a.subtitle.isEmpty ? "Waiting for you" : a.subtitle))
                        .font(.system(size: 11)).foregroundStyle(Color(red: 1, green: 0.82, blue: 0.55)).lineLimit(1)
                    if a.permissionPending {
                        HStack(spacing: 5) {
                            chip("Allow", solid: true) { ActivityCenter.shared.answer(a.id, .allow) }
                            chip("Deny") { ActivityCenter.shared.answer(a.id, .deny(nil)) }
                            chip("Open") { open() }
                        }
                        .padding(.top, 3)
                    }
                } else {
                    Text(a.subtitle.isEmpty ? "Working" : a.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                    if !a.steps.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(Array(a.steps.suffix(8).enumerated()), id: \.offset) { _, s in
                                Capsule().fill(s.state == .done ? accent : accent.opacity(0.4)).frame(height: 3)
                            }
                        }
                        .frame(maxWidth: 160).padding(.top, 2)
                    }
                    if let p = a.prompt, !p.isEmpty {
                        Text("“\(p)”").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(a.needsInput ? "Needs you" : "Working")
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 1.5)
                    .background(Capsule().fill((a.needsInput ? Color.orange : accent).opacity(0.22)))
                    .foregroundStyle(a.needsInput ? Color(red: 1, green: 0.77, blue: 0.42) : (isAgy ? Color(red: 0.65, green: 0.80, blue: 1.0) : (isCodex ? .white : Color(red: 1, green: 0.69, blue: 0.54))))
                if let s = a.started {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(elapsed(s)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.65)).monospacedDigit()
                    }
                }
                if a.toolCount > 0 { Text(a.toolCount == 1 ? "1 step" : "\(a.toolCount) steps").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)) }
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture { open() }
    }

    private var project: String { a.title.isEmpty ? (isAgy ? "Antigravity" : (isCodex ? "Codex" : "Claude")) : a.title }
    private var hostName: String? {
        guard let b = a.appBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    private func open() {
        if let b = a.appBundleID, let app = NSRunningApplication.runningApplications(withBundleIdentifier: b).first { app.activate() }
    }
    private func elapsed(_ s: Date) -> String {
        let t = Int(Date().timeIntervalSince(s)); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
    private func chip(_ t: String, solid: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(solid ? .black : .white)
                .padding(.horizontal, 9).frame(height: 20)
                .background(Capsule().fill(solid ? Color.white : Color.white.opacity(0.14)))
        }.buttonStyle(.plain)
    }
}

/// Soft ribbons of light: amber for Claude, blue-white for Codex. Energy = how busy the agents are.
enum Aurora {
    static func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double, energy: Double, hasCodex: Bool) {
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.01, green: 0.02, blue: 0.04)))
        var lg = g
        lg.blendMode = .plusLighter
        func ribbon(_ r: Double, _ gr: Double, _ b: Double, base: CGFloat, amp: CGFloat, speed: Double, alpha: Double) {
            for k in 0..<22 {
                var p = Path()
                var x: CGFloat = 0
                while x <= size.width {
                    let y = base + CGFloat(sin(Double(x) / 90 + t * speed + Double(k) * 0.05)) * amp
                        + CGFloat(sin(Double(x) / 37 - t * speed * 1.3)) * amp * 0.35 - CGFloat(k) * 2.4
                    if x == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    x += 8
                }
                lg.stroke(p, with: .color(Color(red: r, green: gr, blue: b).opacity(alpha * (1 - Double(k) / 22))), lineWidth: 3)
            }
        }
        ribbon(1, 0.63, 0.31, base: size.height * 0.62, amp: 26 * CGFloat(0.6 + 0.4 * energy), speed: 0.4 + 0.8 * energy, alpha: 0.05 + 0.07 * energy)
        ribbon(0.59, 0.76, 1, base: size.height * 0.8, amp: 14, speed: hasCodex ? 0.9 : 0.35, alpha: hasCodex ? 0.09 : 0.045)
    }
}

/// Lighter glass than FrostCard so the aurora glows through.
private struct AuroraCard: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(red: 0.04, green: 0.05, blue: 0.09).opacity(0.42))
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.ultraThinMaterial).opacity(0.35))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }
}


/// The limit ring breathes once usage passes 90%.
private struct NearLimitPulse: ViewModifier {
    let on: Bool
    let color: Color
    @State private var up = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(on && up ? 1.06 : 1)
            .shadow(color: color.opacity(on ? (up ? 0.8 : 0.25) : 0), radius: on ? (up ? 10 : 4) : 0)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { up = true } }
    }
}
