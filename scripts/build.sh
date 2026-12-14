#!/bin/bash
# Build desk and assemble build/desk.app.
# Usage: scripts/build.sh [debug|release]   (default: debug)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-debug}"
case "$CONFIG" in
  debug|release) ;;
  *) echo "usage: $0 [debug|release]" >&2; exit 2 ;;
esac

NAME="desk"
APP="$ROOT/build/$NAME.app"

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

# Assemble into a staging directory, then swap, so a failed build never leaves a broken bundle.
STAGE="$ROOT/build/.stage-$$"
rm -rf "$STAGE"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/$NAME.app/Contents/MacOS" "$STAGE/$NAME.app/Contents/Resources"

cp "$BIN_DIR/$NAME" "$STAGE/$NAME.app/Contents/MacOS/$NAME"
cp "$ROOT/Support/Info.plist" "$STAGE/$NAME.app/Contents/Info.plist"
if [ -f "$ROOT/Support/desk.icns" ]; then
  cp "$ROOT/Support/desk.icns" "$STAGE/$NAME.app/Contents/Resources/desk.icns"
fi
# SwiftPM resource bundles (from dependencies) go in Contents/Resources.
# Note: the generated Bundle.module accessor does NOT look there; see docs/development.md.
for bundle in "$BIN_DIR"/*.bundle; do
  [ -e "$bundle" ] || continue
  cp -R "$bundle" "$STAGE/$NAME.app/Contents/Resources/"
done

plutil -lint "$STAGE/$NAME.app/Contents/Info.plist" >/dev/null

# Ad-hoc signature: seals Info.plist and resources and gives the bundle its identifier.
# arm64 refuses to run unsigned code; the linker's signature does not cover the bundle.
codesign --force --deep --sign - "$STAGE/$NAME.app"
codesign --verify --deep --strict "$STAGE/$NAME.app"

rm -rf "$APP"
mv "$STAGE/$NAME.app" "$APP"

echo "Built ($CONFIG): $APP"
