#!/bin/bash
# Usage: tests/run.sh <scene> [seconds]  — runs a scene headless with a hard timeout.
cd "$(dirname "$0")/.."
perl -e 'alarm shift; exec @ARGV' "${2:-120}" /Applications/Godot.app/Contents/MacOS/Godot --headless --path . "$1" 2>&1 | grep -v "^Godot Engine\|^$"
