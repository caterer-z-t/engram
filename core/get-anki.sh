#!/bin/bash
# Download the version of Anki's source that lueur is built on into anki/.
# To move to a newer Anki, change the commit here and run the tests.
set -euo pipefail
commit=fd8bcb46cefe2f8178b28b181c06e73e36d994ec
cd "$(dirname "$0")/.."
if [ -e anki ]; then echo "anki/ is already there. Nothing to do."; exit 0; fi
new=anki.partial
rm -rf "$new"
git init --quiet "$new"
git -C "$new" fetch --quiet --depth 1 https://github.com/ankitects/anki.git "$commit"
git -C "$new" checkout --quiet FETCH_HEAD
git -C "$new" submodule --quiet update --init --depth 1 ftl/core-repo ftl/qt-repo
mv "$new" anki
echo "Downloaded Anki's source."
