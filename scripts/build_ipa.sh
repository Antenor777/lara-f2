#!/bin/bash
set -euo pipefail

UPSTREAM_IPA_URL="https://github.com/Ping-2o/lara-f2/releases/download/v1.0.11/lara-f2.ipa"

rm -rf build/
mkdir -p build

echo "[*] Downloading upstream v1.0.11 IPA (known working base)..."
curl -sL "$UPSTREAM_IPA_URL" -o build/upstream.ipa
ls -la build/upstream.ipa

echo "[*] Extracting upstream IPA..."
mkdir -p build/base
unzip -qo build/upstream.ipa -d build/base

echo "[*] Building modified binary..."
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

NEW_BIN="$PWD/build/DerivedData/Build/Products/Debug-iphoneos/lara.app/lara"
if [ ! -f "$NEW_BIN" ]; then
  echo "ERROR: binary not found at $NEW_BIN" >&2
  exit 1
fi

echo "[*] New binary: $(wc -c < "$NEW_BIN") bytes"
echo "[*] Upstream binary: $(wc -c < build/base/Payload/lara.app/lara) bytes"

echo "[*] Swapping binary in upstream bundle..."
cp "$NEW_BIN" build/base/Payload/lara.app/lara

echo "[*] Removing old code signatures..."
codesign --remove build/base/Payload/lara.app/lara 2>/dev/null || true
rm -rf build/base/Payload/lara.app/_CodeSignature
rm -f build/base/Payload/lara.app/embedded.mobileprovision

echo "[*] Pseudo-signing with ldid..."
if ! command -v ldid >/dev/null 2>&1; then
  echo "ERROR: ldid not found" >&2
  exit 1
fi
ldid -SConfig/lara.entitlements build/base/Payload/lara.app/lara

echo "[*] Zipping final IPA..."
(cd build/base && zip -qr ../lara.ipa Payload)

echo
echo "[*] DONE: build/lara.ipa"
ls -la build/lara.ipa
exit 0
