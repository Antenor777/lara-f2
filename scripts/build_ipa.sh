#!/bin/bash
set -euo pipefail

rm -rf build/
mkdir -p build

echo "Build Started!"
echo

xcodebuild \
  -project lara.xcodeproj \
  -scheme lara \
  -configuration Debug \
  -derivedDataPath "$PWD/build/DerivedData" \
  -destination 'generic/platform=iOS' \
  clean build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_ENTITLEMENTS="" \
  CODE_SIGNING_ALLOWED="NO" 2>&1 | xcpretty

APP_PATH="$PWD/build/DerivedData/Build/Products/Debug-iphoneos/lara.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Missing app at $APP_PATH"
  exit 1
fi

rm -rf "$PWD/build/Payload"
mkdir -p "$PWD/build/Payload"
cp -R "$APP_PATH" "$PWD/build/Payload/"

codesign --remove "$PWD/build/Payload/lara.app" 2>/dev/null || true
rm -rf "$PWD/build/Payload/lara.app/_CodeSignature"
rm -rf "$PWD/build/Payload/lara.app/embedded.mobileprovision"

plutil -replace UIFileSharingEnabled -bool YES "$PWD/build/Payload/lara.app/Info.plist"

if ! command -v ldid >/dev/null 2>&1; then
  echo "ERROR: ldid not installed. Install with: brew install ldid" >&2
  exit 1
fi

for dylib in "$PWD/build/Payload/lara.app/Frameworks"/*.dylib; do
  [ -f "$dylib" ] && ldid -S "$dylib"
done

ldid -SConfig/lara.entitlements "$PWD/build/Payload/lara.app/lara"

(cd "$PWD/build" && /usr/bin/zip -vr lara.ipa Payload)

echo
echo "build successful!"
echo "ipa at: build/lara.ipa"
exit 0
