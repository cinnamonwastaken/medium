# CLAUDE.md: Rosetta-free Windows game engine for Apple Silicon

Name: **Medium**. Status: Mac app runs games through Rosetta; separate Windows edition in `windows/` (2026-12-24).
Hard rules, architecture and hardware floor below are about the Mac edition only; the Windows edition is described in `windows/README.md`.

## Goal

Run x86/x86-64 Windows games on Apple Silicon Macs at the highest frame rate
possible, **without Rosetta 2 and without any Apple x86-only component**.
Apple's general Rosetta support ends after macOS 27, so everything we ship
must be arm64-only.

## Hard rules (never break these)

1. **No Rosetta in what we ship.** Every Mach-O we ship is arm64-only. Exception (owner's decision
   2026-12-20): the Rosetta fallback backend downloads an x86-64 Wine at runtime and runs it with
   Rosetta 2; nothing x86-64 is shipped in the app except Wine's patched display driver for that backend
   (`Resources/rosetta/winemac.so`, owner's decision 2026-12-21, the only entry in ci/check-arm64.sh's allowlist). Elsewhere: CI fails if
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
android/      companion app (Kotlin, Compose; run.sh = Gradle), PROTOCOL.md; built by ci/build-android.sh
              also plays Windows games on the phone: Windows.kt (engine), Here.kt (games), GameTouch.kt/GameGlass.kt (touch), org/winehq/wine (Wine's
              Java side); the engine comes from ci/build-android-engine.sh and is packed inside the APK
