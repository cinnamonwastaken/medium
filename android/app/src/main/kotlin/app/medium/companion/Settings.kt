package app.medium.companion

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.input.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/** One row of the settings, and other words somebody may look for it with: both languages, for people who know the other name. */
private class Point(val icon: String, val title: String, val text: String = "", val value: String = "", val on: Boolean? = null, val end: String? = "chevron.right", val also: String = "", val act: () -> Unit)
@Composable private fun Rows(all: List<Point>, before: (Point) -> Unit = {}) = Panel { for (e in all) key(e.icon) { Setting(e.icon, e.title, e.text, e.value, e.on, e.end) { before(e); e.act() } } }

/** Whether a row answers what was typed: every word of it, somewhere, with or without its accents. */
internal fun answers(typed: String, vararg row: String): Boolean {
    fun plain(s: String) = java.text.Normalizer.normalize(s.lowercase(), java.text.Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").replace("ß", "ss")
    val all = plain(row.joinToString(" ")); return plain(typed).split(" ").filter { it.isNotEmpty() }.all { it in all }
}

private fun account() = if (!Me.signedIn) Point("person", t("Sign in with Steam", "Mit Steam anmelden"), t("Your library, friends and downloads", "Deine Bibliothek, Freunde und Downloads"), also = "account konto login sign in anmelden") { Nav.signing = true }
    else Point("person", Me.name ?: "Steam", if (Me.ended) t("Steam ended the sign-in", "Steam hat die Anmeldung beendet") else t("Signed in to Steam · ${Me.games.size} games", "Bei Steam angemeldet · ${Me.games.size} Spiele"), also = "steam account konto sign out abmelden") { if (Me.ended) Nav.signing = true else Nav.leaving = "steam" }
private fun computer() = Link.home.let { home ->
    if (home == null) Point("display", t("Connect a computer", "Computer verbinden"), t("Start its games from here, or bring them over", "Seine Spiele starten oder herüberholen"), also = "mac pc windows pair koppeln code connect verbinden") { Nav.connecting = true }
    else Point(if (home.platform == "windows") "display" else "macwindow", home.name, if (Link.state == Link.State.Connected) t("Connected", "Verbunden") else t("Not reachable right now", "Gerade nicht erreichbar"), also = "computer mac pc disconnect trennen") { Nav.leaving = "home" }
}
private fun taste() = Point("heart", t("Your taste", "Dein Geschmack"), Nav.taste.genres.map { TasteWords.title(it) }.take(3).joinToString(", "), also = "genre taste geschmack for you für dich recommendations empfehlungen shop") { Nav.tasting = true }
private fun rounds() = Point("timer", t("Card after a game", "Karte nach dem Spielen"), t("What you played on this phone", "Was du auf diesem Handy gespielt hast"), on = Nav.recap, also = "recap session rückblick") { Nav.recap = !Nav.recap; Keep.recap = Nav.recap }
private fun tongue() = Point("globe", t("Game language", "Sprache der Spiele"), value = Comfort.languageName(myLanguage()), also = "language sprache subtitles untertitel voices stimmen") { Nav.choosing = true }
private fun looks() = listOf(
    Point("arrow.clockwise", t("Discs turn", "Discs drehen sich"), on = Nav.discs, also = "animation bewegung motion battery akku disc") { Nav.discs = !Nav.discs; Keep.discs = Nav.discs },
    Point("dice", t("Shake to pick a game", "Schütteln wählt ein Spiel"), t("On Home, instead of the dice", "Auf Home, statt des Würfels"), on = Nav.shakes, also = "random zufall shake schütteln") { Nav.shakes = !Nav.shakes; Keep.shakes = Nav.shakes },
    Point("gamecontroller", t("Controller buttons tick", "Controller-Tasten ticken"), on = Nav.buzz, also = "vibration haptic haptik") { Nav.buzz = !Nav.buzz; Keep.buzz = Nav.buzz })
private fun updates() = listOf(
    if (Update.found == null) Point("arrow.down.circle", t("Look for an update", "Nach Updates suchen"), Update.say ?: "", if (Update.looking) t("Looking …", "Suche …") else "", end = null, also = "version update aktualisieren") { Update.ask(true) }
    else Point("arrow.down.circle", t("Update to ${Update.found?.version}", "Auf ${Update.found?.version} aktualisieren"), t("Ready to install", "Bereit zum Installieren"), also = "version update") { Update.open() },
    Point("info.circle", t("Tell me about updates", "Bei Updates Bescheid sagen"), t("You decide whether to install", "Ob du installierst, entscheidest du"), on = Update.on, also = "notification mitteilung automatic automatisch") { Update.looks(!Update.on) })
private fun about() = listOf(
    Point("person.2", t("Medium on Discord", "Medium auf Discord"), end = "arrow.up.forward", also = "chat community help hilfe") { web("https://discord.gg/5yNquwsZMH") },
    Point("sparkles", t("How Medium is made", "Wie Medium entsteht"), also = "ai ki claude letter brief") { Nav.letter = true },
    Point("doc.text", t("Thanks and licences", "Dank und Lizenzen"), also = "open source credits licenses thanks") { Nav.licences = true })
private fun write() = Point("flag", t("Write to the developer", "Dem Entwickler schreiben"), also = "feedback report melden bug fehler idea idee praise lob problem help hilfe") { Nav.telling = true }
private fun reports() = Point("checkmark.shield", t("Error reports", "Fehlerberichte"), value = Reports.Group.entries.count { it.isOn(Reports.said.kinds) }.let { n -> if (n == 0) t("Off", "Aus") else if (n == Reports.Group.entries.size) t("On", "An") else t("Some", "Teilweise") }, also = "privacy datenschutz sentry data daten crash absturz recording aufnahme") { Nav.reports = true }

/** The settings on one screen: who is connected, what lies here and was played, then the rest. What belongs together has a page of its own (`LookPage`, `AboutPage`); the search shows every row at once, wherever it stands. */
@Composable fun SettingsPage() {
    var word by remember { mutableStateOf("") }; val flip = saleAlerts(); val focus = androidx.compose.ui.platform.LocalFocusManager.current
    val games = remember(Shelf.games, Here.games, Me.games) { Here.all() }
    val hours = games.sumOf { it.min } / 60; val size = Here.games.sumOf { it.bytes }
    val sales = Point("tag", t("Sale alerts", "Angebote melden"), t("When a game you wish for gets cheaper", "Wenn ein Wunsch günstiger wird"), on = Nav.sales, also = "wishlist wunschliste notification mitteilung price preis shop sale") { flip() }
    // Back empties the search first. What lies above this page has its own way back.
    androidx.activity.compose.BackHandler(word.isNotEmpty() && Nav.sub == null && !Nav.tasting && !Nav.licences && Nav.page == null) { word = "" }
    Page2(t("Settings", "Einstellungen"), { Nav.settings = false }, 14.dp) {
        Field(word, t("Search settings", "Einstellungen durchsuchen"), Modifier) { word = it }
        if (word.isBlank()) {
            Rows(listOf(account(), computer()))
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(14.dp)) {
                Tile("iphone.gen3.radiowaves.left.and.right", if (size == 0L) t("Empty", "Leer") else Here.size(size), t("On this phone", "Auf diesem Handy"), Here.games.maxByOrNull { it.bytes }?.app) { Nav.sub = "storage" }
                if (hours > 0) Tile("clock", "%,d".format(hours), t("Hours played", "Stunden gespielt"), games.maxByOrNull { it.min }?.app) { Nav.sub = "numbers" }
            }
            Rows(listOf(Point("slider.horizontal.3", t("Look and feel", "Aussehen und Gefühl")) { Nav.sub = "look" }, taste(), sales, rounds(), tongue()))
            Rows(listOf(write(), reports(), Point("info.circle", t("About Medium", "Über Medium"), if (Update.found != null) t("Update to ${Update.found?.version}", "Auf ${Update.found?.version} aktualisieren") else "", if (Update.found != null) "" else Update.version) { Nav.sub = "about" }))
        } else {
            val found = listOf(
                t("Accounts", "Konten") to listOf(account(), computer()),
                t("Games", "Spiele") to listOfNotNull(
                    Point("iphone.gen3.radiowaves.left.and.right", t("On this phone", "Auf diesem Handy"), value = if (size == 0L) t("Empty", "Leer") else Here.size(size), also = "storage speicher space platz") { Nav.sub = "storage" },
                    if (hours > 0) Point("clock", t("Your games in numbers", "Deine Spiele in Zahlen"), also = "statistics statistik hours stunden played gespielt") { Nav.sub = "numbers" } else null,
                    Point("folder.badge.plus", t("Add a game's folder", "Ordner eines Spiels hinzufügen"), also = "folder import importieren storage speicher") { Nav.sub = "storage" }),
                "Shop" to listOf(taste(), sales), t("Look and feel", "Aussehen und Gefühl") to looks() + listOf(rounds(), tongue(), Point("house", t("Rows on Home", "Reihen auf Home"), also = "home order reihenfolge playing later almost second chance") { Nav.sub = "look" }), t("Help and privacy", "Hilfe und Datenschutz") to listOf(write(), reports()), t("About Medium", "Über Medium") to updates() + about()
            ).map { (name, all) -> name to all.filter { answers(word, name, it.title, it.text, it.also) } }.filter { it.second.isNotEmpty() }
            for ((name, all) in found) key(name) { Column(Modifier.padding(top = 8.dp)) { Title(name); Rows(all) { if (it.on == null) focus.clearFocus() } } }
            if (found.isEmpty()) Words(t("Nothing found.", "Nichts gefunden."), 15.sp, color = Quiet, center = true, modifier = Modifier.fillMaxWidth().padding(vertical = 30.dp))
        }
    }
}

