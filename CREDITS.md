# Credits

Medium exists because many people give their work away. This page names all of it: what Medium contains, what it
downloads, what it is built with, and whose research it learned from. Licences were checked on
2026-12-24, most of them in the project's own repository.

Missing, or credited the wrong way? Please [open an issue](https://github.com/cinnamonwastaken/medium/issues); it gets fixed.

Medium's own code is under the MIT license ([`LICENSE`](LICENSE)). It is written with [Claude](https://claude.com), an AI by Anthropic; Medium is not affiliated with or endorsed by Anthropic.

## In both editions and the Android app

| Work | By | Used for | License |
|---|---|---|---|
| [Bricolage Grotesque](https://github.com/ateliertriay/bricolage) | Mathieu Triay and the Bricolage Grotesque Project Authors, © 2022 | the typeface, also in the stickers with words | OFL-1.1 |
| [Phosphor Icons](https://github.com/phosphor-icons/core) | Phosphor Icons, © 2023 | the icons, also in some of the stickers | MIT |
| [Start Sounds #2](https://opengameart.org/content/start-sounds-2) | Jesús Lastra (jalastram) | the opening sound, shortened | CC0 |

The Windows edition contains single weights cut from Bricolage Grotesque by `ci/windows-fonts.py`, renamed "Medium Text"
and "Medium Display". They stay under the OFL; its text lies beside the fonts.

## Medium for the Mac

### Inside the app

| Work | By | Used for | License |
|---|---|---|---|
| [Wine](https://gitlab.winehq.org/wine/wine) 11.23 | the Wine project authors, © 1993-2026 | `winemac.so`, Wine's Mac display driver, and `wow64cpu.dll`, its switch between 32-bit and 64-bit code | LGPL-2.1-or-later |
| [Wine Staging](https://github.com/wine-staging/wine-staging) | Ken Thomases (CodeWeavers) | "No Flicker" patch in that driver | LGPL-2.1-or-later |
| [llvm-mingw](https://github.com/mstorsjo/llvm-mingw), [LLVM](https://github.com/llvm/llvm-project), mingw-w64 | Martin Storsjö; the LLVM and mingw-w64 projects | compiler and start-up code of the small Windows helpers | ISC; Apache-2.0 with LLVM exceptions; ZPL-2.1 and others |

> [!IMPORTANT]
> `winemac.so` and `wow64cpu.dll` are the only parts of Medium.app built from Wine's source. The complete source is
> [wine-11.23.tar.xz](https://dl.winehq.org/wine/source/11.x/wine-11.23.tar.xz) plus the patches in
> [`rosetta/winemac/`](rosetta/winemac), which also lie inside the app with the build script and the licence text.
> Anyone can build a changed version and put it in its place.

### Downloaded on the user's click, from the makers' own pages

Medium doesn't pass these on.

| Work | By | Used for | License |
|---|---|---|---|
| [macOS Wine builds](https://github.com/Gcenx/macOS_Wine_builds) | Gcenx; Wine and Wine Staging authors | running Windows programs | LGPL-2.1-or-later |
| [DXMT](https://github.com/3Shain/dxmt) v0.81 | Feifan He, for CodeWeavers, © 2023-2026 | Direct3D 10/11 on Metal | LGPL-2.1-or-later |
| [Fedora Linux](https://fedoraproject.org), [Debian](https://www.debian.org), [WineHQ packages](https://www.winehq.org) | their communities | the optional Linux VM | many free licenses |
| [FEX-Emu](https://github.com/FEX-Emu/FEX) | Ryan Houdek and contributors | x86 emulation in the VM | MIT |
| [DXVK](https://github.com/doitsujin/dxvk) | Philip Rebohle, Joshua Ashton, Robin Kertels and contributors | Direct3D in the VM | Zlib |

### Used to build and research the Linux VM and the native path

| Work | By | License |
|---|---|---|
| [libkrun](https://github.com/libkrun/libkrun), [krunkit](https://github.com/libkrun/krunkit) (with code from Firecracker, rust-vmm and Cloud Hypervisor) | Sergio López, Red Hat and the authors in their `AUTHORS` files | Apache-2.0 |
| [virglrenderer](https://gitlab.freedesktop.org/virgl/virglrenderer), also [Sergio López's fork](https://gitlab.freedesktop.org/slp/virglrenderer) | the virglrenderer authors | MIT |
| [Mesa](https://gitlab.freedesktop.org/mesa/mesa) (KosmicKrisp, Venus; and Zink, OpenGL on Vulkan, inside the Android app, with the change in `patches/mesa`) | the Mesa authors, LunarG; Zink by Erik Faye-Lund, Mike Blumenkrantz and others | MIT and others |
| [MoltenVK](https://github.com/KhronosGroup/MoltenVK) | The Brenwill Workshop, Khronos Group | Apache-2.0 |
| [vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton) | Hans-Kristian Arntzen and the authors in its `AUTHORS` file; also inside the Android app (Direct3D 12 on Vulkan), with the two changes in `patches/vkd3d-proton` | LGPL-2.1-or-later |
| [Vulkan-Loader](https://github.com/KhronosGroup/Vulkan-Loader), [glslang](https://github.com/KhronosGroup/glslang) | Khronos Group, LunarG, Google and others | Apache-2.0; BSD-3-Clause and others |
| [gvisor-tap-vsock](https://github.com/containers/gvisor-tap-vsock) | Red Hat and contributors | Apache-2.0 |
| [QEMU](https://www.qemu.org) (`qemu-img` only) | the QEMU project | GPL-2.0 |
| [Meson](https://github.com/mesonbuild/meson) | Jussi Pakkanen and contributors | Apache-2.0 |

Patches in `patches/`, `rosetta/winemac/` and `research/vm-venus/` change these projects and stay under the license of the
project they change.

## Medium for Windows

Inside `Medium.exe`, unchanged from nuget.org. The full licence texts are in `Licenses.txt` in the ZIP.

| Work | By | Used for | License |
|---|---|---|---|
| [.NET](https://github.com/dotnet/runtime) 10 | .NET Foundation and contributors | runtime | MIT |
| [Avalonia](https://github.com/AvaloniaUI/Avalonia) 11.3 | AvaloniaUI OÜ and contributors | window and controls | MIT |
| [SkiaSharp](https://github.com/dotnet/SkiaSharp), HarfBuzzSharp | Xamarin, Microsoft and contributors | drawing | MIT |
| [Skia](https://skia.org) | Google and contributors | drawing | BSD-3-Clause |
| [HarfBuzz](https://github.com/harfbuzz/harfbuzz) | Google, Behdad Esfahbod and many others | text shaping | Old MIT |
| [ANGLE](https://github.com/google/angle) | The ANGLE Project Authors | access to the graphics chip | BSD-3-Clause |
| [QRCoder](https://github.com/Shane32/QRCoder) | Raffael Herrmann, © 2013-2025; Shane Krueger, © 2024-2025 | the codes for the Steam sign-in and for pairing a phone | MIT |
| [WebView2 SDK](https://aka.ms/webview) | Microsoft Corporation | Steam's shop inside Medium; the web engine itself comes with Windows | BSD-3-Clause |
| [Sentry](https://github.com/getsentry) for Cocoa, .NET and Android | Functional Software, Inc. (Sentry) and contributors | reports to the developer, only after you say yes. The Sentry name and mark belong to Functional Software, Inc.; Medium shows them only to name the service | MIT |
| [MicroCom](https://github.com/kekekeks/MicroCom) | Nikita Tsukanov, © 2021 | part of Avalonia | MIT |
| [Tmds.DBus](https://github.com/tmds/Tmds.DBus) | Tom Deseyn and others | part of Avalonia | MIT |

## Medium for Android

Inside `Medium-Android.apk`. The first two are unchanged from Google's and JetBrains' own packages, the others are built from their sources by
`ci/build-android-engine.sh` and make Windows games run on the phone. The licence texts are in the app under "Settings → Licences". The app's connection to Steam, its downloads and its unpacking
(LZMA, Zstandard) are Medium's own code, without a library.

| Work | By | Used for | License |
|---|---|---|---|
| [AndroidX and Jetpack Compose](https://github.com/androidx/androidx) | The Android Open Source Project | window, controls, drawing | Apache-2.0 |
| [Kotlin](https://github.com/JetBrains/kotlin), [kotlinx.coroutines](https://github.com/Kotlin/kotlinx.coroutines) | JetBrains s.r.o. and contributors | language and its library | Apache-2.0 |
| [Wine](https://gitlab.winehq.org/wine/wine) 12.0-rc3 | the Wine project authors, © 1993-2026 | Windows itself on the phone; Medium's changes are in `patches/wine/0002-…` to `0005-…`, among them a sound driver made from Wine's OSS driver, and Medium's own way of waiting between threads (first tried in [`research/v8-fast-sync`](research/v8-fast-sync)) | LGPL-2.1-or-later |
| [FEX-Emu](https://github.com/FEX-Emu/FEX) 2612.1 | Ryan Houdek and contributors | x86 programs on the phone's ARM processor | MIT, its parts under their own |
| [DXVK](https://github.com/doitsujin/dxvk) 3.2.1 and 2.6.2 | Philip Rebohle, Joshua Ashton, Robin Kertels and contributors | Direct3D 8 to 11 on Vulkan; with the change in `patches/dxvk`, whose decoder for two texture formats (BC6H, BC7) comes from Mesa (MIT) | Zlib |
| [FreeType](https://freetype.org) 2.14.1 | David Turner, Robert Wilhelm, Werner Lemberg and others | Wine's writing. Portions of this software are copyright © 2025 The FreeType Project (www.freetype.org). All rights reserved. | FTL |

## Whose research Medium learned from

No code of these projects is in Medium. Their public work explained how something behaves, and that deserves a name:

| Project | By | What Medium learned | License |
|---|---|---|---|
| [play-windows-steam-on-mac](https://github.com/ramiabih/play-windows-steam-on-mac) | Daniil Efimenko, © 2026 | Steam's window stops being black when a small program starts its web helper with other switches; Medium's `rosetta/steamwebhelper` does the same and carries its license | MIT |
| [steam-on-m1-wine](https://github.com/notpop/steam-on-m1-wine) | notpop | where that trick comes from, as the project above says | MIT |
| [mach9](https://github.com/athei/mach9) | Alexander Theißen, © 2026 | the cause of Steam's hang in Wine ([issue 297](https://github.com/athei/mach9/issues/297)); Medium's patch in `patches/wine` follows that explanation | Zlib |
| [Unofficial GOG API documentation](https://github.com/Yepoleb/gogapidocs) | Yepoleb and contributors | the addresses and answers of GOG's service | CC-BY-SA-4.0 |
| [ViGEmClient](https://github.com/nefarius/ViGEmClient) | Nefarius Software Solutions e.U. and contributors, © 2016-2019 | how a program talks to the ViGEmBus driver. Medium neither contains nor downloads the driver; it uses it if the user has installed it | MIT |
| [Steam protobufs](https://github.com/SteamTracking/Protobufs) | SteamDatabase | the form of Steam's answers about friends and achievements | Unlicense |
| [SteamKit](https://github.com/SteamRE/SteamKit) | SteamRE | the numbers of the fields in Steam's messages, for the Android app's own connection to Steam; no code taken | LGPL-2.1 |
| [Playnite extensions](https://github.com/JosefNemec/PlayniteExtensions) | Josef Nemec and contributors | where Battle.net, Ubisoft Connect, Rockstar and Amazon Games note their installed games on Windows; no code taken | MIT |
| [game-scanner](https://crates.io/crates/game-scanner) | its authors | how the Riot Client notes and starts its games; no code taken | MIT |
| [lbk-launcher](https://github.com/Vadko/lbk-launcher/pull/361) | Vadko and contributors | that Battle.net forgets the wish to start a game while it is still opening | see the project |

## Data and pictures

Medium shows prices, texts and pictures it loads from the stores while it runs. None of them is in this repository or in the packages.

| Source | Used for |
|---|---|
| Steam, © Valve Corporation | store pages, pictures, news, achievements, friends |
| [CheapShark](https://www.cheapshark.com) | free games and prices of Epic Games and GOG, lowest price so far. Offers open through its links, which is its condition |
| [European Central Bank](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html) | daily exchange rates, to show CheapShark's dollar prices in your own currency (marked with ≈) |
| [Wikipedia](https://en.wikipedia.org) and [Wikimedia](https://www.wikimedia.org) | covers and logos of games, only when somebody searches for one. The pictures belong to their owners and stay on the person's own device |

Names and pictures of games belong to their developers and publishers.

## Using Medium commercially

The code and every library named here may be used commercially, as long as this page and the licence texts stay with it; changes to the
LGPL parts have to be published. The **data** is another matter: CheapShark allows commercial use, Valve's terms for Steam don't clearly do.
Anyone who wants to earn money with Medium should ask Valve for written permission first. Steam's data is shown "as is", without any warranty.

## Trademarks

Medium is an independent project. It is not made, sponsored or approved by any of the companies named here, and it has nothing to do
with the publishing platform Medium (A Medium Corporation). ©2026 Valve Corporation. Steam and the Steam logo are trademarks and/or registered trademarks of Valve Corporation in the U.S. and/or other countries. Epic Games,
GOG, itch.io, Xbox, Windows, PlayStation, Mac, macOS, Metal and Rosetta belong to their owners and are only used to say what Medium works with.

Medium contains no Apple proprietary components, no D3DMetal or Game Porting Toolkit, no Rosetta, and no game files. It removes no
copy protection and no anti-cheat: a game has to be bought or claimed in its store.
