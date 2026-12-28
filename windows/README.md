# Medium for Windows

One place for the games on a Windows PC: Steam, Epic Games, GOG, itch.io and your own programs, with Medium's covers,
discs and full-screen mode. One file that can install itself, German and English.

It is a program of its own beside [Medium for the Mac](../README.md). The Mac edition makes Windows games *run*; this
one doesn't have to, Windows does that itself.

> [!WARNING]
> **Tested on one real Windows PC so far** (Windows 11, NVIDIA graphics), besides the automatic tests.
> What is proven and what isn't stands in [docs/status.md](docs/status.md).

> [!IMPORTANT]
> `Medium.exe` has no paid certificate. Windows therefore says **"Windows protected your PC"** at the first start:
> *More info* → *Run anyway*. Some virus scanners also distrust unknown single-file programs.

## Start

1. Open `Medium-Setup.exe`. It installs Medium for you alone, without an administrator, and puts an icon on the desktop. (Or extract `Medium-Windows.zip`, open `Medium.exe` and press "Install".)
2. A short introduction asks what you like to play. Every page can be skipped, and Settings → Your Taste shows it again.
3. Medium shows the games it finds. Connecting Steam (in the introduction or Settings → Stores) adds the ones that aren't installed.

| Needs | |
|---|---|
| System | Windows 10 or 11, 64-bit |
| Space | about 50 MB, plus pictures of your games |
| Stores | their own programs, for games from Steam and Epic Games. GOG, itch.io and own programs start directly |

## Updates

From 1.0.4 on Medium asks GitHub at every start and once an hour whether there is a new version. It sends nothing about you or the PC. Nothing installs
without your press. You can switch it off in Settings → Medium. **1.0.3 and older cannot do this: download the new version by hand, once.**
A real update on a real PC is not tried yet. Details: [docs/build.md](docs/build.md).

## What it does

```mermaid
mindmap
  root((Medium for<br/>Windows))
    Your games
      Steam, Epic, GOG, itch.io
      Own programs
      Favorites and hidden games
      Collections
      What fits today?
      Statistics and storage
    Performance
      Games go first
      Steam kept ready
      Fastest power plan
    Look
      Covers with discs
      5 cases and 4 discs
      4 backgrounds
      Big Picture
    Game page
      Play and install
      Patch notes and news
      Achievements
      Pictures
      Lowest price ever
    Shop
      For you
      Discover
      Currently free
      Wishlist
      Search
      Prices for your country
    Control
      Mouse
      Arrow keys and WASD
      Xbox controller
      Android phone
    Updates
      asks once a day
      installs on your press
```

## Keys

| Keyboard | Controller | Does |
|---|---|---|
| arrows, WASD, mouse wheel on Home | stick, D-pad | move |
| Enter, Space | A | play, select |
| Esc, Backspace, Alt ← | B | back |
| Tab, Shift Tab | LB / RB | next, previous page |
| Y | Y | the game's page |
| X | X | favorite |
| Ctrl F | View | search |
| Ctrl , | | settings |
| F11 | Menu | Big Picture |
| F5 | | look for games again |

## Documentation

| Document | Answers |
|---|---|
| [docs/architecture.md](docs/architecture.md) | How is it built, what happens at the start, where does which code live? |
| [docs/stores-and-launching.md](docs/stores-and-launching.md) | How are games found, started and watched? How does the Steam sign-in work? |
| [docs/interface.md](docs/interface.md) | Pages, covers, the disc, keys and controller, rules for the look |
| [docs/privacy.md](docs/privacy.md) | What is sent where, what is stored on the PC? |
| [docs/build.md](docs/build.md) | How does the exe come about, how do I release a new version? |
| [docs/status.md](docs/status.md) | **What is tested, what isn't, what is missing, what can go wrong** |

## Build

```bash
ci/build-windows.sh
```

Needs only the .NET SDK (10 or later) and Python 3, on a Mac, Linux or Windows. Result: `build/dist/Medium-Setup.exe` and `build/dist/Medium-Windows.zip`.

## License

Medium's code: MIT. The parts inside the exe keep their own licences: see [`CREDITS.md`](../CREDITS.md) and the
`Licenses.txt` in the ZIP.
