package app.medium.companion

import kotlinx.coroutines.flow.collectLatest
import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val Bottom = 180.dp
/** Behind buttons and the clock where art lies under them. */
private val Dark = Color(0x99101116)

/** To the minute, for one round. */
fun span(min: Int) = if (min < 60 || min % 60 == 0) hours(min) else "${hours(min)} ${min % 60} min"
fun hours(min: Int) = if (min < 60) "$min min" else "${"%,d".format(min / 60)} ${t("h", "Std.")}"
fun ago(s: Long): String {
    val d = (System.currentTimeMillis() / 1000 - s) / 86400
    return when { d <= 0L -> t("today", "heute"); d == 1L -> t("yesterday", "gestern"); d < 31 -> t("$d days ago", "vor $d Tagen")
        d < 365 -> (d / 30).let { if (it == 1L) t("a month ago", "vor einem Monat") else t("$it months ago", "vor $it Monaten") }; else -> (d / 365).let { if (it == 1L) t("a year ago", "vor einem Jahr") else t("$it years ago", "vor $it Jahren") } }
}
private fun facts(g: Game) = listOfNotNull(if (Here.of(g) != null) t("On this phone", "Auf diesem Handy") else null, if (g.last > 0) t("Played ${ago(g.last)}", "Gespielt ${ago(g.last)}") else null, if (g.min > 0) hours(g.min) else null).joinToString(" · ")

// MARK: Home

@Composable fun HomePage() {
    val games = remember(Shelf.games, Here.games, Me.games) { Here.all().let { all -> (all.filter { it.installed } + all.filter { !it.installed }).take(40) } }
    if (games.isEmpty()) { Welcome(); return }
    // The game itself, not its place in the row: after playing, the order is another one.
    var at by rememberSaveable { mutableStateOf("") }; var way by remember { mutableIntStateOf(0) }
    val i = games.indexOfFirst { it.id == at }.coerceAtLeast(0); val g = games[i]
    // Again each time Home comes back: another game's page has put its art there meanwhile.
    LaunchedEffect(g.app) { snapshotFlow { Nav.tab == Tab.Home && Nav.page == null }.collectLatest { if (it) { delay(220); Nav.art = g.app } } }
    val jump = remember { mutableStateOf<Int?>(null) }
    // The dice tumbles while the covers run to what it chose; a shake of the phone rolls it too.
    var rolls by remember { mutableIntStateOf(0) }; val tumble = remember { Animatable(0f) }
    LaunchedEffect(rolls) { if (rolls > 0) { tumble.snapTo(0f); tumble.animateTo(720f, tween(750, easing = FastOutSlowInEasing)) } }
    val latest by rememberUpdatedState(games)
    // Reads what is there now: the shake's listener may hold on to an older copy of this function.
    fun roll() {
        val games = latest; if (games.size <= 2) return
        val i = games.indexOfFirst { it.id == at }.coerceAtLeast(0)
        val open = games.indices.filter { it != i && !games[it].locked && Marks.stage(games[it]) != Stage.Finished }
        val ready = open.filter { games[it].installed }.ifEmpty { open }
        val n = ready[Stages.draw(ready.map { Stages.bonus(Marks.stage(games[it])) }, Math.random()) ?: return]
        rolls++; jump.value = n
    }
    OnShake({ Nav.shakes && Nav.resumed && Nav.tab == Tab.Home && Nav.layers.isEmpty() && !Nav.playing && !Nav.signing && !Nav.connecting && Nav.fetching == null && MainActivity.asked == null && !Update.show && !Nav.disc && !Nav.tonight && !Nav.telling && !Nav.letter && !Nav.reports && Nav.leaving == null }) { roll() }
    val offered by chance(games); val rows = homeRows(games, offered)
    val scroll = rememberScrollState(); val scope = rememberCoroutineScope()
    // The covers keep the whole screen; the rows come below them.
    BoxWithConstraints(Modifier.fillMaxSize()) { val high = maxHeight
    Column(if (rows.isEmpty()) Modifier.fillMaxSize() else Modifier.fillMaxSize().soft().verticalScroll(scroll)) {
    Column(Modifier.fillMaxWidth().height(high).padding(bottom = 120.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Head("Medium", { Reach() }) {
            // One shape for the three, so that they don't lie on the picture like loose coins.
            Row(Modifier.clip(CircleShape).background(Dark).padding(horizontal = 4.dp)) {
                Round("magnifyingglass", t("Search your games", "In deinen Spielen suchen"), ground = Color.Transparent) { Nav.tab = Tab.Library }
                Round("flag", t("Feedback and problems", "Feedback und Probleme"), ground = Color.Transparent) { Nav.telling = true }
                Gear(Color.Transparent) { Nav.settings = true }
            }
        }
        Flow(games, i, Modifier.weight(1f).fillMaxWidth(), { n, w -> at = games[n].id; way = w }, jump) { Nav.open(it) }
        Turning(g.name, way, 31.sp, modifier = Modifier.padding(horizontal = 24.dp))
        Turning(facts(g).ifEmpty { if (g.installed) t("Not played yet", "Noch nicht gespielt") else t("Not installed", "Nicht installiert") }, way, 14.sp, 400, Quiet, Modifier.padding(horizontal = 24.dp, vertical = 4.dp))
        Spacer(Modifier.height(14.dp))
        // On the left time and mood choose, on the right the dice.
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (games.size > 2) Round("hourglass.bottomhalf.filled", t("What fits today?", "Was passt heute?"), 52.dp) { Nav.tonight = true } else Spacer(Modifier.width(52.dp))
            Act(g, Modifier.widthIn(min = 168.dp))
            if (games.size > 2) Turned("dice", t("Pick for me", "Such mir was aus"), 52.dp, Soft, { tumble.value }, ::roll) else Spacer(Modifier.width(52.dp))
        }
        if (rows.isNotEmpty()) Box(Modifier.padding(top = 4.dp).tap(t("More below", "Mehr darunter")) { scope.launch { scroll.animateScrollTo(scroll.maxValue) } }.size(48.dp, 28.dp), Alignment.Center) { Icon("chevron.down", 16.dp, Quiet) }
        Spacer(Modifier.height(if (Here.copying != null || Here.arrived != null) 78.dp else if (Shelf.running != null || Shelf.loading.isNotEmpty()) 66.dp else 0.dp))
    }
    if (rows.isNotEmpty()) { HomeRowsPart(rows, games, offered); Spacer(Modifier.height(Bottom)) }
    } }
}

/** Whether Medium on the computer is there. */
@Composable private fun Reach() { if (Link.home != null) Row(Modifier, Arrangement.spacedBy(7.dp), Alignment.CenterVertically) {
    val on = Link.state == Link.State.Connected
    Icon(if (Link.home?.platform == "windows") "display" else "macwindow", 16.dp, if (on) Color.White else Quiet)
    Words(if (on) Link.home?.name ?: "" else t("Looking for ${Link.home?.name} …", "Suche ${Link.home?.name} …"), 13.sp, 500, if (on) Color.White else Quiet, lines = 1)
} }

