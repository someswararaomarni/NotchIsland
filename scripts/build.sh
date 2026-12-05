#!/bin/bash
# Builds a universal Release NotchIsland.app into dist/.
#   VERSION=0.2.0 scripts/build.sh
# Signing: ad-hoc by default. Set DEVELOPER_ID="Developer ID Application: Name (TEAMID)" to sign for real.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-$(grep -m1 MARKETING_VERSION project.yml | sed -E 's/.*"(.*)".*/\1/')}"
BUILD="${BUILD:-$(date +%Y%m%d%H%M)}"

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate --quiet

rm -rf build dist && mkdir -p dist
xcodebuild -project NotchIsland.xcodeproj -scheme NotchIsland -configuration Release \
  -derivedDataPath build -destination 'generic/platform=macOS' \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
  ONLY_ACTIVE_ARCH=NO build | xcbeautify 2>/dev/null || true

APP_SRC="build/Build/Products/Release/NotchIsland.app"
[ -d "$APP_SRC" ] || { echo "Build failed — rerun without '| xcbeautify' to see errors"; exit 1; }
cp -R "$APP_SRC" dist/

IDENTITY="${DEVELOPER_ID:--}"
codesign --force --deep --options runtime --timestamp=none \
  --entitlements Resources/NotchIsland.entitlements --sign "$IDENTITY" dist/NotchIsland.app
[ "$IDENTITY" != "-" ] && codesign --force --options runtime --timestamp \
  --entitlements Resources/NotchIsland.entitlements --sign "$IDENTITY" dist/NotchIsland.app
codesign --verify --strict dist/NotchIsland.app
echo "Built dist/NotchIsland.app ($VERSION, signed: $IDENTITY)"
