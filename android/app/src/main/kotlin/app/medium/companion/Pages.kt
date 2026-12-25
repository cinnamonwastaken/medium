package app.medium.companion

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val Bottom = 180.dp
/** Behind buttons and the clock where art lies under them. */
private val Dark = Color(0x99101116)

fun hours(min: Int) = if (min < 60) "$min min" else "${"%,d".format(min / 60)} ${t("h", "Std.")}"
fun ago(s: Long): String {
    val d = (System.currentTimeMillis() / 1000 - s) / 86400
    return when { d <= 0L -> t("today", "heute"); d == 1L -> t("yesterday", "gestern"); d < 31 -> t("$d days ago", "vor $d Tagen")
        d < 365 -> (d / 30).let { if (it == 1L) t("a month ago", "vor einem Monat") else t("$it months ago", "vor $it Monaten") }; else -> (d / 365).let { if (it == 1L) t("a year ago", "vor einem Jahr") else t("$it years ago", "vor $it Jahren") } }
}
private fun facts(g: Game) = listOfNotNull(if (Here.of(g) != null) t("On this phone", "Auf diesem Handy") else null, if (g.last > 0) t("Played ${ago(g.last)}", "Gespielt ${ago(g.last)}") else null, if (g.min > 0) hours(g.min) else null).joinToString(" · ")

// MARK: Home

@Composable fun HomePage() {
    val games = remember(Shelf.games, Here.games) { Here.all().let { all -> (all.filter { it.installed } + all.filter { !it.installed }).take(40) } }
    if (games.isEmpty()) { Welcome(); return }
    // The game itself, not its place in the row: after playing, the order is another one.
    var at by rememberSaveable { mutableStateOf("") }; var way by remember { mutableIntStateOf(0) }
    val i = games.indexOfFirst { it.id == at }.coerceAtLeast(0); val g = games[i]
    LaunchedEffect(g.app) { delay(220); Nav.art = g.app }
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }
    Column(Modifier.fillMaxSize().padding(bottom = 124.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Head("Medium", { Reach() }) {
            Round("folder.badge.plus", t("Add a game from this phone", "Spiel von diesem Handy hinzufügen"), ground = Dark) { folder.launch(null) }
            Spacer(Modifier.width(10.dp))
            Round("magnifyingglass", t("Search your games", "In deinen Spielen suchen"), ground = Dark) { Nav.tab = Tab.Library }
        }
        Flow(games, i, Modifier.weight(1f).fillMaxWidth(), { n, w -> at = games[n].id; way = w }) { Nav.open(it) }
        Turning(g.name, way, 31.sp, modifier = Modifier.padding(horizontal = 24.dp))
        Turning(facts(g).ifEmpty { if (g.installed) t("Not played yet", "Noch nicht gespielt") else t("Not installed", "Nicht installiert") }, way, 14.sp, 400, Quiet, Modifier.padding(horizontal = 24.dp, vertical = 4.dp))
        Spacer(Modifier.height(14.dp))
        Act(g, Modifier.widthIn(min = 168.dp))
        Spacer(Modifier.height(if (Shelf.running != null || Shelf.loading.isNotEmpty()) 66.dp else 0.dp))
    }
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
        copy == null && own != null && !g.locked -> Main(t("Play", "Spielen"), "play.fill", modifier) { Here.play(own) }
        d != null -> Main(if (d.part >= 0) "${(d.part * 100).toInt()} %" else d.title, "tray.and.arrow.down", modifier) { Nav.activity = true }
        g.locked -> Main(t("Locked", "Gesperrt"), "lock.fill", modifier) { Shelf.note = t("Only a parent can unlock this, in Medium on the computer.", "Das können nur deine Eltern freigeben, in Medium am Computer.") }
        copy != null -> Main("${(copy.part * 100).toInt()} %", "tray.and.arrow.down", modifier) { Nav.open(g) }
        g.installed -> Main(t("Play", "Spielen"), "play.fill", modifier) { send("play") }
        else -> Main(t("Install", "Installieren"), "tray.and.arrow.down", modifier) { send("install") }
    }
}

