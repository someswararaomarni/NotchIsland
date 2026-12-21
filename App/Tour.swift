import AppKit
import SwiftUI

// MARK: - Content

/// A page of the feature tour or the What's New sheet.
struct TourPage: Identifiable {
    let id = UUID()
    let icon: String
    let color: Color
    let title: String
    let text: String
    var points: [(String, String)] = []   // (SF Symbol, short line)
}

enum TourContent {
    static let tour: [TourPage] = [
        TourPage(icon: "sparkles", color: Color(red: 0.49, green: 0.42, blue: 1),
                 title: "Welcome to NotchIsland",
                 text: "Your notch becomes a live island: what's playing, what's running and your quick tools, right at the top of the screen.",
                 points: [("cursorarrow.motionlines", "Hover the notch to open it"),
                          ("keyboard", "Or press ⌥⌘N from anywhere"),
                          ("display.2", "Works on external displays too")]),
        TourPage(icon: "music.note", color: Color(red: 1, green: 0.42, blue: 0.36),
                 title: "Now playing, anywhere",
                 text: "Spotify, Apple Music, YouTube, YT Music, Netflix, Prime Video and more, with artwork and a timeline you can drag.",
                 points: [("gobackward.10", "±10 s, Skip ad, Skip intro in the browser"),
                          ("paintpalette", "The island takes the colour of the cover"),
                          ("arrow.up.forward.app", "Jump straight to the tab or app")]),
        TourPage(icon: "bolt.horizontal.circle.fill", color: Color(red: 0.85, green: 0.47, blue: 0.34),
                 title: "Live activities",
                 text: "Claude Code and Codex progress, downloads, recordings, timers, calls, charging, AirPods and meetings all show in the island.",
                 points: [("hand.raised", "Allow or Deny Claude Code prompts from the island"),
                          ("rectangle.stack", "Several running? Scroll or swipe through them"),
                          ("bell.badge", "Meeting countdowns with a Join button")]),
        TourPage(icon: "square.grid.2x2.fill", color: Color(red: 0.04, green: 0.52, blue: 1),
                 title: "The Hub",
                 text: "Every tool as a live tile: Notifications, Calendar, Capture, Vault, Clipboard, Focus, Controls and Shortcuts.",
                 points: [("number", "Press 1–8 to open a tile"),
                          ("pin", "Right-click a tile to pin, unpin or move it"),
                          ("square.grid.3x3", "All tools has search for the rest")]),
        TourPage(icon: "tray.and.arrow.down.fill", color: Color(red: 0.39, green: 0.82, blue: 1),
                 title: "Vault: drop files on the notch",
                 text: "Turn the Vault on once, then drag any file onto the closed notch. It's kept for 24 hours, ready to upload or share.",
                 points: [("arrow.down.doc", "Progress while it copies, then Added ✓"),
                          ("clock.arrow.circlepath", "Clears itself after 24 hours"),
                          ("folder", "Open it any time from the Hub")]),
        TourPage(icon: "camera.viewfinder", color: Color(red: 0.35, green: 0.78, blue: 0.98),
                 title: "Capture, clipboard and calendar",
                 text: "One-click screenshots and screen recording, your last 30 copies, and your week with events you type in plain words.",
                 points: [("rectangle.dashed", "Full, area or window, plus ⇧⌘3/4 shots"),
                          ("doc.on.clipboard", "Clipboard cards with preview, 1–9 to copy"),
                          ("calendar.badge.plus", "\"Lunch with Rita tomorrow 1pm\" ⏎")]),
        TourPage(icon: "lock.shield.fill", color: Color(red: 0.19, green: 0.82, blue: 0.35),
                 title: "Private by design",
                 text: "Everything stays on your Mac. NotchIsland asks for a permission only when you first use the feature that needs it.",
                 points: [("rectangle.on.rectangle", "Screen Recording for capture"),
                          ("internaldrive", "Full Disk Access for the Notifications tab"),
                          ("calendar", "Calendars and Reminders for your week")]),
    ]

