#!/bin/bash
# Ask a running desk to quit (SIGTERM -> normal AppKit termination), and wait for it.
set -euo pipefail

if ! pgrep -U "$(id -u)" -x desk >/dev/null 2>&1; then
  exit 0
fi
pkill -TERM -U "$(id -u)" -x desk || true
for _ in $(seq 1 50); do
  pgrep -U "$(id -u)" -x desk >/dev/null 2>&1 || exit 0
  sleep 0.1
done
echo "desk did not exit within 5s; it is still running (pid $(pgrep -U "$(id -u)" -x desk | tr '\n' ' '))" >&2
exit 1
