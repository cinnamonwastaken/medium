package app.medium.companion

import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.collectLatest
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.exp
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.sqrt

// Small animations and the two hidden things. Everything moves in layers or while drawing, and stops when it is done.
// With Android's "remove animations" Compose ends every animation at once; only the frame loop of the disc asks `still`.

// MARK: What can be told without a screen

/** A shake: three hard jolts within a second. A single bump or a drop is none. Times in milliseconds. */
class Shake {
    private val jolts = ArrayList<Long>(); private var quiet = 0L
    fun take(x: Float, y: Float, z: Float, at: Long): Boolean {
        if (at < quiet || sqrt(x * x + y * y + z * z) / 9.81f < 2.2f) return false
        if (jolts.isNotEmpty() && at - jolts.last() < 100) return false
        jolts.removeAll { at - it > 900 }; jolts += at
        if (jolts.size < 3) return false
        jolts.clear(); quiet = at + 1500; return true
    }
}

/** Quick taps in a row: true on the seventh, then it counts anew. */
class Taps(private val need: Int = 7, private val gap: Long = 700) {
    private var n = 0; private var last = 0L
    fun tap(at: Long): Boolean {
        n = if (n > 0 && at - last <= gap) n + 1 else 1; last = at
        if (n < need) return false
        n = 0; return true
    }
}

/** How a flung disc turns. Speeds in degrees a second. */
object Spin {
    const val Most = 9000f
    /** After `dt` seconds left alone: it slows down and in the end stands. */
    fun coast(v: Float, dt: Float): Float { val n = v * exp(-dt / 3.5f) - sign(v) * 20f * dt; return if (n * v <= 0 || abs(n) < 8f) 0f else n }
    /** A push in the direction it was already turning adds to that; any other one replaces it. */
    fun released(before: Float, push: Float) = (if (before * push > 0) before + push else push).coerceIn(-Most, Most)
    /** The finger's speed from where it was lately: (milliseconds, degrees turned in all). A finger that rested gives no push. */
    fun push(path: List<Pair<Long, Float>>, now: Long): Float {
        val late = path.filter { now - it.first <= 90 }
        if (late.size < 2) return 0f
        val ms = late.last().first - late.first().first
        return if (ms <= 0) 0f else (late.last().second - late.first().second) * 1000f / ms
    }
    fun perMinute(v: Float) = abs(v) / 6f
    fun times(v: Float): String? = perMinute(v).let { when { it >= 1200 -> "52x"; it >= 500 -> "16x"; it >= 200 -> "4x"; it >= 60 -> "1x"; else -> null } }
    /** The shorter way from one angle to another. */
    fun step(from: Float, to: Float) = ((to - from) % 360f + 540f) % 360f - 180f
}

// MARK: Small animations

/** The settings' gear turns a sixth as it opens them. */
@Composable fun Gear(ground: Color, act: () -> Unit) {
    var opened by remember { mutableIntStateOf(0) }; val turn = remember { Animatable(0f) }
    LaunchedEffect(opened) { if (opened > 0) { turn.snapTo(0f); turn.animateTo(60f, tween(260, easing = FastOutSlowInEasing)) } }
    // Back to where it stood while the page lies over it.
    LaunchedEffect(Nav.settings) { if (!Nav.settings) turn.snapTo(0f) }
    Turned("gearshape", t("Settings", "Einstellungen"), 46.dp, ground, { turn.value }) { opened++; act() }
}

/** A round button whose icon can turn without the button being built anew. */
@Composable fun Turned(icon: String, label: String, size: Dp, ground: Color, angle: () -> Float, act: () -> Unit) =
    Box(Modifier.tap(label, act = act).size(size).clip(CircleShape).background(ground), Alignment.Center) { Icon(icon, size * 0.44f, modifier = Modifier.graphicsLayer { rotationZ = angle() }) }

/** A changed number leaves upwards, then the new one comes from below. */
@Composable fun Rolling(text: String, size: TextUnit, weight: Int = 400, color: Color = Color.White, modifier: Modifier = Modifier) {
    var shown by remember { mutableStateOf(text) }; val y = remember { Animatable(0f) }
    LaunchedEffect(text) {
        if (text != shown) { y.animateTo(-1f, tween(90)); shown = text; y.snapTo(1f) }
        y.animateTo(0f, tween(130))
    }
    Box(modifier.clipToBounds()) { Words(shown, size, weight, color, Modifier.graphicsLayer { translationY = y.value * this.size.height * 0.7f; alpha = 1f - abs(y.value) }, 1) }
}

