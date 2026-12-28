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

@Composable private fun Part(name: String, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxWidth().padding(top = 30.dp), Arrangement.spacedBy(12.dp)) { Words(name, 20.sp, 700); content() }
@Composable private fun Say(s: String) = Words(s, 15.sp, color = Quiet)

@Composable fun SettingsPage() = Column(Modifier.fillMaxSize().statusBarsPadding().soft().verticalScroll(rememberScrollState()).padding(20.dp).padding(bottom = 40.dp)) {
    Round("chevron.left", t("Back", "Zurück")) { Nav.settings = false }
    Words(t("Settings", "Einstellungen"), 31.sp, 700, modifier = Modifier.padding(top = 20.dp))
    Part("Steam") {
        if (!Me.signedIn) {
            Say(t("Sign in to see your library here and to download your games onto this phone.", "Melde dich an, um hier deine Bibliothek zu sehen und deine Spiele auf dieses Handy zu laden."))
            Main(t("Sign in with Steam", "Mit Steam anmelden"), "person") { Nav.signing = true }
        } else {
            Say(if (Me.ended) t("${Me.name}: Steam ended the sign-in.", "${Me.name}: Steam hat die Anmeldung beendet.") else t("Signed in as ${Me.name} · ${Me.games.size} games", "Angemeldet als ${Me.name} · ${Me.games.size} Spiele"))
            if (Me.ended) Main(t("Sign in again", "Neu anmelden"), "person") { Nav.signing = true }
            var sure by remember { mutableStateOf(false) }; LaunchedEffect(sure) { if (sure) { delay(3500); sure = false } }
            Second(if (sure) t("Press again to sign out", "Zum Abmelden nochmal") else t("Sign out", "Abmelden")) { if (sure) { Me.signOut(); sure = false } else sure = true }
        }
    }
    Part(t("Computer", "Computer")) {
        val home = Link.home
        if (home == null) {
            Say(t("Start games on your Mac or PC from here, bring them over and use the phone as a controller.", "Starte von hier aus Spiele auf deinem Mac oder PC, hol sie herüber und nutze das Handy als Controller."))
            Second(t("Connect a computer", "Computer verbinden"), "display") { Nav.connecting = true }
        } else {
            Say(if (Link.state == Link.State.Connected) t("Connected to ${home.name}", "Verbunden mit ${home.name}") else t("Looking for ${home.name}", "Suche ${home.name}"))
            var sure by remember { mutableStateOf(false) }; LaunchedEffect(sure) { if (sure) { delay(3500); sure = false } }
            Second(if (sure) t("Press again to disconnect", "Zum Trennen nochmal") else t("Disconnect", "Trennen")) { if (sure) { Link.forget(); sure = false } else sure = true }
        }
    }
    Part(t("On this phone", "Auf diesem Handy")) {
        val own = Here.games.sortedByDescending { it.bytes }
        val free = remember(own, Here.copying == null) { App.now.filesDir.usableSpace }
        Say(if (own.isEmpty()) t("No games yet · ${Here.size(free)} free", "Noch keine Spiele · ${Here.size(free)} frei") else t("${Here.size(own.sumOf { it.bytes })} of games · ${Here.size(free)} free", "${Here.size(own.sumOf { it.bytes })} Spiele · ${Here.size(free)} frei"))
        for (o in own) key(o.id) { Line(o.app, o.name, listOfNotNull(Here.size(o.bytes), if (o.last > 0) t("played ${ago(o.last)}", "gespielt ${ago(o.last)}") else t("not played yet", "noch nicht gespielt")).joinToString(" · ")) { Nav.open(Here.all().firstOrNull { Here.of(it) == o } ?: o.game) } }
        val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }
        Second(t("Add a game's folder", "Ordner eines Spiels hinzufügen"), "folder.badge.plus") { folder.launch(null) }
    }
    val all = remember(Shelf.games, Here.games, Me.games) { Here.all() }
    if (all.size > 1 && all.any { it.min > 0 }) Part(t("Your games in numbers", "Deine Spiele in Zahlen")) {
        Say(t("${all.size} games, ${all.count { it.min == 0 }} never played, ${hours(all.sumOf { it.min })} in all", "${all.size} Spiele, ${all.count { it.min == 0 }} nie gespielt, ${hours(all.sumOf { it.min })} insgesamt"))
        for (g in all.filter { it.min > 0 }.sortedByDescending { it.min }.take(5)) key(g.id) { Line(g.app, g.name, hours(g.min)) { Nav.open(g) } }
    }
    Part(t("For you", "Für dich")) {
        Say(if (Nav.taste.empty) t("Tell Medium what you like to play, and the shop starts with games picked for you.", "Sag Medium, was du gern spielst, dann beginnt der Shop mit Spielen für dich.") else (Nav.taste.genres.map { TasteWords.title(it) }).take(4).joinToString(", ").ifEmpty { t("Your answers count.", "Deine Antworten zählen.") })
        Second(t("Your taste", "Dein Geschmack"), "heart") { Nav.tasting = true }
    }
    Part("Updates") {
        val taps = remember { Taps() }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f).pointerInput(Unit) { detectTapGestures { if (taps.tap(android.os.SystemClock.uptimeMillis())) Nav.disc = true } }, Arrangement.spacedBy(2.dp)) {
                Words("Medium " + remember { Update.version }, 16.sp, 600)
                Words(Update.say ?: Update.found?.let { t("Version ${it.version} is ready.", "Version ${it.version} ist bereit.") } ?: t("Installed on this phone", "Auf diesem Handy installiert"), 13.sp, color = Quiet)
            }
            if (Update.found == null) Second(if (Update.looking) t("Looking …", "Sehe nach …") else t("Look now", "Jetzt suchen")) { Update.ask(true) }
            else Main(t("Update", "Aktualisieren"), null) { Update.open() }
        }
        val auto = t("Tell me about updates", "Bei Updates Bescheid sagen")
        Row(Modifier.fillMaxWidth().tap(auto) { Update.looks(!Update.on) }.semantics { stateDescription = if (Update.on) t("On", "An") else t("Off", "Aus") }.padding(vertical = 4.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { Words(auto, 16.sp, 600); Words(t("Medium looks when you open it. You decide whether to install.", "Medium sieht beim Öffnen nach. Ob du installierst, entscheidest du."), 13.sp, color = Quiet) }
            Switch(Update.on)
        }
    }
    Part("Feedback") {
        Say(t("Tell me what’s missing, what you like or what doesn’t work.", "Sag mir, was fehlt, was dir gefällt oder was nicht klappt."))
        Second(t("Write to the developer", "Dem Entwickler schreiben"), "flag") { Nav.telling = true }
        Second(t("Medium on Discord", "Medium auf Discord"), "person.2") { web("https://discord.gg/5yNquwsZMH") }
    }
    Part(t("Privacy", "Datenschutz")) {
        Say(t("Reports to the developer: ", "Berichte an den Entwickler: ") + if (Reports.said.kinds.isEmpty()) t("off. Medium sends nothing.", "aus. Medium schickt nichts.") else Reports.Group.entries.filter { it.isOn(Reports.said.kinds) }.joinToString(", ") { it.title() })
        Second(t("Choose …", "Auswählen …")) { Nav.reports = true }
    }
    Part(t("About Medium", "Über Medium")) {
        Second(t("How Medium is made", "Wie Medium entsteht"), "sparkles") { Nav.letter = true }
        Second(t("Thanks and licences", "Dank und Lizenzen"), "heart") { Nav.licences = true }
    }
}

