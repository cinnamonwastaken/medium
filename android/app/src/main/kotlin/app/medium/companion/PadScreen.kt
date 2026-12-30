package app.medium.companion

import android.app.Activity
import android.content.Context
import android.content.pm.ActivityInfo
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.VibratorManager
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import kotlin.math.abs
import kotlin.math.hypot

/** Where everything lies, in pixels. The thumbs rest at the lower corners; `left`/`right` keep clear of the camera and round edges. */
class PadPlan(val w: Float, val h: Float, left: Float, right: Float, val dp: Float, over: Boolean = false) {
    private val k = (h / dp / 412f).coerceIn(0.72f, 1.15f) * dp
    val stick = 66 * k; val button = 31 * k; val cross = 27 * k; private val spread = 50 * k
    val ls = Offset(left + 128 * k, h * 0.6f); val abxy = Offset(w - right - 128 * k, h * 0.57f)
    val pad = Offset(left + 300 * k, h * 0.755f); val rs = Offset(w - right - 300 * k, h * 0.74f)
    private val small = (if (over) 18 else 21) * k
    /** Over a game the middle stays free: the small keys go to the upper edge. */
    private val mid = if (over) 20 * dp + 26 * k else h * 0.3f
    val guide = Offset(w / 2, mid)
    data class Key(val bit: Int, val at: Offset, val r: Float, val name: String, val icon: String? = null)
    val keys = listOf(
        Key(Btn.Y, abxy + Offset(0f, -spread), button, "Y"), Key(Btn.A, abxy + Offset(0f, spread), button, "A"), Key(Btn.X, abxy + Offset(-spread, 0f), button, "X"), Key(Btn.B, abxy + Offset(spread, 0f), button, "B"),
        Key(Btn.UP, pad + Offset(0f, -cross * 1.5f), cross, "", "up"), Key(Btn.DOWN, pad + Offset(0f, cross * 1.5f), cross, "", "down"), Key(Btn.LEFT, pad + Offset(-cross * 1.5f, 0f), cross, "", "left"), Key(Btn.RIGHT, pad + Offset(cross * 1.5f, 0f), cross, "", "right"),
        Key(Btn.BACK, Offset(w / 2 - (if (over) 60 else 74) * k, mid), small, "", "macwindow.on.rectangle"), Key(Btn.GUIDE, guide, small * 1.2f, "", "house"), Key(Btn.START, Offset(w / 2 + (if (over) 60 else 74) * k, mid), small, "", "line.3.horizontal"))
    data class Bar(val bit: Int, val box: Rect, val name: String)
    private val top = 20 * dp; private val bw = 104 * k; private val bh = 52 * k; private val gap = 12 * k
    val LT = 1 shl 20; val RT = 1 shl 21
    val bars = listOf(Bar(LT, Rect(left + 18 * k, top, left + 18 * k + bw, top + bh), "LT"), Bar(Btn.LB, Rect(left + 18 * k + bw + gap, top, left + 18 * k + 2 * bw + gap, top + bh), "LB"),
        Bar(Btn.RB, Rect(w - right - 18 * k - 2 * bw - gap, top, w - right - 18 * k - bw - gap, top + bh), "RB"), Bar(RT, Rect(w - right - 18 * k - bw, top, w - right - 18 * k, top + bh), "RT"))

    /** What a finger at `p` presses: the nearest key within reach, or two directions of the cross at a slant. 0 = nothing. */
    fun hit(p: Offset): Int {
        bars.firstOrNull { it.box.inflate(gap / 2).contains(p) }?.let { return it.bit }
        val d = p - pad
        if (hypot(d.x, d.y) in cross * 0.4f..cross * 3f) {
            var b = 0
            if (abs(d.x) > abs(d.y) * 0.45f) b = b or if (d.x < 0) Btn.LEFT else Btn.RIGHT
            if (abs(d.y) > abs(d.x) * 0.45f) b = b or if (d.y < 0) Btn.UP else Btn.DOWN
            return b
        }
        return keys.filter { it.icon == null || it.bit and 0xF == 0 }.map { it to (p - it.at).getDistance() }.filter { (k, far) -> far < k.r * 1.45f }.minByOrNull { (k, far) -> far / k.r }?.first?.bit ?: 0
    }
    /** Within reach of a stick, but not on it. */
    fun beside(p: Offset) = hit(p) == 0 && stickAt(p) != 0 && (p - ls).getDistance() > stick && (p - rs).getDistance() > stick
    /** -1 the left stick's side, 1 the right one's, 0 neither. */
    fun stickAt(p: Offset): Int = when { (p - ls).getDistance() < stick * 1.75f -> -1; (p - rs).getDistance() < stick * 1.45f -> 1; else -> 0 }
}

