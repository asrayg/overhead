#!/bin/bash
# Archive and sign for the Mac App Store; add --upload to send the build to App Store Connect.
# The app group must be registered to the team and assigned to both bundle IDs in the developer portal.
# Needs Xcode 16 or newer (older versions leave app groups out of Mac store profiles).
# Needs: TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID and the matching key in ~/.appstoreconnect/private_keys.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${TEAM_ID:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
key="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
build="${BUILD_NUMBER:-$(git rev-list --count HEAD)}"
# --archive-only stops before signing for distribution.
dest=export; [ "${1:-}" = "--upload" ] && dest=upload
# REUSE_ARCHIVE=1 repeats only the signing step.
if [ -z "${REUSE_ARCHIVE:-}" ]; then
command -v xcodegen >/dev/null && xcodegen generate --quiet
group="${APP_GROUP:-group.com.asrayg.overhead}"
xcodebuild archive -project Overhead.xcodeproj -scheme Overhead -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/appstore -archivePath build/Overhead.xcarchive -jobs "${JOBS:-4}" -quiet COMPILER_INDEX_STORE_ENABLE=NO \
  CURRENT_PROJECT_VERSION="$build" OVERHEAD_FLAGS=OPEN_DATA OVERHEAD_APP_GROUP="$group" CODE_SIGNING_ALLOWED=NO
# Xcode refuses to ad hoc sign with a registered group, so record the entitlements here; the export below signs for real.
app=build/Overhead.xcarchive/Products/Applications/Overhead.app
ent=$(mktemp -d)
sed "s/\$(OVERHEAD_APP_GROUP)/$group/" Widget/OverheadWidget.entitlements > "$ent/widget.plist"
sed "s/\$(OVERHEAD_APP_GROUP)/$group/" App/Overhead.entitlements > "$ent/app.plist"
codesign -f -s - -o runtime --entitlements "$ent/widget.plist" "$app/Contents/PlugIns/OverheadWidget.appex"
codesign -f -s - -o runtime --entitlements "$ent/app.plist" "$app"
rm -r "$ent"
fi
[ "${1:-}" = "--archive-only" ] && exit 0
plist=$(mktemp); trap 'rm -f "$plist"' EXIT
cat > "$plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store</string><key>destination</key><string>$dest</string>
<key>teamID</key><string>$TEAM_ID</string><key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/></dict></plist>
P
xcodebuild -exportArchive -archivePath build/Overhead.xcarchive -exportPath build/appstore-export -exportOptionsPlist "$plist" \
  -allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
echo "Build $build: $dest finished"
