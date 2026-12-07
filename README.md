# NotchIsland

A Dynamic Island for the Mac notch: music, screenshots with a 20-item history, a 24-hour temporary vault, keep-awake and more.
Works on Macs with or without a notch. macOS 14+, Apple Silicon and Intel.

Design proposal: see the UI canvas shared in the project chat.

## Develop

Requires full **Xcode** (App Store).

```bash
scripts/bootstrap.sh      # installs XcodeGen, generates NotchIsland.xcodeproj
open NotchIsland.xcodeproj
```

The `.xcodeproj` is generated from `project.yml` and is not committed. Add new Swift files under `App/` and re-run `xcodegen generate`.

## Mouse & keyboard

| Action | Trackpad | Mouse / keyboard |
|---|---|---|
| Open the island | Hover the notch | Hover, or **⌥⌘N** (opens on the screen under the pointer) |
| Next / previous card | Swipe sideways | **‹ ›** buttons, mouse wheel over the top icon row, **← / →** |
| Jump to a card | Click an icon in the top row | Click an icon, or **1–7** |
| Close | Move the pointer away | Move away, click elsewhere, or **Esc** |

## Live activities

The island shows running tasks (AI agents, builds, downloads, timers) as a Live strip with progress rings.

**Claude Code:** Controls → ⤢ → *Claude Code live activity* → **Set Up**. This adds hooks to `~/.claude/settings.json` (a backup is saved next to it) that post each step to the island. When Claude needs permission the island opens on its card.

**Codex CLI:** progress (commands, edits, approval requests) shows automatically from Codex's session logs in `~/.codex/sessions`. Controls → **Set Up** under "Codex live activity" also adds a `notify` line to `~/.codex/config.toml` (backup kept) for the "finished" signal. Codex approvals are answered in the terminal.

**Anything else:** post JSON to the local server (127.0.0.1 only):

```bash
curl -X POST localhost:7777/activity -d '{"id":"deploy","title":"Deploy","subtitle":"v2.4","progress":0.4,"icon":"hammer","color":"blue"}'
curl -X POST localhost:7777/activity -d '{"id":"deploy","done":true}'      # finish (fades after 12 s)
curl -X POST localhost:7777/activity -d '{"id":"deploy","remove":true}'    # remove now
```

Fields: `id` (required), `title`, `subtitle`, `progress` 0–1, `icon` (SF Symbol), `color` (blue, green, orange, red, purple, pink), `needsInput`, `detail`, `done`, `remove`.

## Notifications from your own apps

```bash
curl -X POST localhost:7777/notify -d '{"app":"com.example.MyApp","title":"Deploy finished","body":"v2.4 is live"}'
```

`app` can be a bundle id (shows that app's icon) or any name.

## Permissions

| Feature | Permission |
|---|---|
| Screenshots (other apps' windows) | Screen Recording |
| Music / Spotify controls | Automation (Apple Events) |
| Notifications tab (all apps) | Full Disk Access (reads Notification Center locally) |
| Calendar & reminders | Calendars, Reminders |
| AirPods connect banner | Bluetooth |
| Dark mode toggle | Automation (System Events) |
| Screen recording | Screen Recording; Microphone if Mic is on (macOS 15+) |
| YouTube / YT Music / Netflix | Automation, plus "Allow JavaScript from Apple Events" in the browser (Chrome: View › Developer; Safari: Develop menu) |

## Release

```bash
scripts/release.sh 0.2.0
```

Builds a universal app, makes `NotchIsland-<v>.zip` (Homebrew) and `.dmg` (website), creates the GitHub release and updates `Casks/notchisland.rb`.

Without an Apple Developer account builds are ad-hoc signed; the cask clears the quarantine flag so it still opens. To notarize:

```bash
xcrun notarytool store-credentials notchisland   # once
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=notchisland scripts/release.sh 0.2.0
```

## Install (users)

```bash
brew tap someswararaomarni/NotchIsland https://github.com/someswararaomarni/NotchIsland
brew install --cask notchisland
```

## Roadmap

- [x] Phase 1: notch window, hover expand, music, screenshots + recent 20, temp vault, keep awake
- [x] Phase 2: screen recording (full/area/window, 720p–4K, system + mic audio), screenshot mini editor, YouTube / YT Music / Netflix browser controls
- [ ] Scrolling capture
- [ ] Phase 3: YouTube / YT Music / Netflix, display brightness + mirror/extend, sounds & haptics
- [x] Live activities: Claude Code hooks, local activity API, glass UI
- [x] Codex live activity (session logs + notify)
- [x] Allow / Deny Claude Code permission requests from the island (PermissionRequest hook)
- [x] Display controls (brightness built-in + external DDC beta, Mirror/Extend, Night Shift, Dark mode)
- [x] Live activities: downloads, charging, AirPods, Zoom/Meet calls, Pomodoro, meeting Join alerts
- [x] Calendar & reminders (type to add events), clipboard history, quick note
- [ ] Phase 4 leftovers: (calls, Pomodoro, downloads, AirPods, charging), calendar & reminders, clipboard, notes
- [ ] Phase 5: messages, smart home, your-app notifications, AI usage, lock-screen player, lyrics, Spotify extras

## License

MIT
