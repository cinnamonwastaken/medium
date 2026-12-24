# Privacy

← [Medium for Windows](../README.md)

Medium has no server, no account of its own, no statistics and no crash reports. It talks to Steam directly, and to CheapShark for the free games of Epic and GOG.

```mermaid
flowchart LR
    M["Medium<br/>on your PC"]
    M -- "game number or search text<br/>language, country" --> S["Steam"]
    M -- "only when connected:<br/>your token" --> S
    M -- "nothing but the request" --> C["CheapShark"]
    M -. "never" .-x X["anyone else"]
```

| Leaves the PC | Goes to | When |
|---|---|---|
| Names of your games from other stores | Steam's search | once per game, to find its picture |
| Numbers of Steam games | Steam | pictures, texts, news, achievements |
| Search text | Steam | while you type in the search |
| Your sign-in token | Steam only | owned games, wishlist, achievements |
| Language, country | Steam | texts and prices; taken from Windows |
| IP address | every store asked | unavoidable with any request |

- All requests are encrypted (https). Cookies are neither kept nor sent, except the token Steam itself asks for when renewing the sign-in.
- Medium identifies itself as `Medium/1.0 (Windows)`, without anything about you.
- The Steam sign-in appears in your account's device list as "Medium (Windows)".
- Tokens never go into the log.

> [!IMPORTANT]
> `medium.log` can contain folder names, and with them your Windows user name. Have a look before you send it to someone.

**Deleting everything:** Settings → Stores → *Disconnect*, then delete `%LOCALAPPDATA%\Medium` and `Medium.exe`.
