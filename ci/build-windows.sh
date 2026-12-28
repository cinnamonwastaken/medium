#!/usr/bin/env bash
# Medium for Windows: tests, one exe, a read-me and the licences, packed for sharing.
#   ci/build-windows.sh          → build/dist/Medium-Setup.exe (installs itself), Medium-Windows.zip (older versions update from it) and Medium for Windows/
# Runs on a Mac, on Linux and in Git Bash on Windows; needs the .NET SDK 10 or later and Python 3.
# MEDIUM_OFFLINE=1 takes every package from the local NuGet cache and never asks the network.
# MEDIUM_DOTNET=10.0.15 builds with that .NET runtime instead of the one in Medium.csproj (for test builds; it says so at the end).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/dist"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 DOTNET_ROLL_FORWARD=Major
python3 -c "" 2>/dev/null || { echo "Python 3 is missing" >&2; exit 1; }
command -v dotnet >/dev/null || { echo "the .NET SDK is missing: https://dotnet.microsoft.com/download" >&2; exit 1; }
SOURCE=()
if [ "${MEDIUM_OFFLINE:-}" = 1 ]; then mkdir "$WORK/empty"; SOURCE=(--source "$WORK/empty"); fi

PINNED="$(sed -n 's/.*<RuntimeFrameworkVersion>\(.*\)<.*/\1/p' "$ROOT/windows/Medium/Medium.csproj")"; NET="${MEDIUM_DOTNET:-$PINNED}"
python3 -I "$ROOT/ci/changelog.py"   # no version without its news
echo "tests"
dotnet build "$ROOT/windows/Tests" -v quiet ${SOURCE[@]+"${SOURCE[@]}"}
dotnet test "$ROOT/windows/Tests" --no-build | tail -1

echo "exe"
dotnet publish "$ROOT/windows/Medium" -c Release -r win-x64 -v quiet -p:RuntimeFrameworkVersion="$NET" -o "$WORK/out" ${SOURCE[@]+"${SOURCE[@]}"}
EXE="$WORK/out/Medium.exe"
[ "$(ls "$WORK/out")" = "Medium.exe" ] || { echo "more than one file was published:" >&2; ls "$WORK/out" >&2; exit 1; }

# The exe is compressed, so what it says about this computer is looked for in Medium's own part before that.
DLL="$ROOT/windows/Medium/obj/Release/net10.0/win-x64/Medium.dll"
python3 - "$EXE" "$DLL" "$HOME" "$(git -C "$ROOT" config user.email || true)" "${USERPROFILE:-}" <<'PY'
import struct, sys
exe, dll, home, mail, windows = sys.argv[1:]
data = open(exe, "rb").read()
pe = struct.unpack_from("<I", data, 0x3C)[0]
assert data[:2] == b"MZ" and data[pe:pe + 4] == b"PE\0\0", "not a Windows program"
machine, = struct.unpack_from("<H", data, pe + 4)
subsystem, = struct.unpack_from("<H", data, pe + 24 + 68)
assert machine == 0x8664, "not x86-64"
assert subsystem == 2, "would open a console window"
for name, part in ((exe, data), (dll, open(dll, "rb").read())):
    for word in filter(None, (home, mail, windows, windows.replace("\\", "/"))):
        for kind in ("utf-8", "utf-16-le"):
            assert word.encode(kind) not in part, f"{name} contains a personal detail of this computer"
    assert b"--shots" not in part and "--shots".encode("utf-16-le") not in part, "the test tool is inside"
print("checked: x86-64, no console window, no personal details")
PY

echo "package"
STAGE="$WORK/Medium for Windows"
mkdir -p "$STAGE" "$OUT"
cp "$EXE" "$STAGE/"
# Windows' Editor before 2018 needs its own line ends.
{ printf '\357\273\277'; sed 's/$/\r/' "$ROOT/windows/Read Me First.txt"; } > "$STAGE/Read Me First.txt"
P="${NUGET_PACKAGES:-$HOME/.nuget/packages}"
RT="$P/microsoft.netcore.app.runtime.win-x64/$NET"
{
  cat "$ROOT/windows/licenses/intro.txt"
  while IFS='|' read -r name file; do
    printf '\n\n%s\n%s\n\n' "================================================================" "$name"
    [ -s "$file" ] || { echo "licence missing: $file" >&2; exit 1; }
    cat "$file"
  done <<LIST
Medium|$ROOT/LICENSE
.NET runtime|$RT/LICENSE.TXT
.NET runtime, notices|$RT/THIRD-PARTY-NOTICES.TXT
Avalonia|$ROOT/windows/licenses/Avalonia.txt
Avalonia, notices|$ROOT/windows/licenses/Avalonia-notices.txt
MicroCom|$ROOT/windows/licenses/MicroCom.txt
Tmds.DBus|$ROOT/windows/licenses/Tmds.DBus.txt
Phosphor Icons|$ROOT/windows/Medium/Assets/Icons/LICENSE
SkiaSharp|$P/skiasharp/2.88.9/LICENSE.txt
Skia and others in SkiaSharp, notices|$P/skiasharp.nativeassets.win32/2.88.9/THIRD-PARTY-NOTICES.txt
HarfBuzzSharp|$P/harfbuzzsharp/8.3.1.1/LICENSE.txt
HarfBuzz and others in HarfBuzzSharp, notices|$P/harfbuzzsharp.nativeassets.win32/8.3.1.1/THIRD-PARTY-NOTICES.txt
ANGLE|$(ls "$P"/avalonia.angle.windows.natives/*/LICENSE | head -1)
QRCoder|$P/qrcoder/1.9.0/LICENSE.txt
WebView2 SDK|$P/microsoft.web.webview2/1.0.4443.33/LICENSE.txt
WebView2 SDK, notices|$P/microsoft.web.webview2/1.0.4443.33/NOTICE.txt
Sentry|$ROOT/windows/licenses/Sentry.txt
Bricolage Grotesque (shipped as "Medium Text" and "Medium Display", a modified cut)|$ROOT/windows/Medium/Assets/Fonts/BricolageGrotesque-OFL.txt
LIST
} | sed 's/\r$//; s/$/\r/' > "$STAGE/Licenses.txt"
python3 "$ROOT/ci/credits-page.py" "$STAGE/Credits.html"
rm -f "$OUT/Medium-Windows.zip"
if command -v zip >/dev/null; then (cd "$WORK" && zip -qrX "$OUT/Medium-Windows.zip" "Medium for Windows")
else python3 -c 'import shutil,sys; shutil.make_archive(sys.argv[1][:-4], "zip", sys.argv[2], "Medium for Windows")' "$OUT/Medium-Windows.zip" "$WORK"; fi
cp "$EXE" "$OUT/Medium-Setup.exe"   # the same program: under this name it installs itself, see Core/Setup.cs
mkdir -p "$OUT/Medium for Windows"
cp "$STAGE"/* "$OUT/Medium for Windows/"
echo "built $OUT/Medium-Windows.zip ($(du -h "$OUT/Medium-Windows.zip" | cut -f1))"
[ "$NET" = "$PINNED" ] || echo "note: built with .NET $NET, the project asks for $PINNED"
