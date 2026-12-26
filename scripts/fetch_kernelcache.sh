#!/bin/bash
set -euo pipefail

KC_DIR="kernelcache"
KC_OUT="$KC_DIR/kernelcache_24B156"

if [ -f "$KC_OUT" ]; then
  echo "[*] kernelcache already exists at $KC_OUT"
  exit 0
fi

mkdir -p "$KC_DIR"

RELEASE_URL="https://github.com/Antenor777/lara-f2/releases/download/kernelcache-assets/kernelcache_24B156"

echo "[*] Downloading kernelcache from release assets..."
curl -sL "$RELEASE_URL" -o "$KC_OUT"

if [ ! -s "$KC_OUT" ]; then
  echo "[-] Download failed"
  exit 1
fi

SIZE=$(stat -f%z "$KC_OUT" 2>/dev/null || stat --printf="%s" "$KC_OUT" 2>/dev/null)
echo "[+] Kernelcache ready: $KC_OUT ($SIZE bytes)"
