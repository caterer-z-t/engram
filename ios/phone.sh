#!/bin/bash
# Put lueur on your iPhone and iPad, and keep it opening there.
#
#   ./phone.sh install   build this version and put it on every device in reach,
#                        or only on those with a name in it, as in "install iPad"
#   ./phone.sh on        renew the installed version by itself, before its 7 days end
#   ./phone.sh status    when each device's days end
#   ./phone.sh renew     renew now
#   ./phone.sh off       stop renewing
#
# With a free Apple account an app opens for 7 days after it is signed. Renewing
# signs the same version again and installs it over itself, so cards stay. It
# works from a copy kept outside this folder: changes here only reach a device
# with "install".
set -uo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="/opt/homebrew/opt/rustup/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
home="$HOME/Library/Application Support/lueur renewal"
app_id=$(cat "$home/app id" 2>/dev/null)
label=io.github.caterer-z-t.lueur.renew
agent="$HOME/Library/LaunchAgents/$label.plist"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
day=86400

say() { echo "$(date '+%b %d %H:%M')  $*"; }
# Nothing here may hang for good, since no one is watching when it runs by itself.
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
control() { limit 180 xcrun devicectl "$@"; }

# When a provisioning profile ends, in seconds, or 0.
ends() {
  local t
  t=$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null) || { echo 0; return; }
  date -j -u -f %Y-%m-%dT%H:%M:%SZ "$t" +%s 2>/dev/null || echo 0
}
app_ends() { ends "$home/lueur.app/embedded.mobileprovision"; }

# Paired iPhones and iPads as "id name".
paired() {
  local out; out=$(mktemp)
  control list devices --json-output "$out" > /dev/null 2>&1
  python3 - "$out" <<'P'
import json, sys
try: found = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: found = []
for d in found:
    if d["connectionProperties"].get("pairingState") == "paired" and d["hardwareProperties"].get("platform") in ("iOS", "iPadOS"):
        print(d["identifier"], d["deviceProperties"].get("name", "device"))
P
  rm -f "$out"
}

# yes, no, or away when the device can't be reached.
has_app() {
  local out
  out=$(control device info apps --device "$1" --bundle-id "$app_id" 2>&1) || { echo away; return; }
  case "$out" in *"$app_id"*) echo yes ;; *) echo no ;; esac
}
is_open() { control device info processes --device "$1" 2>/dev/null | grep -q '/lueur\.app/lueur'; }

put() {
  local out
  if out=$(control device install app --device "$1" "$home/lueur.app" 2>&1); then
    app_ends > "$home/devices/$1"
    say "$2 is good until $(date -r "$(app_ends)" '+%a %b %d, %H:%M')"
  else
    say "Couldn't install on $2: $(echo "$out" | grep -i error | head -1)"
    return 1
  fi
}

