#!/bin/bash
# Full release: build → (notarize) → zip + dmg → GitHub release → update Homebrew cask.
#   scripts/release.sh 0.2.0
# Optional (paid Apple Developer account):
#   DEVELOPER_ID="Developer ID Application: Name (TEAMID)"
#   NOTARY_PROFILE=notchisland   # created once with: xcrun notarytool store-credentials notchisland
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version>}"
GH_USER="${GH_USER:-$(gh api user -q .login)}"
export VERSION

git diff --quiet && git diff --cached --quiet || { echo "Commit your changes first."; exit 1; }

scripts/build.sh

ZIP="dist/NotchIsland-$VERSION.zip"
DMG="dist/NotchIsland-$VERSION.dmg"
ditto -c -k --keepParent dist/NotchIsland.app "$ZIP"

if [ -n "${DEVELOPER_ID:-}" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "Notarizing…"
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple dist/NotchIsland.app
  rm "$ZIP" && ditto -c -k --keepParent dist/NotchIsland.app "$ZIP"
  NOTARIZED=1
fi

# Drag-to-Applications DMG for the website download.
STAGE=$(mktemp -d); cp -R dist/NotchIsland.app "$STAGE/"; ln -s /Applications "$STAGE/Applications"
hdiutil create -volname NotchIsland -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
if [ -n "${NOTARIZED:-}" ]; then xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait && xcrun stapler staple "$DMG"; fi

SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)

# In-app updates (Sparkle): sign the zip with the EdDSA key in the login keychain and publish appcast.xml.
SIGN=.sparkle-tools/sign_update
if [ ! -x "$SIGN" ]; then
  echo "Building Sparkle's sign_update…"
  xcodebuild -project .spm/checkouts/Sparkle/Sparkle.xcodeproj -scheme sign_update -configuration Release \
    -derivedDataPath .sparkle-tools/dd build -quiet CODE_SIGN_IDENTITY=- >/dev/null
  mkdir -p .sparkle-tools && cp .sparkle-tools/dd/Build/Products/Release/sign_update .sparkle-tools/
fi
ED=$("$SIGN" "$ZIP")             # → sparkle:edSignature="…" length="…"
BUILD_NUM=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" dist/NotchIsland.app/Contents/Info.plist)
NOTES_HTML="${NOTES_HTML:-<ul><li>Improvements and fixes.</li></ul>}"   # set NOTES_HTML for real notes
python3 - "$VERSION" "$BUILD_NUM" "$GH_USER" "$ED" "$NOTES_HTML" <<'PY'
import sys, os, datetime
v, build, user, ed, notes = sys.argv[1:]
url = f"https://github.com/{user}/NotchIsland/releases/download/v{v}/NotchIsland-{v}.zip"
item = f"""    <item>
      <title>NotchIsland {v}</title>
      <pubDate>{datetime.datetime.utcnow().strftime('%a, %d %b %Y %H:%M:%S +0000')}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{v}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<h3>NotchIsland {v}</h3>{notes}<p>Your settings and permissions stay as they are.</p>]]></description>
      <enclosure url="{url}" type="application/octet-stream" {ed} />
    </item>
"""
path = "appcast.xml"
if os.path.exists(path):
    t = open(path).read()
    t = t.replace("<language>en</language>\n", "<language>en</language>\n" + item, 1)
else:
    t = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>NotchIsland</title>
    <link>https://github.com/{user}/NotchIsland</link>
    <language>en</language>
{item}  </channel>
</rss>
"""
open(path, "w").write(t)
PY

# Update the cask. Unnotarized builds clear the quarantine flag on install (same as BudsBar).
if [ -n "${NOTARIZED:-}" ]; then PF=""; else
PF='
  # Not notarized: clear the download quarantine so macOS lets it open.
  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/NotchIsland.app"]
  end
'; fi
python3 - "$VERSION" "$SHA" "$GH_USER" "$PF" <<'PY'
import sys
v, sha, user, pf = sys.argv[1:]
t = open("Casks/notchisland.rb.template").read()
t = t.replace("__VERSION__", v).replace("__SHA256__", sha).replace("__GH_USER__", user).replace("__POSTFLIGHT__", pf)
open("Casks/notchisland.rb", "w").write(t)
PY

git tag "v$VERSION"
git push origin HEAD "v$VERSION"
NOTES=$(mktemp)
cat > "$NOTES" <<NOTES_EOF
## Install

**Homebrew**
\`\`\`bash
brew tap $GH_USER/notchisland https://github.com/$GH_USER/NotchIsland
brew trust $GH_USER/notchisland
brew install --cask notchisland
\`\`\`

**Or download** \`NotchIsland-$VERSION.dmg\` below, drag it to Applications, then **right-click › Open** the first time (the app isn't notarized yet; Homebrew handles this for you).

No Dock icon: hover the notch or press **⌥⌘N**. Turn on **Controls › Open at login**.

## Permissions (asked only when you use the feature)

Screen Recording (capture/record) · Full Disk Access (Notifications tab) · Calendars & Reminders · Automation (players, browsers) · Accessibility (Clear all in Notification Center) · Microphone (recording with mic) · Bluetooth (AirPods banner).
For browser media extras, enable **View › Developer › Allow JavaScript from Apple Events** in Chrome (Develop menu in Safari).

Full guide: https://github.com/$GH_USER/NotchIsland#readme

**macOS 14 Sonoma or later · Apple Silicon and Intel**
NOTES_EOF
gh release create "v$VERSION" "$ZIP" "$DMG" --title "NotchIsland $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"
git add Casks/notchisland.rb appcast.xml && git commit -m "Cask + appcast: NotchIsland $VERSION

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" && git push origin HEAD

echo
echo "Released $VERSION."
echo "Install:  brew tap $GH_USER/notchisland https://github.com/$GH_USER/NotchIsland && brew install --cask notchisland"
echo "Website:  https://github.com/$GH_USER/NotchIsland/releases/download/v$VERSION/NotchIsland-$VERSION.dmg"