/** Where a game lies: here, on the computer, or on its way. */
@Composable private fun Place(g: Game) {
    val own = Here.of(g); val copy = Here.copying?.takeIf { it.of == g.id }; val computer = Shelf.games.firstOrNull { it.id == g.id }; val near = Link.state == Link.State.Connected
    var asking by remember(g.id) { mutableStateOf(false) }; var choosing by remember(g.id) { mutableStateOf<List<String>?>(null) }
    LaunchedEffect(asking) { if (asking) { delay(4000); asking = false } }
    if (g.locked) return
    val scope = rememberCoroutineScope(); var gone by remember(g.id) { mutableStateOf(false) }; val half = remember(g.id, copy, own, gone) { !gone && Here.half(g) }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        if (copy != null) {
            Spacer(Modifier.height(12.dp)); Words(if (copy.total > 0) t("${Here.size(copy.done)} of ${Here.size(copy.total)} on this phone", "${Here.size(copy.done)} von ${Here.size(copy.total)} auf diesem Handy") else t("Looking at the files …", "Schaue nach den Dateien …"), 14.sp, color = Quiet)
            Spacer(Modifier.height(10.dp)); Second(t("Stop", "Anhalten")) { Here.cancel() }
        } else if (own != null) {
            Spacer(Modifier.height(10.dp)); Words(t("On this phone · ${Here.size(own.bytes)}", "Auf diesem Handy · ${Here.size(own.bytes)}"), 13.sp, color = Quiet)
            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (near && computer?.installed == true) Second(t("Play on ${Link.home?.name}", "Auf ${Link.home?.name}").take(26), "display") { Link.say("play") { put("id", g.id) } }
                Round("slider.horizontal.3", t("Choose the program", "Programm wählen")) { if (choosing != null) choosing = null else scope.launch { choosing = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Here.programs(own) } } }
                Round("trash", t("Remove from this phone", "Vom Handy löschen")) { asking = true }
            }
            choosing?.let { all -> Spacer(Modifier.height(12.dp)); Words(t("Which program is the game?", "Welches Programm ist das Spiel?"), 13.sp, color = Quiet)
                for (e in all) Row(Modifier.tap(e) { Here.choose(own, e); choosing = null }.padding(horizontal = 24.dp, vertical = 9.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { if (e == own.exe) Icon("checkmark", 15.dp); Words(e, 14.sp, if (e == own.exe) 600 else 400, lines = 1) } }
            if (asking) { Spacer(Modifier.height(12.dp)); Words(t("Delete it here, with saves that lie in its folder?", "Hier löschen, mit Spielständen in seinem Ordner?"), 14.sp, color = Quiet, center = true); Spacer(Modifier.height(8.dp)); Second(t("Delete", "Löschen"), "trash") { Here.remove(own); if (g.id.startsWith("here:")) Nav.page = null; asking = false } }
        } else if (near && computer?.installed == true) { Spacer(Modifier.height(10.dp)); Words(t("Runs on ${Link.home?.name}", "Läuft auf ${Link.home?.name}"), 13.sp, color = Quiet); Spacer(Modifier.height(12.dp)); Second(t("Put on this phone", "Aufs Handy holen"), "iphone.gen3.radiowaves.left.and.right") { Here.fetch(computer) } }
        if (half) { Spacer(Modifier.height(12.dp)); Words(t("Part of it is on this phone already.", "Ein Teil liegt schon auf diesem Handy."), 13.sp, color = Quiet); Spacer(Modifier.height(8.dp)); Second(t("Delete this part", "Diesen Teil löschen"), "trash") { Here.drop(g); gone = true } }
    }
}

