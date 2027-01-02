package app.medium.companion

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.core.Animatable
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.layout.layout
import kotlinx.coroutines.launch
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.animation.core.animate
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.zIndex
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

enum class Tab(val icon: String) { Home("house"), Library("square.grid.2x2"), Shop("bag"), Friends("person.2"), Pad("gamecontroller") }

/** What a page shows: a game of the library, one of the shop, or both. */
data class Page(val app: Int?, val game: Game?, val name: String)

/** Where one is. */
object Nav {
    var tab by mutableStateOf(Tab.Home)
    /** Moves on when the shop's prices are old. */
    var fresh by mutableIntStateOf(0); private set
    private var since = System.currentTimeMillis()
    fun go(to: Tab) { if (to != tab) Timing.turned(if (to == Tab.Pad) "Controller" else to.name); tab = to; if (to == Tab.Shop && System.currentTimeMillis() - since > 1_800_000) { since = System.currentTimeMillis(); fresh++ } }
    var page by mutableStateOf<Page?>(null)
    var friend by mutableStateOf<Friend?>(null)
    var playing by mutableStateOf(false)
    var activity by mutableStateOf(false)
    var licences by mutableStateOf(false)
    var reports by mutableStateOf(false)
    var telling by mutableStateOf(false)
    /** How Medium is made (`LetterSheet`): once by itself, and from the settings. */
    var letter by mutableStateOf(false)
    /** The game that is put into collections, the collection being changed, what fits today, and the taste. */
    var shelving by mutableStateOf<Game?>(null)
    var sorting by mutableStateOf<String?>(null)
    /** The collection the library shows. */
    var collection by mutableStateOf<String?>(null)
    var tonight by mutableStateOf(false)
    var tasting by mutableStateOf(false)
    var taste by mutableStateOf(Keep.taste())
    var settings by mutableStateOf(false)
    /** A page below the settings ("storage", "numbers", "look", "about"), and what is about to be left ("steam", "home"). */
    var sub by mutableStateOf<String?>(null)
    var leaving by mutableStateOf<String?>(null)
    /** Choices the pages have to hear of at once; kept in `Keep`. */
    var shakes by mutableStateOf(Keep.shakes)
    var discs by mutableStateOf(Keep.discs)
    var buzz by mutableStateOf(Keep.buzz)
    var sales by mutableStateOf(Keep.tellSales)
    var order by mutableIntStateOf(Keep.order)
    var ordering by mutableStateOf(false)
    /** The game on this phone whose settings are open. */
    var tuning by mutableStateOf<Own?>(null)
    /** Whether Medium is in front, and whether the blank disc is out. */
    var resumed by mutableStateOf(false)
    var disc by mutableStateOf(false)
    /** A game whose stage is being chosen (key and name), the filters, every language of a game, the language of games. */
    var staging by mutableStateOf<Pair<String, String>?>(null)
    var filtering by mutableStateOf(false)
    var wants by mutableStateOf(Wants())
    var tongues by mutableStateOf<Item?>(null)
    var choosing by mutableStateOf(false)
    var language by mutableIntStateOf(Keep.language)
    var recap by mutableStateOf(Keep.recap)
    /** Home's rows below the covers, and "Almost done". `chanceTurn` moves on when the second chance is to be looked at again. */
    var rows by mutableStateOf(Keep.rows)
    var rowsOff by mutableStateOf(Keep.rowsOff)
    var almost by mutableStateOf(false)
    var chanceTurn by mutableIntStateOf(0)
    /** The sheets: Steam's sign-in, a computer's code, the question before a download. */
    var signing by mutableStateOf(false)
    var connecting by mutableStateOf(false)
    var fetching by mutableStateOf<Game?>(null)
    /** The game whose art colours the window. */
    var art by mutableStateOf<Int?>(null)
    /** Pages lying over the places, by the order they were opened; and how many cover the whole window right now. */
    val layers = mutableStateMapOf<String, Float>()
    var height = 1f
    var over by mutableIntStateOf(0)
    fun open(app: Int?, name: String) { Timing.turned("Game"); page = Page(app, Here.all().firstOrNull { it.app != null && it.app == app }, name) }
    fun open(g: Game) { Timing.turned("Game"); page = Page(g.app, g, g.name) }
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dark = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(dark, dark)
        window.isNavigationBarContrastEnforced = false
        // The fastest the screen can: 120 on most phones.
        display?.supportedModes?.maxByOrNull { it.refreshRate }?.let { window.attributes = window.attributes.apply { preferredRefreshRate = it.refreshRate } }
        // Without a finger on the screen Android shows moving things at 60 and switches back and forth: the disc then stutters.
        if (android.os.Build.VERSION.SDK_INT >= 35) window.setFrameRatePowerSavingsBalanced(false)
        if (savedInstanceState == null) follow(intent)
        Update.load()
        // On a phone held sideways the pages would be a few lines high. The controller turns by itself.
        if (resources.configuration.smallestScreenWidthDp < 600) requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        setContent { Root() }
        Timing.homeComes()
    }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); follow(intent) }
    override fun onStart() { super.onStart(); Here.load(); Link.start(); Me.front(true) }
    override fun onStop() { super.onStop(); Link.stop(); Me.front(false) }

    override fun onResume() { super.onResume(); Nav.resumed = true; Update.front(true); Recap.look() }
    override fun onPause() { super.onPause(); Nav.resumed = false; Update.front(false) }

    private fun follow(i: Intent) {
        val u = i.data ?: return
        when (u.host) {
            "pair" -> Offer.of(u.toString())?.let { asked = it } ?: run { Shelf.note = t("This is not a code from Medium.", "Das ist kein Code von Medium.") }
            "game" -> u.lastPathSegment?.toIntOrNull()?.let { Nav.open(it, "") }
        }
        i.data = null
    }
    companion object { var asked by mutableStateOf<Offer?>(null) }

    /** A real controller at the phone passes through, too. */
    override fun dispatchKeyEvent(e: KeyEvent) = if (Nav.playing && RealPad.key(e)) true else super.dispatchKeyEvent(e)
    override fun dispatchGenericMotionEvent(e: android.view.MotionEvent) = if (Nav.playing && RealPad.move(e)) true else super.dispatchGenericMotionEvent(e)
}

