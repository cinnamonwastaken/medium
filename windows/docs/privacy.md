# Privacy

← [Medium for Windows](../README.md)

Medium has no server, no account of its own, no statistics and no crash reports. It talks to Steam directly, to CheapShark for the free games of Epic and GOG and the lowest price of a game, to the European Central Bank for exchange rates, and to GitHub to look for updates.

```mermaid
flowchart LR
    M["Medium<br/>on your PC"]
    M -- "game number or search text<br/>language, country" --> S["Steam"]
    M -- "only when connected:<br/>your token" --> S
    M -- "a game's Steam number" --> C["CheapShark"]
    M -- "nothing but the request" --> B["European Central Bank"]
    M -- "nothing but the request" --> G["GitHub<br/>updates"]
    M -. "never" .-x X["anyone else"]
```

| Leaves the PC | Goes to | When |
|---|---|---|
| Names of your games from other stores **and of your own programs** | Steam's search | once per game, to find its picture |
| Number of a game you don't own | CheapShark | when you open its page, for the lowest price ever |
| Nothing but the request itself | European Central Bank | at most twice a day, for exchange rates |
| Nothing but the request itself | GitHub | at most once a day (and when you press "Look Now"), for `medium-update.json`; the new version only when you press "Update". No version number and no id go along |
| Addresses of pictures of free games | the picture's host, as CheapShark names it | when "Currently Free" shows them |
| Steam's numbers for the genres and words you chose | Steam | to find games for you; without your name or your other answers |
| Numbers of Steam games | Steam | pictures, texts, news, achievements, age ratings |
| Search text | Steam | while you type in the search |
| Your sign-in token | Steam only | owned games, wishlist, achievements |
| Language, country | Steam | texts and prices; taken from Windows |
| Your games, play times, wishes, achievements, friends | your own paired phone, encrypted, in the local network | while the Medium app is open there |
| IP address | every store asked | unavoidable with any request |

- The Shop and the wishlist are loaded shortly after the start, so that they open without waiting.
- The look for updates can be switched off: Settings → General.
- All requests are encrypted (https). Cookies are neither kept nor sent, except the token Steam itself asks for when renewing the sign-in.
- Medium identifies itself as `Medium/1.0 (Windows)`, and as `Medium` when it looks for updates, without anything about you.
- The Steam sign-in appears in your account's device list as "Medium (Windows)".
- Without a paired phone, or a pairing code on the screen, Medium does not listen in the network. The keys of paired phones are encrypted by Windows (`phones.secret`). More: [the Android app](../../PRIVACY.md#the-android-app).
- Tokens never go into the log.
- Your name, taste, collections and play time per day stay on the PC.

> [!IMPORTANT]
> `medium.log` can contain folder names, and with them your Windows user name. Have a look before you send it to someone.

**Deleting everything:** Settings → Stores → *Disconnect*, then delete `%LOCALAPPDATA%\Medium`, `%TEMP%\.net\Medium`
(graphics libraries the exe unpacks) and `Medium.exe`. The entry "Medium (Windows)" in your Steam account's device list stays until you remove
it there.
