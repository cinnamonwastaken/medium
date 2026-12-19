#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
clang -arch arm64 -O2 -o build/entso_readback entso_readback.c -framework Hypervisor
codesign -s - --force --entitlements entitlements.plist build/entso_readback
../../ci/check-arm64.sh build >/dev/null
./build/entso_readback