/** Many camera apps open web links only and copy everything else. The clipboard is read only on this button. */
private fun pasteCode() {
    val board = App.now.getSystemService(android.content.ClipboardManager::class.java)
    val text = runCatching { board.primaryClip?.getItemAt(0)?.coerceToText(App.now)?.toString() }.getOrNull().orEmpty()
    // Keyboards and notes slip in spaces and line breaks; the code itself has none.
    val offer = Regex("medium://pair\\?\\S+", RegexOption.IGNORE_CASE).find(text.filterNot(Char::isWhitespace))?.let { Offer.of(it.value) }
    if (offer == null) { Shelf.note = t("There is no code from Medium in the clipboard. Scan it with the camera and copy it first.", "In der Zwischenablage ist kein Code von Medium. Scanne ihn erst mit der Kamera und kopiere ihn."); return }
    // The code holds a key: it does not stay lying around.
    runCatching { board.clearPrimaryClip() }
    MainActivity.asked = offer
}

@Composable private fun Welcome() = Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 32.dp).padding(top = 24.dp, bottom = 120.dp), Arrangement.Center) {
    val busy = Link.pairing || Link.home != null
    Icon(if (busy) "macwindow" else "qrcode", 54.dp)
    Spacer(Modifier.height(24.dp))
    Words(when { Link.pairing -> t("Connecting …", "Verbinde …"); Link.home != null -> t("Looking for ${Link.home?.name}", "Suche ${Link.home?.name}"); else -> t("Connect to Medium", "Mit Medium verbinden") }, 31.sp, 700)
    Spacer(Modifier.height(12.dp))
    Words(if (Link.pairing) t("If your computer asks whether Medium may accept connections, allow it there.", "Fragt dein Computer, ob Medium Verbindungen annehmen darf, erlaube es dort.")
          else if (busy) t("Medium has to be open there, in the same Wi-Fi.", "Medium muss dort offen sein, im selben WLAN.") else t("On your Mac or PC, open Medium, then its settings: Controllers on the Mac, Playing on Windows. Show the code there and point your phone's camera at it. If the camera only copies the code, come back here and paste it.",
        "Öffne Medium auf deinem Mac oder PC, dann die Einstellungen: Controller auf dem Mac, Spielen unter Windows, und zeig dort den Code an. Richte die Kamera deines Handys auf den Code. Wenn sie ihn nur kopiert, komm hierher zurück und füg ihn ein."), 16.sp, color = Quiet)
    if (Link.pairFailed) { Spacer(Modifier.height(16.dp)); Words(t("That did not work. Show a new code and try again; both have to be in the same Wi-Fi.", "Das hat nicht geklappt. Zeig einen neuen Code an und versuch es noch einmal; beide müssen im selben WLAN sein."), 15.sp, 500) }
    Spacer(Modifier.height(28.dp))
    if (Link.pairing) Second(t("Cancel", "Abbrechen")) { Link.cancel() }
    if (!busy) Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Main(t("Paste code", "Code einfügen"), null) { pasteCode() }
        Second(t("Open camera", "Kamera öffnen")) { runCatching { App.now.startActivity(android.content.Intent(android.provider.MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)) } }
    }
    if (!busy) { val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }; val c = Here.copying
        Spacer(Modifier.height(26.dp)); Words(if (c != null) "${c.name}: ${(c.part * 100).toInt()} %" else t("Or play a Windows game right on this phone:", "Oder spiel ein Windows-Spiel direkt auf diesem Handy:"), 15.sp, color = Quiet); Spacer(Modifier.height(12.dp))
        if (c == null) Second(t("Choose its folder", "Seinen Ordner wählen"), "folder.badge.plus") { folder.launch(null) } }
}

// MARK: Library

