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
| Your games, play times, wishes, achievements, friends | your own paired phone, encrypted, in the local network | while the Medium app is open there |
| Your IP address | every server asked | unavoidable |

- The Steam sign-in is kept in the macOS Keychain. There is no sign-in for Epic Games, GOG or itch.io. Medium never sees your Steam password: you sign in by QR code.
- Play time, taste answers, collections and the settings of Medium Mini stay on the Mac, in `~/Library/Application Support/Medium`.
- Wine, DXMT and the Linux VM are downloaded from their makers' pages when you install them.
- Steam's data is shown as it comes, without any warranty. Nothing is passed on or sold.

## The Android app

The app talks to three places: your own Medium in the local network, Steam, and CheapShark.

- **Your computer.** Medium listens for phones (port 47630) only while one is paired or a pairing code is on the screen. Everything after the first
  greeting is encrypted with a key that only the two know; the greeting shows a random number of the phone. No server lies in between. The phone gets your
  games, play times, wishlist, achievements and friends' names from there, but never your Steam sign-in.
- **Steam and CheapShark** see numbers of games, search text, language, country and your IP address when you use the shop. With "Sale alerts" on, the
  phone asks Steam for the prices of your wishes about twice a day.
- **Windows games on the phone** lie in the app's own folder, where other apps cannot read them. With "Put on this phone" the phone asks your computer for that
  one game's folder, encrypted like everything else; Medium hands out nothing outside of it. A game itself may use the internet, as on any computer. Deleting the
  app deletes the games and their saves.
- The pairing key lies in Android's Keystore; on the Mac in a file only your user can read, on Windows encrypted by Windows. "Disconnect" on the phone and
  "Remove" in Medium delete it.
- No camera permission: the phone's own camera app reads the code. The clipboard is read only when you press "Paste code", and emptied afterwards. Bluetooth is only asked for when you turn the Bluetooth controller on.

**Deleting everything:** disconnect Steam in Settings, then delete Medium and `~/Library/Application Support/Medium`. That folder also holds
the Windows games installed through Medium.