/** The main action of a game in the library. */
@Composable fun Act(g: Game, modifier: Modifier = Modifier) {
    val own = Here.of(g); val copy = Here.copying?.takeIf { it.of == g.id }
    val r = Shelf.running?.takeIf { it.id == g.id }; val d = Shelf.loading.firstOrNull { it.app == g.app }
    fun send(what: String) { if (Link.state == Link.State.Connected) Link.say(what) { put("id", g.id) } else Shelf.note = t("Medium is not reachable. Is it open on ${Link.home?.name}, in the same Wi-Fi?", "Medium ist nicht erreichbar. Ist es auf ${Link.home?.name} offen, im selben WLAN?") }
    when {
        r != null && r.starting -> Main(t("Starting …", "Startet …"), null, modifier) { }
        r != null -> Main("Controller", "gamecontroller.fill", modifier) { Nav.playing = true }
        copy == null && own != null && own.unfinished && !g.locked -> Main(t("Finish the update", "Update abschließen"), "arrow.clockwise", modifier) { Here.steam(g) }
        copy == null && own != null && !g.locked -> Main(t("Play", "Spielen"), "play.fill", modifier) { Here.play(own) }
        d != null -> Main(if (d.part >= 0) "${(d.part * 100).toInt()} %" else d.title, "tray.and.arrow.down", modifier) { Nav.activity = true }
        g.locked -> Main(t("Locked", "Gesperrt"), "lock.fill", modifier) { Shelf.note = t("Only a parent can unlock this, in Medium on the computer.", "Das können nur deine Eltern freigeben, in Medium am Computer.") }
        copy != null -> Main("${(copy.part * 100).toInt()} %", "tray.and.arrow.down", modifier) { Nav.open(g) }
        g.installed && (Link.state == Link.State.Connected || !Me.has(g.app)) -> Main(t("Play", "Spielen"), "play.fill", modifier) { send("play") }
        Me.has(g.app) -> Main("Download", "tray.and.arrow.down", modifier) { Nav.fetching = g }
        else -> Main(t("Install", "Installieren"), "tray.and.arrow.down", modifier) { send("install") }
    }
}

/** Where a game lies: here, on the computer, or on its way. */
@Composable private fun Place(g: Game) {
    val own = Here.of(g); val copy = Here.copying?.takeIf { it.of == g.id }; val computer = Shelf.games.firstOrNull { it.id == g.id }; val near = Link.state == Link.State.Connected
    var asking by remember(g.id) { mutableStateOf(false) }
    LaunchedEffect(asking) { if (asking) { delay(4000); asking = false } }
    if (g.locked) return
    var gone by remember(g.id) { mutableStateOf(false) }; val half = remember(g.id, copy, own, gone) { !gone && Here.half(g) }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        if (copy != null) {
            Spacer(Modifier.height(12.dp)); Words(if (copy.total > 0) t("${Here.size(copy.done)} of ${Here.size(copy.total)} on this phone", "${Here.size(copy.done)} von ${Here.size(copy.total)} auf diesem Handy") else t("Looking at the files …", "Schaue nach den Dateien …"), 14.sp, color = Quiet)
            Spacer(Modifier.height(10.dp)); Second(t("Stop", "Anhalten")) { Here.cancel() }
        } else if (own != null) {
            Spacer(Modifier.height(10.dp)); Words(t("On this phone · ${Here.size(own.bytes)}", "Auf diesem Handy · ${Here.size(own.bytes)}"), 13.sp, color = Quiet)
            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (near && computer?.installed == true) Second(t("Play on ${Link.home?.name}", "Auf ${Link.home?.name}").take(26), "display") { Link.say("play") { put("id", g.id) } }
                if (own.fromSteam) Round("arrow.clockwise", t("Look for an update", "Nach einem Update suchen")) { Here.steam(g) }
                Round("slider.horizontal.3", t("Game settings", "Spieleinstellungen")) { Nav.tuning = own }
                Round("trash", t("Remove from this phone", "Vom Handy löschen")) { asking = true }
            }
            if (own.steam) { Spacer(Modifier.height(12.dp)); Words(t("This game talks to Steam. If it insists on Steam running beside it, it does not start on the phone.", "Dieses Spiel spricht mit Steam. Verlangt es ein laufendes Steam neben sich, startet es auf dem Handy nicht."), 13.sp, color = Quiet, modifier = Modifier.padding(horizontal = 32.dp), center = true) }
            if (asking) { Spacer(Modifier.height(12.dp)); Words(t("Delete it here, with saves that lie in its folder?", "Hier löschen, mit Spielständen in seinem Ordner?"), 14.sp, color = Quiet, center = true); Spacer(Modifier.height(8.dp)); Second(t("Delete", "Löschen"), "trash") { Here.remove(own); if (g.id.startsWith("here:")) Nav.page = null; asking = false } }
        } else if (near && computer?.installed == true) { Spacer(Modifier.height(10.dp)); Words(t("Runs on ${Link.home?.name}", "Läuft auf ${Link.home?.name}"), 13.sp, color = Quiet); Spacer(Modifier.height(12.dp)); Second(t("Put on this phone", "Aufs Handy holen"), "iphone.gen3.radiowaves.left.and.right") { Here.fetch(computer) } }
        else if (near && computer != null && Me.has(g.app)) { Spacer(Modifier.height(12.dp)); Second(t("Install on ${Link.home?.name}", "Auf ${Link.home?.name} installieren").take(34), "display") { Link.say("install") { put("id", g.id) } } }
        if (half) { Spacer(Modifier.height(12.dp)); Words(t("Part of it is on this phone already.", "Ein Teil liegt schon auf diesem Handy."), 13.sp, color = Quiet); Spacer(Modifier.height(8.dp)); Second(t("Delete this part", "Diesen Teil löschen"), "trash") { Here.drop(g); gone = true } }
    }
}

/** Many camera apps open web links only and copy everything else. The clipboard is read only on this button. */
fun pasteCode() {
    val board = App.now.getSystemService(android.content.ClipboardManager::class.java)
    val text = runCatching { board.primaryClip?.getItemAt(0)?.coerceToText(App.now)?.toString() }.getOrNull().orEmpty()
    // Keyboards and notes slip in spaces and line breaks; the code itself has none.
    val offer = Regex("medium://pair\\?\\S+", RegexOption.IGNORE_CASE).find(text.filterNot(Char::isWhitespace))?.let { Offer.of(it.value) }
    if (offer == null) { Shelf.note = t("There is no code from Medium in the clipboard. Scan it with the camera and copy it first.", "In der Zwischenablage ist kein Code von Medium. Scanne ihn erst mit der Kamera und kopiere ihn."); return }
    // The code holds a key: it does not stay lying around.
    runCatching { board.clearPrimaryClip() }
    MainActivity.asked = offer
}

