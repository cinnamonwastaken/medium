# Privacy

Medium has no server, no account of its own, no statistics and no crash reports. Both editions talk to the stores directly.

> For Medium for Windows every request is listed in [windows/docs/privacy.md](windows/docs/privacy.md). This page is about the Mac edition.

| Leaves the Mac | Goes to | When |
|---|---|---|
| Numbers and names of games, search text, language, country | Steam | pictures, texts, prices, news, free games |
| Search text and price limit from the shop's search | CheapShark | prices of Epic Games and GOG, free games |
| Your Steam sign-in | only Steam | library, friends, wishlist, achievements, downloads |
| The Steam number of a game | CheapShark | lowest price so far; its offer link opens only on your click |
| Invitations you send | Steam | only when you press the button |
| Your IP address | every server asked | unavoidable |

- The Steam sign-in is kept in the macOS Keychain. There is no sign-in for Epic Games, GOG or itch.io. Medium never sees your Steam password: you sign in by QR code.
- Play time, taste answers, collections and the settings of Medium Mini stay on the Mac, in `~/Library/Application Support/Medium`.
- Wine, DXMT and the Linux VM are downloaded from their makers' pages when you install them.
- Steam's data is shown as it comes, without any warranty. Nothing is passed on or sold.

**Deleting everything:** disconnect Steam in Settings, then delete Medium and `~/Library/Application Support/Medium`. That folder also holds
the Windows games installed through Medium.
