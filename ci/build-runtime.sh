#!/usr/bin/env bash
# Builds the Medium runtime (Wine, FEX, DXMT, vkd3d-proton, KosmicKrisp, MoltenVK) from the
# upstream sources pinned in ci/runtime.lock, arm64-only, and packs it as one download:
#
#   build/runtime/Medium-Runtime-<version>.tar.xz
#   build/runtime/manifest.json      (version, size, SHA-256: what the app checks before install)
#
# Usage: ci/build-runtime.sh [--dry-run] [--only wine,fex,...] [--jobs N] [--install]
#   --dry-run   print what would be fetched and built, change nothing
#   --only      build only these components (the others are kept from an earlier stage)
#   --install   also install the package into ~/Library/Application Support/Medium/Runtime
#
# Needs: Xcode command line tools, Homebrew (cmake meson ninja pkg-config glslang bison
# freetype gnutls llvm@15 zstd llvm libclc spirv-llvm-translator spirv-tools), ~25 GB free disk, a few hours on first run. Sources and the toolchain are
# downloaded from the upstream projects only.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/ci/runtime.lock"

WORK="$ROOT/build/runtime"
SRC="$WORK/src"
OBJ="$WORK/obj"
STAGE="$WORK/stage"
TOOLS="$WORK/tools"
ALL="wine fex dxmt vkd3d kosmickrisp moltenvk"
ONLY="$ALL"
JOBS="$(sysctl -n hw.ncpu)"
DRY=0
INSTALL=0

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --only) ONLY="${2//,/ }"; shift ;;
    --jobs) JOBS="$2"; shift ;;
    --install) INSTALL=1 ;;
    -h|--help) sed -n 2,16p "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
run()  { if [ $DRY = 1 ]; then echo "  + $*"; else "$@"; fi; }
want() { case " $ONLY " in *" $1 "*) return 0 ;; esac; return 1; }
die()  { echo "error: $*" >&2; exit 1; }

# ---------------------------------------------------------------- preflight

[ "$(uname -m)" = arm64 ] || die "build on Apple Silicon (arm64)"
[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = 0 ] || die "this shell runs under Rosetta"
BREW="$(brew --prefix 2>/dev/null)" || die "Homebrew is needed for the build tools"
[ "$BREW" = /opt/homebrew ] || die "need the arm64 Homebrew in /opt/homebrew (found $BREW)"

missing=()
for f in cmake meson ninja pkg-config glslang bison freetype gnutls llvm@15 zstd llvm libclc spirv-llvm-translator spirv-tools; do
  brew list --versions "$f" >/dev/null 2>&1 || missing+=("$f")
