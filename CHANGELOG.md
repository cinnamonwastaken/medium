# What is new in Medium

Written by `ci/changelog.py` from `changelog.json`. The Android app counts its versions by itself; its news stand in the releases.

## 1.18.0 (2027-01-02)

- **Playing, finished, later**: Mark where you stand with a game. Home shows what you are playing, and finished games are no longer suggested.
- **A card after playing**: How long you played and, where Medium knows them, your new achievements. You can switch it off in the settings.
- **Series in order**: A game's page shows the other parts of its series, oldest first, and which ones you own.
- **Add-ons and demos**: Add-ons stand on the game's page with their price. If there is a demo, you can try it from there.
- **How long a refund is possible**: New Steam games show about how many days and how much playing time are left until a refund is normally no longer possible. Steam decides.
- **Games that fit your life**: See and filter which games let you save anytime, need no quick reactions or let you turn off camera shake, and which ones speak your language.
- **Almost done**: Games with most of their achievements, and the easiest one you are missing.
- **A second chance**: Once a week Medium picks a well-liked game you own and hardly played.
- **More in the quick menu** (Mac): Volume, pictures and friends, without leaving the game.
- **Invitations without Steam's window** (Mac): Steam's own invitation window can't appear in games on the Mac. Medium's quick menu now shows your friends and sends the invitation.
- **The Mac's shortcuts work everywhere** (Mac): ⌘W, ⌘M and ⌘Q now also work in full screen and with a pop-up open. In a game, ⌘Q asks first.
- **A tidier library**: Three choices and one button for sorting and filtering, instead of a full row of them.
- **Fixed: missing shared games**: On a friend's page, games from your Steam family and some small games were left out. Those small games were missing from your own library too. _Thanks to everyone who reported this._
- **Fixed: Minecraft from the Microsoft Store** (Windows): Medium did not notice that it had started and reported an error after three minutes. _Thanks to everyone who reported this._
- **Fixed: Medium Mini's settings** (Mac): If their file was damaged, a child asking for more time could overwrite the PIN and the limits.
- **Smaller fixes** (Mac): A strange download speed from Steam could stop Medium on the Downloads page, and a friend with one game had “1 Games”.
- **Smaller fixes** (Windows): Closing Medium no longer throws away what you were doing in a pop-up without asking. If saving a shared file fails, the old file is no longer emptied. After a change of country, the free games no longer show the old currency. Wrong numbers from a paired phone are refused.
- **Smaller fixes** (Android): A game copied from your computer could lose a file if the copying stopped at the wrong moment. If the phone lost its power while saving, your library could be empty until it reached your computer again. A strange answer while signing in to Steam could make Medium ask without a pause.

## 1.17.3 (2026-12-30)

- **Videos in games** (Android): Games on the phone can now play their videos: the phone's own video chip decodes them. Before, that spot stayed empty, or the game did not go on.
- **Controllers in more games** (Android): On the phone, many more games now recognise your controller, not only those made for Xbox controllers. In games that only know keyboard and mouse, its buttons become keys and its sticks move and look around.
- **A mouse you can see** (Android): Games on the phone notice every movement at once, not only the next click, and show their pointer. In the menu during the game you can use the screen like a trackpad.
- **Black windows** (Android): Launchers and simple 2D games could stay black, depending on the phone's graphics chip. That is fixed.
- **The question about reports works again**: Seeing the introduction again, “Allow All” and “Don't Allow” did nothing. Now both keep your answer at once and lead on.
- **Less memory** (Mac): In the same walk through Medium it now ends at 198 MB instead of 345. Pictures are held once instead of twice, and letters that turn no longer pile up.
- **Less memory** (Windows): With 120 games it was 537 MB instead of 804 in our test. Only pictures near what you see are kept, and minimized Medium lets go of the large ones.
- **32-bit games start on more phones** (Android): Phones with a Qualcomm chip could not run 32-bit DirectX games at all. Now they can.
- **DirectX on older drivers** (Android): Medium brings a second translation for phones whose graphics driver is too old for the first, such as the Adreno 810. DirectX 9 games that stayed black are drawn again.
- **Settings for each game** (Android): Resolution, frame limit, processor, DirectX and start options, set for one game at a time.
- **Settings on one screen** (Android): Accounts, space and hours played at a glance. The search finds every option.
- **Windows repairs itself** (Android): If the phone lost its power at a bad moment, Windows never started again. Now Medium repairs it and your saves stay.