/** An icon on an empty page arrives with one slow sway. */
@Composable fun Modifier.sway(): Modifier {
    val a = remember { Animatable(0f) }
    LaunchedEffect(Unit) { a.animateTo(1f, tween(1500, easing = LinearEasing)) }
    return graphicsLayer { alpha = (a.value * 4f).coerceAtMost(1f); rotationZ = (sin(a.value * 3f * PI) * (1f - a.value) * 11f).toFloat() }
}

/** A download is there: the ring closes from where it was and turns into a tick. */
@Composable fun Arrived(from: Float, size: Dp = 40.dp) {
    val a = remember { Animatable(0f) }
    LaunchedEffect(Unit) { a.animateTo(1f, tween(650, easing = LinearEasing)) }
    Canvas(Modifier.size(size).clearAndSetSemantics { contentDescription = t("Done", "Fertig") }) {
        val w = this.size.width; val line = Stroke(2.dp.toPx(), cap = StrokeCap.Round)
        val closed = (a.value / 0.5f).coerceAtMost(1f); val ticked = ((a.value - 0.5f) / 0.5f).coerceIn(0f, 1f)
        drawCircle(Color.White.copy(0.15f), w * 0.4f, style = line)
        drawArc(Color.White, -90f, 360f * (from + (1f - from) * closed), false, Offset(w * 0.1f, w * 0.1f), this.size * 0.8f, style = line)
        if (ticked > 0f) {
            val tick = Path().apply { moveTo(w * 0.34f, w * 0.52f); lineTo(w * 0.45f, w * 0.63f); lineTo(w * 0.67f, w * 0.39f) }
            val m = PathMeasure().apply { setPath(tick, false) }; val part = Path()
            m.getSegment(0f, m.length * ticked, part, true); drawPath(part, Color.White, style = line)
        }
    }
}

// MARK: Shake to roll

/** Listens to the accelerometer only while `on` says so. No permission needed. */
@Composable fun OnShake(on: () -> Boolean, act: () -> Unit) {
    val wanted by rememberUpdatedState(on); val now by rememberUpdatedState(act)
    LaunchedEffect(Unit) {
        // Watched beside the screen, so that nothing is built anew for it.
        snapshotFlow { wanted() }.collectLatest { yes ->
            val sensors = if (yes) App.now.getSystemService(SensorManager::class.java) else null
            val sensor = sensors?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return@collectLatest
            val shake = Shake()
            val ear = object : SensorEventListener {
                override fun onSensorChanged(e: SensorEvent) { if (shake.take(e.values[0], e.values[1], e.values[2], e.timestamp / 1_000_000)) now() }
                override fun onAccuracyChanged(s: Sensor?, a: Int) {}
            }
            sensors.registerListener(ear, sensor, SensorManager.SENSOR_DELAY_GAME)
            try { awaitCancellation() } finally { sensors.unregisterListener(ear) }
        }
    }
}

// MARK: The blank disc