@Composable private fun Line(app: Int?, name: String, below: String, act: () -> Unit) = Row(Modifier.fillMaxWidth().tap(act = act).padding(vertical = 3.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
    val a by art(app, Kind.Header, 300)
    Box(Modifier.size(103.dp, 48.dp).clip(RoundedCornerShape(11.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
    Column(Modifier.weight(1f)) { Words(name, 15.sp, 600, lines = 1); Words(below, 13.sp, color = Quiet, lines = 1) }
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
        if (open) { if (Me.code != 0) Entry(code, "Code", KeyboardType.Ascii, ImeAction.Done, ::send) { code = it.take(10) } }
        else if (!asking) {
            Entry(name, t("Steam account name", "Steam-Accountname"), KeyboardType.Ascii, ImeAction.Next) { name = it.take(100) }
            Entry(pass, t("Password", "Passwort"), KeyboardType.Password, ImeAction.Go, ::go) { pass = it.take(200) }
        }
        Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Second(t("Cancel", "Abbrechen"), act = ::close)
            if (open) {
                if (Me.code != 0 && (code.isNotEmpty() || !Me.app)) Main(t("Send code", "Code senden"), null, act = ::send)
                else if (Me.app) Main(t("Open the Steam app", "Steam-App öffnen"), null) { App.now.packageManager.getLaunchIntentForPackage("com.valvesoftware.android.steam.community")?.let { runCatching { App.now.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } } ?: run { Shelf.note = t("The Steam app is not on this phone. Confirm it where you have it.", "Die Steam-App ist nicht auf diesem Handy. Bestätige es dort, wo du sie hast.") } }
            } else if (!asking) Main(t("Sign in", "Anmelden"), null, act = ::go)
        }
    }
}
@Composable private fun Entry(value: String, hint: String, kind: KeyboardType, key: ImeAction, done: () -> Unit = {}, change: (String) -> Unit) =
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
        Second(t("Open camera", "Kamera öffnen")) { runCatching { App.now.startActivity(Intent(android.provider.MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
        Main(t("Paste code", "Code einfügen"), null) { pasteCode(); if (MainActivity.asked != null) Nav.connecting = false }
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
        Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Second(t("Cancel", "Abbrechen")) { Nav.fetching = null }
            if (fits) Main("Download", "tray.and.arrow.down") { Nav.fetching = null; Here.steam(g) }
        }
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
                Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Second(t("Later", "Später"), act = Update::later)
                    Main(t("Update", "Aktualisieren"), null) { Update.start() }
                }
                Words(t("Skip this version", "Diese Version überspringen"), 15.sp, 500, Quiet, Modifier.tap { Update.skip() }.padding(vertical = 8.dp))
            }
            Update.Phase.Allow -> {
                Words(t("Android asks you once to let Medium install its updates: switch that on, then come back.", "Android fragt einmal, ob Medium seine Updates installieren darf: Schalte das ein und komm dann zurück."), 15.sp)
                Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Second(t("Cancel", "Abbrechen"), act = Update::cancel)
                    Main(t("Open settings", "Einstellungen öffnen"), null) { Update.allow() }
                }
            }
            Update.Phase.Loading -> {
                Bar((Update.done.toDouble() / r.size).toFloat())
                Words(t("${Here.size(Update.done)} of ${Here.size(r.size)}. Keep Medium open.", "${Here.size(Update.done)} von ${Here.size(r.size)}. Lass Medium offen."), 13.sp, color = Quiet)
                Second(t("Cancel", "Abbrechen"), act = Update::cancel)
            }
            Update.Phase.Waiting -> {
                Words(t("Android installs it now and closes Medium for that. Open it again afterwards.", "Android installiert es jetzt und schließt Medium dafür. Öffne es danach wieder."), 15.sp)
                Second(t("Cancel", "Abbrechen"), act = Update::cancel)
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
    low?.let { l -> Column(Modifier.padding(horizontal = 24.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
        Words(t("Lowest price ever", "Niedrigster Preis bisher"), 20.sp, 700)
        Words("$" + "%.2f".format(java.util.Locale.US, l.dollars) + t(" in ", " im ") + java.text.SimpleDateFormat("LLLL yyyy", java.util.Locale.getDefault()).format(l.at * 1000) + t(", regular price $", ", regulär $") + "%.2f".format(java.util.Locale.US, l.regular), 15.sp, color = Quiet)
        l.link?.let { Second(t("Cheapest today, at CheapShark", "Heute am günstigsten, bei CheapShark"), "arrow.up.forward") { web(it) } }
    } }
}
@Composable fun NewsPart(app: Int) {
    val news by produceState<List<News>>(emptyList(), app) { value = withContext(Dispatchers.IO) { News.of(app) }.orEmpty() }
    if (news.isNotEmpty()) Column(Modifier.padding(horizontal = 24.dp, vertical = 12.dp), Arrangement.spacedBy(14.dp)) {
        Words(t("News", "Neuigkeiten"), 20.sp, 700)
        for (n in news.take(3)) Column(Modifier.fillMaxWidth().tap { web(n.link) }) { Words(n.title, 15.sp, 600, lines = 2); Words(ago(n.at), 13.sp, color = Quiet) }
    }
}
