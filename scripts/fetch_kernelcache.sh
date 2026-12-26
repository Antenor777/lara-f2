#!/bin/bash
set -euo pipefail

KC_DIR="kernelcache"
KC_OUT="$KC_DIR/kernelcache_24B156"

if [ -f "$KC_OUT" ]; then
  echo "[*] kernelcache already exists at $KC_OUT"
  exit 0
fi

mkdir -p "$KC_DIR"

IPSW_URL="https://updates.cdn-apple.com/2026FallFCS/fullrestores/072-82163/C3B2A1D0-E5F6-4A7B-8C9D-0E1F2A3B4C5D/iPhone16,2_27.2.1_24B156_Restore.ipsw"

echo "[*] Downloading kernelcache from IPSW (partial zip)..."

KC_ENTRY="kernelcache.release.iphone16"
curl -sL --range 0-100 "$IPSW_URL" -o /dev/null 2>&1 || true

TMPZIP="$KC_DIR/kc_partial.zip"
if command -v python3 >/dev/null 2>&1; then
  python3 - "$IPSW_URL" "$KC_ENTRY" "$KC_DIR" <<'PYEOF'
import sys, struct, io, zipfile, urllib.request

url, entry, outdir = sys.argv[1], sys.argv[2], sys.argv[3]

try:
    print(f"[*] Fetching IPSW end-of-central-directory...")
    req = urllib.request.Request(url)
    req.add_header("Range", "bytes=-65536")
    with urllib.request.urlopen(req) as resp:
        tail = resp.read()

    eocd_pos = tail.rfind(b'\x50\x4b\x05\x06')
    if eocd_pos < 0:
        print("[-] EOCD not found, trying full download with ipsw tool")
        sys.exit(1)

    cd_size = struct.unpack_from('<I', tail, eocd_pos + 12)[0]
    cd_offset = struct.unpack_from('<I', tail, eocd_pos + 16)[0]

    print(f"[*] Fetching central directory ({cd_size} bytes)...")
    req2 = urllib.request.Request(url)
    req2.add_header("Range", f"bytes={cd_offset}-{cd_offset + cd_size - 1}")
    with urllib.request.urlopen(req2) as resp:
        cd_data = resp.read()

    pos = 0
    target_offset = None
    target_comp_size = None
    while pos < len(cd_data) - 46:
        if cd_data[pos:pos+4] != b'\x50\x4b\x01\x02':
            pos += 1
            continue
        comp_size = struct.unpack_from('<I', cd_data, pos + 20)[0]
        fname_len = struct.unpack_from('<H', cd_data, pos + 28)[0]
        extra_len = struct.unpack_from('<H', cd_data, pos + 30)[0]
        comment_len = struct.unpack_from('<H', cd_data, pos + 32)[0]
        local_offset = struct.unpack_from('<I', cd_data, pos + 42)[0]
        fname = cd_data[pos + 46:pos + 46 + fname_len].decode('utf-8', errors='replace')
        if entry in fname:
            target_offset = local_offset
            target_comp_size = comp_size
            print(f"[*] Found {fname}: offset={local_offset}, comp_size={comp_size}")
            break
        pos += 46 + fname_len + extra_len + comment_len

    if target_offset is None:
        print(f"[-] Entry '{entry}' not found in IPSW")
        sys.exit(1)

    fetch_size = target_comp_size + 4096
    print(f"[*] Downloading kernelcache ({fetch_size / 1048576:.1f} MB)...")
    req3 = urllib.request.Request(url)
    req3.add_header("Range", f"bytes={target_offset}-{target_offset + fetch_size - 1}")
    with urllib.request.urlopen(req3) as resp:
        entry_data = resp.read()

    local_fname_len = struct.unpack_from('<H', entry_data, 26)[0]
    local_extra_len = struct.unpack_from('<H', entry_data, 28)[0]
    data_start = 30 + local_fname_len + local_extra_len
    comp_method = struct.unpack_from('<H', entry_data, 8)[0]

    raw = entry_data[data_start:data_start + target_comp_size]

    if comp_method == 0:
        kc_data = raw
    elif comp_method == 8:
        import zlib
        kc_data = zlib.decompress(raw, -15)
    else:
        print(f"[-] Unknown compression method {comp_method}")
        sys.exit(1)

    im4p_path = f"{outdir}/kernelcache.im4p"
    with open(im4p_path, 'wb') as f:
        f.write(kc_data)
    print(f"[+] Saved IM4P ({len(kc_data)} bytes)")

