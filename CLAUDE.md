# CLAUDE.md: Rosetta-free Windows game engine for Apple Silicon

Name: **Medium**. Status: launcher skeleton + first spikes (2026-12-18).

## Goal

Run x86/x86-64 Windows games on Apple Silicon Macs at the highest frame rate
possible, **without Rosetta 2 and without any Apple x86-only component**.
Apple's general Rosetta support ends after macOS 27, so everything we ship
must be arm64-only.

## Hard rules (never break these)

1. **No Rosetta, ever.** Every Mach-O we ship is arm64-only. CI fails if
   `lipo -archs` on any shipped binary shows `x86_64`. At runtime, assert
   `sysctl.proc_translated` is `0` for every process we spawn.
2. **No Apple x86-only components.** That rules out D3DMetal and the
   x86 Game Porting Toolkit bits. Use open-source layers only.
3. **No Apple proprietary binaries redistributed** (Rosetta, D3DMetal, etc.).
4. **Performance claims need a benchmark.** Never write "faster" in code,
   commits or docs without numbers from the benchmark protocol below.
5. **Treat the facts in "Assumptions to verify" as unverified** until a
   test in this repo confirms them. Several come from blogs and PRs.

## Chosen architecture: native in-process stack ("Path A")

```
x86/x64 game.exe
  └─ FEX-Emu (JIT, loaded as Wine's ARM64EC / WoW64 emulator DLL)
      └─ Wine, native arm64 macOS build (upstream since 11.23, needs macOS 27)
          ├─ D3D9-11  → DXMT (D3D → Metal directly, one translation step)
          ├─ D3D12    → vkd3d-proton → KosmicKrisp (M3+) / MoltenVK (M1-M2)
          ├─ Vulkan   → KosmicKrisp / MoltenVK
          ├─ Audio    → Wine CoreAudio driver
          └─ Input    → Wine macOS driver + GameController.framework
macOS (arm64, 16K pages, no hardware TSO for our process)
```

Why this one:
- **Fewest layers between game and GPU.** No VM, no Venus command
  forwarding, and D3D11 goes straight to Metal instead of D3D → Vulkan → Metal.
- **Fastest to a working build.** Upstream already has most of it: Wine
  arm64 on macOS, FEX's ARM64EC/WoW64 modules, DXMT. Our job is
  integration, packaging, per-game tuning and performance work.
- Reported results: CodeWeavers' arm64 CrossOver Preview (Wine + FEX + DXMT)
  matched or beat its own Rosetta path in one reviewer's tests. Unverified;
  reproduce it ourselves.

Known costs of Path A:
- **Software TSO.** macOS only enables hardware TSO for Rosetta processes.
  FEX must emulate x86 memory ordering with LRCPC/LRCPC2 loads and
  release stores. This is the main CPU-side penalty.
- **16K host pages.** Windows code assumes 4K pages and 64K allocation
  granularity. Some games and DRM break on 16K protection granularity.
- **x18.** The Windows ARM64/ARM64EC ABI keeps the TEB pointer in x18, and
  macOS zeroes x18 on context switch unless the thread opts into the
  x18 ABI mode (macOS 26.4+/26.5). Wine must toggle it on PE entry/exit,
  including signal handlers.

## Alternatives considered (keep for reference)

| Path | Stack | CPU speed | GPU speed | Time to working | Verdict |
|---|---|---|---|---|---|
| **A. Native in-process** | Wine arm64 + FEX + DXMT | Good (software TSO) | **Best** | **Fastest** | **Build this** |
| B. Linux microVM | libkrun + FEX + Proton, Venus → KosmicKrisp | Better if guest TSO works | Worse (forwarding + double translation) | Medium (krun-gaming, steamac exist) | Fallback for 4K-page-only games |
| C. Windows 11 ARM VM | Parallels/UTM + Prism | OK | Weak, limited D3D12 | Zero (exists) | Baseline to beat |
| D. Hypervisor-backed process | x86 code runs in an HVF vCPU with EnTSO + 4K guest page tables; Wine unix side and Metal stay on host | **Best** | **Best** | Slowest (research) | Research track |

### Path D in more detail (the theoretical maximum)

