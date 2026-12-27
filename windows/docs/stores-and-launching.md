# Stores and launching

← [Medium for Windows](../README.md)

## Finding games

Medium only *reads* what the stores' own programs left behind. It never writes into their folders.

```mermaid
flowchart LR
    ST["Steam<br/>registry → libraryfolders.vdf<br/>→ appmanifest_*.acf"] --> SC
    EP["Epic Games<br/>ProgramData → Manifests/*.item"] --> SC
    GO["GOG<br/>registry: GOG.com/Games"] --> SC
    IT["itch.io<br/>apps/*/.itch/receipt.json.gz"] --> SC
    MC["Minecraft<br/>Store package or old launcher"] --> SC
    HY["HoYoPlay<br/>registry"] --> SC
    LA["Riot, Battle.net, Ubisoft, EA,<br/>Rockstar, Xbox, Amazon, Roblox …<br/>notes and Windows' list of programs"] --> SC
    SC["StoreScan"] --> M{{"Merge"}}
    ON["Steam account<br/>owned games"] --> M
    OW["your own programs"] --> M
    NO["favorites, hidden,<br/>play time, covers"] --> M
    M --> L["one list, sorted by name"]
```

| Store | Found | Play time | Not installed games |
|---|---|---|---|
| Steam | all library folders, also half-finished downloads | from Steam | with a connected account |
| Epic Games | installed games, no add-ons | counted by Medium | no |
| GOG | installed games, no add-ons | counted by Medium | no |
| itch.io | installed through the itch app, in its standard folder | counted by Medium | no |
| Minecraft | the launcher from the Microsoft Store, or the older one | counted by Medium | no |
| HoYoPlay | Genshin Impact, Honkai: Star Rail and others it installed | counted by Medium | no |
| Riot | League of Legends, VALORANT and what else the Riot Client installed | counted by Medium | no |
| Battle.net, Ubisoft Connect, EA app, Rockstar, Amazon Games | installed games | counted by Medium | no |
| Xbox | games from the Xbox app and the Microsoft Store | counted by Medium | no |
| Roblox, Wargaming, own launchers | Roblox, World of Tanks, Warframe, osu!, Path of Exile and others, by their name in Windows' list | counted by Medium | no |
| Own programs | the `.exe` you choose; a shortcut is followed to its `.exe` | counted by Medium | |

One damaged file only costs that one game, one broken store never the others.

> [!WARNING]
> - **itch.io:** if a download has several programs, Medium has to guess the game (name, folder depth, size). A wrong
>   guess can be replaced by adding the right `.exe` yourself.
> - **itch.io folders you moved** are not found; only the standard one is read.
> - **Riot, Battle.net, Ubisoft Connect, EA app, Rockstar, Xbox, Amazon, Roblox, Wargaming** likewise.
> - A game bought on Steam or Epic stands there only once, even if its maker's launcher notes it too.
> - **Minecraft and HoYoPlay** were built from descriptions on the web and not tried with the real launchers.
> - **Epic Games and GOG** change their files without notice. Then their games are missing until Medium is adapted.

## Starting a game

```mermaid
flowchart TB
    P(["Play"]) --> R{"which store?"}
    R -- Steam --> S["steam://rungameid/…"]
    R -- Epic --> E["com.epicgames.launcher://…"]
    R -- "GOG, itch.io, own" --> X["start the .exe<br/>in its folder"]
    R -- Minecraft --> MM["its launcher"]
    R -- HoYoPlay --> H["the game's own .exe<br/>(HoYoPlay cannot start<br/>a game directly)"]
    R -- "Riot, Battle.net,<br/>Rockstar" --> C["the launcher, told<br/>which game to start"]
    R -- "Ubisoft, Amazon" --> U["uplay://…<br/>amazon-games://…"]
    R -- Xbox --> XB["Windows, by the<br/>program's name"]
    R -- "EA, Roblox,<br/>own launcher" --> X
    S & E & X & MM & H & C & U & XB --> A["launch animation"]
    A --> W{"does it run?<br/>looked at every 2 s"}
    W -- "not for 3 minutes" --> G["stop waiting"]
    W -- yes --> Y["Medium minimizes"]
    Y --> Z{"still running?"}
    Z -- yes --> Z
    Z -- "no, twice in a row" --> B["add play time<br/>Medium comes back"]
```

