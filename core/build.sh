#!/bin/bash
# cargo build --release <args>, skipped when no source has changed.
# Anki's build script makes cargo recompile the engine every time otherwise.
set -euo pipefail
cd "$(dirname "$0")"
stamp="target/.built-$(echo "$*" | tr -c 'A-Za-z0-9\n' '-')"
sources=(src include build.rs build.sh Cargo.toml Cargo.lock rust-toolchain.toml .cargo ../passages ../anki/rslib ../anki/proto ../anki/ftl)
if [ -f "$stamp" ] && [ -z "$(find "${sources[@]}" -newer "$stamp" -print -quit)" ]; then
  exit 0
fi
mkdir -p target
touch "$stamp.new"
# Keep this Mac's folder names out of the program. The last match counts.
paths="--remap-path-prefix=$HOME=~"$'\x1f'"--remap-path-prefix=$(cd .. && pwd)=lueur"
# Start from a clean environment: Xcode's iOS settings break the parts of the
# build that have to run on the Mac.
env -i HOME="$HOME" DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
  PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:/opt/homebrew/bin:/opt/anaconda3/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
  CARGO_ENCODED_RUSTFLAGS="$paths" \
  cargo build --release "$@"
mv "$stamp.new" "$stamp"
