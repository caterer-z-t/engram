#!/bin/bash
# Run the Mac app, a simulated iPhone and a simulated iPad against each other.
# The Mac app uses a separate test profile and hub; your own cards are not touched.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
cd "$(dirname "$0")"
phone="${PHONE:-iPhone 17e}"; ipad="${IPAD:-iPad mini (A17 Pro)}"
support="$HOME/Library/Application Support"
agent="io.github.caterer-z-t.engram.hub-test"
clean() {
  launchctl bootout "gui/$(id -u)/$agent" 2>/dev/null || true
  rm -rf "$support/Engram-test" "$support/Engram Hub-test" "$HOME/Library/LaunchAgents/$agent.plist"
  rm -rf "$support/Engram-listtest" "$support/Engram-mathtest" "$support/Engram-occtest"
  defaults delete lueur-test > /dev/null 2>&1 || true
  defaults delete lueur-listtest > /dev/null 2>&1 || true
  defaults delete lueur-mathtest > /dev/null 2>&1 || true
  defaults delete lueur-occtest > /dev/null 2>&1 || true
}
trap clean EXIT
clean
mkdir -p build
rm -rf build/*.xcresult

xcodegen generate --quiet
# Let both finish even if one fails, so that nothing is left running.
both() { local ok=0; wait "$1" || ok=1; wait "$2" || ok=1; return $ok; }
# Built at the same time, each into a folder of its own.
xcodebuild build -quiet -project lueur.xcodeproj -scheme "lueur Mac" -derivedDataPath build/mac \
  -destination "platform=macOS,arch=arm64" & a=$!
xcodebuild build-for-testing -quiet -project lueur.xcodeproj -scheme lueur -derivedDataPath build/sim \
  -destination "platform=iOS Simulator,name=$phone" & b=$!
both $a $b
prepare() {
  xcrun simctl boot "$1" 2>/dev/null || true
  xcrun simctl bootstatus "$1" > /dev/null
  # The app may be left over from an earlier run with an old sign-in.
  xcrun simctl uninstall "$1" io.github.caterer-z-t.engram || true
  xcrun simctl keychain "$1" reset
}
prepare "$phone" & a=$!; prepare "$ipad" & b=$!; both $a $b

mac() {
  LUEUR_PROFILE=test LUEUR_TEST="$1" LUEUR_SAMPLE="$PWD/../passages/sample.json" \
    build/mac/Build/Products/Debug/lueur.app/Contents/MacOS/lueur 2>/dev/null
}
run() {
  xcodebuild test-without-building -quiet -project lueur.xcodeproj -scheme lueur -derivedDataPath build/sim \
    -destination "platform=iOS Simulator,name=$1" -resultBundlePath "build/$2.xcresult" \
    -only-testing:"lueurUITests/StudyTests/$3" \
    -test-timeouts-enabled YES -maximum-test-execution-time-allowance 120 2>&1 | grep -v 'IDELaunch\|IDETestOp\|^$' || return "${PIPESTATUS[0]}"
}
# In this order: each step checks what the one before it synced.
alone() { LUEUR_PROFILE="$1" LUEUR_TEST="$2" build/mac/Build/Products/Debug/lueur.app/Contents/MacOS/lueur 2>/dev/null; }
alone listtest classes & a=$!; alone mathtest math & b=$!; both $a $b
alone occtest occlusion
./stats-sample.sh
mac begin
run "$phone" phone testFirstDevice
run "$ipad" ipad testSecondDevice
mac middle
run "$phone" phone2 testSeesMacChanges & a=$!; run "$ipad" ipad2 testSeesMacChanges & b=$!; both $a $b
run "$phone" phone4 testDeckCards & a=$!; run "$ipad" ipad4 testDeckCards & b=$!; both $a $b
run "$phone" phone3 testWritePassage & a=$!; run "$ipad" ipad3 testWriteChoice & b=$!; both $a $b
run "$phone" phone5 testAppearance & a=$!; run "$ipad" ipad5 testAppearance & b=$!; both $a $b
run "$phone" phone9 testStatistics & a=$!; run "$ipad" ipad9 testStatistics & b=$!; both $a $b
run "$phone" phone6 testMakeClass
run "$ipad" ipad6 testUseClass
run "$phone" phone7 testMoveCards
run "$phone" phone12 testNestClasses
run "$ipad" ipad12 testSeesNestedClasses
run "$phone" phone8 testMathAndPhoto
run "$ipad" ipad8 testSeesPhoto
run "$phone" phone10 testOcclusion & a=$!; run "$ipad" ipad10 testOcclusion & b=$!; both $a $b
run "$phone" phone11 testSeesOcclusion & a=$!; run "$ipad" ipad11 testSeesOcclusion & b=$!; both $a $b
mac end
echo "Mac, iPhone and iPad all sync with one another."