fun web(url: String) { runCatching { App.now.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
fun steamPage(app: Int) = web("https://store.steampowered.com/app/$app")

@Composable fun Root() {
    Box(Modifier.fillMaxSize().background(Color(0xFF0C0D11))) {
        // Below a page that covers everything nothing has to be drawn.
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = if (Nav.over > 0) 0f else 1f }) {
            Backdrop()
            Box(Modifier.fillMaxSize()) { Kept() }   // of its own, so that no page lies above the bar
            Column(Modifier.align(Alignment.BottomCenter), horizontalAlignment = Alignment.CenterHorizontally) { Column(Modifier.padding(horizontal = 20.dp).widthIn(max = 480.dp)) { Strip() }; Places() }
        }
        // A game's page rises over everything, and sinks again; what was opened last lies on top.
        Over("page", Nav.page) { key(it) { GamePage(it) } }
        Over("friend", Nav.friend) { FriendPage(it) }
        Over("activity", if (Nav.activity) true else null) { ActivityPage() }
        Over("settings", if (Nav.settings) true else null) { SettingsPage() }
        Over("sub", Nav.sub) { when (it) { "storage" -> StoragePage(); "numbers" -> NumbersPage(); "look" -> LookPage(); else -> AboutPage() } }
        Over("almost", if (Nav.almost) true else null) { AlmostPage() }
        Over("taste", if (Nav.tasting) true else null) { TastePage() }
        Over("licences", if (Nav.licences) true else null) { LicencePage() }
        BackHandler(Nav.tab != Tab.Home || Nav.layers.isNotEmpty()) {
            when (Nav.layers.maxByOrNull { it.value }?.key) { "licences" -> Nav.licences = false; "taste" -> Nav.tasting = false; "sub" -> Nav.sub = null; "settings" -> Nav.settings = false; "page" -> Nav.page = null; "friend" -> Nav.friend = null; "activity" -> Nav.activity = false; "almost" -> Nav.almost = false; else -> Nav.tab = Tab.Home }
        }
        // Pages lie at growing heights; these belong above all of them.
        Box(Modifier.fillMaxSize().zIndex(1e6f)) {
        if (Nav.playing) { PadScreen(); DisposableEffect(Unit) { Nav.over++; onDispose { Nav.over-- } } }
        if (Nav.signing) SignSheet()
        if (Nav.connecting) ConnectSheet()
        Nav.fetching?.let { FetchSheet(it) }
        Nav.shelving?.let { ShelveSheet(it) }
        Nav.sorting?.let { s -> CollectionSheet(s) { if (Nav.collection == s) Nav.collection = it } }
        if (Nav.tonight) TonightSheet()
        if (Nav.ordering) OrderSheet()
        Nav.tuning?.let { GameSheet(it) }
        Nav.staging?.let { (key, name) -> StageSheet(key, name) }
        if (Nav.filtering) FilterSheet()
        Nav.tongues?.let { TongueSheet(it) }
        if (Nav.choosing) LanguageSheet()
        Nav.leaving?.let { LeaveSheet(it) }
        MainActivity.asked?.let { PairQuestion(it) }
        // Medium's own update waits until no other sheet is up.
        if (Update.show && !Nav.playing && !Nav.signing && !Nav.connecting && Nav.fetching == null && MainActivity.asked == null && !Nav.letter) UpdateSheet()
        var settled by remember { mutableStateOf(false) }; LaunchedEffect(Unit) { delay(20_000); settled = true }
        if (settled && Reports.ask && !Update.show && !Nav.letter && !Nav.playing && !Nav.signing && !Nav.connecting && Nav.fetching == null && MainActivity.asked == null) ReportSheet {}
        // The card after a game waits for everything else, above all for a question about a report.
        Recap.waiting?.let { e -> if (!Nav.playing && !Nav.signing && !Nav.connecting && Nav.fetching == null && MainActivity.asked == null && !Update.show && !Nav.letter && !Nav.reports && !Nav.telling && Reports.offer == null && !(settled && Reports.ask)) RecapSheet(e) }
        if (Nav.letter && !Nav.playing && !Nav.signing && !Nav.connecting && Nav.fetching == null && MainActivity.asked == null) LetterSheet { Nav.letter = false }
        if (Nav.telling) ProblemSheet { Nav.telling = false }
        else if (Nav.reports) ReportSheet(true) { Nav.reports = false }
        else Reports.offer?.let { d -> if (!Nav.playing && !Nav.signing && !Update.show) OfferSheet(d) { Reports.offer = null } }
        Note()
        if (Nav.disc) DiscEgg()
        }
        LaunchedEffect(Unit) { delay(1200); if (!App.now.getSharedPreferences("medium", android.content.Context.MODE_PRIVATE).getBoolean("letter", false)) Nav.letter = true }
        LaunchedEffect(Unit) { delay(15_000); while (true) { if (Nav.resumed && !Nav.playing) AlmostDone.step(); delay(20_000) } }
        // At every start, then once an hour.
        LaunchedEffect(Unit) { delay(2000); while (true) { Update.tick(); delay(600_000) } }
    }
}

