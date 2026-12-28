#!/bin/bash
# Wrap dist/Overhead.app in a drag-to-install disk image.
# To notarize as well (needs a paid Apple Developer account):
#   NOTARY_PROFILE=my-profile scripts/package.sh
set -euo pipefail
cd "$(dirname "$0")/.."
[ -d dist/Overhead.app ] || scripts/build.sh
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto dist/Overhead.app "$stage/Overhead.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Overhead -srcfolder "$stage" -format UDZO dist/Overhead.dmg
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit dist/Overhead.dmg --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple dist/Overhead.dmg
fi
hdiutil verify -quiet dist/Overhead.dmg
echo "Packaged dist/Overhead.dmg"
