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

Known problems: `wineboot -i` never finishes: `rundll32 setupapi,InstallHinfSection ... wine.inf`
spins one thread at 100 % under FEX (the prefix works without it; setup-wine kills it after 120 s).
Not measured: speed of anything here.

## Open

- vkd3d-proton needs transform feedback; DXVK needs geometry shaders and fillModeNonSolid. Both
  would have to be emulated in KosmicKrisp (or games run on Wine's vkd3d, which is less complete).
- A real D3D12 game or benchmark, a display (Xwayland/X server in the guest, then a window on the
  Mac), the wine.inf hang under FEX, frame times vs. native.
- Geometry shaders for DXVK (D3D9-11): KosmicKrisp would need GS emulation, or D3D11 needs
  another layer (DXMT is macOS-only, so not inside the VM).
- Hardware TSO in the guest (does libkrun set ACTLR_EL1.EnTSO? FEX currently emulates TSO),
  a display path (no frame on screen yet), performance vs. native, the full-vulkaninfo hang.
- Upstreaming: the three host changes belong in libkrun/krunkit (libkrun 2.0.0 moved to
  rutabaga_gfx from crates.io, so check there first).