How Medium notices that a game runs:

- **Steam:** the number under `RunningAppID` in the registry.
- **Epic, GOG, itch.io:** a program from the game's folder is running.
- **Minecraft:** its launcher, then the Java program from the `.minecraft` folder.
- **HoYoPlay:** as above. These games have anti-cheat, so the performance mode leaves them alone.
- **The launchers since 1.8.0:** a program from the game's own folder is running; the launcher itself does not count, it stays open. The performance mode leaves all of these games alone.
- **Battle.net** forgets the wish while it is still opening, so Medium repeats it every 5 seconds, for a minute at most.
- **Own programs:** exactly that program is running, because its folder may be Downloads.

## "Access denied"

Some programs may not be started by just anybody. Medium then does this:

- **Out of the Microsoft Store or the Xbox app:** the file itself is locked. Medium starts the program by its name, as the Start menu does.
- **Part of a launcher's game that Medium found:** adding it opens that game, which starts through its launcher.
- **Anything else:** Medium offers to start this one program as administrator. Windows asks each time. It can be switched on and off under More on the game's page. Medium itself never runs as administrator.

## What Medium does for a running game

| | What | Default |
|---|---|---|
| Games go first | the game's programs get the priority "above normal", Medium itself "below normal". While Medium starts a program it stands at normal, so the lowered priority does not pass on | on |
| Keep Steam ready | starts Steam without its window (`steam.exe -silent`) when the page of an installed Steam game stays open for a second; or with Medium; or never | on the page |
| Fastest power plan | Windows' "High performance" while a game runs, only when plugged in | off, because it changes something in Windows |
| Windows Game Mode | Windows does it itself; Medium shows whether it is on and opens the page | |

- A game that chose its own priority keeps it. Games with Easy Anti-Cheat, BattlEye, GameGuard, XIGNCODE or similar in their folder are not touched.
- The user's own power plan is written down first and given back when the game ends, when Medium closes, when Windows shuts down or signs off, or at the next start after a crash.
- Medium does not slow down Steam or games started without Medium.

> [!NOTE]
> Expect a quicker start, above all when Steam was closed. More frames only where other programs compete with the game.

> [!NOTE]
> Installing and removing is done by the store: Medium opens Steam's own dialog (`steam://install/…`). Medium doesn't
> download games itself.

## Connecting Steam

```mermaid
sequenceDiagram
    actor U as You
    participant M as Medium
    participant S as Steam
    participant H as Steam app on the phone
    M->>S: start a sign-in by QR code
    S-->>M: address for the code
    M-->>U: shows the code
    U->>H: scan and confirm
    H->>S: yes, that's me
    loop every few seconds
        M->>S: confirmed yet?
        opt code got old
            S-->>M: new address, Medium draws a new code
        end
    end
    S-->>M: tokens
    M->>M: encrypt with Windows (DPAPI)
    M->>S: owned games, wishlist
```

Medium never sees the password. *Disconnect* deletes the tokens on this PC; to end the sign-in on Steam's side as well,
use *Manage devices* in the Steam app.

> [!CAUTION]
> The tokens open your Steam account. Windows ties them to your user account, but any program running as you could ask
> Windows for them, as with every launcher and browser. Never pass on the folder `%LOCALAPPDATA%\Medium`.

## Shop and free games

| Part | Source | Remark |
|---|---|---|
| Discover, search, game pages | Steam's public store data | official shop, unofficial interface |
| Currently free | Steam; Epic Games and GOG through CheapShark | kept for an hour; for a minute if a store did not answer |
| Country for prices | Settings → General, otherwise Windows' own region | Steam answers with its real price there; CheapShark only knows dollars, so those are converted at the European Central Bank's daily rate and carry a ≈ |
| Wishlist | Steam's with a connected account, otherwise Medium's own | |
| Buying and claiming | the store's page in your browser | Medium never handles payments |

> [!WARNING]
> Steam's addresses come without a promise and can stop without warning. Medium then names the store that didn't answer.
> CheapShark may be used freely as long as offers open through its links: don't replace them with the stores' own.
> It names no end date, so Medium shows only what became free within the last 8 days.
