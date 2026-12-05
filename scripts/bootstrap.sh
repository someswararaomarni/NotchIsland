#!/bin/bash
# One-time setup: installs XcodeGen and generates NotchIsland.xcodeproj.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Full Xcode is required. Install it from the App Store, then run:"
  echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
echo "Done. Open NotchIsland.xcodeproj and press Run (⌘R)."
