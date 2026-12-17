import EventKit
import SwiftUI

// MARK: - Routes and sizes

/// What the open island shows.
enum Route: Equatable {
    case now            // the song or the most important running task
    case hub            // all tools as live tiles
    case detail(Page)   // one tool, full size
}

/// The island's open size depends on what it shows (the shape morphs between them).
enum LivingLayout {
    static func size(route: Route, now: NowContent?) -> CGSize {
        var s = baseSize(route: route, now: now)
        if route == .now, now != nil, NowStack.items.count > 1 { s.height += 16 }   // room for the stack dots
        return s
    }
    static func baseSize(route: Route, now: NowContent?) -> CGSize {
        switch route {
        case .now:
            switch now {
            case .activity(let a):
                if a.id == "vault-add" { return CGSize(width: 680, height: 160) }
                if a.kind == .download || a.id == "power" { return CGSize(width: 680, height: 184) }
                if a.permissionPending, let ap = a.approval {
                    return CGSize(width: 680, height: ap.kind == .command ? 236 : 292)
                }
                if a.kind == .agent { return CGSize(width: 680, height: 236) }
                return a.permissionPending || a.detail != nil || !a.steps.isEmpty ? CGSize(width: 680, height: 200) : CGSize(width: 680, height: 178)
            case .music: return CGSize(width: 680, height: LyricsStore.shared.showing ? 300 : 210)
            case nil: return Updater.shared.available == nil ? hubSize : CGSize(width: hubSize.width, height: hubSize.height + 34)
            }
        case .hub: return Updater.shared.available == nil ? hubSize : CGSize(width: hubSize.width, height: hubSize.height + 34)
        case .detail(.music): return CGSize(width: 680, height: LyricsStore.shared.showing ? 300 : 210)
        case .detail(.focus): return CGSize(width: 680, height: 226)
        case .detail(.system): return CGSize(width: 680, height: 252)
        case .detail(.ai): return CGSize(width: 680, height: 300)
        case .detail(.calendar): return CGSize(width: 680, height: 296)
        case .detail(.clipboard): return CGSize(width: 680, height: 262)
        case .detail(.notifications): return CGSize(width: 680, height: 290)
        case .detail(.screenshots): return CGSize(width: 680, height: UserDefaults.standard.bool(forKey: "captureKind") ? 268 : 250)
        case .detail(.controls) where ControlsNav.shared.settings: return CGSize(width: 680, height: 296)
        case .detail(.controls): return CGSize(width: 680, height: 214 + CGFloat(Swift.max(0, DisplayController.shared.screens.count - 1)) * 42)
        case .detail: return CGSize(width: 680, height: 280)
        }
    }
    static let hubSize = CGSize(width: 680, height: 254)
    static let max = CGSize(width: 680, height: 300)
}

enum NowContent: Equatable {
    case activity(LiveActivity)
    case music
}

extension IslandState {
    /// The "Now" content: focused or most important unfinished activity, else playing music.
    func nowContent(live: ActivityCenter, music: MusicController) -> NowContent? {
        if let urgent = live.sorted.first(where: { $0.needsInput && !$0.finished }) {
            if let id = focusedActivity, id == urgent.id { return .activity(urgent) }
            if let id = focusedActivity, let cur = live.activities.first(where: { $0.id == id }), cur.needsInput { return .activity(cur) }
            return .activity(urgent)
        }
        if focusedActivity == "__music", !music.title.isEmpty { return .music }
        if let id = focusedActivity, let a = live.activities.first(where: { $0.id == id }) { return .activity(a) }
        if let a = live.top, !a.finished { return .activity(a) }
        if !music.title.isEmpty { return .music }
        if let a = live.top { return .activity(a) }   // recently finished
        return nil
    }
}

// MARK: - Open island

struct LivingExpanded: View {
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var music = MusicController.shared
    var artNS: Namespace.ID
    @State private var appeared = false

    private var now: NowContent? { state.nowContent(live: live, music: music) }
    private var route: Route { state.route == .now && now == nil ? .hub : state.route }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(notchWidth: notchWidth, route: route, hasNow: now != nil)
                .frame(height: notchHeight)
            Group {
                switch route {
                case .now:
                    switch now {
                    case .activity(let a):
                        StackedNow(current: a.id) {
                            if a.id == "vault-add" { VaultAddCard(activity: a) { go(.detail(.vault)) } }
                            else if a.kind == .download { DownloadCard(activity: a) { go(.hub) } }
                            else if a.id == "power" { PowerCard(activity: a, onSystem: { go(.detail(.system)) }) { go(.hub) } }
                            else if a.permissionPending, a.approval != nil { ApprovalCard(activity: a) }
                            else if a.kind == .agent { AgentCard(activity: a) }
                            else if a.id.hasPrefix(CalendarStore.reminderPrefix), let e = CalendarStore.shared.event(forActivity: a.id) { MeetingCard(activity: a, event: e) }
                            else { ActivityCard(activity: a) { go(.hub) } }
                        }
                    case .music: StackedNow(current: "music") { NowMusic(artNS: artNS, showDetails: true) }
                    case nil: Hub(go: go)
                    }
                case .hub: Hub(go: go)
                case .detail(.allTools): AllToolsPage(go: go)
                case .detail(let p): DetailPage(page: p)
                }
            }
            .id(routeKey)
            .transition(routeTransition)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(appeared ? 1 : 0)
            .blur(radius: appeared ? 0 : 6)
            .offset(y: appeared ? 0 : -8)
        }
        .onAppear {
            withAnimation(Motion.content.delay(0.12)) { appeared = true }   // content after the shape lands
        }
        .onChange(of: state.nav?.1) { _, _ in
            guard let n = state.nav?.0 else { return }
            switch n {
            case .step(let d) where route == .now && NowStack.items.count > 1 && abs(d) == 2:
                NowStack.cycle(d > 0 ? 1 : -1, state: state)
            case .step(let d):
                if d > 0 { go(route == .hub ? (now != nil ? .now : .hub) : .hub) } else { go(now != nil ? .now : .hub) }
            case .jump(let i):
                let tiles = HubConfig.shared.visible
                if tiles.indices.contains(i) { go(.detail(tiles[i])) }
            }
        }
    }

    /// Detail pages grow out of the tile that opened them and shrink into it again.
    private var routeTransition: AnyTransition {
        if case .detail = route {
            let a = GrowOrigin.anchor
            return .asymmetric(insertion: .scale(scale: 0.25, anchor: a).combined(with: .opacity),
                               removal: .scale(scale: 0.25, anchor: a).combined(with: .opacity))
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)).combined(with: .offset(y: -6)),
            removal: .opacity.animation(.easeOut(duration: 0.12)))
    }

    private var routeKey: String {
        switch route {
        case .now: return "now-" + (now.map { if case .activity(let a) = $0 { return a.id } else { return "music" } } ?? "")
        case .hub: return "hub"
        case .detail(let p): return "detail-\(p.name)"
        }
    }

    private func go(_ r: Route) {
        guard r != state.route else { return }
        Haptics.tick()
        withAnimation(Motion.morph) { state.route = r }
    }
}

/// The strip beside the notch: what's showing on the left, navigation on the right.
struct TopBar: View {
    var notchWidth: CGFloat
    var route: Route
    var hasNow: Bool
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var music = MusicController.shared