Run FEX and the PE side of Wine inside a Hypervisor.framework vCPU with no
guest kernel. The guest owns its stage-1 page tables, so it gets 4K pages,
and it sets `ACTLR_EL1.EnTSO` (reportedly writable via
`HV_SYS_REG_ACTLR_EL1` on macOS 15+), so it gets hardware TSO. Guest memory
is host process memory, so Metal buffers are shared with no copy.
Unix calls (Wine's PE → unix transitions) become VM exits.

- Win: fixes both the TSO and the page-size problems without a VM's GPU tax.
- Risk: VM exit cost on every unix call. DXMT already batches encoding onto a
  worker thread, which may hide this; measure before betting on it.
- Prior art: sogen (momo5502), a Windows user-mode emulator with an HVF
  backend running FEX; see its PR #2086 on enabling hardware TSO.
- Gate: only start after Path A runs the benchmark set, and only if Path A's
  CPU-bound titles show a large TSO penalty.

## Assumptions to verify (first milestone)

Each needs a small test in `research/` with the result recorded below.

| # | Claim | Source quality | Result |
|---|---|---|---|
| V1 | Wine 11.23+ runs natively on arm64 macOS 27 | News coverage + wine-gitlab patch series | **Builds, does not start unsigned:** wine-12.0-rc3 builds arm64 with llvm-mingw; `wine --version` works, but `wineboot` is SIGKILLed (137) with ad-hoc signing. Wine's configure says the loader (`wine.app`) needs the restricted entitlement `com.apple.developer.cross-architecture-support` plus a provisioning profile (`CODESIGN_IDENTITY`, `PROVISIONING_PROFILE`). Root cause (2026-12-19): the loader has a 8 GB `__PAGEZERO`; started directly it is not killed but fails with `map_fixed_area out of memory for 0x7ffe0000` (Windows shared user data, fixed ABI address). Only the entitlement unlocks low memory, so there is no unsigned workaround for in-process Wine. |
| V2 | FEX ARM64EC + WoW64 work inside that Wine on macOS, incl. 32-bit x86 (macOS 26.4+) | Community builds | ? |
| V3 | HVF exposes `ACTLR_EL1` and `EnTSO` (bit 1) takes effect in a guest | Unmerged PR + older forum posts | **Half:** SDK declares `HV_SYS_REG_ACTLR_EL1`; set/clear reads back on M5/macOS 27.3 (`research/v3-hvf-entso`). Effect on ordering not yet tested (needs litmus test). |
| V4 | DXMT has an arm64/ARM64EC build that works with V1 | CrossOver arm64 recommends DXMT | ? |
| V5 | KosmicKrisp is Vulkan 1.4 conformant and needs Metal 4, macOS 26, M3+ | Khronos/LunarG/Mesa docs (reliable) | ? |
| V6 | vkd3d-proton runs on KosmicKrisp well enough for D3D12 titles | Unknown | ? |
| V7 | Cost of software TSO in FEX on M-series, per game | Unknown, measure it | **Host bound only:** LDAPR/STLR cost 1.06× (L1) to 1.74× (DRAM) vs plain on a load/store-only kernel; DMB fallback 5–169× (`bench/micro`, M5). Per-game cost still open. |
| B1 | A libkrun Linux guest sees the Mac GPU via Venus without an Apple account | Spike | **PASS (enumeration):** Fedora 45 in krunkit 1.3.2, 4 KiB pages, `Virtio-GPU Venus (Apple M5)`, Vulkan 1.3 via MoltenVK; no geometryShader, transform_feedback, mutable_descriptor_type (`research/vm-venus`). GPU submit + readback PASS with MoltenVK and KosmicKrisp hosts. **DXVK cannot start** (no geometryShader on either; KosmicKrisp also lacks fillModeNonSolid). With current virglrenderer + patched libkrun/krunkit (`research/vm-venus/host`): Vulkan 1.4 in the guest, **all vkd3d-proton hard requirements present**, submit PASS; **x86-64 Vulkan under FEX (thunk) PASS** on KosmicKrisp. **x86-64 Windows D3D12 exe under Wine 11.23 (x86, FEX) with Wine's d3d12/vkd3d: PASS** (render-target clear + readback). **vkd3d-proton 3.2 with a local patch (stream output + texel alignment optional): PASS** (clear and HLSL draw), but max feature level 11_1: KosmicKrisp has no sparse residency (FL 12_0), no transform feedback, no geometry shaders. DXVK still blocked (geometry shaders, fillModeNonSolid). |

## Performance levers (in expected order of payoff)

1. **Per-game FEX profiles.** Turn off TSO emulation for vector ops, memcpy
   and whole games where it is safe. Biggest CPU win available in Path A.
2. **Translation cache / AOT.** Persist FEX's translated code across runs so
   later launches and hot paths skip the JIT. Rosetta's AOT step is the model.
3. **Shader and pipeline caches.** Precompile DXBC/DXIL → Metal and keep
   pipeline state on disk. Stutter matters more than average FPS.
4. **Sync primitives.** macOS has no eventfd or ntsync. Use a Mach-semaphore
   based scheme (msync-style) for Wine synchronization.
5. **Upscaler bridge.** Map DLSS/FSR/XeSS calls to MetalFX.
6. **Frame pacing.** CAMetalDisplayLink-driven presentation, Game Mode on.
7. **SIMD hot paths.** Make sure FEX maps SSE/AVX/AVX2 to NEON well;
   AVX-only games must not fall back to slow paths.

## Out of scope / known limits

- **Kernel anti-cheat** (Vanguard; EAC/BattlEye without Proton opt-in):
  not achievable. Don't spend time on it.
- **Intel Macs.** arm64 only.
- Path B only becomes in scope if a meaningful set of games needs true 4K
  page semantics that Path A can't fake.

## Hardware and OS floor

- macOS 27+ (native arm64 Wine, x18 ABI mode).
- Apple Silicon M1+ for D3D9-11 (DXMT).
- M3+ for the best D3D12/Vulkan path (KosmicKrisp); M1/M2 fall back to MoltenVK
  with missing features (e.g. robustBufferAccess2, VK_EXT_map_memory_placed).

## Benchmark protocol

- Fixed set of ~10 titles covering: D3D9, D3D11, D3D12, Vulkan, 32-bit,
  CPU-bound (strategy/sim), GPU-bound (modern AAA), heavy multithreading.
- Record: average FPS, 1% lows, frame-time graph, first launch time,
  shader stutter count, CPU/GPU utilization, package temperature at start.
- Compare against: CrossOver arm64, Rosetta-based Wine (while it still works),
  Windows 11 ARM in Parallels, and native macOS ports where they exist.
- Start every run from the same thermal state (reviewers saw results skewed
  by a 9 °C difference).
- Store raw results in `bench/results/` as CSV; never overwrite old runs.

## Repo layout

```
research/     spikes that verify V1–V7, one folder each
bench/        benchmark harness, game list, results/
launcher/     macOS app: prefixes, game library, per-game profiles
profiles/     per-game FEX/Wine/DXMT settings (TOML)
patches/      patches against upstream Wine, FEX, DXMT (upstream them)
ci/           arm64-only checks, build scripts (build-runtime.sh + runtime.lock: the runtime package)
build/        output of ci/build-app.sh (Medium.app), not checked in
```

Build and test the launcher: `ci/build-app.sh` (release, arm64, ad-hoc signed, runs
`ci/check-arm64.sh`), `cd launcher && swift test`. The launcher is a SwiftPM SwiftUI app
(macOS 26 SDK floor in Package.swift, LSMinimumSystemVersion 27.0 in the bundle). UI follows
the HIG: NavigationSplitView, grouped Forms, system colours, German strings.
Runtime components are expected in `~/Library/Application Support/Medium/Runtime/`.

## Working conventions

- Prefer upstreaming patches to Wine, FEX, DXMT over carrying forks.
- Each per-game tweak lives in `profiles/`, never hard-coded.
- When a decision changes, update the architecture section and add a line
  to the decision log below.

## Decision log

- 2026-12-18: Chose Path A (native Wine arm64 + FEX + DXMT) as the product.
  Path D is a research track gated on V3 and V7. Path B is a compatibility
  fallback only.
- 2026-12-18: Default FEX TSO mode is "relaxed" (FEX upstream default: scalar TSO on,
  vector + memcpy TSO off); "full" only for JIT runtimes (Mono, .NET) or checked profiles.
- 2026-12-18: Steam integration: owned games via Steam Web API (key in Keychain, SteamID read
  from Steam for Mac), installed games from the Windows Steam client in a bottle, launched
  with `steam.exe -applaunch`. ProfileAdvisor picks settings from PE imports, engine,
  anti-cheat files and the store page; `profiles/steam/<appid>.toml` overrides it.
- 2026-12-18: UI decisions from the owner's question rounds: plain accent-tinted SF Symbols in
  the sidebar (no coloured tiles), system accent colour, list rows with Steam cover art,
  technical settings hidden behind "Erweitert", Steam sign-in by QR code (IAuthenticationService,
  tokens in Keychain; Web API key only as fallback), welcome screen on first launch.
- 2026-12-18: Energy: on battery or Low Power Mode, games start capped at 60 fps (half the
  panel rate on ProMotion), without Retina and without the Metal HUD; full power on AC.
  Per-game shader caches under ~/Library/Caches/app.medium.launcher/Shaders. Hot Mac during
  play = hint only, no automatic changes. No extra online data sources (only Steam).
  Frame-cap env names for DXMT are unverified (V4).
- 2026-12-18: Agreed backlog (not built yet): Game Mode for every game (run wine from an .app
  wrapper with LSSupportsGameMode), automatic profile comparison that keeps the profile with
  better 1 % lows, smart collections (rule-based), custom cover art, controller mapping for
  Steam Controller and Xbox.
- 2026-12-18: Named the product Medium. Launcher is a SwiftPM SwiftUI app with a German UI.
- 2026-12-18: Owner feedback on visuals: app icon = system blue with one white, optically centred
  play triangle, no other detail (replaces the "glass prism"). Source is an Icon Composer document,
  `launcher/Resources/AppIcon.icon`, compiled by actool in `ci/build-app.sh`; `ci/make-icon.py`
  regenerates it and the `.icns` fallback. Game pages are art-first: Steam library art
  (library_hero/logo from Steam's CDN) as a rounded, inset card with a hairline edge, a blurred
  copy as backdrop, one white "Spielen" capsule, an info strip; all settings in a sheet (⌘I).
- 2026-12-18: Runtime distribution: one package built from upstream sources by
  `ci/build-runtime.sh` (versions pinned in `ci/runtime.lock`; MoltenVK is the only prebuilt,
  thinned to arm64). Output: `Medium-Runtime-<version>.tar.xz` + `manifest.json` (size, SHA-256,
  minimum macOS). The app downloads it from `MediumRuntimeManifestURL` (Info.plist, set via
  `MEDIUM_RUNTIME_URL` in ci/build-app.sh; https only), checks size, SHA-256 and that every
  Mach-O is arm64-only, then swaps it in; offered on the welcome screen and under "Laufzeit",
  plus "Aus Datei installieren". No third-party binary builds. No hosting chosen yet.
  The script has only been dry-run; whether wineloader needs a provisioning profile is unverified.
- 2026-12-18: While a game page shows, its blurred key art sits behind the whole window
  (sidebar, list, toolbar) and the window switches to dark appearance (`preferredColorScheme`,
  not an environment override, which made the split view jump).
- 2026-12-18: Views never read Keychain item data: existence checks use attributes only and reads
  are cached per launch and run off the main thread (ad-hoc rebuilds trigger a password prompt).
- 2026-12-18: First full runtime build (ci/build-runtime.sh) succeeded: 320 MB, 53 Mach-O, all arm64. Needed
  beyond the first draft: FEX `-DBUILD_TESTING=False -DTUNE_CPU=apple-m1` (no FEX source changes), DXMT's own
  `build-arm64ec.txt` + Homebrew llvm@15, Xcode's Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`),
  Mesa with Apple's clang and Homebrew llvm/libclc/spirv-llvm-translator/spirv-tools. Not published: the Wine
  loader is killed at launch without an Apple Developer signing identity and a provisioning profile with the
  cross-architecture-support entitlement (see V1). Hosting: GitHub Releases, repo cinnamonwastaken/medium,
  release tag `runtime` (ci/publish-runtime.sh); nothing uploaded yet.
- 2026-12-18: Owner has only a free Apple developer account. ci/build-runtime.sh signs wine.app when
  MEDIUM_CODESIGN_IDENTITY + MEDIUM_PROVISIONING_PROFILE are set (`--only pack` re-signs and repacks without
  rebuilding). A free profile cannot carry the entitlement at all (verified 2026-12-19, see below); ci/publish-runtime.sh refuses anything not signed with a Developer ID (paid).
- 2026-12-19: Xcode signing parked (owner's Apple ID sign-in failed). Repo cinnamonwastaken/medium set to private,
  RUNTIME_GITHUB_REPO cleared, nothing published. Native Wine stays unstartable until wine.app is signed
  (ci/wine-signing/project.yml is the prepared helper for when an Apple ID works in Xcode).
- 2026-12-19: Without a working Apple ID, in-process Wine (Path A) cannot start on any Mac (low 4 GB needs the
  restricted entitlement, see V1). Hypervisor.framework works with an ad-hoc signature and the unrestricted
  `com.apple.security.hypervisor` entitlement (re-ran research/v3-hvf-entso: PASS), so Paths B and D need no
  Apple account. Path A stays the product; B/D are the only routes testable until signing works.
- 2026-12-19: Verified with xcodebuild -allowProvisioningUpdates on the owner's free team: Apple refuses both
  `cross-architecture-support-unmanaged` ("not a valid entitlement") and `cross-architecture-support`
  ("Personal development teams ... do not support the Cross-architecture Compatibility Framework capability").
  Native Wine therefore needs the paid Apple Developer Program, even for local testing. ci/wine-signing/project.yml
  now uses the regular key; it works as-is once the team is a paid one.
- 2026-12-19: Owner chose Path B (libkrun Linux VM + FEX + Proton) as the way forward, since Path A needs the
  paid Apple Developer Program. Spike B1 passed (see table). Note for the owner: every VM on the Mac uses
  Hypervisor.framework; what was set aside is Path D, not the hypervisor itself. Path A stays the target once
  a paid account exists; the architecture section still describes A.
- 2026-12-19: Path B host side: libkrun 1.19.8's bundled virglrenderer (slp fork 0.10.4) hid maintenance5/6. Built current
  virglrenderer and linked libkrun/krunkit against it (`research/vm-venus/host/build.sh`, three small local changes, not
  shipped): guest gets Vulkan 1.4 with everything vkd3d-proton requires. FEX 2604 in the guest runs x86-64 Vulkan through
  its Vulkan thunk (the x86 RootFS's own Mesa 26.2 Venus fails). DXVK (D3D9-11) stays blocked on geometry shaders.
- 2026-12-19: Path B D3D12: an x86-64 Windows D3D12 test renders on the M5 through Wine 11.23 (x86, under FEX) → Wine's
  d3d12 (vkd3d) → winevulkan → FEX thunk → Venus → KosmicKrisp. vkd3d-proton (what games are usually tested with) needs
  transform feedback and DXVK needs geometry shaders; KosmicKrisp has neither, so these two Metal gaps now decide how far
  Path B gets. Guest disk is 40 GB (qemu from Homebrew installed for qemu-img).
- 2026-12-19: Owner chose to publish: repo cinnamonwastaken/medium is public under the MIT license (`LICENSE`;
  upstream licenses in `THIRD_PARTY.md`). Source only, no runtime binaries; RUNTIME_GITHUB_REPO stays empty.
  Commits use the GitHub noreply address.
- 2026-12-19: Path B, vkd3d-proton: a local patch (`research/vm-venus/vkd3d-proton-3.2-kosmickrisp.patch`, not for
  upstream; vkd3d-proton's AGENTS.md forbids agent contact with upstream) makes stream output and single-texel
  alignment optional. vkd3d-proton then renders on KosmicKrisp through Venus, but only at feature level 11_1: FL 12_0
  needs sparse residency, which KosmicKrisp lacks. First Path B numbers (`bench/micro/run-vm.sh`, two runs): Venus adds
  ~30 µs to the fastest Vulkan submit (min 107 → ~137 µs, medians equal); no CPU tax from the VM; FEX matches native on
  ALU code and reaches 0.68-0.83× on scalar memory traffic (TSO emulation).