## 1.17.2 (2026-12-30)

- **Pages arrive complete** (Mac): Library, Shop and the other places stand there with their title, buttons and pictures at once. Before, those came in about a quarter of a second after the rest.
- **Half the download** (Windows): Medium for Windows is 26 MB instead of 51.
- **Your own programs** (Windows): Adding a hidden program again shows it, the same program with other settings counts as a game of its own, and a removed one leaves nothing behind.
- **Mods and trackpad** (Mac): A mod can be removed even when its copy is gone, and a trackpad layout applied to all games replaces what you chose for single ones.

## 1.17.1 (2026-12-29)

- **The Buy button is whole again**: On the Mac, the edges of the big button on Home faded out its icon and the end of the price. The price now stands above it, and the button just says Buy.
- **A new look** (Android): Every page is rebuilt: calm panels, clear colors taken from the game, and a floating bar with a button of its own for the controller.
- **Settings you can search** (Android): The settings are sorted anew and have a search, a page for the space games take on your phone, and switches for shaking, turning discs and controller ticks.
- **Sort your library** (Android): Show your games by when you last played them, by name or by hours.

## 1.17.0 (2026-12-29)

- **A cover for every game**: Games without a picture, also your own programs and games from other launchers, can get one: Medium looks for it at Steam and Wikipedia, and you choose.
- **One button that changes smoothly**: From cover to cover, Play turns into Install or Buy inside the same button instead of jumping. What stands beside it glides along.
- **Drop it on the window**: Drag a program onto Medium to add it, or a disc from a friend to unwrap it.
- **Softer under the pointer**: Buttons and rows that lit up at once now do it gently, and words change their colour together with their button.
- **No more “Buy” for games that aren’t out** (Mac): On Home, a game that is still to come now says “View on Steam”, a free one “Get for Free”.

## 1.16.0 (2026-12-29)

- **Settings, tidied up**: Every page now has the same calm panels, with everything on one line and in one column. What belongs together stands together, and there is a line below that explains what you point at.
- **An installer of its own**: Medium now installs itself in a window of its own. On the Mac you can also just open it from the disk image, and it moves into Applications.
- **A nicer welcome**: The first page has more room, fewer words and Medium’s own disc.
- **The question about reports is shorter**: Four lines instead of a wall of text, the details one press away.
- **“Don’t Allow” now means all of it** (Windows): Reports about speed stayed on when you said no in Settings or in the pop-up. Now every kind is off.
- **Games no longer seem to run forever** (Windows): When Steam crashed, a game could stay marked as running until the next start. The shop no longer stays empty after an error either.

## 1.15.1 (2026-12-28)

- **Paying with PayPal**: The shop window went dark when PayPal asked you to authorize the payment. PayPal’s own window now opens inside Medium, and closing it brings you back to the checkout. _Thanks to everyone who reported this._
- **Choose how you play** (Android): The first time a game starts, Medium asks whether you want to play with controller buttons, your finger as the mouse, or keys. With the controller buttons, a tap beside a stick now clicks too. _Thanks to everyone who reported this._
- **Reports say more about failed games** (Android): Error messages from many games got lost before and now stand in the report. Closing a game no longer counts as a crash. _Thanks to everyone who reported this._
- **Screen recordings, only if you allow them** (Android): Medium can record its own pages to help find errors. All texts and pictures are covered, games are never recorded, and Medium asks you first.
- **Games on Pixel and other Mali phones** (Android): Medium now does itself what the driver of these phones lacks for DirectX 8 to 11, instead of stopping with a message. Textures can take more memory there. _Thanks to everyone who reported this._
- **Reports during a game** (Android): Text in the report window can be deleted again. The report also says which Steam game is open and what went wrong in it. _Thanks to everyone who reported this._