    /// Highlights per version, newest first. Add an entry with each release.
    static let whatsNew: [(version: String, items: [(String, String, String)])] = [
        ("1.5.0", [
            ("drop.fill", "macOS 27 Liquid Glass", "Concentric specular capsules and glass rims across Vault, Clipboard, Notifications, Controls, Settings, Hub, and Now Playing."),
            ("doc.on.clipboard.fill", "Pin in Clipboard", "Pin favourite copies so they stay at the front and survive Clear, with a Liquid Glass filter bar."),
            ("tray.full.fill", "Smarter Vault", "Shows total and per-file sizes, a tinted expiry pill, and a Drop more tile alongside multi-select drag & delete."),
            ("bell.badge.fill", "Live Notification Counts", "Concentric capsule filter pills with unread counts for All, People, and Apps."),
        ]),
        ("1.4.9", [
            ("sparkles", "Liquid Obsidian polish", "Specular glass rims, tapered bottom glow, tactile 3-per-row Hub tiles with hover keycaps, and a live status pill + 1-click Settings in the top bar."),
            ("slider.horizontal.3", "Bento Deck Controls", "Asymmetric Controls with inline Keep Awake durations (30m · 1h · 2h · ∞), At Login toggle, and Mirror/Extend pill."),
            ("gearshape.fill", "Spacious Top-Pill Settings", "Full-width top pill bar with 3 side-by-side AI agent cards (Claude, Codex, and Antigravity)."),
            ("music.note", "Polished Now Playing", "Glass-rimmed artwork with playing halo, pill-styled Lyrics chip, and tactile Play/Pause ring."),
        ]),
        ("1.4.8", [
            ("arrow.down.circle.fill", "Better downloads", "Real progress and time left for Safari, real file names for Chrome, and Add to Vault when done."),
            ("tray.full.fill", "Vault: select several", "Select all, drag many files at once, or delete them together."),
            ("cursorarrow.motionlines", "Calmer island", "Opens only when you rest on it or pull down on it, stays centred on the notch, and lets menu-bar icons beside it work."),
            ("rectangle.stack", "Swipe between cards", "Sideways swipes on the music card now move between cards when several are running."),
            ("sparkles", "Antigravity", "Multi-part questions open in Antigravity, and each session shows its conversation title."),
        ]),
        ("1.4.7", [
            ("music.note", "Accurate Now Playing tab matching", "An unrelated paused browser tab no longer overwrites the title, artwork, or controls of the tab actually playing."),
            ("sparkles", "Antigravity sandbox-bypass prompts", "Unsandboxed commands now surface in NotchIsland with Allow / Deny / Ask in app even in Auto mode."),
        ]),
        ("1.4.6", [
            ("arrow.down.circle.fill", "Refined Download card", "File-type icon, live download speed, elapsed time, and Quick Look preview when done."),
            ("battery.25", "Refined Low Battery alert", "Battery ring, time left, live wattage, and one-click Dim display."),
            ("sparkles", "Interactive Antigravity questions", "Answer options directly from the island or click Open in Antigravity to jump straight to the window."),
        ]),
        ("1.4.5", [
            ("sparkles", "Auto-mode friendly Antigravity", "Minor commands and edits run quietly without nagging; only questions and prompts surface in the island with Open in Antigravity."),
            ("gauge.with.dots.needle.67percent", "Agent-aware card footers", "Live agent cards show the matching provider's quota instead of Claude's."),
        ]),
        ("1.4.4", [
            ("sparkles", "Antigravity integration", "Live sessions, model quotas, and Allow / Deny / Ask in app prompts directly from the island."),
            ("chart.bar.fill", "Per-agent AI details", "Switching between Claude, Codex, and Antigravity updates limits, usage, and top projects together."),
            ("rectangle.stack", "Parallel conversations", "Run multiple Antigravity sessions at once; pending approvals stay visible and switch automatically."),
            ("cpu", "Honest System & Memory", "Top memory users include background processes, and CPU shows each app's share of the whole Mac."),
        ]),
        ("1.4.3", [
            ("calendar.badge.clock", "Next meeting by the notch", "Your next meeting and the weather on the closed island, with Join 2 minutes before a call."),
            ("video.fill", "New meeting card", "A countdown ring in the calendar's colour; Google events open in Google Calendar."),
            ("bolt.fill", "Charging scene", "Pick Charging in System while plugged in: sparks spiral over a dawn sky as it fills."),
            ("pawprint.fill", "A new friend every day", "A puppy, a bird, a robot and a panda join the cat, or keep your favourite."),
            ("person.3.fill", "Group chats", "WhatsApp groups show the group's name, with who said what inside."),
        ]),
        ("1.4.2", [
            ("sparkle", "A fresh look", "New Settings, System scenes, Updates, AI agents and Hub cards, all in SF Pro."),
            ("terminal", "Live agent cards", "Your prompt up top, what Claude or Codex is doing right now under it, with a soft glow."),
            ("timer", "Tomato focus timer", "A wind-up pomodoro whose dial turns and colour ripens; rounds can start on their own."),
            ("gauge.with.dots.needle.67percent", "Codex limits and alerts", "Flip between Claude and Codex limits, with a heads-up when you pass 90%."),
            ("bell.badge", "Calmer notifications", "A quiet list with chat bubbles, profile photos, stickers and call icons."),
            ("eye", "Quick Look", "Click or press space on a screenshot, recording or Vault file to preview it."),
            ("music.note.list", "Spotify and Amazon Music on the web", "Follows them in your browser, with a draggable timeline and better lyrics matching."),
        ]),
        ("1.4.1", [
            ("quote.bubble.fill", "Full lyrics view", "Five synced lines with karaoke fill, and a wave during instrumental breaks."),
            ("waveform.path", "Wavy timeline", "The progress line moves like a wave while music plays."),
            ("checkmark.shield", "Smarter approvals", "Answer in Claude's terminal and the island's card closes at once; reasons keep Claude working."),
        ]),
        ("1.4.0", [
            ("sparkle", "AI agents", "Approve commands, file edits and plans from the island, with one-tap reasons. Usage for the 5-hour window and the week."),
            ("cpu", "System and battery", "CPU cores, memory, network, top apps, and your charger's watts, health and cycles."),
            ("cat", "Cat companion", "A little cat by the notch that follows your pointer, naps, yawns and cheers."),
            ("quote.bubble", "Lyrics and live bars", "Synced lyrics, and bars and glow that move with the music."),
            ("hand.draw", "Gestures", "Scroll down to open, up to close, swipe on the player to skip."),
            ("rectangle.on.rectangle.slash", "Stays out of full screen", "The island hides over full-screen video and comes back on hover."),
        ]),
        ("1.3.2", [
            ("arrow.clockwise", "Check now works every time", "Updates › Check now always checks and always sees the newest version."),
        ]),
        ("1.3.1", [
            ("sparkles", "Feature tour", "A quick tour for new users. Replay it any time from Controls › Settings."),
            ("gift", "What's new", "After each update, this screen shows what changed."),
        ]),
        ("1.3.0", [
            ("drop.fill", "Glass or Frosted", "A new dark glass look with your adaptive tint."),
            ("square.grid.2x2", "Live Hub tiles", "Covers, Focus ring, next event and your last copy, right on the tiles."),
            ("rectangle.stack", "Swipe between activities", "Scroll or swipe through everything that's running."),
            ("tray.and.arrow.down", "Vault drop", "Drop files on the closed notch."),
            ("paintbrush", "Redesigned pages", "Music, Focus, Controls, Calendar, Clipboard, Capture and Notifications."),
            ("bolt", "Shortcuts", "Run your Apple Shortcuts from the island."),
        ]),
    ]
}

