#!/usr/bin/env bash
# Builds launcher/ into build/Medium.app (arm64 only), signs it, and runs the arm64 check.
# MEDIUM_APP_OUT=<path>.app builds somewhere else, e.g. while build/Medium.app is open.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/launcher"
export SENTRY_BUILD_XCFRAMEWORK=1   # Sentry's kit from its source, see Package.swift
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Medium"
APP="${MEDIUM_APP_OUT:-$ROOT/build/Medium.app}"
case "$APP" in *.app) ;; *) echo "MEDIUM_APP_OUT must end in .app" >&2; exit 1 ;; esac
"$ROOT/ci/check-strings.py"
"$ROOT/ci/changelog.py"   # no version without its news
cmp "$ROOT/stickers.json" "$ROOT/docs/open/stickers.json"   # the page behind a shared link draws the same stickers
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Medium"
# What makes a crash report readable; stays here, ci/sentry-symbols.sh hands it to Sentry.
rm -rf "$ROOT/build/symbols/mac" && mkdir -p "$ROOT/build/symbols/mac" && dsymutil "$BIN" -o "$ROOT/build/symbols/mac/Medium.dSYM" 2>/dev/null || echo "warning: no symbols for crash reports" >&2
# Sentry's kit writes this Mac's folder into the program: another word of the same length stands there instead, also in the symbols.
python3 -I - "$HOME" "$APP/Contents/MacOS/Medium" "$ROOT/build/symbols/mac/Medium.dSYM/Contents/Resources/DWARF/Medium" <<'PY'
import os, sys
home = sys.argv[1].encode(); other = b"/" + b"_" * (len(home) - 1)
for p in filter(os.path.exists, sys.argv[2:]):
    d = open(p, "rb").read()
    if home in d: open(p, "wb").write(d.replace(home, other))
PY
strip -Sx "$APP/Contents/MacOS/Medium" 2>/dev/null   # debug symbols name this Mac's folders; re-signed below
cp -R "$ROOT/launcher/Resources/en.lproj" "$ROOT/launcher/Resources/de.lproj" "$APP/Contents/Resources/"
cp -R "$ROOT/launcher/Resources/Fonts" "$APP/Contents/Resources/Fonts"
cp -R "$ROOT/launcher/Resources/Sounds" "$APP/Contents/Resources/Sounds"
cp -R "$ROOT/launcher/Resources/Icons" "$APP/Contents/Resources/Icons"
cp "$ROOT/launcher/Resources/disc.png" "$APP/Contents/Resources/"   # the installer's disc
cp "$ROOT/LICENSE" "$ROOT/CREDITS.md" "$ROOT/changelog.json" "$ROOT/stickers.json" "$APP/Contents/Resources/"
cp "$ROOT/rosetta/steamwebhelper/NOTICE.txt" "$APP/Contents/Resources/steamwebhelper-NOTICE.txt"
cp "$ROOT/rosetta/COPYING.MinGW-w64-runtime.txt" "$APP/Contents/Resources/"   # start-up code in the Windows helpers
python3 "$ROOT/ci/credits-page.py" "$APP/Contents/Resources/Credits.html"
cp -R "$ROOT/profiles" "$APP/Contents/Resources/profiles"
# Path B: the guest setup script the app sends into a fresh Linux VM (VMManager).
mkdir -p "$APP/Contents/Resources/vm" && cp "$ROOT/vm/guest/setup.sh" "$APP/Contents/Resources/vm/setup.sh"
# Vulkan layer source and Wine patches setup.sh builds in the guest (sent along with the script).
cp -R "$ROOT/vm/guest/medium-vk-compat" "$APP/Contents/Resources/vm/medium-vk-compat"
cp -R "$ROOT/patches/wine" "$APP/Contents/Resources/vm/wine-patches"
# Rosetta path: Medium's steamwebhelper.exe stand-in (rosetta/steamwebhelper), built with llvm-mingw
# (MEDIUM_MINGW_CC, else the one ci/build-runtime.sh fetched).
MINGW_CC="${MEDIUM_MINGW_CC:-$ROOT/build/runtime/tools/llvm-mingw/bin/x86_64-w64-mingw32-clang}"
if [ -x "$MINGW_CC" ]; then
  mkdir -p "$ROOT/build/rosetta" "$APP/Contents/Resources/rosetta"
  "$MINGW_CC" -O2 -municode -mwindows -o "$ROOT/build/rosetta/steamwebhelper.exe" "$ROOT/rosetta/steamwebhelper/steamwebhelper.c"
  cp "$ROOT/build/rosetta/steamwebhelper.exe" "$APP/Contents/Resources/rosetta/"
  # Controller layer: Medium's xinput1_3/1_4 for remapping buttons per game (Windows DLLs, no Mach-O).
  MEDIUM_MINGW_BIN="$(dirname "$MINGW_CC")" "$ROOT/rosetta/xinput/build.sh" >/dev/null
  cp -R "$ROOT/build/rosetta/xinput" "$APP/Contents/Resources/rosetta/xinput"
else
  echo "warning: no x86_64 mingw compiler ($MINGW_CC); Steam windows stay black on the Rosetta path" >&2