## 1.15.0 (2026-12-28)

- **Search in the shop**: One field on top of the shop finds games at Steam, Epic Games and GOG and shows the cheaper store.
- **Filters**: By price, kind of game and discount, cheapest first or biggest discount first.
- **More for you**: A page of its own with what suits you: on sale, for little money and more of each kind you like.
- **Signed in when you buy**: Your Steam sign-in in Medium now also counts in the window with Steam’s shop. PayPal stays signed in until you close Medium. _Thanks to everyone who reported this._
- **A larger shop window**: One press makes it as large as Medium, and it stays that way.
- **Help**: A new page in the settings explains who sells the games, who sees your payment details and where prices come from.

## 1.14.0 (2026-12-28)

- **A new icon**: A shiny disc with the play sign in its middle, on Mac, Windows and Android.
- **Medium on Discord**: A server for questions, ideas and people to play with. You find the link in the settings.
- **Reports: a notice at Discord**: If you allow reports, their title also goes to the developer’s private channel at Discord, a company in the USA. That is new, so Medium asks you again, now with three choices instead of a long list. Without your yes nothing goes there.

## 1.13.0 (2026-12-28)

- **Buy inside Medium’s own window**: Beside Steam’s page stand the game and how far you are: Shop, Cart, Payment, Done. Once Steam says the game is yours, one press installs it. New on Windows.
- **Steam’s page stays Steam’s page**: Medium changes nothing on it and does not read it, only its address, which you always see. Closing while you pay asks first.
- **Lists end cleanly**: In pop-ups such as this one the last lines stay readable, and text no longer stops at a hard edge.

## 1.12.0 (2026-12-28)

- **Steam’s Workshop inside Medium**: See what players made for a game on its page: search it, open it, subscribe. Steam downloads it by itself. Tell me if something about it does not work for you.
- **Search in the settings**: Type what you are looking for, and Medium takes you straight to it. Other words work too: “fps” finds the frame limit on the Mac.
- **A clearer feedback window**: Choose Idea, Praise or Problem and write as much as you like. What goes along now stands in one line.
- **Covers stay sharp on the Mac**: Covers could stay blurry until Medium was opened again. They now get sharp by themselves.
- **Small things on Windows**: Search forgives typing mistakes and knows “gta” and “portal 2”. A right click on a game opens its menu. The screen stays on while you play, and Medium opens where you left it.
- **Before your controller dies**: Medium can tell you once when a controller’s battery is almost empty. On the Mac you switch it on under Controllers.
- **One new question**: If you allow it, Medium tells the developer how long opening, starting games and slow pages take. It never says which game. It is off until you say yes.

## 1.11.0 (2026-12-28)

- **How Medium is made**: Medium is a hobby project made with AI, and it stands on the work of many others. A short letter now says so before you start. You can read it again in Settings → Privacy.
- **Send feedback**: Have an idea, or like something? Tell the developer in the settings or with the flag at the top. Only your words and the versions of Medium and your system go along.
- **Updates speak up**: A new version now comes with a pop-up that shows what is new at a glance. Medium looks every time you open it and once an hour; until now it was once a day.
- **Your reports count**: What’s New now shows what got fixed because somebody reported it.

## 1.10.0 (2026-12-27)

