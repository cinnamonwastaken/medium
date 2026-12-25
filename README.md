![Medium: all your games in one place, for Mac and Windows](docs/banner.png)

# Medium

A home for your games with covers, discs and a full-screen mode, in two editions:

| | **Medium for the Mac** | **Medium for Windows** |
|---|---|---|
| **Download** | [Medium.dmg](https://github.com/cinnamonwastaken/medium/releases/download/v1.0.3/Medium.dmg) | [Medium-Windows.zip](https://github.com/cinnamonwastaken/medium/releases/download/v1.0.3/Medium-Windows.zip), the .exe is inside |
| What for | runs Windows games on Apple silicon Macs | keeps the games of a Windows PC in one place |
| Needs | macOS 27, M1 or later | Windows 10 or 11, 64-bit |
| Translates games | yes: Wine + DXMT, for now with Rosetta 2 | no, Windows runs them itself |
| Your games | from Steam, and your own Windows programs | installed ones from Steam, Epic Games, GOG and itch.io, and your own programs |
| Shop | Steam; free games and prices of Epic Games and GOG through [CheapShark](https://www.cheapshark.com) | Steam; free games of Epic Games and GOG through CheapShark |
| Written in | Swift, SwiftUI | C#, Avalonia |
| Code | [`launcher/`](launcher) | [`windows/`](windows/README.md) |
| Build | `ci/build-dmg.sh` → `Medium.dmg` | `ci/build-windows.sh` → `Medium-Windows.zip` |

**Medium for Android** plays Windows games on the phone itself (Wine, FEX and DXVK, with touch controls) and is the companion for both: your library with covers and discs, start games on the computer from the sofa, shop, wishlist with sale
alerts, friends, achievements, downloads, and the phone as a controller over Wi-Fi or Bluetooth. Needs Android 12. Code: [`android/`](android), build:
`ci/build-android.sh` → `Medium-Android.apk`. **Download: [Medium-Android.apk](https://github.com/cinnamonwastaken/medium/releases/download/v1.0.3/Medium-Android.apk)**. How it talks to Medium: [`android/PROTOCOL.md`](android/PROTOCOL.md).

> [!WARNING]
> **Test versions.** The Android app has run on one real phone so far (Nothing Phone (3)), with one game played on the phone itself. On the Mac one game was played in earnest so far, other parts are tried only with stand-ins.
> The Windows edition has run on **one real Windows PC so far**. Details: [Windows status](windows/docs/status.md) and the
> decision log in [`CLAUDE.md`](CLAUDE.md).

## Your computer will warn you, and why

> [!IMPORTANT]
> **Medium is unsigned.** Apple and Microsoft show a warning for every program whose maker hasn't paid for a
> certificate or, on the Mac, for Apple's check. Medium is a free hobby project and has neither. The warning means
> *"we don't know who made this"*, not *"we found a virus"*.

| | What you see | What to do, once per version |
|---|---|---|
| **Mac** | "Medium" can't be opened, Apple couldn't check it for malware | click **Done** (not *Move to Trash*), then **System Settings → Privacy & Security → Open Anyway** |
| **Windows** | "Windows protected your PC" | **More info → Run anyway** |
| **Android** | your browser or file app may not install apps | allow it for that one app in the question that appears, install, and take the permission away again |

You don't have to take our word for it:

- **All code is here.** Read it, or build Medium yourself with the two scripts in the table above.
- **Compare the checksum.** Each release lists the SHA-256 of its files:
  `shasum -a 256 Medium.dmg` on the Mac, `certutil -hashfile Medium-Windows.zip SHA256` on Windows.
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
rosetta/      parts for Wine under Rosetta: display driver, controllers, Steam helper
vm/           the Linux VM and its guest setup
ci/           build scripts and checks for both editions
research/     one folder per open question, with scripts and results
bench/        micro-benchmarks and raw results (CSV)
profiles/     per-game settings (TOML)
patches/      patches against upstream projects
```

| Purpose | Command |
|---|---|
| Mac app | `ci/build-app.sh` (Xcode, macOS 27) |
| Mac tests | `cd launcher && swift test` |
| Windows edition with its tests | `ci/build-windows.sh` (.NET SDK 10 or later) |
| Android app with its tests | `ci/build-android.sh` (Android SDK, Gradle 9) |
| Native runtime from source | `ci/build-runtime.sh` (long) |

## License

Medium's own code: MIT ([`LICENSE`](LICENSE)). Upstream projects keep their licenses ([`CREDITS.md`](CREDITS.md)).
What leaves your computer: [`PRIVACY.md`](PRIVACY.md).

Medium is an independent project, not affiliated with Valve, Epic Games, GOG, itch.io, Apple, Microsoft or the publishing
platform Medium.