@Composable fun LibraryPage() {
    var word by rememberSaveable { mutableStateOf("") }; var only by rememberSaveable { mutableIntStateOf(0) }
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { if (it != null) Here.add(it) }
    val games = remember(Shelf.games, Here.games, word, only) { Here.all().filter { (only == 0 || only == 1 && it.installed || only == 2 && Here.of(it) != null) && it.name.contains(word.trim(), true) } }
    Column(Modifier.fillMaxSize()) {
        Head(t("Library", "Bibliothek")) { Round("folder.badge.plus", t("Add a game from this phone", "Spiel von diesem Handy hinzufügen")) { folder.launch(null) } }
        Field(word, t("Search your games", "In deinen Spielen suchen")) { word = it }
        Choice(listOf(0 to t("All", "Alle"), 1 to t("Installed", "Installiert"), 2 to t("On this phone", "Auf diesem Handy")), only, Modifier.padding(horizontal = 20.dp, vertical = 4.dp), 15.sp) { only = it }
        if (games.isEmpty()) Empty(if (only == 2 && word.isEmpty()) t("Windows games can run on this phone itself. Open a game that is installed on your computer and choose \"Put on this phone\", or add a game's folder with the button above.", "Windows-Spiele laufen auch auf diesem Handy selbst. Öffne ein Spiel, das auf deinem Computer installiert ist, und wähle „Aufs Handy holen“, oder füge oben den Ordner eines Spiels hinzu.") else if (Shelf.games.isEmpty()) t("Your games show here once the phone is connected to Medium.", "Deine Spiele stehen hier, sobald das Handy mit Medium verbunden ist.") else t("No game fits.", "Kein Spiel passt."))
        LazyVerticalGrid(GridCells.Adaptive(104.dp), Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(20.dp, 14.dp, 20.dp, Bottom), verticalArrangement = Arrangement.spacedBy(16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            items(games, { it.id }) { g -> Case(g.app, g.name, Modifier.animateItem().tap(g.name) { Nav.open(g) }.fillMaxWidth().aspectRatio(2 / 3f).graphicsLayer { alpha = if (g.installed) 1f else 0.62f }, 360) }
        }
    }
}

@Composable fun Head(text: String, below: @Composable () -> Unit = {}, end: @Composable RowScope.() -> Unit = {}) = Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 16.dp, top = 16.dp, bottom = 10.dp).heightIn(min = 46.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { Words(text, 31.sp, 700, lines = 1); below() }; end() }
@Composable fun Empty(text: String) = Words(text, 15.sp, color = Quiet, modifier = Modifier.padding(horizontal = 20.dp, vertical = 22.dp))

@Composable fun Field(value: String, hint: String, change: (String) -> Unit) = Row(Modifier.padding(horizontal = 20.dp, vertical = 6.dp).fillMaxWidth().height(48.dp).clip(CircleShape).background(Soft).padding(horizontal = 18.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    Icon("magnifyingglass", 18.dp, Quiet)
    BasicTextField(value, change, Modifier.weight(1f), textStyle = type(16.sp), singleLine = true, cursorBrush = SolidColor(Color.White), keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), decorationBox = { f -> Box { if (value.isEmpty()) Words(hint, 16.sp, color = Quiet, lines = 1); f() } })
    if (value.isNotEmpty()) Icon("xmark", 16.dp, modifier = Modifier.tap(t("Clear", "Leeren")) { change("") })
}

/** Rows fade out at the top and towards the bar instead of being cut off. */
fun Modifier.fade() = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent(); val top = 14.dp.toPx(); val from = size.height - 132.dp.toPx(); val to = size.height - 58.dp.toPx()
    drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color.Black), 0f, top), size = Size(size.width, top), blendMode = BlendMode.DstIn)
    // Below the bar there is nothing to read.
    drawRect(Brush.verticalGradient(listOf(Color.Black, Color.Transparent), from, to), Offset(0f, from), Size(size.width, size.height - from), blendMode = BlendMode.DstIn)
}

// MARK: Shop