/** How Medium moves and feels. The disc shows at once what the first switch does. */
@Composable fun LookPage() = Page2(t("Look and feel", "Aussehen und Gefühl"), { Nav.sub = null }) {
    Box(Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 6.dp), Alignment.Center) { Disc(Nav.art, 208.dp, Nav.discs) }
    Rows(looks())
    Panel(t("Rows on Home", "Reihen auf Home")) { for ((n, row) in Nav.rows.withIndex()) key(row) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { Setting(null, rowName(row), on = row !in Nav.rowsOff) { Nav.rowsOff = if (row in Nav.rowsOff) Nav.rowsOff - row else Nav.rowsOff + row; Keep.rowsOff = Nav.rowsOff } }
            if (n > 0) Round("chevron.down", t("Move ${rowName(row)} up", "${rowName(row)} nach oben"), modifier = Modifier.graphicsLayer { rotationZ = 180f }, ground = Color.Transparent) { Nav.rows = HomeRows.move(Nav.rows, row, -1); Keep.rows = Nav.rows } else Spacer(Modifier.width(46.dp))
        }
    } }
}

/** Medium itself: which version, what is new, how it is made and whom it stands on. */
@Composable fun AboutPage() = Page2(t("About Medium", "Über Medium"), { Nav.sub = null }) {
    val taps = remember { Taps() }
    Column(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 4.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Icon("mark.medium", 76.dp)
        Words("Medium ${Update.version}", 17.sp, 600, center = true, modifier = Modifier.pointerInput(Unit) { detectTapGestures { if (taps.tap(android.os.SystemClock.uptimeMillis())) Nav.disc = true } }.padding(horizontal = 24.dp, vertical = 12.dp))
    }
    Rows(updates())
    Rows(about())
}