done
if [ ${#missing[@]} -gt 0 ]; then
  echo "missing Homebrew formulae: ${missing[*]}"
  echo "install them with:  brew install ${missing[*]}"
  [ $DRY = 1 ] || exit 1
fi
# DXMT compiles .metal shaders; Xcode ships that compiler as a separate download.
if ! xcrun -sdk macosx metal --version >/dev/null 2>&1; then
  echo "the Metal toolchain is missing; install it with:  xcodebuild -downloadComponent MetalToolchain"
  [ $DRY = 1 ] || exit 1
fi
export PATH="$BREW/opt/bison/bin:$TOOLS/llvm-mingw/bin:$PATH"

say "Medium runtime $RUNTIME_VERSION: $ONLY"
echo "  wine $WINE_TAG · fex $FEX_TAG · dxmt $DXMT_TAG · vkd3d-proton $VKD3D_TAG"
echo "  mesa $MESA_TAG · moltenvk $MOLTENVK_TAG · llvm-mingw $LLVM_MINGW_TAG · jobs $JOBS"
run mkdir -p "$SRC" "$OBJ" "$STAGE" "$TOOLS"

sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }

# Download once, check the pinned SHA-256 when there is one.
fetch_file() { # url dest [sha256]
  local url="$1" dest="$2" want="${3:-}"
  if [ ! -f "$dest" ]; then run curl -fL --retry 3 -o "$dest.part" "$url" && run mv "$dest.part" "$dest"; fi
  [ $DRY = 1 ] && return 0
  local got; got="$(sha256 "$dest")"
  if [ -n "$want" ] && [ "$got" != "$want" ]; then rm -f "$dest"; die "checksum mismatch for $url"; fi
  [ -n "$want" ] || echo "  note: no pinned SHA-256 for $(basename "$dest"): $got"
}

# Shallow clone of one tag; reuses an existing checkout of the same tag.
fetch_git() { # repo tag dir
  local repo="$1" tag="$2" dir="$SRC/$3"
  if [ -d "$dir/.git" ] && [ "$(git -C "$dir" describe --tags --exact-match 2>/dev/null)" = "$tag" ]; then return 0; fi
  run rm -rf "$dir"
  run git clone --quiet --depth 1 --branch "$tag" --recurse-submodules --shallow-submodules "$repo" "$dir"
}

stamp() { [ $DRY = 1 ] || echo "$2" > "$STAGE/$1/VERSION"; }

# ---------------------------------------------------------------- toolchain

if want wine || want fex || want dxmt || want vkd3d; then
  say "llvm-mingw $LLVM_MINGW_TAG (PE toolchain for ARM64EC, ARM64, i386)"
  if [ ! -x "$TOOLS/llvm-mingw/bin/arm64ec-w64-mingw32-clang" ]; then
    tarball="$TOOLS/$LLVM_MINGW_ASSET"
    fetch_file "https://github.com/mstorsjo/llvm-mingw/releases/download/$LLVM_MINGW_TAG/$LLVM_MINGW_ASSET" "$tarball" "$LLVM_MINGW_SHA256"
    run rm -rf "$TOOLS/llvm-mingw"; run mkdir -p "$TOOLS/llvm-mingw"
    run tar -xf "$tarball" -C "$TOOLS/llvm-mingw" --strip-components 1
  fi
fi

# Meson cross file for one PE target.
cross_file() { # triple cpu_family -> path
  local f="$OBJ/cross-$1.txt"
  [ $DRY = 1 ] && { echo "$f"; return; }
  cat > "$f" <<EOF
[binaries]
c = '$1-clang'
cpp = '$1-clang++'
ar = 'llvm-ar'
strip = 'llvm-strip'
windres = '$1-windres'
widl = '$1-widl'

[host_machine]
system = 'windows'
cpu_family = '$2'
cpu = '$2'
endian = 'little'
EOF
  echo "$f"
}

# ---------------------------------------------------------------- Wine

if want wine; then
  say "Wine $WINE_TAG"
  fetch_git "$WINE_REPO" "$WINE_TAG" wine
  run rm -rf "$OBJ/wine" "$STAGE/wine"; run mkdir -p "$OBJ/wine"
  # arm64 macOS host; PE sides: arm64ec (x64 games via FEX), aarch64, i386 (32-bit via WoW64).
  ( { [ $DRY = 1 ] || cd "$OBJ/wine"; } && run "$SRC/wine/configure" --prefix=/ \
        --enable-archs=arm64ec,aarch64,i386 --disable-tests \
        --without-x --without-oss --without-alsa --without-pulse --without-v4l2 )
  run make -C "$OBJ/wine" -j"$JOBS"
  run make -C "$OBJ/wine" install DESTDIR="$STAGE/wine"
  stamp wine "$WINE_TAG"
fi

# ---------------------------------------------------------------- FEX (ARM64EC + WoW64 DLLs)

if want fex; then
  say "FEX $FEX_TAG"
  fetch_git "$FEX_REPO" "$FEX_TAG" fex
  run rm -rf "$STAGE/fex"; run mkdir -p "$STAGE/fex"
  for triple in arm64ec-w64-mingw32 aarch64-w64-mingw32; do
    b="$OBJ/fex-$triple"; run rm -rf "$b"
    run cmake -S "$SRC/fex" -B "$b" -G Ninja \
        -DCMAKE_TOOLCHAIN_FILE="$SRC/fex/Data/CMake/toolchain_mingw.cmake" \
        -DMINGW_TRIPLE="$triple" -DCMAKE_BUILD_TYPE=Release \
        -DENABLE_LTO=False -DBUILD_TESTING=False -DTUNE_CPU=apple-m1 -DCMAKE_INSTALL_PREFIX="$b/install"
    run ninja -C "$b" -j"$JOBS" install
  done
  run cp "$OBJ/fex-arm64ec-w64-mingw32/install/lib/libarm64ecfex.dll" "$STAGE/fex/"
  run cp "$OBJ/fex-aarch64-w64-mingw32/install/lib/libwow64fex.dll" "$STAGE/fex/"
  stamp fex "$FEX_TAG"
fi

# ---------------------------------------------------------------- DXMT (D3D9-11 -> Metal)

if want dxmt; then
  say "DXMT $DXMT_TAG"
  fetch_git "$DXMT_REPO" "$DXMT_TAG" dxmt
  [ $DRY = 1 ] || [ -d "$STAGE/wine/lib/wine" ] || die "DXMT needs the Wine stage (build wine first)"
  run rm -rf "$STAGE/dxmt" "$OBJ/dxmt"; run mkdir -p "$STAGE/dxmt/arm64ec"
  # ARM64EC PE side plus the arm64 unix side (winemetal.so), built against our Wine.
  # DXMT's own cross file builds ARM64X DLLs; its DXBC->AIR converter links LLVM 15.
  run meson setup "$OBJ/dxmt" "$SRC/dxmt" --cross-file "$SRC/dxmt/build-arm64ec.txt" \
      --buildtype release -Dnative_llvm_path="$BREW/opt/llvm@15" \
      -Dwine_install_path="$STAGE/wine" --prefix "$OBJ/dxmt/install"
  run ninja -C "$OBJ/dxmt" -j"$JOBS" install
  [ $DRY = 1 ] || {
    find "$OBJ/dxmt/install" -name '*.dll' -exec cp {} "$STAGE/dxmt/arm64ec/" \;
    so="$(find "$OBJ/dxmt" -name 'winemetal.so' | head -1)"
    [ -n "$so" ] || die "DXMT built no winemetal.so (unix side)"
    cp "$so" "$STAGE/wine/lib/wine/aarch64-unix/"
  }
  stamp dxmt "$DXMT_TAG"
fi

# ---------------------------------------------------------------- vkd3d-proton (D3D12 -> Vulkan)

if want vkd3d; then
  say "vkd3d-proton $VKD3D_TAG"
  fetch_git "$VKD3D_REPO" "$VKD3D_TAG" vkd3d-proton
  run rm -rf "$STAGE/vkd3d-proton" "$OBJ/vkd3d"; run mkdir -p "$STAGE/vkd3d-proton/arm64ec"
  run meson setup "$OBJ/vkd3d" "$SRC/vkd3d-proton" --cross-file "$(cross_file arm64ec-w64-mingw32 aarch64)" \
      --buildtype release -Denable_tests=false --prefix "$OBJ/vkd3d/install"
  run ninja -C "$OBJ/vkd3d" -j"$JOBS" install
  [ $DRY = 1 ] || find "$OBJ/vkd3d/install" -name 'd3d12*.dll' -exec cp {} "$STAGE/vkd3d-proton/arm64ec/" \;
  stamp vkd3d-proton "$VKD3D_TAG"
fi

# ---------------------------------------------------------------- KosmicKrisp (Mesa)

if want kosmickrisp; then
  say "KosmicKrisp ($MESA_TAG)"
  fetch_git "$MESA_REPO" "$MESA_TAG" mesa
  run python3 -m venv "$TOOLS/py"
  run "$TOOLS/py/bin/pip" install --quiet mako pyyaml packaging
  run rm -rf "$OBJ/mesa" "$STAGE/kosmickrisp"; run mkdir -p "$STAGE/kosmickrisp"
  # Apple's compilers: llvm-mingw's clang is earlier in PATH and can't link Mach-O.
  CC=/usr/bin/clang CXX=/usr/bin/clang++ OBJC=/usr/bin/clang \
  # Flags from Mesa's docs/drivers/kosmickrisp.rst; LLVM is needed for its CLC shader compiler.
  PATH="$TOOLS/py/bin:$BREW/opt/llvm/bin:$PATH" run meson setup "$OBJ/mesa" "$SRC/mesa" --buildtype release \
      -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= -Dopengl=false \
      -Dzstd=disabled --prefer-static --prefix "$OBJ/mesa/install"
  PATH="$TOOLS/py/bin:$BREW/opt/llvm/bin:$PATH" run ninja -C "$OBJ/mesa" -j"$JOBS" install
  [ $DRY = 1 ] || {
    lib="$(find "$OBJ/mesa/install" -name 'libvulkan_kosmickrisp*.dylib' | head -1)"
    [ -n "$lib" ] || die "Mesa built no KosmicKrisp driver"
    cp "$lib" "$STAGE/kosmickrisp/"
    cat > "$STAGE/kosmickrisp/kosmickrisp_icd.json" <<EOF
{ "file_format_version": "1.0.1",
  "ICD": { "library_path": "./$(basename "$lib")", "api_version": "1.4.0", "is_portability_driver": false } }
EOF
  }
  stamp kosmickrisp "$MESA_TAG"
fi

# ---------------------------------------------------------------- MoltenVK (official build, arm64 slice)

if want moltenvk; then
  say "MoltenVK $MOLTENVK_TAG"
  tarball="$TOOLS/MoltenVK-$MOLTENVK_TAG-macos.tar"
  fetch_file "$MOLTENVK_URL" "$tarball" "$MOLTENVK_SHA256"
  run rm -rf "$OBJ/moltenvk" "$STAGE/moltenvk"; run mkdir -p "$OBJ/moltenvk" "$STAGE/moltenvk"
  run tar -xf "$tarball" -C "$OBJ/moltenvk"
  [ $DRY = 1 ] || {
    lib="$(find "$OBJ/moltenvk" -path '*dylib/macOS/libMoltenVK.dylib' | head -1)"
    [ -n "$lib" ] || die "libMoltenVK.dylib not found in the release"
    lipo "$lib" -thin arm64 -output "$STAGE/moltenvk/libMoltenVK.dylib" 2>/dev/null || cp "$lib" "$STAGE/moltenvk/"
    cat > "$STAGE/moltenvk/MoltenVK_icd.json" <<EOF
{ "file_format_version": "1.0.0",
  "ICD": { "library_path": "./libMoltenVK.dylib", "api_version": "1.4.0", "is_portability_driver": true } }
EOF
  }
  stamp moltenvk "$MOLTENVK_TAG"
fi

# ---------------------------------------------------------------- Homebrew libraries Wine loads

# Wine dlopens FreeType and GnuTLS by name. Copy them and their Homebrew dependencies into
# wine/lib and point their install names there, so the package needs nothing from Homebrew.
bundle_dylibs() {
  local dest="$STAGE/wine/lib" queue=() seen=" "
  for f in freetype gnutls; do queue+=("$(ls "$BREW/opt/$f/lib/"lib*.dylib | head -1)"); done
  while [ ${#queue[@]} -gt 0 ]; do
    local lib="${queue[0]}"; queue=("${queue[@]:1}")
    local name; name="$(basename "$lib")"
    case "$seen" in *" $name "*) continue ;; esac
    seen="$seen$name "
    cp -L "$lib" "$dest/$name"; chmod u+w "$dest/$name"
    install_name_tool -id "@loader_path/$name" "$dest/$name" 2>/dev/null
    while read -r dep; do
      case "$dep" in "$BREW"/*)
        install_name_tool -change "$dep" "@loader_path/$(basename "$dep")" "$dest/$name" 2>/dev/null
        queue+=("$dep") ;;
      esac
    done < <(otool -L "$lib" | tail -n +2 | awk '{print $1}')
  done
}

if [ $DRY = 0 ] && [ -d "$STAGE/wine/lib" ]; then
  say "Bundling FreeType and GnuTLS"
  bundle_dylibs
fi

# ---------------------------------------------------------------- check, sign, pack

# Native arm64 Wine only starts when its loader (wine.app) carries Apple's restricted
# cross-architecture-support entitlement, granted by a provisioning profile (see Wine's configure).
# Set both variables to sign it; without them the loader stays ad-hoc and is killed at launch.
#   MEDIUM_CODESIGN_IDENTITY     "Apple Development: ..." (free account: this Mac only, 7 days)
#                                or "Developer ID Application: ..." (paid: needed to publish)
#   MEDIUM_PROVISIONING_PROFILE  path to the .provisionprofile for the loader's App ID
sign_wine_loader() {
  local app="$STAGE/wine/lib/wine/aarch64-unix/wine.app"
  [ -d "$app" ] || return 0
  if [ -z "${MEDIUM_CODESIGN_IDENTITY:-}" ] || [ -z "${MEDIUM_PROVISIONING_PROFILE:-}" ]; then
    echo "wine.app stays ad-hoc: set MEDIUM_CODESIGN_IDENTITY and MEDIUM_PROVISIONING_PROFILE to sign it"
    return 0
  fi
  [ -f "$MEDIUM_PROVISIONING_PROFILE" ] || die "no profile at $MEDIUM_PROVISIONING_PROFILE"
  local tmp; tmp="$(mktemp -d)"
  security cms -D -i "$MEDIUM_PROVISIONING_PROFILE" > "$tmp/profile.plist"
  # Entitlements: the profile's identifiers plus whichever cross-architecture key it grants.
  python3 -I - "$tmp/profile.plist" "$tmp/ent.plist" "$tmp/bundle-id" <<'PY'
import plistlib, sys
prof = plistlib.load(open(sys.argv[1], "rb"))
ent = prof["Entitlements"]
keys = ("com.apple.developer.cross-architecture-support",
        "com.apple.developer.cross-architecture-support-unmanaged")
granted = [k for k in keys if ent.get(k)]
if not granted:
    sys.exit("the profile grants no cross-architecture-support entitlement")
out = {k: True for k in granted}
for k in ("com.apple.application-identifier", "com.apple.developer.team-identifier"):
    if k in ent: out[k] = ent[k]
plistlib.dump(out, open(sys.argv[2], "wb"))
app_id = ent["com.apple.application-identifier"]
open(sys.argv[3], "w").write(app_id.split(".", 1)[1])
PY
  [ -s "$tmp/bundle-id" ] || die "could not read the profile"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $(cat "$tmp/bundle-id")" "$app/Contents/Info.plist"
  cp "$MEDIUM_PROVISIONING_PROFILE" "$app/Contents/embedded.provisionprofile"
  codesign --force --sign "$MEDIUM_CODESIGN_IDENTITY" --entitlements "$tmp/ent.plist" \
    --options runtime --timestamp=none "$app"
  codesign --verify --strict "$app"
  echo "signed wine.app as $(cat "$tmp/bundle-id")"
  rm -rf "$tmp"
}

say "Hard rule 1: arm64-only"
if [ $DRY = 0 ]; then
  for c in wine fex dxmt vkd3d-proton kosmickrisp moltenvk; do
    [ -f "$STAGE/$c/VERSION" ] || die "component missing from the stage: $c (run with --only $c)"
  done
  find "$STAGE" -type f -print0 | while IFS= read -r -d '' f; do
    file -b "$f" | grep -q Mach-O && codesign --force --sign - "$f" 2>/dev/null || true
  done
  sign_wine_loader
  "$ROOT/ci/check-arm64.sh" "$STAGE"
fi

say "Packing"
PKG="Medium-Runtime-$RUNTIME_VERSION.tar.xz"
if [ $DRY = 0 ]; then
  python3 -I - "$STAGE" "$RUNTIME_VERSION" > "$STAGE/MANIFEST.json" <<'EOF'
import json, sys, pathlib
stage, version = pathlib.Path(sys.argv[1]), sys.argv[2]
comps = {d.name: (d / "VERSION").read_text().strip() for d in sorted(stage.iterdir()) if (d / "VERSION").exists()}
print(json.dumps({"version": version, "components": comps}, indent=2))
EOF
  tar -C "$STAGE" -cJf "$WORK/$PKG" .
  python3 -I - "$WORK/$PKG" "$RUNTIME_VERSION" "$RUNTIME_MIN_MACOS" > "$WORK/manifest.json" <<'EOF'
import hashlib, json, os, sys, datetime
path, version, min_os = sys.argv[1:4]
h = hashlib.sha256()
with open(path, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""): h.update(chunk)
print(json.dumps({"version": version, "file": os.path.basename(path), "size": os.path.getsize(path),
                  "sha256": h.hexdigest(), "minimumSystemVersion": min_os,
                  "built": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")}, indent=2))
EOF
  echo "  $WORK/$PKG ($(du -h "$WORK/$PKG" | cut -f1))"
  echo "  $WORK/manifest.json"
  echo "Upload both files next to each other; the app reads manifest.json first."
fi

if [ $INSTALL = 1 ] && [ $DRY = 0 ]; then
  say "Installing into Application Support"
  dest="$HOME/Library/Application Support/Medium/Runtime"
  rm -rf "$dest.new"; mkdir -p "$dest.new"
  tar -xJf "$WORK/$PKG" -C "$dest.new"
  rm -rf "$dest.old"; [ -d "$dest" ] && mv "$dest" "$dest.old"
  mv "$dest.new" "$dest"; rm -rf "$dest.old"
  echo "  $dest"
fi
