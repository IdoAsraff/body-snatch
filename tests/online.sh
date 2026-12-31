#!/bin/bash
# Plays the whole scripted test (tests/autotest.gd) once per way of connecting, all at the same time:
#   address = typed address, lan = found on the network, direct = internet without relay, relay = internet relay,
#   stall = relay while its fast service keeps stopping
# Usage: tests/online.sh [way ...]      LAG=75 adds simulated delay.      Needs internet for direct and relay.
cd "$(dirname "$0")/.."
G=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
OUT=${OUT:-${TMPDIR:-/tmp}/bodysnatch_online}
mkdir -p "$OUT"
run() { perl -e 'alarm 170; exec @ARGV' "$G" --headless --max-fps 60 --path . -- --debug --lag=${LAG:-0} "$@"; }
port=$((8000 + RANDOM % 20000))
for way in ${@:-address lan direct relay stall}; do
  port=$((port + 20))
  room="test-$way-$RANDOM$RANDOM"
  if [ $way = address ]; then
    host="--port=$port"; join="--autojoin=127.0.0.1:$port"
  else
    host="--port=$port --room=$room"; join="--room=$room --autofind=$way"
    [ $way = stall ] && host="$host --stall" && join="--room=$room --autofind=relay --stall"
  fi
  run $host --autohost --name=Host --autotest=host > "$OUT/$way-host.log" 2>&1 &
  run $join --name=Ann --autotest=client > "$OUT/$way-ann.log" 2>&1 &
  run $join --name=Bob --autotest=client > "$OUT/$way-bob.log" 2>&1 &
done
wait
for f in "$OUT"/*-host.log; do
  echo "$(basename "$f"): $(grep -c '  ok ' "$f") ok, $(grep -c 'FAIL' "$f") failed, $(grep 'AUTOTEST' "$f" || echo 'DID NOT FINISH')"
done
grep -H "JOINED" "$OUT"/*.log
grep -HE "FAIL|ERROR|SCRIPT" "$OUT"/*.log | sort | uniq -c | head -30