/** Pages stay readable on a wide screen: no line goes from one edge to the other. */
val Widest = 640.dp

/** A page that lies over the places: back, its name, and panels below each other. The bar stays while the rest goes by below it. */
@Composable fun Page2(title: String, back: () -> Unit, gap: androidx.compose.ui.unit.Dp = 24.dp, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxSize().statusBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally) {
    Box(Modifier.widthIn(max = Widest)) { Top(title, back) }
    Column(Modifier.fillMaxSize().soft().verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = Widest).fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 30.dp), Arrangement.spacedBy(gap), content = content)
    }
}

@Composable fun Top(title: String, back: () -> Unit) = Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 20.dp, top = 12.dp, bottom = 6.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { Round("chevron.left", t("Back", "Zurück"), 48.dp, act = back); Words(title, 25.sp, 700, lines = 1) }

/** What lies on this phone, and how much room it takes. */
@Composable fun StoragePage() = Page2(t("On this phone", "Auf diesem Handy"), { Nav.sub = null }) {
    val own = Here.games.sortedByDescending { it.bytes }; val sum = own.sumOf { it.bytes }
    val free = remember(own, Here.copying == null) { App.now.filesDir.usableSpace }
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }
    Panel { Inside {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.Bottom) { Words(Here.size(sum), 29.sp, 700); Words(t("${Here.size(free)} free", "${Here.size(free)} frei"), 14.sp, color = Quiet, modifier = Modifier.padding(bottom = 5.dp)) }
        Bar(sum.toFloat() / (sum + free).coerceAtLeast(1))
        Words(if (own.isEmpty()) t("No games yet. Download one of your Steam games, bring one over from your computer, or add a folder.", "Noch keine Spiele. Lade eins deiner Steam-Spiele, hol eins von deinem Computer oder füge einen Ordner hinzu.") else if (own.size == 1) t("One game", "Ein Spiel") else t("${own.size} games", "${own.size} Spiele"), 14.sp, color = Quiet)
    } }
    if (own.isNotEmpty()) Panel(t("Largest first", "Größte zuerst")) { for (o in own) key(o.id) { Line(o.app, o.name, if (o.last > 0) t("Played ${ago(o.last)}", "Gespielt ${ago(o.last)}") else t("Not played yet", "Noch nicht gespielt"), Here.size(o.bytes)) { Nav.open(Here.all().firstOrNull { Here.of(it) == o } ?: o.game) } } }
    Panel { Setting("folder.badge.plus", t("Add a game's folder", "Ordner eines Spiels hinzufügen"), t("If it is already on this phone", "Wenn es schon auf diesem Handy liegt")) { folder.launch(null) } }
}

