# Spike: Linux microVM with Venus GPU (Path B)

Question: does a Linux guest under libkrun on macOS see the Mac GPU through Vulkan, with no
Apple developer account?

Setup (2026-12-19, MacBook Air M5, macOS 27.3): Homebrew krunkit 1.3.2 / libkrun 1.19.8 (host
Vulkan = Homebrew MoltenVK), gvproxy from Homebrew podman for networking, Fedora Cloud Base 45-1.4
aarch64 (qcow2, SHA-256 checked against Fedora's CHECKSUM), cloud-init seed built with hdiutil.
krunkit is ad-hoc signed by Homebrew; no Apple account involved. `run.sh start|ssh|stop`.

## Result: PASS

- Boots to SSH in about 10 s (4 vCPU, 4 GB). Guest kernel 7.2.11, **4 KiB pages**.
- `/dev/dri/renderD128` present; `vulkaninfo`: **"Virtio-GPU Venus (Apple M5)"**, Vulkan 1.3.0,
  Mesa 26.3.2 venus driver, conformance 1.4.0.0.
- Present: dynamic_rendering, robustness2, descriptor_indexing, timeline_semaphore,
  buffer_device_address, demote_to_helper, vertex_attribute_divisor, present_wait, tessellation.
- Missing (through MoltenVK): **geometryShader**, shaderFloat64, transform_feedback,
  extended_dynamic_state3, maintenance5, mutable_descriptor_type, custom_border_color,
  depth_clip_enable, memory_budget.

## DXVK / vkd3d-proton requirements (2026-12-19)

DXVK (`src/dxvk/dxvk_device_info.cpp`, 51 features marked required) against the guest device:

| Host driver | Missing required features |
|---|---|
| MoltenVK (Homebrew, default) | depthClipEnable, **geometryShader**, maintenance5, maintenance6, nullDescriptor, robustBufferAccess2, shaderCullDistance |
| KosmicKrisp (our build, `HOST_VULKAN=kosmickrisp`) | fillModeNonSolid, **geometryShader**, maintenance5, maintenance6 |

- KosmicKrisp is swapped in by putting the Khronos loader where libkrun expects libMoltenVK.dylib
  (libkrun only imports standard vk* functions; krunkit has no hardened runtime).
- geometryShader: not implemented in KosmicKrisp (Metal has no geometry stage), so **DXVK does not
  start with either driver**. This blocks D3D9-11 through DXVK in Path B.
- maintenance5: KosmicKrisp exposes it (`kk_physical_device.c`), but the guest does not see it, so
  Venus (guest Mesa 26.3 venus or libkrun's renderer) filters it.
- vkd3d-proton (`libs/vkd3d/device.c`) with KosmicKrisp: only maintenance5/6 missing (hard errors);
  push_descriptor, robustness2 + nullDescriptor, mutable_descriptor_type are present.

## GPU work (2026-12-19)

- `vk_submit.c` (clear an image, copy to host memory, fence with 10 s timeout, verify pixels):
  **PASS with both host drivers**. GPU commands run end to end through Venus.
- vkmark 2025.01 `--winsys headless` hangs at the first frame (even `-b clear`) with both drivers:
  the headless swapchain path, not the GPU. Killing it with KosmicKrisp crashed krunkit
  (SIGABRT, bad free in libkrun `venus_context_destroy` during `Rutabaga::destroy_context`); with
  MoltenVK the VM survived.

## New host renderer: Vulkan 1.4, maintenance5/6 (2026-12-19)

Cause of the missing maintenance5/6: libkrun 1.19.8 links slp's old virglrenderer fork
(0.10.4e-krunkit), whose Venus only knows maintenance1-4. Guest Mesa 26.3 supports them.

`host/build.sh` builds current virglrenderer (upstream main + slp's macOS eventfd emulation,
commit 8f6c5ee, 1.3.0, loads the Vulkan loader at runtime) and links libkrun 1.19.8 and krunkit
1.3.2 against it. Started with `HOST_KRUN=new HOST_VULKAN=kosmickrisp run.sh start`. Three local
changes were needed, all small:

| Change | Why |
|---|---|
| `host/map_ptr_shim.c` | libkrun calls `virgl_renderer_resource_get_map_ptr()`, which only the old fork had; the shim maps the blob with `virgl_renderer_resource_map()` |
| `host/libkrun-1.19.8-shm-blob.patch` | on macOS libkrun only mapped the old fork's "Apple" blob type; upstream exports Venus blobs as POSIX-shm fds (without it: guest `vkCreateInstance` = OUT_OF_HOST_MEMORY, kernel log `response 0x1200 (command 0x208)`) |
| `host/krunkit-1.3.2-virgl-flags.patch` | adds `RENDER_SERVER` (upstream starts Venus only in render-server mode; without it the guest falls back to llvmpipe) and `THREAD_SYNC + ASYNC_FENCE_CB` (libkrun never calls `virgl_renderer_poll()`; without them fences never come back and every `vkWaitForFences` times out) |

Result with KosmicKrisp as the host driver:

- Guest sees **"Virtio-GPU Venus (Apple M5)", Vulkan 1.4.357** (was 1.3.0).
- **All vkd3d-proton hard requirements present:** maintenance4/5/6, pushDescriptor,
  robustness2 + nullDescriptor + robustBufferAccess2, mutable_descriptor_type,
  samplerMirrorClampToEdge, shaderDrawParameters. Also new: extended_dynamic_state3,
  depthClipEnable, shaderCullDistance, hostImageCopy, maintenance7-10.
  Not present: dynamic_rendering_unused_attachments (vkd3d-proton warns only),
  descriptor_buffer, transform_feedback.
- DXVK still misses only **geometryShader** and fillModeNonSolid (KosmicKrisp has neither).
- `vk_submit`: **PASS** (fence signalled, 65536/65536 pixels right).
- `vulkaninfo` (full) hangs after the Venus section, in a later query; `--summary` is fine.

## FEX in the guest (2026-12-19)

`run.sh setup-fex`: Fedora's FEX 2604 + x86 RootFS (Fedora 45, erofs, 1.8 GiB) + thunks.

- x86-64 runs: `FEX /usr/bin/uname -m` = x86_64 in 23 ms; x86 bash works.
- `vk_submit` cross-compiled for x86-64 Linux (zig cc), run under FEX:
  - with the RootFS's own x86 Mesa (26.2.2) Venus: `vkCreateInstance` fails
    (`DRM_IOCTL_VIRTGPU_RESOURCE_CREATE_BLOB` = EINVAL; the arm64 Mesa 26.3.2 succeeds),
  - with lavapipe (CPU): PASS,
  - **with FEX's Vulkan thunk** (x86 app → guest's arm64 libvulkan → Venus → KosmicKrisp →
    Metal): **PASS**.

## D3D12 under Wine in the guest (2026-12-19)

Guest disk grown to 40 GB (`qemu-img resize`; cloud-init grows the btrfs root at boot).
`run.sh setup-wine` builds an x86-64 Fedora root with Wine 11.23 (Staging; Fedora has no aarch64
Wine) in `/opt/x86root` and uses it as FEX's RootFS. Installed with `tsflags=noscripts`, so the
links the RPM scriptlets would make are made by hand (usrmerge, `wine`/`wineserver`, the
`alternatives` choice for dxgi/d3d9-11). Wine reaches its own files through `Z:` = `/`, which
bypasses FEX's RootFS overlay, so `/usr/share/wine` and `/usr/lib64/wine-wow64` are linked into the
arm64 guest (without them the prefix bootstrap fails with "could not load kernel32.dll").

`d3d12_clear.c` (cross-compiled with llvm-mingw for x86-64 Windows): clear a 64x64 render target,
copy to a readback buffer, fence, verify all pixels.

| D3D12 stack | DXGI | Result |
|---|---|---|
| **Wine's d3d12 (vkd3d 1.19)** | Wine's dxgi, `WINE_D3D_CONFIG=renderer=vulkan` | **PASS**: adapter "Virtio-GPU Venus (Apple M5)", shader model 6.0, 4096/4096 pixels right. vkd3d warns: no geometryShader, pipelineStatisticsQuery, stream output |
| vkd3d-proton 3.2 (our x86-64 build) | Wine's dxgi (Vulkan renderer) | **FAIL**: `D3D12CreateDevice` = E_INVALIDARG, "Lacking support for transform feedback" (`vkd3d_init_device_caps` requires `transformFeedbackQueries`) |
| any | DXVK 2.7.1 dxgi (Fedora) | DXVK skips the Venus device (`fillModeNonSolid` missing), no adapter, crash |
| any | Wine's dxgi, default GL renderer | `DXGI_ERROR_UNSUPPORTED` (no display in the headless guest) |

So the whole chain works for D3D12: x86-64 Windows exe → Wine (x86, FEX) → d3d12/vkd3d →
winevulkan → FEX Vulkan thunk → Venus → KosmicKrisp → Metal. vkd3d-proton, the D3D12 layer games
are usually tested with, needs transform feedback, which KosmicKrisp does not offer (Metal has no
stream-out stage), the same kind of gap as geometry shaders for DXVK.

### vkd3d-proton with a local research patch (2026-12-19)

vkd3d-proton's `AGENTS.md` allows AI-assisted local work but no AI contact with upstream (no PRs or
issues written by an agent, no tool trailers). So this is a local patch only
(`vkd3d-proton-3.2-kosmickrisp.patch`, against vkd3d-proton 3.2 at 16ff748), not for upstreaming
as is. It turns two hard checks in `vkd3d_init_device_caps` into warnings:

