# NotchIsland

A Dynamic Island for your Mac's notch. It shows what's playing, what's running and what's next, and gives you quick tools, all from the top of the screen.

Works on MacBooks with a notch and on any external display (where it appears as a slim pill at the top). macOS 14 Sonoma or later, Apple Silicon and Intel.

## What it does

| | |
|---|---|
| **Now playing** | Any media macOS knows about: Spotify, Apple Music, YouTube, YT Music, Netflix, Prime Video, Hotstar, VLC… Artwork, progress you can drag, ±10 s, Skip ad / Skip intro |
| **Live activities** | Claude Code (with **Allow / Deny** from the island), Codex, **Antigravity** (live sessions, quotas, interactive questions), downloads, screen recording, focus timer, calls, charging, AirPods, meeting countdowns |
| **Notifications** | Every app's notifications in one place, grouped by app and by chat |
| **Calendar** | Your week (iCloud, Google, Outlook…), type an event in plain words, reminders, Join buttons, a countdown before each event |
| **Capture** | Screenshots (full, area, window) including ones taken with ⌘⇧3/4/5, a mini editor, screen recording up to 4K with system sound and mic |
| **Vault** | A drop zone for files that clears itself after 24 hours |
| **Clipboard** | Your last 30 copies (kept in memory only) and a quick note |
| **Focus** | Pomodoro timer with custom lengths |
| **Controls** | Brightness (built-in and external), Mirror/Extend, Night Shift, Dark mode, Keep awake, haptics, open at login |

## Install

### With Homebrew (recommended)

```bash
brew tap someswararaomarni/notchisland https://github.com/someswararaomarni/NotchIsland
brew trust someswararaomarni/notchisland     # newer Homebrew asks you to trust third-party taps once
brew install --cask notchisland
```

Then open **NotchIsland** from Applications.

### Updates

NotchIsland checks for updates once a day. When one is out, the island shows **Update available** with an **Update** button: it downloads, installs and relaunches in one click. Your settings, data and permissions stay as they are. You can also use **Controls › Updates › Check now**, or turn automatic checks off there.

(Updating from 1.0.0 to 1.1.0 is a one-time manual step: `brew upgrade --cask notchisland` or download the new DMG.)

### Or download

