#!/bin/bash
# Build Anki's engine for the Mac, device or simulator Xcode is targeting.
set -euo pipefail
case "${PLATFORM_NAME:-iphonesimulator}" in
  macosx) exec "$(dirname "$0")/../core/build.sh" --lib --bin lueur-hub ;;
  iphoneos) target=aarch64-apple-ios ;;
  *) target=aarch64-apple-ios-sim ;;
esac
exec "$(dirname "$0")/../core/build.sh" --lib --target "$target"
