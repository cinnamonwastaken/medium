#!/bin/bash
# Gradle from its own download cache; the project keeps no copy of it. MEDIUM_OFFLINE=1 never asks the network.
set -euo pipefail
cd "$(dirname "$0")"
G="${GRADLE:-$(command -v gradle || ls -d "$HOME"/.gradle/wrapper/dists/gradle-9*/*/gradle-*/bin/gradle 2>/dev/null | tail -1)}"
[ -n "$G" ] || { echo "Gradle 9 is missing: https://gradle.org/install" >&2; exit 1; }
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
exec "$G" --console=plain --no-watch-fs -q ${MEDIUM_OFFLINE:+--offline} "$@"
