#!/bin/bash
# Build lueur for this Mac and put it in Applications. Your cards are kept
# elsewhere, in ~/Library/Application Support/Engram, so this is safe to rerun.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
cd "$(dirname "$0")"
# Engram is what lueur used to be called. Both use the same cards.
if pgrep -f "^/Applications/(lueur|Engram).app/Contents/MacOS/(lueur|Engram)" > /dev/null; then
  echo "Quit lueur (or Engram) first, then run this again."; exit 1
fi
xcodegen generate --quiet
xcodebuild build -quiet -project lueur.xcodeproj -scheme "lueur Mac" -configuration Release \
  -derivedDataPath build/mac -destination "platform=macOS,arch=arm64"
rm -rf /Applications/lueur.app
ditto build/mac/Build/Products/Release/lueur.app /Applications/lueur.app
old=/Applications/Engram.app
if [ "$(defaults read "$old/Contents/Info" CFBundleIdentifier 2>/dev/null)" = io.github.caterer-z-t.engram.mac ]; then
  rm -rf /Applications/Engram.app
fi
echo "Installed /Applications/lueur.app"
