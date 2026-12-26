# Interface

← [Medium for Windows](../README.md)

## Pages

```mermaid
stateDiagram-v2
    [*] --> Opening
    Opening --> Introduction: first time
    Introduction --> Home
    Opening --> Home
    Home --> Library: Tab / RB
    Library --> Shop: Tab / RB
    Shop --> Wishlist: Tab / RB
    Home --> Game: click a title, Y
    Library --> Game
    Shop --> Game
    Wishlist --> Game
    Game --> Home: Esc / B, back to where you were
    Home --> Search: Ctrl F / View
    Home --> Settings: Ctrl ,
    Home --> BigPicture: F11 / Menu
    BigPicture --> Home: F11 / Menu
```

The four pages of the bar stand side by side. Everything else lies on a stack, so Back always leads to the page before,
with the same game chosen and the same scroll position.

## Changing pages

Nothing jumps. The places slide the way they lie in the bar, the old one leaves while the new one comes, and the white line
under the bar glides along. A game's page rises, and sinks again on the way back. It takes 0.44 seconds and starts only when the
new page is built, so nothing of the movement is lost. A quick second change ends the first one at once.

Library, Shop and Wishlist are built once, in a quiet moment after the start, measured and drawn once unseen, and then only step forward
(`MainWindow.PlaceOf`, `Prepare`, `Settle`). Whatever arrives from the internet waits until nothing moves (`MainWindow.Calm`). A page that
no longer fits, e.g. after a new collection, says so with `Stale` and is built anew.

## Opening and introduction

The opening is the word "Medium" with one sound, in three ways that take turns: letter by letter out of the blur, turning up, or rising
(`UI/Word.cs`, `UI/Overlays.cs`). Settings → Look → Opening picks one, or a short fade. A click or a key ends it.

On the first start the word glides into "Welcome to Medium", with the covers of known games passing behind it, dimmed.
The introduction cannot be skipped by accident (`StepGuard` in `Core/Moves.cs`): a page takes "next" only 0.6 seconds after it
appeared, a held key and the second click of a double click do not count, and Esc, B and *Skip Everything* ask first.
One page asks about crash reports; passing it over is a no.

Small animations (`UI/Small.cs`) run once and stop. With less motion switched on, or Windows' own "Animation effects" off, they are left out.

## Below the covers

Name and play time turn over letter by letter in the direction of the covers (`Turning`). They are clipped to their own line, so they
never touch the covers or the words below. The white button stands exactly below the middle of the name (`Around`): left of it the age
rating, right of it the dice. The age is Medium Mini's seal, a shape and a colour for each group; a click says who rated the game and why.
A game without a rating shows no seal.

## The disc

The disc belongs to its case and has two sides: the printed one and the shiny one that is read. When a case comes to rest in the
middle, the disc slides out shiny side up, swings clear of the case, turns over and settles with its picture in front. Going back
it turns over again and disappears into the case. On the flight to a game's page and home it makes one whole turn more, and before a game
starts it goes back into its case. `Sheet.Disc` is the only place that knows this movement.

```mermaid
stateDiagram-v2
    direction LR
    Inside --> Out: case rests in the middle
    Out --> Turning
    Turning --> Inside: another game is chosen
    Turning --> OnGamePage: page opens, case and disc fly along
    OnGamePage --> Turning: back, disc returns behind its cover
```

## Your own cases

A design (`CaseDesign`) says what a case looks like: kind of case, color (the game's own or one of twelve), finish, spine, sticker, wear and disc.
There is one for all games and, if wanted, one for a single game, which then wins. `Designer` changes it over the whole window and shows the case at once, its parts on one side, its stickers on the other. Leaving it with changes asks first (`Dialog.Loses`), and so does sharing.

- **Stickers** go anywhere on the case, also the spine and the edges. They can stand on one game or on all cases at once; a game's own ones win, and so does a design of its own that brings a sticker. A saved look keeps them.
- **Themes** set case, disc and shelf together. Your own are kept next to the six that come with Medium.
- **A code** such as `M1-plain-2F6BDE-matte-spine-star-new-printed` carries a design from one computer to another. The Mac edition reads and writes the same one,
  so both have to change together. A code that is damaged or unknown is refused, never guessed.
- **The shelf** has its own settings: reflection, spacing, tilt, how fast the disc spins, background and its brightness.
- Every case brings its own reflection and is hidden by the one in front of it. The strip of light depends on the angle of the case, so it moves only while the case turns.

## Packages for friends

What goes to a friend is a disc in a square sleeve with a round window (`UI/DiscMail.cs`). *Share* on a game's page starts it, *Decorate Package* changes it:

- **Paper** (`Core/Wrapping.cs`): one of eleven colors, one of seven patterns, ribbon or none. As a code: `W1-5B45D6-dots-bow` or `…-nobow`.
- **Stickers** lie on it as on a cover; both use `UI/StickerBoard.cs`. The user's own pictures are not sent.
- The last package is remembered. Without a choice, the paper follows what is inside.
- The Mac edition and the page behind a link (`docs/open`) read the same code: change all three together, and never reuse a word. Medium 1.2.0 leaves out what it doesn't know.

## Mouse on Home

One notch of the wheel is one game; a touchpad's parts of a notch add up. A drag carries the covers along and lets them roll
on. A press without a drag chooses the cover under the pointer, or opens the one in the middle.

## Pop-up for updates

When a new version is there, one pop-up offers *Update*, *Later* and *Skip This Version*. It waits until no game runs, no other pop-up is open and Big Picture and the
introduction are closed. Settings → General has the switch, the version and *Look Now*.

## Arrow keys and controller

`KeyCursor` looks for the control that lies in the pressed direction. Up and down keep their column. Whatever is chosen
turns into a white panel with black content, covers grow instead.

```mermaid
flowchart LR
    K["key, stick or D-pad"] --> D{"a dialog open?"}
    D -- yes --> O["move only inside it"]
    D -- no --> F["nearest control<br/>in that direction"]
    F -- found --> C["choose it, scroll it into view"]
    F -- none --> S["stay, or go where<br/>the page says (Edge)"]
    M["mouse moves"] --> N["panel disappears"]
```

The controller is only read while Medium's window is in front, so a game never shares its buttons with Medium. Of several
controllers the one in use counts. If something is chosen no longer, or nothing yet, Enter and A first show what they would press.

## Rules for the look

These come from the Mac edition and hold here too:

- The games' art gives the colours. No coloured boxes, no flat black dialogs.
- One white thing at a time. No outlines or rings around what is chosen.
- Icons white, black on white panels.
- Home shows games and nothing else: no greeting, no numbers, no shelves. Free games and recommendations are in the Shop, "Never Played" is a filter of the Library.
- Discs carry art only, no names.
- Motion everywhere, and all of it can be switched off (Settings → Look → Motion). Windows' own setting "Animation effects" is read too: off means Medium holds still (not yet seen on real Windows).

> [!TIP]
> Text size goes up to 125 %. Pages were looked at with it in a 900 × 600 window; labels wrap instead of being cut off.

## Adding a page

1. A class derived from `Page` in `Pages/`, content inside a `Scroller`.
2. Everything that can be pressed is a `Tap` (or made by `Kit.Button`), so mouse, keys and controller work by themselves.
3. Texts always through `Text.L("Deutsch", "English")`.
4. Animate through `Clock`, never with a timer of your own: it respects the motion switch and rests when nothing moves.