@Composable private fun Welcome() = Column(Modifier.fillMaxSize()) {
    Head("Medium") { Gear(Dark) { Nav.settings = true } }
    Ways(Modifier.weight(1f))
}
@Composable private fun Ways(modifier: Modifier) = Column(modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 32.dp).padding(top = 24.dp, bottom = 120.dp), Arrangement.Center) {
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }; val copy = Here.copying
    val linking = Link.pairing || Link.home != null && !Me.signedIn
    when {
        linking -> {
            Icon("macwindow", 54.dp, modifier = Modifier.sway()); Spacer(Modifier.height(24.dp))
            Words(if (Link.pairing) t("Connecting …", "Verbinde …") else t("Looking for ${Link.home?.name}", "Suche ${Link.home?.name}"), 31.sp, 700); Spacer(Modifier.height(12.dp))
            Words(if (Link.pairing) t("If your computer asks whether Medium may accept connections, allow it there.", "Fragt dein Computer, ob Medium Verbindungen annehmen darf, erlaube es dort.") else t("Medium has to be open there, in the same Wi-Fi.", "Medium muss dort offen sein, im selben WLAN."), 16.sp, color = Quiet)
            Spacer(Modifier.height(28.dp))
            if (Link.pairing) Second(t("Cancel", "Abbrechen")) { Link.cancel() } else Second(t("Sign in with Steam", "Mit Steam anmelden"), "person") { Nav.signing = true }
        }
        Me.signedIn -> {
            Words(t("Fetching your games", "Hole deine Spiele"), 31.sp, 700); Spacer(Modifier.height(12.dp))
            Words(if (Me.ended) t("Steam wants you to sign in again.", "Steam möchte, dass du dich neu anmeldest.") else t("They show here as soon as Steam answers.", "Sie stehen hier, sobald Steam antwortet."), 16.sp, color = Quiet); Spacer(Modifier.height(28.dp))
            Second(t("Settings", "Einstellungen"), "gearshape") { Nav.settings = true }
        }
        else -> {
            Words(t("Where are your games?", "Wo sind deine Spiele?"), 31.sp, 700); Spacer(Modifier.height(12.dp))
            Words(t("Sign in with Steam to see your library here and to download your games onto this phone.", "Melde dich mit Steam an, um hier deine Bibliothek zu sehen und deine Spiele auf dieses Handy zu laden."), 16.sp, color = Quiet)
            Spacer(Modifier.height(24.dp)); Main(t("Sign in with Steam", "Mit Steam anmelden"), "person") { Nav.signing = true }
            if (Link.pairFailed) { Spacer(Modifier.height(24.dp)); Words(t("The computer did not answer. Show a new code and try again; both have to be in the same Wi-Fi.", "Der Computer hat nicht geantwortet. Zeig einen neuen Code an und versuch es noch einmal; beide müssen im selben WLAN sein."), 15.sp, 500) }
            Spacer(Modifier.height(34.dp)); Words(t("Or:", "Oder:"), 15.sp, color = Quiet); Spacer(Modifier.height(12.dp))
            Second(t("Connect a computer", "Computer verbinden"), "display") { Nav.connecting = true }; Spacer(Modifier.height(10.dp))
            if (copy != null) Words("${copy.name}: ${(copy.part * 100).toInt()} %", 15.sp, color = Quiet) else Second(t("Choose a game's folder", "Ordner eines Spiels wählen"), "folder.badge.plus") { folder.launch(null) }
            Spacer(Modifier.height(34.dp))
            Words(t("Medium is still a beta. If something looks wrong or doesn’t work, tell me and I’ll look at it as soon as I can.", "Medium ist noch eine Beta. Wenn etwas falsch aussieht oder nicht klappt, sag es mir. Ich sehe es mir so bald wie möglich an."), 14.sp, color = Quiet)
            Words(t("Report a problem", "Problem melden"), 14.sp, 600, modifier = Modifier.tap { Nav.telling = true }.padding(vertical = 10.dp))
        }
    }
}

// MARK: Library

@Composable fun LibraryPage() {
    var word by rememberSaveable { mutableStateOf("") }; var only by rememberSaveable { mutableIntStateOf(0) }; var stage by rememberSaveable { mutableStateOf("") }
    val wants = Nav.wants; val language = myLanguage()
    // Only a filter needs Steam's words about every game.
    val facts by produceState<Map<Int, Item>?>(null, wants.on, Shelf.games, Here.games, Me.games) { if (wants.on) value = Steam.items(Here.all().mapNotNull { it.app }).orEmpty().associateBy { it.app } }
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }
    val shelf = Collections.all.firstOrNull { it.name == Nav.collection }
    val stages = Stage.entries.filter { s -> Here.all().any { Marks.stage(it) == s } }
    if (stage.isNotEmpty() && stages.none { it.word == stage }) stage = ""
    val games = remember(Shelf.games, Here.games, Me.games, word, only, shelf, Nav.order, stage, Marks.all, wants, facts, language) { Here.all().filter { g -> (if (shelf != null) shelf.has(g) else if (stage.isNotEmpty()) Marks.stage(g)?.word == stage else only == 0 || only == 1 && g.installed || only == 2 && Here.of(g) != null) && g.name.contains(word.trim(), true) && wants.takes(g.app?.let { facts?.get(it) }?.more, language) }.let { l -> when (Nav.order) { 1 -> l.sortedBy { it.name.lowercase() }; 2 -> l.sortedByDescending { it.min }; else -> l } } }
    Column(Modifier.fillMaxSize()) {
        Head(t("Library", "Bibliothek")) { if (shelf != null) { Round("ellipsis", t("Change collection", "Sammlung ändern")) { Nav.sorting = shelf.name }; Spacer(Modifier.width(10.dp)) }; Round("slider.horizontal.3", t("Order and filter", "Reihenfolge und Filter")) { Nav.ordering = true }; Spacer(Modifier.width(10.dp)); Round("folder.badge.plus", t("Add a game from this phone", "Spiel von diesem Handy hinzufügen")) { folder.launch(null) } }
        Field(word, t("Search your games", "In deinen Spielen suchen")) { word = it }
        // The own collections stand behind the fixed three.
        val parts = listOf(t("All", "Alle"), t("Installed", "Installiert"), t("On this phone", "Auf diesem Handy")).mapIndexed { i, s -> "$i" to s } + stages.map { "s" + it.word to stageWord(it) } + Collections.all.map { "c" + it.name to it.name } +
            (if (Me.signedIn && AlmostDone.all.isNotEmpty()) listOf("a" to t("Almost done", "Fast geschafft")) else emptyList())
        Choice(parts, if (shelf != null) "c" + shelf.name else if (stage.isNotEmpty()) "s$stage" else "$only", Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 4.dp), 15.sp) {
            when (it[0]) { 'a' -> Nav.almost = true; 'c' -> { stage = ""; Nav.collection = it.drop(1) }; 's' -> { Nav.collection = null; stage = it.drop(1) }; else -> { Nav.collection = null; stage = ""; only = it.toInt() } }
        }
        if (wants.on) Words("Filter · " + LeftOut(), 13.sp, color = Quiet, modifier = Modifier.tap { Nav.ordering = true }.padding(horizontal = 20.dp, vertical = 8.dp))
        if (wants.on && facts == null) { Empty(t("Looking …", "Schaue nach …")); return }
        if (games.isEmpty()) { when {
            word.isNotBlank() -> Nothing("magnifyingglass", t("No game fits", "Kein Spiel passt"), t("Try another word.", "Versuch es mit einem anderen Wort."))
            wants.on -> Nothing("magnifyingglass", t("No game fits", "Kein Spiel passt"), LeftOut(), t("Remove filters", "Filter entfernen")) { Nav.wants = Wants() }
            shelf != null -> Nothing("folder", t("Nothing in here yet", "Hier ist noch nichts"), t("Open a game and press the folder to add it.", "Öffne ein Spiel und drück auf den Ordner, um es hineinzulegen."))
            Here.all().isEmpty() -> Nothing("square.grid.2x2", t("Your games stand here", "Hier stehen deine Spiele"), t("Sign in with Steam or connect a computer.", "Melde dich bei Steam an oder verbinde einen Computer."), t("Sign in with Steam", "Mit Steam anmelden")) { Nav.signing = true }
            only == 2 -> Nothing("tray.and.arrow.down", t("Play on this phone", "Spiel auf diesem Handy"), t("Windows games run here, too. Download one of your Steam games, bring one over from your computer, or add a folder.", "Windows-Spiele laufen auch hier. Lade eins deiner Steam-Spiele, hol eins von deinem Computer oder füge einen Ordner hinzu."), t("Add a folder", "Ordner hinzufügen")) { folder.launch(null) }
            else -> Nothing("tray.and.arrow.down", t("Nothing installed", "Nichts installiert"), t("Installed games show here.", "Installierte Spiele stehen hier."))
        }; return }
        LazyVerticalGrid(GridCells.Adaptive(104.dp), Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(20.dp, 14.dp, 20.dp, Bottom), verticalArrangement = Arrangement.spacedBy(16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            items(games, { it.id }) { g -> Case(g.app, g.name, Modifier.animateItem().tap(g.name, long = { Nav.staging = Stages.key(g.app, g.id) to g.name }) { Nav.open(g) }.fillMaxWidth().aspectRatio(2 / 3f).graphicsLayer { alpha = if (g.installed) 1f else 0.8f }, 360) }
        }
    }
}

