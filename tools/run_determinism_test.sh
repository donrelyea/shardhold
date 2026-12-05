#!/bin/sh
# Run the headless determinism test. Pass the Godot binary if it is not on PATH.
#   tools/run_determinism_test.sh
#   tools/run_determinism_test.sh /Applications/Godot.app/Contents/MacOS/Godot
set -e
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
GODOT="${1:-godot}"
exec "$GODOT" --headless --path "$ROOT" -- --determinism-test
