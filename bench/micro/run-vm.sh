#!/usr/bin/env bash
# Path B measurements: same benchmarks on the macOS host, in the VM as native arm64, and in the VM
# as x86-64 under FEX; plus the D3D12 draw test under Wine (vkd3d-proton vs Wine's vkd3d).
# Needs the VM running (research/vm-venus/run.sh start, HOST_KRUN=new HOST_VULKAN=kosmickrisp)
# with setup-fex and setup-wine done, and vkd3d-proton's d3d12.dll/d3d12core.dll in the prefix's
# system32. Writes one new CSV into bench/results/ (never overwrites).
set -euo pipefail
cd "$(dirname "$0")"
ROOT=$(cd ../.. && pwd)
B=build/vm; mkdir -p $B
VM_RUN="$ROOT/research/vm-venus/run.sh"
SCP=(scp -q -i "$ROOT/build/vm/id_ed25519" -P 2223 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
FLAGS=(-O2 -fno-vectorize -fno-slp-vectorize -ffp-contract=off)
KK_ICD="$ROOT/build/runtime/stage/kosmickrisp/kosmickrisp_icd.json"

# Host (macOS arm64, Apple clang)
clang -arch arm64 "${FLAGS[@]}" -o $B/cpu_kernels.host cpu_kernels.c
clang -arch arm64 -O2 -I/opt/homebrew/include -L/opt/homebrew/lib -o $B/vk_roundtrip.host vk_roundtrip.c -lvulkan
# Guest builds (zig = clang/LLVM for both architectures). libvulkan is a link-time stub; the real
# loader (arm64) or FEX's Vulkan thunk (x86-64) is used at run time.
grep -o 'vk[A-Z][A-Za-z0-9]*(' vk_roundtrip.c | tr -d '(' | sort -u | sed 's/.*/void &(void){}/' > $B/vkstub.c
for a in aarch64 x86_64; do
  zig cc -target $a-linux-gnu.2.34 -shared -Wl,-soname,libvulkan.so.1 -o $B/libvulkan.so $B/vkstub.c
  zig cc -target $a-linux-gnu.2.34 "${FLAGS[@]}" -o $B/cpu_kernels.$a cpu_kernels.c -lpthread
  zig cc -target $a-linux-gnu.2.34 -O2 -I/opt/homebrew/include -o $B/vk_roundtrip.$a vk_roundtrip.c -L$B -lvulkan
done
"$ROOT/build/runtime/tools/llvm-mingw/bin/x86_64-w64-mingw32-clang" -O2 "$ROOT/research/vm-venus/d3d12_draw.c" \
  -ld3d12 -ld3dcompiler -ldxguid -o $B/d3d12_draw.exe
"${SCP[@]}" $B/cpu_kernels.aarch64 $B/cpu_kernels.x86_64 $B/vk_roundtrip.aarch64 $B/vk_roundtrip.x86_64 $B/d3d12_draw.exe medium@127.0.0.1:~/

stamp=$(date +%Y-%m-%d_%H%M%S)
out="../results/${stamp}_pathb.csv"
[ -e "$out" ] && { echo "refusing to overwrite $out"; exit 1; }
chip=$(sysctl -n machdep.cpu.brand_string); os=$(sw_vers -productVersion)
therm=$(pmset -g therm 2>/dev/null | awk -F= '/CPU_Speed_Limit/{gsub(/ /,"",$2);print $2}')
power=$(pmset -g batt | sed -nE "1s/.*'(.*)'.*/\1/p")
echo "date,chip,os,power,cpu_speed_limit,bench,variant,metric,value,unit" > "$out"
unit() { case $1 in *_us) echo us;; *_ns_per_iter|*_ns_per_op) echo ns;; *_gflops) echo GFLOP/s;; *_gb_s) echo GB/s;; *_ms) echo ms;; *) echo "";; esac; }
emit() {  # bench variant < key=value lines
  grep -E '^[a-z0-9_]+=[0-9.]+$' | while IFS== read -r k v; do
    echo "$stamp,$chip,$os,$power,${therm:-unknown},$1,$2,$k,$v,$(unit "$k")" >> "$out"; done
}
guest() { timeout 900 "$VM_RUN" ssh "$1" 2>/dev/null; }

echo "host ..."
$B/cpu_kernels.host | emit cpu_kernels host_arm64
VK_DRIVER_FILES="$KK_ICD" DYLD_LIBRARY_PATH=/opt/homebrew/opt/vulkan-loader/lib $B/vk_roundtrip.host | tee /dev/stderr | emit vk_roundtrip host_kosmickrisp
echo "guest arm64 ..."
guest "~/cpu_kernels.aarch64" | emit cpu_kernels guest_arm64
guest "~/vk_roundtrip.aarch64" | tee /dev/stderr | emit vk_roundtrip guest_arm64_venus
echo "guest x86-64 (FEX) ..."
guest "FEX ~/cpu_kernels.x86_64" | emit cpu_kernels guest_x86_64_fex
guest "FEX ~/vk_roundtrip.x86_64" | tee /dev/stderr | emit vk_roundtrip guest_x86_64_fex_thunk_venus
for run in 1 2 3; do
  for v in proton wine; do
    o='d3d12,d3d12core=n'; [ $v = wine ] && o='d3d12,d3d12core=b'
    echo "d3d12_draw $v run $run ..."
    guest "cd ~; s=\$(date +%s%N); WINE_D3D_CONFIG=renderer=vulkan WINEDLLOVERRIDES='$o' WINEDEBUG=-all VKD3D_DEBUG=none \
      timeout 180 FEX /usr/bin/wine d3d12_draw.exe 2>&1 | tr -d '\r'; e=\$(date +%s%N); echo \"process_ms=\$(( (e-s)/1000000 ))\"" \
      | sed -nE 's/^pipeline creation: ([0-9.]+) ms/pipeline_create_ms=\1/p; s/^frames: [0-9]+, avg submit\+wait: ([0-9.]+) ms/frame_submit_wait_ms=\1/p; s/^RESULT PASS/pass=1/p; s/^(process_ms=[0-9]+)/\1/p' \
      | tee /dev/stderr | emit d3d12_draw "guest_wine_fex_${v}_run$run"
  done
done
echo "$out"