1. Download **NotchIsland-x.y.z.dmg** from [Releases](https://github.com/someswararaomarni/NotchIsland/releases/latest).
2. Open it and drag **NotchIsland** to **Applications**.
3. The first time, **right-click NotchIsland › Open › Open**. (Or: System Settings › Privacy & Security › scroll down › **Open Anyway**.) This is needed because the app isn't notarized by Apple yet; Homebrew does this step for you.

### First launch

- There's no Dock icon. Look at the **top of the screen**: hover over the notch (or the pill on an external display) to open the island.
- Or press **⌥⌘N** from anywhere.
- Turn on **Controls › Open at login** so it starts with your Mac.

## Permissions

NotchIsland asks for each permission **only when you use the feature that needs it**. You can skip any of them; only that feature stops working. Everything is processed **on your Mac**: nothing is sent anywhere.

All of these are in **System Settings › Privacy & Security**.

| Permission | Needed for | When it's asked | If you skip it |
|---|---|---|---|
| **Screen & System Audio Recording** | Screenshots of other apps' windows, screen recording | First Capture or Record | Captures show only your wallpaper/menu bar; recording won't start |
| **Full Disk Access** | The Notifications tab (reads macOS Notification Center's database) | Notifications tab › **Allow** (add NotchIsland with **+**) | Only notifications sent to NotchIsland itself are shown |
| **Calendars** | Calendar page, event countdowns, Join buttons | Calendar › **Connect** | Calendar tile shows "Tap to connect" |
| **Reminders** | Reminders list, checking them off | Calendar › **Connect** | Reminders column stays empty |
| **Automation** (per app: Music, Spotify, Chrome, Safari, Arc, Brave, Edge, System Events) | Controlling players and browser tabs, Dark mode fallback | The first time you use each one | That app's controls don't respond |
| **Accessibility** | **Clear all** also clearing macOS Notification Center | First **Clear all** | Clear all only clears the island |
| **Microphone** | Recording with **Microphone** on | First recording with Mic | Recording works without your voice |
| **Bluetooth** | AirPods/headphones connect banner with battery | First Bluetooth connection | No connect banner |

### One browser setting (for YouTube, Netflix, Prime, Hotstar controls)

To use ±10 s, seek, Skip ad, Skip intro and exact titles for web players, allow the browser to accept commands:

- **Chrome / Arc / Brave / Edge:** menu bar **View › Developer › Allow JavaScript from Apple Events**
- **Safari:** Safari › Settings › Advanced › **Show features for web developers**, then **Develop › Allow JavaScript from Apple Events**

Without it, play/pause/next still work through macOS; only the extras need this.

### Optional integrations

- **Claude Code:** Controls › Settings › **AI** › **Claude Code** › **Set Up**. Adds hooks to `~/.claude/settings.json` (backup kept). Shows each step and lets you **Allow / Deny** permission requests from the island. **Remove** undoes it.
- **Codex CLI:** progress and rate limits appear automatically from `~/.codex/sessions`. Controls › Settings › **AI** › **Codex CLI** › **Set Up** adds hooks to `~/.codex/hooks.json` (backup kept) so approvals can be answered from the island too.
- **Antigravity:** running sessions and model quotas sync automatically from Antigravity's local daemon. Controls › Settings › **AI** › **Antigravity** › **Set Up** adds hooks to `~/.gemini/config/hooks.json` (backup kept) for interactive questions and unsandboxed command prompts.
- **Google Calendar:** add your Google account in System Settings › **Internet Accounts** (with Calendars on), then press **Connect**. NotchIsland never sees your Google password.

## Using it

| Action | Trackpad | Mouse / keyboard |
|---|---|---|
| Open | Hover the notch | Hover, or **⌥⌘N** |
| See what's playing / running | Opens on **Now** automatically | same |
| All tools | Grid button (top right) | Grid button, **→**, or scroll down over the top bar |
| Open a tool | Click its tile | Click, or **1–8** |
| Back / close | ‹ Back, or move away | **Esc** (back, then close) |
| Customise the Hub | Right-click a tile › Pin / Unpin / Move | same |

## For your own apps and scripts

The island listens on `127.0.0.1:7777` (your Mac only):

```bash
# a live activity with a progress ring
curl -X POST localhost:7777/activity -d '{"id":"deploy","title":"Deploy","subtitle":"v2.4","progress":0.4,"icon":"hammer","color":"blue"}'
curl -X POST localhost:7777/activity -d '{"id":"deploy","done":true}'
# a notification
curl -X POST localhost:7777/notify -d '{"app":"com.example.MyApp","title":"Deploy finished","body":"v2.4 is live"}'
```

Activity fields: `id` (required), `title`, `subtitle`, `progress` 0–1, `icon` (SF Symbol), `color` (blue, green, orange, red, purple, pink), `app` (bundle id for its icon), `needsInput`, `detail`, `done`, `remove`.

## Uninstall

```bash
brew uninstall --zap --cask notchisland
```

Or drag NotchIsland from Applications to the Trash. If you used Claude Code / Codex **Set Up**, press **Remove** first (or restore the `.notchisland-backup` files). You can also remove NotchIsland from the lists in System Settings › Privacy & Security.

## Build from source

Requires Xcode.

```bash
scripts/bootstrap.sh          # installs XcodeGen and generates NotchIsland.xcodeproj
INSTALL=1 scripts/build.sh    # signed Release build, installed to /Applications
scripts/release.sh 1.0.0      # zip + dmg, GitHub release, Homebrew cask
```

`build.sh` signs with a *Developer ID* certificate if you have one, otherwise your free *Apple Development* certificate (Xcode › Settings › Accounts). To notarize: `DEVELOPER_ID="Developer ID Application: …" NOTARY_PROFILE=notchisland scripts/release.sh 1.0.0`.

## License

MIT