@Composable fun Head(text: String, below: @Composable () -> Unit = {}, end: @Composable RowScope.() -> Unit = {}) = Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 16.dp, top = 16.dp, bottom = 10.dp).heightIn(min = 46.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { Words(text, 31.sp, 700, lines = 1); below() }; end() }
@Composable fun Empty(text: String) = Words(text, 15.sp, color = Quiet, modifier = Modifier.padding(horizontal = 20.dp, vertical = 22.dp))

@Composable fun Field(value: String, hint: String, modifier: Modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp), change: (String) -> Unit) = Row(modifier.fillMaxWidth().height(48.dp).clip(CircleShape).background(Soft).padding(start = 18.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    val keys = androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    Icon("magnifyingglass", 18.dp, Quiet)
    BasicTextField(value, change, Modifier.weight(1f), textStyle = type(16.sp), singleLine = true, cursorBrush = SolidColor(Color.White), keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = androidx.compose.foundation.text.KeyboardActions(onSearch = { keys?.hide() }), decorationBox = { f -> Box { if (value.isEmpty()) Words(hint, 16.sp, color = Quiet, lines = 1); f() } })
    if (value.isNotEmpty()) Box(Modifier.tap(t("Clear", "Leeren")) { change("") }.size(48.dp), Alignment.Center) { Icon("xmark", 16.dp) } else Spacer(Modifier.width(6.dp))
}

/** Without a bar below only the top fades, so that nothing slides under the clock. */
fun Modifier.soft() = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent { drawContent(); val top = 16.dp.toPx(); drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black), 0f, top), size = Size(size.width, top), blendMode = BlendMode.DstIn) }
/** Rows fade out at the top and towards the bar instead of being cut off. */
fun Modifier.fade() = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent(); val top = 14.dp.toPx(); val from = size.height - 132.dp.toPx(); val to = size.height - 58.dp.toPx()
    drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black), 0f, top), size = Size(size.width, top), blendMode = BlendMode.DstIn)
    // Below the bar there is nothing to read.
    drawRect(Brush.verticalGradient(listOf(Color.Black, Color.Transparent), from, to), Offset(0f, from), Size(size.width, size.height - from), blendMode = BlendMode.DstIn)
}

/** The order of the library. */
@Composable fun OrderSheet() = Sheet({ Nav.ordering = false }) {
    Words(t("Order and filter", "Reihenfolge und Filter"), 23.sp, 700)
    Column(Modifier.weight(1f, false).verticalScroll(rememberScrollState()), Arrangement.spacedBy(14.dp)) {
    Panel { for ((n, name) in listOf(t("Last played", "Zuletzt gespielt"), t("By name", "Nach Namen"), t("Most played", "Am meisten gespielt")).withIndex()) Setting(listOf("clock", "list.bullet", "flame")[n], name, end = if (Nav.order == n) "checkmark" else null) { Nav.order = n; Keep.order = n; Nav.ordering = false } }
    FilterParts()
    }
}

// MARK: Shop

@Composable fun ShopPage() {
    var part by rememberSaveable { mutableIntStateOf(0) }; var word by rememberSaveable { mutableStateOf("") }
    Column(Modifier.fillMaxSize()) {
        Head("Shop") { if (part == 2) { Bell(); Spacer(Modifier.width(10.dp)) }; if (part != 1 || word.isNotBlank()) Round("slider.horizontal.3", "Filter", ground = if (Nav.wants.on) Color.White.copy(0.3f) else Soft) { Nav.filtering = true } }
        Field(word, t("Search Steam", "Bei Steam suchen")) { word = it }
        if (Nav.wants.on && (part != 1 || word.isNotBlank())) Words("Filter · " + LeftOut(), 13.sp, color = Quiet, modifier = Modifier.tap { Nav.filtering = true }.padding(horizontal = 20.dp, vertical = 6.dp))
        if (word.isBlank()) Choice(listOf(0 to t("Discover", "Entdecken"), 1 to t("Free now", "Gerade gratis"), 2 to t("Wishlist", "Wunschliste")), part, Modifier.padding(horizontal = 20.dp, vertical = 4.dp), 15.sp) { part = it }
        when { word.isNotBlank() -> Search(word.trim()); part == 0 -> Discover(); part == 1 -> Free(); else -> Wishes() }
    }
}

/** Asked again when the shop is opened after half an hour; what failed is asked again at once. */
@Composable private fun <T : Any> ask(key: Any?, f: suspend () -> T?): State<Result<T>?> = produceState<Result<T>?>(null, key, Nav.fresh) { val new = f(); if (new == null && value?.isSuccess == true) return@produceState; value = new?.let { Result.success(it) } ?: Result.failure(Exception()) }
/** The shop's lists, without what the filters leave out. */
private fun fitting(all: List<Item>) = myLanguage().let { l -> all.filter { Nav.wants.takes(it.more, l) } }
@Composable private fun Offline() = Empty(t("Steam is not reachable right now.", "Steam ist gerade nicht erreichbar."))

@Composable private fun Search(word: String) {
    val found by produceState<Result<List<Item>>?>(null, word) { value = null; delay(350); value = Steam.search(word)?.let { Result.success(it) } ?: Result.failure(Exception()) }
    val f = found
    when { f == null -> Empty(t("Searching …", "Suche …")); f.isFailure -> Offline(); fitting(f.getOrThrow()).isEmpty() -> Empty(t("Nothing found.", "Nichts gefunden.")); else -> Wide(fitting(f.getOrThrow())) }
}

