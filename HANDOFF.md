# NotchIsland: handoff

This is for an AI coding agent (or a person) taking this repo over cold. Read it first, then README.md and BACKLOG.md.
Everything here comes from the repo as of commit `7027131` (`v1.4.6`) on `main` (16 Dec 2026). Where something couldn't be confirmed from the code alone, it says so.

---

## 1. What the app is

NotchIsland is a "Dynamic Island" for the Mac notch. It is a menu-bar-less, Dock-less (`LSUIElement`) app that draws a black island over the MacBook notch (or a slim pill at the top of external displays). Hovering it, or pressing **⌥⌘N**, opens it.

What it shows and does (see README.md for the user-facing list):

- **Now playing** for any media source macOS knows about, with artwork, drag-to-seek, ±10 s, Skip ad / Skip intro for browser players, synced lyrics.
- **Live activities**: Claude Code (with Allow / Deny approvals answered from the island), Codex CLI and Codex in the ChatGPT app, **Antigravity** (live sessions, model quotas, interactive questions, Auto-mode friendly hooks), downloads (with live speed & Quick Look), screen recording, focus timer, calls, charging, AirPods, meeting countdowns, and anything posted to its local HTTP API.
- **Notifications** from every app (reads macOS Notification Center's database), grouped by app and chat.
- **Calendar and reminders** (EventKit), type an event in plain words, Join buttons.
- **Capture**: screenshots, a small editor, screen recording up to 4K.
- **Vault** (24-hour drop zone), **Clipboard** history (memory only) and a quick note, **Focus** (pomodoro, tomato timer), **System** scenes (CPU/RAM/battery/weather/charging), **AI** page (Claude and Codex plan limits and usage), **Controls** (brightness incl. external DDC, Mirror/Extend, Night Shift, Dark mode, keep awake, open at login).
- A small **companion** character and ambient info (next meeting, weather) next to the closed island.

Distribution: GitHub Releases (zip + dmg), a Homebrew cask that lives in this same repo, and in-app updates with Sparkle.

## 2. Tech stack and requirements

| | |
|---|---|
| Language | Swift 5 (`SWIFT_VERSION: "5.0"` in project.yml), plus one Objective-C file (`Bridge/NowPlayingBridge.m`) |
| UI | SwiftUI views hosted in AppKit `NSPanel`s |
| Project | **XcodeGen**: `project.yml` is the source of truth. `NotchIsland.xcodeproj` is generated and gitignored |
| Dependencies | **Sparkle** ≥ 2.6.0 (Swift Package), checked out into `.spm/` |
| Minimum OS | macOS 14.0 Sonoma (`deploymentTarget`, `LSMinimumSystemVersion`, cask `depends_on macos: :sonoma`) |
| Architectures | Universal (arm64 + x86_64) in Release |
| Toolchain | **Full Xcode is required** (bootstrap.sh refuses to run with only the Command Line Tools). Exact Xcode version isn't pinned anywhere; anything that builds a macOS 14 target with Swift 5 mode should do. Unclear which Xcode the owner uses |
| Tests | **None.** There is no test target |
| CI | **None.** No `.github/workflows` |
| Bundle id | `app.notchisland.NotchIsland` |
| License | MIT |

Frameworks used across `App/`: AppKit, SwiftUI, EventKit, ScreenCaptureKit, AVFoundation, CoreLocation, Network (`NWListener`), Carbon (hot key), SQLite3 (Notification Center db), Quartz/QuickLook, IOKit (battery/DDC), Security (Keychain).

## 3. Build and run

```bash
scripts/bootstrap.sh          # one time: installs XcodeGen with Homebrew and generates NotchIsland.xcodeproj
open NotchIsland.xcodeproj    # then Run (⌘R) for a debug build
INSTALL=1 scripts/build.sh    # signed universal Release build into dist/, copied to /Applications and relaunched
```

Things to know:

- **Edit `project.yml`, never `Resources/`.** XcodeGen writes `Resources/Info.plist` and `Resources/NotchIsland.entitlements` from project.yml, and `Resources/` is gitignored. New usage descriptions, entitlements or settings go in project.yml, then re-run `xcodegen generate` (build.sh does this for you).
- `build.sh` picks a signing identity in this order: `$DEVELOPER_ID`, a "Developer ID Application" cert, an "Apple Development" cert, then ad-hoc `-`. **With ad-hoc signing, macOS forgets permissions (Full Disk Access, Screen Recording…) on every build**, so use an Apple Development identity on the dev Mac.
- `build.sh` sets the version from `MARKETING_VERSION` in project.yml and the build number from the current date/time (`YYYYMMDDHHMM`). Sparkle compares build numbers, so keep that scheme.
- Swift packages are cached in `.spm/`; build.sh skips package resolution if Sparkle is already there.
- The app has no Dock icon. After launching, hover the notch.

### Debug switches (environment variables)

| Variable | Effect |
|---|---|
| `NI_EXPANDED=music\|screenshots\|vault\|controls\|notifications\|calendar\|clipboard` | Opens the island on launch |
| `NI_ROUTE=hub\|now\|<page name prefix>` | With NI_EXPANDED, opens a given route/page (e.g. `NI_ROUTE=controls`) |
| `NI_EDIT=/path/to.png` | Opens the screenshot editor on that image at launch |
| `NI_DROP`, `NI_DROP_FILES` | Shows the Vault drop zone (NotchPanel.swift) |
| `NI_LYRICS` | Lyrics debugging (MusicExtras.swift) |
| `NI_CODEX_DIR` | Overrides the Codex sessions folder (Codex.swift) |
| `NI_PIN` | Enables the `/debug/*` HTTP routes: `/debug/update-check`, `/debug/seek`, `/debug/pending`, `/debug/answer`, `/debug/display` |

## 4. Releasing (owner's Mac only)

`scripts/release.sh <version>` does the whole release:

1. Refuses to run with uncommitted changes, then runs build.sh.
2. Optionally notarizes if `DEVELOPER_ID` and `NOTARY_PROFILE` are set (the owner has no paid Apple Developer account, so releases are **not notarized**).
3. Makes `dist/NotchIsland-<v>.zip` and `.dmg`.
4. Builds Sparkle's `sign_update` and signs the zip with the **EdDSA private key in the owner's login keychain**. This key exists only on the owner's Mac. Without it, in-app updates can't be published. `SUPublicEDKey` in project.yml must never change, or every installed copy stops accepting updates.
5. Prepends an `<item>` to `appcast.xml` (release notes come from the `NOTES_HTML` env var; otherwise a generic line).
6. Writes `Casks/notchisland.rb` from `Casks/notchisland.rb.template` (adds a postflight that clears quarantine because the app isn't notarized).
7. Tags `v<version>`, pushes, creates the GitHub release with `gh`, commits "Cask + appcast: NotchIsland <v>" and pushes.

Before a release, by convention (see history): bump `MARKETING_VERSION` in project.yml, add the version's entry to `TourContent.whatsNew` in `App/Tour.swift` (the What's New sheet), and commit as "Version x.y.z and what's new".

The appcast is served from `raw.githubusercontent.com/.../main/appcast.xml` (`SUFeedURL`), so pushing `main` is what publishes an update. BACKLOG notes that GitHub's raw CDN can serve the old appcast for a few minutes after a release.

## 5. Project structure

```
App/            all Swift sources (one flat folder, ~15k lines)
Bridge/         NowPlayingBridge.m, built as libNowPlayingBridge.dylib
Resources-src/  Assets.xcassets (app icon)
Casks/          Homebrew cask and its template (this repo is the tap)
scripts/        bootstrap, build, release, make-icon
appcast.xml     Sparkle update feed
project.yml     XcodeGen spec (targets, Info.plist keys, entitlements, version)
BACKLOG.md      known issues and ideas (last updated 8 Dec, after 1.4.1)
```

### Key files in `App/`

| File | What it holds |
|---|---|
| `App.swift` | `@main`, `AppDelegate`: one island per display, starts every service, ⌥⌘N, "needs attention" pop-open, debug env vars |
| `NotchPanel.swift` | `IslandState` (expanded, route, focused activity…), `NotchGeometry` (notch size per screen), `NotchPanel` (the `NSPanel`: hover open/close, drag-and-drop, full-screen hiding) |
| `LivingIsland.swift` (1.6k lines) | The current open-island UI: `Route` (`.now`, `.hub`, `.detail(Page)`), `LivingLayout` (open size per route; the shape morphs between sizes), Hub, top bar, `AgentCard` |
| `IslandView.swift` (2.2k lines) | Design tokens (`Theme`, `Motion`, button styles), `IslandView`/`CompactView` (closed island), the `Page` enum (every tool, icon, name), and most tool pages: Music, Screenshots, Vault, Controls, Settings sidebar, Notifications, chat bubbles |
| `Activities.swift` | Live-activity model (`LiveActivity`, `Approval`, `ActivityCenter`), `ClaudeHookMapper`, `GenericActivityMapper`, **`LocalServer`** (HTTP on 127.0.0.1:7777), `ClaudeHookInstaller` (edits `~/.claude/settings.json`) |
| `AIAgents.swift`, `AgentsScene.swift` | Approval card UI (including interactive `.question` options), `AIUsage` (scans local Claude, Codex, and Antigravity logs), AI page ("Aurora" design switching Limits, Usage, and Top projects/sessions per provider) |
| `PlanLimits.swift` | Claude plan 5-hour/7-day limits (opt-in; Keychain + Anthropic usage endpoint), approval log, WhatsApp reply test mode row |
| `Codex.swift`, `CodexApp.swift`, `CodexLimits.swift` | Codex CLI session-log watcher + `notify` setup, Codex in the ChatGPT app (reads `~/.codex/sqlite/codex.db` read-only), Codex rate limits |
| `Antigravity.swift` | `AntigravityDaemon` (`~/.gemini/antigravity/daemon/*.json`), `AntigravityLimits` (`GetUserStatus`), `AntigravityWatcher` (`ListConversations`), `AntigravityHookMapper` (`/hook/antigravity` & `/hook/antigravity-permission`), `AntigravitySetup` (`~/.gemini/config/hooks.json`) |
| `Notifications.swift` | `NotificationStore` (reads `~/Library/Group Containers/group.com.apple.usernoted/db2/db` with SQLite, needs Full Disk Access), `ReplyService` (Messages/WhatsApp replies), `AXFind` (Accessibility helpers) |
| `NowPlaying.swift` + `Bridge/NowPlayingBridge.m` | System-wide Now Playing through MediaRemote. macOS only lets Apple-signed processes use MediaRemote, so the dylib is loaded **inside `/usr/bin/perl`** and talks JSON lines over stdout/argv |
| `Services.swift` | `ScreenshotStore`, `VaultStore`, `KeepAwake`, `MusicSource`, `MusicController` |
| `BrowserMedia.swift` | YouTube / YT Music / Netflix / Prime / Spotify web etc. via JavaScript run through AppleScript (needs "Allow JavaScript from Apple Events") |
| `MusicExtras.swift` | `LyricsStore` (LRCLIB), `AudioLevels` (ScreenCaptureKit audio for live bars), big lyrics, instrumental break |
| `Productivity.swift`, `ExtraViews.swift`, `MeetingCard.swift` | `CalendarStore` (EventKit), `ClipboardHistory`; Calendar, Clipboard, Display and Pomodoro views; meeting card |
| `SystemActivities.swift` | Automatic activity sources: downloads, power, AirPods, calls, `Pomodoro` |
| `System.swift`, `SystemScenes.swift`, `ChargingScene.swift` | `SystemMonitor` (CPU, memory, network, battery), System page, Solar/Weather/Charging scenes |
| `Ambient.swift`, `Companion.swift` | Closed-island extras: next meeting and weather (Open-Meteo), the companion character |
| `Display.swift` | Brightness (built-in, external via DDC, software dim), Mirror/Extend, Night Shift, Dark mode |
| `ScreenRecorder.swift`, `Editor.swift`, `QuickLook.swift`, `ScrollCapture.swift` | Recording, screenshot editor, Quick Look, scrolling capture (**not wired in**) |
| `Updater.swift`, `UpdatesScene.swift`, `Tour.swift` | Sparkle wrapper (shows updates as an island activity), Updates page, first-run tour and What's New |
| `Appearance.swift`, `Tint.swift`, `Haptics.swift`, `HotKey.swift`, `TomatoTimer.swift` | Appearance settings, feedback sounds, Shortcuts page, Vault drop UI; adaptive accent colour; trackpad haptics; Carbon ⌥⌘N; tomato timer |

## 6. Architecture and data flow

- **Startup** (`AppDelegate.applicationDidFinishLaunching`): builds one `NotchPanel` + `IslandState` per screen (rebuilt on display changes), then starts `LocalServer`, `SystemActivities`, `CodexWatcher`, `CodexAppWatcher`, `Updater`, `CalendarStore`, `ClipboardHistory`, `ShortcutsStore`, `AudioLevels`, the hot key, and cleans expired Vault files.
- **State**: mostly `final class … : ObservableObject` singletons (`.shared`) with `@Published` properties, observed by SwiftUI views. Settings are in `UserDefaults` / `@AppStorage` (keys like `hubPinned`, `focusMinutes`, `planLimits`, `weatherCity`, `companionSpecies`, `notifFilter`…).
- **Navigation**: `IslandState.route` is `.now` (the most important running activity, else music), `.hub` (tool tiles), or `.detail(Page)`. `LivingLayout.size` sets the open size per route. Reopening within 10 minutes returns to the last route.
- **Live activities**: every source pushes into `ActivityCenter.shared`:
  - Claude Code hooks → `POST /hook/claude` and the held `POST /hook/claude-permission` (the HTTP reply is Claude's Allow/Deny decision; if the client hangs up, the card closes as "answered elsewhere").
  - Codex CLI → session logs in `~/.codex/sessions`, plus Claude-style hooks in `~/.codex/hooks.json` that post to `/hook/claude?agent=codex` and `/hook/claude-permission?agent=codex`. A `notify` line for `config.toml` that posts to `/hook/codex` is still in Codex.swift.
  - Antigravity → `AntigravityWatcher` polls `ConversationService/ListConversations` via `~/.gemini/antigravity/daemon/*.json`; `AntigravityLimits` polls `LanguageServerService/GetUserStatus`; hooks in `~/.gemini/config/hooks.json` post to `/hook/antigravity` and `/hook/antigravity-permission` (Auto-mode friendly by default: minor commands/edits pass through immediately with `{"decision":"allow"}`, while `ask_question` prompts surface with clickable options and **Open in Antigravity**).
  - Your own scripts → `POST /activity`, `POST /notify` (fields in README).
  - System sources (downloads via `DownloadCard`, low battery/power via `PowerCard`, AirPods, calls, pomodoro, updates).
  - When an activity needs input, the island pops open on its card for 6 s (cancellable timer; stays open while any activity has `needsInput`, not over full-screen apps).
- **Local HTTP server**: `NWListener` on port 7777, loopback only, `acceptLocalOnly`, running on `.userInteractive` QoS for instant hook popups. Hand-written HTTP parsing in `LocalServer.parse`.
- **Network calls the app makes** (everything else is local): `api.open-meteo.com` and its geocoding API (weather), `lrclib.net` (lyrics), `api.anthropic.com/api/oauth/usage` (opt-in plan limits), GitHub raw (appcast).
- **Files it writes**: `~/Library/Application Support/NotchIsland/Vault` and `vault-created`, `~/.claude/settings.json` (only on Set Up, backup `*.notchisland-backup`), `~/.codex/hooks.json` (only on Codex Set Up, backup kept), `~/.gemini/config/hooks.json` (only on Antigravity Set Up, `"notchisland"` key, backup kept).
- **README is out of date on Codex Set Up**: it says Set Up adds a `notify` line to `~/.codex/config.toml`, but `CodexSetup.install()` now writes `~/.codex/hooks.json` and says it doesn't touch config.toml (commit 55f3e63). Codex approvals can now be answered from the island too ("no Always allow" for Codex).

## 7. Current state

- **Latest release: 1.4.6** (tag `v1.4.6`, 15 Dec 2026, commit `7027131`). Tags exist for 1.0.0 through 1.4.6.
- **Tested & verified on macOS 27.3** (`26C62`, Xcode `27.2` / `27B52`):
  - `xcodebuild` Debug & universal Release builds (`INSTALL=1 scripts/build.sh`) and `scripts/release.sh 1.4.6` succeeded.
  - Note for AI agents: `xcodebuild`, `git commit`/`push`, and `localhost` `curl` checks require `BypassSandbox: true` in Antigravity's terminal sandbox (sandbox blocks `/var/folders/.../clang/ModuleCache`, `.git/index.lock`, and loopback ports).
  - `NowPlayingBridge` (`libNowPlayingBridge.dylib` via `/usr/bin/perl`), `LocalServer`, Antigravity daemon discovery, and Notification Center DB path all verified on macOS 27.3.
- **Switching Antigravity accounts (same macOS user)**:
  - Everything in this repo (`/Users/somesh/Desktop/Projects/NotchIsland`), git remote (`origin` → `someswararaomarni/NotchIsland`), `gh` CLI auth, Xcode signing identity (`Apple Development: someswararaomarni@gmail.com (2AT96B4DT8)`), and the Sparkle EdDSA private key in the macOS login keychain are **unaffected** by logging out of one Antigravity Google account and logging into another.
  - `AntigravityWatcher`, `AntigravityLimits`, and `~/.gemini/config/hooks.json` are local and account-agnostic — they automatically pick up the newly logged-in Antigravity account's sessions and quotas.
  - Do **not** alter `SUPublicEDKey`, `SUFeedURL`, or `PRODUCT_BUNDLE_IDENTIFIER` (`app.notchisland.NotchIsland`) in `project.yml`.

### Known issues and half-done work (from BACKLOG.md and the code)

- **Amazon Music web**: timeline drag and ±10 s don't seek yet.
- **Notification replies** (not announced in release notes): Messages reply unconfirmed with real notifications; WhatsApp reply works by opening WhatsApp, searching the chat by name and pasting via Accessibility, not confirmed working; group chats may match the wrong chat; other apps only copy the reply. Settings has a "Reply test mode" (`replyDryRun`) that types without pressing Return.
- **Claude approvals answered in the terminal**: the card closes when Claude hangs up the hook request; still to be confirmed in a real session. Settings shows the last 4 approval outcomes to help check.
- **Plan-limit percentages**: built and opt-in, but the usage endpoint's response format and the Keychain item name were **not verified** on the dev Mac.
- **Codex CLI approvals**: tested end to end except answering in Codex's own terminal and the island icon.
- **Codex limits**: BACKLOG says parsing rate limits from Codex session data isn't done, but `CodexLimits.swift` exists and 1.4.2 notes mention "Codex limits next to Claude's". BACKLOG is probably out of date on this; check the code.
- **Scrolling capture**: `App/ScrollCapture.swift` is complete but not wired in. To enable it, add a `scrolling` case to `CaptureMode` in `Services.swift` (comment at line 10).
- **Light mode** was removed; some views still hard-code white text.
- **Not notarized**: new users must right-click › Open (Homebrew clears quarantine for them).
- **Probably dead code**: `AIPageClassic` (AIAgents.swift) looks like the older AI page; only its `prettyModel` helper is used elsewhere. `IslandTab` and `IslandState.focused` (the old 4-part grid) are still referenced by the `NI_EXPANDED` debug path; unclear whether anything else still needs them. Confirm before deleting.
- No `TODO`/`FIXME` comments in the code; BACKLOG.md is the to-do list.

### Ideas not built yet (BACKLOG.md)

Music up-next queue, like/add to playlist, volume and output switch, sleep timer; timer/stopwatch, screen-region watcher, Finder copy progress, build/test result activities; OCR copy, QR scan, colour picker, camera mirror, ports list, mic mute, clean URLs; meeting mode, daily summary, natural-language reminders; island themes, sound packs, hold-to-allow and auto-allow for approvals, Stop button on the Claude card (Ctrl-C to its terminal), website/demo video.

Decided against: sound output switcher, light appearance, window management, mouse tweaks, cleaners.

## 8. Conventions

- **Commit messages**: short, present tense, often `Area: what changed` (e.g. `Agent card: B3 glow pill buttons`). Releases: `Version x.y.z and what's new`, then `Cask + appcast: NotchIsland x.y.z` (written by release.sh).
- **Design codes** in commits and doc comments (A1, B3, C1, C2, E2, H9, H10, N13, S1, U1, Y5, Y9, "Aurora", "Horizon") refer to design explorations kept in a local `designs/` folder, which is **gitignored and not in the repo**. Treat the current code as the spec.
- Tried-and-reverted styles: "Orbit" and "Mix" island styles were added and reverted on 9 Dec. Don't bring them back without asking.
- Typography: SF Pro everywhere; monospaced only for code.
- Dark appearance only (Glass / Frosted surfaces).
- Permissions are requested only when the feature that needs them is first used. Keep it that way, and add any new usage-description key to project.yml.
- New tools: add a case to `Page` in IslandView.swift (icon, name), add it to `Page.tools`, give it a size in `LivingLayout.baseSize`, and a view in the detail switch in LivingIsland.swift. Users pin tools in the Hub (`hubPinned`).
- User-facing text is plain and short (see README and Tour.swift); release notes go into Tour.swift's `whatsNew` and `NOTES_HTML` for the appcast.
- Privacy promise in README: everything processed on the Mac. Don't add analytics or new network calls without the owner's say-so.

## 9. Suggested next steps

1. Update `BACKLOG.md` (it predates 1.4.2–1.4.6; Codex limits & Antigravity integration are now shipped) and `README.md` (Codex `hooks.json` + Antigravity integration).
2. Confirm the remaining unverified items: Claude plan-limit endpoint and Keychain item, Claude approvals answered in the terminal, WhatsApp/Messages replies.
3. Finish Amazon Music web seeking.
4. Wire in Scrolling capture if the owner still wants it (it was put on hold on purpose).
5. Consider a small test target for pure logic (`ClaudeHookMapper`, `AntigravityHookMapper`, `LocalServer.parse`, `ClaudeHookInstaller` JSON merge), since there are no tests today.

## 10. Things to be careful with

- `ClaudeHookInstaller`, `CodexSetup`, and `AntigravitySetup` rewrite `~/.claude/settings.json`, `~/.codex/hooks.json`, and `~/.gemini/config/hooks.json`. Keep the backup step and the "keep everything already there" merge.
- The local server must stay loopback-only.
- Don't change `SUPublicEDKey`, `SUFeedURL` or the bundle id; installed copies depend on them.
- Releasing, tagging and pushing to `main` publish to real users (Sparkle feed and Homebrew cask). Check with the owner before doing either.
