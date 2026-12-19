# Third-party software

Medium's own code (the launcher, scripts, benchmarks and research programs in this repository) is
under the MIT license in `LICENSE`. This repository contains **no third-party binaries**. The build
scripts download and build these projects from their upstream sources; each keeps its own license:

| Project | Used for | License |
|---|---|---|
| [Wine](https://gitlab.winehq.org/wine/wine) | Windows API layer | LGPL-2.1-or-later |
| [FEX-Emu](https://github.com/FEX-Emu/FEX) | x86/x86-64 emulation | MIT |
| [DXMT](https://github.com/3Shain/dxmt) | D3D10/11 → Metal | LGPL-2.1 |
| [vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton) | D3D12 → Vulkan | LGPL-2.1 |
| [Mesa](https://gitlab.freedesktop.org/mesa/mesa) (KosmicKrisp) | Vulkan → Metal | MIT |
| [MoltenVK](https://github.com/KhronosGroup/MoltenVK) | Vulkan → Metal (M1/M2), official prebuilt, arm64 slice only | Apache-2.0 |
| [virglrenderer](https://gitlab.freedesktop.org/virgl/virglrenderer) | Venus GPU forwarding (Path B research) | MIT |
| [libkrun](https://github.com/containers/libkrun), [krunkit](https://github.com/libkrun/krunkit) | microVM (Path B research) | Apache-2.0 |

Patch files (`patches/`, `research/vm-venus/host/*.patch`) change those projects and are offered under
the license of the project they patch. `research/vm-venus/host/map_ptr_shim.c` is MIT.

Medium uses no Apple proprietary translation components (no Rosetta, no D3DMetal / Game Porting Toolkit).
