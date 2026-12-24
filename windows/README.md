# Medium for Windows

One place for the games on a Windows PC: Steam, Epic Games, GOG, itch.io and your own programs, with Medium's covers,
discs and full-screen mode. One file, nothing to install, German and English.

It is a program of its own beside [Medium for the Mac](../README.md). The Mac edition makes Windows games *run*; this
one doesn't have to, Windows does that itself.

> [!WARNING]
> **This version has never run on a real Windows PC.** It was built and tested on a Mac: with 50 automatic tests, with
> pictures of every page, and in Wine, where it had to draw with the processor instead of the graphics chip.
> What is proven and what isn't stands in [docs/status.md](docs/status.md).

> [!IMPORTANT]
> `Medium.exe` has no paid certificate. Windows therefore says **"Windows protected your PC"** at the first start:
> *More info* → *Run anyway*. Some virus scanners also distrust unknown single-file programs.

## Start

1. Extract `Medium-Windows.zip`, put `Medium.exe` wherever you like, open it.
2. Medium shows the games it finds. Connecting Steam (Settings → Stores) adds the ones that aren't installed.

| Needs | |
|---|---|
| System | Windows 10 or 11, 64-bit |
| Space | about 50 MB, plus pictures of your games |
| Stores | their own programs, for games from Steam and Epic Games. GOG, itch.io and own programs start directly |

## What it does

```mermaid
mindmap
  root((Medium for<br/>Windows))
    Your games
      Steam, Epic, GOG, itch.io
      Own programs
      Favorites and hidden games
      Pick for me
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
    Shop
      Discover
      Currently free
      Wishlist
      Search
    Control
      Mouse
      Arrow keys and WASD
      Xbox controller
```

## Keys

| Keyboard | Controller | Does |
|---|---|---|
| arrows, WASD | stick, D-pad | move |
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

Needs only the .NET SDK (10 or later) and Python 3, on a Mac, Linux or Windows. Result: `build/dist/Medium-Windows.zip`.

## License

Medium's code: MIT. The parts inside the exe keep their own licences: see [`CREDITS.md`](../CREDITS.md) and the
`Licenses.txt` in the ZIP.