    private var liveBadge: (text: String, color: Color)? {
        if let a = live.top, !a.finished {
            return (a.title.components(separatedBy: " ").first ?? a.title, a.needsInput ? Theme.orange : a.color)
        }
        if music.playing { return (music.app.isEmpty ? "Playing" : music.app, Tint.shared.color) }
        return nil
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if case .detail = route {
                    Button { withAnimation(Motion.morph) { state.route = .hub }; Haptics.tick() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .accessibilityLabel("Back")
                }
                Text(title).font(Theme.lg()).kerning(-0.3).foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
                if live.activities.count > 1, route == .now {
                    Text("+\(live.activities.count - 1)").font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill(.white.opacity(0.12)))
                }
                if route == .hub, let badge = liveBadge {
                    Button { Haptics.tick(); withAnimation(Motion.morph) { state.route = .now } } label: {
                        HStack(spacing: 5) {
                            PulseDot(color: badge.color)
                            Text(badge.text).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                        }
                        .padding(.horizontal, 8).frame(height: 20)
                        .background(Capsule().fill(badge.color.opacity(0.15)))
                        .overlay(Capsule().strokeBorder(badge.color.opacity(0.35), lineWidth: 0.5))
                        .foregroundStyle(Theme.ink)
                    }
                    .buttonStyle(PressableStyle())
                    .help("Jump to Now")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)

            Spacer().frame(width: notchWidth + 12)

            HStack(spacing: 6) {
                if route != .hub {
                    Button { withAnimation(Motion.morph) { state.route = .hub }; Haptics.tick() } label: {
                        Image(systemName: "square.grid.2x2.fill").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .help("Hub")
                }
                if route == .hub && hasNow {
                    Button { withAnimation(Motion.morph) { state.route = .now }; Haptics.tick() } label: {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .help("Now")
                }
                if !(route == .detail(.controls) && ControlsNav.shared.settings) {
                    Button {
                        Haptics.tick()
                        ControlsNav.shared.settings = true
                        withAnimation(Motion.morph) { state.route = .detail(.controls) }
                    } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(PlainIconStyle())
                    .help("Settings")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .contextMenu {
                Button("Settings…") { ControlsNav.shared.settings = true; withAnimation(Motion.morph) { state.route = .detail(.controls) } }
                Divider()
                Button("Quit NotchIsland") { NSApp.terminate(nil) }
            }
            .padding(.trailing, 16)
        }
    }

    private var title: String {
        switch route {
        case .now: return "Now"
        case .hub: return "NotchIsland"
        case .detail(let p): return p.name
        }
    }
}

/// Icon-only button: no box, just a soft circle on hover/press.
struct PlainIconStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 0.85))
            .frame(width: 26, height: 26)
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.2 : (hover ? 0.12 : 0))))
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .onHover { hover = $0 }
            .contentShape(Circle())
    }
}

// MARK: - Now: AI agent (design A)

struct AgentCard: View {
    let activity: LiveActivity
    @ObservedObject private var tint = Tint.shared
    @ObservedObject private var usage = AIUsage.shared

    private var accent: Color { activity.color }
    private var state: (String, Color, Bool) {   // label, colour, animate
        if activity.needsInput { return ("Needs you", Theme.orange, true) }
        if activity.finished { return (activity.detail == "Stopped" ? "Stopped" : "Done", activity.detail == "Stopped" ? Theme.red : Theme.green, false) }
        return ("Working", accent, true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // The prompt is the headline; what it's doing right now sits under it.
            Text(headline)
                .font(.system(size: 18 * Appearance.shared.textScale, weight: .semibold)).lineLimit(1)
                .foregroundStyle(state.2 && !activity.needsInput ? Theme.ink.opacity(0.62) : Theme.ink)
                .modifier(Shimmer(on: state.2 && !activity.needsInput))
                .padding(.top, 16)
            if activity.needsInput, let d = activity.detail {
                Label(d, systemImage: "bell.badge.fill").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.orange).lineLimit(2)
                    .padding(.top, 7)
            } else {
                nowLine.padding(.top, 7)
                trail.padding(.top, 14)
            }
            Spacer(minLength: 0)
            footer
        }
        // A1 + ambient glow: a soft light in the state's colour breathes behind the card.
        .background(alignment: .topLeading) { AmbientGlow(color: state.1, breathing: state.2) }
    }

    private var headline: String {
        if let p = activity.prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty { return p }
        return activity.finished ? (state.0 == "Done" ? "All done" : "Stopped") : "Working…"
    }

    /// What it's doing right now: a small line with a spinner under the prompt.
    private var nowLine: some View {
        let cur = activity.steps.last { $0.state == .current } ?? (activity.finished ? nil : activity.steps.last)
        let text = activity.finished ? (state.0 == "Done" ? "Finished" : "Stopped")
            : cur.map { Self.doing($0.text) } ?? "Thinking…"
        return HStack(spacing: 7) {
            if activity.finished {
                Image(systemName: state.0 == "Done" ? "checkmark.circle.fill" : "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(state.1)
            } else {
                ProgressView().controlSize(.mini).tint(state.1)
            }
            Text(text).font(.system(size: 12.5 * Appearance.shared.textScale, weight: .medium)).foregroundStyle(Theme.ink2).lineLimit(1)
                .id(text)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: text)
    }

    /// Earlier steps as a quiet row of chips.
    private var trail: some View {
        let done = activity.steps.filter { $0.state == .done }
        return HStack(spacing: 6) {
            ForEach(Array(done.suffix(2).reversed()), id: \.id) { st in
                HStack(spacing: 4) {
                    Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Theme.green)
                    Text(Self.did(st.text)).lineLimit(1)
                }
                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.ink2)
                .padding(.horizontal, 8).frame(height: 21)
                .background(Capsule().fill(Color.white.opacity(0.07)))
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
            if done.count > 2 {
                Text("+\(done.count - 2) earlier").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.ink3)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: done.map(\.id))
    }

    /// "Write Foo.swift" → "Writing Foo.swift", "Bash: npm test" → "Running npm test".
    static func doing(_ s: String) -> String { verb(s, ing: true) }
    static func did(_ s: String) -> String { verb(s, ing: false) }
    /// "cd ~/x && ./scripts/build.sh --fast" → "build.sh", "python3 - <<'E'" → "a python3 script", "git commit -m …" → "git commit".
    static func shortCommand(_ c: String) -> String {
        var cmd = c
        if let r = cmd.range(of: "&& ", options: .backwards) { cmd = String(cmd[r.upperBound...]) }
        if let r = cmd.range(of: "; ", options: .backwards) { cmd = String(cmd[r.upperBound...]) }
        if let r = cmd.range(of: " |") { cmd = String(cmd[..<r.lowerBound]) }
        let parts = cmd.split(separator: " ").map(String.init).filter { !$0.contains("=") || $0.hasPrefix("-") }
        guard let first = parts.first else { return c }
        let prog = URL(fileURLWithPath: first).lastPathComponent
        if cmd.contains("<<") || parts.dropFirst().first == "-" { return "a \(prog) script" }
        if let second = parts.dropFirst().first, !second.hasPrefix("-"), !second.contains("/"), second.count < 20,
           ["git", "npm", "pnpm", "yarn", "swift", "cargo", "go", "docker", "brew", "xcodebuild", "gh", "make"].contains(prog) {
            return "\(prog) \(second)"
        }
        return prog
    }

    private static func verb(_ s: String, ing: Bool) -> String {
        let map: [(String, String, String)] = [("Run:", "Running", "Ran"), ("Bash:", "Running", "Ran"), ("Bash", "Running", "Ran"), ("MultiEdit", "Editing", "Edited"), ("Edit", "Editing", "Edited"),
            ("Write", "Writing", "Wrote"), ("Read", "Reading", "Read"), ("Grep", "Searching", "Searched"), ("Glob", "Finding", "Found"),
            ("WebFetch", "Reading", "Read"), ("WebSearch", "Searching the web for", "Searched"), ("Task", "Delegating", "Delegated"), ("Agent", "Delegating", "Delegated")]
        for (k, a, b) in map where s.hasPrefix(k) {
            var rest = String(s.dropFirst(k.count)).trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix(":") { rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if k.hasPrefix("Bash") || k == "Run:" { rest = shortCommand(rest) }
            return rest.isEmpty ? (ing ? a : b) : "\(ing ? a : b) \(rest)"
        }
        return s
    }

    private var header: some View {
        HStack(spacing: 9) {
            ZStack {
                if let icon = AppIcons.agentIcon(for: activity) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                else { Image(systemName: activity.icon).foregroundStyle(accent) }
            }
            .frame(width: 32, height: 32)
            .background(GlassTile(tint: accent, radius: 8))
            .overlay(alignment: .bottomTrailing) {
                if let host = AppIcons.hostIcon(for: activity) {
                    Image(nsImage: host).resizable().frame(width: 14, height: 14).offset(x: 4, y: 4)
                        .help("Running in \(FileManager.default.displayName(atPath: NSWorkspace.shared.urlForApplication(withBundleIdentifier: activity.appBundleID ?? "")?.path ?? "").replacingOccurrences(of: ".app", with: ""))")
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                (Text(activity.title).foregroundStyle(Theme.ink) + Text("  ·  \(activity.subtitle)").foregroundStyle(Theme.ink2))
                    .font(.system(size: 15 * Appearance.shared.textScale, weight: .bold)).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(summary).font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1).monospacedDigit()
                }
            }
            Spacer()
            HStack(spacing: 6) {
                if state.2 { PulseDot(color: state.1) } else { Image(systemName: activity.finished && state.0 == "Done" ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(state.1) }
                Text(state.0).font(.system(size: 11.5, weight: .bold)).foregroundStyle(state.1)
            }
        }
    }

    private var summary: String {
        let tools = activity.steps.count
        var parts: [String] = []
        if let s = activity.started {
            let t = Int((activity.finished ? activity.updated : Date()).timeIntervalSince(s))
            parts.append(t >= 60 ? "\(t / 60)m \(t % 60)s" : "\(t)s")
        }
        if activity.toolCount > 0 { parts.append("\(activity.toolCount) tool\(activity.toolCount == 1 ? "" : "s")") } else if tools > 0 { parts.append("\(tools) steps") }
        if activity.finished { parts.append("finished \(Relative.ago(activity.updated)) ago".replacingOccurrences(of: "now ago", with: "just now")) }
        return parts.joined(separator: " · ")
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(activity.steps.suffix(3).enumerated()), id: \.element.id) { _, st in
                HStack(spacing: 9) {
                    ZStack {
                        Circle().fill(st.state == .current ? accent.opacity(0.22) : Color.white.opacity(0.06)).frame(width: 22, height: 22)
                        Image(systemName: Self.icon(for: st.text)).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(st.state == .current ? accent : Theme.ink2)
                    }
                    Text(st.text).font(.system(size: 12, weight: st.state == .current ? .semibold : .regular, design: st.text.hasPrefix("Bash") ? .monospaced : .default))
                        .foregroundStyle(st.state == .current ? Theme.ink : Theme.ink2).lineLimit(1)
                    Spacer(minLength: 4)
                    if st.state == .current { ProgressView().controlSize(.mini) }
                    else if st.state == .done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.green) }
                }
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
            }
            if activity.steps.isEmpty {
                HStack(spacing: 8) { ProgressView().controlSize(.mini); Text("Thinking…").font(.system(size: 12)).foregroundStyle(Theme.ink2) }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: activity.steps.map(\.id))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if activity.needsInput, let detail = activity.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.58))
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                if let b = activity.appBundleID {
                    Button { AppIcons.activate(b) } label: {
                        Text(activity.needsInput ? (activity.id.hasPrefix("agy-") ? "Open in Antigravity" : "Answer in terminal") : "Open")
                    }
                    .buttonStyle(GlowPill(color: activity.needsInput ? Theme.orange : state.1))
                }
                Button { ActivityCenter.shared.remove(activity.id) } label: { Text("Dismiss") }
                    .buttonStyle(A1Pill(fill: Color.white.opacity(0.07), ink: Theme.ink.opacity(0.8)))
                Spacer()
                Group {
                    if activity.id.hasPrefix("agy-"), let p = AntigravityLimits.shared.primary {
                        Text("\(Int(p.percent.rounded()))% of \(p.label)" + (p.resetsAt.map { " · resets \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
                            .foregroundStyle(p.percent >= 90 ? PlanLimits.color(p.percent) : Theme.ink3)
                    } else if activity.id.hasPrefix("codex"), let p = CodexLimits.shared.primary {
                        Text("\(Int(p.percent.rounded()))% of \(CodexLimits.name(p))" + (p.resetsAt.map { " · resets \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
                            .foregroundStyle(p.percent >= 90 ? PlanLimits.color(p.percent) : Theme.ink3)
                    } else if let f = PlanLimits.shared.five {
                        Text("\(Int(f.percent.rounded()))% of 5h limit" + (f.resetsAt.map { " · resets \($0.formatted(date: .omitted, time: .shortened))" } ?? ""))
                            .foregroundStyle(f.percent >= 90 ? PlanLimits.color(f.percent) : Theme.ink3)
                    } else if let r = usage.snap.resetsAt {
                        Text("\(AIUsage.fmt(usage.snap.windowTokens)) this window · resets \(r.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(Theme.ink3)
                    }
                }
                .font(.system(size: 11)).lineLimit(1)
            }
        }
        .onAppear { usage.watch() }
        .onDisappear { usage.unwatch() }
    }

    static func icon(for step: String) -> String {
        let s = step.lowercased()
        if s.hasPrefix("bash") { return "terminal" }
        if s.hasPrefix("edit") || s.hasPrefix("multiedit") || s.hasPrefix("write") { return "pencil" }
        if s.hasPrefix("read") { return "doc.text" }
        if s.hasPrefix("grep") || s.hasPrefix("glob") { return "magnifyingglass" }
        if s.hasPrefix("web") { return "globe" }
        if s.hasPrefix("task") || s.hasPrefix("agent") { return "person.2" }
        return "sparkle"
    }
}

/// A1 buttons: small, quiet pills with no icons.
struct A1Pill: ButtonStyle {
    var fill: Color
    var ink: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ink)
            .padding(.horizontal, 13).frame(height: 26)
            .background(Capsule().fill(fill))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .contentShape(Capsule())
    }
}

/// B3: a gradient pill in the status colour with a soft glow under it.
struct GlowPill: ButtonStyle {
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Color(red: 0.16, green: 0.07, blue: 0.02))
            .padding(.horizontal, 14).frame(height: 26)
            .background(
                Capsule().fill(color)
                    .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
            )
            .shadow(color: color.opacity(configuration.isPressed ? 0.2 : 0.45), radius: 9, y: 4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// A soft light behind the agent card that breathes while it works.
struct AmbientGlow: View {
    let color: Color
    let breathing: Bool
    @State private var up = false
    var body: some View {
        Ellipse().fill(color)
            .frame(width: 400, height: 260)
            .blur(radius: 70)
            .opacity(breathing ? (up ? 0.34 : 0.18) : 0.16)
            .offset(x: -110, y: 20)
            .animation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true), value: up)
            .animation(.easeInOut(duration: 0.8), value: color)
            .onAppear { up = true }
            .allowsHitTesting(false)
    }
}