/** Every place is built once, unseen and one after the other while nobody touches the phone, and then stays: a change of places only has to show it. */
@Composable private fun Kept() {
    val built = remember { mutableStateListOf(Nav.tab) }
    LaunchedEffect(Unit) { delay(1200); for (tab in Tab.entries) if (tab !in built) { while (Nav.over > 0) delay(300); built += tab; delay(350) } }
    if (Nav.tab !in built) SideEffect { built += Nav.tab }
    var before by remember { mutableStateOf(Nav.tab) }; var way by remember { mutableIntStateOf(1) }
    if (before != Nav.tab) { way = if (Nav.tab > before) 1 else -1; before = Nav.tab }
    for (tab in Tab.entries) if (tab in built) key(tab) {
        val on = tab == Nav.tab
        val seen = remember { Animatable(if (on) 1f else 0f) }; val at = remember { Animatable(0f) }
        LaunchedEffect(on) { if (on) { if (seen.value < 0.05f) at.snapTo(way * 0.2f); launch { at.animateTo(0f, spring(1f, 700f)) }; seen.animateTo(1f, tween(130)) } else { launch { at.animateTo(way * -0.2f, spring(1f, 700f)) }; seen.animateTo(0f, tween(90)) } }
        val away by remember { derivedStateOf { seen.value == 0f } }
        Box(Modifier.fillMaxSize().layout { m, c -> val p = m.measure(c); layout(p.width, p.height) { if (!away || on) p.placeWithLayer(0, 0) { alpha = seen.value; translationX = at.value * size.width } } }.zIndex(if (on) 1f else 0f)) {
            if (tab == Tab.Home) KeyArt()
            Box(Modifier.fillMaxSize().statusBarsPadding()) { when (tab) { Tab.Home -> HomePage(); Tab.Library -> LibraryPage(); Tab.Shop -> ShopPage(); Tab.Friends -> FriendsPage(); Tab.Pad -> PadPage() } }
        }
    }
}

