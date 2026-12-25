# Privacy

← [Medium for Windows](../README.md)

Medium has no server, no account of its own, no statistics and no crash reports. It talks to Steam directly, and to CheapShark for the free games of Epic and GOG and the lowest price of a game.

```mermaid
flowchart LR
    M["Medium<br/>on your PC"]
    M -- "game number or search text<br/>language, country" --> S["Steam"]
    M -- "only when connected:<br/>your token" --> S
    M -- "a game's Steam number" --> C["CheapShark"]
    M -. "never" .-x X["anyone else"]
```

| Leaves the PC | Goes to | When |
|---|---|---|
| Names of your games from other stores **and of your own programs** | Steam's search | once per game, to find its picture |
| Number of a game you don't own | CheapShark | when you open its page, for the lowest price ever |
| Addresses of pictures of free games | the picture's host, as CheapShark names it | when "Currently Free" shows them |
| Steam's numbers for the genres and words you chose | Steam | to find games for you; without your name or your other answers |
| Numbers of Steam games | Steam | pictures, texts, news, achievements, age ratings |
| Search text | Steam | while you type in the search |
| Your sign-in token | Steam only | owned games, wishlist, achievements |
| Language, country | Steam | texts and prices; taken from Windows |
| Your games, play times, wishes, achievements, friends | your own paired phone, encrypted, in the local network | while the Medium app is open there |
| IP address | every store asked | unavoidable with any request |

- The Shop and the wishlist are loaded shortly after the start, so that they open without waiting.
- All requests are encrypted (https). Cookies are neither kept nor sent, except the token Steam itself asks for when renewing the sign-in.
- Medium identifies itself as `Medium/1.0 (Windows)`, without anything about you.
- The Steam sign-in appears in your account's device list as "Medium (Windows)".
- Without a paired phone, or a pairing code on the screen, Medium does not listen in the network. The keys of paired phones are encrypted by Windows (`phones.secret`). More: [the Android app](../../PRIVACY.md#the-android-app).
- Tokens never go into the log.
- Your name, taste, collections and play time per day stay on the PC.

> [!IMPORTANT]
> `medium.log` can contain folder names, and with them your Windows user name. Have a look before you send it to someone.

**Deleting everything:** Settings → Stores → *Disconnect*, then delete `%LOCALAPPDATA%\Medium`, `%TEMP%\.net\Medium`
(graphics libraries the exe unpacks) and `Medium.exe`. The entry "Medium (Windows)" in your Steam account's device list stays until you remove
it there.
