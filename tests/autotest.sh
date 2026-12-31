#!/bin/bash
# Runs host + 2 clients headless on localhost and plays every scoring row.
# Usage: tests/autotest.sh [lag_ms]   (lag is simulated one-way delay on every instance)
cd "$(dirname "$0")/.."
G=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
LAG=${1:-0}
OUT=${TMPDIR:-/tmp}/bodysnatch_autotest
mkdir -p "$OUT"
run() { perl -e 'alarm 320; exec @ARGV' "$G" --headless --path . -- --debug --lag=$LAG "$@"; }
run --autohost --name=Host --autotest=host > "$OUT/host.log" 2>&1 &
sleep 1.5
run --autojoin=127.0.0.1:7777 --name=Ann --autotest=client > "$OUT/ann.log" 2>&1 &
run --autojoin=127.0.0.1:7777 --name=Bob --autotest=client > "$OUT/bob.log" 2>&1 &
wait
echo "logs in $OUT"
