#!/bin/bash
# Builds two of Wine's files for Medium's Rosetta backend, from WineHQ's wine-11.23 source plus nine
# patches: the x86-64 macOS display driver (winemac.so) and wow64cpu.dll (a Windows DLL), which
# switches between 32-bit and 64-bit code:
#   0001  wine-staging's no-flicker patch (the only staging patch to winemac.drv; Gcenx's
#         wine-staging 11.23 build has it, so the driver matches the rest of that Wine)
#   0002  Medium's export of macdrv_functions for DXMT (D3D10/11 on Metal). Without it DXMT finds
#         no Metal view in Gcenx's Wine and games crash ("Failed to create metal view").
#   0003  Medium's frame times for the smoothness results (off unless Medium created <bottle>/.medium-frames).
#   0004  Playing with the trackpad: two fingers turn the camera, keys act as mouse buttons, per game from
#         C:\medium\trackpad\<exe>.conf (nothing changes without that file).
#   0005  A frame limit that can change while a game runs, from C:\medium\limit\<exe>.
#   0006  wow64cpu.dll checks every switch between 32-bit and 64-bit code and repeats it when Rosetta
#         missed it. Without it 32-bit games crash (0xC0000005), mostly while Direct3D 9 starts OpenGL.
#   0007  Frames stay in step with the display (DXMT switches that off), unless C:\medium\sync\<exe> says 0.
#   0008  The Mac's own shortcuts (Command-W, -M, -H, -Q) in windows that are no game; copy and paste in Steam.
#   0009  A picture of the game's next frame when Medium asks for one (C:\medium\shot\<exe>.want).
# The result replaces lib/wine/x86_64-unix/winemac.so in ~/Library/Application Support/Medium/Rosetta
# (RosettaRuntime.installDriver). It is an x86-64 Mach-O, run by Rosetta like the Wine it belongs to.
# wow64cpu.dll replaces the one in lib/wine/x86_64-windows (RosettaRuntime.installModeSwitch).
#
# Needs: Rosetta 2, Xcode's clang, Homebrew bison (>= 3), llvm-mingw (build/runtime/tools, from
# ci/build-runtime.sh). Output: build/rosetta/winemac.so and wow64cpu.dll. Takes about a minute on an M5.
set -euo pipefail

VERSION=11.23
WINE_SHA256=b3eeee8837383b3eefb65e5b95851a2568d1dc54702cb100207dd0082b1a227f
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/rosetta/winemac"
WORK="${MEDIUM_WINEMAC_WORK:-$ROOT/build/winemac}"
OUT="$ROOT/build/rosetta/winemac.so"
MINGW="${MEDIUM_MINGW_BIN:-$ROOT/build/runtime/tools/llvm-mingw/bin}"
BISON="${MEDIUM_BISON_BIN:-/opt/homebrew/opt/bison/bin}"

mkdir -p "$WORK" "$(dirname "$OUT")"
cd "$WORK"
TARBALL="wine-$VERSION.tar.xz"
if [ ! -f "$TARBALL" ]; then
    curl -fL -o "$TARBALL.part" "https://dl.winehq.org/wine/source/11.x/$TARBALL"
    mv "$TARBALL.part" "$TARBALL"
fi
echo "$WINE_SHA256  $TARBALL" | shasum -a 256 -c -

rm -rf "wine-$VERSION" build64
tar -xf "$TARBALL"
for p in "$HERE"/0*.patch; do patch -d "wine-$VERSION" -p1 < "$p"; done

# Medium runs from macOS 27.0; without this the driver asks for the build Mac's version.
export MACOSX_DEPLOYMENT_TARGET=27.0
mkdir build64 && cd build64
export PATH="$BISON:$PATH:$MINGW"
arch -x86_64 /bin/bash "../wine-$VERSION/configure" \
    CC="/usr/bin/clang -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" \
    --enable-win64 --without-x --without-gstreamer --without-sdl --without-cups --without-sane \
    --without-gphoto --without-usb --without-v4l2 --without-pcap --without-krb5 --without-gssapi \
    --without-netapi --without-capi --without-oss --without-freetype --without-gnutls --without-ffmpeg \
    > configure.log
DLL=dlls/wow64cpu/x86_64-windows/wow64cpu.dll
arch -x86_64 make -j"${MEDIUM_JOBS:-$(sysctl -n hw.ncpu)}" dlls/winemac.drv/winemac.so $DLL > make.log
nm -gU dlls/winemac.drv/winemac.so | grep -q " _macdrv_functions$"
cp dlls/winemac.drv/winemac.so "$OUT"
codesign -s - -f "$OUT"
# Without debug symbols: they name this Mac's folders.
"$MINGW/llvm-strip" -o "$(dirname "$OUT")/wow64cpu.dll" $DLL
echo "built $OUT and wow64cpu.dll"
