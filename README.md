![Medium: all your games in one place, for Mac, PC and Android](docs/banner.png)

# Medium

> [!NOTE]
> **Made with AI.** I couldn't have written all this code on my own. [Claude](https://claude.com), an AI by Anthropic, writes it. I bring the ideas, test what comes out and decide what ends up in Medium.
> People see AI differently, and that's okay. If you don't want to use AI-written code, you're welcome not to use Medium. I just want you to know before you start.
>
> **Still a hobby.** Most games I wanted to play only ran on Windows. That's how it started. Medium is free and still a beta, and every bit of feedback makes it better.
>
> **Thank you** to everyone behind Wine, DXMT, DXVK, FEX and the many other open projects Medium is built on: [the people behind it](#special-thanks).
>
> Medium is not affiliated with or endorsed by Anthropic.

**Questions, ideas or people to play with?** [Join Medium on Discord](https://discord.gg/5yNquwsZMH).

A home for your games with covers, discs and a full-screen mode, in two editions:

| | **Medium for the Mac** | **Medium for Windows** |
|---|---|---|
| **Download** | [Medium.dmg](https://github.com/cinnamonwastaken/medium/releases/latest/download/Medium.dmg) | [Medium-Setup.exe](https://github.com/cinnamonwastaken/medium/releases/latest/download/Medium-Setup.exe), or the [ZIP](https://github.com/cinnamonwastaken/medium/releases/latest/download/Medium-Windows.zip) |
| What for | runs Windows games on Apple silicon Macs | keeps the games of a Windows PC in one place |
| Needs | macOS 27, M1 or later | Windows 10 or 11, 64-bit |
| Translates games | yes: Wine + DXMT, for now with Rosetta 2 | no, Windows runs them itself |
| Your games | from Steam, and your own Windows programs | installed ones from Steam, Epic Games, GOG and itch.io, and your own programs |
| Shop | Steam; free games and prices of Epic Games and GOG through [CheapShark](https://www.cheapshark.com) | the same |
| Written in | Swift, SwiftUI | C#, Avalonia |
| Code | [`launcher/`](launcher) | [`windows/`](windows/README.md) |
| Build | `ci/build-dmg.sh` → `Medium.dmg` | `ci/build-windows.sh` → `Medium-Setup.exe`, `Medium-Windows.zip` |

**Medium for Android** plays Windows games on the phone itself (Wine, FEX, DXVK, vkd3d-proton and Mesa's Zink, with touch controls). It can sign in to Steam itself and download your own games onto the phone. It is also the companion for both: your library with covers and discs,
start games on the computer from the sofa, shop, wishlist with sale alerts, friends, achievements, downloads, and the phone as a controller over Wi-Fi or Bluetooth. Needs Android 12 on a 64-bit ARM phone. Not every game starts: none that needs a running Steam. DirectX 12 is new in 0.6.0 and not tried with a game yet. Phones with a Mali graphics chip (Pixel and others) are supported for DirectX 8 to 11 from 0.12.0 on; a first game has started on a real one. Code: [`android/`](android), build:
`ci/build-android.sh` → `Medium-Android.apk`. **Download: [Medium-Android.apk](https://github.com/cinnamonwastaken/medium/releases/latest/download/Medium-Android.apk)**. How it talks to Medium: [`android/PROTOCOL.md`](android/PROTOCOL.md).

> [!WARNING]
> **Test versions.** The Android app has run on one real phone so far (Nothing Phone (3)), with one game played on the phone itself. Its Steam sign-in works there with a real account (0.5.1).
> On the Mac one game was played in earnest so far, other parts are tried only with stand-ins.
> The Windows edition has run on **one real Windows PC so far**. Details: [Windows status](windows/docs/status.md) and the
> decision log in [`CLAUDE.md`](CLAUDE.md).

## Share with a friend

**Share** on a game's page (Mac and Windows) recommends a game or gifts a case you designed. Pick paper, pattern, ribbon and stickers, then send it as a link in any chat, or as a file.
A click on the link shows the package and opens it in Medium. No account, no server of ours: everything is inside the link. Your friend needs Medium 1.2.0 or later, and 1.3.0 to see your paper and stickers.

## Updates

From Medium 1.0.4 on (Android app: 0.5.0 on), all three look for a new version by themselves.

- **When it opens, and once an hour while it is open,** Medium asks GitHub for one small file, `medium-update.json`, from the newest release. It sends no version and no id.
- If something newer is there, Medium tells you. **Nothing installs without your press.** You can also choose "later" or skip that version.
- The download must have the size and SHA-256 that the release names, or it is thrown away. The list comes from the same release, so this catches damaged files, not a taken-over account.
- **Switch it off:** Mac and Windows: Settings → Medium. Android: Settings.
- **1.0.3 and older (Android: 0.3.0 and older) cannot do this.** Download the new version by hand, once.

> [!NOTE]
> Not tried yet: a real update from GitHub, the swap on a real Windows PC, and replacing the Mac app in Applications.

**Installing on the Mac:** drag Medium onto Applications in the disk image, or open it right there: it offers to move into Applications itself. macOS asks
once before that; Medium then takes the "downloaded" mark off its own installed copy, so that it is not asked about again.

## Your computer will warn you, and why

> [!IMPORTANT]
> **Medium is unsigned.** Apple and Microsoft show a warning for every program whose maker hasn't paid for a
> certificate or, on the Mac, for Apple's check. Medium is a free hobby project and has neither. The warning means
> *"we don't know who made this"*, not *"we found a virus"*.

| | What you see | What to do, for each version you download yourself |
|---|---|---|
| **Mac** | "Medium" can't be opened, Apple couldn't check it for malware | click **Done** (not *Move to Trash*), then **System Settings → Privacy & Security → Open Anyway** |
| **Windows** | "Windows protected your PC" | **More info → Run anyway** |
| **Android** | your browser or file app may not install apps | allow it for that one app in the question that appears, install, and take the permission away again. For updates, Android asks once whether Medium may install them |

You don't have to take our word for it:

- **All code is here.** Read it, or build Medium yourself with the two scripts in the table above.
- **Compare the checksum.** Each release lists the SHA-256 of its files:
  `shasum -a 256 Medium.dmg` on the Mac, `certutil -hashfile Medium-Setup.exe SHA256` on Windows.
- **Download only from this repository.** If the checksum differs, don't open the file.
- Never switch off Gatekeeper or your virus scanner for Medium. It isn't needed.

What Medium sends where stands in [PRIVACY.md](PRIVACY.md) (Mac) and [windows/README.md](windows/README.md).

## How the two belong together

```mermaid
flowchart TB
    subgraph SAME["The same in both"]
        LOOK["look: covers, discs, typeface,<br/>icons, opening"]
        STORES["Steam account by QR code,<br/>free games of three stores"]
    end
    SAME --> MAC["Medium for the Mac<br/>Swift"]
    SAME --> WIN["Medium for Windows<br/>C#"]
    MAC --> ROS["Rosetta 2 + Wine + DXMT<br/>used today"]
    MAC -.-> VM["Linux VM<br/>tried, too slow"]
    MAC -.-> NAT["native: Wine arm64 + FEX<br/>the goal, blocked"]
    WIN --> DIR["Windows starts<br/>the game directly"]
```

The editions share design and ideas, not code.

## Why the Mac edition exists

Apple's general Rosetta support ends after macOS 27. Medium's goal is a stack without it: FEX-Emu (an open-source x86
translator) on native arm64 Wine, D3D9-11 through DXMT to Metal, D3D12 through vkd3d-proton and KosmicKrisp.

> [!CAUTION]
> **The goal is blocked.** macOS gives Wine the low 4 GB of memory that Windows programs need only with an entitlement
> that requires the paid Apple Developer Program. Until then the Mac edition uses Rosetta 2, which it doesn't ship.

| Path | Result (2026-12) |
|---|---|
| Rosetta 2 + Wine 11.23 + DXMT | a D3D11 game from Steam runs; this is what the app uses |
| Linux VM (libkrun + FEX + Wine) | the same game renders, but its game thread fills a whole core; too slow |
| Native Wine arm64 | builds, doesn't start without the entitlement |

No speed claims without numbers: [`bench/`](bench), measurements in [`CLAUDE.md`](CLAUDE.md), VM research in
[`research/vm-venus/README.md`](research/vm-venus/README.md). Games with kernel anti-cheat are out of scope.

## Repository

```
launcher/     Medium for the Mac (SwiftUI, German and English)
windows/      Medium for Windows (C#), with its own documentation
android/      the Android app (Kotlin, Jetpack Compose)
ios/          an iPhone and iPad app: begun, paused, not released
rosetta/      parts for Wine under Rosetta: display driver, controllers, Steam helper
vm/           the Linux VM and its guest setup
ci/           build scripts and checks for both editions
research/     one folder per open question, with scripts and results
bench/        micro-benchmarks and raw results (CSV)
profiles/     per-game settings (TOML)
patches/      patches against upstream projects (Wine for the Android engine is one of them)
```

| Purpose | Command |
|---|---|
| Mac app | `ci/build-app.sh` (Xcode, macOS 27) |
| Mac tests | `cd launcher && swift test` |
| Windows edition with its tests | `ci/build-windows.sh` (.NET SDK 10 or later) |
| Android app with its tests | `ci/build-android.sh` (Android SDK, Gradle 9) |
| Native runtime from source | `ci/build-runtime.sh` (long) |

## Special thanks

Medium stands on the work of people who give theirs away. Without them, there would be no Medium.

| | |
|---|---|
| **Windows games** | Wine and its authors, Wine Staging, Ken Thomases, Gcenx |
| **Graphics** | Feifan He (DXMT), Philip Rebohle, Joshua Ashton and Robin Kertels (DXVK), Hans-Kristian Arntzen (vkd3d-proton), Erik Faye-Lund and Mike Blumenkrantz (Zink) |
| **Processor** | Ryan Houdek and the FEX-Emu contributors |
| **Look and sound** | Mathieu Triay (typeface), Phosphor Icons, Jesús Lastra |
| **Tools** | Martin Storsjö (llvm-mingw), FreeType, Avalonia, SkiaSharp, .NET, QRCoder, Kotlin, Jetpack Compose |
| **Research** | Daniil Efimenko, notpop, Alexander Theißen, Nefarius, SteamDatabase, SteamRE, Josef Nemec, Vadko |

And everyone who worked on these projects with them. Everything in full, with licences: [CREDITS.md](CREDITS.md).

## License

Medium's own code: MIT ([`LICENSE`](LICENSE)). Upstream projects keep their licenses ([`CREDITS.md`](CREDITS.md)).
What leaves your computer: [`PRIVACY.md`](PRIVACY.md).

Medium is an independent project, not affiliated with Valve, Epic Games, GOG, itch.io, Apple, Microsoft or the publishing
platform Medium.
