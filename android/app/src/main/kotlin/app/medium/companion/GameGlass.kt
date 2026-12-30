package app.medium.companion

import android.app.Activity
import android.view.KeyEvent
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.*
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** What the game's window offers to the things on top of it. */
interface GameHost : GameInput {
    val activity: ComponentActivity
    fun scale(): Float
    fun origin(): Pair<Float, Float>
    fun end()
    fun program(): String
    override fun pad(s: PadState) = GamePad.set(s)
    override fun plugged(on: Boolean) { GamePad.on = on }
}

/** Everything Medium shows over a Windows game: the touch buttons, the menu, the wait before the first picture. */
class GameGlass(private val host: GameHost, private val name: String, private val app: Int?, key: String) {
    private val activity = host.activity
    private val told = java.io.File(activity.filesDir, "touch/$key.told")
    val touch = GameTouch(activity, host, java.io.File(activity.filesDir, "touch/$key.json"), host::scale, host::origin)
    var menu by mutableStateOf(false); private set
    fun controller(e: android.view.KeyEvent) = touch.controller(e)
    fun controller(e: android.view.MotionEvent) = touch.controller(e)
    /** What the wait says; null once the game draws. */
    var waiting by mutableStateOf<String?>(t("Starting Windows", "Windows startet"))
    var trouble by mutableStateOf<String?>(null)
    /** Set when Medium did not even try, because the same start failed before: the player may insist. */
    var insist by mutableStateOf<Runnable?>(null)
    /** What went wrong, for the developer. Sent with a yes given before; without one a button beside the message shows it first. */
    private var draft by mutableStateOf<Draft?>(null); private var reads by mutableStateOf(false); private var telling by mutableStateOf(false)
    private fun errors() = Reports.errors(Reports.tail(java.io.File(activity.filesDir, "wine.log")) + "\n" + Windows.errors12(activity))
    fun failed(what: String, code: Int, error: Throwable?, lacks: String?, seconds: Long, asks: Boolean) = runCatching {
        Step.note(Step.Fails); Timing.runs(false)
        val d = Reports.problem(what, error, name to app, code.takeIf { it > 0 }?.toString(), errors(), lacks, seconds.takeIf { it > 0 }?.let { "$it s" }, asks = false)
        if (asks) ui { draft = d }
    }.let { }
    /** Whether Wine says in its log that a program crashed. */
    fun crashed() = Reports.crashed(Reports.tail(java.io.File(activity.filesDir, "wine.log")))
    /** The measured frames, or null while they are not wanted. */
    var frames by mutableStateOf<String?>(null)
    var showFrames by mutableStateOf(prefs(activity).getBoolean("frames", false)); private set

