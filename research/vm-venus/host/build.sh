#!/bin/bash
# Builds the Path B host side used by `HOST_KRUN=new run.sh start`: current virglrenderer (Venus with
# maintenance5/6, Vulkan 1.4), libkrun 1.19.8 and krunkit 1.3.2 linked against it. Output in
# build/vm-host/ (lib/libkrun.1.dylib, krunkit/target/release/krunkit). Needs Homebrew meson, ninja,
# rust, zig, libepoxy, vulkan-headers, vulkan-loader; python mako (build/runtime/tools/py).
# Spike only: the patches and the shim are ours, nothing here is upstreamed or shipped.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
HERE="$ROOT/research/vm-venus/host"
OUT="$ROOT/build/vm-host"; P="$OUT/prefix"
mkdir -p "$OUT/lib"; cd "$OUT"
export PATH="$ROOT/build/runtime/tools/py/bin:$PATH"

# 1. virglrenderer: upstream main + slp's macOS eventfd emulation (gitlab.freedesktop.org/slp/virglrenderer)
[ -d virglrenderer ] || git clone -b macos-eventfd-emu https://gitlab.freedesktop.org/slp/virglrenderer.git
git -C virglrenderer checkout -q 8f6c5ee
(cd virglrenderer && meson setup build -Dvenus=true -Drender-server-mode=thread -Drender-server-worker=thread \
   -Ddefault_library=static -Dbuildtype=release --prefix "$P" --reconfigure >/dev/null && ninja -C build install >/dev/null)

# 2. adapter: libkrun 1.19.8 calls virgl_renderer_resource_get_map_ptr(), which only slp's old fork had
cc -O2 -c "$HERE/map_ptr_shim.c" -o shim.o && ar rcs "$P/lib/libkrunmapshim.a" shim.o
grep -q lkrunmapshim "$P/lib/pkgconfig/virglrenderer.pc" ||
  sed -i '' 's|^Libs: -L${libdir} -lvirglrenderer|Libs: -L${libdir} -lvirglrenderer -lkrunmapshim|' "$P/lib/pkgconfig/virglrenderer.pc"

# 3. libkrun 1.19.8 (+ accept SHM blobs on macOS; + Venus-only 2D scanouts: signal context-0 fences and
#    read dumb buffers from guest memory, so a guest compositor reaches medium-vm's window). INPUT=1 adds
#    the virtio-input devices medium-vm feeds with the Mac's keyboard and pointer.
if [ ! -d libkrun ]; then
  curl -sfL -o libkrun.tar.gz https://github.com/containers/libkrun/archive/refs/tags/v1.19.8.tar.gz
  echo "8896c71117462f868f41d26efd157c3270091814eaab3af27ca70c6857a85eb2  libkrun.tar.gz" | shasum -a 256 -c
  mkdir libkrun && tar -xzf libkrun.tar.gz -C libkrun --strip-components 1
  patch -d libkrun -p1 < "$HERE/libkrun-1.19.8-shm-blob.patch"
  patch -d libkrun -p1 < "$HERE/libkrun-1.19.8-venus-only-2d.patch"
fi
(cd libkrun && mkdir -p .empty && PKG_CONFIG_PATH="$P/lib/pkgconfig:$(brew --prefix libepoxy)/lib/pkgconfig" \
   MACOSX_DEPLOYMENT_TARGET=27.0 make BLK=1 NET=1 GPU=1 INPUT=1 TIMESYNC=1 \
   "CC_LINUX=$(command -v zig) cc -target aarch64-linux-musl" SYSROOT_LINUX="$PWD/.empty" >/dev/null)
# New file, not an overwrite: macOS kills processes whose already-mapped dylib changed in place.
cp libkrun/target/release/libkrun.1.19.8.dylib lib/libkrun.new.dylib && mv -f lib/libkrun.new.dylib lib/libkrun.1.19.8.dylib
ln -sf libkrun.1.19.8.dylib lib/libkrun.1.dylib; ln -sf libkrun.1.19.8.dylib lib/libkrun.dylib

# 4. krunkit 1.3.2 (+ THREAD_SYNC | ASYNC_FENCE_CB | RENDER_SERVER, which current virglrenderer needs)
if [ ! -d krunkit ]; then
  git clone -q --depth 1 -b v1.3.2 https://github.com/libkrun/krunkit.git
  git -C krunkit apply "$HERE/krunkit-1.3.2-virgl-flags.patch"
fi
(cd krunkit && LIBRARY_PATH="$OUT/lib" cargo build -q --release)
install_name_tool -change libkrun.1.dylib "$OUT/lib/libkrun.1.dylib" krunkit/target/release/krunkit
codesign --force --sign - --entitlements krunkit/krunkit.entitlements krunkit/target/release/krunkit
for f in krunkit/target/release/krunkit lib/libkrun.1.19.8.dylib; do lipo -archs "$f"; done
echo "done: HOST_KRUN=new HOST_VULKAN=kosmickrisp research/vm-venus/run.sh start"
