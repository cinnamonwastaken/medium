# Architecture

← [Medium for Windows](../README.md)

C# on .NET 10 with [Avalonia](https://avaloniaui.net) for the window and SkiaSharp for the covers. No XAML: pages are
ordinary classes. About 8,000 lines, 180 tests.

## The parts

```mermaid
flowchart TB
    subgraph UI["Pages/ and UI/ · on the window's thread"]
        MW["MainWindow<br/>pages, bar, keys, Big Picture"]
        PG["Home · Library · Shop<br/>Wishlist · Search · Game · Settings"]
        CF["CoverFlow, Cases<br/>covers and discs"]
        PAD["Pad<br/>controller"]
    end
    subgraph CORE["Core/ · knows nothing about the window"]
        LIB["Library<br/>one list of all games"]
        SCAN["StoreScan<br/>reads the stores' files"]
        LAU["Launcher, Boost<br/>starts, watches, speeds up"]
        TAS["Taste, Picks<br/>which games fit"]
        ACC["SteamAccount<br/>QR sign-in"]
        SHOP["SteamShop, Offers<br/>store pages, free games"]
        WEB["Web<br/>every request"]
        SEC["Secrets<br/>Windows DPAPI"]
        UPD["Updates<br/>asks GitHub, checks,<br/>swaps the exe"]
        PHO["Phones<br/>the Android app"]
    end
    PAD --> MW --> PG --> CF
    PG --> LIB & LAU & SHOP & ACC
    LIB --> SCAN & ACC
    LAU --> LIB
    PG --> TAS --> SHOP
    ACC --> SEC & WEB
    PG --> UPD
    MW --> PHO
    SHOP --> WEB
    CF --> PIC["Pictures<br/>download, disk, memory"] --> WEB
```

| File | Job |
|---|---|
| `Program.cs` | start, only one Medium at a time, graphics mode, crash log |
| `Core/Basics.cs` | texts in two languages, folders, saving, log, opening addresses, secrets |
| `Core/Stores.cs` | what Steam, Epic, GOG, itch.io, Minecraft and HoYoPlay left on the PC |
| `Core/Launchers.cs` | the same for Riot, Battle.net, Ubisoft Connect, EA app, Rockstar, Xbox, Amazon, Roblox, Wargaming and games with a launcher of their own |
| `Core/Library.cs` | joins everything into one list; `Launcher` |
| `Core/SteamAccount.cs` | sign-in, tokens, owned games |
| `Core/Web.cs` | requests; Steam's shop, news, achievements, art |
| `Core/Offers.cs` | what is free right now in four stores |
| `Core/Boost.cs` | priority, power plan and Steam's head start while a game runs |
| `Core/Ages.cs` | age ratings from Steam, by the rules of Medium Mini |
| `Core/Taste.cs` | answers of the introduction, suggestions, lowest price, play time per day |
| `Core/Region.cs` | the country prices are shown for, exchange rates |
| `Core/Updates.cs`, `UI/UpdateViews.cs` | look, check, unpack, swap; the pop-up |
| `Core/Setup.cs` | installing, removing, handing over to the installed copy |
| `UI/ShopWeb.cs`, `Pages/ShopWindow.cs`, `Core/ShopStep.cs` | Steam's shop inside Medium: the web page, the frame around it, how far the purchase is |
| `Core/Reports.cs` | reports to Sentry: what each kind may contain, what is taken out |
| `Core/Phones.cs`, `UI/PhoneLink.cs` | talking to the Android app ([protocol](../../android/PROTOCOL.md)) |
| `UI/Introduction.cs` | the introduction, "What fits today?", collections |
| `UI/Kit.cs` | the building blocks: text, buttons, `Tap`, `KeyCursor`, `Shelf`, the clock of all animation |
| `UI/Turning.cs` | the words below the covers that turn over, the age's seal |
| `UI/Cases.cs`, `UI/CoverFlow.cs` | draw cases and discs, place them in space |
| `UI/MainWindow.cs` | page stack, bar on top, keyboard and controller |
| `UI/Designer.cs`, `Core/Design.cs` | the case designer, designs and their codes, themes |
| `UI/Parcels.cs`, `UI/DiscMail.cs`, `Core/Parcel.cs`, `Core/Wrapping.cs` | what friends send each other, the package and its paper |
| `UI/StickerBoard.cs`, `UI/StickerFaces.cs`, `Core/Stickers.cs` | stickers on covers and packages |
| `UI/Overlays.cs` | opening, launch animation, dialogs, sign-in |
| `Pages/` | one file per page |
| `Shots.cs` | development only: runs a script and saves pictures, not in the release |

## From double-click to Home

```mermaid
sequenceDiagram
    actor U as You
    participant P as Program
    participant W as Window
    participant L as Library
    participant S as Store files
    participant N as Internet
    U->>P: open Medium.exe
    alt Medium already runs
        P->>W: "come to the front" (named pipe)
        P-->>U: second copy ends
    else first start
        P->>W: open, show the word "Medium"
        W->>L: look for games
        L->>S: read, beside the window's thread
        S-->>L: installed games
        L-->>W: the list
        W-->>U: Home, last game in the middle
        W->>N: pictures, shop, free games
        opt Steam is connected
            L->>N: owned games
            N-->>L: merged with the installed ones
        end
    end
```

Home is built behind the opening, so it stands there when the word goes. Without internet the installed games and all
pictures already saved are there.

## How a picture gets on a case

```mermaid
flowchart LR
    G["Game"] --> Q{"own cover<br/>chosen?"}
    Q -- yes --> F["file in Covers"]
    Q -- no --> A["ask Steam for the<br/>picture's address"] --> D{"already<br/>on disk?"}
    D -- no --> N["download"] --> C
    D -- yes --> C["decode at the<br/>size it is shown"]
    F --> C
    C --> M["draw onto the case:<br/>fold, gloss, material"] --> R["one finished picture<br/>kept in memory"] --> S["tilted by the<br/>graphics chip"]
```

All of it runs beside the window's thread. While pictures load, a small one or a blank case stands in.

> [!NOTE]
> Games from Epic, GOG and itch.io borrow Steam's pictures and texts if Steam has a game with **exactly the same name**
> (capital letters and punctuation aside). A game of the same name can in rare cases be another one. A cover of your own fixes that.

## Folder of Medium

`%LOCALAPPDATA%\Medium`

| File | Contents |
|---|---|
| `settings.json` | the settings, the answers of the introduction, the window's size, the name of the connected Steam account |
| `library.json` | favorites, hidden games, collections, own programs, own wishes, play time outside Steam |
| `playtime.json` | seconds played per day and game, for the week in Statistics |
| `power-plan.txt` | only while a game runs with the fastest power plan: the plan to give back |
| `steam-owned.json` | last known list of owned games, for starts without internet |
| `art.json`, `Art\` | addresses of pictures, the pictures |
| `ages.json` | age ratings, kept for a month |
| `Covers\` | covers you chose |
| `steam-*.secret` | the sign-in, encrypted by Windows |
| `phones.secret` | keys of paired phones, encrypted by Windows |
| `update.json`, `updates\` | what the last look found; a download while it is checked |
| `medium.log` | errors; starts anew at 512 KB |

Files are written beside the old one first and then swapped, so a crash leaves no half file.

## Switches for special cases

| Environment variable | Effect |
|---|---|
| `MEDIUM_SOFTWARE=1` | draws with the processor; the way out when a graphics driver shows a black window |
| `MEDIUM_HOME=D:\Medium` | keeps Medium's folder elsewhere |
| `MEDIUM_STEAM=D:\Steam` | Steam's folder, if the registry has the wrong one |
