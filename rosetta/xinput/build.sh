#!/bin/bash
# Builds Medium's XInput layer (xinput.c) for 64- and 32-bit games into build/rosetta/xinput/<arch>-windows.
# The DOS stub carries Wine's "Wine builtin DLL" mark, so Wine loads the files from its own library
# folder and leaves the bottles alone. Needs llvm-mingw (from ci/build-runtime.sh). Takes seconds.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MINGW="${MEDIUM_MINGW_BIN:-$ROOT/build/runtime/tools/llvm-mingw/bin}"
# For the phone: every name games ask for, x64 and x86, without a mark (they lie in front of Wine's own).
if [ "${1:-}" = --phone ]; then
  for arch in x86_64:x64 i686:x86; do
    mkdir -p "$2/${arch#*:}"
    for v in xinput1_1 xinput1_2 xinput1_3 xinput1_4 xinput9_1_0; do
      from=xinput1_3; [ $v != xinput1_4 ] || from=xinput1_4
      def="$(mktemp)"; sed "s/^LIBRARY .*/LIBRARY $v.dll/" "$ROOT/rosetta/xinput/$from.def" > "$def"; mv "$def" "$def.def"
      "$MINGW/${arch%:*}-w64-mingw32-clang" -O2 -s -shared -Wall -Wno-cast-function-type -Wno-unused-variable -DMEDIUM_PHONE -o "$2/${arch#*:}/$v.dll" "$ROOT/rosetta/xinput/xinput.c" "$def.def"
      rm -f "$def.def"
    done
  done
  echo "built $2"; exit
fi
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