/// A light band sweeping across text.
struct Shimmer: ViewModifier {
    var on: Bool
    @State private var x: CGFloat = -1
    func body(content: Content) -> some View {
        content.overlay {
            if on {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 90)
                        .offset(x: x * (g.size.width + 70) - 70)
                }
                .mask(content)
                .onAppear { withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { x = 1 } }
            }
        }
    }
}

// MARK: - Now: music

struct NowMusic: View {
    var artNS: Namespace.ID
    var showDetails = false
    @ObservedObject var music = MusicController.shared
    @ObservedObject private var lyrics = LyricsStore.shared
    @ObservedObject private var swipe = TrackSwipe.shared
    @ObservedObject private var tint = Tint.shared

    var body: some View {
        Group {
            if lyrics.showing { lyricsMode.transition(.opacity.combined(with: .scale(scale: 0.97))) }
            else { player.transition(.opacity) }
        }
        .animation(Motion.morph, value: lyrics.showing)
        .onAppear { if lyrics.showing { lyrics.load(title: music.title, artist: music.artist, duration: music.duration) } }
        .onChange(of: music.title) { _, _ in if lyrics.showing { lyrics.load(title: music.title, artist: music.artist, duration: music.duration) } }
        .onChange(of: lyrics.showing) { _, on in if on { lyrics.load(title: music.title, artist: music.artist, duration: music.duration) } }
        // Design C backdrop: the cover, blurred across the whole island.
        .background(alignment: .leading) {
            if let url = music.artworkURL {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
                    .frame(width: 760, height: 320)
                    .blur(radius: 50)
                    .saturation(1.3)
                    .opacity(0.55)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.22), .init(color: .black, location: 0.55)], startPoint: .top, endPoint: .bottom))
                    .offset(x: -40, y: -40)
                    .allowsHitTesting(false)
            }
        }
    }

    private var player: some View {
        HStack(alignment: .top, spacing: 16) {
            Artwork(url: music.artworkURL, size: 148, radius: 15, site: music.site)
                .id(swipe.token)
                .transition(.asymmetric(insertion: .move(edge: swipe.direction >= 0 ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: swipe.direction >= 0 ? .leading : .trailing).combined(with: .opacity)))
                .matchedGeometryEffect(id: "art", in: artNS)
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.06)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                .shadow(color: music.playing ? tint.color.opacity(0.32) : .clear, radius: 18, y: 4)
                .shadow(color: .black.opacity(0.55), radius: 14, y: 7)
                .scaleEffect(music.playing ? 1 : 0.95)
                .animation(.spring(response: 0.45, dampingFraction: 0.7), value: music.playing)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    if let icon = AppIcons.icon(for: music.sourceBundle) {
                        Image(nsImage: icon).resizable().frame(width: 13, height: 13)
                    }
                    Text(source).font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
                    Spacer()
                    Button { Haptics.tick(); withAnimation(Motion.content) { lyrics.showing.toggle() } } label: {
                        Label("Lyrics", systemImage: "quote.bubble.fill").font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 8).frame(height: 20)
                            .background(Capsule().fill(lyrics.showing ? tint.color.opacity(0.22) : Color.white.opacity(0.08)))
                            .overlay(Capsule().strokeBorder(lyrics.showing ? tint.color.opacity(0.5) : Color.white.opacity(0.10), lineWidth: 0.5))
                            .foregroundStyle(lyrics.showing ? tint.color : Theme.ink2)
                    }
                    .buttonStyle(PressableStyle())
                    SourceLinks()
                }
                if lyrics.showing {
                    LyricsView().padding(.top, 6).frame(height: 62)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    Text(music.title).font(.system(size: 17 * Appearance.shared.textScale, weight: .bold)).kerning(-0.3)
                        .foregroundStyle(Theme.ink).lineLimit(1).padding(.top, 8)
                    Text(music.artist).font(Theme.md()).foregroundStyle(Theme.ink2).lineLimit(1).padding(.top, 2)
                    if !detailLine.isEmpty {
                        Text(detailLine).font(Theme.sm(.medium)).foregroundStyle(Theme.ink2).lineLimit(1).padding(.top, 2)
                    }
                }
                Spacer(minLength: 6)
                ScrubBar()
                HStack(spacing: 0) {
                    control("gobackward.10", 15) { music.seek(by: -10) }
                        .opacity(music.site == .netflix ? 0.3 : 1).disabled(music.site == .netflix)
                    Spacer()
                    control("backward.fill", 16) { music.command("previous track") }
                    Spacer()
                    Button { Haptics.tick(); music.command("playpause") } label: {
                        Image(systemName: music.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(tint.color))
                            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                            .foregroundStyle(tint.onAccent)
                            .shadow(color: tint.color.opacity(0.5), radius: 10, y: 3)
                    }
                    .buttonStyle(PressableStyle())
                    Spacer()
                    control("forward.fill", 16) { music.command("next track") }
                    Spacer()
                    control("goforward.10", 15) { music.seek(by: 10) }
                        .opacity(music.site == .netflix ? 0.3 : 1).disabled(music.site == .netflix)
                }
                .padding(.top, 6)
            }
            .frame(height: 148)
        }
    }

    /// Lyrics mode: compact header, big synced lyrics, timeline and controls.
    private var lyricsMode: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Artwork(url: music.artworkURL, size: 36, radius: 8, site: music.site)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(music.title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                    Text(music.artist).font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                Spacer()
                Button { Haptics.tick(); withAnimation(Motion.content) { lyrics.showing = false } } label: {
                    Label("Player", systemImage: "music.note").font(Theme.sm(.semibold))
                        .padding(.horizontal, 9).frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(PressableStyle()).foregroundStyle(Theme.ink)
                SourceLinks()
            }
            BigLyrics().frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrubBar()
            HStack(spacing: 22) {
                Spacer()
                control("gobackward.10", 14) { music.seek(by: -10) }
                control("backward.fill", 15) { music.command("previous track") }
                Button { Haptics.tick(); music.command("playpause") } label: {
                    Image(systemName: music.playing ? "pause.fill" : "play.fill").font(.system(size: 13, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 34, height: 34).background(Circle().fill(tint.color)).foregroundStyle(tint.onAccent)
                }
                .buttonStyle(PressableStyle())
                control("forward.fill", 15) { music.command("next track") }
                control("goforward.10", 14) { music.seek(by: 10) }
                Spacer()
            }
        }
    }

    private var source: String {
        if let b = music.browser { return "\(b.site.rawValue) · in \(b.browser.name)" }
        if let bundle = music.sourceBundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return music.app
    }

    /// "Album · 3:49"
    private var detailLine: String {
        var parts: [String] = []
        if !music.album.isEmpty, music.album != music.artist { parts.append(music.album) }
        return parts.joined(separator: " · ")
    }

    private func control(_ icon: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            Image(systemName: icon).font(.system(size: size, weight: .semibold))
                .frame(width: 32, height: 32)
        }
        .buttonStyle(PlainIconStyle2())
    }
}

