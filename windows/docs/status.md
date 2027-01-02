# Status: tested, untested, missing

← [Medium for Windows](../README.md) · as of 2027-01-02, version 1.18.0

> [!CAUTION]
> **One real Windows PC so far** (Windows 11, GeForce RTX 3060 Ti, 1920 x 1080 at 74 Hz, 100 % scaling). The rest of
> "tested" comes from a Mac or from Wine. The open list below still needs somebody.

## Where it stands

```mermaid
flowchart TB
    subgraph OK["Tested"]
        A["323 automatic tests"]
        B["every page as a picture,<br/>3 sizes, 2 languages"]
        C["exe starts in Wine,<br/>drawn by the processor"]
        D["finding Steam and GOG,<br/>encryption, starting<br/>and noticing a program"]
    end
    subgraph OPEN["Not tested"]
        E["Windows 10, other<br/>graphics chips"]
        F["scaling other<br/>than 100 %"]
        G["real sign-in,<br/>real store clients"]
        H["controller, sound,<br/>several monitors, ARM"]
    end
    OK --> OPEN
```

| What | How | Result |
|---|---|---|
| Store files, joining the library, addresses, Steam's answers, controller presses, texts, suggestions, lowest price, age ratings, the phone's connection, updates, case designs | automatic tests with made-up files | 323 of 323 pass on the Mac (2027-01-02). On Windows only an earlier, smaller set of 104 ran |
| Pairing a phone, its library, steering Medium with it | the Android app in an emulator, the Windows edition run on a Mac | works |
| Every page, dialogs, Big Picture | pictures on the PC above at 760 × 560, 1280 × 800 and 1920 × 1080, German and English; each looked at | fine after fixes |
| Every change of pages and the disc | slow motion, picture by picture | nothing blinks or jumps |
| Games go first | a real program started through Medium | it gets "above normal", Medium "below normal", afterwards normal again |
| `Medium.exe` starts, second start ends itself | Wine 11.23, processor drawing | works |
| Finding Steam and GOG through the registry | Wine, made-up installations | works |
| Encrypting the sign-in | Wine's DPAPI | round trip works, not readable in the file |
| Starting a program and noticing it runs | Wine | works |
| QR code | drawn from a real answer of Steam | shown, **not scanned** |

## Not tested