1. `transformFeedbackQueries` missing: D3D12 stream output (SO) cannot work. Upstream vkd3d
   (Wine's) treats this as optional in the same way.
2. single-texel alignment for texel buffers missing (KosmicKrisp wants 16-byte offsets): typed
   buffer views at offsets that are not 16-byte aligned may read wrong data.

`d3d12_draw.c` compiles HLSL with `D3DCompile` (vs_5_0/ps_5_0), builds a graphics pipeline, draws
a full-screen triangle 100 times (each frame submitted and waited on), reads back and checks
every pixel (left half green, right half yellow).

| D3D12 stack | d3d12_clear | d3d12_draw | Max feature level | Shader model |
|---|---|---|---|---|
| vkd3d-proton 3.2 + patch | **PASS** | **PASS** | 11_1 | 6.0 |
| Wine's vkd3d 1.19 | PASS | PASS | 11_0 | 6.2 |

Feature level 12_0 needs Tiled Resources tier 2 (Vulkan sparse residency). KosmicKrisp reports no
sparseBinding at all, and also no transform feedback and no geometry shaders. Venus is not hiding
anything here: these are gaps in KosmicKrisp. Many D3D12 games ask for FL 12_0, so they will refuse to start until
KosmicKrisp gets sparse support. Measurements: next section.

Known problems: `wineboot -i` never finishes: `rundll32 setupapi,InstallHinfSection ... wine.inf`
spins one thread at 100 % under FEX (the prefix works without it; setup-wine kills it after 120 s).

## Measurements (2026-12-19)

`bench/micro/run-vm.sh` runs the same programs on the macOS host, in the guest as native arm64, and
in the guest as x86-64 under FEX, plus `d3d12_draw.exe` under Wine. Raw data:
`bench/results/2026-12-19_232900_pathb.csv` and `..._233035_pathb.csv`. M5, macOS 27.3, on
battery, VM with 4 vCPUs / 4 GB, host KosmicKrisp. Two runs only, so treat differences under
~15 % as noise. In the first run the guest `memcpy` values are invalid (zig's clang dropped 9 of
10 copies as dead stores; fixed in the second run) and `fp` used FMA on arm64 only (the second run
uses `-ffp-contract=off`).

**Vulkan submit round trip** (`vk_roundtrip`: one 4 KB vkCmdFillBuffer, submit + wait on a fence,
2000 times; µs, run 1 / run 2)

| Where | median | min | p99 |
|---|---|---|---|
| Host, native KosmicKrisp | 209 / 209 | 107 / 108 | 808 / 871 |
| Guest arm64, Venus | 183 / 187 | 139 / 136 | 775 / 830 |
| Guest x86-64, FEX thunk + Venus | 187 / 199 | 136 / 139 | 841 / 1326 |

The fastest submit costs ~30 µs more through Venus (min 107 → ~137 µs). The median is the same or
lower in the guest: on the host the waiting thread's wake-up dominates, and that is cheaper on the
guest's path. FEX's Vulkan thunk adds nothing visible at median and min; its p99 in run 2 (1.3 ms)
is an outlier that two runs cannot explain. For a game submitting a few times per frame,
forwarding costs well under 1 % of a 16.7 ms frame.

**CPU kernels** (`cpu_kernels`, scalar code, best of 5; run 2, run 1 in brackets where valid)

| Kernel | Host arm64 | Guest arm64 | Guest x86-64 (FEX) |
|---|---|---|---|
| integer ALU, ns/iter (lower is better) | 1.380 | 1.393 | 1.377 |
| float matmul, GFLOP/s | 5.19 | 5.15 | 6.08 |
| memcpy 64 MiB, GB/s | 52.6 | 50.2 | 48.5 |
| scalar load+store 64 MiB, GB/s | 17.1 (16.8) | 13.8 (16.9) | 11.4 (11.4) |
| 4-thread atomic add, ns/op | 8.1 (8.3) | 9.1 (9.9) | 9.9 (9.7) |

- **VM tax on CPU work: none measurable** for ALU, float and memcpy (within 5 %); atomics ~10-20 %
  slower in the guest.
- **FEX on pure ALU code: same speed as native.** On scalar memory traffic it reaches
  0.68-0.83× of native arm64 in the same guest, which matches the TSO cost measured on the host
  (`bench/micro`, LDAPR/STLR 1.7× on DRAM-bound streams). This is the cost of FEX's TSO emulation
  (the guest has no hardware TSO).
- The x86-64 float kernel comes out higher than the arm64 one. The two compilers emit different
  instruction sequences for that loop (not looked into), so this says nothing about FEX beating
  native code.

**D3D12 draw under Wine + FEX** (`d3d12_draw.exe`, 3 runs × 2 CSVs)

| Stack | Pipeline creation | Frame (clear + draw, submit + wait) | Whole process |
|---|---|---|---|
| vkd3d-proton + patch | 2.7-3.1 ms (43 ms on the first, cold-cache run) | 0.54-0.72 ms | 6.75-6.77 s |
| Wine's vkd3d | 1.6-1.9 ms | 0.44-0.72 ms | 6.88-6.89 s (one outlier: 501 s, a Wine process outlived the test) |

Per frame both stacks are the same within noise. Most of the ~6.8 s is Wine starting under FEX.
Not measured yet: a real game, frame times with a display, and native macOS/Windows numbers for
the same test.

## Open

- vkd3d-proton runs with the local patch (no stream output), but only at feature level 11_1:
  FL 12_0 needs sparse residency in KosmicKrisp. DXVK needs geometry shaders and fillModeNonSolid.
- A real D3D12 game or benchmark, a display (Xwayland/X server in the guest, then a window on the
  Mac), the wine.inf hang under FEX, frame times vs. native.
- Geometry shaders for DXVK (D3D9-11): KosmicKrisp would need GS emulation, or D3D11 needs
  another layer (DXMT is macOS-only, so not inside the VM).
- Hardware TSO in the guest (does libkrun set ACTLR_EL1.EnTSO? FEX currently emulates TSO),
  a display path (no frame on screen yet), performance vs. native, the full-vulkaninfo hang.
- Upstreaming: the three host changes belong in libkrun/krunkit (libkrun 2.0.0 moved to
  rutabaga_gfx from crates.io, so check there first).