/// Bigger, round hover target for transport icons.
struct PlainIconStyle2: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 1))
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.18 : (hover ? 0.1 : 0))))
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
            .onHover { hover = $0 }
    }
}

/// Small text links for the source: Tab/Open, Skip ad, Skip intro, Next episode.
struct SourceLinks: View {
    @ObservedObject var music = MusicController.shared
    var body: some View {
        HStack(spacing: 10) {
            if music.adShowing { link("Skip ad", strong: true) { music.browserCommand(.skipAd) } }
            if [.netflix, .prime, .hotstar].contains(music.site) {
                link("Skip intro") { music.browserCommand(.skipIntro) }
                if music.artist.range(of: #"^(S\d+:)?E\d+"#, options: .regularExpression) != nil {
                    link("Next episode") { music.browserCommand(.next) }
                }
            }
            if music.isBrowser || music.sourceBundle != nil {
                link(music.isBrowser ? "Open tab" : "Open") { music.showSource() }
            }
        }
    }
    private func link(_ t: String, strong: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            Text(t).font(Theme.sm(.medium))
                .foregroundStyle(strong ? Tint.shared.color : Theme.ink2)
        }
        .buttonStyle(.plain)
    }
}

/// Progress you can drag to seek.
struct ScrubBar: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject private var tint = Tint.shared
    @State private var dragging: Double?
    @State private var hover = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !music.playing)) { ctx in
            let pos = dragging ?? min(music.livePosition, max(music.duration, 0.01))
            let frac = music.duration > 0 ? pos / music.duration : 0
            let phase = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 10) {
                Text(SongProgress.time(pos)).frame(width: 36, alignment: .leading)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18)).frame(height: 4)
                        // Played part: a gently moving wave while music plays (flat when paused or dragging).
                        WavyLine(phase: phase * 5, amplitude: music.playing && dragging == nil ? 2.6 : 0)
                            .stroke(tint.color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            .frame(width: max(0, g.size.width * frac), height: 12)
                            .animation(.easeInOut(duration: 0.35), value: music.playing)
                        Circle().fill(.white)
                            .frame(width: hover || dragging != nil ? 12 : 0, height: hover || dragging != nil ? 12 : 0)
                            .offset(x: g.size.width * frac - 6)
                    }
                    .frame(height: 12)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            dragging = min(max(v.location.x / g.size.width, 0), 1) * music.duration
                            music.scrubPreview = dragging
                        }
                        .onEnded { _ in
                            if let d = dragging { music.seek(to: d); Haptics.tick() }
                            dragging = nil; music.scrubPreview = nil
                        })
                    .onHover { h in withAnimation(.spring(response: 0.25)) { hover = h } }
                }
                .frame(height: 14)
                Text(SongProgress.time(music.duration)).frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 11.5 * Appearance.shared.textScale, weight: .semibold).monospacedDigit())
            .foregroundStyle(Theme.ink.opacity(0.92))
            .shadow(color: .black.opacity(0.6), radius: 2, y: 1)   // stays readable over bright album colours
        }
        .opacity(music.duration > 0 ? 1 : 0)
    }
}