- **Your Steam account stays connected**: About a day after signing in, Steam stopped answering Medium without a word: friends, wishlist, family games and new games no longer appeared. Medium now renews its sign-in properly and tells you when Steam doesn’t answer. _Thanks to everyone who reported this._
- **Your own picture on the front**: Customize now starts with the front of the case: choose a picture, or just drag it there, and switch back to the game’s own whenever you like. On the Mac this also works for games that aren’t installed.
- **Told about sales on Windows too**: Switch it on in your wishlist, and Windows tells you when something on it gets cheaper while Medium is open.
- **Calmer after the opening and on the way back**: Medium does its preparations while the opening still stands, so the covers come in without a hitch. On the Mac, going back from a game to Home takes less work.
- **Names stay readable**: The disc no longer covers the name of games without a picture of their own, and long names fit on every page.

## 1.9.0 (2026-12-27)

- **Report a problem**: Something looks wrong or doesn’t work? The flag at the top sends it straight to the developer. Medium is still a beta, and this is how it gets better.
- **A clearer question about reports**: Allow all, allow none or choose each kind yourself, and see what a report looks like when it arrives. Reports now hold more details, so Medium asks everybody again.
- **On the phone: a familiar controller**: Medium for Android 0.8.0 lays an Xbox controller over Windows games. It’s built for real controllers too, but that hasn’t been tried yet.
- **On the phone: OpenGL, DirectX 12 and honest crashes**: 64-bit programs that draw with OpenGL or DirectX 12 now run on a real phone. When a game crashes, Medium now says so and offers a report instead of closing without a word.
- **On the phone: collections and picks**: Your own collections, “What fits today?” and games picked for your taste are now in Medium for Android.
- **Special thanks**: Settings, Privacy now names the people whose work Medium stands on.

## 1.8.0 (2026-12-27)

- **Riot and many more launchers**: On Windows, League of Legends, VALORANT and games from Battle.net, Ubisoft Connect, the EA app, Rockstar, Xbox, Amazon, Roblox and Wargaming join your library by themselves.
- **Your Steam family’s games**: Games your Steam family lends you now also show up when you own none yourself. On Windows, Settings, Stores says what Steam answered.
- **No more dead end at “Access denied”**: When Windows refuses to start a program you added, Medium offers to start it as administrator. Games from the Microsoft Store start the right way at once. _Thanks to everyone who reported this._
- **More Mac games found**: League of Legends, Roblox, osu! and Blizzard’s Mac games are added by themselves when they are installed.
- **Your words come first**: What you write under “Report a problem” now stands at the top of the report, so nothing gets overlooked.

## 1.7.0 (2026-12-27)

- **A page about your privacy**: What Medium stands for, in plain words, and every choice about reports in one place: Settings, Privacy.
- **Asked when it happens**: When a game won’t start or Medium has crashed, Medium can ask whether to send one report. You see everything in it first, and can switch the question off.
- **Reports that explain more**: With your yes they also hold last steps, settings, free storage and versions, on Windows the graphics chip and its driver too. Medium asks everybody again.
- **A random number, if you like**: It shows which reports come from the same Medium, not who you are. You can renew it at any time in Settings.
- **Calmer arrows on Home**: The arrows beside the covers only show when the mouse is on their side, and no longer flash up on the way to Play.

## 1.6.0 (2026-12-27)

- **Games in step with your display**: On the Mac, games now show their frames evenly and no longer draw ones nobody sees. You can switch it off for each game.
- **Medium moves in on Windows**: Install it with Medium-Setup.exe and get an icon on the desktop. Updates then always land in the same place.
- **Minecraft and HoYoPlay**: On Windows, Medium finds Minecraft, Genshin Impact and other HoYoPlay games by itself. On the Mac it starts Minecraft and other Mac apps.
- **Games from your Steam family**: What your Steam family shares with you now stands in your library.
- **Long names, in full**: Rest the pointer on a game and a long name glides past.
- **Controller commands, with the mouse too**: The commands at the bottom of the window can now be clicked.
- **You decide what Medium reports**: One page shows exactly what may go to Sentry, where it is kept and what is never included. Everything is off until you say yes, and you can report a problem yourself.