// MARK: - Presenting

enum TourWindow {
    private static var window: NSWindow?
    private static let seenKey = "lastSeenVersion"
    private static let tourKey = "tourDone"

    /// On launch: first install → tour; updated → What's New; otherwise nothing.
    static func showIfNeeded() {
        let d = UserDefaults.standard
        let current = Updater.shared.version
        let env = ProcessInfo.processInfo.environment
        if env["NI_TOUR"] != nil { show(.tour); return }
        if env["NI_WHATSNEW"] != nil { show(.whatsNew); return }
        let seen = d.string(forKey: seenKey)
        // Existing users from before the tour existed have settings but no "seen" version: treat as an update.
        let isExisting = d.object(forKey: "hubPinned") != nil || d.object(forKey: "hapticsEnabled") != nil || d.object(forKey: "hubKnown") != nil
        defer { d.set(current, forKey: seenKey) }
        if !d.bool(forKey: tourKey) && seen == nil && !isExisting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { show(.tour) }
        } else if seen != current, TourContent.whatsNew.contains(where: { $0.version == current }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { show(.whatsNew) }
        }
    }

    enum Kind { case tour, whatsNew }

    static func show(_ kind: Kind) {
        close()
        let view = TourView(kind: kind) { close() }
        let host = NSHostingView(rootView: view)
        let w = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 470),
                        styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.level = .floating
        w.isMovableByWindowBackground = true
        w.hidesOnDeactivate = false   // NSPanel hides when the app is inactive by default
        w.contentView = host
        w.center()
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        window = w
        if kind == .tour { UserDefaults.standard.set(true, forKey: tourKey) }
    }

    static func close() {
        window?.orderOut(nil)
        window = nil
    }
}

// MARK: - View

struct TourView: View {
    let kind: TourWindow.Kind
    var done: () -> Void
    @State private var index = 0
    @State private var forward = true
    @ObservedObject private var tint = Tint.shared

