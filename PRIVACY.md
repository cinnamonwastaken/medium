# Privacy

Medium has no server, no account of its own, no statistics, and sends [reports to the developer](#crash-reports) only after you say yes. It talks to the stores directly, and to GitHub to look for updates.

> For Medium for Windows every request is listed in [windows/docs/privacy.md](windows/docs/privacy.md). This page is about the Mac edition.

| Leaves the Mac | Goes to | When |
|---|---|---|
| Numbers and names of games, search text, language, country | Steam | pictures, texts, prices, news, free games |
| Search text and price limit from the shop's search | CheapShark | prices of Epic Games and GOG, free games |
| Your Steam sign-in | only Steam | library, friends, wishlist, achievements, downloads |
| The Steam number of a game | CheapShark | lowest price so far; its offer link opens only on your click |
| Nothing but the request itself | European Central Bank | exchange rates, at most twice a day; the country chosen under Settings → General goes only to Steam |
| Nothing but the request itself (the program calls itself "Medium") | GitHub | at most once a day (and when you press "Look now"), for `medium-update.json`; the new version only when you press "Update". No version number and no id go along. From 1.0.4 on |
| A report to the developer | Sentry (EU) | only the kinds you said yes to, when one of them happens, or when you send one yourself |
| Invitations you send | Steam | only when you press the button |
| Your games, play times, wishes, achievements, friends | your own paired phone, encrypted, in the local network | while the Medium app is open there |
| Your IP address | every server asked | unavoidable |

- The Steam sign-in is kept in the macOS Keychain. There is no sign-in for Epic Games, GOG or itch.io. Medium never sees your Steam password: you sign in by QR code.
- What you share with a friend (a game, a collection, a look, a gift) is a text, as a link or as a file. It holds your words, the name you typed, the games in it, a gift's design and stickers, and the paper and stickers of the package. Where it goes is up to you.
  The link leads to a small page on GitHub. The gift stands behind the `#`, a part browsers do not send: GitHub sees that somebody opens the page, not what is in it. The page has no cookies, loads nothing from elsewhere and hands the link on to Medium.
- Your own pictures for stickers stay on this computer, as small copies made anew (without the place or time a photo carries). They do not go along with gifts.
- The look for updates can be switched off: Settings → General.
- Play time, taste answers, collections and the settings of Medium Mini stay on the Mac, in `~/Library/Application Support/Medium`.
- Signing out of Steam also removes the list of your games and a saved Web API key.
- Wine, DXMT and the Linux VM are downloaded from their makers' pages when you install them.
- Steam's data is shown as it comes, without any warranty. Nothing is passed on or sold.

## Crash reports

And other reports to the developer. All of them are off until you say yes. Medium for Mac and Windows shows once, after an update that changes them or in the introduction, exactly what each kind contains; since 1.7.0 they hold more, so everybody is asked again, and nothing new goes along before that; you choose each on its own, and can change it under Settings → Privacy at any time. Closing the question without an answer means no. Medium for Android knows only the first kind (Settings).

| Kind | What is in it |
| --- | --- |
| Crashes of Medium | which error and where in the program, Medium's and the system's version, the Mac's or phone's model, the time. Since 1.7.0 also Medium's last steps from a fixed list, Medium's settings, chip, memory and free storage in rough steps; Mac: the version of Wine and DXMT; Windows: graphics chip and its driver's version |
| When something doesn't work | what failed (a start, an installation, an update; on the Mac also when Medium hangs), the error code and message, and the same details as above. Mac: error lines of Wine and DXMT from the game's log, Medium's last steps from a fixed list, chip, memory, display rate, power and heat. Windows: the game's store |
| How smoothly games run (Mac) | after each round: frame rate, slowest 1 %, stutters, length, the game's settings in Medium, graphics interface, chip, memory, display rate, power and heat |
| Which game it's about | name and Steam number along with the kinds above, only for games from Steam |
| Random number | made at random after your yes, so that many reports from one Medium can be told from one report each from many. It is made from nothing about you or your computer, is deleted with a no, and can be renewed in Settings |

- **Asked when it happens:** after a crash of Medium, a start or an installation that failed, Medium asks whether one report may go, if the kinds above do not cover it already. The question shows everything in the report; without a press on "Send" nothing leaves. After a crash the Mac edition reads the kind of error and the places in the code from the file macOS wrote about it; the Windows edition keeps the same in a file of its own until the next start. The question can be switched off in it or in Settings.
- **A problem you report yourself** goes out when you press "Send Report", also when everything else is off. It holds what you chose and wrote, the name of a Steam game, its settings, last measurements and error lines, and the details about the computer from the table.
- **Never:** your name, your Steam account, passwords, folders, files, pictures of the screen. Quoted texts, paths, links, addresses and long numbers are taken out of messages before anything leaves.
- **Where:** [Sentry](https://sentry.io), a service that collects error reports for developers, on servers in the EU. [Sentry keeps](https://docs.sentry.io/security-legal-pii/security/data-retention-periods/) errors for at most 90 days and measurements for 30.
- **Who:** the developer of Medium. As with every request the server sees your IP address; it is not part of the report, and the projects are set not to keep it.

## The Android app

The app talks to four places: your own Medium in the local network, Steam, CheapShark and GitHub. A fifth, Sentry, gets [crash reports](#crash-reports) only after you say yes.

- **Your computer.** Medium listens for phones (port 47630) only while one is paired or a pairing code is on the screen. Everything after the first
  greeting is encrypted with a key that only the two know; the greeting shows the phone's Medium id and a random number. No server lies in between. The phone gets your
  games, play times, wishlist, achievements and friends' names from there, but never your Steam sign-in.
- **Steam and CheapShark** see numbers of games, search text, language, country and your IP address when you use the shop. With "Sale alerts" on, the
  phone asks Steam for the prices of your wishes about twice a day.
- **GitHub** gets one request a day at most by itself (and when you press "Look now") for `medium-update.json`, while the app is in front, and the new app only when you press "Update". The app calls
  itself "Medium"; no version and no id go along. Android itself asks you to confirm the installation. Switch it off in Settings. From 0.5.0 on.
- **Steam on the phone** (only if you sign in there). You type your account name and password in Medium; the password is encrypted with Steam's key, goes to Steam only and is not kept. You then confirm in Steam's app or with a code. Medium then talks to Steam's
  servers directly, names itself with the phone's model ("Medium (A024)"), and gets your library, wish list, friends, achievements and the games you download.
  The key Steam hands out lies encrypted by Android's Keystore; the list of games lies in the app's folder. "Sign out" deletes both from the phone; in Steam's app, under
  authorised devices, you can take the permission back as well. News of a game come from Steam, its lowest price ever from CheapShark (only the game's number is sent).
- **Windows games on the phone** lie in the app's own folder, where other apps cannot read them. With "Put on this phone" the phone asks your computer for that
  one game's folder, encrypted like everything else; Medium hands out nothing outside of it. A game itself may use the internet, as on any computer. Deleting the
  app deletes the games and their saves.
- The pairing key lies in Android's Keystore; on the Mac in a file only your user can read, on Windows encrypted by Windows. "Disconnect" on the phone and
  "Remove" in Medium delete it.
- No camera permission: the phone's own camera app reads the code. The clipboard is read only when you press "Paste code", and emptied afterwards. Bluetooth is only asked for when you turn the Bluetooth controller on.

**Deleting everything:** disconnect Steam in Settings, then delete Medium and `~/Library/Application Support/Medium`. That folder also holds
the Windows games installed through Medium.