## 1.5.0 (2026-12-26)

- **A studio for your cases**: Designing a case now fills the whole window: a large case on one side, its parts and stickers on the other.
- **Stickers anywhere**: Put them where you like, also on the spine and the edges. That works for one game and now also for all of them at once, and your saved looks keep them.
- **Medium sees what is running**: A game you started in Steam itself now says “Running”. Click it and the game comes to the front.
- **Nothing lost by accident**: Sharing and designing ask before they close. The introduction now also asks about crash reports.

## 1.4.0 (2026-12-26)

- **Help fix crashes**: If you like, Medium sends a report when it crashes: only where in the program it happened, the version and your system. It asks first, and the switch is in Settings.

## 1.3.0 (2026-12-26)

- **A Share button**: Every game’s page now has one. Recommend the game, or design a case for a friend.
- **Decorate your packages**: Pick the paper, a pattern and a ribbon, and put stickers on. Your friend gets the disc just like that, and Medium remembers your last package.
- **A new package**: The disc sits exactly in the middle, without a seal or fold lines, and it unwraps a little quicker. The page behind a link shows the same package.

## 1.2.0 (2026-12-26)

- **Stickers**: Put stickers on your covers: 27 come with Medium, and any picture of yours becomes one. Drag, turn and resize them where you like.
- **Customize**: A button on every game’s page leads straight to stickers, case design and your own cover.
- **Gift a case**: Design a case for a friend’s game, with stickers and a dedication. It arrives as a wrapped disc, and they unwrap it.
- **Share with friends**: Recommend a game, or send a collection or a look: as a link that opens in Medium, or as a file. Between Mac and Windows, without an account.
- **Friends on Windows** (Windows): See who is online and what they play, look at the games you both have and compare achievements.
- **Calmer starts**: The start animation moves more smoothly, and Steam’s own “Launching” window stays out of the way.
- **Edit your looks**: Change a look you have saved, put changes back into it, rename it or share it.
- **Tilt follows your setting**: With less motion the cases kept one fixed tilt, and clicks on them could miss.
- **Extra time in Medium Mini** (Mac): Time a parent adds before bedtime now also counts after it.
- **Free games** (Mac): If a store did not answer at the first look, its old games no longer count as news.
- **Complete wishlist** (Windows): Long wishlists could end after the first games.

## 1.1.0 (2026-12-26)

- **Design your own cases**: Case, color, finish, sticker, spine and disc, for all games or for just one.
- **Themes**: Six ready-made looks for the whole shelf. Save your own next to them.
- **Better reflections**: They no longer shine through each other, and light runs over a case while it turns.
- **Your own background**: Any picture of yours behind Medium, and three levels of brightness.
- **Arrange the shelf**: Reflection, spacing, tilt and how fast the disc spins.
- **Share a design**: Every case has a short code that works on Mac and Windows.
- **What’s New**: Shows what each update really brought. All versions are in Settings, under General.

## 1.0.4 (2026-12-26)

- **Updates inside Medium**: Medium looks for new versions itself and installs them when you say so.
- **New openings**: Three of them that take turns.
- **Prices in your money**: The shop shows your own country’s prices.

## 1.0.3 (2026-12-25)

- **Medium for Android**: Start games from the sofa, use the phone as a controller, and play Windows games on it.
- **More games start** (Mac): 32-bit games such as Portal 2 no longer crash at the start.
- **Any window size** (Windows): Home stands in the middle in tall windows, and long pop-ups scroll.

## 1.0.2 (2026-12-24)

- **Names turn with the covers**: Letter by letter, in the direction you scroll.
- **Age ratings**: Beside the Play button. A click tells how and why.

## 1.0.0 (2026-12-24)

- **The first Medium**: Your games as covers with discs, with shop, wishlist and Big Picture.