# Get 7 new days from Apple with an empty app of the same name, which takes
# seconds, and move them to the copy of lueur.
sign() {
  local new="$home/new" stub="$home/stub" old="$home/old profiles" built cert f
  rm -rf "$new" "$old"; mkdir -p "$new" "$old"
  # Xcode hands out the one it has until it ends, so put it aside.
  for f in "$profiles"/*.mobileprovision; do
    if [ -f "$f" ] && security cms -D -i "$f" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null | grep -q "\.$app_id$"; then
      mv "$f" "$old/"
    fi
  done
  if ! limit 600 xcodebuild build -quiet -project "$stub/stub.xcodeproj" -scheme stub -configuration Release \
      -derivedDataPath "$stub/build" -destination generic/platform=iOS -allowProvisioningUpdates < /dev/null; then
    mv "$old"/* "$profiles/" 2>/dev/null
    say "Apple didn't renew it. Xcode may need you to sign in again, under Settings > Accounts."
    return 1
  fi
  built="$stub/build/Build/Products/Release-iphoneos/stub.app"
  ditto "$home/lueur.app" "$new/lueur.app" &&
    cp "$built/embedded.mobileprovision" "$new/lueur.app/" &&
    codesign -d --entitlements "$new/entitlements.plist" --xml "$built" 2>/dev/null &&
    (cd "$new" && codesign -d --extract-certificates=cert "$built" 2>/dev/null) &&
    cert=$(openssl x509 -inform der -in "$new/cert0" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g') &&
    limit 120 codesign --force --sign "$cert" --entitlements "$new/entitlements.plist" --generate-entitlement-der "$new/lueur.app" 2>/dev/null &&
    codesign --verify --strict "$new/lueur.app" || { say "Couldn't sign lueur again"; return 1; }
  if [ "$(ends "$new/lueur.app/embedded.mobileprovision")" -le "$(app_ends)" ]; then
    say "Apple gave no new days"; return 1
  fi
  rm -rf "$home/lueur.app" && mv "$new/lueur.app" "$home/lueur.app" && rm -rf "$new" "$old"
}

warn() {
  local last; last=$(cat "$home/warned" 2>/dev/null || echo 0)
  [ $(($(date +%s) - last)) -gt $((day / 2)) ] || return 0
  date +%s > "$home/warned"
  osascript -e 'on run a' -e 'display notification (item 1 of a) with title "lueur"' -e 'end run' "$1" > /dev/null 2>&1
}

# With "now", renew every device. Otherwise only those with under 4 days left,
# which leaves days to try again if a device is away.
renew() {
  local now id name left here ok=0; now=$(date +%s)
  names=$(paired)
  for f in "$home/devices"/*; do
    [ -f "$f" ] || continue
    id=$(basename "$f"); left=$(($(cat "$f") - now))
    name=$(echo "$names" | sed -n "s/^$id //p"); name=${name:-your iPhone or iPad}
    if [ "${1:-}" != now ] && [ $left -gt $((4 * day)) ]; then continue; fi
    here=$(has_app "$id")
    if [ "$here" = no ]; then say "lueur is no longer on $name, so it won't be renewed"; rm "$f"; continue; fi
    if [ "$here" = yes ]; then
      # Installing closes the app, so wait for a better moment while there is time.
      if [ "${1:-}" != now ] && [ $left -gt $((2 * day)) ] && is_open "$id"; then say "lueur is open on $name. Trying later"; continue; fi
      if [ $(($(app_ends) - now)) -gt $((5 * day)) ] && [ "${1:-}" != now ] || sign; then put "$id" "$name" && continue; fi
    else
      say "Can't reach $name"
    fi
    ok=1
    if [ $left -lt 0 ]; then warn "lueur has stopped opening on $name. Bring it near this Mac and unlock it."
    elif [ $left -lt $((2 * day)) ]; then warn "lueur on $name needs renewing. Bring it near this Mac and unlock it."; fi
  done
  return $ok
}

# A setting's value in these files. The last one wins, as in Xcode.
setting() {
  local name=$1; shift
  cat "$@" 2>/dev/null | sed -n "s/^ *$name *= *\([^ ]*\).*/\1/p" | tail -1
}

make_stub() {
  local stub="$home/stub" team
  team=$(setting DEVELOPMENT_TEAM Local.xcconfig)
  if [ -z "$team" ]; then
    # Chosen in Xcode. Keep it where making the project again won't lose it.
    team=$(sed -n 's/.*DEVELOPMENT_TEAM = "\{0,1\}\([A-Z0-9]\{10\}\).*/\1/p' lueur.xcodeproj/project.pbxproj 2>/dev/null | head -1)
    [ -n "$team" ] || { echo "First choose your team in Xcode, under Signing & Capabilities, and press Run once."; exit 1; }
    printf '\nDEVELOPMENT_TEAM = %s\n' "$team" >> Local.xcconfig
  fi
  app_id=$(setting PRODUCT_BUNDLE_IDENTIFIER Signing.xcconfig Local.xcconfig)
  mkdir -p "$stub" "$home/devices"
  echo "$app_id" > "$home/app id"
  echo 'import UIKit
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, nil)' > "$stub/main.swift"
  cat > "$stub/project.yml" <<Y
