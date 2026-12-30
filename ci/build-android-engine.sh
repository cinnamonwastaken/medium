#!/usr/bin/env bash
# Windows for the phone: Wine for Android with FEX, DXVK, vkd3d-proton and Mesa's Zink, packed for Medium's Android app.   ci/build-android-engine.sh [--only pack | --only graphics]
# --only graphics: the second DXVK and the question to the graphics driver (android/gpu), then packs. For an engine built before they existed.
# → build/android-engine/{engine.pack,engine.version,Licenses-engine.txt} and Wine's two programs in android/app/src/main/jniLibs.
# Needs ci/build-runtime.sh's output (llvm-mingw, Wine's own tools, FEX' DLLs), the NDK in build/android-runtime/ndk and the FreeType source in
# build/android-runtime/src/freetype-2.14.1. Nothing is downloaded except the five git checkouts.
# The parts were built one by one with these settings; the whole script has only been run with --only pack so far.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; . "$ROOT/ci/runtime.lock"
R="$ROOT/build/android-runtime"; RT="$ROOT/build/runtime"; E="$R/engine"; L="$E/arm64-v8a/lib"; OUT="$ROOT/build/android-engine"; API=31; DXVK_OLD=2.6.2
NB="$R/ndk/toolchains/llvm/prebuilt/darwin-x86_64/bin"; MW="$RT/tools/llvm-mingw/bin"
case "${1:-} ${2:-}" in " " | "--only pack" | "--only graphics") ;; *) echo "unknown: $*" >&2; exit 1;; esac
# The second DXVK: 3.x and 2.7 insist on maintenance5 (3.x on maintenance6 too), which Qualcomm's driver for the Adreno 810 lacks. 2.6.2 is the last one without that.
# Graphics.kt chooses on the phone; only the five files of Direct3D lie here, everything else stays in dxvk/.
graphics() {
  local a p
  if [ ! -d "$R/src/dxvk-$DXVK_OLD" ]; then
    git clone -q --depth 1 --recurse-submodules --shallow-submodules -b "v$DXVK_OLD" https://github.com/doitsujin/dxvk.git "$R/src/dxvk-$DXVK_OLD"
    for p in "$ROOT/patches/dxvk-$DXVK_OLD"/*.patch; do git -C "$R/src/dxvk-$DXVK_OLD" apply "$p"; done
  fi
  for a in "arm64ec dxvkoldarm x64" "i686 dxvkold32 x86"; do set -- $a
    [ -d "$R/obj/$2" ] || PATH="$MW:$PATH" meson setup "$R/obj/$2" "$R/src/dxvk-$DXVK_OLD" --cross-file "$ROOT/patches/dxvk/build-$1.txt" --buildtype release --strip --prefix "$R/obj/$2/install"
    PATH="$MW:$PATH" ninja -C "$R/obj/$2" install; mkdir -p "$L/wine/dxvk-$DXVK_OLD/$3"; cp "$R/obj/$2"/install/bin/*.dll "$L/wine/dxvk-$DXVK_OLD/$3/"
  done
  mkdir -p "$ROOT/android/app/src/main/jniLibs/arm64-v8a"
  "$NB/aarch64-linux-android$API-clang" -O2 -Wall -Werror -shared -fPIC -fvisibility=hidden -s -Wl,-z,max-page-size=16384 "$ROOT/android/gpu/gpu.c" -lvulkan -o "$ROOT/android/app/src/main/jniLibs/arm64-v8a/libmediumgpu.so"
}
if [ "${1:-}" != "--only" ]; then
  export PATH="/opt/homebrew/opt/bison/bin:$MW:$PATH"
  mkdir -p "$R/src" "$R/obj" "$R/deps"
  J="$(sysctl -n hw.ncpu)"
  # FreeType, for Wine's fonts.
  cmake -S "$R/src/freetype-2.14.1" -B "$R/obj/freetype" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$R/ndk/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-$API \
    -DBUILD_SHARED_LIBS=ON -DCMAKE_BUILD_TYPE=Release -DFT_DISABLE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON -DCMAKE_INSTALL_PREFIX="$R/deps"
  ninja -C "$R/obj/freetype" install
  # Wine with Medium's changes for Android.
  if [ ! -d "$R/src/wine" ]; then git clone -q --depth 1 -b "$WINE_TAG" "$WINE_REPO" "$R/src/wine"; for p in "$ROOT"/patches/wine/000[2345678]-android-*.patch; do git -C "$R/src/wine" apply "$p"; done; fi
  mkdir -p "$R/obj/wine"
  ( cd "$R/obj/wine"
    export CC="$NB/aarch64-linux-android$API-clang" CXX="$NB/aarch64-linux-android$API-clang++" AR="$NB/llvm-ar" RANLIB="$NB/llvm-ranlib" STRIP="$NB/llvm-strip" READELF="$NB/llvm-readelf" OBJDUMP="$NB/llvm-objdump"
    export FREETYPE_CFLAGS="-I$R/deps/include/freetype2" FREETYPE_LIBS="-L$R/deps/lib -lfreetype" GRADLE=/usr/bin/true
    ../../src/wine/configure -C --host=aarch64-linux-android --prefix=/ --with-wine-tools="$RT/obj/wine" --enable-archs=arm64ec,aarch64,i386 --disable-tests --without-x --without-alsa --without-pulse \
      --without-oss --without-gnutls --without-gstreamer --enable-winegstreamer --without-sdl --without-cups --without-dbus --without-usb --without-ffmpeg
    make -j"$J"; make install-lib DESTDIR="$R/obj/wine-out" )
  # DXVK: ARM64EC for 64-bit games, i686 for 32-bit ones.
  if [ ! -d "$R/src/dxvk" ]; then
    git clone -q --depth 1 --recurse-submodules -b v3.2.1 https://github.com/doitsujin/dxvk.git "$R/src/dxvk"
    for p in "$ROOT"/patches/dxvk/*.patch; do git -C "$R/src/dxvk" apply "$p"; done
  fi
  for a in "arm64ec dxvkarm x64" "i686 dxvk32 x86"; do set -- $a
    [ -d "$R/obj/$2" ] || meson setup "$R/obj/$2" "$R/src/dxvk" --cross-file "$ROOT/patches/dxvk/build-$1.txt" --buildtype release --strip --prefix "$R/obj/$2/install"
    ninja -C "$R/obj/$2" install; mkdir -p "$L/wine/dxvk/$3"; cp "$R/obj/$2"/install/bin/*.dll "$L/wine/dxvk/$3/"
  done
  # DirectX 12: vkd3d-proton with Medium's change, next to DXVK, whose dxgi it uses.
  if [ ! -d "$R/src/vkd3d-proton" ]; then git clone -q --depth 1 --recurse-submodules --shallow-submodules -b "$VKD3D_TAG" "$VKD3D_REPO" "$R/src/vkd3d-proton"; for p in "$ROOT"/patches/vkd3d-proton/*.patch; do git -C "$R/src/vkd3d-proton" apply "$p"; done; fi
  for a in "arm64ec d3d12arm x64" "i686 d3d12x86 x86"; do set -- $a
    [ -d "$R/obj/$2" ] || meson setup "$R/obj/$2" "$R/src/vkd3d-proton" --cross-file "$ROOT/patches/vkd3d-proton/build-$1.txt" --buildtype release --strip -Denable_tests=false --prefix "$R/obj/$2/install"
    ninja -C "$R/obj/$2" install; cp "$R/obj/$2"/install/bin/*.dll "$L/wine/dxvk/$3/"
  done
  # OpenGL: Mesa's Zink (OpenGL on Vulkan) with Medium's changes. Only 64-bit: in 32-bit programs phones' drivers cannot place graphics memory low enough.
  # x86-64 and not ARM64EC: Mesa takes ARM64EC for a PC there and uses instructions it does not have.
  if [ ! -d "$R/src/mesa" ]; then git clone -q --depth 1 -b "$MESA_TAG" "$MESA_REPO" "$R/src/mesa"; for p in "$ROOT"/patches/mesa/*.patch; do git -C "$R/src/mesa" apply "$p"; done; fi
  export PATH="$RT/tools/py/bin:$PATH"
  [ -d "$R/obj/zink" ] || meson setup "$R/obj/zink" "$R/src/mesa" --cross-file "$ROOT/patches/mesa/build-x86_64.txt" --buildtype release --strip --prefer-static --prefix "$R/obj/zink/install" \
    -Dplatforms=windows -Dgallium-drivers=zink -Dvulkan-drivers= -Dllvm=disabled -Dopengl=true -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dglx=disabled -Dgbm=disabled -Dzlib=disabled -Dzstd=disabled -Dvideo-codecs= -Dbuild-tests=false
  ninja -C "$R/obj/zink" install; cp "$R/obj/zink/install/bin/"{opengl32,libgallium_wgl}.dll "$L/wine/dxvk/x64/"; "$MW/llvm-strip" "$L/wine/dxvk/x64/"{opengl32,libgallium_wgl}.dll
  # Controllers: Medium's own XInput, fed by the touch controls or a real controller.
  MEDIUM_MINGW_BIN="$MW" "$ROOT/rosetta/xinput/build.sh" --phone "$L/wine/dxvk"
  W="$R/obj/wine-out"
  mkdir -p "$L/wine" "$E/share/wine"; cp -R "$W/lib/wine/"{aarch64-unix,aarch64-windows,i386-windows} "$L/wine/"; cp -R "$W/share/wine/"{nls,fonts,winmd,wine.inf} "$E/share/wine/"
  cp "$R/deps/lib/libfreetype.so" "$L/"; find "$L" -name '*.a' -delete
  # FEX under the names Windows on ARM uses for its x86 emulators.
  cp "$(find "$RT" -name libarm64ecfex.dll | head -1)" "$L/wine/aarch64-windows/xtajit64.dll"; cp "$(find "$RT" -name libwow64fex.dll | head -1)" "$L/wine/aarch64-windows/xtajit.dll"
  for f in "$L"/wine/aarch64-unix/*.so "$L/libfreetype.so"; do "$NB/llvm-strip" "$f"; done
  for f in "$L"/wine/{aarch64,i386}-windows/*; do "$MW/llvm-strip" "$f" 2>/dev/null || true; done
  J="$ROOT/android/app/src/main/jniLibs/arm64-v8a"; mkdir -p "$J"
  "$NB/llvm-strip" -o "$J/libwine.so" "$R/obj/wine/loader/wine"; "$NB/llvm-strip" -o "$J/libwineserver.so" "$R/obj/wine/server/wineserver"
  graphics
elif [ "$2" = graphics ]; then graphics
fi

[ -s "$L/wine/aarch64-windows/xtajit64.dll" ] || { echo "no engine in $E: run without --only pack first" >&2; exit 1; }
# Without these the app works, but phones like those with an Adreno 810 start no DirectX game: a release must not lack them by accident.
for f in "$L/wine/dxvk-$DXVK_OLD/"{x64,x86}/{d3d8,d3d9,d3d10core,d3d11,dxgi}.dll "$ROOT/android/app/src/main/jniLibs/arm64-v8a/libmediumgpu.so"; do
  [ -s "$f" ] || { echo "missing: $f. Run ci/build-android-engine.sh --only graphics once" >&2; exit 1; }
done
mkdir -p "$OUT"
{
  for p in "Wine (LGPL-2.1-or-later; source: $WINE_TAG with patches/wine/0002 to 0008 from Medium's repository)|$R/src/wine/LICENSE" "GNU Lesser General Public License 2.1|$R/src/wine/COPYING.LIB" \
           "DXVK 3.2.1 and $DXVK_OLD (with patches/dxvk and patches/dxvk-$DXVK_OLD from Medium's repository; the decoder for BC6H and BC7 is Mesa's)|$R/src/dxvk/LICENSE" "vkd3d-proton (LGPL-2.1-or-later; source: $VKD3D_TAG with patches/vkd3d-proton from Medium's repository)|$R/src/vkd3d-proton/LICENSE" "Mesa, for OpenGL ($MESA_TAG, MIT and other free licences)|$R/src/mesa/docs/license.rst" "Mesa: MIT|$R/src/mesa/licenses/MIT" "Mesa: SGI-B-2.0|$R/src/mesa/licenses/SGI-B-2.0" \
           "FreeType 2.14.1|$R/src/freetype-2.14.1/docs/FTL.TXT" "FEX ($FEX_TAG)|$RT/src/fex/LICENSE"; do
    [ -s "${p#*|}" ] || { echo "licence missing: ${p#*|}" >&2; exit 1; }; printf '%s\n\n' "${p%%|*}"; cat "${p#*|}"; printf '\n\n\n'
  done
  find "$RT/src/fex/External" -maxdepth 3 -type f \( -iname 'LICENSE*' -o -iname 'COPYING*' \) | sort | while read -r f; do printf 'Used in FEX: %s\n\n' "$(basename "$(dirname "$f")")"; cat "$f"; printf '\n\n\n'; done
} > "$R/Licenses-engine.txt"
python3 -I - "$E" "$OUT" "$HOME" <<'PY'
import gzip, hashlib, io, os, sys, tarfile
root, out, home = sys.argv[1:]
# Compilers write the path of the sources into programs. Nothing about this computer goes along: a neutral path of the same length takes its place.
neutral = ("/build/" + "x" * len(home))[:len(home)]
swaps = [(home.encode(c), neutral.encode(c)) for c in ("utf-8", "utf-16-le")] + [(home.replace("/", "\\").encode(c), neutral.replace("/", "\\").encode(c)) for c in ("utf-8", "utf-16-le")]
name_ = os.path.basename(home).encode()
def content(f):
    d = open(os.path.join(root, f), "rb").read()
    for a, b in swaps: d = d.replace(a, b)
    assert b"Users/" + name_ not in d and b"Users\\" + name_ not in d, f"{f} still names this computer's user"
    return d
files = sorted(os.path.relpath(os.path.join(d, f), root) for d, _, fs in os.walk(root) for f in fs if f != ".DS_Store")
h = hashlib.sha256()
for f in files:
    h.update(f.encode() + b"\0"); h.update(content(f))
name = h.hexdigest()[:16] + "\n"; version = os.path.join(out, "engine.version"); pack = os.path.join(out, "engine.pack")
if os.path.exists(pack) and os.path.exists(version) and open(version).read() == name: print("engine unchanged"); sys.exit()
with open(pack + ".new", "wb") as raw, gzip.GzipFile("", "wb", 9, raw, 0) as z, tarfile.open(fileobj=z, mode="w|", format=tarfile.USTAR_FORMAT) as t:
    for f in files:
        d = content(f); i = tarfile.TarInfo(f); i.size = len(d); t.addfile(i, io.BytesIO(d))
os.replace(pack + ".new", pack); open(version, "w").write(name)
print(f"packed {len(files)} files, {os.path.getsize(pack) >> 20} MB")
PY