/** What all fingers together do. */
class Fingers {
    private class Finger(val stick: Int, val from: Offset, var at: Offset, val since: Long, var moved: Boolean = false)
    private val held = mutableMapOf<PointerId, Finger>()
    private var click = 0
    private val later = Handler(Looper.getMainLooper())
    var state by mutableStateOf(PadState()); private set
    var pressed by mutableIntStateOf(0); private set
    var left by mutableStateOf<Pair<Offset, Offset>?>(null); private set
    var right by mutableStateOf<Pair<Offset, Offset>?>(null); private set

    fun down(id: PointerId, p: Offset, plan: PadPlan, now: Long): Boolean {
        val hit = plan.hit(p)
        val s = if (hit == 0) plan.stickAt(p) else 0
        if (hit == 0 && s == 0) return false
        // The stick appears under the thumb, wherever it comes down.
        if (s == 0 || held.values.none { it.stick == s }) held[id] = Finger(s, p, p, now)
        renew(plan); return true
    }
    fun move(id: PointerId, p: Offset, plan: PadPlan) { val f = held[id] ?: return; f.at = p; if ((p - f.from).getDistance() > plan.stick * 0.16f) f.moved = true; renew(plan) }
    /** A short tap on a stick presses it. */
    fun up(id: PointerId, plan: PadPlan, now: Long, presses: Boolean = true) {
        val f = held.remove(id) ?: return
        if (presses && f.stick != 0 && !f.moved && now - f.since < 230) { val b = if (f.stick < 0) Btn.LS else Btn.RS; click = click or b; later.postDelayed({ click = click and b.inv(); renew(plan) }, 110) }
        renew(plan)
    }
    fun has(id: PointerId) = id in held
    fun still(id: PointerId, now: Long) = held[id]?.let { !it.moved && now - it.since < 330 } == true
    fun clear() { held.clear(); click = 0; pressed = 0; left = null; right = null; state = PadState() }

    private fun renew(plan: PadPlan) {
        var b = click
        for (f in held.values) if (f.stick == 0) b = b or plan.hit(f.at)
        fun stick(side: Int): Pair<Offset, Offset>? = held.values.firstOrNull { it.stick == side }?.let { f ->
            val v = (f.at - f.from) / plan.stick; val n = v.getDistance()
            val fixed = if (n < 0.06f) Offset.Zero else v / n * ((n - 0.06f) / 0.86f).coerceAtMost(1f)
            f.from to fixed
        }
        left = stick(-1); right = stick(1); pressed = b
        val l = left?.second ?: Offset.Zero; val r = right?.second ?: Offset.Zero
        state = PadState(b and 0xFFFF, if (b and plan.LT != 0) 255 else 0, if (b and plan.RT != 0) 255 else 0, l.x, -l.y, r.x, -r.y)
    }
}