@Composable private fun Discover() {
    val top by ask("top") { Steam.row(Steam.Row.Top) }; val deals by ask("deals") { Steam.row(Steam.Row.Deals) }; val new by ask("new") { Steam.row(Steam.Row.New) }
    val taste = Nav.taste; val you by ask(taste to Marks.all) { if (taste.empty) emptyList() else Picks.forYou(taste, Here.all().mapNotNull { it.app }.toSet() + Keep.never) { Marks.of(Stages.key(it, "")) } }
    if (listOf(top, deals, new).all { it?.isFailure == true }) return Offline()
    val rows = (if (taste.empty) emptyList() else listOf(t("For you", "Für dich") to you)) + listOf(t("On sale", "Im Angebot") to deals, t("Popular now", "Gerade beliebt") to top, t("New", "Neu") to new)
    LazyColumn(Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(top = 14.dp, bottom = Bottom)) {
        if (deals?.isFailure != true) item { Large(deals?.getOrNull()?.let { fitting(it).take(5) }) }
        if (taste.empty) item { Panel(modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 26.dp)) { Setting("sparkles", t("Games picked for you", "Spiele für dich ausgesucht"), t("Tell Medium what you like to play.", "Sag Medium, was du gern spielst.")) { Nav.tasting = true } } }
        items(rows) { (name, list) ->
            val all = list?.getOrNull()?.let { fitting(it) }?.let { if (list === deals) it.drop(5) else it }
            if (list == null || !all.isNullOrEmpty()) Column(Modifier.padding(bottom = 26.dp)) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
                    Words(name, 20.sp, 700, modifier = Modifier.weight(1f).padding(vertical = 8.dp))
                    if (list === you) Words(t("Your taste", "Dein Geschmack"), 14.sp, 600, Quiet, Modifier.tap { Nav.tasting = true }.padding(vertical = 8.dp))
                }
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (all == null) items(4) { Box(Modifier.width(236.dp).aspectRatio(460 / 215f).clip(RoundedCornerShape(16.dp)).background(Soft)) }
                    else items(all, { it.app }) { Card(it, Modifier.width(236.dp)) }
                }
            }
        }
    }
}

/** The first offers, large: one flicks through them, and the picture moves a little slower than its card. */
@Composable private fun Large(all: List<Item>?) {
    if (all != null && all.isEmpty()) return
    val at = androidx.compose.foundation.pager.rememberPagerState { all?.size ?: 1 }
    androidx.compose.foundation.pager.HorizontalPager(at, Modifier.padding(bottom = 28.dp), contentPadding = PaddingValues(horizontal = 20.dp), pageSpacing = 12.dp) { n ->
        val i = all?.getOrNull(n); val a by picture(i?.let { it.hero.firstOrNull() ?: it.header.firstOrNull() }, 1200)
        Box((if (i != null) Modifier.tap(i.name) { Nav.page = Page(i.app, Here.all().firstOrNull { it.app == i.app }, i.name) } else Modifier).fillMaxWidth().height(236.dp).clip(RoundedCornerShape(24.dp)).background(Soft)) {
            a?.let { Image(it, null, Modifier.fillMaxSize().graphicsLayer { val off = (at.currentPage - n) + at.currentPageOffsetFraction; translationX = off * size.width * 0.18f; scaleX = 1.12f; scaleY = 1.12f }, contentScale = ContentScale.Crop) }
            if (i != null) {
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.35f to Color.Transparent, 1f to Color.Black.copy(0.82f))))
                Column(Modifier.align(Alignment.BottomStart).padding(18.dp)) { Words(i.name, 23.sp, 700, lines = 2); Cost(i, 15) }
            }
        }
    }
}

