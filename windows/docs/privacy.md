# Privacy

← [Medium for Windows](../README.md)

Medium has no server, no account of its own, no statistics, and sends [reports to the developer](../../PRIVACY.md#crash-reports) only after you say yes. It talks to Steam directly, to CheapShark for the free games of Epic and GOG and the lowest price of a game, to the European Central Bank for exchange rates, and to GitHub to look for updates.

```mermaid
flowchart LR
    M["Medium<br/>on your PC"]
    M -- "game number or search text<br/>language, country" --> S["Steam"]
    M -- "only when connected:<br/>your token" --> S
    M -- "a game's Steam number" --> C["CheapShark"]
    M -- "a game's name, when you search for a cover" --> K["Wikipedia"]
    M -- "nothing but the request" --> B["European Central Bank"]
    M -- "nothing but the request" --> G["GitHub<br/>updates"]
    M -. "never" .-x X["anyone else"]
```

| Leaves the PC | Goes to | When |
|---|---|---|
| Names of your games from other stores **and of your own programs** | Steam's search | once per game, to find its picture |
| Number of a game you don't own | CheapShark | when you open its page, for the lowest price ever |
| Name of a game | Steam and Wikipedia (Wikimedia) | only when you search for a cover |
| Nothing but the request itself | European Central Bank | at most twice a day, for exchange rates |
| Nothing but the request itself | GitHub | when Medium opens and once an hour while it is open (and when you press "Look Now"), for `medium-update.json`; the new version only when you press "Update". No version number and no id go along |
| Addresses of pictures of free games | the picture's host, as CheapShark names it | when "Currently Free" shows them |
| Steam's numbers for the genres and words you chose | Steam | to find games for you; without your name or your other answers |
| Numbers of Steam games | Steam | pictures, texts, news, achievements, age ratings |
| Search text | Steam | while you type in the search |
| Search text, price limit, order and "only on sale" from the shop's search | Steam and CheapShark | prices at Steam, Epic Games and GOG |
| Kind of game chosen in the shop's filters | Steam | only when you choose one |
| Your sign-in token | Steam only | owned games, wishlist, achievements, Workshop |
| The number of a game with a Workshop, what you search there, what you subscribe to or end | Steam, with your sign-in | its Workshop on the game's page and in its window |
| What you do on Steam's shop page | Steam, and whoever you pay with (such as PayPal or your bank) | when you press "Buy" or "Store Page". Medium shows the page as it is and reads only its address; while you are at the payment step it asks Steam every 15 seconds whether the game is yours. If you are signed in to Steam in Medium, Medium asks Steam for a short-lived sign-in for its shop and checkout pages and sets it as a cookie there, so that you don't have to sign in twice; it goes to Steam only |
| Addresses of pages in that window | Microsoft, as with Edge | the window is Windows' own WebView2, whose SmartScreen warns of dangerous pages |
| The Steam number of a friend, and of a game when you compare | Steam | the Friends page: who is online, shared games, achievements |
| Language, country | Steam | texts and prices; taken from Windows |
| Your games, play times, wishes, achievements, friends | your own paired phone, encrypted, in the local network | while the Medium app is open there |
| A report to the developer | Sentry (EU), its title also Discord (USA) | only the kinds you said yes to, or one you send yourself or agree to when something went wrong; [what is in it](../../PRIVACY.md#crash-reports) |
| IP address | every store asked | unavoidable with any request |

- The Shop and the wishlist are loaded shortly after the start, so that they open without waiting.
- With "Tell me about sales" on (off at first), Medium asks Steam for the prices of your wishes every three hours while it is open and no game runs. The message comes from Windows on this PC, not from a server.
- The look for updates can be switched off: Settings → General.
- Every kind of report is off until you say yes, and can be switched off again there.
- The shop window keeps its own cookies and its own sign-in in `%LOCALAPPDATA%\Medium\Shop`, apart from your browser. Settings → Stores → "Steam's shop in Medium" → "Forget" removes them, and so does disconnecting Steam. Once opened, the engine behind it runs on unseen until Medium closes, because sign-ins such as PayPal's only last that long. It saves no passwords and no card numbers, and its crash reports are not sent to Microsoft.
- All requests are encrypted (https). Outside that window, cookies are neither kept nor sent, except the token Steam itself asks for when renewing the sign-in.
- Medium identifies itself as `Medium/1.0 (Windows)`, and as `Medium` when it looks for updates, without anything about you.
- The Steam sign-in appears in your account's device list as "Medium (Windows)".
- Without a paired phone, or a pairing code on the screen, Medium does not listen in the network. The keys of paired phones are encrypted by Windows (`phones.secret`). More: [the Android app](../../PRIVACY.md#the-android-app).
- What you share with a friend (a game, a collection, a look, a gift) is a text, as a link or as a file. It holds your words, the name you typed, the games in it, a gift's design and stickers, and the paper and stickers of the package. Where it goes is up to you.
  The link leads to a small page on GitHub. The gift stands behind the `#`, a part browsers do not send: GitHub sees that somebody opens the page, not what is in it. The page has no cookies, loads nothing from elsewhere and hands the link on to Medium.
- Your own pictures for stickers stay on this computer, as small copies made anew (without the place or time a photo carries). They do not go along with gifts.
- So that links and files of friends open, Medium writes itself down as the program for `medium:` links and `.medium` files, for your user only (`HKEY_CURRENT_USER\Software\Classes`).
- Tokens never go into the log.
- Your name, taste, collections and play time per day stay on the PC.

> [!IMPORTANT]
> `medium.log` can contain folder names, and with them your Windows user name. Have a look before you send it to someone.

**Deleting everything:** Settings → Stores → *Disconnect*, then delete `%LOCALAPPDATA%\Medium`, `%TEMP%\.net\Medium`
(graphics libraries the exe unpacks) and `Medium.exe`. The entry "Medium (Windows)" in your Steam account's device list stays until you remove
it there.
