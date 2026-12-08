#!/bin/bash
# Builds a universal Release NotchIsland.app into dist/ and signs it.
#   scripts/build.sh                 # sign with the best identity found
#   INSTALL=1 scripts/build.sh       # …and install to /Applications (relaunches the app)
#   VERSION=0.2.0 scripts/build.sh
#
# Signing identity, in order of preference:
#   1. $DEVELOPER_ID if set
#   2. "Developer ID Application: …"  (paid program; can be notarized)
#   3. "Apple Development: …"         (free Apple ID in Xcode › Settings › Accounts; stable on your Mac)
#   4. ad-hoc "-"                     (permissions like Full Disk Access reset on every build)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-$(grep -m1 MARKETING_VERSION project.yml | sed -E 's/.*"(.*)".*/\1/')}"
BUILD="${BUILD:-$(date +%Y%m%d%H%M)}"

pick_identity() {
  local ids; ids=$(security find-identity -v -p codesigning 2>/dev/null)
  local dev; dev=$(echo "$ids" | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"')
  local ad;  ad=$(echo "$ids"  | grep -o '"Apple Development: [^"]*"'       | head -1 | tr -d '"')
  if [ -n "$dev" ]; then echo "$dev"; elif [ -n "$ad" ]; then echo "$ad"; else echo "-"; fi
}
IDENTITY="${DEVELOPER_ID:-$(pick_identity)}"
TS="--timestamp"; [ "$IDENTITY" = "-" ] && TS="--timestamp=none"

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate --quiet

rm -rf build dist && mkdir -p dist
# Swift packages (Sparkle) live in .spm so they aren't re-downloaded every build.
RESOLVE=""; [ -d .spm/checkouts/Sparkle ] && RESOLVE="-disableAutomaticPackageResolution"
xcodebuild -project NotchIsland.xcodeproj -scheme NotchIsland -configuration Release \
  -derivedDataPath build -clonedSourcePackagesDirPath .spm $RESOLVE -destination 'generic/platform=macOS' \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
  ONLY_ACTIVE_ARCH=NO build -quiet

APP_SRC="build/Build/Products/Release/NotchIsland.app"
[ -d "$APP_SRC" ] || { echo "Build failed — see errors above"; exit 1; }
cp -R "$APP_SRC" dist/
APP=dist/NotchIsland.app

# Sign inside-out: Sparkle's helpers, the framework, the Now Playing bridge library, then the app.
SP="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SP" ]; then
  for x in "$SP"/Versions/B/XPCServices/*.xpc "$SP"/Versions/B/Autoupdate "$SP"/Versions/B/Updater.app; do
    [ -e "$x" ] && codesign --force --options runtime $TS --sign "$IDENTITY" "$x"
  done
  codesign --force --options runtime $TS --sign "$IDENTITY" "$SP"
fi
find "$APP/Contents" -name "*.dylib" -print0 | while IFS= read -r -d '' lib; do
  codesign --force --options runtime $TS --sign "$IDENTITY" "$lib"
done
codesign --force --options runtime $TS \
  --entitlements Resources/NotchIsland.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"
echo "Built $APP ($VERSION, build $BUILD)"
echo "Signed with: $IDENTITY"
[ "$IDENTITY" = "-" ] && echo "Note: ad-hoc signature. Add your Apple ID in Xcode › Settings › Accounts for a stable signature."

if [ "${INSTALL:-0}" = "1" ]; then
  pkill -x NotchIsland 2>/dev/null || true; sleep 1
  rm -rf /Applications/NotchIsland.app
  cp -R "$APP" /Applications/
  open /Applications/NotchIsland.app
  echo "Installed to /Applications and relaunched."
fi
