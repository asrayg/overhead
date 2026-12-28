#!/bin/bash
# Run the unit tests. On macOS 13, pass MACOSX_DEPLOYMENT_TARGET=13.0 as an argument.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild test -project Overhead.xcodeproj -scheme OverheadTests -destination 'platform=macOS' -derivedDataPath build/tests "$@"
