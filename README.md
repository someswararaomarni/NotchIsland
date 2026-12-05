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

## Permissions

| Feature | Permission |
|---|---|
| Screenshots (other apps' windows) | Screen Recording |
| Music / Spotify controls | Automation (Apple Events) |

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
- [ ] Phase 2: screen recording (area, quality, system/mic audio), screenshot mini editor, scrolling capture
- [ ] Phase 3: YouTube / YT Music / Netflix, display brightness + mirror/extend, sounds & haptics
- [ ] Phase 4: live activities (Claude Code, calls, Pomodoro, downloads, AirPods, charging), calendar & reminders, clipboard, notes
- [ ] Phase 5: messages, smart home, your-app notifications, AI usage, lock-screen player, lyrics, Spotify extras

## License

MIT