/// A horizontal sine wave across the shape's width (Android-style progress line).
struct WavyLine: Shape {
    var phase: Double
    var amplitude: CGFloat
    var animatableData: CGFloat { get { amplitude } set { amplitude = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let mid = r.midY, wavelength: CGFloat = 16
        guard r.width > 0 else { return p }
        p.move(to: CGPoint(x: 0, y: mid))
        var x: CGFloat = 0
        while x <= r.width {
            let y = mid + sin(Double(x / wavelength) * .pi * 2 - phase) * Double(amplitude)
            p.addLine(to: CGPoint(x: x, y: CGFloat(y)))
            x += 1.5
        }
        return p
    }
}

// MARK: - Hub (pinned tiles) + All tools

/// Which tools are pinned to the Hub, in order (stored). Everything else lives in "All tools".
final class HubConfig: ObservableObject {
    static let shared = HubConfig()
    static let maxTiles = 8
    @Published private(set) var pinned: [Page]

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: "hubPinned") ?? []
        let all = Page.tools
        let restored = saved.compactMap { n in all.first { $0.name == n } }
        // New tools added in a later version show up pinned only if there's room.
        var p = restored.isEmpty ? Array(all.prefix(Self.maxTiles)) : restored
        if saved.isEmpty == false {
            for t in all where !p.contains(t) && !(UserDefaults.standard.stringArray(forKey: "hubKnown") ?? []).contains(t.name) {
                if p.count < Self.maxTiles { p.append(t) }
            }
        }
        pinned = p
        save()
    }

    var unpinned: [Page] { Page.tools.filter { !pinned.contains($0) } }
    /// Every tool, scrollable: your order first, then any tool you haven't arranged yet.
    var visible: [Page] { pinned + unpinned }

    func pin(_ p: Page) { guard !pinned.contains(p) else { return }; pinned.append(p); save() }
    func unpin(_ p: Page) { pinned.removeAll { $0 == p }; save() }
    func move(_ p: Page, by d: Int) {
        guard let i = pinned.firstIndex(of: p) else { return }
        let j = min(max(i + d, 0), pinned.count - 1)
        pinned.swapAt(i, j); save()
    }
    private func save() {
        UserDefaults.standard.set(pinned.map(\.name), forKey: "hubPinned")
        UserDefaults.standard.set(Page.tools.map(\.name), forKey: "hubKnown")
    }
}

/// Live tile content for each tool.
struct ToolTile {
    let icon: String
    let color: Color
    let title: String
    let sub: String

    static func make(_ p: Page) -> ToolTile {
        let music = MusicController.shared, notes = NotificationStore.shared, cal = CalendarStore.shared
        let shots = ScreenshotStore.shared, vault = VaultStore.shared, clip = ClipboardHistory.shared
        let pomo = Pomodoro.shared, display = DisplayController.shared
        switch p {
        case .music:
            return ToolTile(icon: "music.note", color: Color(red: 1, green: 0.42, blue: 0.36), title: "Now playing",
                            sub: music.title.isEmpty ? "Nothing playing" : music.title)
        case .notifications:
            return ToolTile(icon: "bell.fill", color: Theme.red, title: "Notifications",
                            sub: notes.total == 0 ? "All clear" : "\(notes.total) new")
        case .calendar:
            let next = cal.events.first(where: { $0.endDate > Date() && !cal.isDone($0) }).map { "\(Relative.until($0.startDate)) · \($0.title ?? "")" }
            return ToolTile(icon: "calendar", color: Color(red: 0.04, green: 0.52, blue: 1), title: "Calendar",
                            sub: !cal.calendarAccess ? "Tap to connect" : (next ?? "Nothing upcoming"))
        case .screenshots:
            return ToolTile(icon: "camera.viewfinder", color: Color(red: 0.35, green: 0.78, blue: 0.98), title: "Capture",
                            sub: shots.recent.isEmpty ? "Screenshot · Record" : "\(shots.recent.count) recent")
        case .vault:
            return ToolTile(icon: "tray.full.fill", color: Color(red: 0.39, green: 0.82, blue: 1), title: "Vault",
                            sub: vault.exists ? "\(vault.files.count) files · \(VaultTab.format(vault.remaining))" : "Drop files here")
        case .clipboard:
            return ToolTile(icon: "doc.on.clipboard.fill", color: Color(red: 0.75, green: 0.35, blue: 0.95), title: "Clipboard",
                            sub: clip.items.isEmpty ? "Copy something" : "\(clip.items.count) items")
        /* preview line for clipboard handled in ToolTileView */
        case .focus:
            let m = Int(pomo.remaining) / 60, s = Int(pomo.remaining) % 60
            return ToolTile(icon: "timer", color: Theme.green, title: "Focus",
                            sub: pomo.isActive ? "\(pomo.phase.rawValue) · \(String(format: "%d:%02d", m, s))" : "Start a session")
        case .controls:
            let b = display.screens.first(where: \.builtIn).map { Int((display.brightness[$0.id] ?? 0) * 100) }
            return ToolTile(icon: "sun.max.fill", color: Color(red: 1, green: 0.84, blue: 0.04), title: "Controls",
                            sub: b.map { "Brightness \($0)%" } ?? "Display · Keep awake")
        case .updates:
            let u = Updater.shared
            return ToolTile(icon: "arrow.down.circle.fill", color: Theme.accent, title: "Updates",
                            sub: u.available.map { "\($0) available" } ?? "Version \(u.version)")
        case .ai:
            let u = AIUsage.shared.snap
            let waiting = ActivityCenter.shared.activities.contains { $0.kind == .agent && $0.needsInput }
            let claudeSub = PlanLimits.shared.five.map { "5h \(Int($0.percent.rounded()))%" + (PlanLimits.shared.seven.map { " · 7d \(Int($0.percent.rounded()))%" } ?? "") }
            let agySub = AntigravityLimits.shared.primary.map { "\($0.label) \(Int($0.percent.rounded()))% used" }
            return ToolTile(icon: "sparkle", color: Color(red: 0.85, green: 0.47, blue: 0.34), title: "AI agents",
                            sub: waiting ? "Waiting for you" : claudeSub ?? agySub ?? (u.resetsAt.map { "Resets \($0.formatted(date: .omitted, time: .shortened)) · \(AIUsage.fmt(u.windowTokens))" } ?? "Usage and sessions"))
        case .system:
            let m = SystemMonitor.shared
            let b = m.battery
            return ToolTile(icon: "cpu", color: Color(red: 0.35, green: 0.78, blue: 0.98), title: "System",
                            sub: "CPU \(Int(m.cpu * 100))% · \(Fmt.bytes(m.memUsed))" + (b.present ? " · \(b.percent)%" : ""))
        case .shortcuts:
            let sc = ShortcutsStore.shared
            return ToolTile(icon: "bolt.fill", color: Color(red: 0.98, green: 0.45, blue: 0.6), title: "Shortcuts",
                            sub: sc.running.map { "Running \($0)…" } ?? (sc.all.isEmpty ? "Make one in Shortcuts" : "\(sc.all.count) shortcut\(sc.all.count == 1 ? "" : "s")"))
        case .allTools:
            return ToolTile(icon: "square.grid.3x3.fill", color: .white, title: "All tools",
                            sub: "\(HubConfig.shared.unpinned.count) more")
        case .activity:
            return ToolTile(icon: "sparkle", color: .white, title: "", sub: "")
        }
    }
}

struct ToolTileView: View {
    let page: Page
    let index: Int
    let appeared: Bool
    var compact = false
    let open: () -> Void
    @ObservedObject var config = HubConfig.shared
    @ObservedObject private var tint = Tint.shared
    @ObservedObject private var music = MusicController.shared
    @ObservedObject private var pomo = Pomodoro.shared
    @ObservedObject private var clip = ClipboardHistory.shared
    @ObservedObject private var shortcuts = ShortcutsStore.shared

    /// Small live visual at the top of the tile: cover, focus ring, or the tool's icon.
    @ViewBuilder private func preview(_ t: ToolTile) -> some View {
        if page == .music, !music.title.isEmpty {
            Artwork(url: music.artworkURL, size: 26, radius: 6, site: music.site)
            if music.playing { Equalizer().scaleEffect(0.7) }
        } else if page == .focus, pomo.isActive {
            ProgressRing(progress: pomo.progress, color: tint.color, size: 24, line: 3.5) { EmptyView() }
        } else if page == .shortcuts, shortcuts.running != nil {
            ProgressView().controlSize(.mini)
        } else {
            Image(systemName: t.icon).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(live ? tint.color : (t.color == .white ? Theme.ink2 : t.color))
        }
    }

    private func headline(_ t: ToolTile) -> String {
        switch page {
        case .music where !music.title.isEmpty: return music.title
        case .focus where pomo.isActive: return "\(pomo.phase.rawValue) · \(pomo.clock)"
        default: return t.title
        }
    }