/** The controller, over the whole screen and always sideways. */
@Composable fun PadScreen() {
    val activity = LocalActivity.current ?: return
    val fingers = remember { Fingers() }; val feel = remember { Feel(activity) }
    val overBluetooth = Hid.connected != null
    DisposableEffect(Unit) {
        val bars = WindowCompat.getInsetsController(activity.window, activity.window.decorView); val before = activity.requestedOrientation
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE; bars.hide(WindowInsetsCompat.Type.systemBars())
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        Link.Pad.battery = activity.getSystemService(BatteryManager::class.java).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY).takeIf { it in 0..100 } ?: 255
        Link.Pad.rumble = feel::rumble
        onDispose {
            Link.Pad.rumble = null; feel.rumble(0, 0)
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON); bars.show(WindowInsetsCompat.Type.systemBars()); activity.requestedOrientation = before
        }
    }
    // It starts again after a call or a look at another app, and nothing stays pressed.
    androidx.lifecycle.compose.LifecycleStartEffect(Unit) { Link.Pad.start(); onStopOrDispose { fingers.clear(); RealPad.clear(); Hid.send(PadState()); Link.Pad.stop(); feel.rumble(0, 0) } }
    var leaving by remember { mutableStateOf(false) }
    BackHandler { if (leaving) Nav.playing = false else { leaving = true; Shelf.note = t("Go back again to leave the controller.", "Noch einmal zurück, um den Controller zu verlassen.") } }
    LaunchedEffect(leaving) { if (leaving) { kotlinx.coroutines.delay(3000); leaving = false } }
    LaunchedEffect(Unit) { snapshotFlow { fingers.state }.collect { s -> RealPad.touch = s; RealPad.send() } }
    LaunchedEffect(Unit) { var last = 0; snapshotFlow { fingers.pressed }.collect { p -> if (p and last.inv() != 0) feel.tick(); last = p } }

    val cut = WindowInsets.displayCutout.asPaddingValues(); val dir = LocalLayoutDirection.current; val density = LocalDensity.current
    val side = with(density) { maxOf(cut.calculateLeftPadding(dir), cut.calculateRightPadding(dir), 14.dp).toPx() }
    val text = rememberTextMeasurer()
    BoxWithConstraints(Modifier.fillMaxSize().background(Color(0xFF0C0D11))) {
        Backdrop(); Box(Modifier.fillMaxSize().background(Color.Black.copy(0.3f)))
        val w = constraints.maxWidth.toFloat(); val h = constraints.maxHeight.toFloat()
        if (w > h) {
            val plan = remember(w, h, side) { PadPlan(w, h, side, side, density.density) }
            Canvas(Modifier.fillMaxSize().systemGestureExclusion().pointerInput(plan) {
                awaitPointerEventScope { while (true) for (c in awaitPointerEvent().changes) when {
                    c.changedToDown() -> if (fingers.down(c.id, c.position, plan, c.uptimeMillis)) c.consume()
                    // Also when Android takes the touch away, for the notifications for example.
                    !c.pressed && c.previousPressed -> fingers.up(c.id, plan, c.uptimeMillis)
                    c.pressed -> { fingers.move(c.id, c.position, plan) }
                } }
            }) {
                fun label(s: String, at: Offset, size: Float, on: Boolean) { val m = text.measure(s, type((size / density.density / density.fontScale).sp, 600, if (on) Color.Black else Color.White)); drawText(m, topLeft = at - Offset(m.size.width / 2f, m.size.height / 2f)) }
                for (b in plan.bars) { val on = fingers.pressed and b.bit != 0; drawRoundRect(if (on) Color.White else Color.White.copy(0.12f), b.box.topLeft, b.box.size, CornerRadius(b.box.height / 2)); label(b.name, b.box.center, b.box.height * 0.34f, on) }
                for (k in plan.keys) {
                    val on = fingers.pressed and k.bit != 0; val ink = if (on) Color.Black else Color.White
                    drawCircle(if (on) Color.White else Color.White.copy(0.12f), k.r, k.at)
                    if (k.name.isNotEmpty()) label(k.name, k.at, k.r * 0.86f, on) else sign(k.icon!!, k.at, k.r * 0.95f, ink)
                }
                for ((home, now, click) in listOf(Triple(plan.ls, fingers.left, Btn.LS), Triple(plan.rs, fingers.right, Btn.RS))) {
                    val c = now?.first ?: home; val r = if (click == Btn.LS) plan.stick else plan.stick * 0.86f
                    drawCircle(Color.White.copy(0.07f), r, c)
                    drawCircle(if (fingers.pressed and click != 0) Color.White else Color.White.copy(if (now != null) 0.42f else 0.22f), r * 0.5f, c + (now?.second ?: Offset.Zero) * r * 0.62f)
                }
            }
        } else Words(t("Turn your device sideways.", "Dreh dein Gerät quer."), 20.sp, 600, modifier = Modifier.align(Alignment.Center))
            Row(Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 20.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                val lost = !overBluetooth && Link.state != Link.State.Connected
                if (lost) Words(t("Connection lost, trying again …", "Verbindung weg, versuche es wieder …"), 14.sp, 500)
                Round("xmark", t("Leave controller", "Controller verlassen"), 40.dp) { Nav.playing = false }
            }
    }
}

