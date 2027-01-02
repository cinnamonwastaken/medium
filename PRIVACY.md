# Privacy

Medium has no server, no account of its own, no statistics, and sends [reports to the developer](#crash-reports) only after you say yes. It talks to the stores directly, and to GitHub to look for updates.

> For Medium for Windows every request is listed in [windows/docs/privacy.md](windows/docs/privacy.md). This page is about the Mac edition.

| Leaves the Mac | Goes to | When |
|---|---|---|
| Numbers and names of games, search text, language, country | Steam | pictures, texts, prices, news, free games |
| Search text, price limit, order and "only on sale" from the shop's search | Steam and CheapShark | prices at Steam, Epic Games and GOG, free games |
| Kind of game chosen in the shop's filters | Steam | only when you choose one |
| Your Steam sign-in | only Steam | library, friends, wishlist, achievements, downloads, Workshop |
| The number of a game with a Workshop, what you search there, what you subscribe to or end | Steam, with your sign-in | its Workshop on the game's page and in its window; pictures come from Steam's servers |
| What you do on Steam's shop page | Steam, and whoever you pay with (such as PayPal or your bank) | when you press "Buy". Medium shows the page as it is and reads only its address; while you are at the payment step it asks Steam every 15 seconds whether the game is yours. If you are signed in to Steam in Medium, Medium asks Steam for a short-lived sign-in for its shop and checkout pages and sets it as a cookie there, so that you don't have to sign in twice; it goes to Steam only. The window keeps its own cookies, also those of payment services; they go when you sign out of Steam in Medium |
| The Steam number of a game | CheapShark | lowest price so far; its offer link opens only on your click |
| The name of a game, when you press "Find a Cover" or "Search" beside it | Steam and Wikipedia (Wikimedia) | pictures for its case; what you choose is stored on your device |
| Nothing but the request itself | European Central Bank | exchange rates, at most twice a day; the country chosen under Settings → General goes only to Steam |
| Nothing but the request itself (the program calls itself "Medium") | GitHub | when Medium opens and once an hour while it is open (and when you press "Look now"); up to 1.10.0 (Android 0.8.0) at most once a day, for `medium-update.json`; the new version only when you press "Update". No version number and no id go along. From 1.0.4 on |
| A report to the developer | Sentry (EU), its title also Discord (USA) | only the kinds you said yes to, when one of them happens, or when you send one yourself |
| Invitations you send | Steam | only when you press the button |
| Your games, play times, wishes, achievements, friends | your own paired phone, encrypted, in the local network | while the Medium app is open there |
| Your IP address | every server asked | unavoidable |

- The Steam sign-in is kept in the macOS Keychain. There is no sign-in for Epic Games, GOG or itch.io. Medium never sees your Steam password: you sign in by QR code.
- What you share with a friend (a game, a collection, a look, a gift) is a text, as a link or as a file. It holds your words, the name you typed, the games in it, a gift's design and stickers, and the paper and stickers of the package. Where it goes is up to you.
  The link leads to a small page on GitHub. The gift stands behind the `#`, a part browsers do not send: GitHub sees that somebody opens the page, not what is in it. The page has no cookies, loads nothing from elsewhere and hands the link on to Medium.
- Your own pictures for stickers stay on this computer, as small copies made anew (without the place or time a photo carries). They do not go along with gifts.
- The look for updates can be switched off: Settings → General.
- Play time, taste answers, collections, your marks (Playing, Finished, Later) and the settings of Medium Mini stay on the Mac, in `~/Library/Application Support/Medium`.
- Pictures you take of a game lie in your Pictures folder, under `Medium`. Only the game is in them, and they go nowhere.
- Signing out of Steam also removes the list of your games and a saved Web API key.
- Wine, DXMT and the Linux VM are downloaded from their makers' pages when you install them.
- Steam's data is shown as it comes, without any warranty. Nothing is passed on or sold.

## Crash reports

And other reports to the developer. All of them are off until you say yes. Medium for Mac, Windows and Android asks once, in the introduction or after an update that changes what reports hold. You can allow all, allow none, or choose one by one (crashes and errors, performance, name of the game; Android also screen recordings), and change it at any time (Mac and Windows: Settings → Privacy; Android: Settings).

**From Mac and Windows 1.14.0 and Android 0.11.0 on, a short notice about reports also goes to Discord, so everybody is asked again.** Without that yes nothing goes there; leaving the question without an answer counts as no to everything new.

**From Android 0.13.0 on, recordings of Medium's own pages are possible, with all texts and pictures covered, so everybody is asked again.** They are a choice of their own ("Allow All" includes them) and do not exist on Mac and Windows.

| Kind | What is in it |
| --- | --- |
| Crashes and errors: Medium | which error and where in the program, the versions of Medium and the system, the model, chip or processor, memory, free storage in rough steps, Medium's settings, its last steps from a fixed list, the time. Mac: also the versions of Wine and DXMT. Windows: also the graphics chip and its driver. Android: also the version of the Windows engine; the last crash is read from Android's own note about why the app ended |
| Crashes and errors: games, installations and downloads that fail | what failed (also when Medium hangs, or a game crashes on the phone), the error code and message, how long it took until then, error lines of the parts that translate the game (Wine, DXMT, DXVK, vkd3d-proton; Android from 0.13.0 on also Mesa for OpenGL, and those of games written in Java), and everything from the line above. Also display rate, power and heat; Mac and Windows: how much memory Medium uses, how long it has been open, how many displays there are and whether it fills the screen; Mac: the game's settings in Medium, whether it is a 32-bit or 64-bit game, its engine and anti-cheat; Windows: the game's store; Android: graphics chip and driver |
| Performance: how smoothly games run (Mac) | after each round: frame rate, slowest 1 %, stutters, length, the game's settings in Medium, graphics interface, chip, memory, display rate, power and heat |
| Performance: how long things take | how long opening Medium, starting a game, and pages that came slowly took, with the steps of a start (preparing, Steam or the store, Windows) and whether it worked. The kind of page (such as "Shop"), never which game, collection or person it was about. Also the versions of Medium and the system, the model, chip or processor and memory; Mac: whether games run through Rosetta; Windows: the graphics chip |
| Name of the game | name and Steam number along with failures and rounds, never with times, only for games from Steam |
| Screen recordings (Android, from 0.13.0 on) | the half minute before an error, and one visit in ten as a whole: a video of Medium's own pages, about one picture a second. Every text, every picture and everything typed is covered on the phone before a picture is kept, the window for signing in to Steam as a whole; what stays visible are shapes, icons and colors. Also where the screen was touched, the versions, the model, processor and memory. The phone's keyboard is not in it. Games on the phone are never recorded |
| Random number, with every yes to crashes and errors, performance or screen recordings | made at random after your yes, so that many reports from one Medium can be told from one report each from many. It is made from nothing about you or your device, is deleted with a no, and can be renewed in Settings |

- **Asked when it happens:** after a crash of Medium, a start or an installation that failed, Medium asks whether one report may go, if the kinds above do not cover it already. The question shows everything in the report; without a press on "Send" nothing leaves. On the phone the question stands on the screen a failed game leaves behind. After a crash the Mac edition reads the kind of error and the places in the code from the file macOS wrote about it; the Windows edition keeps the same in a file of its own until the next start. The question can be switched off in it or in Settings.
- **A problem you report yourself** goes out when you press "Send", also when everything else is off. You choose what it is about (something looks wrong, a game doesn't run right, Medium hangs, something else). It holds what you chose and wrote, the name of a Steam game, Medium's and the game's settings, Medium's last steps, last measurements and error lines, and the details about the device from the table.
- **Feedback** (an idea, or something you like; from 1.11.0 on, Android from 0.9.0 on) goes out when you press "Send". It holds only your words, that it is an idea or praise, and the versions of Medium and your system: no game, no settings, no last steps, and never the random number.
- **Never:** your name, your Steam account, passwords, folders, files, pictures of the screen (the covered recordings from Android above are the only exception). Quoted texts, paths, links, addresses and long numbers are taken out of messages before anything leaves.
- **Where:** [Sentry](https://sentry.io), a service that collects error reports for developers, on servers in the EU. [Sentry keeps](https://docs.sentry.io/security-legal-pii/security/data-retention-periods/) errors and recordings for at most 90 days, and measurements and times for 30.
- **Notice at Discord:** Sentry sends a short message about reports to a private channel of the developer at [Discord](https://discord.com/privacy), a company in the USA. It holds the title of the report (the error; for one you write yourself what it is about, the game and your words), which edition it came from and a link that only the developer can open. The rest of the report stays at Sentry. The message stays until the developer deletes it; you can ask for that on GitHub. It is sent only for reports with a yes to the question that says so, for those you send yourself, and for those you agree to on the spot. Times, measurements and recordings never go there.
- **Who:** the developer of Medium. As with every request the server sees your IP address; it is not part of the report, and the projects are set not to keep it.

## The server on Discord

Medium's server is a place of its own: joining it is up to you, and Medium sends nothing there about you. Discord's own [privacy policy](https://discord.com/privacy) applies to it. A small bot of the developer's runs on the developer's Mac:

- For levels it counts in how many minutes somebody wrote, under their Discord number. It never keeps what they wrote.
- Warnings and notes by the team are kept there too, with the reason, and stand in a channel only the team sees.
- To have your entries deleted, write to the team on the server.

## The Android app

The app talks to four places: your own Medium in the local network, Steam, CheapShark and GitHub. A fifth, Sentry, gets [reports](#crash-reports) only after you say yes.

- **Your computer.** Medium listens for phones (port 47630) only while one is paired or a pairing code is on the screen. Everything after the first
  greeting is encrypted with a key that only the two know; the greeting shows the phone's Medium id and a random number. No server lies in between. The phone gets your
  games, play times, wishlist, achievements and friends' names from there, but never your Steam sign-in.
- **Steam and CheapShark** see numbers of games, search text, language, country and your IP address when you use the shop. With "Sale alerts" on, the
  phone asks Steam for the prices of your wishes about twice a day.
- **GitHub** gets one request each time you open Medium and one an hour while it is open (and when you press "Look now"); up to 0.8.0 one a day at most, for `medium-update.json`, while the app is in front, and the new app only when you press "Update". The app calls
  itself "Medium"; no version and no id go along. Android itself asks you to confirm the installation. Switch it off in Settings. From 0.5.0 on.
- **Steam on the phone** (only if you sign in there). You type your account name and password in Medium; the password is encrypted with Steam's key, goes to Steam only and is not kept. You then confirm in Steam's app or with a code. Medium then talks to Steam's
  servers directly, names itself with the phone's model ("Medium (A024)"), and gets your library, wish list, friends, achievements and the games you download.
  The key Steam hands out lies encrypted by Android's Keystore; the list of games lies in the app's folder. "Sign out" deletes both from the phone; in Steam's app, under
  authorised devices, you can take the permission back as well. News of a game come from Steam, its lowest price ever from CheapShark (only the game's number is sent).
- **Windows games on the phone** lie in the app's own folder, where other apps cannot read them. With "Put on this phone" the phone asks your computer for that
  one game's folder, encrypted like everything else; Medium hands out nothing outside of it. A game itself may use the internet, as on any computer. Deleting the
  app deletes the games and their saves.
- **Your taste, your collections** (from 0.8.0 on) **and your marks** (from 0.17.0 on) stay on the phone. For "For you" the app asks Steam for popular games with the kinds you like, such as "Puzzle"; Steam sees these words and your IP address, not that they are your answers.
- **Controllers** are read by the app itself; nothing about them leaves the phone.
- The pairing key lies in Android's Keystore; on the Mac in a file only your user can read, on Windows encrypted by Windows. "Disconnect" on the phone and
  "Remove" in Medium delete it.
- No camera permission: the phone's own camera app reads the code. The clipboard is read only when you press "Paste code", and emptied afterwards. Bluetooth is only asked for when you turn the Bluetooth controller on.

**Deleting everything:** disconnect Steam in Settings, then delete Medium and `~/Library/Application Support/Medium`. That folder also holds
the Windows games installed through Medium.