@Composable private fun Wide(all: List<Item>) = LazyVerticalGrid(GridCells.Adaptive(164.dp), Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(20.dp, 14.dp, 20.dp, Bottom), verticalArrangement = Arrangement.spacedBy(18.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) { items(all, { it.app }) { Card(it, Modifier.animateItem()) } }

@Composable private fun Card(i: Item, modifier: Modifier) = Column(modifier.tap { Nav.page = Page(i.app, Here.all().firstOrNull { it.app == i.app }, i.name) }) {
    val a by picture(i.header.firstOrNull(), 460)
    Box(Modifier.fillMaxWidth().aspectRatio(460 / 215f).clip(RoundedCornerShape(16.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
    Words(i.name, 14.sp, 600, modifier = Modifier.padding(top = 8.dp), lines = 1)
    Cost(i, 13)
}

@Composable fun Cost(i: Item, size: Int) = Row(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
    val p = i.price
    when {
        i.free -> Words(t("Free to play", "Kostenlos"), size.sp, color = Quiet)
        p == null -> Words(if (i.soon) t("Coming soon", "Erscheint bald") else "", size.sp, color = Quiet)
        else -> {
            if (p.off > 0) Words("−${p.off} %", size.sp, 700, Color(0xFF9BE38A))
            Words(p.now, size.sp, if (p.off > 0) 600 else 400, if (p.off > 0) Color.White else Quiet)
            if (p.off > 0 && p.before != null) androidx.compose.foundation.text.BasicText(p.before, style = type((size - 1).sp, 400, Quiet).copy(textDecoration = TextDecoration.LineThrough))
        }
    }
}

@Composable private fun Free() {
    val all by ask("free") { Steam.gifts() }
    val a = all ?: return Empty(t("Looking …", "Schaue nach …"))
    val list = a.getOrNull() ?: return Offline()
    if (list.isEmpty()) return Empty(t("No paid game is being given away right now.", "Gerade wird kein Bezahlspiel verschenkt."))
    LazyColumn(Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(20.dp, 10.dp, 20.dp, Bottom), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        for ((shop, gifts) in list.groupBy { it.shop }) {
            item(shop) { Words(shop, 20.sp, 700, modifier = Modifier.padding(top = 8.dp)) }
            items(gifts, { it.link }) { g ->
                val p by picture(g.picture, 300)
                Row(Modifier.fillMaxWidth().tap { web(g.link) }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(132.dp, 62.dp).clip(RoundedCornerShape(12.dp)).background(Soft)) { p?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
                    Column(Modifier.weight(1f)) {
                        Words(g.name, 15.sp, 600, lines = 2)
                        Words(listOfNotNull(g.before?.let { t("instead of $it", "statt $it") }, if (g.ends > 0) t("until ", "bis ") + java.text.DateFormat.getDateInstance(java.text.DateFormat.MEDIUM).format(g.ends * 1000) else null).joinToString(" · "), 13.sp, color = Quiet)
                    }
                }
            }
        }
        item { Words(t("Epic Games and GOG: found through CheapShark.", "Epic Games und GOG: gefunden über CheapShark."), 12.sp, color = Quiet, modifier = Modifier.padding(top = 8.dp)) }
    }
}

@Composable private fun Wishes() {
    if (Shelf.wishes.isEmpty()) return Nothing("heart", t("No wishes yet", "Noch keine Wünsche"), t("Games you wish for on Steam or in Medium on your computer show here, with their prices.", "Hier stehen die Spiele, die du dir bei Steam oder in Medium am Computer wünschst, mit ihren Preisen."))
    val all by ask(Shelf.wishes) { Steam.items(Shelf.wishes) }
    val a = all ?: return Empty(t("Looking up prices …", "Schaue nach Preisen …"))
    Wide(fitting(a.getOrNull() ?: return Offline()).sortedByDescending { it.price?.off ?: 0 })
}

/** Tells about sales, once the user wants it. */
@Composable private fun Bell() { val flip = saleAlerts(); Second(if (Nav.sales) t("Sale alerts on", "Meldet Angebote") else t("Sale alerts", "Angebote melden"), if (Nav.sales) "checkmark" else "tag", act = flip) }

// MARK: Friends

@Composable fun FriendsPage() {
    val here = Nav.tab == Tab.Friends
    LaunchedEffect(Link.state, here, Me.signedIn) { while (here) {
        // The phone's own sign-in works everywhere, the computer only at home.
        val own = if (Me.signedIn) kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Me.friends() } else null
        if (own != null) Shelf.friends(own) else if (Link.state == Link.State.Connected) Link.say("friends")
        delay(60_000)
    } }
    Column(Modifier.fillMaxSize()) {
        Head(t("Friends", "Freunde"))
        if (Shelf.friends.isEmpty()) { val can = Link.state == Link.State.Connected || Me.signedIn
            return Nothing("person.2", if (can) t("Nobody here yet", "Hier ist noch niemand") else t("See what friends play", "Sieh, was Freunde spielen"), Shelf.friendsNote.ifEmpty { if (can) t("Your Steam friends show here.", "Hier stehen deine Freunde von Steam.") else t("Sign in with Steam to see who is online.", "Melde dich bei Steam an, um zu sehen, wer online ist.") }, if (can) null else t("Sign in with Steam", "Mit Steam anmelden")) { Nav.signing = true } }
        val playing = Shelf.friends.filter { it.state == 0 }
        LazyColumn(Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(20.dp, 10.dp, 20.dp, Bottom)) {
            // Who plays comes first and large, with the game's own picture.
            items(playing, { it.id }) { f -> Playing(f, Modifier.animateItem().padding(bottom = 12.dp)) }
            for ((title, all) in listOf("Online" to Shelf.friends.filter { it.state in 1..2 }, "Offline" to Shelf.friends.filter { it.state > 2 })) if (all.isNotEmpty()) {
                item(title) { Words(title, 17.sp, 600, modifier = Modifier.padding(start = 18.dp, top = 14.dp, bottom = 10.dp)) }
                itemsIndexed(all, { _, f -> f.id }) { n, f ->
                    Box(Modifier.animateItem().slab(n == 0, n == all.lastIndex)) { Row(Modifier.press(f.name) { Nav.friend = f }.fillMaxWidth().padding(8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                        Face(f, 46); Column(Modifier.weight(1f)) { Words(f.name, 16.sp, 600, if (f.state == 3) Quiet else Color.White, lines = 1); Words(doing(f), 13.sp, color = Quiet, lines = 1) }
                    } }
                }
            }
        }
    }
}
/** A friend in a game: its picture lies behind the name. */
@Composable private fun Playing(f: Friend, modifier: Modifier) {
    val a by art(f.app, Kind.Hero, 900)
    Box(modifier.tap(f.name) { Nav.friend = f }.fillMaxWidth().height(112.dp).clip(RoundedCornerShape(24.dp)).background(Soft)) {
        a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
        Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color.Black.copy(0.78f), 0.55f to Color.Black.copy(0.45f), 1f to Color.Black.copy(0.05f))))
        Row(Modifier.fillMaxSize().padding(horizontal = 18.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { Face(f, 58); Column(Modifier.weight(1f)) { Words(f.name, 19.sp, 700, lines = 1); Words(doing(f), 14.sp, lines = 1) } }
    }
}
private fun doing(f: Friend) = when (f.state) { 0 -> f.game ?: t("Playing", "Spielt"); 1 -> "Online"; 2 -> t("Away", "Abwesend"); else -> if (f.seen > 0) t("Last online ${ago(f.seen)}", "Zuletzt ${ago(f.seen)} online") else "Offline" }
@Composable private fun Face(f: Friend, size: Int) { val a by picture(f.avatar, 200); Box(Modifier.size(size.dp).clip(RoundedCornerShape((size * 0.3f).dp)).background(Soft).graphicsLayer { alpha = if (f.state == 3) 0.55f else 1f }, Alignment.Center) { a?.let { Image(it, null, Modifier.fillMaxSize()) } ?: Words(f.name.take(1).uppercase(), (size * 0.42f).sp, 600, Quiet) } }

@Composable fun FriendPage(f: Friend) {
    LaunchedEffect(f.id, f.app) { if (f.state == 0 && f.app != null) Nav.art = f.app }
    val both by produceState<List<Game>>(emptyList(), f.id) { val theirs = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Me.gamesOf(f) }.orEmpty().associateBy { it.app }; value = Here.all().filter { it.app != null && it.app in theirs }.sortedByDescending { theirs[it.app]!!.min } }
    Page2("", { Nav.friend = null }) {
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) { Face(f, 116); Words(f.name, 29.sp, 700, modifier = Modifier.padding(top = 14.dp), center = true, lines = 2); Words(if (f.state == 0) t("Playing now", "Spielt gerade") else doing(f), 15.sp, color = Quiet) }
        if (f.state == 0 && f.app != null) {
            val a by art(f.app, Kind.Header, 900); val mine = Here.all().firstOrNull { it.app == f.app }
            Panel {
                Box(Modifier.fillMaxWidth().aspectRatio(460 / 215f).tap(f.game) { Nav.open(f.app, f.game ?: "") }.clip(RoundedCornerShape(18.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
                Row(Modifier.fillMaxWidth().padding(start = 12.dp, end = 6.dp, top = 12.dp, bottom = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) { Words(f.game ?: "", 17.sp, 600, lines = 1); if (mine != null) Words(t("You have it too", "Du hast es auch"), 13.sp, color = Quiet) }
                    if (mine != null) Act(mine)
                }
            }
        }
        if (both.isNotEmpty()) Column(Modifier.layout { m, c -> val e = 16.dp.roundToPx(); val p = m.measure(c.copy(minWidth = 0, maxWidth = c.maxWidth + 2 * e)); layout(c.maxWidth, p.height) { p.place(-e, 0) } }) {
            Words(if (both.size == 1) t("One game you both have", "Ein Spiel habt ihr beide") else t("${both.size} games you both have", "${both.size} Spiele habt ihr beide"), 17.sp, 600, modifier = Modifier.padding(start = 34.dp, bottom = 10.dp))
            LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) { items(both.take(40), { it.id }) { g -> Case(g.app, g.name, Modifier.tap(g.name) { Nav.open(g) }.size(98.dp, 147.dp), 360) } }
        }
        Panel { Setting("person", t("Profile on Steam", "Profil bei Steam"), end = "arrow.up.forward") { web("https://steamcommunity.com/profiles/${f.id}") } }
    }
}

// MARK: A game

@Composable fun GamePage(p: Page) {
    LaunchedEffect(p.app) { if (p.app != null) Nav.art = p.app }
    val item by produceState(p.app?.let { Steam.known[it] }, p.app) { p.app?.let { value = Steam.one(it) } }
    val g = Here.all().firstOrNull { it.id == p.game?.id } ?: p.game
    val hero by art(p.app, Kind.Hero, 1200)
    LaunchedEffect(p.app, Link.state) { val own = if (g != null && Me.has(p.app)) kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Me.trophies(p.app!!) } else null
        if (own != null) Shelf.trophies[p.app!!] = own else if (g != null && p.app != null && Link.state == Link.State.Connected) Link.say("achievements") { put("app", p.app) } }
    val trophies = p.app?.let { Shelf.trophies[it] }.orEmpty(); var all by remember(p) { mutableStateOf(false) }
    val stageKey = p.app?.let { Stages.key(it, "") } ?: g?.id
    val i = item
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 60.dp)) {
        item {
            Box {
                Box(Modifier.fillMaxWidth().height(430.dp).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent { drawContent(); drawRect(Brush.verticalGradient(0f to Color.Black, 0.45f to Color.Black.copy(0.85f), 1f to Color.Transparent), blendMode = BlendMode.DstIn) }) {
                    hero?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.62f) }
                    Box(Modifier.fillMaxWidth().height(120.dp).background(Brush.verticalGradient(listOf(Color(0xD9000000), Color.Transparent))))
                }
                Column(Modifier.fillMaxWidth().statusBarsPadding().padding(top = 92.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    val out = remember(p) { androidx.compose.animation.core.Animatable(0f) }
                    LaunchedEffect(p) { delay(200); out.animateTo(1f, androidx.compose.animation.core.spring(0.75f, 130f)) }
                    Box(Modifier.height(288.dp).graphicsLayer { translationX = -out.value * 186.dp.toPx() * Aside }, Alignment.Center) {
                        Disc(p.app, 178.dp, !Nav.playing && Nav.discs, Modifier.graphicsLayer { translationX = out.value * 186.dp.toPx() * Out; rotationZ = (1 - out.value) * -150f; alpha = if (out.value < 0.02f) 0f else 1f })
                        Case(p.app, g?.name ?: p.name, Modifier.size(186.dp, 279.dp))
                    }
                    Spacer(Modifier.height(20.dp))
                    Words(g?.name ?: i?.name ?: p.name, 29.sp, 700, modifier = Modifier.padding(horizontal = 24.dp), center = true, lines = 3)
                    val line = g?.let(::facts)?.ifEmpty { null } ?: i?.by.orEmpty()
                    if (line.isNotEmpty()) Words(line, 14.sp, color = Quiet, modifier = Modifier.padding(top = 4.dp), center = true)
                    if (stageKey != null) Marks.of(stageKey)?.let { s -> Row(Modifier.padding(top = 6.dp).tap(stageWord(s)) { Nav.staging = stageKey to (g?.name ?: i?.name ?: p.name) }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(stageIcon(s), 15.dp); Words(stageWord(s), 14.sp, 600) } }
                    Spacer(Modifier.height(18.dp))
                    if (g != null) { Act(g, Modifier.widthIn(min = 180.dp)); i?.let { RefundLine(it, g) }; Place(g) }
                    else if (i != null) { Main(if (i.free) t("Get on Steam", "Bei Steam holen") else i.price?.let { t("Buy · ${it.now}", "Kaufen · ${it.now}") } ?: t("On Steam", "Bei Steam"), "bag", Modifier.widthIn(min = 180.dp)) { steamPage(i.app) }; if ((i.price?.off ?: 0) > 0) Box(Modifier.padding(top = 10.dp)) { Cost(i, 14) }
                        // The phone can only load a demo the account has already; else Steam's page hands it out.
                        val demo = i.more.demos.firstOrNull()
                        if (demo != null && !Shelf.mini) Box(Modifier.padding(top = 10.dp)) { Second(t("Try the demo", "Demo ausprobieren")) { if (Me.has(demo)) Nav.fetching = Game("steam:$demo", demo, "${i.name} Demo", 0, false, false, false, 0) else steamPage(demo) } } }
                    Shelf.running?.takeIf { it.id == g?.id && !it.starting }?.let { r -> Spacer(Modifier.height(12.dp)); Controls(r) }
                }
                Row(Modifier.fillMaxWidth().statusBarsPadding().padding(16.dp), Arrangement.SpaceBetween) { Round("chevron.left", t("Back", "Zurück"), ground = Dark) { Nav.page = null }; Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { if (stageKey != null && g?.locked != true) Round(Marks.of(stageKey)?.let { stageIcon(it) } ?: "bookmark", t("Playing, finished, later", "Gerade, durchgespielt, später"), ground = Dark) { Nav.staging = stageKey to (g?.name ?: i?.name ?: p.name) }; if (g != null && !g.locked) Round("folder", t("Collections", "Sammlungen"), ground = Dark) { Nav.shelving = g }; if (p.app != null) Round("arrow.up.forward", t("On Steam", "Bei Steam"), ground = Dark) { steamPage(p.app) } } }
            }
        }
        if (i != null && i.text.isNotEmpty()) item { Panel(modifier = Modifier.padding(horizontal = 16.dp).padding(top = 28.dp, bottom = 12.dp)) { Inside {
            Words(i.text, 15.sp)
            if (i.review.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) { Icon("hand.thumbsup", 18.dp, Quiet); Words(t("${i.review} · ${i.good} % positive", "${i.review} · ${i.good} % positiv"), 14.sp, color = Quiet) }
        } } }
        if (i != null) item { FitsPart(i) }
        if (trophies.isNotEmpty()) {
            val done = trophies.count { it.done }; val shown = if (all) trophies else trophies.take(4); val more = !all && trophies.size > 4
            item {
                Column(Modifier.padding(horizontal = 16.dp).padding(top = 12.dp)) {
                    Words(t("Achievements", "Erfolge"), 17.sp, 600, modifier = Modifier.padding(start = 18.dp, bottom = 10.dp))
                    Column(Modifier.slab(true, false).padding(14.dp, 12.dp), Arrangement.spacedBy(10.dp)) { Rolling(t("$done of ${trophies.size}", "$done von ${trophies.size}"), 15.sp, 600); Bar(done / trophies.size.toFloat()) }
                }
            }
            itemsIndexed(shown) { n, a ->
                val pic by picture(a.icon, 128)
                Row(Modifier.padding(horizontal = 16.dp).slab(false, !more && n == shown.lastIndex).padding(horizontal = 14.dp, vertical = 8.dp).graphicsLayer { alpha = if (a.done) 1f else 0.62f }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(44.dp).clip(RoundedCornerShape(11.dp)).background(Soft), Alignment.Center) { pic?.let { Image(it, null, Modifier.fillMaxSize()) } ?: Icon("trophy", 20.dp, Quiet) }
                    Column(Modifier.weight(1f)) { Words(a.name, 15.sp, 600, lines = 2); if (a.detail.isNotEmpty()) Words(a.detail, 13.sp, color = Quiet, lines = 3) }
                    if (a.share > 0) Words("${if (a.share < 10) "%.1f".format(a.share) else "%.0f".format(a.share)} %", 13.sp, color = Quiet)
                }
            }
            if (more) item { Box(Modifier.padding(horizontal = 16.dp).slab(false, true)) { Setting(null, t("Show all ${trophies.size}", "Alle ${trophies.size} zeigen"), end = "chevron.down") { all = true } } }
            item { Spacer(Modifier.height(12.dp)) }
        }
        if (p.app != null) { if (!Shelf.mini) item { AddOnsPart(p.app) }; if (i != null) item { SeriesPart(i) }; if (g == null && i?.price != null) item { Lowest(p.app) }; item { NewsPart(p.app) } }
    }
}
/** A new value is glided to; only the drawing changes on the way. */
@Composable fun Bar(part: Float) {
    val p = animateFloatAsState(part.coerceIn(0f, 1f), tween(250), label = "bar")
    Canvas(Modifier.fillMaxWidth().height(5.dp).clip(CircleShape).background(Color.White.copy(0.15f))) { if (p.value > 0f) drawRoundRect(Color.White, size = Size(size.width * p.value, size.height), cornerRadius = CornerRadius(size.height / 2)) }
}