windows/      Medium for Windows (C#, Avalonia): Medium/ the app, Tests/, docs/; built by ci/build-windows.sh
docs/open/    the page behind a shared link (static, plain HTML and JavaScript)
build/        output of ci/build-app.sh (Medium.app) and the packages in dist/, not checked in
```

Build and test the launcher: `ci/build-app.sh` (release, arm64, ad-hoc signed, runs
`ci/check-arm64.sh`), `cd launcher && SENTRY_BUILD_XCFRAMEWORK=1 swift test`. The launcher is a SwiftPM SwiftUI app
(macOS 26 SDK floor in Package.swift, LSMinimumSystemVersion 27.0 in the bundle). The UI is Medium's
own, art-first look on one page without a sidebar (see the log, 2026-12-22), typeface Bricolage Grotesque via `Font.ui`. German and English: German texts are the keys in the
code (`L("…")` where a String is needed), English sits in `launcher/Resources/en.lproj`; `ci/check-strings.py`
(run by build-app.sh) fails on a missing translation. `ci/build-dmg.sh` makes the DMG for sharing.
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
  upstream licenses in `CREDITS.md`). Source only, no runtime binaries; RUNTIME_GITHUB_REPO stays empty.
  Commits use the GitHub noreply address.
- 2026-12-19: Path B, vkd3d-proton: a local patch (`research/vm-venus/vkd3d-proton-3.2-kosmickrisp.patch`, not for
  upstream; vkd3d-proton's AGENTS.md forbids agent contact with upstream) makes stream output and single-texel
  alignment optional. vkd3d-proton then renders on KosmicKrisp through Venus, but only at feature level 11_1: FL 12_0
  needs sparse residency, which KosmicKrisp lacks. First Path B numbers (`bench/micro/run-vm.sh`, two runs): Venus adds
  ~30 µs to the fastest Vulkan submit (min 107 → ~137 µs, medians equal); no CPU tax from the VM; FEX matches native on
  ALU code and reaches 0.68-0.83× on scalar memory traffic (TSO emulation).
- 2026-12-20: Medium runs games through the VM (owner's choice: "Auf VM umbauen"; display "gleich richtig", Steam for
  Windows in the VM, disk grows on demand). `vm/medium-vm` boots the VM with libkrun and shows the virtio-gpu scanout
  in an AppKit window, Mac keyboard/pointer go in as virtio-input (replaces krunkit). libkrun patch: with a Venus-only
  virglrenderer, context-0 fences failed (guest hung on every 2D flip) and 2D scanouts read back empty; now fences
  signal at once and scanouts are read from guest memory. Guest desktop: weston (pixman) + Xwayland via seatd,
  kmscon masked. Wine notepad and a D3D12 swap chain show in the window. The app sets the VM up on the first
  "Spielen" (Fedora image, `vm/guest/setup.sh` over SSH), shares the Bottles folder via virtio-fs (/mnt/bottles),
  installs Steam for Windows when a Steam game needs it, and starts games with `medium-wine`. D3D9-11 use wined3d's
  Vulkan renderer in the VM (DXVK still blocked). Host tools still come from Homebrew/build/ (gvproxy, qemu-img,
  vulkan-loader, firmware); bundling them into the runtime package is open. No sound in the VM yet.
- 2026-12-20: VM Wine switched from Fedora's x86-64 Wine to Debian 13's classic multiarch Wine 10.0 (wine64 +
  wine32:i386) as FEX's RootFS (/opt/x86deb, built by vm/guest/setup.sh with debootstrap). Reason, verified in the
  guest: FEX 2604 cannot run Wine's new WoW64 mode (32-bit code in a 64-bit process; FEX log: "Trying to execute
  32-bit syscall from a 64-bit process", "We don't support modifying FS selector in 64bit mode"), and Fedora builds
  x86-64 Wine only that way, so no 32-bit program started (SteamSetup.exe, Steam.exe) and wineboot looped on a
  missing wine-common file. With Debian's Wine a 64-bit bottle gets a full syswow64 (835 files) in ~7-17 s and
  SteamSetup installs Steam. The cleaner long-term route is arm64 Wine with FEX's WoW64/ARM64EC DLLs (Asahi's
  design); Fedora ships neither. Steam client start inside the VM is not verified yet.
- 2026-12-20: VM Wine is now WineHQ wine-stable 11.0 (classic multiarch, /opt/x86deb/opt/wine-stable, host link
  /opt/wine-stable). Findings on the way: without Wine's fonts (Debian's fonts-wine is only a Recommends) Steam's
  steamwebhelper overflowed its stack in DirectWrite font fallback; Wine 10's vkd3d-shader could not compile ANGLE's
  D3D11 shaders (black Steam window); `apt-get autoremove` after purging Debian Wine removed the X libraries Wine only
  dlopens (libXcomposite & co.), so setup.sh installs them explicitly for both arches and never autoremoves.
- 2026-12-20: D3D10/11 in the VM: KosmicKrisp has no geometryShader, fillModeNonSolid or VK_EXT_transform_feedback, so
  wined3d and DXVK offered no feature level ≥ 10 (UE5 game: "A D3D11-compatible GPU ... is required"). Medium's own
  Vulkan layer `vm/guest/medium-vk-compat` (enabled by MEDIUM_VK_COMPAT=1 in medium-wine) reports the three and keeps
  them from the driver: pipelines with a geometry stage or transform-feedback shaders fail creation (DXVK skips those
  draws), wireframe becomes solid, xfb commands are no-ops. DXVK 2.6.2 (built from source in the VM by setup.sh; 2.7
  needs VK_KHR_pipeline_library, which Venus lacks) then reaches D3D11 FL 11_1 and presents. medium-wine puts DXVK
  into every bottle on first use (`medium-dxvk`, stamp <prefix>/.medium-dxvk). Medium sends the layer source along
  with setup.sh (VMLayout.guestSetupInput). Setup version 4.
- 2026-12-20: Games can be downloaded without the Steam client with DepotDownloader (SteamRE, GPL-2.0, built from
  source with dotnet as an arm64 macOS binary, QR sign-in with the user's own account). The test game (a UE 5.8 title from Steam)
  calls SteamAPI_RestartAppIfNecessary: without a running Steam client it quits and opens steam://rungameid, so it
  needs Steam for Windows running and signed in. Steam's web UI in the VM is unreliable: the first start after a fresh
  state usually shows the sign-in, later starts loop restarting the GPU process (its GL info stays null, i.e. it hangs
  in init). Suspected cause (unverified): the Wine lock cycle of athei/mach9 issue 297 (stack profiler suspends a thread
  inside dlopen; FEX makes loads slow). Not worked around with steam_appid.txt on purpose (it bypasses the game's
  Steam requirement).
- 2026-12-20: Medium patches Wine 11.0's ntdll (`patches/wine/0001-...`: builtin unix libraries are dlopen'ed and
  dlclose'd outside virtual_mutex, with server signals blocked). setup.sh pins WineHQ 11.0.0.0~trixie-1 and builds
  ntdll.so from the matching source inside the x86 root (~6 min under FEX, once per patch set). Measured in the VM:
  Steam's web helper GPU process now finishes init (ANGLE on D3D11/DXVK, GPU info filled in; before: null and
  restarted every ~20 s). It restarted in 2 of 7 starts, both the first start of a test batch. Steam's UI still only
  connects to the client in about 1 of 4 starts: the page renderer's main thread sits in a sync wait, the navigation
  never commits and no WebUITransport websocket appears. Unchanged with full FEX TSO emulation (vector, memcpy,
  half-barrier, split locks) and with CEF's GPU disabled. Cause still open; Steam is restarted until it shows.
  With the GPU process working, Steam's window stayed black: Chromium composits from its GPU process into the
  browser's window, and Wine's X11 driver puts that Vulkan surface in a 1x1 offscreen parent (read back from the
  guest framebuffer with a DRM dumb-buffer dump; xwd shows black for both). Medium therefore starts Steam in the
  VM with `-cef-disable-gpu -cef-disable-gpu-compositing` (SteamLocal.vmClientArguments); the sign-in then renders.
- 2026-12-20: VM stability. The guest clock fell ~8 h behind while the Mac was idle (chrony only slewed); Steam then
  failed every certificate check (console_log "error flags 0x1"), showed "Something went wrong" and an empty window.
  Medium now sets the guest clock from the Mac's on every VM start and launch and after the Mac wakes
  (`medium-clock`), and chrony steps on any offset > 1 s. Steam in the VM starts through `medium-steam`, which
  restarts the client (max 4 times, 180 s each) when its web UI does not connect, never while a game of the
  bottle runs. Setup version 6. With the clock fixed, Steam downloaded the test game (1 GB) and
  `-applaunch` reached Steam's cloud-save prompt.
- 2026-12-20: Owner's decision: "If the VM approach isn't working, just rely on Rosetta", overriding hard rule 1 for a
  fallback backend. The VM ran the test game (renders through DXVK, menu shown) but too slowly: its game
  thread sat at 98 % of one core under FEX. Medium now prefers a Rosetta backend when installed
  (`RosettaRuntime`, Laufzeit → Rosetta, toggle back to the VM): Gcenx's wine-staging 11.23 x86-64 build plus DXMT
  v0.81 (3Shain) as Wine's builtin d3d11/dxgi/d3d10core, downloaded from the upstream releases with pinned SHA-256
  into ~/Library/Application Support/Medium/Rosetta (third-party binaries, not redistributed by us). Steam's UI was
  black there for the same reason as in the VM (Chromium's GPU process draws into another process's window); Steam's
  -cef-* switches do not reach the helper, so Medium replaces bin/cef/cef.win64/steamwebhelper.exe with its own
  stand-in (`rosetta/steamwebhelper`, built with llvm-mingw by ci/build-app.sh) that starts the original
  (steamwebhelper_real.exe) with `--disable-gpu --disable-gpu-compositing --in-process-gpu`, and starts Steam with
  -noverifyfiles. `--single-process` also drew but crashed a renderer. Steam's UI connected on the first start
  under Rosetta (38 s). A bottle can be used by both backends (Wine 11.23 updates the prefix; per-backend DLL
  overrides come from the environment, not the registry).
- 2026-12-21: Rosetta stability. Wine's crash dialog is off in every bottle (`HKCU\Software\Wine\WineDbg
  ShowCrashDialog=0`, once per bottle, stamp <prefix>/.medium-rosetta): with it on, a crashing process sat in winedbg
  and Steam's main loop stalled ("froze"); tested with a crashing exe (ends after 1 s instead of hanging). Medium once
  took an older build of its steamwebhelper stand-in for Steam's helper and moved it over the original (1085 helper
  processes); the stand-in is now told apart by size and refuses to start itself. Wine output of a bottle goes to
  Logs/Rosetta-<bottle>.log.
- 2026-12-21: DXMT under Rosetta needs `macdrv_functions` from Wine's mac driver, which Gcenx's build does not export
  ("Failed to create metal view", then a crash). `rosetta/winemac/build.sh` builds an x86-64 winemac.so from WineHQ
  11.23 + staging's no-flicker patch (the only staging change to winemac.drv) + Medium's export patch, ~1 min. Wine 11
  changed the window data (rects where DXMT expects views; a client view exists only while GL/Vulkan draws), so the
  export hands DXMT a copy in the old layout with the window's content view. RosettaRuntime installs the driver
  (original kept as .orig). Result: the test game renders under Rosetta (D3D11 FL 11_0 via DXMT, opening
  notice shown), whole process ~70 % of one core at that screen. Not in the app bundle (x86-64 Mach-O, rule 1):
  development builds take it from build/rosetta. Owner's decision (same day): ship it in the app
  (Resources/rosetta/winemac.so, allowlisted in ci/check-arm64.sh). Verified by the owner: Play in Medium works. Separately, some Steam
  process under Rosetta crashes now and then at start (page fault, same code offset each time; with the crash dialog
  off Steam sometimes stays at its loading spinner); not yet found.
- 2026-12-21: UI round (owner's answers). Start page "Übersicht" (sidebar, opens on launch, full width next to the
  sidebar): last game played as tall cinematic key art with Play, then poster shelves (library, installed through
  Steam, most played; Steam's 600×900 library art) and summary tiles that only show non-empty numbers. Game pages
  take their colour from the key art (ArtPalette: most vivid hue bin, clamped for white text) for the Play capsule,
  the info strip and a glow in the window backdrop; system accent where the art is grey. New round buttons: "Auf
  Steam" (store, news, hub, achievements, guides, discussions) and "Mehr" (game folder, last log, Steam's file check
  `steam://validate`, uninstall through `steam://uninstall` after a confirmation; Steam asks again and keeps saves).
  Info strip adds "Läuft mit" (backend + DXMT/DXVK/vkd3d; D3D11 counts when a game loads D3D11 and D3D12) and
  "Erfolge" (ISteamUserStats/GetPlayerAchievements, needs public game details). Newer Steam games keep their art
  under hashed CDN paths (plain URLs answer 404); SteamArt resolves them through IStoreBrowseService/GetItems.
- 2026-12-22: Medium speaks English next to German (system language, or Settings → General; other languages get
  English). Steam texts follow. Settings window (⌘,) now has General, Games (defaults for new games, energy saving on
  battery), Runtime (Rosetta or VM), Steam and Storage; a gear on the start page opens it.
- 2026-12-22: Per-game settings had no effect under Rosetta (the launch ignored the profile). Frame cap, MetalFX, HUD and
  Retina are now passed on, and the game sheet shows only what the active backend reads. DXMT's names come from the v0.81
  binaries: `DXMT_CONFIG=d3d11.preferredMaxFrameRate=<n>` and `DXMT_METALFX_SPATIAL_SWAPCHAIN=1`; the
  `DXMT_FRAME_RATE` used before does not exist. Steam games inherit the environment from the Steam client, so changes
  count when the launch starts Steam. Not yet tried in a running game.
- 2026-12-22: Art is decoded at display size off the main thread, tint and blur too; lookups for a whole row go to Steam
  in one request and are kept for a week (Caches/app.medium.launcher/Art). Install folders are scanned off the main
  thread. Not measured.
- 2026-12-22: Owner wants to share Medium with friends (M2) as a DMG, without Terminal steps. The welcome screen installs
  Rosetta 2 (after the user agrees to Apple's licence), Wine and DXMT with one button. The VM is hidden where its host
  programs are missing. The DMG is signed ad hoc: the development certificate names the owner's email address; binaries
  are stripped because debug symbols name home folder paths. Not notarized, so the first start needs "Open Anyway".
  Installing Rosetta 2 this way and running on another Mac are untested.
- 2026-12-22: Owner chose five features (Game Mode, controller support, smoothness check, auto-fix, collections and
  covers); save backups, menu bar launcher and play history were offered and not chosen. All on the Rosetta path:
  - Smoothness: Medium's winemac.so (patch 0003) records when each Metal frame reached the screen while
    <bottle>/.medium-frames exists; the game page shows average, slowest 1 %, stutters, a curve, and which settings ran
    smoother (two minutes per setting at least). macOS's own HUD log (MTL_HUD_LOG_ENABLED) printed nothing in tests.
    Tested with a small D3D11 program through Wine and DXMT (60 Hz recorded as 16.67 ms), not yet with a game.
  - Controllers: rosetta/xinput (Windows DLLs, in front of Wine's xinput1_3/1_4) remaps buttons per game from
    C:\medium\controllers\<exe>.map; XInput games only. Tested in 32 and 64 bit with a stand-in, not with a real controller.
  - Game Mode: LoaderPatch adds the games category and LSSupportsGameMode to the Info.plist inside Wine's loader and
    renews its ad-hoc signature. The loader runs; whether macOS then turns Game Mode on is unverified.
  - Auto-fix: LogDoctor reads the last log (WINEDEBUG=-all,err+module names missing DLLs) and offers a fix, e.g. Steam's
    own Visual C++ installers in the bottle. Tested on log texts, the fixes themselves not in a real bottle.
  - Collections are hand-picked or by rule (Medium's and Steam's data only, so no "short games"); covers are copied to
    Medium/Covers.
- 2026-12-22: Owner wants a fancier, less macOS-like app. One window, always dark, on the art of the chosen game: compact
  sidebar with coloured icons and the last games, games as Cover Flow with discs (or a list), settings as tiles inside the
  window (rare options under "Mehr Optionen"), lots of motion (off with Reduce Motion). This replaces the plain sidebar
  symbols, the separate settings window and the summary tiles. After seeing it: no coloured boxes on the start page,
  numbers live in Settings → Statistics; typeface Bricolage Grotesque (OFL, shipped in Resources/Fonts).
- 2026-12-22: Smoothness of the app itself. The covers are a Core Animation view (`CoverStage.swift`): one finished picture
  per cover, order and tilt computed from the distance to the middle, small previews of all covers so none is empty.
  SwiftUI's version stacked covers by the selection, which ran ahead of the scrolling, and drew see-through cases. Steam's
  list is built only when it changes; before, every passing cover rebuilt 322 entries and the menu bar. Dropped frames on
  the M5 at 60 Hz, scripted input, one run each: arrow keys on the Steam page 11-13 % before, 2-5 % after; swipes there 12 % before,
  0.6 % after; page switches 13 % before, about 1 % after. Only the main thread is measured, not the GPU; 120 Hz and M2 untested.
- 2026-12-22: Big Picture (⇧⌘B, start page, or a controller's menu button): covers full screen through GameController or
  the keyboard. Seen in a window only; full screen, real controllers and the Steam Controller (expected to act as a
  keyboard) are untested.
- 2026-12-22: Downloads: progress is read from the manifests and log of Steam in the bottle; finished games join the library by
  themselves. Stop ends the game, not Steam. Game output goes to the bottle's log.
- 2026-12-22: Launching. Steam cold start to game process took 8, 9, 9, 11, 18 s, with Steam already running 1 s (n=1). So
  "Steam bereithalten" can start Steam with Medium (off by default: the account shows as online). After an install Wine
  runs once (first run 5.99 s, later 0.83 s, n=1). When Steam's UI does not connect within 60 s while a game waits, Steam
  is restarted once. msync would need our own Wine build with more x86-64 files (rule 1): not done.
- 2026-12-22: The frame cap goes through a file, `DXMT_CONFIG_FILE=C:\medium\dxmt.conf`, written before each launch, so it also
  reaches games of a Steam that already runs (test program at 60 Hz: 355 frames in 5 s without, 209 with a cap of 30).
  MetalFX and the HUD still need a Steam restart. Replaces the `DXMT_CONFIG` variable.
- 2026-12-22: Game Mode: patching the loader's Info.plist alone did nothing. Wine's loader now also sits in a `Wine.app`
  bundle; gamepolicyd then finds it as a game with LSSupportsGameMode. Not yet seen switching on with a real game.
- 2026-12-22: The steamwebhelper stand-in adds `--disable-stack-profiler`: the crash offset matches Chromium's stack
  copying (disassembly only, unconfirmed).
- 2026-12-22: Owner's round "one page": the sidebar is gone. Home holds everything (Cover Flow, then shelves for downloads,
  picks, library, stores); a slim bar on top has Back, Home, search, downloads, Big Picture, settings. Esc and ⌘[ go
  back, WASD acts as the arrow keys except while typing, ⌘F searches games, settings and Steam's store. Settings are
  plain rows with hairlines in five sections (no tiles, no coloured icons). A game's disc flies back from its page to
  the covers (`DiscHandover`). This replaces the sidebar and the settings tiles decided earlier the same day.
- 2026-12-22: Welcome screen asks for taste (genres, liked games, company, pace, mood, input); Medium picks games from
  Steam's store data with it. Answers stay on the Mac and can be changed in Settings.
- 2026-12-22: Epic Games, GOG and itch.io (owner's wish; widens "no extra online data sources"). Only itch.io has an
  official key. Epic and GOG use the addresses their own clients use, without an official programme, so they can stop
  working. Sign-in on the store's own page in a web view with no stored data; tokens in the Keychain. Written from the
  formats, no code taken from GPL launchers. Epic and GOG sign-in pages load; sign-ins, downloads and game starts are untested (they
  need real accounts).
- 2026-12-22: Trackpad mode (off by default): winemac patch 0004 reads `C:\medium\trackpad\<exe>.conf`, also while the
  game runs. Two fingers turn the camera (right mouse button held only while the game shows a pointer), pinch zooms,
  three fingers drag with the middle button, keys act as mouse buttons. Medium suggests a layout from the game's store
  text. Tested with a small Windows program and made-up trackpad events in a Wine of its own; not yet with real fingers
  in a real game, and three-finger drags may collide with macOS's own gestures.
- 2026-12-22: Owner feedback: Back and Home stand with the other icons on the right (beside the window's own buttons they
  looked misaligned). The disc is fixed to its case: it tilts with it and slides in completely, no fading.
- 2026-12-23: Owner's round. New: Steam's shop, wishlist with sale notices, friends and achievements inside Medium; a "Will it
  run?" rating (own sessions first, then Steam's reports without Windows, anti-cheat, DirectX); more "For you" rows by taste tags;
  automatic tuning (on by default: tries one lower frame cap per session, keeps the most even one). Buying happens on Steam's own
  page. Not tried with a real account or a real purchase; tuning is tested on made-up sessions only.
- 2026-12-23: Look. Settings show one topic at a time with a list on the left. Choices: five case styles, background (game
  picture, blurred, colours, black), moving background, numbers on the home page, sounds, trackpad feedback. Discs carry
  only the game's art, no name or logo. (The greeting and the numbers on the home page went again the same day, see below.)
  The opening is only the word "Medium" with a sound, no disc.
- 2026-12-23: Sounds are CC0 recordings (`launcher/Resources/Sounds`, sources in CREDITS.md), chosen by measurement, not by ear.
- 2026-12-23: Medium's own full screen on displays with a camera strip (macOS's leaves that strip black). Seen on the M5's
  display. Page changes only fade the background now; whether the stutter is gone was not measured.
- 2026-12-23: Owner's next round. New: play time reminder, "Pick for me" (dice next to Play), accent colour, arrange Home, disc
  styles. Home is the games alone: bigger covers, 44 pt title, one button that says Play, Install or Buy; no greeting, no
  numbers. Icons are Phosphor's thin lines (MIT, `launcher/Resources/Icons`), white, black on white panels; filled only for
  play, stop and a switched-on star or heart. "Runs natively on the Mac" shows a check mark, not Apple's logo.
- 2026-12-23: Arrow keys and WASD go to whatever lies in the pressed direction (`KeyCursor.swift`; `.keyStop()` marks a control,
  `.keyRow()` a shelf). A white panel slides under the chosen control and its text turns black; white buttons and covers grow
  instead. No white outlines (owner: "they feel weird"). The mouse takes the panel away.
- 2026-12-23: Home stays alive in its own view behind other pages (`KeptHome.swift`), the menu bar no longer rebuilds on page
  changes. Main thread, M5, 60 Hz, scripted, two runs each, longest pause before → after: going back 83/89 → 72/87 ms, second
  time 81/85 → 81/64, opening 44/53 → 46/43, shop 66/50 → 82/66. So no clear gain; scrolling, arrow keys and rest drop next to
  nothing. The pause left is SwiftUI building a page. Tried and dropped, no gain: a view per page, removing the old page at
  once, waking the disc later.
- 2026-12-23: Owner's next round. No sounds for the disc any more, only the opening has one. The opening plays at every start; Home is built
  behind it and the covers stand at the last game at once instead of swiping there. The setup can be seen again from its first page, name included.
- 2026-12-23: Friends and unlocked achievements never worked with the QR sign-in: `ISteamUser` and `ISteamUserStats` take only a developer key
  (400 "key is missing"). With the sign-in Medium now asks `IFriendsListService/GetFriendsList`, `IPlayerService/GetPlayerLinkDetails` and
  `IPlayerService/GetUserAchievements`; if Steam refuses the token, once more with one from steamcommunity.com (memory only). Formats from
  SteamDatabase's protobufs, tested on made-up answers, not yet with a real account.
- 2026-12-23: Big Picture reaches all of Medium: a bar with every place on the left, clear of the camera; LB/RB switch places everywhere, B goes back
  (also out of sheets), Y opens the game's page. No on-screen keyboard, so searching still needs a real one. Not tried with a real controller.
- 2026-12-23: Settings → Accessibility: text size (up to 1.32), bold text, more contrast, less motion (`Accessible.swift`; use `\.lessMotion`
  and `QuietStyle()` instead of SwiftUI's own). Your Taste shows one line per question and opens it on a click. Disc types show as pictures.
  In full screen the bar's words stand on the left: the notch is in the middle. Rows that scroll sideways fade out at the sides. The disc comes back from the right and slides in behind its cover.
- 2026-12-23: Junior (name proposed by Claude, owner has not objected): a mode for children, set up by a parent with a PIN (kept as a salted hash in
  `Medium/junior.json`). Home is sorted by subject (guessed from the tags players give on Steam), every game shows its age rating (Steam's own, German board first where
  the US one is missing) as Medium's own seal, not the boards' protected logos. Games above the age or without a rating stay visible but locked; a parent unlocks them for
  hours, a day or for good. Limits per day, bedtime, play time per game (`playtime.json`). It guards Medium only: Steam, browsers and other apps stay open, and the app says so.
  Ending a real game at the limit is untested.
- 2026-12-23: New: a friend's profile with shared games and an achievement comparison, patch notes and news on game pages, a launch animation, "What fits today?" with friends,
  a yearly review as a picture (hours are Steam's totals, not this year's), storage helper for games untouched for 60 days. Tried with made-up friends, not with a real account.
  Notes to yourself were offered and rejected.
- 2026-12-23: Pop-ups take the blurred colours of the art behind the window (`SheetSurface`), no flat black (owner). List rows light up as a rounded panel, without
  hairlines; their pictures are Steam's 460 × 215 header, the 231 × 87 one was cut at the sides.
- 2026-12-23: Speed, M5, 60 Hz, scripted, release build. Going back to the shop: 24 dropped frames before, 12-13 after (one run before, two after): its shelves are now built one after another.
  Memory after five game pages: 578 MB before, 438 after (one run each): the picture caches follow the window's size and are emptied while a game runs. At rest 0.00 s of CPU in 4 s.
  Opening a game (4-7 dropped frames) and going back Home (5-12) are not better than before.
- 2026-12-23: Owner named the mode for children **Medium Mini** (was "Junior"); code, `junior.json` and the settings page id keep the old word.
- 2026-12-23: Automatic features (Settings → Performance, `Model/PlayCare.swift`): lower frame limit when the Mac is hot, MetalFX tried and kept only if own sessions ran smoother, downloads
  pause while playing, one safe repair after a crash at start, settings per screen, new tuning after a worse update, controller and trackpad noticed. winemac patch 0005 reads `C:\medium\limit\<exe>`
  every second; a D3D11 test program went 120 → 30 → 120 fps while running. Heat, repair, update watch and controllers are not tried with a real game.
- 2026-12-23: Quick menu over the game (⌥⌘G, or View + Menu held on a controller) with Pause: SIGSTOP/SIGCONT on the game's processes; Medium wakes frozen ones at its start and end. Not tried with a real game.
- 2026-12-23: Shop has three parts: Discover, Currently Free (Steam, Epic, GOG, itch.io; public answers, no account) and a price search over Steam and GOG that shows the cheaper store. Epic's and itch.io's
  searches are not open to other programs. GOG giveaways are assumed to show as price 0 in its catalogue (unverified). Claiming happens on the store's page.
- 2026-12-23: Mods per game (`Model/Mods.swift`): Medium keeps its own copy, replaced files come back when a mod goes. No mod that brings its own d3d/dxgi (clashes with DXMT). Tested on made-up folders only.
- 2026-12-23: Menu bar pop-up (owner's wish, was rejected earlier): play, pause, downloads, free games; can be switched off. With it Medium stays open after its window closes.
- 2026-12-23: Test copies (`MEDIUM_QUIET`) never touch the Keychain: each rebuild made macOS ask the owner for the password.
- 2026-12-23: Couch mode (`Views/CouchMode.swift`): connecting a controller opens Big Picture by itself (switch in Settings → Controllers); the first time with a welcome, stick calibration and a short
  introduction. The calibration (`Model/PadTune.swift`, one per controller name) also reaches games: rosetta/xinput reads `C:\medium\controllers\sticks.cal`, tested in Wine with a stand-in (drift gone, full reach
  kept), not with a real controller. On a TV that also plays sound, Medium moves there and takes its sound when the Mac's own speakers were chosen; untested.
- 2026-12-23: Play together: a friend's shared game offers an invitation through Steam's chat (`IFriendMessagesService/SendMessage`; if Steam refuses, the text is copied and the chat opens), and "Join" where Steam
  names a lobby. Not tried with a real account; the lobby field of the newer friends answer is a guess.
- 2026-12-23: Price history: lowest price ever from CheapShark's open archive (US dollars, all shops; only the game's Steam number is sent), compared as a share of the regular price.
- 2026-12-23: On wide windows the shop's tabs could not be clicked: a filling picture sticks out of its clipped frame and still takes clicks. Filling pictures now carry `.allowsHitTesting(false)`; check new pages
  at 1470 × 843 too, not only at 1240 × 800.
- 2026-12-23: Currently Free is sorted by store, with large pictures in each store's own shape. Speed, M5, 60 Hz, 28 scripted page changes per version, dropped frames before → after: opening the shop 36 → 19, opening a
  game 53 → 34, going Home 19 → 11, back from a game 22 → 21 (no gain); shop scrolling 11/10 → 0/0 (two runs each). Memory unchanged.
- 2026-12-23: Arrow keys and controller: up and down keep their column, a page starts with something chosen and going back finds the same game again, a resting mouse no longer lights things up (`.onPointer` instead of `.onHover`).
- 2026-12-23: Controller mode after a test on a projector. Button presses needed macOS's key window and did nothing without one, so the shop was dead: they now go to Medium's front window (`PadInput.front`).
  Big Picture always uses Medium's own full screen: macOS's is a desktop of its own that Steam's windows moved away from. Medium comes back in front when a window of Steam's takes over, and the Home or Menu button brings it back.
  Medium takes the Home button from macOS (Apple Games); while a game is in front the macOS setting decides, linked in Settings → Controllers. Store pages open inside Medium with a pointer on the left stick (`PadPointer`).
  "Jump back in" goes from the last played game backwards, X marks favourites. Tested with simulated presses, not with a real controller or a projector.
- 2026-12-23: Installing in controller mode without Steam's dialog: Medium closes Steam, writes `appmanifest_<id>.acf` (StateFlags 1026) and starts Steam silently; if Steam does not take it within two minutes, the file goes and Steam's
  dialog opens. **Not tried with a real Steam**; the folder name is made from the game's name, not from Steam's records.
- 2026-12-23: Frames. M5, 60 Hz, scripted, release build. The game page's picture is made of plain layers now; as one SwiftUI texture each step of its fade was drawn anew and the page waited up to 90 ms for the graphics chip.
  Its parts below the header come one after another, and Medium builds the page once unseen while nobody touches the Mac (`Views/Rehearsal.swift`). Opening a game from the shop dropped 5/16 frames before (two runs) and 1 after (one run). Before the
  layers all page changes together dropped 144 before, 109 after (one run each lost part of Big Picture). The complete comparison of the final version is open: the screen was locked.
- 2026-12-23: SwiftUI can draw in the middle of a change to `Navigation`, before the value is set, and then never hears of it. In 5 of 9 tries Back was missing on a game's page, or the library stood where the game should be; 0 of 9 now. `turn` raises `steps` last,
  every property reads it. Change pages only through `turn`/`move`.
- 2026-12-23: Launch. Steam's own start is what takes the time (8-18 s cold, about 1 s when it runs), so Medium starts it quietly when a game's page is open for a second (Big Picture: 1.5 s on a game). Settings → Steam: never, on a game's page (new default), with Medium.
  Not while saving energy; unused, it closes after 15 minutes or with Medium. Games without Steam: Wine is kept awake for ten minutes, a program then starts in 0.26 s instead of 0.86 s (`cmd /c exit`, median of six), at about 90 MB. The store's sign-in runs beside the
  preparation. No gain: switching off winemenubuilder. Wine part tested in a bottle of its own; the head start with the real Steam is not tried.
- 2026-12-24: Steam for Windows used to stay open after Medium closed. Quitting Medium now closes it (Settings → Steam, on by default; also a button there, in the menu bar pop-up and the menu), asks first while a game runs or something installs,
  and ends what does not close by itself after a while. With the menu bar icon on, closing the window only closes Steam. Tested with a stand-in for Steam, not with the real one. `applicationShouldTerminate` answers `.terminateCancel` and terminates again once
  Steam is gone: `.terminateLater` stops the main actor's tasks and hung.
- 2026-12-24: Checklist round (four read-only reviewers, then fixes). Controller: no text field keeps the buttons any more (the shop's search did), B goes back one step inside pop-ups, the last white button steps back when something else is chosen, calibration survives a
  dropout. Launch: quoted arguments, GOG's working folder, same program names told apart. Mods: replaced files survive a game update. New: collections filled in one list, price targets, a message when a chosen friend starts to play, Steam's information for games from other stores (only with an equal name).
  Texts say "Windows support" instead of "runtime". The blurred background calms white art. Big Picture's covers follow the real height; they were cut off when a window got smaller.
- 2026-12-24: Test copies of Medium need a home without `Rosetta`: a scripted press on Play started real Wine in one.
- 2026-12-24: Frames, M5, 60 Hz, scripted, release build, 462e48e against this version, two runs each, alternating: opening a game from the shop dropped 17+6 and 5+8 before, 3+1 and 2+2 now. All 21 page changes together 92 and 58 before, 36 and 63 now, so no clear gain;
  going back (shop, covers) varies from 3 to 19 in both. No numbers for real games, 120 Hz or M2.
- 2026-12-24: Medium for Windows (owner's wish): a separate, shareable program without translation, in `windows/`. C# on .NET 10 with Avalonia, no XAML, because it can be built into one exe on the Mac; Swift and SwiftUI have no
  usable window toolkit on Windows. Shares look, icons and typeface with the Mac edition, no code. Finds games of Steam, Epic, GOG and itch.io from their local files, own programs too; Steam sign-in by QR code, tokens encrypted with DPAPI. Not carried over: friends, Medium Mini,
  mods, collections, price history. `ci/build-windows.sh` runs 50 tests, checks the exe and writes `build/dist/Medium-Windows.zip`. The arm64-only rule does not apply to it: it is not a Mach-O and runs on Windows only.
- 2026-12-24: The Windows edition has **not run on real Windows**. In Wine it starts with processor drawing (`MEDIUM_SOFTWARE=1`); with the graphics chip Avalonia's window hangs there, also an empty one without Medium's code. Open list: `windows/docs/status.md`.
- 2026-12-24: The Windows docs keep Mermaid diagrams and `> [!WARNING]` blocks (owner's wish); keep them current when the code changes, above all `windows/docs/status.md`.
- 2026-12-24: Owner's decision before publishing: sign-in, library and downloads of Epic Games, GOG and itch.io are out of the Mac app (they used the stores' own client keys without an official
  programme). Medium has no account connection besides Steam. Currently Free and the price search stay: public answers, no account, no key. The Windows edition never had these sign-ins; it only finds installed games.
- 2026-12-24: Everything Medium uses or learned from stands in `CREDITS.md`; `ci/credits-page.py` turns it into the page in both packages. New parts go in there first. `PRIVACY.md` covers the Mac edition.
- 2026-12-24: Epic's, GOG's and itch.io's addresses are out of both editions (unofficial, no permission for commercial use). Free games and prices of Epic and GOG come
  from CheapShark, which allows it, in dollars and without end dates; itch.io is gone from the shop. This replaces the entry above on Currently Free. Steam's terms don't clearly allow commercial use:
  before money is earned with Medium, Valve has to agree in writing. CheapShark's one condition is that people reach deals through its links: the price part has such a link, keep it.
  `ci/banner.py` draws the pictures in `docs/` itself: no game art, no logos in the repository.
- 2026-12-24: Medium for Windows 1.0.1, first run on a real Windows PC (Windows 11, RTX 3060 Ti, 74 Hz). Covers 38-42 fps before, 75 after: Avalonia's 28 MB limit for pictures on the graphics chip was too small (MaxGpuResourceSizeBytes). Home shows only games (owner's wish): free games and recommendations are in the Shop. Numbers: `windows/docs/status.md`.
- 2026-12-24: Windows edition, pages move (owner's wish; replaces "pages only fade" there): places slide in the order of the bar, a game's page rises and sinks, and the start waits until the new page is built. The disc has a shiny side and turns over on its way (`Sheet.Disc`).
- 2026-12-24: Windows edition gets what is practical there from the Mac: introduction and taste, "For You", "What fits today?", collections, statistics, storage helper, lowest price ever (CheapShark, with its link). Left out: friends, Medium Mini, mods, "Will it run", yearly review, price search; quick menu and pause because of anti-cheat.
- 2026-12-24: Windows edition, performance mode (`Core/Boost.cs`): priority one step up for the game and one down for Medium, never for games with anti-cheat; the power plan only on wish and always given back; Steam is started early, never slowed down. No numbers claimed: the gain is not measured yet.
- 2026-12-24: Windows edition 1.0.2 (owner's wishes): on Home the name turns over letter by letter with the covers, the white button stands below its middle, and Medium Mini's age seal stands left of it (the one number allowed there). Library, Shop and Wishlist are prepared unseen after the start, because building them made the first change of pages stutter. Fixed: with the mouse over Home the covers lay in front and took the clicks meant for Play and the dice.
- 2026-12-24: Library on the Mac: a fourth look, "Cards" (wide pictures as in the shop, in even rows), is the default for people who never chose one; the switch now has words (Cards, Cases, Posters, List).
  The library shows everything the user has, installed or not, with "Installed" as a filter.
- 2026-12-24: Steam's first start (reported from an M2 Air: "Failed to load steamui.dll", then a black window that closes by itself). Cause, reproduced in a fresh bottle without internet: Steam's installer brings only a
  starter, and `-noverifyfiles` skips the very check that makes it download the client. Medium now passes that switch only once the client is complete (`RosettaRuntime.clientComplete`). The black window was Steam's own
  helper, shown until Medium swapped it and restarted Steam. Now Steam fetches its files first with `-forcesteamupdate -exitsteam -silent` and leaves without a window (`fetchClient`), then Medium's stand-in goes in,
  then Steam starts. Waiting updates (`package/steam_client_win64`) go in the same way. Tested in throwaway bottles against packages served from this Mac: both starters (May 2024 and today's) install and
  exit without a window; the first download from Valve's own servers and an M2 are not tried.
- 2026-12-24: Home (owner's wish): the game's name drifts along with the covers and stays within its own line (`PassingTitle`); the age stands as Medium's coloured seal left of the main button, as the dice does on the right,
  also without Medium Mini, and only where a rating is known. A click tells how and why. Name and button share one middle.
- 2026-12-24: Companion app for Android (owner's wish), `android/`, for both editions: library with covers and discs, remote start, shop, wishlist with sale alerts, friends, achievements, downloads, controller.
  Everything about the account comes from the paired Medium, so the phone has no Steam sign-in. Pairing by QR code with the phone's own camera; commands over TCP, the controller over UDP, all AES-GCM (`android/PROTOCOL.md`,
  same test numbers in all three test suites). Medium listens only while a phone is paired or a code is shown. targetSdk 36 on purpose: 37 needs a permission for the local network.
- 2026-12-24: The phone in games. Mac: rosetta/xinput reads `C:\medium\controllers\phone.state` (shared memory); tried with a Windows test program in Wine, not with a real game. Windows: only through the ViGEmBus driver if the user
  installed it (owner's decision; Medium links to it, never downloads it), written after its public header, **never run against the driver**. Second way: the phone as a Bluetooth gamepad (`Hid.kt`), untested, emulators have no Bluetooth.
  Only an emulator so far, no real phone; delay over Wi-Fi is not measured.
- 2026-12-24: The game's name turns letter by letter on the Mac too, as on Windows (owner liked that more; replaces the drifting name); the age turns like a number, the old one leaves before the new one comes, on both.
- 2026-12-24: Owner: Mac and Windows stay in step; every round changes and builds both (`ci/build-dmg.sh`, `ci/build-windows.sh`), and the Android app when it is touched.
- 2026-12-24: Steam moved the achievements' pictures (old address: 404); all editions use `shared.fastly.steamstatic.com/community_assets/images/apps/` now.
- 2026-12-25: First try on a real phone (Nothing Phone (3)): its camera does not open `medium://` links, it only copies them. The Android app therefore has "Paste code" (0.1.1). A scanner inside the app would need a camera permission and a library.
- 2026-12-25: Mac, 32-bit games (Portal 2) and some others crashed at the start under Rosetta: Rosetta sometimes misses the switch between 32 and 64 bit in Wine's `wow64cpu.dll`. winemac patch 0006 repeats it; Medium ships that DLL
  (a Windows file, no Mach-O) and puts it into Wine. Test program: good starts 8 of 25 before, 25 of 25 after; Portal 2 8 of 8, ULTRAKILL 4 of 4. LogDoctor now also reads the exit code from Steam's log.
- 2026-12-25: Windows games run **on the Android phone itself** (owner's wish). Wine 12.0-rc3 for Android with FEX as its ARM64EC/WoW64 emulator and DXVK 3.2.1 on the phone's own Vulkan driver; all built from source by `ci/build-android-engine.sh`
  (so far only its packing step has been run as a script). No Steam on the phone: a game that needs a running Steam does not start there, and Medium does not get around that. No D3D12, no OpenGL checked, no TLS (no gnutls), no controller in these games yet.
- 2026-12-25: Android's rules that shaped it: only programs from the app's own library folder may start (hence `libwine.so` and `useLegacyPackaging`), libraries may be loaded from the data folder. The engine travels as `engine.pack` (225 MB) and is unpacked on the
  first Play; Windows' folder links to it instead of copying a gigabyte. First Play on the Nothing Phone (3) took about 30 and 45 s until the picture (two runs).
- 2026-12-25: Own parts for Wine on Android (`patches/wine/0002`): Vulkan surfaces, frames paced at the screen's own rate (120 Hz, 120.0 fps with a test program), a sound driver on AAudio, mouse and key input from Medium's touch controls. Keys go to the window in
  front, mouse input to the desktop window; naming neither or the wrong one loses the input.
- 2026-12-25: Games get onto the phone from a folder (Android's picker) or from the paired computer ("Put on this phone", `files`/`file` in PROTOCOL.md, on a connection of its own). Medium only hands out the game's own folder, never Downloads, a home folder or a drive.
  Tried through the cable with a test server: 284 MB in about 10 s, every file the same. Over Wi-Fi and from the Windows edition not tried.
- 2026-12-25: Owner cancelled Sentry and automatic measuring, tuning and repairing on the phone.
- 2026-12-25: Bug sweep over all three editions (three read-only reviewers, owner's wish), findings fixed: Mac: a game that ends at once is noticed, the phone counts as a controller, a window comes back onto a screen that exists; Windows: Home centred in tall windows,
  Play off the window's own thread and only once, dialogs that scroll; list in `windows/docs/status.md`.
- 2026-12-25: Android 0.3.0, new look: a floating bar instead of a black one, Phosphor icons, covers with a centred disc. The disc stuttered because its frames alternated between 8.3 and 16.7 ms (358 and 504 of 864); it now follows the frame clock: 871 of 871 at 16.7 ms
  at rest, 8.3 ms while touched. The Nothing Phone (3) goes down to 60 Hz about a second after the last touch; ten ways of asking for 120 Hz changed nothing. Page changes there: 0 to 2 missed frames.
- 2026-12-25: Mac, dropped frames, M5, 60 Hz, scripted, one run each, published version against this one: 19 before, 31 now, within the noise seen between equal builds; memory 542 and 586 MB. So no gain. Tried and dropped: building the library's cards row by row (8 against 10, three
  rounds each). Closing a game still pauses for 50 to 107 ms; the time goes to SwiftUI rebuilding the page.
- 2026-12-25: One version number and one release for all editions from 1.0.3 on (Android keeps its own, 0.3.0). Wine's source stands beside the files in the release, for the Mac's driver (11.23) and for the phone (12.0-rc3).
- 2026-12-25: Prices in the user's own country (owner's wish; not on Android): Steam's real price there, Epic's and GOG's dollars from CheapShark turned into that money with the ECB's daily rate and marked ≈. The country comes from the system and can
  be changed in Settings. Ages keep the system's country. `Model/PriceRegion.swift`, `windows/Medium/Core/Region.cs`.
- 2026-12-25: Two more bug sweeps (owner's wish: Haiku searches, Sonnet sorts and fixes, Opus checks). What changed for good: a game's programs never include those of another game inside its folder (`otherPrograms(than:)`); a file that cannot be read is
  copied aside before anything is written over it (`Paths.keepCopy`); automatic tuning ignores rounds played on battery and never tries a limit below 75 % of the best average; the heat guard stays at 55 or more unless the Mac's state is critical.
- 2026-12-25: Medium Mini counts every second (rounds under a minute were free before), asks for the PIN while a game is still starting, and gives no games to the phone while times are limited: the phone counts none.
- 2026-12-25: Long choices on the Mac are `MenuChoice`, no stock pop-up buttons.
- 2026-12-25: `research/v8-fast-sync`: a prototype of faster waiting between threads for Wine under Rosetta, measured with own test programs only. Not in the app: it needs x86-64 ntdll and wineserver, which hard rule 1 forbids. Owner's decision open.
- 2026-12-25: iPhone and iPad app begun in `ios/`, paused.
- 2026-12-26: The Android app signs in to Steam itself and downloads own games onto the phone (owner's wish; replaces "the phone has no Steam sign-in" and "No Steam on the phone" for the library, not for running Steam).
  Own small client in `Cm.kt` (messages over a web socket), `Depot.kt` (packages, pieces, resume, update) and `Unpack.kt` (LZMA, Zstandard), no library. Sign-in through a link that Steam's own app opens. Games that insist
  on a running Steam still do not start; no emulator, no `steam_appid.txt`. Tried without an account: 65 MB in about 3 s on the Nothing Phone (3), broken pieces are repaired. Not tried with a real account yet.
- 2026-12-26: Android 0.4.0: the bar is a solid shelf from edge to edge in the art's colour (owner's choice of four drafts; a translucent floating bar was rejected); settings page; dice, news, lowest price, games shared with a friend, numbers and storage from the Mac.
- 2026-12-26: Mac: `installDriver` during a first install must not ask for the version file, which is written last (`fresh: true`).
- 2026-12-25: Mac, pictures on layers (`Views/SharedPixels.swift`): covers, discs and large art lie in IOSurface memory, which the window server reads directly; an ordinary picture is copied first. 40 covers in a test: 330 MB before, 163 after. Whole app after 22 scripted
  page changes, M5, 60 Hz, three passes each, in turns: 585-621 MB before, 527-559 after; dropped frames 71, 35, 80 before and 21, 18, 61 after; time on the main thread unchanged.
- 2026-12-25: While a page changes the window cannot be dragged for 0.9 s (`FullScreen.hold`): macOS worked out the drag area view by view. Closing a game ten times, four passes each in turns: 50, 41, 50, 67 dropped frames before, 13, 19, 23, 22 after.
- 2026-12-25: Frame limits end with Medium and with the game: before, a lowered limit stayed when Medium was quit during a game, and games started in Steam's own window took over the last game's limit. Not tried with a real game.
- 2026-12-25: A game cannot be removed while it runs or starts; a start that was given up can no longer go on beside a new one.
- 2026-12-26: Medium 1.0.4 (Mac, Windows) and 0.5.0 (Android) update themselves (owner's wish): one look a day at `medium-update.json` of the newest GitHub release (`ci/release-info.sh` writes it, upload it with every release under
  exactly that name), then a question, download, size and SHA-256, swap. Nothing about the person goes along, nothing installs without a press, a failed swap puts the old version back. The checksum proves the file arrived whole, not who made it: trust
  rests on https and the GitHub account. Versions before that have to be updated by hand once.
- 2026-12-26: Phone engine (`patches/wine/0003`): the screen's fences travel with the frames (GPU-heavy test scene 81.3 → 83.4 fps, two rounds each, Nothing Phone (3)). Waiting between threads without the wineserver, from `research/v8-fast-sync`, is in it but
  **off** (`MEDIUM_SYNC=1` turns it on). With it, own 64-bit test programs, before the last corrections: 10,000 hand-overs by event 842 → 379 ms, 200 frames of 48 jobs 441 → 47.7 ms. After closing holes found in a review, 8 stress runs in a row passed, but an earlier one
  stood still and the cause is unknown. Not tried with real games. Planned only, not built: a SurfaceView for full-screen games, FEX's disk cache.
- 2026-12-26: Released: Mac and Windows 1.0.4, Android 0.5.0. A release goes up as a draft first, so that no Medium finds it half complete.
- 2026-12-26: Openings (owner's wish): the word alone, in three ways that take turns; still no disc and only one sound. The introduction cannot be passed over by accident any more: each page takes "next" only after 0.6 s, leaving it asks first. Small animations end by
  themselves and are off with less motion. `Motion` rules: transforms and opacity only.
- 2026-12-26: An update of a game on the phone leaves files alone that the game itself changed; "Check the files" still looks at everything. An update that broke off has to be finished before the game starts.
- 2026-12-26: Android 0.5.1: Steam's app refuses the sign-in link when it is opened on the same phone (it wants the code scanned by a camera; seen by the owner). The phone now signs in with account name and password (`BeginAuthSessionViaCredentials`, RSA with Steam's key,
  password not kept), then a yes in Steam's app or a code. The real Steam answered a made-up name with "wrong password"; a real account is not tried yet.
- 2026-12-26: That sign-in works with a real account (tried by the owner).
- 2026-12-26: Medium 1.1.0 (Mac, Windows): own case designs for all games or one, themes, own background, settings for the shelf. A design is a short code (`M1-…`), the same in `CaseDesign.swift` and `windows/Medium/Core/Design.cs`: change both together,
  and never reuse a word for something else, or shared codes break. Each case draws its own reflection now, hidden by the case in front; before, reflections shone through each other.
- 2026-12-26: `changelog.json` is the only list of what is new (owner's wish: always current). Both apps show it as "What's New", `ci/changelog.py` writes `CHANGELOG.md` and stops a build whose version has no entry, `ci/release-info.sh` takes the update's notes from it.
- 2026-12-26: Released: Mac and Windows 1.1.0, Android 0.5.1. Tests: 157 (Mac), 168 (Windows). Not tried: 1.0.4 updating itself to 1.1.0, and 1.1.0 on a real Windows PC.
- 2026-12-26: DirectX 12 on the phone (owner's wish), Android 0.6.0: vkd3d-proton 3.2 beside DXVK in the engine, for 64-bit and 32-bit games, built by `ci/build-android-engine.sh`. `patches/vkd3d-proton/0001` lets it go on without transform feedback and single-texel alignment.
  Nearly everything else it insists on DXVK 3.2.1 insists on too (maintenance5/6, robustness2, null descriptors), and DXVK runs on the Nothing Phone (3). Left to see there: the number of descriptors and push descriptors. If the driver lacks something,
  Medium names it instead of only saying that the game ended (`Windows.missing12`). Seen in an emulator with a software driver of our own build: four test programs (64 and 32 bit, clearing and drawing with shaders) gave the right pixels; a picture
  in a window was not possible there. **Not run on a real phone.** This replaces "No D3D12" above. A release needs vkd3d-proton's source next to the APK (LGPL).
- 2026-12-26: Sharing between two people (owner's choice: "Share anything" and "Gift a case"; game night and nearby friends were offered and not chosen). A game, a collection, a look or a wrapped case travels as a text in any chat (`MEDIUM1-` + Base64 of raw
  DEFLATE of JSON), no server and no account. `Model/Parcel.swift` and `windows/Medium/Core/Parcel.cs` read the same text: change both together, both test suites hold codes made by the other edition. What arrives is a stranger's: limits on length and number, no
  links, nothing runs. Not offered while Medium Mini is on. Saved looks can be edited, updated, renamed and shared; a look from a friend never replaces an own one.
- 2026-12-26: What a friend sends comes as a wrapped disc (owner's wish), as a link or a `.medium` file (owner's choice; "straight to a Steam friend" not chosen). The link is `https://cinnamonwastaken.github.io/medium/open/#MEDIUM1-…`, the page lies in `docs/open/` and opens
  Medium through `medium://open/…`; what stands behind the `#` never reaches a server. The page is online since 2026-12-26 (GitHub Pages from `docs/`): every push to main changes it at once, so it has to go on reading old links. A code over 1,800 characters only goes as a file. Paper colour and movements are the same in `Views/DiscMail.swift`, `UI/DiscMail.cs` and `docs/open/open.js`.
- 2026-12-26: Friends on Windows (owner's wish; replaces "Left out: friends" of 2026-12-24): who is online, shared games, achievements side by side. Not tried with a real account.
- 2026-12-26: Steam's "Launching…" window stays hidden while Medium shows the start: on the Mac through the steamwebhelper stand-in, on Windows by its title in every language Steam brings along. Only that window; it comes back after 45 seconds. Tried in a throwaway prefix with a stand-in, not with the real Steam.
- 2026-12-26: Stickers on covers (owner's wish): 27 of our own in `stickers.json` (drawn by `ci/stickers.swift`, used by both editions) and own pictures; the Mac can cut out the subject, Windows cannot. Text per sticker `kind:x,y,size,turn`, read by `Model/Stickers.swift` and `windows/Medium/Core/Stickers.cs`:
  change both together, never reuse an id. They are not part of a design's code. "Customize" on every game's page leads to stickers, design and own cover (owner: it was too hidden in the menu).
- 2026-12-26: Released: Mac and Windows 1.2.0, Android 0.6.0 (DirectX 12, still not run on a real phone).
- 2026-12-26: Medium 1.3.0 (Mac, Windows), owner's wishes: the package has its disc exactly in the middle, no seal, no fold lines; the sender chooses paper, pattern, ribbon and stickers. "Share" is a button of its own on every game's page, no longer in More.
  The paper is a code (`W1-5B45D6-dots-bow`) in a parcel's `wrap`, its stickers in `on`; read in three places (`Model/Wrapping.swift`, `windows/Medium/Core/Wrapping.cs`, `docs/open/open.js`): change them together, never reuse a word. 1.2.0 skips both. `docs/open/stickers.json` is a copy, `ci/build-app.sh` compares it.
- 2026-12-26: Crash reports through Sentry in all three editions (owner's wish; replaces "cancelled Sentry" of 2026-12-25): off until the person says yes, crashes and errors only, no IP address, names, games or pictures. What is kept and what is cleaned
  stands in `CrashReports.swift`, `Reports.cs` and `Reports.kt`: change all three together. On the Mac Sentry's exception channel is taken away again right after the start: programs started from Medium inherit it, and a test program with faults of its own
  (as Wine has them) stood still with it (20,000 faults: 0.06 s without, no end with it). `SENTRY_BUILD_XCFRAMEWORK=1` before `swift build` and `swift test`. `ci/sentry-symbols.sh` uploads symbols after a release build; the organisation's name and keys stay out of the repository.
- 2026-12-26: Released: Mac and Windows 1.3.0, Android unchanged at 0.6.0. Tests: 166 (Mac), 180 (Windows). Put off by the owner: a look for updates at every opening with a notification, and a round on starting and running games.
- 2026-12-26: Released: Mac and Windows 1.4.0, Android 0.7.0. Tests: 167 (Mac), 187 (Windows). Test crashes reached Sentry from Mac and Windows (run on a Mac), not tried from Android. Sentry's own guess of the place (from the IP address) is removed by a rule in the projects.
- 2026-12-26: Medium 1.5.0 (Mac, Windows), owner's wishes: one editor over the whole window for design and stickers (`DesignView.swift`, `UI/Designer.cs`; the separate sticker pop-up is gone). Stickers may also stand on all cases at once (`commonStickers` / `CommonStickers`; a game's own ones win, a game's own design that brings a sticker
  too) and stay with a saved look (`lookStickers`); they are not part of a shared look. The sticker text is unchanged. Closing the editor or sharing asks first when something would be lost (`asksBeforeLeaving`, `Dialog.Loses`). The introduction asks about crash reports; passing that page over is a no.
- 2026-12-26: Games that Steam started itself show "Running": Windows reads Steam's notes in the registry every 4 seconds (`Launcher.Follow`), the Mac looks for programs in Steam's folder (`Model/MacGames.swift`). They hold nothing up (updates, performance mode): a small game may run all day. Not tried with a real Steam on Windows.
- 2026-12-27: Medium 1.6.0 (Mac, Windows), owner's wishes. Games on the Mac keep step with the display (winemac patch 0007; own D3D11 program, full screen, 60 Hz, one run each: jitter 7.50 ms before, 0.00 after, 746 frames drawn before, 306 after). Can be switched off per game. Not tried with a real game.
- 2026-12-27: Reports to Sentry have kinds, each with a yes of its own (`ReportKind`, `ReportChoice`), and a big pop-up says what is in them, where they lie and for how long. Everybody is asked once more after the update, also who said no to the shorter question of 1.4.0; new people meet the page in the introduction. What the pop-up says, what the code lets through (`strip`) and PRIVACY.md have to stay the same: change all of them together. Android still knows crashes only.
- 2026-12-27: Medium for Windows installs itself (`Core/Setup.cs`): `Medium-Setup.exe` is Medium.exe under another name. Reason: started from inside the zip, Windows unpacked the old exe again each time and updates were lost. One place (`%LOCALAPPDATA%\Programs\Medium`), updates swap the file there, an older loose exe (1.6.0 or later) hands over to it; 1.5.0 and older know nothing of it. The zip stays, older versions update from it. Tried in Wine: installing, a newer version while the old one runs, an old copy. Not on a real Windows PC, removing it neither.
- 2026-12-27: Launcher games. Windows finds Minecraft (Store package or old launcher) and HoYoPlay's games in the registry and starts the game's own program, because HoYoPlay's `--game=` only opens a tab; they count as games with anti-cheat, so the performance mode leaves them alone. The Mac lists programs of its own (`MacPrograms.swift`), Minecraft by itself. No Genshin on the Mac: its anti-cheat is made for Windows, and Medium does not get around that. Built from descriptions on the web, not tried with the real launchers.
- 2026-12-27: Games lent by a Steam family stand in the library (`IFamilyGroupsService`). Not tried with a real family.
- 2026-12-27: Released: Mac and Windows 1.6.0, Android unchanged at 0.7.0. Tests: 176 (Mac), 203 (Windows). The question about reports is serious and factual (owner's wish): white marks of Sentry and Medium with the film's six turning dots, no colored icons, no chatty sentences; "Don't Allow" and "Allow All" look the same (since 1.12.0 "Allow All" is white, owner's wish; "Don't Allow" stays as large and beside it). `ci/reports.sh` lists what came in lately.
- 2026-12-27: Medium 1.7.0 (Mac, Windows), owner's wishes ("Build all four"): reports hold more (free storage in rough steps, last steps, Medium's settings; Wine and DXMT on the Mac, graphics chip, driver, processor and memory on Windows). `reportKindsAsked2` / `ReportWords` ask everybody again; without that new yes (`reportMore` / `ReportMore`)
  nothing new goes along. A random number has a yes of its own and is deleted with a no; Sentry's own number for an installation never leaves (`strip`). Raise the number in those names whenever reports hold more again.
- 2026-12-27: Asked on the spot (`ReportDraft`, `ReportOffer`; `Draft`, `Trouble`): after a crash of Medium or a failed start that no yes covers, with everything in the report on show, one press for one report, the same thing at most once a day, not in Medium Mini. The Mac reads macOS's crash file (kind of error and places only), Windows keeps
  `crash.json`; crashes of Windows' own code leave none there. What the question shows is what is sent: tests in both suites compare them. Two alerts by email in Sentry: a new or returning error, and a frequent one (more than 10 an hour or more than 3 people a day). Not tried with a real crash.
- 2026-12-27: Settings → Privacy in both editions: the owner's view on data in their own voice, and all choices about reports (moved there from General). It must stay true: change it when something about data changes.
- 2026-12-27: Arrows beside the covers show only on the side the mouse is on, after a moment, and linger before they fade (`ArrowAt` / `CoverFlow.arrow`, same rule in both editions). Before, they blinked on the way to Play and at the screen's edges (owner's video from a real PC).
- 2026-12-27: Released: Mac and Windows 1.7.0, Android unchanged at 0.7.0. Tests: 179 (Mac), 208 (Windows). No tip or donation link (owner: not for profit).
- 2026-12-27: A report somebody writes has topic, game and words as its title in Sentry (`Reports.heading` / `Reports.Heading`), an entry of its own and no code trace. Before, it was called "Somebody reports a problem", and later ones on the same topic vanished in the first.
- 2026-12-27: Medium 1.8.0 (Mac, Windows; 1.7.1 was never published and is part of it), owner's wishes. Windows finds the games of Riot, Battle.net, Ubisoft Connect, EA app, Rockstar, Xbox, Amazon, Roblox, Wargaming and some with a launcher of their own (`Core/Launchers.cs`) and starts them through their launcher; the performance mode leaves all of them alone. Written from public descriptions, tested with a made-up registry, **not with the real launchers**. The Mac lists more games with a Mac program of their own (`MacPrograms.swift`).
- 2026-12-27: "Access denied" (Sentry, MEDIUM-WINDOWS-4): Windows itself refused a program added by hand; which one is unknown. Store programs now start by their name instead of their file; for others Medium offers administrator rights for that one program (`runas`, Windows asks each time). Medium itself never runs as administrator.
- 2026-12-27: Steam family on Windows: it was only asked for after Steam had returned games of one's own, and a refusal was final. Now it is asked for on its own and, if refused, with the tokens of Steam's shop and community. Not tried with a real family.
- 2026-12-27: Released: Mac and Windows 1.8.0, Android unchanged at 0.7.0. Tests: 180 (Mac), 222 (Windows).
- 2026-12-27: Medium 1.9.0 (Mac, Windows) and 0.8.0 (Android). Reports: one question in all three editions ("Allow All" / "Don't Allow" first, single kinds below, an example of what arrives). They hold more, so everybody is asked again: the number is 3 in all editions (`Words`, `ReportWords`, and its twin on the Mac), tests notice a new field without a new number.
  The flag in the top bar and Settings → Privacy report a problem with a topic; the introduction says that Medium is a beta. PRIVACY.md is the one full list.
- 2026-12-27: DirectX 12 on the real phone (Nothing Phone (3)): own 64-bit test programs clear, draw and present, feature level 11_1 (`patches/vkd3d-proton/0002`: go on without the GDeflate shader). 32-bit fails when reading back (0x8007000e), open. No real DirectX 12 game tried.
- 2026-12-27: Phone engine (`patches/wine/0004`): Wine's Android driver ended the whole app when the desktop process ended, so no message and no report about a failed game ever survived. Now a crash, early or late, says so and offers a report; damaged program files are noticed before Wine waits for them for ever. Tried with own test programs, not with a real game.
- 2026-12-27: Touch controls in phone games are an Xbox controller. Medium's own XInput (`rosetta/xinput` with `--phone`) reads `C:\medium\controllers\phone.state`, fed by touch or by a real controller. Seen in 64-bit and 32-bit test programs on the phone; a real Bluetooth controller, rumble and a real game are not tried.
- 2026-12-27: Android gets own collections, "For you" and "What fits today?" (same rules as `windows/Medium/Core/Taste.cs`). A home screen widget was built and dropped (owner's wish).
- 2026-12-27: Special thanks in Settings → Privacy (Android: Settings → Thanks and licences) and in the README: the same names in `SpecialThanks`, `SettingsPage.Privacy`, `thanks()` and README.md, change them together.
- 2026-12-27: OpenGL on the phone (Mindustry said "No matching GL pixel format available"; before, only DirectX and Vulkan worked there): Mesa 26.3.2's Zink as Windows' `opengl32.dll`, OpenGL 4.6 on the phone's Vulkan driver, built by `ci/build-android-engine.sh`, MIT. `patches/mesa/0001`: a present mode the
  surface has, and red-first colours (without them an endless loop, then empty pictures). Own 64-bit programs draw at 117 fps on the Nothing Phone (3), one of them asks for its window as SDL does. It is x86-64 and runs under FEX: Mesa does not build as ARM64EC yet. No upstream contact by an agent (Mesa's AGENTS.md).
- 2026-12-27: 32-bit OpenGL does not work on the phone, for the reason 32-bit DirectX 12 fails with 0x8007000e: Wine refuses graphics memory above 4 GB, and the Adreno driver has neither `VK_EXT_map_memory_placed` nor `VK_EXT_external_memory_host`. Open.
- 2026-12-27: Two apps with Wine inside may run at the same time on a phone (`patches/wine/0004`: the connection's name carries the app's user id); before, the second one crashed at its start. The in-game menu has "Report a problem", and a game that ends early without ever drawing asks for a report.
- 2026-12-27: Released: Mac and Windows 1.9.0, Android 0.8.0. Tests: 182 (Mac), 224 (Windows), 50 (Android). The source of vkd3d-proton and of the phone's Wine beside the release was packed anew with patches 0002 and 0004.
- 2026-12-27: Medium 1.10.0 (Mac, Windows). Steam's sign-in never renewed itself: `login.steampowered.com/jwt/ajaxrefresh` answers 403 without an `Origin` header (seen with made-up tokens), so about a day after signing in friends, wishlist, family games and new games stayed away without a word. Both editions send `Origin` and `Referer` now, with `jwt/finalizelogin` as a second way.
  On Windows every question to Steam's account goes through `SteamAccount.Asked`, which tries again with the sign-ins of Steam's shop and community; before, only the family did. Medium says when Steam does not answer. Not tried with a real account.
- 2026-12-27: Customize begins with the front of the case (owner's wish: an own cover was too hidden): own picture by choosing or dragging, back to the game's own at any time. On the Mac Steam games that are not installed can have one too (`steamCovers`).
- 2026-12-27: Messages about sales on Windows (`Core/Sales.cs`, `UI/Notice.cs`), off until switched on, every three hours while Medium is open and no game runs. Not seen on a real Windows PC.
- 2026-12-27: The disc covered the name of games without art on the Mac (its room hung on the art, not on the disc). Going back Home, the page that only had to fade built the whole library behind itself (`CatalogView.shown` keeps it as it was). A game's page and the saved suggestions are now built during the opening. Mac, M5, 60 Hz, scripted, release build, three runs each in turns, dropped frames before → after: 3.5 s after the opening 3, 4, 1 → 0, 0, 0; first way back 2, 4, 3 → 0, 1, 0;
  the next ways back the same within the noise, main thread there about 30 % less; the opening itself 7, 8, 7 → 10, 10, 9, while its word stands still. Windows edition, run on this Mac, nine starts each, first 1.5 s: 3 to 22 lost frames before, none after; the way back Home had nothing to fix. Not measured with a signed-in account, on an M2 or on real Windows.
- 2026-12-27: Released: Mac and Windows 1.10.0, Android unchanged at 0.8.0. Tests: 183 (Mac), 228 (Windows).
- 2026-12-28: Medium 1.11.0 (Mac, Windows) and 0.9.0 (Android), owner's wishes. Medium says it is made with AI before anybody starts: a page in the introduction that "Skip everything" does not pass over, once after the update for everybody else, on the phone a sheet; again under Settings → Privacy (Android: About Medium) and at the top of the README. The owner chose the text from four drafts;
  the same words stand in `LetterView.swift`, `Letter.cs`, `Letter.kt` and README.md: change them together. No Claude or Anthropic logo without Anthropic's written permission.
- 2026-12-28: Feedback goes the way of a report by hand (Sentry), one way only; who wants an answer writes on GitHub (Mac, Windows). An idea or praise carries only the words, the version and the system, never the random number (`isOpinion` / `Opinion` / `opinion`), so nobody is asked anew. In `changelog.json`, `"reported": true` marks what somebody's report led to; only where that is true.
- 2026-12-28: Updates are looked for at every start and once an hour (before: once a day, so a release after the day's look stayed unseen until the next day). The pop-up comes by itself; "Later" holds for a day and for that version only. Seen in test copies that thought they were old, on Mac, Windows (run on this Mac) and in an Android emulator. Versions up to 1.10.0 still look once a day.
- 2026-12-28: The update pop-up shows an icon, a title and one sentence per point instead of a block of text. They come from `changelog.json` through `news` in `medium-update.json` (`ci/changelog.py news`); the plain `notes` stay for 1.10.0 and older. `"phone": false` keeps a point away from the phone.
- 2026-12-28: Discord status (owner's wish), Mac and Windows: `Services/Discord.swift` and `Core/Discord.cs`, own small client for Discord's local socket, no library. **Hidden until `Discord.app` / `Discord.App` holds a number** from Discord's developer portal, which only the owner can create. Discord's papers say commands need approval and do not say whether a status does; they name no way to
  clear one either, so Medium closes the line when the game ends. Off by default, never in Medium Mini. Tested against a stand-in only. Before it is switched on: try it with the real Discord, and add it to PRIVACY.md, `windows/docs/privacy.md` and `changelog.json`.
- 2026-12-28: Released: Mac and Windows 1.11.0, Android 0.9.0. Tests: 187 (Mac), 231 (Windows).
- 2026-12-28: Medium 1.12.0 (Mac, Windows) and 0.10.0 (Android), owner's wishes. Blurred covers on the Mac: pictures too large for ordinary memory were asked for again without end when macOS refused shared memory, and two rows of covers emptied each other's store. Most likely the cause of what the owner saw; the log did not prove it. `CoverStageTests` fail on the old code.
- 2026-12-28: The settings have a search. The Mac's list stands in `SettingsSearch.swift` (a test finds a forgotten row), Windows reads its lines from the pages themselves (`SettingsPage.Index`), so new rows need nothing there except other words in `also`.
- 2026-12-28: Feedback window anew: three tiles (idea, praise, problem), one word per topic, a large field, one line on what goes along and the rest behind "Which ones?".
- 2026-12-28: Tracing with Sentry, own code only (`Timing.swift`, `Timing.cs`, `Timing.kt`): opening, starting a game, pages over 250 ms; words from a fixed list, never which game. A kind of its own (`speed`), so the question's number is 4 in all editions. Sentry's automatic tracing stays off. What leaves was read with a receiver on this Mac for the Mac and Windows editions, and in a test for Android; nothing has reached Sentry yet.
- 2026-12-28: Steam's Workshop inside Medium (owner's wish), Mac and Windows: `Model/Workshop.swift`, `Views/WorkshopViews.swift`, `Core/Workshop.cs`, `Pages/WorkshopDialog.cs`, same rules in both. `IPublishedFileService` with Medium's Steam sign-in; `Subscribe` and `Unsubscribe` are not in Valve's documents and may stop working. Steam downloads the
  items itself; comments, reports and uploads stay on Steam's page. Adults-only items are left out, nothing of it in Medium Mini. Shown only for games whose shop entry names a Workshop. Tests with made-up answers only, **never with a real account**.
- 2026-12-28: Small things (owner: "pick out the small things that could be adjusted"). Windows: the search's rules from the Mac (`Core/Finder.cs`, keep in step with `Model/Search.swift`), right click on games (`UI/GameMenu.cs`), the window's old place and screen, the display stays on during a game. Both: a message about a low controller battery, on in Windows,
  off on the Mac because macOS has to be asked for messages. Not tried with a real controller or a real Windows PC.
- 2026-12-28: The question about reports comes back every time what they may hold changes, also after "Allow All" (owner's wish, a test keeps it): raise `ReportKind.words`, `Reports.Words` and `Reports.kt`'s `Words` together. 1.12.0 has 4.
- 2026-12-28: Released: Mac and Windows 1.12.0, Android 0.10.0. Tests: 194 (Mac), 257 (Windows), 50 (Android).
- 2026-12-28: Medium 1.13.0 (Mac, Windows): a frame of Medium's around Steam's shop (`SteamShopSheet`, `Pages/ShopWindow.cs`), with the game and the steps Shop, Cart, Payment, Done. Steam's page is never styled, scripted or read: its Subscriber Agreement forbids unauthorized programs that control Steam's interface, and people's accounts would carry the risk (owner agreed to the
  frame instead of a restyled checkout). The steps come from the address alone (`ShopStep.swift`, `ShopStep.cs`: change both together, same test list); "Done" comes from Steam's list of owned games. New part on Windows: Microsoft's WebView2 (owner's yes), managed part and x64 loader only; without its engine the browser opens as before. The page there was never seen on a real Windows PC.
- 2026-12-28: Lists in pop-ups fade at an end only while something goes on there (`fadesAtEnds` on the Mac, `Scroller.InCard` on Windows). Round things in a round box: inner radius = outer radius minus the space between (owner's wish). macOS takes no wish for a sheet's corners, so `RoundSheet` cuts the sheet's window.
- 2026-12-28: Released: Mac and Windows 1.13.0, Android unchanged at 0.10.0. Tests: 195 (Mac), 276 (Windows).
- 2026-12-28: New app icon (owner's choice of five): a shiny disc on near-black whose hole is the play sign. Replaces the blue play triangle of 2026-12-18 in all editions, also as Medium's white mark. `ci/make-icon.py` writes every form of it (the disc is drawn by `ci/icon.swift`); change it there, never in one edition alone.
- 2026-12-28: Server on Discord (owner's wish), link `https://discord.gg/5yNquwsZMH` in the settings of all editions. GitHub's webhooks fill `announcements` (releases) and `changes` (every push to main: commit messages are read there). After each release run `ci/discord/updates.py go`: it fills mac-, windows- and android-updates and pings the role of the device.
- 2026-12-28: The server's bot is `ci/discord/bot.py`, connected all the time from the owner's Mac (LaunchAgent `app.medium.discord`, copy in `~/Library/Application Support/Medium Discord/`: copy the files there after a change, then `launchctl kickstart -k`). Fixed answers, levels, slash commands, moderation (`moderate.py`), the server's changelog. Its token lies in the Keychain and never in the repository. At rest no measurable processor time in 40 s, 30 MB. Moderation is tested against a pretend Discord only.
- 2026-12-28: A report's title also goes to a private Discord channel (Sentry's alert "Notify via Discord"), so the question's number is 5. Only reports with the tag `discord: yes` pass, which Medium sets with a yes to this question or for a report by hand: never take that filter away. The question has three choices (`ReportGroup`, `Facts`, `Group`) over the kinds that are stored, an arrow from Medium to Sentry instead of the turning dots, and the random number is no choice of its own any more.
- 2026-12-28: The 3D stickers are drawn by an own small ray tracer (`ci/discord/stickers`), the banner by `ci/banner3d.swift`. No meme templates from the web: those are other people's pictures.
- 2026-12-28: Released: Mac and Windows 1.14.0, Android 0.11.0. Tests: 196 (Mac), 276 (Windows).
- 2026-12-28: Medium 1.15.0 (Mac, Windows), owner's wishes: search and filters in the shop (price, order, kind, discount) and a page "For You". Rules in `Model/Offers.swift` and `Core/ShopSearch.cs`: change both together. CheapShark took up to 4.7 s for one question, so Steam's games show first and the others join; old results stay dimmed meanwhile, never an empty page (owner's wish). A choice that wraps over two lines gets no box behind it.
- 2026-12-28: The shop window starts signed in: Medium gets a short-lived token for Steam's shop with its own sign-in and sets it as a cookie for store. and checkout.steampowered.com only (`ShopSignIn.swift`, `ShopWeb.Carry`). It is still true that nothing on Steam's pages is styled, scripted or read. Testers had to sign in to PayPal every time, because the web engine ended with the window; on Windows it now runs on unseen until Medium closes. PayPal's session is not saved to disk on purpose. **Not tried with a real account or on a real Windows PC.**
- 2026-12-28: Settings → Help and "How Does Buying Work?" in the shop window (owner's wish: nobody, authorities included, should be confused about who sells). Descriptions of facts, not legal advice. Same words in `HelpViews.swift` and `Core/Help.cs`, a Windows test compares them; they have to stay true, change them when buying or sign-ins change.
- 2026-12-28: Released: Mac and Windows 1.15.0, Android unchanged at 0.11.0. Tests: 200 (Mac), 282 (Windows).
- 2026-12-28: Medium 1.15.1 (Mac, Windows): the shop window went dark at PayPal's "Authorize". PayPal opens an empty window and fills it afterwards; Windows loaded that empty address over the checkout, the Mac refused the window. Pages may open real windows now, up to four, lying above each other in the same frame (`ShopPage.pages`, `ShopWeb.above`); they close themselves or with Back. Tested on the Mac's real web engine with a stand-in for PayPal, on Windows only the rules. **Not tried with a real payment.**
- 2026-12-28: Discord server filled up: `sneak-peeks` (pictures only, without context, owner's wish), more channels and roles, soundboard, moving emojis. The eight colour roles stand above everything else (owner's wish); the bot can sort roles because its own role ServerSetup is at the top: leave it there.
- 2026-12-28: Released: Mac and Windows 1.15.1, Android unchanged at 0.11.0. Tests: 203 (Mac), 283 (Windows).
- 2026-12-28: Android 0.12.0: DXVK insisted on six features that ARM's Mali driver lacks (report from a Pixel 8a, Mali-G715, driver r54). `patches/dxvk/0001` makes them optional: BC textures are unpacked by the processor (2 to 8 times the memory; `src/util/util_bc.cpp`, BC6H and BC7 with Mesa's decoder), wireframes are drawn filled, one viewport, clip and cull distances do nothing. With a full driver nothing changes.
  Tested in the emulator with a software driver of our own that lacks the same: DirectX 9 and 11, 32 and 64 bit, textures equal up to rounding; 2048 x 2048 BC3 took 41 ms there instead of 3. **Not tried on a real Mali phone or with a real game.** DirectX 12 there is unchanged; a G720 with driver r44 stays unsupported.
- 2026-12-28: Keys and controllers belong to Medium while one of its windows lies over a phone game (`GameGlass.covered`): the delete key in the report window went to Windows. A report written over a game names it (Steam games only) and carries its last error lines, Mesa's too; the automatic ones do not carry Mesa's. The grey screen in Space Haven (OpenGL, reported from the same Pixel) is open.
- 2026-12-28: `"only": "android"` in `changelog.json` for news of the phone alone. An Android release of its own goes into the newest release: replace the APK and `medium-update.json`, change checksum and notes, and enter its number under `PHONE` in `ci/discord/updates.py`, or older posts are sent again under the new number.
- 2026-12-28: Released: Android 0.12.0, inside release 1.15.1; Mac and Windows unchanged.
- 2026-12-28: Android 0.13.0. Reports from the Pixel 8a: Ages of Conflict starts there with 0.12.0 (first real game on a Mali phone) but could not be controlled, Space Haven ends after about 28 s without a word. A game's first start therefore asks how to play (controller, mouse, keys), and a short tap beside a stick is a click. Tried with an own mouse-only program in the emulator: 1 of 3 such taps arrived before, 3 of 3 after. **Not tried with those games or on a real phone; why Space Haven ends is still open.**
- 2026-12-28: Window programs on the phone lost their error output: `patches/wine/0005` hands it on when the desktop starts a program. Reports now also hold Mesa's and Java's error lines, the automatic ones too (replaces the exception for Mesa above). `Reports.closes()` notes a game that Medium ends itself; before, Android's note about it was reported as a crash (MEDIUM-ANDROID-6).
- 2026-12-28: Sentry Session Replay on Android (owner's wish), Medium's own pages only: a kind of its own (`Replay`), off until allowed, the half minute before an error and one visit in ten. The question's number is 6 in all editions, so Mac and Windows ask again with their next version. Never loosen `maskAllText`/`maskAllImages`. What is drawn by hand needs `covered()`, a sheet with something secret `Sheet(hidden = true)`.
  The masks were looked at in the emulator, frame by frame, with the shortened release build too: names, pictures and typed text were covered, also while pages moved. Sentry names Compose up to 1.10 as supported and Medium uses 1.13: **look at the masks again after every update of Compose or Sentry**. No recording has reached Sentry yet.
- 2026-12-28: Released: Android 0.13.0, inside release 1.15.1; Mac and Windows unchanged. Tests: 203 (Mac), 283 (Windows).
- 2026-12-29: Medium 1.16.0 (Mac, Windows), owner's wishes. Settings are soft panels (owner's choice of five drafts): `SettingsCard` and `UI/Panels.cs`. Panels share both edges, side by side only at equal height; switches, values and arrows end at one line. Text that belongs to a page stands in a panel too, the explanation of a row in a line below that nothing scrolls behind. The question about reports has the same look; its arrow is as thick as Sentry's mark.
- 2026-12-29: Installers. Windows: `UI/SetupWindow.cs`; pin its size, without that it came up with a width of 0 in a test. Mac: opened from the disk image, Downloads or a translocated place, Medium offers to move into Applications (`InstallerView.swift`, `MoveIn`); it never replaces a newer version or another app, and takes the quarantine mark off its own installed copy, which the person has just allowed. The disk image's window is drawn by `ci/dmg/background.swift` and laid out by `ci/dmg/layout.py`: change both together and look at it in Finder, the plates have to sit under the names. The large disc comes from `ci/icon.swift`. Moving was tested with a stand-in, not from a download on another Mac.
- 2026-12-29: Sweep. Windows: "Don't Allow" left reports about speed on, now every kind goes off (a test keeps it); a game stayed marked as running after a crash of Steam; the shop stayed on placeholders after an error.
- 2026-12-29: Frames, M5, 60 Hz, on battery, scripted, release build, 1.15.1 against this version before its last small fix, two runs each in turns, 16 page changes and scrolls: 61 and 34 dropped before, 36 and 42 now, so no gain. About 19 of them fall together roughly 40 s after the start, whatever page is open, with little work on the main thread; cause unknown. Windows edition, run on this Mac: at most one late picture per page change.
- 2026-12-29: Released: Mac and Windows 1.16.0, Android unchanged at 0.13.0. Tests: 206 (Mac), 284 (Windows).
- 2026-12-29: Medium 1.17.0 (Mac, Windows), owner's wishes. Covers from the web for any game, also from other launchers: Steam's search first, then Wikipedia's page picture, only when somebody asks; what goes out is the name typed there. Rules in `Model/CoverSearch.swift` and `Core/CoverSearch.cs`: change both together, both tests hold the same made-up answers. The picture is copied for that person only, nothing of it is shared.
- 2026-12-29: Home has one main button whose words turn over (Play, Install, Buy, View on Steam); before, each cover brought a button of its own and they jumped (`MainButton`, `Wording`). Files dropped onto the window: a program is added, a `.medium` file is unwrapped, on Windows a picture becomes the cover of the open game. Dropping by hand is not tried.
- 2026-12-29: Released: Mac and Windows 1.17.0, Android unchanged at 0.13.0. Tests: 209 (Mac), 287 (Windows).
- 2026-12-29: Medium 1.17.1 (Mac hotfix; Windows only shares the number): the soft ends of Home's main button lay on its words and ate the icon and the "€", on every game since 1.17.0. A mask on an overlay is as wide as the words: it has to reach into the button's empty sides (negative padding on the mask, not on the content). The price stands above the button, which only says Buy.
  Owner's wish from now on: more quality control in the running app before a release, every changed control with its longest text, prices, both languages, at rest and in motion.
- 2026-12-29: Android 0.14.0, new look (owner's wish): `Panels.kt` holds the parts (Panel, Setting, slab, Nothing, Answers); use them for new pages, no loose pills. The ground is one calm gradient in the most vivid colour of the art (`hue`), no blurred picture any more. The bar is an island with four places and the controller as a round button of its own (owner's choice of five drafts; replaces the shelf from edge to edge).
  Settings have a search, a page for storage and one for numbers; the library can be sorted. Every page was looked at on a virtual phone, German and large letters on four of them; not on a real phone, and the window over a running game was not opened again after its background changed.
- 2026-12-29: Released: Mac and Windows 1.17.1, Android 0.14.0. Tests: 209 (Mac), 287 (Windows), 61 (Android). GitHub's release cards no longer go to `announcements` on Discord: the update channels have them.
- 2026-12-30: Medium 1.17.2 (Mac, Windows), owner's wishes: tabs on the Mac are complete from the first frame. The page grew while it came in, so the soft-edge mask hid title and buttons for about a quarter of a second: `.page` only slides and fades now, never scale a page that has a `softEdges` mask. The shop's first list is asked for 6 s after the start.
- 2026-12-30: Windows edition is trimmed (`PublishTrimmed`, `partial`): exe 50.8 → 25.7 MB. What is read by reflection (JSON, shortcuts through COM) needs the lines in `Medium.csproj`; a new library that uses reflection has to be tried in the published exe, tests do not notice. No gain in memory measured on either edition, nor in dropped frames on the Mac (M5, 60 Hz, two runs each: 192 before, 183 after, both together).
- 2026-12-30: Released: Mac and Windows 1.17.2, Android unchanged at 0.14.0. Tests: 209 (Mac), 289 (Windows).
- 2026-12-30: Medium 1.17.3 (Mac, Windows), owner's wishes. "Allow All" and "Don't Allow" did nothing when the introduction was watched again: both now save the answer at once and lead on. Press every button of a question in the running app before a release, also on the way through Settings; Android's were not pressed (owner's wish to leave it alone).
- 2026-12-30: Memory, Mac, M5, one scripted walk per version, 1.17.2 → 1.17.3, at the start / covers / library / shop / game / rest: 121/146/167/324/375/345 → 124/131/141/191/222/198 MB. macOS keeps a picture of every letter at every tilt, so Home's title turns in ten steps (`LetterTurn.tilt`; about 11,700 such pictures before, 560 now): keep new letter animations to few steps. Large pictures lie in memory once (`SharedPixels`). Dropped frames about the same.
- 2026-12-30: Memory, Windows edition **run on this Mac**, at rest: 804 → 537 MB with 120 games, 470 → 401 with three. Pictures load within one screen of what is seen and leave beyond 1.8 (`Held` in `UI/Kit.cs`), sized for the finest display; `UI/Sweeper.cs` gives unused graphics memory back; minimized for 20 s, large pictures go. Settings of .NET's memory clean-up brought nothing. Not measured on a real Windows PC.
- 2026-12-30: Released: Mac and Windows 1.17.3, Android unchanged at 0.14.0. Tests: 210 (Mac), 289 (Windows).
- 2026-12-30: Android, two DXVK versions: 3.2.1 as before, 2.6.2 only where the driver lacks `maintenance5`, `maintenance6` or `khrLoadStoreOpNone` and has all that 2.6.2 needs (MEDIUM-ANDROID-A: Adreno 810, driver 800.77). `android/gpu/gpu.c` asks the driver before each start, `Graphics.kt` chooses; its lists come from DXVK's sources, read them again when a version changes.
  A start that DXVK refused is remembered until the phone, the engine, Medium or the game changes, and Medium says that trying again won't help. Test copies can force a version: `MEDIUM_DXVK=2.6.2` in the file `env`. Rejected: changing 3.2.1 (its drawing code uses maintenance5 and 6 throughout) and shipping Turnip (experimental on the A8xx). Tested on a virtual phone whose driver lacks the three, **not on an Adreno 810 or with a real game.** 2.6.2 on the Nothing Phone (3) ignores clip planes, cause unknown, open.
- 2026-12-30: Android, graphics repaired, own test programs on the Nothing Phone (3) (Adreno 825, driver 800.78). 32-bit DirectX 9, 11 and 12 run there: `patches/wine/0006` moves the driver's memory below 4 GB with `mremap` (replaces the "Open" of 2026-12-27 for DirectX; 32-bit OpenGL not looked at again). DirectX 9 with 3.2.1 drew nothing, because Qualcomm's compiler refuses a copied specialization constant: `patches/dxvk/0002`.
  DirectX 12 goes on without maintenance5 and 6: `patches/vkd3d-proton/0003`, also tried on the virtual phone. No real game tried. A release needs Wine's and vkd3d-proton's source packed anew.
- 2026-12-30: Android 0.15.0, owner's wishes: settings for each game (`GameSettings.kt`): one line each, only what the engine really reads (each measured in a running program). "Fast" is only less precise x87 maths (own 32-bit test 43.6 → 24.0 ms); leaving out memory ordering gained at most 9 % in 64 bit and was dropped, games can crash with it. Explain only what is not plain (owner's wish), with room between text and buttons.
  The settings fit one screen, with pages for look and about (`Tile`, `Pick` in `Panels.kt`). A refused game can be tried anyway. Empty registry files after a power loss are written anew (`Windows.torn`), saves stay.
- 2026-12-30: A phone game that drew and ended within 30 seconds is reported by itself, without a question, but only for people who allowed reports (`Reports.settle` waits before the process ends). What reports hold is unchanged, so the number stays 6. Not seen arriving in Sentry.
- 2026-12-30: Android 0.16.0, videos in games: Wine's winegstreamer decodes H.264 and AAC through Android's MediaCodec (`patches/wine/0007`, decoders only; whole files through DirectShow or Media Foundation stay unsupported). It says it knows no Direct3D, so Unreal Engine takes frames from ordinary memory. DXVK 3.2.1 shares keyed mutexes without shared semaphores (`patches/dxvk/0003`); not in 32-bit programs, and not changed in 2.6.2.
- 2026-12-30: Android, controls (owner's wish, Android only): `patches/wine/0008` makes the app's controller a HID device (`bus_android.c`, same `phone.state` as Medium's XInput), seen by own test programs through XInput, DirectInput, raw input and Windows.Gaming.Input. In games without controller support `PadKeys.kt` turns a real controller into keys and mouse; `PadUse` reads the game's loaded libraries, and Medium offers keys or mouse once per game.
- 2026-12-30: The mouse on the phone: win32u collects movements until the driver asks for them (`MOUSEEVENTF_MOVE_NOCOALESCE`), so games only noticed them with the next click. Touch input names the desktop's message window, never the desktop window: otherwise the cursor never reaches the app. Medium draws the pointer itself. Plain (GDI) windows have to ask for memory the processor may write to; they were black on the virtual phone, on real phones unknown.
- 2026-12-30: Released: Android 0.16.0, inside release 1.17.3; Mac and Windows unchanged. Tried on a virtual phone with own programs only: no real phone, no real controller, no rumble. A game was seen decoding its video there, but not its picture.
- 2027-01-02: Medium 1.18.0 (Mac, Windows) and 0.17.0 (Android), owner's wishes: marks (Playing, Finished, Later), a card after playing, series in order, add-ons and demos, refund time left, "fits your life" and language filters, Almost Done, Second Chance. Same rules in all three: `Recap`, `Refund`, `Series`, `AlmostDone`, `SecondChance`, `Comfort` and the marks (`Marks.swift`, `Core/Library.cs`, `Marks.kt`): change them together.
  They stay on the device and are not part of reports. The refund line only repeats Steam's usual rule (14 days, 2 hours), Steam decides. "While you play" was offered and not chosen.
- 2027-01-02: Steam's own invitation window cannot appear over a game on the Mac, because the overlay is off under Wine. Medium's quick menu lists friends and sends the invitation through Steam's chat. **Not tried with a real account.**
- 2027-01-02: Mac shortcuts (`App/WindowKeys.swift`): ⌘Q is a global key only while a game is in front and asks first. winemac patch 0008 lets ⌘W, ⌘M and ⌘Q through in windows that are no game, 0009 saves the game's own next frame for the picture key (Pictures/Medium, no screen recording permission). Both were **not pressed inside a real game's window**.
  In Medium's own full screen the Dock and menu bar come back after ⌘M (`FullScreen.away`, `back`).
- 2027-01-02: Library bar on Mac and Windows: three words and one "Sort & Filter" menu; the full row of controls looked messy (owner). Android keeps its own.
- 2027-01-02: Known gaps: achievements that Steam reports later than about 3 s are missing from the card after playing, and the card does not show in Big Picture. Two Windows errors from reports are fixed in code only. Why some OpenGL games on Android end by themselves is still open.
- 2027-01-02: Released: Mac and Windows 1.18.0, Android 0.17.0. Tests: 230 (Mac), 323 (Windows), 87 (Android).