> [!WARNING]
> **Drawing with the graphics chip** works on the PC above. With other chips it is likely, but **not proven**. (In Wine on the
> Mac the window froze, also an empty one without Medium's code.) If the window is black or frozen, start it in the Command Prompt like this:
>
> ```bat
> set MEDIUM_SOFTWARE=1&& Medium.exe
> ```

- [ ] Start on Windows 10 and 11, window buttons, snapping, 125 % and 150 % scaling, two monitors
- [ ] Scan the QR code, see owned games, close and open Medium again
- [ ] Play a game from Steam, Epic, GOG and itch.io; Medium minimizes and comes back
- [ ] Install and uninstall through Steam's dialog
- [ ] Epic games are found (the automatic test passes, the check in Wine was not completed)
- [ ] Xbox controller, also unplugging and plugging in
- [ ] Switching to the fastest power plan and back (reading the plan is tested, changing it is not)
- [ ] How much faster a game starts when Medium woke Steam before, and what the priority brings in a game
- [ ] A phone with real Windows: the firewall's question, finding the PC again, delay over Wi-Fi
- [ ] The phone in a game through the ViGEmBus driver: written after its public interface, **never tried with the driver**
- [ ] Copying a game from the PC onto the phone
- [ ] Everything changed in 1.0.3 (below): seen in pictures and tests on a Mac only
- [ ] Everything new in 1.0.4 (below): tests and pictures on a Mac only
- [ ] Everything new in 1.1.0 (below): tests and pictures on a Mac only
- [ ] Everything new in 1.2.0 to 1.18.0 (below): tests and pictures on a Mac only
- [ ] `Medium-Setup.exe` on real Windows, and removing Medium through Windows' list of apps
- [ ] Minecraft (from the Store and the old launcher) and HoYoPlay's games with the real launchers
- [ ] The launchers new in 1.8.0 with the real programs: Riot, Battle.net, Ubisoft Connect, EA app, Rockstar, Xbox, Amazon, Roblox, Wargaming
- [ ] A program that Windows refuses to start ("access denied"), then as administrator
- [ ] Games of a real Steam family, also for an account without games of its own
- [ ] The arrows beside the covers with a real mouse on two monitors: they blinked in 1.6.0, fixed in 1.7.0, checked with made-up mouse movements
- [ ] A report after a real crash, and the graphics chip and driver in it
- [ ] A friend's link and `.medium` file opening Medium on real Windows
- [ ] The Friends page with a real account
- [ ] Hiding Steam's "Launching…" window with the real Steam
- [ ] An older Medium updating itself to the newest
- [ ] A real update from GitHub, and the swap of `Medium.exe` on a real Windows PC
- [ ] Whether a virus scanner or "Windows protected your PC" gets in the way of an update
- [ ] A game added through a `.lnk` shortcut is seen running and can be quit
- [ ] The power plan comes back after shutting down or signing off during a game
- [ ] A helper that stays open after a game has its normal priority again
- [ ] With a Medium folder that can't be written to, the Steam sign-in says so
- [ ] Two phones: the controller goes to the other one when the first lets go
- [ ] Ending a game from the phone (asks its window to close)
- [ ] Friends for the phone, with a real account
- [ ] The opening's sound
- [ ] A library with several hundred games
- [ ] Windows on ARM (would run through Windows' own emulation)

## Frame times

Measured on the PC above on 2026-12-24 with `bench` ([build.md](build.md)): maximized window, 19 games, release build, one run
of this version, two of the one before. The screen shows 74 pictures a second.

| Covers | 1.0.0 | 1.0.1 |
|---|---|---|
| moving fast | 38 and 42 per second, 96 of 123 or more pictures late (over 20 ms) | 75 per second, 0 of 219 late |
| one by one | 48 and 51 per second | 75 per second, 0 of 483 late |

Version 1.0.2, with the names turning along: 75 per second, 0 of 220 late moving fast, 0 of 481 one by one. The very first run through all covers
after the start had 5 late pictures of 215.

The cause: Avalonia keeps only 28 MB of pictures on the graphics chip, and the covers of a large window need more, so they were
sent anew for every picture. Medium now allows 384 MB (`Program.cs`).

Changing pages, 1920 × 1040, not on the screen, longest pause between two pictures (13.5 ms is the least possible):

| First visit to | 1.0.1 | 1.0.2, two runs |
|---|---|---|
| Library | 130 ms | 16 and 29 ms |
| Shop, for the second time | 45 ms | 16 ms |
| Wishlist | 29 ms | 14 and 15 ms |
| Settings, a game's page | 15 to 27 ms | 16 to 29 ms |

One of the two runs was free of late pictures, the other had single ones (26 to 29 ms).

Changing pages in 1.0.3, on a Mac (M5, 60 Hz, debug build, one run), so not comparable with the table above: 14 changes, longest pause 36 ms,
twice (first visit to the Shop, first opening of a game); 10 of the 14 stayed at 18 ms, where 16.7 is the least possible.

After the opening, on a Mac (Apple silicon, 60 Hz, release build, nine starts each in turns, other work running beside it), so only a comparison: in the first
1.5 seconds 3 to 22 pictures were lost before (longest pause 55 to 206 ms), none after (17 to 23 ms). The first Library was built then, while the covers
and the first disc moved; now that happens while the opening's finished word stands still. Going back from a game to Home lost none in the quiet runs, before and after.
**Not measured on Windows.**

## New in 1.6.0

| What | Checked |
|---|---|
| `Medium-Setup.exe` installs Medium, with an icon on the desktop ([build.md](build.md#the-installer)) | in Wine: installing, a newer version over a running one, an old copy handing over; **not on real Windows, removing not at all** |
| Minecraft and HoYoPlay's games ([stores-and-launching.md](stores-and-launching.md)) | tests with a made-up registry; **not with the real launchers** |
| Covers from Steam and Wikipedia for any game (1.17.0) | tests with made-up answers, tried on a Mac with the real ones; **not on a real Windows PC** |
| One main button whose words turn over (1.17.0) | filmed on a Mac |
| Dropping a program, a `.medium` file or a picture onto the window (1.17.0) | code read only, **not tried by hand** |
| The exe without .NET parts Medium never calls: 25.7 MB instead of 50.8 (1.17.2) | installs in Wine with icons, registry entry and settings like the full one; pages looked at on a Mac; **not on a real Windows PC** |
| Own programs: a hidden one added again, the same one with other arguments, removing (1.17.2) | tests |
| "Allow All" and "Don't Allow" when the introduction is watched again (1.17.3) | pressed in the running app on a Mac |
| Less memory: pictures only near what is seen, 804 → 537 MB at rest with 120 games (1.17.3) | measured on a Mac, one scripted walk each; **not on a real Windows PC** |
| Marks, card after playing, series, add-ons and demos, refund time, "fits your life", Almost Done, Second Chance (1.18.0) | tests with made-up answers; **not with a real account or on a real Windows PC** |
| The library's bar with one menu for sorting and filtering (1.18.0) | pictures on a Mac |
| Two errors from reports (1.18.0) | tests and code only, **not confirmed on a real Windows PC** |
| Settings as calm panels, the shorter question about reports, the welcome (1.16.0) | tests, pictures on a Mac |
| The installer's own window (1.16.0) | pictures on a Mac; **not on a real Windows PC** |
| "Don't Allow" turns off every kind of report (1.16.0; speed stayed on before) | tests |
| A game no longer stays marked as running after a crash of Steam, the shop shows a note after an error (1.16.0) | read and tested in parts; **not with a real crash of Steam** |
| Windows that a page opens, such as PayPal's (1.15.1) | tests of the rules; **the window itself not on a real Windows PC** |
| Search and filters in the shop, For You, Help (1.15.0) | tests, pictures on a Mac with the stores' real answers |
| Steam sign-in handed to the shop window, PayPal staying signed in until Medium closes, the larger window (1.15.0) | tests of the rules; **not with a real account, not on a real Windows PC** |
| The shorter question about reports, their title at Discord, the link to the server (1.14.0) | tests, pictures on a Mac; **no real report has arrived at Discord yet** |
| Steam's shop in a window of Medium's, through WebView2 (1.13.0) | tests of the steps and of which addresses may open, pictures of the frame on a Mac; **the page itself has never been seen in it**: it needs a real Windows PC. Without WebView2 the browser opens, as before |
| Steam's Workshop on a game's page: look, search, subscribe (1.12.0) | tests with made-up answers, pictures on a Mac; **never with a real Steam account**, and Steam does not document the subscribing |
| Search that forgives typing mistakes, right click on a game, the window's old place, the screen stays on during a game, a message about a low controller battery (1.12.0) | tests, pictures on a Mac; **the last three not on real Windows**, and no real controller |
| Search in the settings; the feedback window with tiles; how long opening, starting a game and slow pages take, sent only with a yes of its own (1.12.0) | tests, pictures on a Mac, what leaves read with a receiver on this Mac; **not on real Windows** |
| How Medium is made, before the start; feedback to the developer; a look for updates at every start and every hour, the pop-up as a list with icons (1.11.0) | tests, pictures, the pop-up opened by itself in a copy that thought it was old; **not on a real Windows PC** |
| Discord status (hidden, no app number yet) | tests against a stand-in; **never with the real Discord** |
| Steam's sign-in renews itself (`Origin` header, a second way), every question to the account is tried again with the sign-ins of shop and community; messages about sales; own cover first in Customize (1.10.0) | tests, pictures, the message sent once in Wine; **not with a real account** |
| One question about reports with "Allow All" and "Don't Allow", an example of what arrives; "Report a problem" with a topic, from the flag in the top bar and Settings → Privacy; special thanks (1.9.0) | tests and pictures on a Mac |
| Games of nine more launchers and of some with their own (1.8.0) | tests with a made-up registry; **not with the real launchers** |
| "Access denied": offer to start as administrator, Store programs by name (1.8.0) | tests and a picture on a Mac |
| Games of the Steam family in the library | tests with made-up answers |
| Settings → Privacy: what Medium stands for, and all choices about reports (1.7.0) | pictures on a Mac |
| After a crash of Medium or a start that failed: asks whether one report may go and shows everything in it; random number; graphics chip, driver, memory and last steps in reports (1.7.0) | tests, pictures on a Mac; the registry's answers about the graphics chip and a real crash not on a real PC |
| One question about reports to Sentry, each kind with a yes of its own ([privacy.md](privacy.md)); reporting a problem yourself | pictures on a Mac, tests of what is taken out |
| Long names glide, controller commands work with the mouse | built; gliding seen in the Mac edition only |
| Pop-ups never get wider than the window | pictures on a Mac |

## New in 1.5.0

| What | Checked |
|---|---|
| Editor over the whole window, stickers anywhere and on all cases at once ([interface.md](interface.md)) | tests, pictures on a Mac |
| Sharing and designing ask before something is lost | pictures on a Mac |
| The introduction asks about crash reports | pictures on a Mac |
| Games started in Steam itself show "Running" (Steam's notes in the registry, every 4 seconds); a click brings the game to the front | tests with made-up notes only; **not tried with the real Steam** |

## New in 1.4.0

- Crash reports through Sentry, only after a yes: asked again when they change, choices under Settings → Privacy. What is in them: [privacy](privacy.md). A crash made on purpose arrived from this edition running on a Mac; not tried on a real PC.

## New in 1.3.0

| Change | Checked |
|---|---|
| Share on every game's page: recommend the game, or gift a case | pictures on a Mac |
| Packages of your own: paper, pattern, ribbon, stickers ([interface.md](interface.md#packages-for-friends)) | tests with the same code in both editions, pictures on a Mac |
| New package: disc in the middle, no seal, no fold lines | pictures of the whole unwrapping on a Mac |

## New in 1.2.0

| Change | Checked |
|---|---|
| Stickers on covers, own pictures too; "Customize" on every game's page | tests, pictures on a Mac |
| Sending a game, a collection, a look or a gift as a link or a file | tests, pictures; **not opened on real Windows** |
| Friends: who is online, shared games, achievements side by side | pictures with made-up friends, **not with a real account** |
| Steam's "Launching…" window stays hidden for at most 45 seconds | **not with the real Steam** |

## New in 1.1.0

| Change | Checked |
|---|---|
| Your own case designs, for all games or for one ([interface.md](interface.md#your-own-cases)) | tests, pictures on a Mac |
| A design as a short code, the same one on Mac and Windows | tests with the same codes in both editions |
| Six themes, and your own next to them | tests, pictures on a Mac |
| Your own picture as the background, three levels of brightness | pictures on a Mac |
| Reflection, spacing, tilt and speed of the disc on Home | pictures on a Mac |
| New reflections: drawn per case, no longer through each other; light runs over a case as it turns | pictures on a Mac; frame times with them are **not measured on Windows** |
| What's New comes from one list, `changelog.json` | tests |

## New in 1.0.4

| Change | Checked |
|---|---|
| Updates from inside Medium ([build.md](build.md#updates)) | tests with made-up answers |
| Prices for the chosen country (Settings → General); Epic's and GOG's dollars converted and marked ≈ | tests |
| Medium's own lowered priority no longer passes on to the games it starts | code and tests, **not on Windows** |
| More anti-cheat names are left alone (GameGuard, XIGNCODE, among others) | tests |
| The thread that passes on a phone's buttons does not wait behind the game | **not on Windows** |
| Games added as shortcuts are followed to their program | **not on Windows** |
| Windows' "Animation effects" off also stops Medium's movement | **not on Windows** |
| Three openings, a new welcome, small animations | pictures on a Mac; how smooth they are is not measured |
| The introduction asks before it is skipped; pages take "next" only after 0.6 seconds | tests, and made-up clicks, keys and controller presses in the real window on a Mac |
| Fixes of two bug sweeps | tests and pictures on a Mac |

## New in 1.0.3

| Change | Checked |
|---|---|
| Home: covers and words share the spare room of a tall window, so they stand in the middle | pictures from 760 × 480 to 2560 × 1392 |
| The window has a smallest size; dialogs scroll and keep their buttons in sight | pictures |
| Play no longer blocks the window, and a second click does not start a game twice | tests |
| The Library keeps its place; the wishlist is not loaded anew on every visit | pictures, tests |
| Steam renews its sign-in address while the QR code is shown | tests, **not with a real sign-in** |
| The phone app: pairing, library, controller, copying games | on a Mac, see "Not tested" |

## Known limits

| Limit | Why |
|---|---|
| Only XInput controllers (Xbox and compatible) | PlayStation and Switch controllers need Steam Input or a similar helper |
| Epic, GOG, itch.io: installed games only | no sign-in for these stores in this edition |
| Play time outside Steam counts only starts from Medium | Medium isn't there otherwise |
| Games in Epic's launcher, if it needs updating, may take longer than 3 minutes | Medium then stops waiting; the game still starts |
| A game that asks for administrator rights may not be noticed | Windows hides such programs from others |
| Updates only from 1.0.4 on | 1.0.3 and older have to be updated by hand once |
| Updates replace `Medium.exe` only | if Medium can't write there, it opens the checked download for you to copy |
| Not yet seen on real Windows (2026-12-25): older shortcut entries get their program; nothing moves with Windows' "Animation effects" off; the end of Epic and own games is still noticed; a running game cannot be removed; a new cover shows at once; another country while the shop loads; a missing store and a full drive are named | written and tested on a Mac only |

## Not in this edition

| In Medium for the Mac | Here | Reason |
|---|---|---|
| Translating Windows games (Wine, DXMT, bottles) | no | Windows doesn't need it |
| Frame limit, MetalFX, smoothness check | no | built on the Mac's translation layer |
| Quick menu, pausing a game | no | reaching into a running game can look like cheating to its protection |
| Trackpad mode, menu bar pop-up | no | Mac features |
| "Will it run" | no | it is about the translation |
| Medium Mini (children, PIN, times) | no | not carried over yet |
| Friends: online, shared games, achievements side by side | **yes** | |
| Invitations, yearly review | no | not carried over yet |
| Mods, price search, reminders | no | not carried over yet |
| Introduction, taste and "For You", "What fits today?", collections, statistics, lowest price, storage helper | **yes** | |
| Game Mode | **yes**, Windows' own | plus Medium's own: Settings → Performance |
| Epic, GOG and itch.io accounts | no | not carried over yet |
| Covers, discs, game pages, shop, free games, wishlist, Big Picture | **yes** | |
