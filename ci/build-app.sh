#!/usr/bin/env bash
# Builds launcher/ into build/Medium.app (arm64 only), signs ad hoc, and runs the arm64 check.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/launcher"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Medium"
APP="$ROOT/build/Medium.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Medium"
cp -R "$ROOT/profiles" "$APP/Contents/Resources/profiles"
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
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>de</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
$RUNTIME_KEY
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>LSRequiresNativeExecution</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign -s - --force "$APP"
"$ROOT/ci/check-arm64.sh" "$APP"
echo "built $APP"