    private func subline(_ t: ToolTile) -> String {
        switch page {
        case .music where !music.title.isEmpty: return music.artist.isEmpty ? music.app : music.artist
        case .focus where pomo.isActive: return pomo.running ? "Focusing" : "Paused"
        case .clipboard:
            if let first = clip.items.first { return first.text.map { $0.replacingOccurrences(of: "\n", with: " ") } ?? "Image" }
            return t.sub
        default: return t.sub
        }
    }

    @ObservedObject private var liveCenter = ActivityCenter.shared
    @State private var hovering = false

    /// Tiles with something live get the accent outline (design C).
    private var live: Bool {
        switch page {
        case .music: return music.playing
        case .focus: return pomo.isActive
        case .ai: return liveCenter.activities.contains { $0.kind == .agent && !$0.finished }
        case .notifications: return NotificationStore.shared.total > 0
        case .updates: return Updater.shared.available != nil
        case .shortcuts: return shortcuts.running != nil
        default: return false
        }
    }

    @ObservedObject private var notes = NotificationStore.shared
    @ObservedObject private var shots = ScreenshotStore.shared
    @ObservedObject private var cal = CalendarStore.shared

    private var nextEvent: EKEvent? { cal.events.first { $0.endDate > Date() && !cal.isDone($0) } }

    /// H9: a real picture behind the card when there is one.
    @ViewBuilder private var picture: some View {
        switch page {
        case .music where !music.title.isEmpty:
            Artwork(url: music.artworkURL, size: 200, radius: 0, site: music.site)
        case .notifications:
            if let img = notes.groups.lazy.flatMap(\.items).compactMap({ NotificationStore.image(at: $0.imagePath) }).first {
                Image(nsImage: img).resizable().scaledToFill()
            }
        case .screenshots:
            if let u = shots.recent.first, let img = NotificationStore.image(at: u.path) { Image(nsImage: img).resizable().scaledToFill() }
        case .calendar:
            if let e = nextEvent, let c = e.calendar?.color { LinearGradient(colors: [Color(nsColor: c), Color(nsColor: c).opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        default: EmptyView()
        }
    }
    private var hasPicture: Bool {
        switch page {
        case .music: return !music.title.isEmpty
        case .notifications: return notes.groups.contains { $0.items.contains { !$0.imagePath.isEmpty } }
        case .screenshots: return !shots.recent.isEmpty
        case .calendar: return nextEvent != nil
        default: return false
        }
    }

    /// H10: one real action per card.
    private var action: (label: String, icon: String?, run: () -> Void)? {
        switch page {
        case .music where !music.title.isEmpty:
            return ("", music.playing ? "pause.fill" : "play.fill", { music.command("playpause") })
        case .notifications:
            if let n = notes.groups.first?.items.first { return ("Open", nil, { notes.open(n) }) }
        case .calendar:
            if let e = nextEvent, let u = CalendarStore.joinURL(e) { return ("Join", nil, { NSWorkspace.shared.open(u) }) }
        case .screenshots:
            return ("Capture", nil, { ScreenshotStore.shared.capture(.area) })
        case .clipboard:
            if let first = clip.items.first { return ("Copy", nil, { clip.copy(first); Feedback.play(.tap) }) }
        case .focus:
            return pomo.running ? ("Pause", nil, { pomo.pause() }) : (pomo.isActive ? "Resume" : "Start", nil, { pomo.start() })
        default: break
        }
        return nil
    }

    @ObservedObject private var vault = VaultStore.shared
    @ObservedObject private var sys = SystemMonitor.shared

    var body: some View {
        let t = ToolTile.make(page)
        let c = page == .focus ? TomatoTimer.color(progress: pomo.isActive ? pomo.progress : 0, phase: pomo.phase, active: pomo.isActive)
            : (t.color == .white ? tint.color : t.color)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: t.icon).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 21, height: 21)
                        .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(c.gradient))
                        .shadow(color: c.opacity(live ? 0.55 : 0.30), radius: 6, y: 1)
                    Text(t.title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    Spacer(minLength: 4)
                    if hovering && index < 9 {
                        Text("\(index + 1)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 17, height: 17)
                            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Color.white.opacity(0.11)))
                            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
                            .transition(.opacity)
                    }
                    accessory(c)
                }
                Spacer(minLength: 6)
                widget(t, c)
            }
            .padding(.horizontal, 11).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: compact ? 80 : 92, maxHeight: compact ? 80 : 92, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(
                        colors: live
                            ? [c.opacity(0.16), Color.white.opacity(0.035)]
                            : [Color.white.opacity(hovering ? 0.095 : 0.075), Color.white.opacity(0.03)],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: live
                            ? [c.opacity(0.55), c.opacity(0.12)]
                            : [Color.white.opacity(hovering ? 0.22 : 0.13), Color.white.opacity(0.03)],
                        startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(TileStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hovering = h } }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 8)
        .animation(Motion.content.delay(0.035 * Double(index)), value: appeared)
        .contextMenu {
            if page != .allTools {
                if config.pinned.contains(page) {
                    Button("Move left") { withAnimation(Motion.content) { config.move(page, by: -1) } }
                    Button("Move right") { withAnimation(Motion.content) { config.move(page, by: 1) } }
                    Button("Move to the end") { withAnimation(Motion.content) { config.unpin(page) } }
                } else {
                    Button("Move to the front") { withAnimation(Motion.content) { config.pin(page) } }
                }
            }
        }
    }
    // MARK: C2 mini widgets

    @ViewBuilder private func accessory(_ c: Color) -> some View {
        switch page {
        case .music where music.playing: Equalizer().scaleEffect(0.75).frame(height: 14)
        case .notifications where notes.total > 0:
            Text("\(notes.total)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 6).frame(height: 16).background(Capsule().fill(Theme.red))
        case .calendar:
            if let e = nextEvent { Text(e.startDate.formatted(date: .omitted, time: .shortened)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.7)) }
        case .screenshots where !shots.recent.isEmpty:
            Text("\(shots.recent.count)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
        default:
            if let a = action {
                Button { Haptics.tick(); a.run() } label: {
                    Group {
                        if let i = a.icon { Image(systemName: i).font(.system(size: 9, weight: .bold)) }
                        else { Text(a.label).font(.system(size: 10.5, weight: .semibold)) }
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, a.icon == nil ? 7 : 0).frame(minWidth: 20).frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.12)))
                    .fixedSize()
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private func bar(_ p: Double, _ c: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.11))
                Capsule().fill(c).frame(width: g.size.width * max(0, min(1, p)))
            }
        }
        .frame(height: 3)
    }

    private func title(_ s: String, _ dim: Bool = false) -> some View {
        Text(s).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white.opacity(dim ? 0.6 : 1)).lineLimit(1)
    }
    private func line(_ s: String) -> some View {
        Text(s).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
    }

    @ViewBuilder private func widget(_ t: ToolTile, _ c: Color) -> some View {
        switch page {
        case .music where !music.title.isEmpty:
            HStack(spacing: 8) {
                Artwork(url: music.artworkURL, size: 26, radius: 6, site: music.site)
                VStack(alignment: .leading, spacing: 0) { title(music.title); line(music.artist.isEmpty ? music.app : music.artist) }
            }
            bar(music.duration > 0 ? music.shownPosition / music.duration : 0, c).padding(.top, 6)
        case .notifications where !notes.groups.isEmpty:
            let latest = notes.groups.flatMap(\.items).sorted { $0.date > $1.date }
            let senders = Array(NSOrderedSet(array: latest.map { $0.title.isEmpty ? $0.chatKey : $0.title }).array as? [String] ?? []).prefix(3)
            HStack(spacing: 8) {
                HStack(spacing: -8) {
                    ForEach(Array(senders.enumerated()), id: \.offset) { _, n in
                        let items = latest.filter { ($0.title.isEmpty ? $0.chatKey : $0.title) == n }
                        PersonAvatar(items: items, bundle: items.first?.bundle ?? "", name: n, size: 26, badge: false)
                            .overlay(Circle().strokeBorder(Color(white: 0.09), lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    title(senders.joined(separator: ", "))
                    line(latest.first.map { $0.body.isEmpty ? $0.subtitle : $0.body } ?? "")
                }
            }
        case .calendar:
            if let e = nextEvent {
                title(e.title ?? "Event")
                let mins = max(0, Int(e.startDate.timeIntervalSinceNow / 60))
                HStack(spacing: 6) {
                    bar(e.startDate <= Date() ? 1 : 1 - Double(min(mins, 120)) / 120, c)
                    Text(e.startDate <= Date() ? "now" : (mins >= 60 ? "\(mins / 60) h" : "\(mins) m"))
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).fixedSize()
                }
                .padding(.top, 6)
            } else { title("Nothing upcoming", true) }
        case .screenshots where !shots.recent.isEmpty:
            HStack(spacing: 5) {
                ForEach(Array(shots.recent.prefix(3).enumerated()), id: \.offset) { _, u in
                    Color.clear.overlay {
                        if let img = NotificationStore.image(at: u.path) { Image(nsImage: img).resizable().scaledToFill() }
                    }
                    .frame(height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                }
            }
        case .vault where !vault.files.isEmpty:
            HStack(spacing: 4) {
                ForEach(vault.files.prefix(2), id: \.self) { u in
                    Text(u.lastPathComponent).font(.system(size: 10, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 7).frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.12)))
                }
                if vault.files.count > 2 {
                    Text("+\(vault.files.count - 2)").font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.12)))
                }
            }
            .foregroundStyle(.white)
        case .clipboard where !clip.items.isEmpty:
            Text(subline(t)).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Color(red: 0.9, green: 0.84, blue: 1))
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.35)))
        case .focus:
            HStack(spacing: 8) {
                TomatoTimer(minutesLeft: pomo.remaining / 60, progress: pomo.isActive ? pomo.progress : 0, phase: pomo.phase,
                            active: pomo.isActive, size: 30, dial: false, running: pomo.running)
                VStack(alignment: .leading, spacing: 0) {
                    title(pomo.isActive ? pomo.clock : "\(pomo.focusMinutes):00")
                    line(pomo.isActive ? (pomo.running ? "Focusing" : "Paused") : "Ready · 4 rounds")
                }
            }
        case .system:
            title("CPU \(Int(sys.cpu * 100))%")
            bar(sys.cpu, c).padding(.top, 6)
        default:
            let same = headline(t) == t.title
            title(same ? subline(t) : headline(t), same && !live)
            if !same { line(subline(t)) }
        }
    }

}

