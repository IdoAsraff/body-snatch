#!/bin/bash
# Double-click to play on macOS (needs Godot 4.8 in /Applications, or set GODOT=path).
cd "$(dirname "$0")"
G="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
"$G" --headless --path . --import >/dev/null 2>&1
"$G" --path . &
