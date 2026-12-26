#!/usr/bin/env bash
# The companion app for Android: tests, one signed APK.   ci/build-android.sh → build/dist/Medium-Android.apk
# Needs the Android SDK (platform 37) and Gradle 9. MEDIUM_OFFLINE=1 never asks the network.
# The signing key lies outside the repository (MEDIUM_ANDROID_KEYS, default ~/.medium-android) and is made on first use.
# Android takes an update only from the same key: keep a copy of that folder, and never publish it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/dist"; KEYS="${MEDIUM_ANDROID_KEYS:-$HOME/.medium-android}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
umask 077
if [ ! -s "$KEYS/release.jks" ]; then
  mkdir -p "$KEYS"
  openssl rand -hex 24 > "$KEYS/password"
  keytool -genkeypair -keystore "$KEYS/release.jks" -storetype PKCS12 -storepass:file "$KEYS/password" -alias medium -keyalg EC -groupname secp256r1 -validity 12000 -dname "CN=Medium"
  echo "new signing key in $KEYS: keep a copy of it"
fi
umask 022
# Windows for the phone. Packs again only what changed.
"$ROOT/ci/build-android-engine.sh" --only pack
# The licences of everything inside the app; it shows them under "Licences".
A="$ROOT/android/app/src/main/assets"; mkdir -p "$A"
{
  while IFS='|' read -r name file; do
    printf '%s\n\n' "$name"; [ -s "$file" ] || { echo "licence missing: $file" >&2; exit 1; }; cat "$file"; printf '\n\n\n'
  done <<LIST
Medium|$ROOT/LICENSE
Bricolage Grotesque|$ROOT/windows/Medium/Assets/Fonts/BricolageGrotesque-OFL.txt
Phosphor Icons|$ROOT/windows/Medium/Assets/Icons/LICENSE
Sentry for Android|$ROOT/android/licenses/Sentry-MIT.txt
AndroidX and Jetpack Compose (The Android Open Source Project), Kotlin and kotlinx.coroutines (JetBrains and contributors)|$ROOT/android/licenses/Apache-2.0.txt
LIST
  cat "$ROOT/build/android-runtime/Licenses-engine.txt"
} > "$A/Licenses.txt"

"$ROOT/android/run.sh" :app:testDebugUnitTest :app:assembleRelease
echo "tests passed"
mkdir -p "$ROOT/build/symbols/android" && cp "$ROOT/android/app/build/outputs/mapping/release/mapping.txt" "$ROOT/build/symbols/android/"   # for ci/sentry-symbols.sh
T="$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)"
mkdir -p "$OUT"
"$T/zipalign" -f -P 16 4 "$ROOT/android/app/build/outputs/apk/release/app-release-unsigned.apk" "$OUT/Medium-Android.tmp"
"$T/apksigner" sign --ks "$KEYS/release.jks" --ks-pass "file:$KEYS/password" --v4-signing-enabled false --out "$OUT/Medium-Android.apk" "$OUT/Medium-Android.tmp"
rm -f "$OUT/Medium-Android.tmp"
"$T/apksigner" verify --min-sdk-version 31 "$OUT/Medium-Android.apk"
# Nothing about this computer inside.
python3 - "$OUT/Medium-Android.apk" "$HOME" "$(git -C "$ROOT" config user.email || true)" <<'PY'
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
for n in z.namelist():
    d = z.read(n)
    for w in filter(None, sys.argv[2:]): assert w.encode() not in d and w.encode("utf-16-le") not in d, f"{n} contains a personal detail of this computer"
PY
echo "built $OUT/Medium-Android.apk ($(du -h "$OUT/Medium-Android.apk" | cut -f1))"