@Composable fun ShopPage() {
    var part by rememberSaveable { mutableIntStateOf(0) }; var word by rememberSaveable { mutableStateOf("") }
    Column(Modifier.fillMaxSize()) {
        Head("Shop") { if (part == 2) Bell() }
        Field(word, t("Search Steam", "Bei Steam suchen")) { word = it }
        if (word.isBlank()) Choice(listOf(0 to t("Discover", "Entdecken"), 1 to t("Free now", "Gerade gratis"), 2 to t("Wishlist", "Wunschliste")), part, Modifier.padding(horizontal = 20.dp, vertical = 4.dp), 15.sp) { part = it }
        when { word.isNotBlank() -> Search(word.trim()); part == 0 -> Discover(); part == 1 -> Free(); else -> Wishes() }
    }
}

/** Asked again when the shop is opened after half an hour; what failed is asked again at once. */
@Composable private fun <T : Any> ask(key: Any?, f: suspend () -> T?): State<Result<T>?> = produceState<Result<T>?>(null, key, Nav.fresh) { val new = f(); if (new == null && value?.isSuccess == true) return@produceState; value = new?.let { Result.success(it) } ?: Result.failure(Exception()) }
@Composable private fun Offline() = Empty(t("Steam is not reachable right now.", "Steam ist gerade nicht erreichbar."))

@Composable private fun Search(word: String) {
    val found by produceState<Result<List<Item>>?>(null, word) { value = null; delay(350); value = Steam.search(word)?.let { Result.success(it) } ?: Result.failure(Exception()) }
    val f = found
    when { f == null -> Empty(t("Searching …", "Suche …")); f.isFailure -> Offline(); f.getOrThrow().isEmpty() -> Empty(t("Nothing found.", "Nichts gefunden.")); else -> Wide(f.getOrThrow()) }
}