/** The places on an island in the art's own colour, a soft light gliding to the chosen one; the controller is a button of its own beside it (owner's choice of five drafts). */
@Composable private fun Places() {
    val h by haze(Nav.art); val art by androidx.compose.animation.animateColorAsState(h?.tint ?: Color(0xFF23262E), tween(500), label = "bar")
    val ground = androidx.compose.ui.graphics.lerp(art, Color.White, 0.07f); val four = Tab.entries.filter { it != Tab.Pad }
    val at = androidx.compose.animation.core.animateFloatAsState(Nav.tab.ordinal.toFloat(), spring(0.82f, 420f), label = "light")
    @Composable fun on(tab: Tab) = androidx.compose.animation.core.animateFloatAsState(if (tab == Nav.tab) 1f else 0f, spring(1f, 500f), label = "on")
    Row(Modifier.navigationBarsPadding().padding(start = 20.dp, end = 20.dp, bottom = 10.dp).widthIn(max = 480.dp).fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
        Row(Modifier.weight(1f).shadow(16.dp, CircleShape).clip(CircleShape).background(ground).padding(6.dp).drawBehind {
            // Fades away as it leaves for the controller.
            val w = size.width / four.size; val seen = (four.size - at.value).coerceIn(0f, 1f)
            drawRoundRect(Color.White.copy(0.17f * seen), Offset(w * at.value.coerceIn(0f, four.size - 1f), 0f), Size(w, size.height), CornerRadius(size.height / 2))
        }) {
            for (tab in four) {
                val k by on(tab); val name = when (tab) { Tab.Home -> "Home"; Tab.Library -> t("Library", "Bibliothek"); Tab.Shop -> "Shop"; else -> t("Friends", "Freunde") }
                Column(Modifier.weight(1f).height(50.dp).tap(name) { Nav.go(tab) }.semantics { selected = tab == Nav.tab }.graphicsLayer { alpha = 0.7f + 0.3f * k }, Arrangement.Center, Alignment.CenterHorizontally) {
                    Icon(tab.icon, 22.dp); Spacer(Modifier.height(3.dp))
                    // Always this size: with larger letters the four words would no longer fit beside each other.
                    Words(name, with(androidx.compose.ui.platform.LocalDensity.current) { 11.dp.toSp() }, 600, lines = 1)
                }
            }
        }
        val k by on(Tab.Pad)
        Box(Modifier.tap("Controller") { Nav.go(Tab.Pad) }.semantics { selected = Nav.tab == Tab.Pad }.shadow(16.dp, CircleShape).size(62.dp).clip(CircleShape).background(ground).drawBehind { drawCircle(Color.White.copy(0.17f * k), size.minDimension / 2 - 6.dp.toPx()) }, Alignment.Center) { Icon("gamecontroller", 27.dp, modifier = Modifier.graphicsLayer { alpha = 0.7f + 0.3f * k }) }
    }
}

@Composable private fun <T : Any> Over(id: String, what: T?, page: @Composable (T) -> Unit) {
    var last by remember { mutableStateOf(what) }; var z by remember { mutableFloatStateOf(1f) }
    if (what != null) last = what
    val open = what != null
    DisposableEffect(open) { if (open) { z = ++Nav.height; Nav.layers[id] = z }; onDispose { Nav.layers.remove(id) } }
    AnimatedVisibility(open, Modifier.zIndex(z), enter = slideInVertically(spring(1f, 700f)) { it / 5 } + fadeIn(tween(110)), exit = slideOutVertically(spring(1f, 700f)) { it / 5 } + fadeOut(tween(110))) {
        val full = transition.currentState == androidx.compose.animation.EnterExitState.Visible && transition.targetState == androidx.compose.animation.EnterExitState.Visible
        DisposableEffect(full) { if (full) Nav.over++; onDispose { if (full) Nav.over-- } }
        Box(Modifier.fillMaxSize().background(Color(0xFF0C0D11)).pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent() } }) { Backdrop(); last?.let { page(it) } }
    }
}

