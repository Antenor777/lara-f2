#!/bin/bash
set -euo pipefail

UPSTREAM_IPA_URL="https://github.com/Ping-2o/lara-f2/releases/download/v1.0.11/lara-f2.ipa"
MIN_BINARY_SIZE=1000000

rm -rf build/
mkdir -p build

echo "[*] Downloading upstream v1.0.11 IPA..."
curl -sL "$UPSTREAM_IPA_URL" -o build/upstream.ipa
echo "    $(wc -c < build/upstream.ipa) bytes"

echo "[*] Extracting upstream IPA..."
mkdir -p build/base
unzip -qo build/upstream.ipa -d build/base

echo "[*] Building modified binary..."
xcodebuild \
  -project lara.xcodeproj \
  -scheme lara \
  -configuration Release \
  -derivedDataPath "$PWD/build/DerivedData" \
  -destination 'generic/platform=iOS' \
  clean build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_ENTITLEMENTS="" \
  CODE_SIGNING_ALLOWED="NO" \
  ENABLE_DEBUG_DYLIB=NO

NEW_BIN="$PWD/build/DerivedData/Build/Products/Release-iphoneos/lara.app/lara"
if [ ! -f "$NEW_BIN" ]; then
  echo "ERROR: binary not found at $NEW_BIN" >&2
  echo "Listing build products:"
  find "$PWD/build/DerivedData/Build/Products/" -name "lara" -o -name "lara.app" -o -name "*.dylib" 2>/dev/null
  exit 1
fi

NEW_SIZE=$(wc -c < "$NEW_BIN")
echo "[*] New binary: $NEW_SIZE bytes"

if [ "$NEW_SIZE" -lt "$MIN_BINARY_SIZE" ]; then
  echo "ERROR: binary too small ($NEW_SIZE bytes, expected >$MIN_BINARY_SIZE)" >&2
  echo "Build likely failed. Checking for other products:"
  find "$PWD/build/DerivedData/Build/Products/" -type f \( -name "lara" -o -name "lara.debug.dylib" \) 2>/dev/null | while read f; do
    echo "  $f: $(wc -c < "$f") bytes"
  done
  exit 1
fi

echo "[*] Swapping binary..."
cp "$NEW_BIN" build/base/Payload/lara.app/lara

echo "[*] Removing old signatures..."
codesign --remove build/base/Payload/lara.app/lara 2>/dev/null || true
rm -rf build/base/Payload/lara.app/_CodeSignature
rm -f build/base/Payload/lara.app/embedded.mobileprovision

echo "[*] Signing with ldid..."
if ! command -v ldid >/dev/null 2>&1; then
  echo "ERROR: ldid not found" >&2
  exit 1
fi
ldid -SConfig/lara.entitlements build/base/Payload/lara.app/lara

SIGNED_SIZE=$(wc -c < build/base/Payload/lara.app/lara)
echo "[*] Signed binary: $SIGNED_SIZE bytes"

echo "[*] Packaging IPA..."
(cd build/base && zip -qr ../lara.ipa Payload)

echo
echo "[*] DONE"
ls -la build/lara.ipa
exit 0