/** The library in numbers: Steam's totals. */
@Composable fun NumbersPage() = Page2(t("Your games in numbers", "Deine Spiele in Zahlen"), { Nav.sub = null }) {
    val all = remember(Shelf.games, Here.games, Me.games) { Here.all() }; val top = all.filter { it.min > 0 }.sortedByDescending { it.min }.take(10)
    Panel { Row(Modifier.fillMaxWidth().padding(vertical = 14.dp)) {
        for ((n, what) in listOf("%,d".format(all.sumOf { it.min } / 60) to t("hours", "Stunden"), "${all.size}" to t("games", "Spiele"), "${all.count { it.min == 0 }}" to t("never played", "nie gespielt")))
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) { Words(n, 27.sp, 700, lines = 1); Words(what, 13.sp, color = Quiet, lines = 1) }
    } }
    if (top.isNotEmpty()) Panel(t("Most played", "Am meisten gespielt")) { for (g in top) key(g.id) { Line(g.app, g.name, "", hours(g.min), g.min.toFloat() / top[0].min) { Nav.open(g) } } }
}

/** A game as a row of a panel. */
@Composable fun Line(app: Int?, name: String, below: String, value: String = "", part: Float? = null, act: () -> Unit) = Row(Modifier.press(name, act).fillMaxWidth().padding(8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
    val a by art(app, Kind.Header, 300)
    Box(Modifier.size(99.dp, 46.dp).clip(RoundedCornerShape(11.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
    Column(Modifier.weight(1f), Arrangement.spacedBy(if (part != null) 7.dp else 1.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) { Words(name, 15.sp, 600, lines = 1, modifier = Modifier.weight(1f)); if (value.isNotEmpty()) Words(value, 13.sp, color = Quiet, lines = 1) }
        if (part != null) Bar(part) else if (below.isNotEmpty()) Words(below, 13.sp, color = Quiet, lines = 1)
    }
}

/** Leaving Steam or the computer: what goes with it, and a yes. */
@Composable fun LeaveSheet(what: String) = Sheet({ Nav.leaving = null }) {
    val steam = what == "steam"; val name = Link.home?.name.orEmpty()
    Words(if (steam) Me.name ?: "Steam" else name, 23.sp, 700, lines = 1)
    Words(if (steam) t("Without the sign-in your library and friends leave this phone. Downloaded games stay.", "Ohne die Anmeldung verschwinden Bibliothek und Freunde von diesem Handy. Geladene Spiele bleiben.") else t("This phone then no longer starts games there. To connect again, you need a new code.", "Dieses Handy startet dort dann keine Spiele mehr. Zum Verbinden brauchst du wieder einen neuen Code."), 15.sp, color = Quiet)
    Answers(t("Keep", "Behalten"), if (steam) t("Sign out", "Abmelden") else t("Disconnect", "Trennen"), { Nav.leaving = null }) { if (steam) Me.signOut() else Link.forget(); Nav.leaving = null }
}

/** Sale alerts on or off; Android is asked for messages first. */
@Composable fun saleAlerts(): () -> Unit {
    fun set(v: Boolean) { Nav.sales = v; Sales.plan(v); Shelf.note = if (v) t("You get a message when a wish is on sale.", "Du bekommst eine Nachricht, wenn ein Wunsch im Angebot ist.") else t("No more messages about sales.", "Keine Nachrichten mehr zu Angeboten.") }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> if (ok) set(true) else Shelf.note = t("Android does not allow Medium to send messages. You can change that in its settings.", "Android erlaubt Medium keine Mitteilungen. Das änderst du in den Einstellungen.") }
    return { if (Nav.sales) set(false) else if (android.os.Build.VERSION.SDK_INT >= 33) ask.launch(android.Manifest.permission.POST_NOTIFICATIONS) else set(true) }
}

/** Name and password, then the yes in Steam's app or a code. Nothing of it is kept. */
@Composable fun SignSheet() {
    LaunchedEffect(Me.step) { if (Me.step == Me.Step.None && Me.signedIn && !Me.ended) Nav.signing = false }
    DisposableEffect(Unit) { onDispose { Me.cancel() } }
    fun close() { Me.cancel(); Nav.signing = false }
    var name by remember { mutableStateOf("") }; var pass by remember { mutableStateOf("") }; var code by remember { mutableStateOf("") }
    fun go() { if (name.isNotBlank() && pass.isNotEmpty()) { Me.begin(name.trim(), pass); pass = ""; code = "" } }
    fun send() { if (code.isNotBlank()) { Me.send(code.trim().uppercase()); code = "" } }
    val open = Me.step == Me.Step.Open; val asking = Me.step == Me.Step.Asking
    Sheet(::close, hidden = true) {
        Words(t("Sign in with Steam", "Mit Steam anmelden"), 23.sp, 700)
        Words(Me.why ?: when {
            asking -> t("Asking Steam …", "Frage Steam …")
            open && Me.app -> t("Open the Steam app and confirm that this is you, then come back." + if (Me.code == 3) " Or type the code it shows." else "", "Öffne die Steam-App und bestätige, dass du das bist, dann komm zurück." + if (Me.code == 3) " Oder tipp den Code ein, den sie zeigt." else "")
            open && Me.code == 3 -> t("Type the code from the Steam app.", "Tipp den Code aus der Steam-App ein.")
            open && Me.code == 2 -> t("Steam has sent you a mail. Type the code from it.", "Steam hat dir eine Mail geschickt. Tipp den Code daraus ein.")
            open -> t("Steam has sent you a mail. Confirm there, then come back.", "Steam hat dir eine Mail geschickt. Bestätige dort und komm dann zurück.")
            else -> t("Your name and password go to Steam only. Medium does not keep them.", "Name und Passwort gehen nur an Steam. Medium behält sie nicht.")
        }, 15.sp, color = Quiet)
        if (open) { if (Me.code != 0) Typed(code, "Code", KeyboardType.Ascii, ImeAction.Done, ::send) { code = it.take(10) } }
        else if (!asking) {
            Typed(name, t("Steam account name", "Steam-Accountname"), KeyboardType.Ascii, ImeAction.Next) { name = it.take(100) }
            Typed(pass, t("Password", "Passwort"), KeyboardType.Password, ImeAction.Go, ::go) { pass = it.take(200) }
        }
        Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Second(t("Cancel", "Abbrechen"), modifier = Modifier.weight(1f), act = ::close)
            if (open) {
                if (Me.code != 0 && (code.isNotEmpty() || !Me.app)) Bright(t("Send code", "Code senden"), Modifier.weight(1f), ::send)
                else if (Me.app) Bright(t("Open the Steam app", "Steam-App öffnen"), Modifier.weight(1f)) { App.now.packageManager.getLaunchIntentForPackage("com.valvesoftware.android.steam.community")?.let { runCatching { App.now.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } } ?: run { Shelf.note = t("The Steam app is not on this phone. Confirm it where you have it.", "Die Steam-App ist nicht auf diesem Handy. Bestätige es dort, wo du sie hast.") } }
            } else if (!asking) Bright(t("Sign in", "Anmelden"), Modifier.weight(1f), ::go)
        }
    }
}
@Composable private fun Typed(value: String, hint: String, kind: KeyboardType, key: ImeAction, done: () -> Unit = {}, change: (String) -> Unit) =
    BasicTextField(value, change, Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(25.dp)).background(Soft).padding(horizontal = 20.dp), textStyle = type(16.sp), singleLine = true, cursorBrush = SolidColor(Color.White),
        visualTransformation = if (kind == KeyboardType.Password) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = kind, imeAction = key), keyboardActions = KeyboardActions(onDone = { done() }, onGo = { done() }),
        decorationBox = { f -> Box(contentAlignment = Alignment.CenterStart) { if (value.isEmpty()) Words(hint, 16.sp, color = Quiet, lines = 1); f() } })

