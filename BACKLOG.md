# NotchIsland backlog

Last updated: 21 Dec 2026 (after 1.4.9)

## Needs finishing / known issues

- **Amazon Music web: timeline drag and ±10 s** don't seek yet (its player isn't a normal media element). Spotify web seeking works by clicking its own timeline; do the same for Amazon once its timeline element is identified (needs an Amazon tab open to inspect).

- **Notification replies** (not in release notes yet)
  - Messages: sends via AppleScript; not confirmed with real notifications (needs the chat id in `thre`).
  - WhatsApp: notifications only carry a private `@lid` id, so the island opens WhatsApp, searches the chat by name and pastes. Rebuilt to fill fields via Accessibility and post keys only to WhatsApp; not yet confirmed working.
  - Group chats: name matching may pick the wrong chat.
  - Other apps: reply is copied and the app opened (no send).
  - Reply test mode (Settings) types the WhatsApp reply without pressing Return, for safe testing.
- **Claude approvals**: Settings now lists the last 4 outcomes (Allowed / Sent back / Answered in Claude). Use it to confirm the next two items.
- **Claude approvals answered in the terminal**: the card closes when Claude hangs up the request; assumes Claude cancels the hook when you answer there. Confirm in a real session.
- **Quick-reason guidance**: Claude decides how to act on it; confirm it keeps working after "Explain first", "Not now" etc.
- **Plan-limit percentages**: built (opt-in in Settings › Claude plan limits). Not yet confirmed: the usage endpoint's answer format and the Keychain item name were not verified on the dev Mac.
- **Codex CLI approvals**: tested end to end with real `codex exec` runs (Allow → command ran; "Not now" → Codex skipped it and finished the task). Still to test: answering in Codex's own terminal (card should close) and the island icon (shows the launching app's icon).
- **Codex limits**: shipped (`CodexLimits.swift`, shown alongside Claude & Antigravity in AI agents).
- **Scrolling capture**: `App/ScrollCapture.swift` exists, not wired in (on hold).
- **Light mode**: removed; some views still have hard-coded white text if it ever returns.
- **Battery temperature**: not exposed by this Mac's battery; skipped.
- **Up-to-date check right after a release**: GitHub's raw CDN can serve the old appcast for a few minutes.
- **Notarization**: unsigned by Developer ID, so new users need right-click › Open (needs paid Apple Developer account).

## Ideas not built yet

### Music
- Up next queue (YT Music / Spotify)
- Like / add to playlist
- Volume slider and output switch (Bluetooth / built-in only)
- Sleep timer

### Live activities
- Timer and stopwatch (with laps)
- Watch a screen region (alert on change)
- Finder copy progress
- Build / test results (Xcode, npm, Gradle)

### Quick tools
- Copy text from screen (OCR) and QR scan
- Colour picker
- Camera mirror
- Ports (list and stop local servers)
- Mute microphone (red dot in the pill)
- Clean URLs / paste as plain text

### Calendar and productivity
- Meeting mode (Join + mic/camera check + Do Not Disturb)
- Daily summary card
- Smart reminders in plain words ("in 2 hours")

### Polish
- Weather tile with animated sky
- Island themes (accent style, glow strength)
- Sound packs
- Approval extras: hold-to-allow for risky commands, countdown auto-allow for safe tools (opt-in)
- Stop button on the Claude working card (Ctrl-C to its terminal)
- Website, demo video, opt-in crash reports and feedback

## Removed / decided against
- Sound output switcher (Samsung HDMI audio can't be switched)
- Light appearance (dark only, Glass / Frosted)
- Window management, mouse tweaks, cleaners (out of scope)
