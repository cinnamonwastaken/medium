#!/usr/bin/env bash
# Builds build/dist/Medium.dmg for sharing: a fresh Medium.app, a link to Applications, a short note.
# Leaves build/Medium.app alone. Signed ad hoc on purpose: an Apple Development certificate does not
# satisfy Gatekeeper on other Macs and carries the owner's email address. Without notarization
# (paid Apple Developer Program) macOS blocks the first start; the note explains "Open Anyway".
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/dist"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT"
MEDIUM_APP_OUT="$STAGE/Medium.app" MEDIUM_SIGN_IDENTITY="${MEDIUM_DMG_IDENTITY:--}" "$ROOT/ci/build-app.sh"
# build-app.sh only warns about these; without them Steam or games fail on another Mac.
for f in steamwebhelper.exe winemac.so wow64cpu.dll xinput/x86_64-windows/xinput1_4.dll xinput/i386-windows/xinput1_3.dll; do
  [ -f "$STAGE/Medium.app/Contents/Resources/rosetta/$f" ] || { echo "missing from the app: $f" >&2; exit 1; }
done
codesign --verify --strict "$STAGE/Medium.app"
if grep -rlaF "$HOME" "$STAGE/Medium.app"; then echo "the app contains this Mac's home folder path" >&2; exit 1; fi
ln -s /Applications "$STAGE/Applications"
[ -z "$(find "$ROOT/rosetta/winemac" -type f \( -name "*.patch" -o -name build.sh \) -newer "$ROOT/build/rosetta/winemac.so")" ] || { echo "winemac.so is older than its patches: run rosetta/winemac/build.sh" >&2; exit 1; }
cat > "$STAGE/Read Me First.txt" <<'NOTE'
Medium: Windows games on Apple silicon Macs
Needs macOS 27 or later and an Apple silicon Mac (M1 or later).

1. Drag Medium onto Applications. Or just open it: it offers to move there by itself.
2. Open Medium. macOS warns that it couldn't check the app for malware. That is not a virus alert: it appears for
   every app whose maker hasn't paid for Apple's check, and Medium is a free hobby project. Click Done, not Move to Trash.
3. Open System Settings > Privacy & Security, scroll down and click Open Anyway next to Medium.
   macOS may ask for your password. You do this once for each new version of Medium.
   Only open Medium if you got it from github.com/cinnamonwastaken/medium. All its code is there too.
4. The welcome screen walks you through Steam sign-in and installs what games need.

---

1. Medium auf Programme ziehen. Oder einfach öffnen: Es bietet an, selbst dorthin umzuziehen.
2. Medium öffnen. macOS warnt, dass es die App nicht auf Schadsoftware prüfen konnte. Das ist kein Virenfund: Die Meldung
   kommt bei jeder App, für die Apples Prüfung nicht bezahlt wurde, und Medium ist ein kostenloses Hobbyprojekt.
   Fertig klicken, nicht "In den Papierkorb legen".
3. Systemeinstellungen > Datenschutz & Sicherheit öffnen, nach unten scrollen und bei Medium auf
   "Dennoch öffnen" klicken. macOS fragt eventuell nach deinem Passwort. Das ist einmal pro neuer Version nötig.
   Öffne Medium nur, wenn du es von github.com/cinnamonwastaken/medium hast. Dort steht auch der ganze Code.
4. Der Willkommensbildschirm führt durch die Steam-Anmeldung und installiert, was Spiele brauchen.
NOTE
# The window: Medium's own picture, big icons in their places. Finder reads it from .DS_Store, which ci/dmg/layout.py writes.
WORK="$(mktemp -d)"
trap 'hdiutil detach -quiet "$WORK/image" 2>/dev/null || true; rm -rf "$STAGE" "$WORK"' EXIT
swiftc -O "$ROOT/ci/dmg/background.swift" -o "$WORK/background" && clang "$ROOT/ci/dmg/alias.c" -framework CoreServices -o "$WORK/alias"
mkdir -p "$STAGE/.background" "$WORK/image"
"$WORK/background" "$STAGE/.background/background.tiff" "$ROOT/launcher/Resources/Fonts"
hdiutil create -quiet -volname Medium -srcfolder "$STAGE" -fs HFS+ -format UDRW "$WORK/open.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$WORK/image" "$WORK/open.dmg"
"$WORK/alias" "$WORK/image/.background/background.tiff" > "$WORK/picture.alias"
python3 -I "$ROOT/ci/dmg/layout.py" "$WORK/picture.alias" "$WORK/image/.DS_Store"
codesign --verify --strict "$WORK/image/Medium.app"
hdiutil detach -quiet "$WORK/image"
hdiutil convert -quiet "$WORK/open.dmg" -format ULFO -ov -o "$OUT/Medium.dmg"
echo "built $OUT/Medium.dmg ($(du -h "$OUT/Medium.dmg" | cut -f1))"