    private var pages: [TourPage] { TourContent.tour }
    private var page: TourPage { pages[index] }
    private var isLast: Bool { index == pages.count - 1 }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                HStack {
                    Text(kind == .tour ? "NotchIsland" : "What's new in NotchIsland \(Updater.shared.version)")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink2)
                    Spacer()
                    Button(kind == .tour && !isLast ? "Skip" : "Close") { done() }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 24).padding(.top, 18)
                if kind == .tour { tourBody } else { whatsNewBody }
            }
        }
        .frame(width: 640, height: 470)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
        .background(KeyCatcher { k in
            guard kind == .tour else { return }
            if k == 124 { next() } else if k == 123 { back() }
        })
    }

    private var accent: Color { kind == .tour ? page.color : tint.color }

    private var background: some View {
        ZStack {
            Color.black
            Rectangle().fill(.ultraThinMaterial).opacity(0.35)
            RadialGradient(colors: [accent.opacity(0.45), .clear], center: .top, startRadius: 10, endRadius: 360)
                .animation(.easeInOut(duration: 0.5), value: index)
            LinearGradient(colors: [.clear, accent.opacity(0.18)], startPoint: .center, endPoint: .bottom)
        }
    }

    // MARK: Tour

    private var tourBody: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(Array(pages.enumerated()), id: \.element.id) { i, p in
                    if i == index {
                        pageView(p)
                            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            HStack {
                HStack(spacing: 6) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule().fill(i == index ? Color.white : Color.white.opacity(0.25))
                            .frame(width: i == index ? 18 : 6, height: 6)
                            .onTapGesture { go(i) }
                    }
                }
                .animation(.spring(response: 0.35), value: index)
                Spacer()
                if index > 0 {
                    Button("Back") { back() }.buttonStyle(SecondaryButtonStyle())
                }
                Button(isLast ? "Get started" : "Next") { isLast ? done() : next() }
                    .buttonStyle(PillButtonStyle(fill: page.color, height: 32))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.bottom, 22)
        }
    }

    private func pageView(_ p: TourPage) -> some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [p.color.opacity(0.55), p.color.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.25)))
                    .shadow(color: p.color.opacity(0.6), radius: 24)
                Image(systemName: p.icon).font(.system(size: 40, weight: .semibold)).foregroundStyle(.white)
                    .symbolEffect(.bounce, value: index)
            }
            .frame(width: 92, height: 92)
            .padding(.top, 14)
            Text(p.title).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
            Text(p.text).font(.system(size: 13.5)).foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center).frame(maxWidth: 470).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(p.points.enumerated()), id: \.offset) { _, pt in
                    HStack(spacing: 10) {
                        Image(systemName: pt.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.color).frame(width: 20)
                        Text(pt.1).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(width: 400, alignment: .leading)
            .background(GlassTile(tint: nil, radius: 14))
            Spacer(minLength: 0)
        }
    }

    private func next() { if !isLast { go(index + 1) } }
    private func back() { if index > 0 { go(index - 1) } }
    private func go(_ i: Int) {
        guard i != index else { return }
        forward = i > index
        Haptics.tick()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { index = i }
    }

    // MARK: What's new

    private var whatsNewBody: some View {
        let current = Updater.shared.version
        let entries = TourContent.whatsNew.first(where: { $0.version == current }) ?? TourContent.whatsNew[0]
        let earlier = TourContent.whatsNew.filter { $0.version != entries.version }.prefix(1)
        return VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [tint.color.opacity(0.6), tint.color.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: tint.color.opacity(0.6), radius: 20)
                Image(systemName: "gift.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 70, height: 70).padding(.top, 8)
            Text("What's new").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    section(entries.version, entries.items)
                    ForEach(Array(earlier), id: \.version) { e in section(e.version, e.items) }
                }
                .padding(.horizontal, 24)
            }
            HStack {
                Button("Take the tour") { TourWindow.show(.tour) }.buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("Continue") { done() }
                    .buttonStyle(PillButtonStyle(fill: tint.color, height: 32))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.bottom, 22)
        }
    }

    private func section(_ version: String, _ items: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("VERSION \(version)").font(.system(size: 10, weight: .semibold)).kerning(0.7).foregroundStyle(Theme.ink3)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: it.0).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint.color).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.1).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(it.2).font(.system(size: 11)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
                    .background(GlassTile(tint: nil, radius: 12))
                }
            }
        }
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// ← / → for the tour.
private struct KeyCatcher: NSViewRepresentable {
    var onKey: (UInt16) -> Void
    func makeNSView(context: Context) -> NSView { V(onKey: onKey) }
    func updateNSView(_ v: NSView, context: Context) {}
    final class V: NSView {
        let onKey: (UInt16) -> Void
        init(onKey: @escaping (UInt16) -> Void) { self.onKey = onKey; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
        override func keyDown(with e: NSEvent) { onKey(e.keyCode) }
    }
}

/// Controls › Settings: replay the tour or see what's new.
struct TourRow: View {
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Tour and what's new").font(Theme.md(.semibold))
                Text("See what NotchIsland can do, or what changed in \(Updater.shared.version)").font(Theme.sm()).foregroundStyle(Theme.ink2)
            }
            Spacer()
            Button("What's new") { TourWindow.show(.whatsNew) }.buttonStyle(SecondaryButtonStyle())
            Button("Feature tour") { TourWindow.show(.tour) }.buttonStyle(PillButtonStyle(fill: Tint.shared.color, height: 26))
        }
    }
}