/** A computer with Medium: scan its code. */
@Composable fun ConnectSheet() = Sheet({ Nav.connecting = false }) {
    Words(t("Connect a computer", "Computer verbinden"), 23.sp, 700)
    Words(t("On your Mac or PC, open Medium, then its settings: Controllers on the Mac, Playing on Windows. Show the code there and point your phone's camera at it. If the camera only copies the code, come back here and paste it.",
        "Öffne Medium auf deinem Mac oder PC, dann die Einstellungen: Controller auf dem Mac, Spielen unter Windows, und zeig dort den Code an. Richte die Kamera deines Handys auf den Code. Wenn sie ihn nur kopiert, komm hierher zurück und füg ihn ein."), 15.sp, color = Quiet)
    Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Second(t("Open camera", "Kamera öffnen"), modifier = Modifier.weight(1f)) { runCatching { App.now.startActivity(Intent(android.provider.MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
        Bright(t("Paste code", "Code einfügen"), Modifier.weight(1f)) { pasteCode(); if (MainActivity.asked != null) Nav.connecting = false }
    }
}

/** What a download needs, before it starts: some games are larger than the phone. */
@Composable fun FetchSheet(g: Game) {
    val size by produceState<Result<Long>?>(null, g.id) { value = withContext(Dispatchers.IO) { runCatching { Me.size(g.app!!) } } }
    val free = remember { App.now.filesDir.usableSpace }
    val paid = remember { runCatching { App.now.getSystemService(android.net.ConnectivityManager::class.java).isActiveNetworkMetered }.getOrDefault(false) }
    val s = size; val n = s?.getOrNull(); val fits = n != null && n > 0 && n + (1L shl 30) < free
    Sheet({ Nav.fetching = null }) {
        Words(g.name, 23.sp, 700, lines = 2)
        Words(when {
            s == null -> t("Asking Steam how large it is …", "Frage Steam, wie groß es ist …")
            Me.ended -> t("Steam wants you to sign in again. You find it in the settings.", "Steam möchte, dass du dich neu anmeldest. Das geht in den Einstellungen.")
            n == null -> t("Steam is not reachable right now.", "Steam ist gerade nicht erreichbar.")
            n == 0L -> t("Steam has no Windows version of this game.", "Von diesem Spiel gibt es bei Steam keine Windows-Version.")
            !fits -> t("It needs ${Here.size(n)}, but only ${Here.size(free)} are free on this phone.", "Es braucht ${Here.size(n)}, aber auf diesem Handy sind nur ${Here.size(free)} frei.")
            else -> t("Needs ${Here.size(n)}, ${Here.size(free)} are free.", "Braucht ${Here.size(n)}, ${Here.size(free)} sind frei.") + if (paid) t(" This phone is on mobile data right now.", " Dieses Handy nutzt gerade mobile Daten.") else ""
        }, 15.sp, color = Quiet)
        if (fits) Words(t("Games that insist on Steam running beside them do not start on the phone. Games that need DirectX 12 start only if the phone's graphics driver can do enough.", "Spiele, die ein laufendes Steam neben sich verlangen, starten auf dem Handy nicht. Spiele, die DirectX 12 brauchen, starten nur, wenn der Grafiktreiber des Handys genug kann."), 13.sp, color = Quiet)
        Answers(t("Cancel", "Abbrechen"), if (fits) "Download" else null, { Nav.fetching = null }) { Nav.fetching = null; Here.steam(g) }
    }
}

/** A newer Medium: what is new, how large, and how far it is. */
@Composable fun UpdateSheet() {
    val r = Update.found
    if (r == null) {
        val say = Update.say ?: return
        Sheet(Update::later) { Words(say, 15.sp, color = Quiet); Second("OK", act = Update::later) }
        return
    }
    val paid = remember { runCatching { App.now.getSystemService(android.net.ConnectivityManager::class.java).isActiveNetworkMetered }.getOrDefault(false) }
    Sheet(Update::later) {
        Words(t("Medium ${r.version} is here", "Medium ${r.version} ist da"), 23.sp, 700)
        val notes = t(r.en, r.de.ifEmpty { r.en })
        if (r.news.isNotEmpty()) Column(Modifier.weight(1f, false).verticalScroll(rememberScrollState()).padding(vertical = 6.dp), Arrangement.spacedBy(16.dp)) {
            for (n in r.news) Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Icon(if (known(n.icon)) n.icon else "sparkles", 24.dp)
                val title = t(n.en.first, n.de.first); val text = t(n.en.second, n.de.second)
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) { Words(title, 16.sp, 700); Words(text, 14.5.sp, color = Quiet) }
            }
        } else if (notes.isNotEmpty()) Words(notes, 15.sp, color = Quiet, lines = 12)
        Words(Here.size(r.size) + if (paid) t(" · This phone is on mobile data right now.", " · Dieses Handy nutzt gerade mobile Daten.") else "", 13.sp, color = Quiet)
        Update.say?.let { Words(it, 15.sp) }
        when (Update.phase) {
            Update.Phase.Idle -> {
                Answers(t("Later", "Später"), t("Update", "Aktualisieren"), Update::later) { Update.start() }
                Words(t("Skip this version", "Diese Version überspringen"), 15.sp, 500, Quiet, Modifier.tap { Update.skip() }.fillMaxWidth().padding(vertical = 8.dp), center = true)
            }
            Update.Phase.Allow -> {
                Words(t("Android asks you once to let Medium install its updates: switch that on, then come back.", "Android fragt einmal, ob Medium seine Updates installieren darf: Schalte das ein und komm dann zurück."), 15.sp)
                Answers(t("Cancel", "Abbrechen"), t("Open settings", "Einstellungen öffnen"), Update::cancel) { Update.allow() }
            }
            Update.Phase.Loading -> {
                Bar((Update.done.toDouble() / r.size).toFloat())
                Words(t("${Here.size(Update.done)} of ${Here.size(r.size)}. Keep Medium open.", "${Here.size(Update.done)} von ${Here.size(r.size)}. Lass Medium offen."), 13.sp, color = Quiet)
                Second(t("Cancel", "Abbrechen"), modifier = Modifier.fillMaxWidth(), act = Update::cancel)
            }
            Update.Phase.Waiting -> {
                Words(t("Android installs it now and closes Medium for that. Open it again afterwards.", "Android installiert es jetzt und schließt Medium dafür. Öffne es danach wieder."), 15.sp)
                Second(t("Cancel", "Abbrechen"), modifier = Modifier.fillMaxWidth(), act = Update::cancel)
            }
        }
    }
}

/** The lowest price a game ever had, from CheapShark's open archive, in dollars. Its link is the archive's one condition. */
data class Low(val dollars: Double, val regular: Double, val at: Long, val link: String?) {
    companion object {
        private val known = java.util.concurrent.ConcurrentHashMap<Int, Low>()
        private fun get(q: String) = String(Web.bytes("https://www.cheapshark.com/api/1.0/games?$q", 1 shl 20))
        fun of(app: Int): Low? = known[app] ?: runCatching {
            val id = JSONArray(get("steamAppID=$app")).objects().first { it.optString("steamAppID") == "$app" }.getString("gameID").also { require(it.all(Char::isDigit)) }
            parse(get("id=$id"))
        }.getOrNull()?.also { known[app] = it }
        fun parse(s: String): Low? = runCatching {
            val o = JSONObject(s); val low = o.getJSONObject("cheapestPriceEver"); val deals = o.getJSONArray("deals").objects()
            val full = (deals.firstOrNull { it.optString("storeID") == "1" }?.optString("retailPrice")?.toDoubleOrNull() ?: deals.mapNotNull { it.optString("retailPrice").toDoubleOrNull() }.maxOrNull())!!
            val best = deals.minByOrNull { it.optString("price").toDoubleOrNull() ?: 1e9 }?.optString("dealID")?.takeIf { d -> d.isNotEmpty() && d.all { it.code < 128 && (it.isLetterOrDigit() || it in "%-._~") } }
            Low(low.getString("price").toDouble(), full, low.getLong("date"), best?.let { "https://www.cheapshark.com/redirect?dealID=$it" }).takeIf { full > 0 && it.at > 0 }
        }.getOrNull()
    }
}
@Composable fun Lowest(app: Int) {
    val low by produceState<Low?>(null, app) { value = withContext(Dispatchers.IO) { Low.of(app) } }
    low?.let { l -> Panel(t("Lowest price ever", "Niedrigster Preis bisher"), Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
        Inside { Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.Bottom) {
            Words("$" + "%.2f".format(java.util.Locale.US, l.dollars), 27.sp, 700)
            Words(java.text.SimpleDateFormat("LLLL yyyy", java.util.Locale.getDefault()).format(l.at * 1000) + t(", regular price $", ", regulär $") + "%.2f".format(java.util.Locale.US, l.regular), 13.sp, color = Quiet, modifier = Modifier.padding(bottom = 4.dp))
        } }
        l.link?.let { Setting("tag", t("Cheapest today", "Heute am günstigsten"), t("At CheapShark", "Bei CheapShark"), end = "arrow.up.forward") { web(it) } }
    } }
}
@Composable fun NewsPart(app: Int) {
    val news by produceState<List<News>>(emptyList(), app) { value = withContext(Dispatchers.IO) { News.of(app) }.orEmpty() }
    if (news.isNotEmpty()) Panel(t("News", "Neuigkeiten"), Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) { for (n in news.take(3)) Setting(null, n.title, ago(n.at), end = "arrow.up.forward") { web(n.link) } }
}
