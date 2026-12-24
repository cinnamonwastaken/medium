# Status: tested, untested, missing

← [Medium for Windows](../README.md) · as of 2026-12-24, version 1.0.0

> [!CAUTION]
> **No real Windows PC was available.** Everything below "tested" comes from a Mac or from Wine. Before Medium is passed on
> to many people, someone should go through the open list on Windows.

## Where it stands

```mermaid
flowchart TB
    subgraph OK["Tested"]
        A["50 automatic tests"]
        B["every page as a picture,<br/>3 sizes, 2 languages"]
        C["exe starts in Wine,<br/>drawn by the processor"]
        D["finding Steam and GOG,<br/>encryption, starting<br/>and noticing a program"]
    end
    subgraph OPEN["Not tested"]
        E["a real Windows PC"]
        F["drawing with the<br/>graphics chip on Windows"]
        G["real sign-in,<br/>real store clients"]
        H["controller, sound,<br/>several monitors, ARM"]
    end
    OK --> OPEN
```

| What | How | Result |
|---|---|---|
| Store files, joining the library, addresses, Steam's answers, controller presses, texts | automatic tests with made-up files | 50 of 50 pass |
| Every page, dialogs, Big Picture, empty library | pictures on a Mac at 1240 × 800, 1470 × 843, 900 × 600 with larger text; each looked at | fine after fixes |
| `Medium.exe` starts, second start ends itself | Wine 11.23, processor drawing | works |
| Finding Steam and GOG through the registry | Wine, made-up installations | works |
| Encrypting the sign-in | Wine's DPAPI | round trip works, not readable in the file |
| Starting a program and noticing it runs | Wine | works |
| QR code | drawn from a real answer of Steam | shown, **not scanned** |

## Not tested

> [!WARNING]
> **Drawing with the graphics chip.** In Wine on the Mac the window froze shortly after opening. An empty Avalonia window
> without any of Medium's code froze the same way, so the cause lies between Avalonia and Wine, not in Medium. That it works on
> real Windows is likely (it is Avalonia's normal way), but **not proven**. If the window is black or frozen:
> ```bat
> set MEDIUM_SOFTWARE=1&& Medium.exe
> ```

- [ ] Start on Windows 10 and 11, window buttons, snapping, 125 % and 150 % scaling, two monitors
- [ ] Scan the QR code, see owned games, close and open Medium again
- [ ] Play a game from Steam, Epic, GOG and itch.io; Medium minimizes and comes back
- [ ] Install and uninstall through Steam's dialog
- [ ] Epic games are found (the automatic test passes, the check in Wine was not completed)
- [ ] Xbox controller, also unplugging and plugging in
- [ ] The opening's sound
- [ ] A library with several hundred games
- [ ] Windows on ARM (would run through Windows' own emulation)

No speed was measured, so nothing is claimed about it.

## Known limits

| Limit | Why |
|---|---|
| Only XInput controllers (Xbox and compatible) | PlayStation and Switch controllers need Steam Input or a similar helper |
| Epic, GOG, itch.io: installed games only | no sign-in for these stores in this edition |
| Play time outside Steam counts only starts from Medium | Medium isn't there otherwise |
| Games in Epic's launcher, if it needs updating, may take longer than 3 minutes | Medium then stops waiting; the game still starts |
| A game that asks for administrator rights may not be noticed | Windows hides such programs from others |
| No automatic updates | there is no download page yet |

## Not in this edition

| In Medium for the Mac | Here | Reason |
|---|---|---|
| Translating Windows games (Wine, DXMT, bottles) | no | Windows doesn't need it |
| Frame limit, MetalFX, smoothness check, quick menu, pause | no | built on the Mac's translation layer |
| Trackpad mode, menu bar pop-up, Game Mode | no | Mac features |
| Medium Mini (children, PIN, times) | no | not carried over yet |
| Friends, invitations, comparison, yearly review | no | not carried over yet |
| Collections, mods, price history, price search | no | not carried over yet |
| Epic, GOG and itch.io accounts | no | not carried over yet |
| Covers, discs, game pages, shop, free games, wishlist, Big Picture | **yes** | |
