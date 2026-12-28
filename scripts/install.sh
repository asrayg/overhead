#!/bin/bash
# Build if needed, copy to /Applications and open.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || { echo "Overhead needs macOS 14 or newer."; exit 1; }
[ -d dist/Overhead.app ] || scripts/build.sh
osascript -e 'if application "Overhead" is running then quit app "Overhead"' >/dev/null 2>&1 || true
rm -rf /Applications/Overhead.app
ditto dist/Overhead.app /Applications/Overhead.app
open /Applications/Overhead.app
echo "Installed. Overhead is open."