@Composable private fun Discover() {
    val top by ask("top") { Steam.row(Steam.Row.Top) }; val deals by ask("deals") { Steam.row(Steam.Row.Deals) }; val new by ask("new") { Steam.row(Steam.Row.New) }
    if (listOf(top, deals, new).all { it?.isFailure == true }) return Offline()
    val rows = listOf(t("On sale", "Im Angebot") to deals, t("Popular now", "Gerade beliebt") to top, t("New", "Neu") to new)
    LazyColumn(Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(top = 14.dp, bottom = Bottom)) {
        items(rows) { (name, list) ->
            val all = list?.getOrNull()
            if (list == null || !all.isNullOrEmpty()) Column(Modifier.padding(bottom = 26.dp)) {
                Words(name, 20.sp, 700, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (all == null) items(4) { Box(Modifier.width(236.dp).aspectRatio(460 / 215f).clip(RoundedCornerShape(16.dp)).background(Soft)) }
                    else items(all, { it.app }) { Card(it, Modifier.width(236.dp)) }
                }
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
    if (Shelf.wishes.isEmpty()) return Empty(t("Your wishes from Medium and Steam show here.", "Hier stehen deine Wünsche aus Medium und Steam."))
    val all by ask(Shelf.wishes) { Steam.items(Shelf.wishes) }
    val a = all ?: return Empty(t("Looking up prices …", "Schaue nach Preisen …"))
    Wide((a.getOrNull() ?: return Offline()).sortedByDescending { it.price?.off ?: 0 })
}

/** Tells about sales, once the user wants it. */
@Composable private fun Bell() {
    var on by remember { mutableStateOf(Keep.tellSales) }
    fun set(v: Boolean) { on = v; Sales.plan(v); Shelf.note = if (v) t("You get a message when a wish is on sale.", "Du bekommst eine Nachricht, wenn ein Wunsch im Angebot ist.") else t("No more messages about sales.", "Keine Nachrichten mehr zu Angeboten.") }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> if (ok) set(true) else Shelf.note = t("Android does not allow Medium to send messages. You can change that in its settings.", "Android erlaubt Medium keine Mitteilungen. Das änderst du in den Einstellungen.") }
    Second(if (on) t("Sale alerts on", "Meldet Angebote") else t("Sale alerts", "Angebote melden"), if (on) "checkmark" else "tag") { if (on) set(false) else if (Build.VERSION.SDK_INT >= 33) ask.launch(Manifest.permission.POST_NOTIFICATIONS) else set(true) }
}

// MARK: Friends

@Composable fun FriendsPage() {
    val here = Nav.tab == Tab.Friends
    LaunchedEffect(Link.state, here) { while (here && Link.state == Link.State.Connected) { Link.say("friends"); delay(60_000) } }
    Column(Modifier.fillMaxSize()) {
        Head(t("Friends", "Freunde"))
        if (Shelf.friends.isEmpty()) return Empty(Shelf.friendsNote.ifEmpty { if (Link.state == Link.State.Connected) t("Nobody here yet.", "Hier ist noch niemand.") else t("Your friends show here once Medium is reachable.", "Deine Freunde stehen hier, sobald Medium erreichbar ist.") })
        LazyColumn(Modifier.fillMaxSize().fade(), contentPadding = PaddingValues(20.dp, 10.dp, 20.dp, Bottom), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            items(Shelf.friends, { it.id }) { f ->
                Row(Modifier.animateItem().fillMaxWidth().tap { Nav.friend = f }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Face(f, 52)
                    Column(Modifier.weight(1f)) { Words(f.name, 16.sp, 600, if (f.state == 3) Quiet else Color.White, lines = 1); Words(doing(f), 13.sp, color = Quiet, lines = 1) }
                    if (f.state == 0 && f.app != null) { val a by art(f.app, Kind.Header, 200); a?.let { Image(it, null, Modifier.size(82.dp, 39.dp).clip(RoundedCornerShape(9.dp)), contentScale = ContentScale.Crop) } }
                }
            }
        }
    }
}
private fun doing(f: Friend) = when (f.state) { 0 -> f.game ?: t("Playing", "Spielt"); 1 -> "Online"; 2 -> t("Away", "Abwesend"); else -> if (f.seen > 0) t("Last online ${ago(f.seen)}", "Zuletzt ${ago(f.seen)} online") else "Offline" }
@Composable private fun Face(f: Friend, size: Int) { val a by picture(f.avatar, 200); Box(Modifier.size(size.dp).clip(RoundedCornerShape((size * 0.3f).dp)).background(Soft).graphicsLayer { alpha = if (f.state == 3) 0.55f else 1f }, Alignment.Center) { a?.let { Image(it, null, Modifier.fillMaxSize()) } ?: Icon("person", (size * 0.45f).dp) } }

@Composable fun FriendPage(f: Friend) = Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).statusBarsPadding().padding(20.dp), Arrangement.spacedBy(14.dp)) {
    Round("chevron.left", t("Back", "Zurück")) { Nav.friend = null }
    Spacer(Modifier.height(10.dp))
    Face(f, 112); Words(f.name, 31.sp, 700); Words(doing(f), 16.sp, color = Quiet)
    if (f.state == 0 && f.app != null) {
        val a by art(f.app, Kind.Header, 900)
        Box(Modifier.fillMaxWidth().aspectRatio(460 / 215f).tap(f.game) { Nav.open(f.app, f.game ?: "") }.clip(RoundedCornerShape(20.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
        val mine = Shelf.games.firstOrNull { it.app == f.app }
        if (mine != null) { Words(t("You have this game too.", "Du hast dieses Spiel auch."), 15.sp, color = Quiet); Act(mine) }
    }
    Second(t("Profile on Steam", "Profil bei Steam"), "arrow.up.forward") { web("https://steamcommunity.com/profiles/${f.id}") }
}

// MARK: A game

@Composable fun GamePage(p: Page) {
    LaunchedEffect(p.app) { if (p.app != null) Nav.art = p.app }
    val item by produceState(p.app?.let { Steam.known[it] }, p.app) { p.app?.let { value = Steam.one(it) } }
    val g = Here.all().firstOrNull { it.id == p.game?.id } ?: p.game
    val hero by art(p.app, Kind.Hero, 1200)
    LaunchedEffect(p.app, Link.state) { if (g != null && p.app != null && Link.state == Link.State.Connected) Link.say("achievements") { put("app", p.app) } }
    val trophies = p.app?.let { Shelf.trophies[it] }.orEmpty(); var all by remember(p) { mutableStateOf(false) }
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
                        Disc(p.app, 178.dp, true, Modifier.graphicsLayer { translationX = out.value * 186.dp.toPx() * Out; rotationZ = (1 - out.value) * -150f; alpha = if (out.value < 0.02f) 0f else 1f })
                        Case(p.app, g?.name ?: p.name, Modifier.size(186.dp, 279.dp))
                    }
                    Spacer(Modifier.height(20.dp))
                    Words(g?.name ?: i?.name ?: p.name, 29.sp, 700, modifier = Modifier.padding(horizontal = 24.dp), center = true, lines = 3)
                    val line = g?.let(::facts)?.ifEmpty { null } ?: i?.by.orEmpty()
                    if (line.isNotEmpty()) Words(line, 14.sp, color = Quiet, modifier = Modifier.padding(top = 4.dp), center = true)
                    Spacer(Modifier.height(18.dp))
                    if (g != null) { Act(g, Modifier.widthIn(min = 180.dp)); Place(g) }
                    else if (i != null) { Main(if (i.free) t("Get on Steam", "Bei Steam holen") else i.price?.let { t("Buy · ${it.now}", "Kaufen · ${it.now}") } ?: t("On Steam", "Bei Steam"), "bag", Modifier.widthIn(min = 180.dp)) { steamPage(i.app) }; if ((i.price?.off ?: 0) > 0) Box(Modifier.padding(top = 10.dp)) { Cost(i, 14) } }
                    Shelf.running?.takeIf { it.id == g?.id && !it.starting }?.let { r -> Spacer(Modifier.height(12.dp)); Controls(r) }
                }
                Row(Modifier.fillMaxWidth().statusBarsPadding().padding(16.dp), Arrangement.SpaceBetween) { Round("chevron.left", t("Back", "Zurück"), ground = Dark) { Nav.page = null }; if (p.app != null) Round("arrow.up.forward", t("On Steam", "Bei Steam"), ground = Dark) { steamPage(p.app) } }
            }
        }
        if (i != null && i.text.isNotEmpty()) item { Column(Modifier.padding(horizontal = 24.dp, vertical = 26.dp), Arrangement.spacedBy(10.dp)) { Words(i.text, 16.sp); if (i.review.isNotEmpty()) Words(t("${i.review} · ${i.good} % positive", "${i.review} · ${i.good} % positiv"), 14.sp, color = Quiet) } }
        if (trophies.isNotEmpty()) {
            val done = trophies.count { it.done }
            item {
                Column(Modifier.padding(horizontal = 24.dp).padding(top = 10.dp, bottom = 14.dp), Arrangement.spacedBy(10.dp)) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) { Words(t("Achievements", "Erfolge"), 20.sp, 700, modifier = Modifier.weight(1f)); Words(t("$done of ${trophies.size}", "$done von ${trophies.size}"), 14.sp, color = Quiet) }
                    Bar(done / trophies.size.toFloat())
                }
            }
            items(if (all) trophies else trophies.take(6)) { a ->
                val pic by picture(a.icon, 128)
                Row(Modifier.padding(horizontal = 24.dp, vertical = 8.dp).graphicsLayer { alpha = if (a.done) 1f else 0.62f }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(46.dp).clip(RoundedCornerShape(11.dp)).background(Soft)) { pic?.let { Image(it, null, Modifier.fillMaxSize()) } }
                    Column(Modifier.weight(1f)) { Words(a.name, 15.sp, 600, lines = 2); if (a.detail.isNotEmpty()) Words(a.detail, 13.sp, color = Quiet, lines = 3) }
                    if (a.share > 0) Words("${if (a.share < 10) "%.1f".format(a.share) else "%.0f".format(a.share)} %", 13.sp, color = Quiet)
                }
            }
            if (!all && trophies.size > 6) item { Second(t("Show all", "Alle zeigen"), null, Modifier.padding(24.dp, 12.dp)) { all = true } }
        }
    }
}
@Composable fun Bar(part: Float) = Box(Modifier.fillMaxWidth().height(5.dp).clip(CircleShape).background(Color.White.copy(0.15f))) { Box(Modifier.fillMaxHeight().fillMaxWidth(part.coerceIn(0f, 1f)).clip(CircleShape).background(Color.White)) }

