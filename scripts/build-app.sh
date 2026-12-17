#!/bin/bash
# Builds build/Podpravka.app from the Swift package. Needs the Command Line Tools; with Xcode
# installed and selected, it also records the Xcode version, which App Store uploads need.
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
SDK="$(xcrun --show-sdk-path)"
SDK_VERSION="$(xcrun --show-sdk-version)"
SDK_BUILD="$(xcrun --show-sdk-build-version)"
# SwiftPM links through `clang --sysroot`, which leaves the SDK version in the binary at the
# deployment target (14.0). macOS then runs the app with old-SDK behavior, and the App Store
# rejects it. `-isysroot` makes clang read and record the real SDK version.
swift build -c release -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$SDK"
BIN="$(swift build -c release --show-bin-path)/Podpravka"
if ! vtool -show-build "$BIN" | grep -q "sdk $SDK_VERSION"; then
    echo "error: $BIN does not record SDK $SDK_VERSION" >&2
    exit 1
fi

APP=build/Podpravka.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ru.lproj"
cp "$BIN" "$APP/Contents/MacOS/Podpravka"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# The build keys Xcode writes; App Store Connect checks them for the SDK and Xcode version.
/usr/libexec/PlistBuddy \
    -c "Add :DTSDKName string macosx$SDK_VERSION" \
    -c "Add :DTSDKBuild string $SDK_BUILD" \
    -c "Add :DTPlatformName string macosx" \
    -c "Add :DTPlatformVersion string $SDK_VERSION" \
    -c "Add :DTPlatformBuild string $SDK_BUILD" \
    -c "Add :DTCompiler string com.apple.compilers.llvm.clang.1_0" \
    -c "Add :BuildMachineOSBuild string $(sw_vers -buildVersion)" \
    "$APP/Contents/Info.plist"
if XCODE_INFO="$(xcodebuild -version 2>/dev/null)"; then
    IFS=. read -r major minor patch <<< "$(awk '/^Xcode/ { print $2 }' <<< "$XCODE_INFO")"
    /usr/libexec/PlistBuddy \
        -c "Add :DTXcode string $(printf '%d%d%d' "$major" "${minor:-0}" "${patch:-0}")" \
        -c "Add :DTXcodeBuild string $(awk '/^Build version/ { print $3 }' <<< "$XCODE_INFO")" \
        "$APP/Contents/Info.plist"
fi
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