struct Hub: View {
    var go: (Route) -> Void
    @ObservedObject var config = HubConfig.shared
    // Observe sources so the live subtitles refresh.
    @ObservedObject var music = MusicController.shared
    @ObservedObject var notes = NotificationStore.shared
    @ObservedObject var cal = CalendarStore.shared
    @ObservedObject var pomo = Pomodoro.shared
    @ObservedObject var display = DisplayController.shared
    @State private var appeared = false

    @ObservedObject var updater = Updater.shared

    var body: some View {
        VStack(spacing: 8) {
            if let v = updater.available {
                Button { go(.detail(.updates)) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                        Text("NotchIsland \(v) is available").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("View").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                    }
                    .padding(.horizontal, 12).frame(height: 26)
                    .background(Capsule().fill(Theme.accent.opacity(0.12)))
                }
                .buttonStyle(PressableStyle())
            }
            ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(config.visible.enumerated()), id: \.element) { i, p in
                    ToolTileView(page: p, index: i, appeared: appeared, compact: updater.available != nil) {
                        GrowOrigin.anchor = UnitPoint(x: (Double(i % 3) + 0.5) / 3, y: i < 3 ? 0.3 : 0.8)
                        go(.detail(p))
                    }
                }
            }
            .padding(.bottom, 2)
            }
            .scrollClipDisabled(false)
        }
        .onAppear { appeared = true; SystemMonitor.shared.watch(); AIUsage.shared.watch() }
        .onDisappear { SystemMonitor.shared.unwatch(); AIUsage.shared.unwatch() }
    }
}

/// Every tool, scrollable, with search. Right-click to pin / unpin.
struct AllToolsPage: View {
    var go: (Route) -> Void
    @ObservedObject var config = HubConfig.shared
    @State private var query = ""
    @State private var appeared = false

    private var results: [Page] {
        query.isEmpty ? Page.tools : Page.tools.filter { ToolTile.make($0).title.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                TextField("Search tools", text: $query).textFieldStyle(.plain).font(.system(size: 12))
                Text("Right-click a tile to pin it").font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(Array(results.enumerated()), id: \.element) { i, p in
                        ToolTileView(page: p, index: i, appeared: appeared, compact: true) { go(.detail(p)) }
                            .overlay(alignment: .topTrailing) {
                                if config.pinned.contains(p) {
                                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.secondary).padding(10)
                                }
                            }
                    }
                }
            }
        }
        .onAppear { appeared = true }
    }
}

// MARK: - Updates

struct UpdatesPageClassic: View {
    @ObservedObject var u = Updater.shared

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.15))
                if u.checking {
                    ProgressView().controlSize(.large)
                } else {
                    Image(systemName: u.available != nil ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 44)).foregroundStyle(u.available != nil ? Theme.accent : Theme.green)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 6) {
                Text(headline).font(.system(size: 18, weight: .bold))
                Text("You have NotchIsland \(u.version)" + (u.lastChecked.map { " · checked \($0.formatted(.relative(presentation: .named)))" } ?? ""))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                if let notes = u.notes, u.available != nil {
                    ScrollView(showsIndicators: false) {
                        Text(notes).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 64)
                } else if let r = u.lastResult {
                    Text(r).font(.system(size: 12)).foregroundStyle(r.hasPrefix("Couldn") ? Theme.orange : Theme.green)
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    if u.available != nil {
                        Button { u.checkNow() } label: { Label("Update now", systemImage: "arrow.down.circle.fill") }
                            .buttonStyle(PillButtonStyle(fill: Theme.accent, height: 32))
                        Link(destination: URL(string: "https://github.com/someswararaomarni/NotchIsland/releases/latest")!) {
                            Text("Release notes ↗").font(.system(size: 11, weight: .semibold))
                        }
                    } else {
                        Button { u.checkSilently(force: true) } label: { Label(u.checking ? "Checking…" : "Check now", systemImage: "arrow.clockwise") }
                            .buttonStyle(PillButtonStyle(fill: Theme.cardHi, height: 32))
                            .disabled(u.checking)
                    }
                    Spacer()
                    Text("Check automatically").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    GlassSwitch(isOn: $u.autoCheck)
                }
                Text("Updates keep your settings, data and permissions.")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
            }
        }
        .onAppear { u.checkSilently() }
    }

    private var headline: String {
        if u.checking { return "Checking for updates…" }
        if let v = u.available { return "NotchIsland \(v) is available" }
        return "NotchIsland is up to date"
    }
}

// MARK: - Focus

