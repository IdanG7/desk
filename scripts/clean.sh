#!/bin/bash
# Remove generated build artifacts. Does not touch user data in
# ~/Library/Application Support/desk.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rm -rf "$ROOT/build" "$ROOT/.build"
echo "Removed build/ and .build/"
