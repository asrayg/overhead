#!/bin/bash
# Launch a built Debug app, draw every screen, then check the running app stays responsive.
# Usage: scripts/smoke.sh path/to/Overhead.app output-folder
set -uo pipefail
app="$1/Contents/MacOS/Overhead"; out="$2"; mkdir -p "$out"
shots="$HOME/Library/Containers/com.asrayg.overhead/Data/tmp/shots"

"$app" --render "$shots" & pid=$!
for _ in $(seq 100); do kill -0 $pid 2>/dev/null || break; sleep 1; done
if kill -0 $pid 2>/dev/null; then
  echo "Rendering hung:"; sample $pid 2 -mayDie 2>/dev/null | head -80; kill -9 $pid; exit 1
fi
cp "$shots"/*.png "$out"/ || exit 1
count=$(ls "$out"/*.png | wc -l); echo "Rendered $count screens"
[ "$count" -ge 22 ] || exit 1

"$app" --demo-tour & pid=$!
sleep 15
screencapture -x "$out/live-window.png" || true
osascript -e 'tell application "System Events" to keystroke "w" using command down' 2>/dev/null || true
echo "CPU and memory:"; top -l 3 -s 3 -pid $pid -stats cpu,mem | tail -1
sample $pid 1 -file "$out/sample.txt" >/dev/null 2>&1 || true
kill -0 $pid || { echo "App exited unexpectedly"; exit 1; }
# A healthy app answers a polite quit; a hung one doesn't.
osascript -e 'with timeout of 10 seconds' -e 'tell application id "com.asrayg.overhead" to quit' -e 'end timeout' || true
for _ in $(seq 10); do kill -0 $pid 2>/dev/null || { echo "Quit cleanly"; exit 0; }; sleep 1; done
echo "App did not respond to quit"; sample $pid 1 -mayDie | head -60; kill -9 $pid; exit 1
