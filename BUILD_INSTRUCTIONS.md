# lara-f2 — Build Instructions (iPhone16,2 / iOS 27.2.1 / 24B156)

## Prerequisites

- **macOS** with **Xcode 16+** (iOS 27 SDK)
- Apple Developer account (free tier works for sideload, 7-day cert)
- iPhone 15 Pro Max (iPhone16,2) on iOS 27.2.1 (build 24B156)
- **Do NOT update past 27.2.1** — iOS 27.3 kills the entire chain

## Step 0: Kernel addresses (ALREADY RESOLVED)

All iPhone16,2/24B156 kernel addresses in `lara/kexploit/target_device.h`
have been resolved from the decompressed kernelcache (xnu-13432.42.3~28,
RELEASE_ARM64_T8122). No manual symbol resolution is needed.

Decompressed kernelcache is at `kernelcache/kernelcache.macho` (73 MB).
Rename it to `kernelcache_24B156` for bundling (Step 2 below).

## Step 1: Xcode project setup

1. Open `lara.xcodeproj` in Xcode
2. Add the new KASLR files to the project:
   - `lara/kexploit/kaslr/leak.c`
   - `lara/kexploit/kaslr/leak.h`
   - `lara/kexploit/kaslr/kaslr_slide.c`
   - `lara/kexploit/kaslr/kaslr_slide.h`
   - `lara/kexploit/kaslr/kaslr_log.h`
3. Add `lara/kexploit/target_device.h` to the project
4. Set the build target to `KRW_TARGET_16_2_24B156`:
   - Build Settings → Preprocessor Macros → add: `KRW_TARGET=2`
   - Or: edit `target_device.h` line 23 to set `#define KRW_TARGET KRW_TARGET_16_2_24B156`

## Step 2: Bundle the kernelcache

The LZFSE KASLR leak needs the decompressed kernelcache at runtime.

1. Rename the raw kernelcache to `kernelcache_24B156`
2. Add it to the Xcode project as a bundle resource
3. Verify it appears in Build Phases → Copy Bundle Resources

The app looks for it in this order:
- Bundle: `kernelcache_24B156` (no extension)
- Bundle: `kernelcache.im4p`
- Bundle: `kernelcache` (no extension)
- Documents: `<app_documents>/kernelcache_24B156`

## Step 3: Link required frameworks

The project should already link these, but verify:
- `IOKit.framework`
- `Security.framework`
- `liblzfse.tbd` (or build lzfse from source and link statically)
- `libcompression.tbd`

The kaslr_slide.c uses compression framework APIs for LZFSE decompression.

## Step 4: Entitlements

The app needs:
- `com.apple.developer.kernel.increased-memory-limit` (for kernelcache loading)
- An App Group entitlement (any — required for worse_query sandbox escape)
- `com.apple.security.exception.iokit-user-client-class` (for ANE IOKit)

Check that `lara.entitlements` has these. The App Group entitlement works
with free Apple ID sideload signing.

## Step 5: Build and sign

```
Xcode → Product → Archive → Distribute → Ad Hoc / Development
```

Or via command line:
```bash
xcodebuild -project lara.xcodeproj \
  -scheme lara \
  -configuration Release \
  -sdk iphoneos \
  -archivePath build/lara.xcarchive \
  archive

xcodebuild -exportArchive \
  -archivePath build/lara.xcarchive \
  -exportPath build/ipa \
  -exportOptionsPlist ExportOptions.plist
```

For sideload without paid developer account:
1. Open in Xcode
2. Set your Apple ID as the signing team
3. Build & Run directly to device via USB
4. Trust the developer certificate on device: Settings → General → VPN & Device Management

## Step 6: Install and run

1. Install via Xcode (USB) or via SideStore / AltStore
2. Trust the certificate if sideloaded
3. Open the app — it will:
   - Attempt LZFSE KASLR leak (may take 30-120 seconds)
   - Calibrate ANE kR/W primitives
   - Walk kernel structs to find current process
   - Report success or error code
4. If kernel R/W succeeds, all data-only features are available

## Troubleshooting

| Error code | Meaning | Fix |
|------------|---------|-----|
| -1 | No Documents directory | Reinstall app |
| -6 | HWX template load failed | Check .hwx files in bundle |
| -7 | KASLR leak failed | Check kernelcache is bundled; check logs |
| -8/-9/-10 | Calibration failed | Wrong target_A/target_B addresses |
| -11 | Task not found | Wrong g_ANEDriver or struct offsets |
| -12/-13 | PID mismatch | Wrong proc/task relationship offset |
| -14/-15 | proc_ro/vm_map invalid | Wrong struct offsets for 24B156 |
| -24 | ANE capability fix failed | ANE driver mismatch |

## What's modified from upstream lara-f2

| File | Change |
|------|--------|
| `lara/funcs/isunsupported.swift` | Added iPhone16,2 to allowed devices, expanded iOS range to 27.0–27.2.x |
| `lara/kexploit/offsets.m` | Expanded version gate from `<27.1` to `<27.3` |
| `lara/kexploit/target_device.h` | **NEW** — build-time device/KASLR method selection |
| `lara/kexploit/libkrw.m` | Added LZFSE KASLR path (`krw_pin_slide_lzfse`), conditional on `KRW_KASLR_METHOD==2`. Symbol table uses target_device.h macros. 24B156 proc derivation via bsd_info_ro back-pointer |
| `lara/kexploit/kaslr/` | **NEW** — Terminus KASLR leak files (leak.c/h, kaslr_slide.c/h, kaslr_log.h) |

## Struct offsets (24B156, universal across devices)

From Terminus `offsets_24b156.h`:

```
proc_pid            = 0x60
proc_list_next      = 0x00
proc_list_prev      = 0x08
proc_proc_ro        = 0x18
proc_ro_task        = 0x08
task_map            = 0x28
task_threads        = 0x50
task_itk_space      = 0x310
task_bsd_info_ro    = 0x318
ipc_space_table     = 0x48
ipc_entry_object    = 0x00
ipc_port_kobject    = 0x50
ipc_entry_size      = 0x18
```

These match what lara-f2 hardcodes. The `task_bsd_info_ro` (0x318) is used
in the new 24B156 code path to derive proc from task.

## Notes

- **Semi-untethered**: exploit must be re-run after every reboot
- **No persistence**: changes to protected files revert on reboot
- **No kcall**: SPTM blocks all code execution in kernel space
- **7-day cert rotation**: free Apple ID certs expire weekly; use SideStore for auto-refresh
- **Backup before testing**: wrong offsets = kernel panic = forced reboot
