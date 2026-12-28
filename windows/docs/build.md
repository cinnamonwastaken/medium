# Building and releasing

← [Medium for Windows](../README.md)

## One command

```bash
ci/build-windows.sh
```

```mermaid
flowchart LR
    T["276 tests"] --> P["dotnet publish<br/>Release, win-x64"] --> C{"checks"}
    C -- "x86-64, no console,<br/>one file, no home folder<br/>or e-mail inside" --> Z["exe + read-me<br/>+ licences"] --> D["build/dist/<br/>Medium-Setup.exe,<br/>Medium-Windows.zip"]
    C -- anything wrong --> X["stops, nothing<br/>is packed"]
```

Works on a Mac, Linux and in Git Bash on Windows (only tried on a Mac). `MEDIUM_OFFLINE=1` uses only packages already on the computer.

| Part of the exe | Why |
|---|---|
| .NET inside (`SelfContained`) | nobody has to install .NET |
| one compressed file | easy to pass on; unpacks its graphics libraries to a temporary folder at the first start |
| no trimming | Avalonia needs parts a trimmer would remove; the price is size (about 49 MB) |
| `PathMap`, no debug files | no folder names of the build computer |

## Developing

```bash
dotnet test windows/Tests
```

```bash
dotnet run --project windows/Medium
```

The program also opens on a Mac. There it finds no stores (except through `MEDIUM_STEAM`), keeps no sign-in and starts no games.
If only a newer .NET is installed than 10, put `DOTNET_ROLL_FORWARD=Major` in front.

Pictures of pages without a hand on the mouse, development build only:

```bash
dotnet run --project windows/Medium -- --shots script.txt pictures
```

with a script like

```
size 1240 800
ready
shot home
settings look
wait 800
shot settings
```

Frame times of the covers in a real window, on Windows. Build in Release with `-p:DefineConstants=DEBUG` (which puts the script
tool in) and set `MEDIUM_HOME` to a folder of its own:

```
onscreen
ready
wait 4500
bench
swipe
```

`swipe` also checks that a drag and the wheel lead where they should, `turns` measures every change of pages, `hit Name`
tells whether a click on a control reaches it. A movement is looked at in slow motion, all pictures on one sheet:

```
hold
place library
burst library 9 60
```

> [!NOTE]
> With the screen asleep Windows draws about 4 pictures a second; numbers from then mean nothing.

## Assets

| Asset | Made by |
|---|---|
| `Assets/Fonts` | `ci/windows-fonts.py` from the Mac edition's variable Bricolage Grotesque: Avalonia needs one file per weight. Renamed, because the licence wants modified fonts to be recognisable |
| `Assets/medium.ico` | `ci/windows-icon.py` |
| `Assets/Icons` | Phosphor icons, copied from `launcher/Resources/Icons`, only the ones used |

## A new version

- [ ] Raise `Version` in `windows/Medium/Medium.csproj`
- [ ] Raise `RuntimeFrameworkVersion` to the newest .NET 10

> [!CAUTION]
> .NET is *inside* the exe. Security updates from Windows Update don't reach it: whoever passes on Medium has to build it anew
> when .NET 10 gets one.

- [ ] `ci/build-windows.sh`
- [ ] Open the exe on a real Windows PC and go through the list in [status.md](status.md)
- [ ] `ci/release-info.sh`, and attach `medium-update.json` to the release with all three packages (below)

## The installer

`Medium-Setup.exe` is `Medium.exe` under another name; `Core/Setup.cs` does the rest, without an administrator.

- It puts Medium into `%LOCALAPPDATA%\Programs\Medium`, one shortcut on the desktop, one in the start menu, and an entry in Windows' list of apps.
- Opened by hand it shows a window of its own (`UI/SetupWindow.cs`): install, update or install again, with the icon on the desktop as a choice. Its size is pinned on purpose: without that the window came up empty in tests.
- There is one place only: updates swap the file there. A loose `Medium.exe` from 1.6.0 on hands over to an installed one that is newer, or replaces an older one.
- 1.5.0 and older know nothing of it. Whoever used one runs the installer once and deletes the old file.
- `Medium-Windows.zip` stays: older versions update from it.

## Updates

Medium reads `medium-update.json` from the newest release (`releases/latest/download/`). The same file serves all three apps.
`ci/release-info.sh` writes it to `build/dist/`, and it is uploaded with every release. The notes come from `changelog.json`, the one list of what is new:
both apps show it, and `ci/changelog.py` makes `CHANGELOG.md` out of it and stops a build whose version has no entry. Versions come from the
sources, sizes and checksums from the packages in `build/dist/`. The Mac's version and minimum system come
from `ci/build-app.sh`: build the packages again after raising a version.

```json
{
  "format": 1,
  "notes": { "en": "What is new", "de": "Was neu ist" },
  "mac":     { "version": "1.1.0", "file": "Medium.dmg", "size": 1, "sha256": "64 hex digits", "minimum": "27.0" },
  "windows": { "version": "1.1.0", "file": "Medium-Windows.zip", "size": 1, "sha256": "64 hex digits" },
  "android": { "version": "0.5.1", "code": 7, "file": "Medium-Android.apk", "size": 1, "sha256": "64 hex digits" }
}
```

The numbers above are only an example of the form. Each app takes its own part and ignores a file that is damaged or has another format.

```mermaid
flowchart LR
    L["at every start<br/>and every hour:<br/>ask GitHub"] --> N{"newer?"}
    N -- yes --> O["offer"] -- "Update" --> D["download"] --> C{"size, SHA-256,<br/>version right?"}
    C -- yes --> S["put in place,<br/>start anew"]
    C -- no --> X["throw away"]
```

> [!IMPORTANT]
> To get rid of "Windows protected your PC" the exe needs a code-signing certificate (paid, issued to a person or company).
> Until then every new version starts without a reputation.
