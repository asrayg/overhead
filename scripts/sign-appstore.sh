#!/bin/bash
# Sign an archive for the Mac App Store by hand, for Xcode 15, which can't export apps that use app groups.
# Run scripts/appstore.sh --archive-only first. Writes build/Overhead.pkg.
# Needs: TEAM_ID, KEYCHAIN (holding Apple Distribution and Mac installer identities), APP_PROFILE, WIDGET_PROFILE.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TEAM_ID:?}" "${KEYCHAIN:?}" "${APP_PROFILE:?}" "${WIDGET_PROFILE:?}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
app="$work/Overhead.app"; widget="$app/Contents/PlugIns/OverheadWidget.appex"
ditto build/Overhead.xcarchive/Products/Applications/Overhead.app "$app"
cp "$APP_PROFILE" "$app/Contents/embedded.provisionprofile"
cp "$WIDGET_PROFILE" "$widget/Contents/embedded.provisionprofile"
chmod -R u+rwX,go+rX "$app"; xattr -cr "$app"
hash() { security find-identity -v "$KEYCHAIN" | grep "$1" | awk '{print $2}' | head -1; }
sign() { # bundle, bundle id
  rm -f "$work/e.plist"
  codesign -d --entitlements "$work/e.plist" --xml "$1" 2>/dev/null
  /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM_ID.$2" -c "Add :com.apple.developer.team-identifier string $TEAM_ID" "$work/e.plist"
  codesign -f -s "$(hash 'Apple Distribution')" --keychain "$KEYCHAIN" -o runtime --timestamp --entitlements "$work/e.plist" "$1"
}
sign "$widget" com.asrayg.overhead.widget
sign "$app" com.asrayg.overhead
codesign --verify --deep --strict "$app"
productbuild --component "$app" /Applications --sign "$(hash 'Mac Developer Installer')" --keychain "$KEYCHAIN" build/Overhead.pkg
