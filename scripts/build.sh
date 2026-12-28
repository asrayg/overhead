#!/bin/bash
# Build Overhead.app (Release, Apple Silicon + Intel) into dist/.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null && xcodegen generate --quiet
xcodebuild build -project Overhead.xcodeproj -scheme Overhead -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/release \
  -allowProvisioningUpdates COMPILER_INDEX_STORE_ENABLE=NO -quiet
mkdir -p dist
rm -rf dist/Overhead.app
ditto build/release/Build/Products/Release/Overhead.app dist/Overhead.app
codesign --verify --deep --strict dist/Overhead.app
echo "Built dist/Overhead.app ($(lipo -archs dist/Overhead.app/Contents/MacOS/Overhead))"