struct FocusPage: View {
    @ObservedObject var p = Pomodoro.shared
    @ObservedObject private var tint = Tint.shared
    @State private var custom = false
    private let presets = [15, 25, 50]

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack(alignment: .bottom) {
                TomatoTimer(minutesLeft: (p.isActive ? p.remaining : Double(p.focusMinutes * 60)) / 60,
                            progress: p.isActive ? progress : 0, phase: p.phase, active: p.isActive,
                            size: 132, running: p.running)
                    .shadow(color: tomato.opacity(p.running ? 0.45 : 0.2), radius: 18)
                VStack(spacing: 0) {
                    Text(time).font(.system(size: 22, weight: .bold)).monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.35), value: time)
                    Text((p.isActive ? p.phase.rawValue + (p.running ? "" : " · paused") : "Ready") + " · round \(p.round)")
                        .font(.system(size: 10)).foregroundStyle(Theme.ink2)
                }
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                .offset(y: 14)
            }
            .frame(width: 132)

            VStack(alignment: .leading, spacing: 10) {
                if p.isActive {
                    card {
                        VStack(alignment: .leading, spacing: 6) {
                            label("Now")
                            Text(p.phase.rawValue).font(Theme.lg())
                            Text("Next: \(p.phase == .focus ? (p.round % 4 == 0 ? "\(p.longBreak)m long break" : "\(p.shortBreak)m break") : "focus \(p.focusMinutes)m")")
                                .font(Theme.sm()).foregroundStyle(Theme.ink2)
                        }
                    }
                } else {
                    card {
                        VStack(alignment: .leading, spacing: 8) {
                            label("Focus length")
                            HStack(spacing: 6) {
                                ForEach(presets, id: \.self) { m in
                                    SelectPill(title: "\(m)m", selected: !custom && p.focusMinutes == m, tint: tomato) { custom = false; p.focusMinutes = m; Haptics.tick() }
                                }
                                SelectPill(title: "Custom", selected: custom || !presets.contains(p.focusMinutes), tint: tomato) { custom = true; Haptics.tick() }
                                Spacer(minLength: 0)
                                if custom || !presets.contains(p.focusMinutes) {
                                    Stepper5(value: $p.focusMinutes, range: 5...180, unit: "m")
                                }
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        card { breakRow("Short break", $p.shortBreak, 1...30, 1) }
                        card { breakRow("Long break", $p.longBreak, 5...60, 5) }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if p.isActive {
                        Button { p.running ? p.pause() : p.start() } label: {
                            Label(p.running ? "Pause" : "Resume", systemImage: p.running ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(PillButtonStyle(fill: tomato, height: 30))
                        Button { p.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                            .buttonStyle(PillButtonStyle(fill: Theme.btnSec, height: 30))
                    } else {
                        Button { Feedback.play(.done); p.start(minutes: p.focusMinutes) } label: {
                            Label("Start focus", systemImage: "play.fill")
                        }
                        .buttonStyle(PillButtonStyle(fill: tomato, height: 30))
                        .keyboardShortcut(.defaultAction)
                        Button("Reset") { custom = false; p.focusMinutes = 25; p.shortBreak = 5; p.longBreak = 15 }
                            .buttonStyle(PillButtonStyle(fill: Theme.btnSec, height: 30))
                    }
                    Spacer()
                    Toggle("Auto-start next", isOn: $p.autoStart).toggleStyle(.switch).controlSize(.mini)
                        .font(Theme.sm()).foregroundStyle(Theme.ink2)
                        .help("When a round ends, start the break (or the next focus round) on its own")
                    rounds
                }
            }
        }
        // The page takes the tomato's colour: a soft glow behind it that breathes while a round runs.
        .background(alignment: .topLeading) { AmbientGlow(color: tomato, breathing: p.running).opacity(1.6) }
        .tint(tomato)
        .animation(.easeInOut(duration: 0.8), value: p.phase)
        .onAppear { custom = !presets.contains(p.focusMinutes) }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().padding(10).frame(maxWidth: .infinity, alignment: .leading).background(GlassTile(tint: nil, radius: 10))
    }
    private func label(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 9.5, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.ink3)
    }
    private func breakRow(_ t: String, _ v: Binding<Int>, _ r: ClosedRange<Int>, _ step: Int) -> some View {
        HStack {
            label(t)
            Spacer()
            Stepper5(value: v, range: r, step: step, unit: "m")
        }
    }

    private var rounds: some View {
        HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { i in
                TomatoTimer(minutesLeft: 0, progress: 1, phase: .focus, active: i < p.round, size: 13, dial: false)
                    .opacity(i < p.round ? 1 : (i == p.round && p.isActive ? 0.7 : 0.3))
            }
        }
    }
    private var tomato: Color { TomatoTimer.color(progress: p.isActive ? progress : 0, phase: p.phase, active: p.isActive) }
    private var progress: Double {
        let total = Double((p.phase == .focus ? p.focusMinutes : (p.phase == .short ? p.shortBreak : p.longBreak)) * 60)
        return total > 0 ? 1 - p.remaining / total : 0
    }
    private var time: String {
        let r = p.isActive ? p.remaining : Double(p.focusMinutes * 60)
        return String(format: "%02d:%02d", Int(r) / 60, Int(r) % 60)
    }
}

/// − value + control; also adjusts with the scroll wheel / trackpad.
struct Stepper5: View {
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step = 5
    var unit: String

    var body: some View {
        HStack(spacing: 8) {
            btn("minus") { change(-step) }
            Text("\(value)\(unit)").font(Theme.md(.medium)).monospacedDigit()
                .contentTransition(.numericText()).fixedSize().frame(minWidth: 30)
            btn("plus") { change(step) }
        }
        .background(ScrollCatcher { dy in change(dy > 0 ? -step : step) })
    }

    private func btn(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.btnSec))
                .foregroundStyle(Theme.ink)
        }
        .buttonStyle(PressableStyle())
    }

    private func change(_ d: Int) {
        let v = min(max(value + d, range.lowerBound), range.upperBound)
        guard v != value else { return }
        withAnimation(.spring(response: 0.3)) { value = v }
        Haptics.tick()
    }
}

/// Reports scroll-wheel steps over a view (one call per notch / gesture chunk).
enum GrowOrigin { static var anchor = UnitPoint(x: 0.5, y: 0.3) }

enum NowStack {
    /// Unfinished activities, then music.
    static var items: [String] {
        var ids = ActivityCenter.shared.sorted.filter { !$0.finished }.map(\.id)
        if !MusicController.shared.title.isEmpty { ids.append("music") }
        return ids
    }

    static func cycle(_ d: Int, state: IslandState) {
        let ids = items
        guard ids.count > 1 else { return }
        let focused = state.focusedActivity == "__music" ? "music" : state.focusedActivity
        let cur = focused.flatMap { ids.contains($0) ? $0 : nil }
            ?? (ActivityCenter.shared.top.flatMap { $0.finished ? nil : $0.id } ?? "music")
        let i = ids.firstIndex(of: cur) ?? 0
        let next = ids[(i + d + ids.count) % ids.count]
        Haptics.tick()
        withAnimation(Motion.morph) { state.focusedActivity = next == "music" ? "__music" : next }
    }

}

/// Now with several things running: a stack you scroll / ↑↓ through, with dots.
struct StackedNow<Content: View>: View {
    let current: String
    @ViewBuilder var content: Content
    @EnvironmentObject var state: IslandState
    @ObservedObject var live = ActivityCenter.shared
    @ObservedObject var music = MusicController.shared

    var body: some View {
        let ids = NowStack.items
        ZStack(alignment: .top) {
            if ids.count > 1 {
                // Peeking cards behind
                ForEach(1..<min(3, ids.count), id: \.self) { k in
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.chip)
                        .frame(height: 12).padding(.horizontal, CGFloat(k) * 14)
                        .offset(y: -CGFloat(k) * 4).opacity(0.6 / Double(k))
                }
            }
            content.padding(.bottom, ids.count > 1 ? 16 : 0)
        }
        .overlay(alignment: .bottom) {
            if ids.count > 1 {
                HStack(spacing: 5) {
                    ForEach(ids, id: \.self) { id in
                        Circle().fill(id == current ? Theme.ink : Theme.ink3.opacity(0.5)).frame(width: 5, height: 5)
                            .onTapGesture { withAnimation(Motion.morph) { state.focusedActivity = id == "music" ? "__music" : id } }
                    }
                }
                .offset(y: 2)
            }
        }
    }
}

struct ScrollCatcher: NSViewRepresentable {
    var onScroll: (CGFloat) -> Void
    func makeNSView(context: Context) -> NSView { V(onScroll: onScroll) }
    func updateNSView(_ v: NSView, context: Context) { (v as? V)?.onScroll = onScroll }
    final class V: NSView {
        var onScroll: (CGFloat) -> Void
        private var acc: CGFloat = 0
        init(onScroll: @escaping (CGFloat) -> Void) { self.onScroll = onScroll; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func scrollWheel(with e: NSEvent) {
            acc += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 12 : e.scrollingDeltaY
            if abs(acc) >= 1 { onScroll(acc); acc = 0 }
        }
    }
}

/// Tile press: soft hover background + squeeze (design A: tiles have no card until hovered).
struct TileStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.06 : (hover ? 0.03 : 0))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
            .onHover { hover = $0 }
    }
}

// MARK: - Detail

struct DetailPage: View {
    let page: Page
    var body: some View {
        Group {
            switch page {
            case .music: MusicTab()
            case .notifications: NotificationsTab()
            case .calendar: CalendarTab()
            case .screenshots: ScreenshotsTab()
            case .vault: VaultTab()
            case .clipboard: ClipboardTab()
            case .controls: ControlsTab()
            case .focus: FocusPage()
            case .updates: UpdatesPage()
            case .shortcuts: ShortcutsPage()
            case .system: SystemPage()
            case .ai: AIPage()
            case .allTools: EmptyView()   // handled by LivingExpanded
            case .activity: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