/** Everything inside the app belongs to somebody; here it says to whom. */
@Composable fun LicencePage() {
    val parts = remember { App.now.assets.open("Licenses.txt").use { String(it.readBytes()) }.split("\n\n") }
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(20.dp, 20.dp, 20.dp, 60.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item { Round("chevron.left", t("Back", "Zurück")) { Nav.licences = false } }
        item { Words(t("Licences", "Lizenzen"), 31.sp, 700, modifier = Modifier.padding(top = 10.dp)) }
        item { Words(t("Medium is not affiliated with Valve, Epic Games or GOG. Prices, texts and pictures come from Steam and CheapShark; names and pictures of games belong to their makers.", "Medium gehört nicht zu Valve, Epic Games oder GOG. Preise, Texte und Bilder kommen von Steam und CheapShark; Namen und Bilder der Spiele gehören ihren Herstellern."), 15.sp) }
        items(parts) { Words(it.trim('\n'), 12.sp, color = Quiet) }
    }
}

// MARK: What runs and loads

/** On Windows Medium leaves pausing out: anti-cheat programs take a stopped game for a manipulated one. */
val canPause get() = Link.home?.platform != "windows"
@Composable private fun Controls(r: Running) {
    var sure by remember(r.id) { mutableStateOf(false) }
    LaunchedEffect(sure) { if (sure) { delay(3000); sure = false } }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        if (canPause) Second(if (r.paused) t("Continue", "Weiter") else "Pause", if (r.paused) "play.fill" else "pause.fill") { Link.say(if (r.paused) "resume" else "pause") }
        // Ending loses what was not saved: it takes a second press.
        Second(if (sure) t("Press again to end", "Zum Beenden nochmal") else t("End", "Beenden"), "stop.fill") { if (sure) { Link.say("stop"); sure = false } else sure = true }
    }
}

