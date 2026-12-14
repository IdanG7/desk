#!/bin/bash
# Build and launch desk. A running instance is asked to quit first.
# Usage: scripts/run.sh [debug|release] [-- app arguments...]
#   e.g. scripts/run.sh debug -- --nonactivating
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

CONFIG="debug"
if [ "${1:-}" = "debug" ] || [ "${1:-}" = "release" ]; then
  CONFIG="$1"; shift
fi
[ "${1:-}" = "--" ] && shift

"$ROOT/scripts/build.sh" "$CONFIG"
"$ROOT/scripts/stop.sh"

if [ "$#" -gt 0 ]; then
  open "$ROOT/build/desk.app" --args "$@"
else
  open "$ROOT/build/desk.app"
fi
echo "Launched desk. Quit from the menu bar item, or run scripts/stop.sh"