private val signs = mutableMapOf<String, androidx.compose.ui.graphics.Path>()
private fun DrawScope.sign(name: String, at: Offset, size: Float, ink: Color) {
    if (name in listOf("up", "down", "left", "right")) {
        // A plain triangle, pointing its way.
        val r = size * 0.42f; val (x, y) = when (name) { "up" -> 0f to -1f; "down" -> 0f to 1f; "left" -> -1f to 0f; else -> 1f to 0f }
        drawPath(androidx.compose.ui.graphics.Path().apply { moveTo(at.x + x * r, at.y + y * r); lineTo(at.x - x * r * 0.55f - y * r, at.y - y * r * 0.55f + x * r); lineTo(at.x - x * r * 0.55f + y * r, at.y - y * r * 0.55f - x * r); close() }, ink); return
    }
    val p = signs.getOrPut(name) { iconShape(name) }
    withTransform({ translate(at.x - size / 2, at.y - size / 2); scale(size / 256, size / 256, Offset.Zero) }) { drawPath(p, ink) }
}

/** Ticks of the buttons and the shaking a game asks for. */
class Feel(c: Context) {
    private val motor = c.getSystemService(VibratorManager::class.java).defaultVibrator
    @Volatile private var shaking = false
    private val tick = if (motor.areAllPrimitivesSupported(VibrationEffect.Composition.PRIMITIVE_CLICK)) VibrationEffect.startComposition().addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.45f).compose() else VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK)
    fun tick() { if (Keep.buzz && !shaking) motor.vibrate(tick) }
    /** The heavy motor counts more, as on a real controller. */
    fun rumble(l: Int, r: Int) {
        val v = maxOf(l, (r * 0.6f).toInt()) * 255 / 65535
        if (v == 0) { if (shaking) motor.cancel(); shaking = false; return }
        shaking = true
        motor.vibrate(if (motor.hasAmplitudeControl()) VibrationEffect.createWaveform(longArrayOf(400, 400), intArrayOf(v, v), 0) else VibrationEffect.createWaveform(longArrayOf((v / 8L).coerceAtLeast(6), (32 - v / 8L).coerceAtLeast(1)), intArrayOf(-1, 0), 0))
    }
}