/** The people behind the parts Medium stands on; the same names as in both other editions, everything in full below them and in CREDITS.md. */
private fun thanks() = listOf(
    t("Windows games", "Windows-Spiele") to t("Wine and its authors, Wine Staging, Ken Thomases, Gcenx", "Wine und seine Autoren, Wine Staging, Ken Thomases, Gcenx"),
    t("Graphics", "Grafik") to t("Feifan He (DXMT), Philip Rebohle, Joshua Ashton and Robin Kertels (DXVK), Hans-Kristian Arntzen (vkd3d-proton), Erik Faye-Lund and Mike Blumenkrantz (Zink)", "Feifan He (DXMT), Philip Rebohle, Joshua Ashton und Robin Kertels (DXVK), Hans-Kristian Arntzen (vkd3d-proton), Erik Faye-Lund und Mike Blumenkrantz (Zink)"),
    t("Processor", "Prozessor") to t("Ryan Houdek and the FEX-Emu contributors", "Ryan Houdek und alle, die an FEX-Emu mitwirken"),
    t("Look and sound", "Aussehen und Ton") to t("Mathieu Triay (typeface), Phosphor Icons, Jesús Lastra", "Mathieu Triay (Schrift), Phosphor Icons, Jesús Lastra"),
    t("Tools", "Werkzeuge") to t("Martin Storsjö (llvm-mingw), FreeType, Avalonia, SkiaSharp, .NET, QRCoder, Kotlin, Jetpack Compose", "Martin Storsjö (llvm-mingw), FreeType, Avalonia, SkiaSharp, .NET, QRCoder, Kotlin, Jetpack Compose"),
    t("Research", "Forschung") to t("Daniil Efimenko, notpop, Alexander Theißen, Nefarius, SteamDatabase, SteamRE, Josef Nemec, Vadko", "Daniil Efimenko, notpop, Alexander Theißen, Nefarius, SteamDatabase, SteamRE, Josef Nemec, Vadko"))