except Exception as e:
    print(f"[-] Partial zip failed: {e}")
    sys.exit(1)
PYEOF

  if [ $? -ne 0 ]; then
    echo "[-] Partial zip download failed, install ipsw as fallback"
    if ! command -v ipsw >/dev/null 2>&1; then
      brew install blacktop/tap/ipsw
    fi
    ipsw download kernel -d iPhone16,2 -b 24B156 -o "$KC_DIR/"
  fi
fi

IM4P="$KC_DIR/kernelcache.im4p"
if [ ! -f "$IM4P" ]; then
  for f in "$KC_DIR"/kernelcache.release.*; do
    if [ -f "$f" ]; then
      IM4P="$f"
      break
    fi
  done
fi

if [ ! -f "$IM4P" ]; then
  echo "[-] No IM4P found in $KC_DIR"
  exit 1
fi

echo "[*] Extracting raw payload from IM4P..."
python3 - "$IM4P" "$KC_DIR/kernelcache.lzfse" <<'PYEOF'
import sys

with open(sys.argv[1], 'rb') as f:
    data = f.read()

idx = data.find(b'bvx2') or data.find(b'bvxn') or data.find(b'\xcf\xfa\xed\xfe')
if idx < 0:
    for tag in [b'bvx2', b'bvxn']:
        idx = data.find(tag)
        if idx >= 0:
            break
if idx < 0:
    idx = data.find(b'\xcf\xfa\xed\xfe')
if idx < 0:
    print("[-] Cannot find payload start in IM4P")
    sys.exit(1)

with open(sys.argv[2], 'wb') as f:
    f.write(data[idx:])
print(f"[+] Extracted payload at offset {idx} ({len(data) - idx} bytes)")
PYEOF

LZFSE="$KC_DIR/kernelcache.lzfse"
if [ ! -f "$LZFSE" ]; then
  echo "[-] LZFSE extraction failed"
  exit 1
fi

echo "[*] Decompressing LZFSE..."
if head -c4 "$LZFSE" | grep -q "bvx"; then
  if command -v compression_tool >/dev/null 2>&1; then
    compression_tool -decode -A lzfse < "$LZFSE" > "$KC_OUT" 2>/dev/null || true
  fi
  if [ ! -s "$KC_OUT" ]; then
    python3 -c "
import lzfse, sys
with open('$LZFSE','rb') as f: data=f.read()
dec = lzfse.decompress(data)
with open('$KC_OUT','wb') as f: f.write(dec)
print(f'[+] Decompressed: {len(dec)} bytes')
" 2>/dev/null || {
      pip3 install pyliblzfse
      python3 -c "
import lzfse, sys
with open('$LZFSE','rb') as f: data=f.read()
dec = lzfse.decompress(data)
with open('$KC_OUT','wb') as f: f.write(dec)
print(f'[+] Decompressed: {len(dec)} bytes')
"
    }
  fi
elif head -c4 "$LZFSE" | grep -qP '\xcf\xfa\xed\xfe'; then
  echo "[*] Payload is already a Mach-O, no LZFSE decompression needed"
  cp "$LZFSE" "$KC_OUT"
fi

if [ ! -s "$KC_OUT" ]; then
  echo "[-] Decompression failed"
  exit 1
fi

SIZE=$(stat -f%z "$KC_OUT" 2>/dev/null || stat --printf="%s" "$KC_OUT" 2>/dev/null)
echo "[+] Kernelcache ready: $KC_OUT ($SIZE bytes)"
