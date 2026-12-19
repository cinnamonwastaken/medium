#!/usr/bin/env bash
# Builds and runs the micro-benchmarks; writes one new CSV per run into bench/results/.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
for b in tso_cost sync_latency hvf_exit; do
  clang -arch arm64 -O2 -Wall -o build/$b $b.c -framework Hypervisor
done
codesign -s - --force --entitlements ../../research/v3-hvf-entso/entitlements.plist build/hvf_exit 2>/dev/null
../../ci/check-arm64.sh build >/dev/null

stamp=$(date +%Y-%m-%d_%H%M%S)
out="../results/${stamp}_micro.csv"
[ -e "$out" ] && { echo "refusing to overwrite $out"; exit 1; }
chip=$(sysctl -n machdep.cpu.brand_string)
os=$(sw_vers -productVersion)
therm=$(pmset -g therm 2>/dev/null | awk -F= '/CPU_Speed_Limit/{gsub(/ /,"",$2);print $2}')
power=$(pmset -g batt | head -1 | sed -E "s/.*'(.*)'.*/\1/")
echo "date,chip,os,power,cpu_speed_limit,bench,variant,metric,value,unit" > "$out"
for b in tso_cost sync_latency hvf_exit; do
  ./build/$b | while IFS= read -r line; do
    echo "$stamp,$chip,$os,$power,${therm:-unknown},$line" >> "$out"
  done
done
echo "$out"