/** Everything inside the app belongs to somebody; here it says to whom. */
@Composable fun LicencePage() {
    val parts = remember { App.now.assets.open("Licenses.txt").use { String(it.readBytes()) }.split("\n\n") }
    Column(Modifier.fillMaxSize().statusBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally) { Column(Modifier.widthIn(max = Widest)) { Top(t("Special thanks", "Besonderer Dank")) { Nav.licences = false }
    LazyColumn(Modifier.fillMaxSize().soft(), contentPadding = PaddingValues(16.dp, 14.dp, 16.dp, 60.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item { Words(t("Medium stands on the work of people who give theirs away. Without them, no game would start here.", "Medium steht auf der Arbeit von Menschen, die ihre verschenken. Ohne sie würde hier kein Spiel starten."), 15.sp, color = Quiet, modifier = Modifier.padding(horizontal = 20.dp), even = true) }
        item { Panel(modifier = Modifier.padding(top = 10.dp)) { Column(Modifier.padding(14.dp, 12.dp), Arrangement.spacedBy(16.dp)) { for ((what, who) in thanks()) Column(verticalArrangement = Arrangement.spacedBy(2.dp)) { Words(what, 13.sp, color = Quiet); Words(who, 15.sp) } } } }
        item { Words(t("And everyone who worked on these projects with them.", "Und alle, die mit ihnen an diesen Projekten gearbeitet haben."), 14.sp, color = Quiet, modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp), even = true) }
        item { Words(t("Licences", "Lizenzen"), 21.sp, 700, modifier = Modifier.padding(start = 20.dp, top = 24.dp).semanticsHeading()) }
        item { Words(t("Medium is not affiliated with Valve, Epic Games or GOG. Prices, texts and pictures come from Steam and CheapShark; names and pictures of games belong to their makers.", "Medium gehört nicht zu Valve, Epic Games oder GOG. Preise, Texte und Bilder kommen von Steam und CheapShark; Namen und Bilder der Spiele gehören ihren Herstellern."), 14.sp, modifier = Modifier.padding(horizontal = 20.dp)) }
        items(parts) { Words(it.trim('\n'), 12.sp, color = Quiet, modifier = Modifier.padding(horizontal = 20.dp)) }
    } } }
}

// MARK: What runs and loads

/** On Windows Medium leaves pausing out: anti-cheat programs take a stopped game for a manipulated one. */
val canPause get() = Link.home?.platform != "windows"
@Composable private fun Controls(r: Running, wide: Boolean = false) {
    var sure by remember(r.id) { mutableStateOf(false) }
    LaunchedEffect(sure) { if (sure) { delay(3000); sure = false } }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        if (canPause) Second(if (r.paused) t("Continue", "Weiter") else "Pause", if (r.paused) "play.fill" else "pause.fill", if (wide) Modifier.weight(1f) else Modifier) { Link.say(if (r.paused) "resume" else "pause") }
        // Ending loses what was not saved: it takes a second press.
        Second(if (sure) t("Press again to end", "Zum Beenden nochmal") else t("End", "Beenden"), "stop.fill", if (wide) Modifier.weight(1f) else Modifier) { if (sure) { Link.say("stop"); sure = false } else sure = true }
    }
}

@Composable fun ActivityPage() = Page2(t("Right now", "Gerade eben"), { Nav.activity = false }) {
    val r = Shelf.running
    if (r != null) {
        val a by art(r.app, Kind.Header, 900)
        Panel {
            Box(Modifier.fillMaxWidth().aspectRatio(460 / 215f).clip(RoundedCornerShape(18.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
            Inside { Column { Words(r.name, 21.sp, 700); Words(running(r), 14.sp, color = Quiet) }; Main("Controller", "gamecontroller.fill", Modifier.fillMaxWidth()) { Nav.playing = true }; if (!r.starting) Controls(r, true) }
        }
    }
    if (Shelf.loading.isEmpty() && r == null) Nothing("tray.and.arrow.down", t("All quiet", "Alles ruhig"), t("Nothing is running or loading.", "Gerade läuft und lädt nichts."))
    if (Shelf.loading.isNotEmpty()) Panel("Downloads") { for (d in Shelf.loading) Line(d.app, d.name, loading(d), if (d.part >= 0) "${(d.part * 100).toInt()} %" else "", d.part.takeIf { it >= 0 }) { Nav.open(d.app, d.name) } }
}

private fun Modifier.semanticsHeading() = semantics { heading() }
