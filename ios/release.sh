#!/bin/bash
# Make the downloads for people without Xcode, in dist/:
#   lueur-mac.zip           the Mac app, for Apple silicon
#   lueur-iphone-ipad.ipa   the iPhone and iPad app, for AltStore to sign
# Nothing is uploaded. To publish, add both to a new release on GitHub: the
# website's buttons take the newest release's files, so keep the names.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
cd "$(dirname "$0")"
out="$PWD/../dist"; work="$PWD/build/release"
rm -rf "$out" "$work/out"; mkdir -p "$out" "$work/out/Payload"
xcodegen generate --quiet

make() {
  xcodebuild build -quiet -project lueur.xcodeproj -configuration Release -derivedDataPath "$work/$1" "${@:2}" DEBUG_INFORMATION_FORMAT=dwarf \
    OTHER_SWIFT_FLAGS="\$(inherited) -file-prefix-map $PWD=lueur"
}
make mac -scheme "lueur Mac" -destination "platform=macOS,arch=arm64" & a=$!
# Left unsigned: AltStore signs it with each person's own Apple account.
make phone -scheme lueur -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO & b=$!
ok=0; wait $a || ok=1; wait $b || ok=1; [ $ok = 0 ]

app() { find "$work/$1" -name lueur.app -type d -path "*$2*" -not -path "*/Intermediates*/lueur.build/*" | head -1; }
ditto "$(app mac Release)" "$work/out/lueur.app"
ditto "$(app phone iphoneos)" "$work/out/Payload/lueur.app"
for pair in "aarch64-apple-darwin:$work/out/lueur.app/Contents/Resources" "aarch64-apple-ios:$work/out/Payload/lueur.app"; do
  cp ../LICENSE "${pair#*:}/LICENSE.txt"
  python3 notices.py "${pair%%:*}" > "${pair#*:}/Other licenses.txt"
done
strip -x "$work/out/lueur.app/Contents/MacOS/"* "$work/out/Payload/lueur.app/lueur" 2>/dev/null
codesign --force --sign - "$work/out/lueur.app/Contents/MacOS/lueur-hub"
codesign --force --sign - "$work/out/lueur.app"
codesign --verify --deep --strict "$work/out/lueur.app"

# Whatever is published stays published, so look for this Mac's details first.
if grep -rlaF -e "$HOME" -e embedded.mobileprovision "$work/out" || find "$work/out" -name "*.mobileprovision" | grep .; then
  echo "The files above mention this Mac's folders or signing. Not packing them."; exit 1
fi
(cd "$work/out" && ditto -c -k --norsrc --keepParent lueur.app "$out/lueur-mac.zip" && zip -qry "$out/lueur-iphone-ipad.ipa" Payload)
(cd "$out" && shasum -a 256 lueur-* > checksums.txt; ls -lh; cat checksums.txt)