/** The window's ground: the colour of the chosen game's art, light at the top and calm below. */
@Composable fun Backdrop(app: Int? = Nav.art) {
    val a by haze(app); var last by remember { mutableStateOf<Haze?>(null) }; a?.let { last = it }
    // The old colours stay until the new ones are there, and glide into them.
    val glow by androidx.compose.animation.animateColorAsState((a ?: last)?.glow ?: Color(0xFF30343F), tween(600), label = "glow")
    val tint by androidx.compose.animation.animateColorAsState((a ?: last)?.tint ?: Color(0xFF1B1E26), tween(600), label = "tint")
    Box(Modifier.fillMaxSize().drawBehind { drawRect(Brush.verticalGradient(0f to glow, 0.42f to tint, 1f to androidx.compose.ui.graphics.lerp(tint, Color.Black, 0.45f))) })
}

/** Home's upper half: the same art in focus, melting into the rest. */
@Composable private fun KeyArt() {
    Crossfade(Nav.art, Modifier.fillMaxWidth().fillMaxHeight(0.52f).graphicsLayer { compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.Offscreen }.drawWithContent {
        drawContent(); drawRect(Brush.verticalGradient(0f to Color.Black, 0.4f to Color.Black.copy(0.8f), 1f to Color.Transparent), blendMode = androidx.compose.ui.graphics.BlendMode.DstIn)
    }, animationSpec = tween(450), label = "key art") { app ->
        val a by art(app, Kind.Hero, 1200)
        Box(Modifier.fillMaxSize()) {
            a?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.66f) }
            Box(Modifier.fillMaxWidth().height(170.dp).background(Brush.verticalGradient(listOf(Color(0xB3000000), Color.Transparent))))
        }
    }
}

