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

# LaunchServices can still be tearing down the instance stop.sh just ended
# (`open` fails with error -600), so retry briefly.
for attempt in 1 2 3 4 5; do
  if open "$ROOT/build/desk.app" ${1+--args "$@"} 2>/dev/null; then break; fi
  if [ "$attempt" = 5 ]; then echo "error: could not launch desk" >&2; exit 1; fi
  sleep 1
done
echo "Launched desk. Quit from the menu bar item, or run scripts/stop.sh"
