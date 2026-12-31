#!/bin/bash
# Debug mode: 3 local windows (host + 2 clients), round starts automatically.
# Optional: LAG=75 ./debug.command   (simulated 75 ms each way = 150 ms ping)
#           MONSTER=1 ./debug.command (which window is the monster first: 0, 1 or 2)
cd "$(dirname "$0")"
G="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
X="--lag=${LAG:-0} --monster=${MONSTER:-0}"
"$G" --headless --path . --import >/dev/null 2>&1
"$G" --path . -- --debug --autohost --name=Host --win=0 $X &
sleep 2
"$G" --path . -- --debug --autojoin=127.0.0.1:7777 --name=P2 --win=1 $X &
"$G" --path . -- --debug --autojoin=127.0.0.1:7777 --name=P3 --win=2 $X &
