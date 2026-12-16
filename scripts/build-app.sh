#!/bin/bash
# Builds build/Podpravka.app from the Swift package. Needs only the Command Line Tools.
#
# By default the app is signed ad hoc and runs in the App Sandbox on this Mac.
# For a Mac App Store build, set (see docs/app-store.md):
#   SIGN_IDENTITY         "Apple Distribution: …" (default "-", ad hoc)
#   TEAM_ID               your team ID, added to the entitlements
#   PROVISIONING_PROFILE  path to the Mac App Store .provisionprofile
#   INSTALLER_IDENTITY    "3rd Party Mac Developer Installer: …"; also writes build/Podpravka.pkg
set -euo pipefail
cd "$(dirname "$0")/.."

SIGN_IDENTITY="${SIGN_IDENTITY:--}"

./scripts/check-localization.sh
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Podpravka"

APP=build/Podpravka.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ru.lproj"
cp "$BIN" "$APP/Contents/MacOS/Podpravka"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
swift scripts/make-icon.swift build/icon-1024.png
for size in 16 32 128 256 512; do
    sips -z $size $size build/icon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) build/icon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

ENTITLEMENTS=build/Podpravka.entitlements
cp Resources/Podpravka.entitlements "$ENTITLEMENTS"
if [[ -n "${TEAM_ID:-}" ]]; then
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"
    /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM_ID.$BUNDLE_ID" \
        -c "Add :com.apple.developer.team-identifier string $TEAM_ID" "$ENTITLEMENTS"
fi
if [[ -n "${PROVISIONING_PROFILE:-}" ]]; then
    cp "$PROVISIONING_PROFILE" "$APP/Contents/embedded.provisionprofile"
fi

codesign --force --sign "$SIGN_IDENTITY" --entitlements "$ENTITLEMENTS" "$APP"
echo "Built $APP"

if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then
    productbuild --component "$APP" /Applications --sign "$INSTALLER_IDENTITY" build/Podpravka.pkg
    echo "Built build/Podpravka.pkg"
fi
