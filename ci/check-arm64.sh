#!/usr/bin/env bash
# Hard rule 1: every Mach-O we ship is arm64-only.
# Usage: ci/check-arm64.sh <dir-or-file>...   (exits 1 on any x86_64 slice)
set -euo pipefail
[ $# -ge 1 ] || { echo "usage: $0 <path>..." >&2; exit 2; }
fail=0; checked=0
while IFS= read -r -d '' f; do
  if file -b "$f" | grep -q 'Mach-O'; then
    checked=$((checked+1))
    archs=$(lipo -archs "$f" 2>/dev/null || echo "?")
    case " $archs " in
      *x86_64*|*i386*) echo "FAIL  $f  ($archs)"; fail=1 ;;
      *arm64*)         : ;;
      *)               echo "FAIL  $f  (unknown archs: $archs)"; fail=1 ;;
    esac
  fi
done < <(find "$@" -type f -print0)
echo "checked $checked Mach-O file(s)"
exit $fail
