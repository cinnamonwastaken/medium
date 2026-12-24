#!/usr/bin/env bash
# Builds medium-vm (arm64 only) against our libkrun from research/vm-venus/host/build.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
HOST="$ROOT/build/vm-host"
OUT="${OUT:-$ROOT/build/medium-vm}"
mkdir -p "$OUT"
clang -arch arm64 -mmacosx-version-min=27.0 -O2 -fobjc-arc -Wall -Wno-unused-parameter \
  -I"$HOST/libkrun/include" "$HERE/main.m" \
  "$HOST/lib/libkrun.1.19.8.dylib" -framework AppKit -framework QuartzCore \
  -o "$OUT/medium-vm"
# libkrun's install name is relative (libkrun.1.dylib); point at the copy next to us or the build tree.
install_name_tool -change libkrun.1.dylib "${LIBKRUN_PATH:-$HOST/lib/libkrun.1.19.8.dylib}" "$OUT/medium-vm"
codesign -f -s - --entitlements "$HERE/entitlements.plist" "$OUT/medium-vm"
lipo -archs "$OUT/medium-vm"