name: stub
options: { deploymentTarget: { iOS: "17.0" } }
targets:
  stub:
    type: application
    platform: iOS
    sources: [main.swift]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $app_id
        DEVELOPMENT_TEAM: $team
        CODE_SIGN_STYLE: Automatic
        GENERATE_INFOPLIST_FILE: "YES"
        INFOPLIST_KEY_UILaunchScreen_Generation: "YES"
        INFOPLIST_KEY_UIRequiresFullScreen: "YES"
        TARGETED_DEVICE_FAMILY: "1,2"
        SWIFT_VERSION: "5.0"
schemes:
  stub: { build: { targets: { stub: all } } }
Y
  (cd "$stub" && xcodegen generate --quiet)
}

keep() { rm -rf "$home/lueur.app"; ditto "$1" "$home/lueur.app"; }

here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
built=build/device/Build/Products/Release-iphoneos/lueur.app
case "${1:-}" in
install)
  make_stub
  xcodegen generate --quiet
  devices=$(paired | grep -i -- "${2:-}")
  [ -n "$devices" ] || { echo "Connect your iPhone or iPad, unlock it, and run this again."; exit 1; }
  ok=0
  while read -r id name <&3; do
    # Building for the device itself is what adds a new one to your account.
    xcodebuild build -quiet -project lueur.xcodeproj -scheme lueur -configuration Release -derivedDataPath build/device \
      -destination "id=$(xcrun devicectl device info details --device "$id" 2>/dev/null | sed -n 's/.*udid: *//p' | head -1)" \
      -allowProvisioningUpdates -allowProvisioningDeviceRegistration < /dev/null || { say "Couldn't build for $name"; ok=1; continue; }
    keep "$built"
    put "$id" "$name" || ok=1
  done 3<<< "$devices"
  exit $ok ;;
on)
  make_stub
  [ -d "$home/lueur.app" ] || { [ -d "$built" ] || { echo "Run ./phone.sh install first."; exit 1; }; keep "$built"; }
  while read -r id name <&3; do
    if [ -n "$id" ] && [ ! -f "$home/devices/$id" ] && [ "$(has_app "$id")" = yes ]; then app_ends > "$home/devices/$id"; fi
  done 3<<< "$(paired)"
  # Background jobs may not read Documents, so it runs a copy.
  cp phone.sh "$home/phone.sh"
  mkdir -p "$(dirname "$agent")"
  cat > "$agent" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$home/phone.sh</string><string>check</string></array>
<key>StartInterval</key><integer>10800</integer>
<key>RunAtLoad</key><true/>
<key>ProcessType</key><string>Background</string>
<key>StandardOutPath</key><string>$home/log.txt</string>
<key>StandardErrorPath</key><string>$home/log.txt</string>
</dict></plist>
P
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null; sleep 1
  launchctl bootstrap "gui/$(id -u)" "$agent" && echo "On. This Mac will renew lueur by itself." ;;
off)
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
  rm -f "$agent"; echo "Off. lueur will stop opening when its days end." ;;
status)
  [ -f "$agent" ] && echo "Renewing by itself: on" || echo "Renewing by itself: off"
  names=$(paired)
  for f in "$home/devices"/*; do
    [ -f "$f" ] || continue
    name=$(echo "$names" | sed -n "s/^$(basename "$f") //p")
    echo "${name:-A device}: until $(date -r "$(cat "$f")" '+%a %b %d, %H:%M')"
  done
  tail -5 "$home/log.txt" 2>/dev/null ;;
renew) renew now ;;
check)
  # Keep the log short.
  if [ -f "$home/log.txt" ] && [ "$(wc -l < "$home/log.txt")" -gt 500 ]; then : > "$home/log.txt"; fi
  renew ;;
*) sed -n '2,/^set/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1 ;;
esac