/** What runs or loads right now, above the bar. */
@Composable private fun Strip() {
    val r = Shelf.running; val d = Shelf.loading.firstOrNull()
    val copy = Here.copying; val arrived = Here.arrived
    LaunchedEffect(arrived) { if (arrived != null) { delay(1500); Here.arrived = null } }
    // Android shows how far a copy is only if it may; asked once, when there is something to show.
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { }
    LaunchedEffect(copy != null) { if (copy != null && !Keep.askedToTell && android.os.Build.VERSION.SDK_INT >= 33) { Keep.askedToTell = true; ask.launch(android.Manifest.permission.POST_NOTIFICATIONS) } }
    val ground = androidx.compose.ui.graphics.lerp(haze(Nav.art).value?.tint ?: Color(0xFF23262E), Color.White, 0.07f)   // as the bar below it
    AnimatedVisibility(copy != null || arrived != null, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
        val now = copy ?: arrived; var last by remember { mutableStateOf(now) }; var there by remember { mutableStateOf(false) }
        if (now != null) { last = now; there = copy == null }
        last?.let { c -> Row(Modifier.padding(bottom = 10.dp).fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(ground).padding(start = 18.dp, end = 10.dp, top = 10.dp, bottom = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) {
                Words(c.name, 14.sp, 600, lines = 1)
                Words(if (there) t("On this phone", "Auf diesem Handy") else if (c.total > 0) t("${Here.size(c.done)} of ${Here.size(c.total)} on this phone", "${Here.size(c.done)} von ${Here.size(c.total)} auf diesem Handy") else t("Looking at the files …", "Schaue nach den Dateien …"), 12.sp, color = Quiet, lines = 1)
                Bar(if (there) 1f else c.part)
            }
            if (there) Arrived(c.part) else Round("xmark", t("Stop", "Anhalten"), 40.dp) { Here.cancel() }
        } }
    }
    AnimatedVisibility(r != null || d != null, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
        val app = r?.app ?: d?.app; val c by art(app, Kind.Header, 200)
        Row(Modifier.padding(bottom = 10.dp).fillMaxWidth().tap { Nav.activity = true }.clip(RoundedCornerShape(24.dp)).background(ground).padding(8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Box(Modifier.size(78.dp, 38.dp).clip(RoundedCornerShape(10.dp)).background(Soft)) { c?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
            Column(Modifier.weight(1f)) {
                Words(r?.name ?: d?.name ?: "", 14.sp, 600, lines = 1)
                Words(if (r != null) running(r) else loading(d), 12.sp, color = Quiet, lines = 1)
            }
            if (r != null && !r.starting && canPause) Round(if (r.paused) "play.fill" else "pause.fill", if (r.paused) t("Continue", "Weiter") else "Pause", 38.dp) { Link.say(if (r.paused) "resume" else "pause") }
            if (r != null) Round("gamecontroller.fill", "Controller", 38.dp) { Nav.playing = true }
        }
    }
}
fun running(r: Running) = when { r.starting -> t("Starting …", "Startet …"); r.paused -> t("Paused", "Pausiert"); else -> Link.home?.let { t("Playing on ${it.name}", "Läuft auf ${it.name}") } ?: t("Playing now", "Läuft gerade") }
fun loading(d: Loading?) = if (d == null) "" else d.title + (if (d.part >= 0) " · ${(d.part * 100).toInt()} %" else "") + if (d.speed > 50_000) " · ${"%.1f".format(d.speed / 1e6)} MB/s" else ""

@Composable private fun BoxScope.Note() {
    val n = Shelf.note
    LaunchedEffect(n) { if (n != null) { delay(4200); Shelf.note = null } }
    var last by remember { mutableStateOf("") }; if (n != null) last = n
    AnimatedVisibility(n != null, Modifier.align(Alignment.TopCenter), enter = slideInVertically { -it } + fadeIn(), exit = slideOutVertically { -it } + fadeOut()) {
        Words(last, 14.sp, 500, modifier = Modifier.statusBarsPadding().padding(20.dp).clip(RoundedCornerShape(20.dp)).background(haze(Nav.art).value?.tint ?: Color(0xFF2A2D35)).background(Color.White.copy(0.1f)).padding(horizontal = 18.dp, vertical = 13.dp), center = true)
    }
}

/** A link can come from anywhere: nothing is connected before a yes. */
@Composable private fun PairQuestion(o: Offer) = Sheet({ MainActivity.asked = null }) {
    Words(t("Connect to ${o.home.name}?", "Mit ${o.home.name} verbinden?"), 23.sp, 700)
    Words(if (Link.home == null) t("This phone can then see your games there, start them and be a controller.", "Dieses Handy sieht dann deine Spiele dort, startet sie und dient als Controller.")
          else t("It replaces ${Link.home?.name}.", "Das ersetzt ${Link.home?.name}."), 15.sp, color = Quiet)
    Answers(t("Cancel", "Abbrechen"), t("Connect", "Verbinden"), { MainActivity.asked = null }) { Link.pair(o); MainActivity.asked = null; Nav.tab = Tab.Home; Nav.page = null; Nav.sub = null; Nav.settings = false }
}

/** A sheet from below, in the colours of the window. It goes with a tap beside it, with Back, or pulled down by its upper edge. `hidden`: covered as a whole in a recording. */
@Composable fun Sheet(close: () -> Unit, hidden: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    val up = remember { Animatable(0f) }; val scope = rememberCoroutineScope(); var pulled by remember { mutableFloatStateOf(0f) }; val now by rememberUpdatedState(close)
    LaunchedEffect(Unit) { up.animateTo(1f, spring(0.9f, 380f)) }
    BackHandler { close() }
    val shape = RoundedCornerShape(topStart = 30.dp, topEnd = 30.dp)
    Box(Modifier.fillMaxSize().drawBehind { drawRect(Color.Black.copy(0.55f * up.value.coerceIn(0f, 1f))) }.pointerInput(Unit) { detectTap { now() } }) {
        Box(Modifier.align(Alignment.BottomCenter).widthIn(max = 620.dp).fillMaxWidth().graphicsLayer { translationY = (1 - up.value) * size.height + pulled }.clip(shape).pointerInput(Unit) { detectTap {} }) {
            Box(Modifier.matchParentSize()) { Backdrop(); Box(Modifier.fillMaxSize().background(Color.White.copy(0.05f))) }
            Column((if (hidden) Modifier.semantics { covered() } else Modifier).imePadding().navigationBarsPadding().padding(start = 24.dp, end = 24.dp, bottom = 20.dp), Arrangement.spacedBy(12.dp)) {
                Box(Modifier.fillMaxWidth().height(28.dp).pointerInput(Unit) {
                    detectVerticalDragGestures(onDragEnd = { if (pulled > 70.dp.toPx()) now() else scope.launch { animate(pulled, 0f, 0f, spring(0.9f, 600f)) { v, _ -> pulled = v } } }) { c, d -> c.consume(); pulled = (pulled + d).coerceAtLeast(0f) }
                }, Alignment.Center) { Box(Modifier.size(38.dp, 5.dp).clip(CircleShape).background(Color.White.copy(0.28f))) }
                content()
            }
        }
    }
}
private suspend fun androidx.compose.ui.input.pointer.PointerInputScope.detectTap(f: () -> Unit) = detectTapGestures { f() }
