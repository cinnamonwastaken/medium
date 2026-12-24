#!/bin/bash
# Builds Medium's XInput layer (xinput.c) for 64- and 32-bit games into build/rosetta/xinput/<arch>-windows.
# The DOS stub carries Wine's "Wine builtin DLL" mark, so Wine loads the files from its own library
# folder and leaves the bottles alone. Needs llvm-mingw (from ci/build-runtime.sh). Takes seconds.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MINGW="${MEDIUM_MINGW_BIN:-$ROOT/build/runtime/tools/llvm-mingw/bin}"
OUT="${1:-$ROOT/build/rosetta/xinput}"
for arch in x86_64:x86_64 i686:i386; do
  dir="$OUT/${arch#*:}-windows"; mkdir -p "$dir"
  for v in xinput1_3 xinput1_4; do
    "$MINGW/${arch%:*}-w64-mingw32-clang" -O2 -s -shared -Wall -Wno-cast-function-type \
      -o "$dir/$v.dll" "$ROOT/rosetta/xinput/xinput.c" "$ROOT/rosetta/xinput/$v.def"
    printf 'Wine builtin DLL\0' | dd of="$dir/$v.dll" bs=1 seek=64 conv=notrunc 2>/dev/null
  done
done
echo "built $OUT"
