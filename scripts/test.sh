#!/bin/bash
# Run the unit tests.
# With Command Line Tools only (no Xcode), Swift Testing lives outside the default
# search paths, so plain `swift test` fails with "no such module 'Testing'".
# The CLT also ships _Testing_Foundation.framework without its Swift module, so any
# test file importing both Testing and Foundation fails unless cross-import overlays
# are disabled (we lose nothing we use).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DEV_DIR="$(xcode-select -p)"
FRAMEWORKS="$DEV_DIR/Library/Developer/Frameworks"

if [ -d "$FRAMEWORKS/Testing.framework" ]; then
  exec swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xlinker -F -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
    "$@"
else
  exec swift test "$@"
fi
