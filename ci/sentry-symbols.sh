#!/usr/bin/env bash
# Hands Sentry what turns the numbers in a crash report into names and lines. Once per release, after the builds:
#   SENTRY_ORG=<organisation> ci/sentry-symbols.sh
# Needs Sentry's program (https://cli.sentry.dev), signed in; its key never goes into this repository. Not needed to build Medium.
# Windows needs nothing: .NET names its methods itself (without line numbers).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; : "${SENTRY_ORG:?the organisation at Sentry is missing}"
sentry debug-files upload "$SENTRY_ORG/medium-mac" "$ROOT/build/symbols/mac" --no-sources --wait=120
# The same number as in android's Reports.kt, made from the version.
ID="$(python3 -I - "$ROOT/android/app/build.gradle.kts" <<'PY'
import hashlib, re, sys, uuid
version = re.search(r'versionName = "([\d.]+)"', open(sys.argv[1]).read())[1]
print(uuid.UUID(bytes=hashlib.md5(f"medium-android@{version}".encode()).digest(), version=3))
PY
)"
sentry debug-files proguard upload --uuid "$ID" "$SENTRY_ORG/medium-android" "$ROOT/build/symbols/android/mapping.txt"