/** A real controller plugged into or paired with the phone. */
object RealPad {
    private var state = PadState()
    /** What the fingers on the screen hold: both count, whichever moved last. */
    var touch = PadState()
    /** The directions the cross last gave as an axis; many controllers give them as keys instead, and those stay. */
    private var cross = 0
    fun clear() { state = PadState(); touch = PadState(); cross = 0; full = 0 }
    /** Triggers that are plain buttons on this controller (1: left, 2: right). Those with an axis send the button as well, which would jump to full. */
    private var full = 0
    private fun has(d: InputDevice?, vararg axes: Int) = d != null && axes.any { d.getMotionRange(it) != null }
    private val keys = mapOf(KeyEvent.KEYCODE_BUTTON_A to Btn.A, KeyEvent.KEYCODE_BUTTON_B to Btn.B, KeyEvent.KEYCODE_BUTTON_X to Btn.X, KeyEvent.KEYCODE_BUTTON_Y to Btn.Y, KeyEvent.KEYCODE_BUTTON_L1 to Btn.LB, KeyEvent.KEYCODE_BUTTON_R1 to Btn.RB,
        KeyEvent.KEYCODE_BUTTON_THUMBL to Btn.LS, KeyEvent.KEYCODE_BUTTON_THUMBR to Btn.RS, KeyEvent.KEYCODE_BUTTON_START to Btn.START, KeyEvent.KEYCODE_BUTTON_SELECT to Btn.BACK, KeyEvent.KEYCODE_BUTTON_MODE to Btn.GUIDE,
        KeyEvent.KEYCODE_DPAD_UP to Btn.UP, KeyEvent.KEYCODE_DPAD_DOWN to Btn.DOWN, KeyEvent.KEYCODE_DPAD_LEFT to Btn.LEFT, KeyEvent.KEYCODE_DPAD_RIGHT to Btn.RIGHT)
    private fun with(s: PadState) = if (state == PadState()) s else PadState(s.buttons or state.buttons, maxOf(s.lt, state.lt), maxOf(s.rt, state.rt), s.lx + state.lx, s.ly + state.ly, s.rx + state.rx, s.ry + state.ry)
    /** In a Windows game on this phone the controller belongs to that game. */
    var to: ((PadState) -> Unit)? = null
    fun send() { val all = with(touch); val game = to; if (game != null) game(all) else if (Hid.connected != null) Hid.send(all) else Link.Pad.set(all) }
    fun key(e: KeyEvent): Boolean {
        val side = when (e.keyCode) { KeyEvent.KEYCODE_BUTTON_L2 -> 1; KeyEvent.KEYCODE_BUTTON_R2 -> 2; else -> 0 }
        val b = keys[e.keyCode] ?: if (side == 0) return false else 0
        if (e.source and InputDevice.SOURCE_GAMEPAD != InputDevice.SOURCE_GAMEPAD && e.source and InputDevice.SOURCE_DPAD != InputDevice.SOURCE_DPAD) return false
        if (side != 0) {
            if (has(e.device, if (side == 1) MotionEvent.AXIS_LTRIGGER else MotionEvent.AXIS_RTRIGGER, if (side == 1) MotionEvent.AXIS_BRAKE else MotionEvent.AXIS_GAS)) return true
            full = if (e.action == KeyEvent.ACTION_DOWN) full or side else full and side.inv(); val v = if (full and side != 0) 255 else 0
            state = if (side == 1) state.copy(lt = v) else state.copy(rt = v); send(); return true
        }
        state = state.copy(buttons = if (e.action == KeyEvent.ACTION_DOWN) state.buttons or b else state.buttons and b.inv()); send(); return true
    }
    fun move(e: MotionEvent): Boolean {
        if (e.source and InputDevice.SOURCE_JOYSTICK != InputDevice.SOURCE_JOYSTICK) return false
        fun a(x: Int) = e.getAxisValue(x).let { if (abs(it) < 0.08f) 0f else it }
        val hat = (if (a(MotionEvent.AXIS_HAT_X) < -.5f) Btn.LEFT else if (a(MotionEvent.AXIS_HAT_X) > .5f) Btn.RIGHT else 0) or (if (a(MotionEvent.AXIS_HAT_Y) < -.5f) Btn.UP else if (a(MotionEvent.AXIS_HAT_Y) > .5f) Btn.DOWN else 0)
        fun trigger(x: Int, y: Int) = (maxOf(a(x), a(y)).coerceIn(0f, 1f) * 255).toInt()
        // A few controllers have the right stick on the other pair of axes.
        val other = !has(e.device, MotionEvent.AXIS_Z) && has(e.device, MotionEvent.AXIS_RX)
        val buttons = if (hat == cross) state.buttons else state.buttons and cross.inv() or hat; cross = hat
        state = state.copy(buttons = buttons, lt = if (full and 1 != 0) 255 else trigger(MotionEvent.AXIS_LTRIGGER, MotionEvent.AXIS_BRAKE), rt = if (full and 2 != 0) 255 else trigger(MotionEvent.AXIS_RTRIGGER, MotionEvent.AXIS_GAS),
            lx = a(MotionEvent.AXIS_X), ly = -a(MotionEvent.AXIS_Y), rx = a(if (other) MotionEvent.AXIS_RX else MotionEvent.AXIS_Z), ry = -a(if (other) MotionEvent.AXIS_RY else MotionEvent.AXIS_RZ)); send(); return true
    }
}