/** Medium's own disc, large on dark: flung with a finger it spins on; fast enough, it leaves. Back or a tap beside it ends it. */
@Composable fun DiscEgg() {
    var angle by remember { mutableFloatStateOf(0f) }
    var speed by remember { mutableFloatStateOf(0f) }
    var spinning by remember { mutableStateOf(false) }
    var gone by remember { mutableStateOf(false) }
    // What stands below changes far less often than the disc moves.
    var shown by remember { mutableIntStateOf(0) }; var times by remember { mutableStateOf<String?>(null) }
    val come = remember { Animatable(0f) }; val leave = remember { Animatable(0f) }
    fun tell() { shown = (Spin.perMinute(speed) / 10).toInt() * 10; times = Spin.times(speed) }
    fun close() { Nav.disc = false }
    BackHandler { close() }
    LaunchedEffect(Unit) { come.animateTo(1f, tween(380, easing = FastOutSlowInEasing)) }
    LaunchedEffect(spinning) {
        if (!spinning) return@LaunchedEffect
        var was = withFrameNanos { it }; var said = 0L
        while (speed != 0f) withFrameNanos { now ->
            val dt = ((now - was) / 1e9f).coerceAtMost(0.05f); was = now
            angle = (angle + speed * dt) % 360f; speed = Spin.coast(speed, dt)
            if (now - said > 100_000_000 || speed == 0f) { said = now; tell() }
        }
        spinning = false
    }
    LaunchedEffect(gone) { if (gone) { kotlinx.coroutines.delay(350); leave.animateTo(1f, tween(600, easing = FastOutSlowInEasing)); close() } }
    BoxWithConstraints(Modifier.fillMaxSize().graphicsLayer { alpha = come.value }.background(Color(0xF708090C)).pointerInput(Unit) { detectTapGestures { close() } }, Alignment.Center) {
        val size = minOf(maxWidth * 0.82f, maxHeight * 0.6f, 440.dp); val across = constraints.maxWidth
        val name = t("Medium's disc. Fling it.", "Die Disc von Medium. Schubs sie an.")
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            // The finger is measured on the part that stands still.
            Box(Modifier.size(size).graphicsLayer { val s = 0.6f + 0.4f * come.value; scaleX = s; scaleY = s; translationX = leave.value * (across + size.toPx()) / 2 }
                .clearAndSetSemantics { contentDescription = name }.pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(); down.consume()
                        if (gone) return@awaitEachGesture
                        val middle = Offset(this.size.width / 2f, this.size.height / 2f)
                        fun at(p: Offset) = (atan2(p.y - middle.y, p.x - middle.x) * 180 / PI).toFloat()
                        // The finger holds it; what it did before counts if the push goes the same way.
                        val before = speed; speed = 0f; tell()
                        var last = at(down.position); var turned = 0f; var up = down.uptimeMillis
                        val path = ArrayList<Pair<Long, Float>>().apply { add(up to 0f) }
                        while (true) {
                            val c = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                            c.consume(); up = c.uptimeMillis
                            if (!c.pressed) break
                            val a = at(c.position); val d = Spin.step(last, a); last = a; turned += d; angle = (angle + d) % 360f
                            path += up to turned; if (path.size > 24) path.removeAt(0)
                        }
                        if (!still) {
                            speed = Spin.released(before, Spin.push(path, up)); tell()
                            if (speed != 0f) spinning = true
                            if (Spin.times(speed) == "52x") gone = true
                        }
                    }
                }) { Blank(size) { angle } }
            Spacer(Modifier.height(36.dp))
            Words(if (shown > 0) t("$shown rpm", "$shown U/min") + (times?.let { " · $it" } ?: "") else " ", 14.sp, color = Quiet)
        }
    }
}

/** No game's art: silver with a faint fan that shows the turning, and the light that lies still. */
@Composable private fun Blank(size: Dp, angle: () -> Float) = Box(Modifier.size(size)) {
    Canvas(Modifier.fillMaxSize().graphicsLayer { rotationZ = angle() }) {
        val r = this.size.width / 2; val c = Offset(r, r)
        val fan = Brush.sweepGradient(listOf(Color(0xFF9A9EA8), Color(0xFFD5D8DF), Color(0xFF8D919B), Color(0xFFB9BDC6), Color(0xFF787C86), Color(0xFFC8CBD3), Color(0xFF9A9EA8)), c)
        drawCircle(fan, r * 0.575f, c, style = Stroke(r * 0.85f))
    }
    Canvas(Modifier.fillMaxSize()) {
        val r = this.size.width / 2; val c = Offset(r, r)
        drawCircle(Brush.sweepGradient(listOf(0f, .5f, 0f, 0f, .32f, 0f, 0f, .5f, 0f, 0f, .32f, 0f, 0f).map { Color.White.copy(it * 0.55f) }, c), r * 0.575f, c, style = Stroke(r * 0.85f))
        drawCircle(Color.White.copy(0.35f), r - 1f, c, style = Stroke(2f))
        drawCircle(Color.Black.copy(0.22f), r * 0.215f, c, style = Stroke(r * 0.11f)); drawCircle(Color.White.copy(0.35f), r * 0.27f, c, style = Stroke(1.5f))
        drawCircle(Color.White.copy(0.45f), r * 0.155f, c, style = Stroke(2f))
    }
}

/** Not to be seen in a recording (Reports.kt). Texts and pictures are covered by themselves; this is for what Medium draws by hand. */
fun androidx.compose.ui.semantics.SemanticsPropertyReceiver.covered() { this[io.sentry.android.replay.SentryReplayModifiers.SentryPrivacy] = "mask" }