    init {
        GamePad.begin(activity)
        touch.menu = { open(true) }
        touch.pressed = ::look
        activity.addContentView(touch, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        activity.addContentView(ComposeView(activity).apply { setContent { Glass() } }, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
    }
    /** Said once per game: its buttons do nothing because the game never looks for a controller. */
    var padless by mutableStateOf(false); private set
    private var looked = 0; private var looking = false; private var early = false
    private fun look() {
        if (waiting != null) { early = true; return }
        if (looking || padless || looked > 2 || trouble != null || told.exists()) return
        looking = true; looked++
        // Some games load that part late, so a "no" has to hold for a few seconds.
        Thread { val no = PadUse.game(host.program()) == false && run { Thread.sleep(4000); PadUse.game(host.program()) == false }; ui { looking = false; if (no && touch.layout.walk == Walk.Pad) padless = true } }.start()
    }
    private fun answer(w: Walk?) { padless = false; runCatching { told.parentFile?.mkdirs(); told.writeText("") }; if (w != null) touch.set(touch.layout.copy(walk = w)) }
    /** Something of Medium lies over the game: keys and controllers belong to it and not to Windows. */
    val covered get() = menu || telling || reads
    fun open(on: Boolean) { if (on) touch.release(); menu = on; if (!on) next = null }
    private var next by mutableStateOf<String?>(null)
    /** The user wants to play something else, but this game still runs. */
    fun first(other: String?) { open(true); next = other }

    @Composable private fun Glass() {
        val side = WindowInsets.displayCutout.asPaddingValues(); val dir = androidx.compose.ui.platform.LocalLayoutDirection.current
        BackHandler { when { touch.arranging -> touch.arrange(false); else -> open(!menu) } }
        LaunchedEffect(waiting == null) { if (waiting == null && early) { early = false; look() } }
        Box(Modifier.fillMaxSize()) {
            if (showFrames) frames?.let { Words(it, 13.sp, 600, Color.White.copy(.8f), Modifier.align(Alignment.TopStart).padding(start = side.calculateLeftPadding(dir) + 96.dp, top = 14.dp), 1) }
            AnimatedVisibility(waiting != null || trouble != null, enter = fadeIn(), exit = fadeOut(tween(420))) { Wait() }
            AnimatedVisibility(menu, enter = fadeIn(tween(140)), exit = fadeOut(tween(140))) { Box(Modifier.fillMaxSize().background(Color.Black.copy(.45f)).pointerInput(Unit) { detectTapGestures { open(false) } }) }
            AnimatedVisibility(menu, Modifier.align(Alignment.CenterStart), enter = slideInHorizontally(spring(1f, 480f)) { -it }, exit = slideOutHorizontally(spring(1f, 560f)) { -it }) { Menu(side.calculateLeftPadding(dir)) }
            if (touch.arranging) Arrange()
            AnimatedVisibility(padless && !menu, Modifier.align(Alignment.TopCenter).padding(top = 16.dp), enter = fadeIn(), exit = fadeOut()) { Padless() }
            if (reads) draft?.let { d -> OfferSheet(d) { reads = false; draft = null } }
            if (telling) ProblemSheet(name to app, { errors() }) { telling = false }
        }
    }

    @Composable private fun Colours() = Backdrop(app)

    @Composable private fun Wait() = Box(Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures { } }, Alignment.Center) {
        Colours()
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(horizontal = 90.dp)) {
            Words(name, 34.sp, 700, lines = 1, center = true)
            Spacer(Modifier.height(10.dp))
            var last by remember { mutableStateOf("") }; (trouble ?: waiting)?.let { last = it }
            Words(last, 15.sp, color = Quiet, center = true, lines = 5)   // a refused driver: what, a list that may need two lines, and that trying again is no use
            Spacer(Modifier.height(26.dp))
            if (trouble != null) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Second(t("Back to Medium", "Zurück zu Medium"), "chevron.left") { host.end() }
                insist?.let { go -> Second(t("Try anyway", "Trotzdem versuchen")) { insist = null; trouble = null; waiting = t("Starting Windows", "Windows startet"); go.run() } }
                if (draft != null) Second(t("Send a report …", "Bericht senden …")) { reads = true }
            }
            else { if (touch.fresh) { How(); Spacer(Modifier.height(30.dp)) }; if (!still) {
                val p by rememberInfiniteTransition(label = "wait").animateFloat(0f, 1f, infiniteRepeatable(tween(1500, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "wait")
                Canvas(Modifier.size(150.dp, 3.dp)) { drawRoundRect(Color.White.copy(.16f), cornerRadius = CornerRadius(9f)); drawRoundRect(Color.White, Offset(size.width * .7f * p, 0f), Size(size.width * .3f, size.height), CornerRadius(9f)) }
            } }
        }
    }

    @Composable private fun Padless() = Column(Modifier.clip(RoundedCornerShape(26.dp)).background(Color(0xFF202A3A)).pointerInput(Unit) { detectTapGestures { } }.padding(18.dp).widthIn(max = 380.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Words(t("This game has no controller support", "Dieses Spiel kennt keinen Controller"), 16.sp, 600, center = true)
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Second(t("Use keys", "Mit Tasten")) { answer(Walk.Wasd) }; Second(t("Use the mouse", "Mit der Maus")) { answer(Walk.Finger) }; Round("xmark", t("Leave it", "So lassen")) { answer(null) } }
    }

    /** The first time a game starts: with a mouse game, the controller's buttons would do nothing. Without an answer it is asked again. */
    @Composable private fun How() = Column(Modifier.widthIn(max = 420.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        val w = touch.layout.walk
        Words(t("How do you want to play?", "Womit willst du spielen?"), 17.sp, 600, center = true)
        Spacer(Modifier.height(12.dp))
        Choice(listOf(Walk.Pad to "Controller", Walk.Finger to t("Mouse", "Maus"), Walk.Wasd to t("Keys", "Tasten")), w, Modifier, 15.sp) { touch.choose(it) }
        Spacer(Modifier.height(12.dp))
        Words(when (w) { Walk.Finger -> t("Your finger is the mouse. Good for strategy games.\nYou can change it in the menu during the game.", "Dein Finger ist die Maus. Gut für Strategiespiele.\nDu kannst es im Spiel über das Menü ändern.")
            Walk.Wasd -> t("A stick for WASD, with keys and mouse buttons.\nYou can change it in the menu during the game.", "Ein Stick für WASD, dazu Tasten und Maustasten.\nDu kannst es im Spiel über das Menü ändern.")
            else -> t("For games that support a controller.\nYou can change it in the menu during the game.", "Für Spiele, die einen Controller unterstützen.\nDu kannst es im Spiel über das Menü ändern.") }, 13.5.sp, color = Quiet, center = true)
    }

    @Composable private fun Line(icon: String, text: String, value: String = "", act: () -> Unit) = Row(Modifier.tap(text, act = act).fillMaxWidth().height(50.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Icon(icon, 20.dp); Words(text, 16.sp, 500, modifier = Modifier.weight(1f), lines = 1); if (value.isNotEmpty()) Words(value, 14.sp, color = Quiet, lines = 1)
    }

    @Composable private fun Menu(left: androidx.compose.ui.unit.Dp) = Box(Modifier.fillMaxHeight().width(360.dp + left).clip(RoundedCornerShape(topEnd = 30.dp, bottomEnd = 30.dp)).pointerInput(Unit) { detectTapGestures { } }) {
        Colours()
        val l = touch.layout; val on = t("On", "An"); val off = t("Off", "Aus")
        var ending by remember { mutableStateOf(false) }
        Column(Modifier.fillMaxSize().padding(start = left + 28.dp, end = 28.dp).verticalScroll(rememberScrollState()).padding(vertical = 22.dp)) {
            Words(name, 22.sp, 700, lines = 1)
            next?.let { Words(t("End this game first, then $it can start.", "Beende erst dieses Spiel, dann kann $it starten."), 14.sp, color = Quiet, modifier = Modifier.padding(top = 4.dp)) }
            Spacer(Modifier.height(14.dp))
            Main(t("Continue", "Weiter"), "play.fill", Modifier.fillMaxWidth()) { open(false) }
            Spacer(Modifier.height(8.dp))
            Second(if (ending) t("Tap again to end", "Nochmal tippen: beenden") else t("End game", "Spiel beenden"), "power", Modifier.fillMaxWidth()) { if (ending) host.end() else ending = true }
            if (ending) Words(t("Unsaved progress is lost.", "Ungespeichertes geht verloren."), 13.sp, color = Quiet, modifier = Modifier.padding(top = 6.dp))
            Spacer(Modifier.height(16.dp))
            Words(t("Controls", "Steuerung"), 13.sp, color = Quiet)
            Choice(listOf(Walk.Pad to "Controller", Walk.Wasd to "WASD", Walk.Arrows to t("Arrows", "Pfeile"), Walk.Finger to t("Mouse", "Maus")), l.walk, Modifier, 15.sp) { touch.set(touch.layout.copy(walk = it)) }
            if (l.walk == Walk.Finger) Line("hand.draw", t("Pointer", "Zeiger"), if (l.glide) t("Like a trackpad", "Wie ein Trackpad") else t("Under the finger", "Unter dem Finger")) { touch.set(touch.layout.copy(glide = !touch.layout.glide)) }
            Spacer(Modifier.height(14.dp))
            Words(if (l.walk == Walk.Finger) t("Pointer speed", "Tempo des Zeigers") else t("Speed when looking around", "Tempo beim Umsehen"), 13.sp, color = Quiet)
            Slide(l.look, .4f, 3.5f) { touch.set(touch.layout.copy(look = it)) }
            Line("gamecontroller", t("Touch buttons", "Touch-Tasten"), if (l.shown) on else off) { touch.set(touch.layout.copy(shown = !touch.layout.shown)) }
            if (l.shown && l.walk != Walk.Pad) Line("hand.draw", t("Arrange buttons", "Tasten anordnen")) { open(false); touch.arrange(true) }
            if (l.walk == Walk.Wasd || l.walk == Walk.Arrows) Line("figure.run", t("Run by pushing further", "Weiter schieben zum Rennen"), if (l.run) on else off) { touch.set(touch.layout.copy(run = !touch.layout.run)) }
            Line("doc.text", t("Type something", "Etwas tippen")) { open(false); touch.keyboard() }
            Line("waveform.path", t("Show frames per second", "Bilder pro Sekunde zeigen"), if (showFrames) on else off) { showFrames = !showFrames; prefs(activity).edit().putBoolean("frames", showFrames).apply() }
            Line("flag", t("Report a problem", "Problem melden")) { open(false); telling = true }
        }
        LaunchedEffect(ending) { if (ending) { kotlinx.coroutines.delay(4000); ending = false } }
    }

    @Composable private fun Slide(v: Float, low: Float, high: Float, set: (Float) -> Unit) {
        // One state for good: the gestures below hold on to it.
        var now by remember { mutableFloatStateOf(v) }; LaunchedEffect(v) { now = v }
        BoxWithConstraints(Modifier.fillMaxWidth().height(42.dp).pointerInput(Unit) { detectTapGestures { now = low + (high - low) * (it.x / size.width).coerceIn(0f, 1f); set(now) } }.pointerInput(Unit) { detectHorizontalDragGestures(onDragEnd = { set(now) }) { c, _ -> now = low + (high - low) * (c.position.x / size.width).coerceIn(0f, 1f) } }) {
            Canvas(Modifier.fillMaxSize()) { val y = size.height / 2; val x = (now - low) / (high - low) * size.width; val h = 4.dp.toPx()
                drawRoundRect(Color.White.copy(.2f), Offset(0f, y - h / 2), Size(size.width, h), CornerRadius(h)); drawRoundRect(Color.White, Offset(0f, y - h / 2), Size(x, h), CornerRadius(h)); drawCircle(Color.White, 9.dp.toPx(), Offset(x.coerceIn(9.dp.toPx(), size.width - 9.dp.toPx()), y)) }
        }
    }

    /** Moving the buttons: they are dragged on the glass itself; this is the bar for the rest. */
    @Composable private fun BoxScope.Arrange() {
        var adding by remember { mutableStateOf(false) }; val l = touch.layout; val k = touch.chosen?.let { l.knobs.getOrNull(it) }
        fun change(to: Knob?) { val i = touch.chosen ?: return; touch.set(l.copy(knobs = if (to == null) l.knobs.filterIndexed { n, _ -> n != i } else l.knobs.mapIndexed { n, o -> if (n == i) to else o })); if (to == null) touch.chosen = null }
        Column(Modifier.align(Alignment.Center).padding(bottom = 40.dp).clip(RoundedCornerShape(26.dp)).background(Color(0xE6202A3A)).pointerInput(Unit) { detectTapGestures { } }.padding(18.dp).widthIn(max = 380.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (adding) {
                Words(t("Which key?", "Welche Taste?"), 16.sp, 600)
                Spacer(Modifier.height(10.dp))
                @OptIn(ExperimentalLayoutApi::class) Box(Modifier.heightIn(max = 190.dp).verticalScroll(rememberScrollState())) { FlowRow(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                    for (a in Keys.all) Box(Modifier.tap(Keys.name(a)) { touch.set(l.copy(knobs = l.knobs + Knob(a, .5f, .2f))); touch.chosen = l.knobs.size; adding = false }.height(38.dp).defaultMinSize(38.dp).clip(CircleShape).background(Color.White.copy(.12f)).padding(horizontal = 12.dp), Alignment.Center) { Words(Keys.name(a), 14.sp, 600, lines = 1) }
                } }
                Spacer(Modifier.height(10.dp)); Second(t("Back", "Zurück")) { adding = false }
            } else {
                Words(if (k == null) t("Drag the buttons where you want them", "Zieh die Tasten dorthin, wo du sie willst") else Keys.name(k.act), 15.sp, 600, center = true)
                Spacer(Modifier.height(12.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (k != null) { Second(t("Smaller", "Kleiner")) { change(k.copy(size = (k.size - .15f).coerceAtLeast(.6f))) }; Second(t("Bigger", "Größer")) { change(k.copy(size = (k.size + .15f).coerceAtMost(2f))) }; Round("trash", t("Remove", "Entfernen")) { change(null) } }
                    else { Second(t("Add a key", "Taste dazu"), "plus") { adding = true }; Second(t("Reset", "Zurücksetzen")) { touch.set(l.copy(knobs = Layout.usual)) } }
                }
                Spacer(Modifier.height(10.dp)); Main(t("Done", "Fertig"), "checkmark") { touch.arrange(false) }
            }
        }
    }
    companion object { fun prefs(a: Activity) = a.getSharedPreferences("windows", Activity.MODE_PRIVATE) }
}