fi
# Rosetta path: Wine's display driver with the DXMT export (rosetta/winemac/build.sh). An x86-64 Mach-O,
# allowed in the app by the owner's decision of 2026-12-21 (the only entry in ci/check-arm64.sh's allowlist).
SO="$ROOT/build/rosetta/winemac.so"
if [ ! -f "$SO" ] || [ ! -f "$ROOT/build/rosetta/wow64cpu.dll" ] || [ -n "$(find "$ROOT/rosetta/winemac" -type f \( -name "*.patch" -o -name build.sh \) -newer "$SO")" ]; then "$ROOT/rosetta/winemac/build.sh"; fi ||
  echo "warning: rosetta/winemac/build.sh failed; D3D10/11 games crash on the Rosetta path" >&2
if [ -f "$ROOT/build/rosetta/winemac.so" ]; then
  mkdir -p "$APP/Contents/Resources/rosetta"
  cp "$ROOT/build/rosetta/winemac.so" "$APP/Contents/Resources/rosetta/"
  # Wine's switch between 32-bit and 64-bit code, a Windows DLL (patch 0006).
  cp "$ROOT/build/rosetta/wow64cpu.dll" "$APP/Contents/Resources/rosetta/"
  # Without debug symbols: they name this Mac's folders. Exports (macdrv_functions) stay.
  strip -Sx "$APP/Contents/Resources/rosetta/winemac.so" 2>/dev/null
  codesign -s - -f "$APP/Contents/Resources/rosetta/winemac.so" 2>/dev/null
  # Its patches and build script travel with it (LGPL).
  cp -R "$ROOT/rosetta/winemac" "$APP/Contents/Resources/rosetta/winemac-source"
fi
# medium-vm (VM window + libkrun) is built by vm/medium-vm/build.sh; development builds find it in build/.
[ -x "$ROOT/build/medium-vm/medium-vm" ] || "$ROOT/vm/medium-vm/build.sh"
# App icon: compile the Icon Composer document (Liquid Glass, dark and tinted variants) when
# actool is available; otherwise use the pre-rendered fallback from ci/make-icon.py.
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$ROOT/launcher/Resources/AppIcon.icon" --compile "$APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 11.0 --app-icon AppIcon \
    --output-partial-info-plist "$(mktemp -d)/partial.plist" >/dev/null
else
  cp "$ROOT/launcher/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
# Where the app finds the runtime package's manifest.json (https, set per build).
RUNTIME_KEY=""
RUNTIME_GITHUB_REPO="$(. "$ROOT/ci/runtime.lock"; echo "${RUNTIME_GITHUB_REPO:-}")"
if [ -z "${MEDIUM_RUNTIME_URL:-}" ] && [ -n "$RUNTIME_GITHUB_REPO" ]; then
  MEDIUM_RUNTIME_URL="https://github.com/$RUNTIME_GITHUB_REPO/releases/download/runtime/manifest.json"
fi
if [ -n "${MEDIUM_RUNTIME_URL:-}" ]; then
  case "$MEDIUM_RUNTIME_URL" in https://*) ;; *) echo "MEDIUM_RUNTIME_URL must be https" >&2; exit 1 ;; esac
  RUNTIME_KEY="  <key>MediumRuntimeManifestURL</key><string>$MEDIUM_RUNTIME_URL</string>"
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Medium</string>
  <key>CFBundleDisplayName</key><string>Medium</string>
  <key>CFBundleIdentifier</key><string>app.medium.launcher</string>
  <key>CFBundleExecutable</key><string>Medium</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.17.1</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>de</string><string>en</string></array>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
$RUNTIME_KEY
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>LSRequiresNativeExecution</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <!-- Medium is no game: without this macOS turned to it instead of the Windows game (gamepolicyd log). -->
  <key>LSSupportsGameMode</key><false/>
  <!-- Medium reads the controller itself; macOS should not steer its windows on top of that. -->
  <key>GCSupportsControllerUserInteraction</key><true/>
  <key>GCSupportedGameControllers</key><array><dict><key>ProfileName</key><string>ExtendedGamepad</string></dict></array>
  <!-- A friend's disc: a link of ours (medium://open/…) or a .medium file. -->
  <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>app.medium.disc</string><key>CFBundleURLSchemes</key><array><string>medium</string></array></dict></array>
  <key>UTExportedTypeDeclarations</key><array><dict><key>UTTypeIdentifier</key><string>app.medium.disc</string><key>UTTypeDescription</key><string>Medium Disc</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array><key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>medium</string></array></dict></dict></array>
  <key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Medium Disc</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>app.medium.disc</string></array></dict></array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Medium talks to its companion app on your phone, in your own network only.</string>
</dict></plist>
PLIST
# Sign with a stable identity when one exists (MEDIUM_SIGN_IDENTITY, else the first Apple Development
# certificate): Keychain approvals ("Immer erlauben") then survive rebuilds. Ad hoc otherwise.
SIGN_ID="${MEDIUM_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"
codesign -s "${SIGN_ID:--}" --force "$APP"
"$ROOT/ci/check-arm64.sh" "$APP"
echo "built $APP"