@Composable fun ActivityPage() = Column(Modifier.fillMaxSize().statusBarsPadding().padding(20.dp).verticalScroll(rememberScrollState()), Arrangement.spacedBy(18.dp)) {
    Round("chevron.left", t("Back", "Zurück")) { Nav.activity = false }
    val r = Shelf.running
    if (r != null) {
        val a by art(r.app, Kind.Header, 900)
        Box(Modifier.fillMaxWidth().aspectRatio(460 / 215f).clip(RoundedCornerShape(20.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
        Column { Words(r.name, 25.sp, 700); Words(running(r), 15.sp, color = Quiet) }
        Main("Controller", "gamecontroller.fill") { Nav.playing = true }
        if (!r.starting) Controls(r)
    }
    Words("Downloads", 25.sp, 700, modifier = Modifier.padding(top = 8.dp))
    if (Shelf.loading.isEmpty()) Words(t("Nothing is loading.", "Gerade lädt nichts."), 15.sp, color = Quiet)
    for (d in Shelf.loading) Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        val a by art(d.app, Kind.Header, 300)
        Box(Modifier.size(118.dp, 55.dp).clip(RoundedCornerShape(12.dp)).background(Soft)) { a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { Words(d.name, 15.sp, 600, lines = 1); Words(loading(d), 13.sp, color = Quiet, lines = 1); if (d.part >= 0) Bar(d.part) }
    }
}
