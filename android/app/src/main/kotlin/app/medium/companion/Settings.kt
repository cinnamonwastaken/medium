package app.medium.companion

import android.content.ActivityNotFoundException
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
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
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
    Part("Medium") {
        val taps = remember { Taps() }
        Words("Version " + remember { Update.version }, 15.sp, color = Quiet, modifier = Modifier.pointerInput(Unit) { detectTapGestures { if (taps.tap(android.os.SystemClock.uptimeMillis())) Nav.disc = true } }.padding(vertical = 4.dp))
        Update.found?.let { r ->
            Say(t("Medium ${r.version} is here.", "Medium ${r.version} ist da."))
            Main(t("Update", "Aktualisieren"), null) { Update.open() }
        }
        Second(if (Update.looking) t("Looking …", "Sehe nach …") else t("Look now", "Jetzt nachsehen")) { Update.ask(true) }
        Update.say?.let { Say(it) }
        Words(t("Look for updates", "Nach Updates suchen"), 15.sp, 600)
        Choice(listOf(true to t("On", "An"), false to t("Off", "Aus")), Update.on, size = 15.sp) { Update.looks(it) }
        Second(t("Licences", "Lizenzen")) { Nav.licences = true }
    }
}

@Composable private fun Line(app: Int?, name: String, below: String, act: () -> Unit) = Row(Modifier.fillMaxWidth().tap(act = act).padding(vertical = 3.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
    val a by art(app, Kind.Header, 300)
    Box(Modifier.size(103.dp, 48.dp).clip(RoundedCornerShape(11.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
    Column(Modifier.weight(1f)) { Words(name, 15.sp, 600, lines = 1); Words(below, 13.sp, color = Quiet, lines = 1) }
}

/** The yes is given in Steam's own app: no password passes through Medium. */
@Composable fun SignSheet() {
    LaunchedEffect(Unit) { Me.begin() }
    LaunchedEffect(Me.step) { if (Me.step == Me.Step.None && Me.signedIn && !Me.ended) Nav.signing = false }
    fun close() { Me.cancel(); Nav.signing = false }
    var missing by remember { mutableStateOf(false) }
    Sheet(::close) {
        Words(t("Sign in with Steam", "Mit Steam anmelden"), 23.sp, 700)
        Words(when {
            missing -> t("The Steam app is not on this phone. Install it from the Play Store and sign in there, then come back.", "Die Steam-App ist nicht auf diesem Handy. Installiere sie aus dem Play Store und melde dich dort an, dann komm zurück.")
            Me.step == Me.Step.Asking -> t("Connecting to Steam …", "Verbinde mit Steam …")
            Me.step == Me.Step.Seen -> t("Steam has seen it. Confirm there, then come back here.", "Steam hat es gesehen. Bestätige dort und komm dann hierher zurück.")
            Me.step == Me.Step.Failed -> t("That did not work. Try it again.", "Das hat nicht geklappt. Versuch es noch einmal.")
            else -> t("The Steam app asks whether this is you. Approve it there and come back. Medium never sees your password.", "Die Steam-App fragt, ob du das bist. Bestätige es dort und komm zurück. Medium sieht dein Passwort nie.")
        }, 15.sp, color = Quiet)
        Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Second(t("Cancel", "Abbrechen"), act = ::close)
            if (Me.step == Me.Step.Failed) Main(t("Try again", "Nochmal"), null) { missing = false; Me.begin() }
            else Me.link?.let { l -> Main(t("Open the Steam app", "Steam-App öffnen"), null) { try { App.now.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(l)).setPackage("com.valvesoftware.android.steam.community").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); missing = false } catch (_: ActivityNotFoundException) { missing = true } } }
        }
    }
}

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
        if (fits) Words(t("Games that insist on Steam running beside them do not start on the phone, and neither do games that need DirectX 12.", "Spiele, die ein laufendes Steam neben sich verlangen, starten auf dem Handy nicht, ebenso Spiele, die DirectX 12 brauchen."), 13.sp, color = Quiet)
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
        if (notes.isNotEmpty()) Words(notes, 15.sp, color = Quiet, lines = 12)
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
