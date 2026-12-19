# Medium

Run x86/x86-64 Windows games on Apple Silicon Macs **without Rosetta 2** and without Apple's x86-only
components (no D3DMetal, no Game Porting Toolkit). Everything Medium ships is arm64-only and built from
open-source projects.

**Status: early research, not usable for playing games yet.** The launcher app exists; the runtime
underneath is still being proven out. See "Where it stands" below.

## Why

Apple's general Rosetta support ends after macOS 27. Today's Windows-game stacks on the Mac lean on
Rosetta for the x86 parts. Medium's stack replaces that with FEX-Emu (an open-source x86 JIT) on top of
native arm64 Wine.

## Architecture

Two paths are being worked on (details and the reasoning: [`CLAUDE.md`](CLAUDE.md)):

- **Path A, native in-process (the goal):** game.exe → FEX-Emu (as Wine's ARM64EC/WoW64 emulator)
  → Wine arm64 for macOS → DXMT (D3D9-11 → Metal) / vkd3d-proton → KosmicKrisp (D3D12, Vulkan → Metal).
  Blocked for now: macOS only lets the Wine loader map the low 4 GB that Windows needs with a restricted
  entitlement, which requires the paid Apple Developer Program (research/v1-wine-arm64, CLAUDE.md V1).
- **Path B, Linux microVM (being tested now):** libkrun/krunkit VM with 4 KiB pages → Fedora → FEX →
  x86-64 Wine → Vulkan through Venus → KosmicKrisp → Metal. Needs no Apple account.

## Where it stands (2026-12)

| Piece | Result |
|---|---|
| Runtime package build (Wine, FEX, DXMT, vkd3d-proton, KosmicKrisp) | builds, all Mach-O arm64-only |
| Native Wine on macOS (Path A) | builds; does not start without the paid Apple entitlement |
| Mac GPU inside the VM (Path B) | Vulkan 1.4 via Venus + KosmicKrisp, GPU work verified |
| x86-64 Linux Vulkan program under FEX in the VM | works (FEX Vulkan thunk) |
| x86-64 Windows D3D12 test under Wine in the VM | works with Wine's own d3d12 (vkd3d) |
| vkd3d-proton / DXVK in the VM | blocked: KosmicKrisp has no transform feedback / geometry shaders |
| A real game | not yet |

Full results: [`research/vm-venus/README.md`](research/vm-venus/README.md), the table in
[`CLAUDE.md`](CLAUDE.md). No speed claims without numbers from `bench/`.

## Repository

```
launcher/     macOS app (SwiftUI, German UI): library, Steam integration, per-game settings
ci/           arm64-only checks, app and runtime build scripts (versions pinned in runtime.lock)
research/     one folder per open question, with scripts and results
bench/        micro-benchmarks and raw results (CSV)
profiles/     per-game settings (TOML)
patches/      patches against upstream projects
```

Build the launcher: `ci/build-app.sh` (needs Xcode, macOS 27). Tests: `cd launcher && swift test`.
Build the runtime from source: `ci/build-runtime.sh` (long; see the script header for prerequisites).

## License

Medium's own code: MIT ([`LICENSE`](LICENSE)). Upstream projects keep their licenses
([`THIRD_PARTY.md`](THIRD_PARTY.md)). Kernel-level anti-cheat games are out of scope.
