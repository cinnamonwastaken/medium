package app.medium.companion

import android.content.Context
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.os.SystemClock
import android.text.InputType
import android.view.InputDevice
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.input.pointer.PointerId
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.hypot
import kotlin.math.roundToInt

/** Where the fingers' work goes: Windows' mouse and keyboard. */
interface GameInput {
    fun mouse(flags: Int, x: Int, y: Int, wheel: Int)
    fun key(code: Int, down: Boolean)
    /** A game that turns with the mouse holds the pointer in place; a tap is then a click and no place on the screen. */
    fun held(): Boolean
    /** The state of the controller on the screen. */
    fun pad(s: PadState) {}
    /** The pointer Windows shows right now, null while a game hides it. Android draws one only for a real mouse. */
    fun pointer(): Pointer? = null
    /** Windows' screen in its own pixels. */
    fun screen(): Pair<Int, Int> = 1280 to 720
    /** When (ns) and where a program last put the pointer itself. */
    fun put(): Triple<Long, Int, Int> = Triple(0L, 0, 0)
    /** Whether the game finds a controller. */
    fun plugged(on: Boolean) {}
}

/** A picture and the spot in it that points; without a picture the plain arrow. */
class Pointer(val picture: android.graphics.Bitmap?, val x: Int, val y: Int)

object Mouse {
    const val MOVE = 0x1; const val LEFT_DOWN = 0x2; const val LEFT_UP = 0x4; const val RIGHT_DOWN = 0x8; const val RIGHT_UP = 0x10; const val MIDDLE_DOWN = 0x20; const val MIDDLE_UP = 0x40; const val WHEEL = 0x800; const val AT = 0x8000
    fun button(n: Int, down: Boolean) = when (n) { 1 -> if (down) LEFT_DOWN else LEFT_UP; 2 -> if (down) RIGHT_DOWN else RIGHT_UP; else -> if (down) MIDDLE_DOWN else MIDDLE_UP }
}

/** One button: what it does and where its middle lies, as a share of the screen. `act`: a key code of Android, or -1 -2 -3 for the mouse buttons, -4 -5 for the wheel. */
data class Knob(val act: Int, val x: Float, val y: Float, val size: Float = 1f)

enum class Walk { Wasd, Arrows, Finger, Pad }

/** The buttons of one game. */
data class Layout(val walk: Walk = Walk.Pad, val look: Float = 1.4f, val run: Boolean = true, val shown: Boolean = true, val knobs: List<Knob> = usual, val glide: Boolean = false) {
    fun json(): JSONObject = JSONObject().put("walk", walk.name).put("look", look.toDouble()).put("run", run).put("shown", shown).put("glide", glide).put("knobs", JSONArray(knobs.map { JSONArray(listOf(it.act, it.x.toDouble(), it.y.toDouble(), it.size.toDouble())) }))
    companion object {
        /** What most games on a keyboard use. */
        val usual = listOf(Knob(-1, .90f, .74f, 1.4f), Knob(-2, .795f, .83f), Knob(KeyEvent.KEYCODE_SPACE, .71f, .88f), Knob(KeyEvent.KEYCODE_E, .815f, .615f), Knob(KeyEvent.KEYCODE_R, .90f, .485f),
            Knob(KeyEvent.KEYCODE_F, .955f, .30f, .8f), Knob(KeyEvent.KEYCODE_ENTER, .89f, .13f, .8f), Knob(KeyEvent.KEYCODE_TAB, .825f, .13f, .8f), Knob(KeyEvent.KEYCODE_ESCAPE, .955f, .13f, .8f))
        fun of(o: JSONObject): Layout {
            val d = Layout(); val k = o.optJSONArray("knobs")
            fun Double.sane(low: Float, high: Float, else_: Float) = toFloat().let { if (it.isFinite()) it.coerceIn(low, high) else else_ }
            return Layout(Walk.entries.firstOrNull { it.name == o.optString("walk") } ?: d.walk, o.optDouble("look", 1.4).sane(.3f, 4f, 1.4f), o.optBoolean("run", true), o.optBoolean("shown", true),
                if (k == null) usual else (0 until k.length()).mapNotNull { i -> k.optJSONArray(i)?.let { a -> Knob(a.optInt(0), a.optDouble(1).sane(0f, 1f, .5f), a.optDouble(2).sane(0f, 1f, .5f), a.optDouble(3, 1.0).sane(.6f, 2f, 1f)) } }, o.optBoolean("glide", false))
        }
        fun load(f: File) = runCatching { of(JSONObject(f.readText())) }.getOrDefault(Layout())
    }
}

/** Every key a button can be, in the order the list shows them. */
object Keys {
    val all: List<Int> = listOf(-1, -2, -3, -4, -5, KeyEvent.KEYCODE_SPACE, KeyEvent.KEYCODE_SHIFT_LEFT, KeyEvent.KEYCODE_CTRL_LEFT, KeyEvent.KEYCODE_ALT_LEFT, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_ESCAPE, KeyEvent.KEYCODE_TAB, KeyEvent.KEYCODE_DEL) +
        (KeyEvent.KEYCODE_A..KeyEvent.KEYCODE_Z) + (KeyEvent.KEYCODE_1..KeyEvent.KEYCODE_9) + KeyEvent.KEYCODE_0 + (KeyEvent.KEYCODE_F1..KeyEvent.KEYCODE_F12) + listOf(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT)
    fun name(a: Int): String = when (a) {
        -1 -> t("Click", "Klick"); -2 -> t("Right", "Rechts"); -3 -> t("Middle", "Mitte"); -4 -> t("Wheel up", "Rad hoch"); -5 -> t("Wheel down", "Rad runter")
        KeyEvent.KEYCODE_SPACE -> t("Space", "Leer"); KeyEvent.KEYCODE_SHIFT_LEFT -> "Shift"; KeyEvent.KEYCODE_CTRL_LEFT -> t("Ctrl", "Strg"); KeyEvent.KEYCODE_ALT_LEFT -> "Alt"; KeyEvent.KEYCODE_ENTER -> "Enter"; KeyEvent.KEYCODE_ESCAPE -> "Esc"; KeyEvent.KEYCODE_TAB -> "Tab"; KeyEvent.KEYCODE_DEL -> t("Back", "Rück")
        in KeyEvent.KEYCODE_A..KeyEvent.KEYCODE_Z -> ('A' + (a - KeyEvent.KEYCODE_A)).toString()
        in KeyEvent.KEYCODE_0..KeyEvent.KEYCODE_9 -> ('0' + (a - KeyEvent.KEYCODE_0)).toString()
        in KeyEvent.KEYCODE_F1..KeyEvent.KEYCODE_F12 -> "F${a - KeyEvent.KEYCODE_F1 + 1}"
        KeyEvent.KEYCODE_DPAD_UP -> "↑"; KeyEvent.KEYCODE_DPAD_DOWN -> "↓"; KeyEvent.KEYCODE_DPAD_LEFT -> "←"; KeyEvent.KEYCODE_DPAD_RIGHT -> "→"; else -> "?"
    }
}

/** The keys a stick holds down: eight directions, and Shift once the thumb goes well past the edge. `v` is the way from the middle, 1 = the edge. */
fun walking(vx: Float, vy: Float, l: Layout): Set<Int> {
    val far = hypot(vx, vy); if (far < .3f || l.walk == Walk.Finger || l.walk == Walk.Pad) return emptySet()
    val (up, down, left, right) = if (l.walk == Walk.Arrows) listOf(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT) else listOf(KeyEvent.KEYCODE_W, KeyEvent.KEYCODE_S, KeyEvent.KEYCODE_A, KeyEvent.KEYCODE_D)
    val s = far * .3827f   // sin 22.5°: eight equal slices
    return buildSet { if (vy < -s) add(up); if (vy > s) add(down); if (vx < -s) add(left); if (vx > s) add(right); if (l.run && far > 1.55f) add(KeyEvent.KEYCODE_SHIFT_LEFT) }
}

/**
 * The glass over the game. Left thumb: a stick, wherever it comes down. Anywhere else: swiping moves the mouse, a tap clicks,
 * holding and then moving drags, two fingers scroll or click right. The buttons lie on top and can be moved.
 */
class GameTouch(context: Context, private val to: GameInput, private val file: File, private val scale: () -> Float, private val origin: () -> Pair<Float, Float>) : View(context) {
    var layout by mutableStateOf(Layout.load(file)); private set
    fun set(l: Layout) { if (l == layout) return; release(); layout = l; to.plugged(l.walk == Walk.Pad); keep(); invalidate() }
    private fun keep() { runCatching { file.parentFile?.mkdirs(); file.writeText(layout.json().toString()) } }
    /** Nobody has said yet how this game is played. Stays so until the next start: the question does not vanish under the finger. */
    val fresh = !file.exists()
    fun choose(w: Walk) { set(layout.copy(walk = w)); keep() }

    /** While the buttons are being arranged; the chosen one. */
    var arranging by mutableStateOf(false); private set
    var chosen by mutableStateOf<Int?>(null)
    fun arrange(on: Boolean) { release(); arranging = on; chosen = null; invalidate() }

    /** A keyboard, mouse or controller is in use: the buttons step aside until the next touch. */
    private var aside = false
    fun stepAside() { if (!aside) { aside = true; release(); invalidate() } }

    /** A real controller: the game's own with "Controller", otherwise keys and mouse. */
    private val asKeys = PadKeys(to, { layout }) { x, y -> glide(x, y) }
    private fun real(s: PadState) { if (layout.walk == Walk.Pad) { if (s.buttons != 0) pressed(); to.pad(s) } else asKeys.set(s) }
    /** The first buttons of a controller, pressed or touched: time to see whether the game has one at all. */
    var pressed: () -> Unit = {}
    fun controller(e: KeyEvent): Boolean {
        if (e.keyCode == KeyEvent.KEYCODE_BUTTON_MODE) { if (e.action == KeyEvent.ACTION_UP) menu(); return true }
        return RealPad.key(e).also { if (it) takes() }
    }
    fun controller(e: MotionEvent): Boolean = RealPad.move(e).also { if (it) takes() }
    private fun takes() = stepAside()

    var menu: () -> Unit = {}
    private val dp = resources.displayMetrics.density
    private val feel = Feel(context)
    private val slop = 9 * dp
    private val stickSize = 58 * dp
    private val knobSize = 27 * dp

    private enum class Job { Stick, Knob, Point, Second, Menu }
    private class Finger(val job: Job, val x: Float, val y: Float, val since: Long, val knob: Int = -1) { var nx = x; var ny = y; var moved = false; var drag = false; var hold: Runnable? = null }
    private val fingers = mutableMapOf<Int, Finger>()
    private var walkKeys = emptySet<Int>()
    private var restX = 0f; private var restY = 0f; private var wheel = 0f; private var scrolled = false
    private val later = mutableListOf<Runnable>()

    init { isFocusable = true; isFocusableInTouchMode = true; RealPad.to = ::real; to.plugged(layout.walk == Walk.Pad) }
    // The controller: the same arrangement as on the controller's own page.
    private val pad = Fingers(); private var plan: PadPlan? = null
    /** Fingers that came down next to a stick, within its reach: a short tap there is a click, moving is still the stick. */
    private val beside = mutableMapOf<Int, Offset>()
    private val padded get() = layout.walk == Walk.Pad && layout.shown && !arranging
    private fun pads() { RealPad.touch = pad.state; if (pad.pressed != 0) pressed(); RealPad.send() }
    private fun plan(w: Int, h: Int): PadPlan { val c = rootWindowInsets?.displayCutout; val side = maxOf(c?.safeInsetLeft ?: 0, c?.safeInsetRight ?: 0).toFloat().coerceAtLeast(14 * dp); return PadPlan(w.toFloat(), h.toFloat(), side, side, dp, true) }

    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { plan = plan(w, h); systemGestureExclusionRects = listOf(android.graphics.Rect(0, h / 2, w / 8, h), android.graphics.Rect(w * 7 / 8, h / 2, w, h)) }

    private fun size(k: Knob) = knobSize * k.size
    private fun menuX() = (if (padded) plan?.guide?.x else null) ?: (width * .045f); private fun menuY() = (if (padded) plan?.guide?.y else null) ?: (height * .13f)
    private fun knobAt(x: Float, y: Float): Int = layout.knobs.indices.map { it to layout.knobs[it] }.map { (i, k) -> Triple(i, hypot(x - k.x * width, y - k.y * height), size(k)) }.filter { it.second < it.third * 1.3f }.minByOrNull { it.second / it.third }?.first ?: -1

    override fun onTouchEvent(e: MotionEvent): Boolean {
        if (e.isFromSource(InputDevice.SOURCE_MOUSE)) { stepAside(); return false }
        if (aside) { aside = false; invalidate() }
        val i = e.actionIndex
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> down(e.getPointerId(i), e.getX(i), e.getY(i))
            MotionEvent.ACTION_MOVE -> for (n in 0 until e.pointerCount) move(e.getPointerId(n), e.getX(n), e.getY(n))
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> up(e.getPointerId(i))
            MotionEvent.ACTION_CANCEL -> release()
        }
        invalidate(); return true
    }

    private fun down(id: Int, x: Float, y: Float) {
        val now = SystemClock.uptimeMillis(); val l = layout
        if (hypot(x - menuX(), y - menuY()) < knobSize * 1.3f) { fingers[id] = Finger(Job.Menu, x, y, now); return }
        val pl = plan
        if (padded && pl != null) { val before = pad.pressed; if (pl.beside(Offset(x, y))) beside[id] = Offset(x, y); if (pad.down(PointerId(id.toLong()), Offset(x, y), pl, now)) { if (pad.pressed and before.inv() != 0) feel.tick(); pads(); return } }
        val k = if (l.shown && !padded || arranging) knobAt(x, y) else -1
        if (arranging) { if (k >= 0) { chosen = k; feel.tick(); fingers[id] = Finger(Job.Knob, x, y, now, k) } else chosen = null; return }
        val job = when {
            k >= 0 -> Job.Knob
            l.shown && l.walk != Walk.Finger && !padded && x < width * .42f && y > height * .22f && fingers.values.none { it.job == Job.Stick } -> Job.Stick
            fingers.values.any { it.job == Job.Point } -> Job.Second
            else -> Job.Point
        }
        val f = Finger(job, x, y, now, k); fingers[id] = f
        when (job) {
            Job.Knob -> { feel.tick(); press(l.knobs[k].act, true) }
            Job.Point -> { restX = 0f; restY = 0f
                f.hold = Runnable { if (!f.moved && fingers[id] === f && fingers.values.none { it.job == Job.Second }) { f.drag = true; feel.tick(); if (!to.held() && !glides) at(f.x, f.y); to.mouse(Mouse.LEFT_DOWN, 0, 0, 0) } }.also { postDelayed(it, 380) } }
            Job.Second -> { wheel = 0f; scrolled = false; fingers.values.firstOrNull { it.job == Job.Point }?.let { p -> removeCallbacks(p.hold); p.moved = true } }
            else -> {}
        }
    }

    private fun move(id: Int, x: Float, y: Float) {
        plan?.let { if (pad.has(PointerId(id.toLong()))) { val before = pad.pressed; pad.move(PointerId(id.toLong()), Offset(x, y), it); if (pad.pressed and before.inv() != 0) feel.tick(); pads(); return } }
        val f = fingers[id] ?: return; val dx = x - f.nx; val dy = y - f.ny; if (dx == 0f && dy == 0f) return
        f.nx = x; f.ny = y
        if (arranging) {
            if (f.job == Job.Knob && (f.moved || hypot(x - f.x, y - f.y) > slop)) { f.moved = true; val r = knobSize
                layout = layout.copy(knobs = layout.knobs.mapIndexed { i, k -> if (i == f.knob) k.copy(x = (x / width).coerceIn(r / width, 1 - r / width), y = (y / height).coerceIn(r / height, 1 - r / height)) else k }) }
            return
        }
        val first = !f.moved && hypot(x - f.x, y - f.y) > slop
        if (first) f.moved = true
        when (f.job) {
            Job.Stick -> if (f.moved) walk(walking((x - f.x) / stickSize, (y - f.y) / stickSize, layout))
            // Aiming goes on while a mouse button is held.
            Job.Knob -> if (layout.knobs.getOrNull(f.knob)?.act in -2..-1 && f.moved) turn(dx, dy)
            Job.Point -> when {
                fingers.values.any { it.job == Job.Second } -> scroll(dy)
                f.drag -> if (to.held() || glides) turn(dx, dy) else at(x, y)
                !f.moved -> {}
                layout.walk == Walk.Finger && layout.glide -> { if (first) removeCallbacks(f.hold); turn(dx, dy) }
                // The finger is the mouse: it takes hold where it came down.
                layout.walk == Walk.Finger && !to.held() -> { if (first) { removeCallbacks(f.hold); at(f.x, f.y); to.mouse(Mouse.LEFT_DOWN, 0, 0, 0); f.drag = true }; at(x, y) }
                else -> { if (first) removeCallbacks(f.hold); turn(dx, dy) }
            }
            Job.Second -> scroll(dy)
            Job.Menu -> {}
        }
    }

    private fun up(id: Int) {
        plan?.let { if (pad.has(PointerId(id.toLong()))) { val from = beside.remove(id); val tap = from != null && pad.still(PointerId(id.toLong()), SystemClock.uptimeMillis())
            pad.up(PointerId(id.toLong()), it, SystemClock.uptimeMillis(), !tap); pads(); if (tap && from != null) click(1, from.x, from.y); postDelayed({ pads(); invalidate() }, 130); return } }
        val f = fingers.remove(id) ?: return; f.hold?.let(::removeCallbacks)
        val short = !f.moved && SystemClock.uptimeMillis() - f.since < 330
        if (f.job == Job.Menu) { if (short) { feel.tick(); menu() }; return }
        if (arranging) { if (f.moved) { val l = layout; layout = Layout(); set(l) }; return }
        when (f.job) {
            Job.Stick -> { walk(emptySet()); if (short && !to.held()) click(1, f.x, f.y) }
            Job.Knob -> layout.knobs.getOrNull(f.knob)?.let { k ->
                fun go() { if (fingers.values.none { it.job == Job.Knob && it.knob == f.knob }) press(k.act, false) }
                val left = 50 - (SystemClock.uptimeMillis() - f.since); if (left <= 0) go() else soon(left) { go() }
            }
            Job.Point -> if (f.drag) to.mouse(Mouse.LEFT_UP, 0, 0, 0) else if (short) click(1, f.x, f.y)
            Job.Second -> if (short && !scrolled) click(2, f.x, f.y)
            Job.Menu -> {}
        }
    }

    /** Nothing stays pressed when the game goes to the background or the menu opens. */
    fun release() {
        pad.clear(); beside.clear(); pads(); asKeys.clear()
        for (f in fingers.values) { f.hold?.let(::removeCallbacks); if (f.job == Job.Knob && !arranging) layout.knobs.getOrNull(f.knob)?.let { press(it.act, false) }; if (f.drag) to.mouse(Mouse.LEFT_UP, 0, 0, 0) }
        fingers.clear(); while (later.isNotEmpty()) later.first().let { removeCallbacks(it); it.run() }
        walk(emptySet()); invalidate()
    }

    private fun walk(now: Set<Int>) { for (k in walkKeys - now) to.key(k, false); for (k in now - walkKeys) to.key(k, true); walkKeys = now }
    private fun press(a: Int, down: Boolean) = when { a in -3..-1 -> to.mouse(Mouse.button(-a, down), 0, 0, 0); a == -4 -> if (down) to.mouse(Mouse.WHEEL, 0, 0, 120) else Unit; a == -5 -> if (down) to.mouse(Mouse.WHEEL, 0, 0, -120) else Unit; else -> to.key(a, down) }
    /** Windows' own pixel under a point of the glass. */
    private fun at(x: Float, y: Float) { val (ox, oy) = origin(); val s = scale(); tipX = ((x - ox) / s).coerceAtLeast(0f); tipY = ((y - oy) / s).coerceAtLeast(0f); send() }
    private fun send() = to.mouse(Mouse.MOVE or Mouse.AT, tipX.roundToInt(), tipY.roundToInt(), 0)
    // Where the pointer stands, in Windows' pixels, and when it was last moved from here without a finger on the spot.
    private var tipX = -1f; private var tipY = -1f; private var tipAt = 0L; private var tipPut = 0L
    private val glides get() = layout.walk == Walk.Finger && layout.glide
    private fun turn(dx: Float, dy: Float) { val k = layout.look / scale(); glide(dx * k, dy * k) }
    private fun glide(dx: Float, dy: Float) {
        val p = if (to.held()) null else to.pointer()
        if (p != null) {
            val (w, h) = to.screen(); val (time, x, y) = to.put()
            if (time > tipPut) { tipPut = time; tipX = x.toFloat(); tipY = y.toFloat() }
            if (tipX < 0) { tipX = w / 2f; tipY = h / 2f }
            tipX = (tipX + dx).coerceIn(0f, w - 1f); tipY = (tipY + dy).coerceIn(0f, h - 1f); tipAt = SystemClock.uptimeMillis(); invalidate(); removeCallbacks(fade); postDelayed(fade, Shown + 50)
            // The finger or stick is the mouse: exactly where it is drawn. Otherwise a game may count the way itself.
            if (layout.walk == Walk.Finger) { send(); return }
        }
        restX += dx; restY += dy
        val x = restX.toInt(); val y = restY.toInt(); restX -= x; restY -= y
        if (x != 0 || y != 0) to.mouse(Mouse.MOVE, x, y, 0)
    }
    private fun scroll(dy: Float) { wheel += dy; val step = 26 * dp; while (kotlin.math.abs(wheel) >= step) { val s = if (wheel > 0) 1 else -1; wheel -= s * step; scrolled = true; to.mouse(Mouse.WHEEL, 0, 0, 120 * s) } }
    private fun soon(ms: Long, what: () -> Unit) { val r = object : Runnable { override fun run() { later.remove(this); what() } }; later.add(r); postDelayed(r, ms) }
    /** Games look at the mouse once per frame, so the button stays down for a moment. */
    private fun click(n: Int, x: Float, y: Float) {
        if (!to.held() && !glides) at(x, y)
        soon(12) { to.mouse(Mouse.button(n, true), 0, 0, 0); soon(60) { to.mouse(Mouse.button(n, false), 0, 0, 0) } }
    }

    // The phone's keyboard, for names and the like.
    fun keyboard() { requestFocus(); post { context.getSystemService(InputMethodManager::class.java).showSoftInput(this, 0) } }
    override fun onCheckIsTextEditor() = true
    private val letters by lazy { KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD) }
    override fun onCreateInputConnection(o: EditorInfo): InputConnection {
        o.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS; o.imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_ACTION_DONE
        return object : BaseInputConnection(this, false) {
            override fun commitText(text: CharSequence, at: Int): Boolean { type(text); return true }
            override fun setComposingText(text: CharSequence, at: Int) = true
            override fun deleteSurroundingText(before: Int, after: Int): Boolean { repeat(before.coerceAtMost(40)) { tapKey(KeyEvent.KEYCODE_DEL) }; return true }
            override fun performEditorAction(action: Int): Boolean { tapKey(KeyEvent.KEYCODE_ENTER); return true }
            override fun sendKeyEvent(e: KeyEvent): Boolean { if (e.action != KeyEvent.ACTION_MULTIPLE) to.key(e.keyCode, e.action == KeyEvent.ACTION_DOWN); return true }
        }
    }
    private fun tapKey(k: Int) { to.key(k, true); to.key(k, false) }
    private fun type(s: CharSequence) { for (c in s) if (c == '\n') tapKey(KeyEvent.KEYCODE_ENTER) else {
        val e = letters.getEvents(charArrayOf(c))
        // ä, ß or € have no key of their own there: they go over as the character itself.
        if (e == null) tapKey(0x10000 or c.code) else e.forEach { to.key(it.keyCode, it.action == KeyEvent.ACTION_DOWN) } }
    }

    // Drawing.
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val word = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = Typeface.Builder(context.assets, "BricolageGrotesque.ttf").setFontVariationSettings("'wght' 600, 'opsz' 24").build(); textAlign = Paint.Align.CENTER }
    private val icons = mutableMapOf<String, Path>()
    private fun icon(c: Canvas, name: String, x: Float, y: Float, size: Float, ink: Int) {
        val p = icons.getOrPut("$name $size") { Path(iconShape(name).asAndroidPath()).apply { transform(Matrix().apply { setScale(size / 256, size / 256); postTranslate(-size / 2, -size / 2) }) } }
        fill.color = ink; c.save(); c.translate(x, y); c.drawPath(p, fill); c.restore()
    }
    private fun white(a: Float) = android.graphics.Color.argb((a * 255).toInt(), 255, 255, 255)
    private val black = android.graphics.Color.BLACK
    private fun disc(c: Canvas, x: Float, y: Float, r: Float, on: Boolean) { if (on) { fill.color = white(.95f); c.drawCircle(x, y, r, fill) } else { fill.color = android.graphics.Color.argb(70, 0, 0, 0); c.drawCircle(x, y, r, fill); fill.color = white(.16f); c.drawCircle(x, y, r, fill) } }

    private fun drawPad(c: Canvas, p: PadPlan) {
        fun say(s: String, x: Float, y: Float, size: Float, on: Boolean) { word.color = if (on) black else white(.92f); word.textSize = size; c.drawText(s, x, y - (word.ascent() + word.descent()) / 2, word) }
        fun ground(on: Boolean, draw: () -> Unit) { if (on) { fill.color = white(.95f); draw() } else { fill.color = android.graphics.Color.argb(70, 0, 0, 0); draw(); fill.color = white(.13f); draw() } }
        for (b in p.bars) { val on = pad.pressed and b.bit != 0; val r = b.box; ground(on) { c.drawRoundRect(r.left, r.top, r.right, r.bottom, r.height / 2, r.height / 2, fill) }; say(b.name, r.center.x, r.center.y, r.height * .4f, on) }
        // The cross is one piece, as on a real controller; the pressed arm lights up.
        val a = p.cross; val far = a * 2.45f; val x = p.pad.x; val y = p.pad.y; val round = a * .42f
        val shape = cross ?: Path().apply { addRoundRect(-a * .82f, -far, a * .82f, far, round, round, Path.Direction.CW); op(Path().apply { addRoundRect(-far, -a * .82f, far, a * .82f, round, round, Path.Direction.CW) }, Path.Op.UNION) }.also { cross = it }
        c.save(); c.translate(x, y); ground(false) { c.drawPath(shape, fill) }; c.restore()
        for ((bit, dx, dy) in listOf(Triple(Btn.UP, 0f, -1f), Triple(Btn.DOWN, 0f, 1f), Triple(Btn.LEFT, -1f, 0f), Triple(Btn.RIGHT, 1f, 0f))) {
            val on = pad.pressed and bit != 0; val mx = x + dx * a * 1.6f; val my = y + dy * a * 1.6f
            if (on) { fill.color = white(.95f); c.drawRoundRect(mx - a * .82f, my - a * .82f, mx + a * .82f, my + a * .82f, round, round, fill) }
            val r = a * .3f; fill.color = if (on) black else white(.8f)
            c.drawPath(Path().apply { moveTo(mx + dx * r, my + dy * r); lineTo(mx - dx * r * .55f - dy * r, my - dy * r * .55f + dx * r); lineTo(mx - dx * r * .55f + dy * r, my - dy * r * .55f - dx * r); close() }, fill)
        }
        for (k in p.keys) { if (k.bit and 0xF != 0 || k.bit == Btn.GUIDE) continue; val on = pad.pressed and k.bit != 0
            ground(on) { c.drawCircle(k.at.x, k.at.y, k.r, fill) }; if (k.icon == null) say(k.name, k.at.x, k.at.y, k.r * .9f, on) else icon(c, k.icon, k.at.x, k.at.y, k.r * .95f, if (on) black else white(.85f)) }
        for ((home, now, bit) in listOf(Triple(p.ls, pad.left, Btn.LS), Triple(p.rs, pad.right, Btn.RS))) {
            val at = now?.first ?: home; val v = now?.second ?: Offset.Zero; val r = if (bit == Btn.LS) p.stick else p.stick * .86f
            ground(false) { c.drawCircle(at.x, at.y, r, fill) }
            fill.color = if (pad.pressed and bit != 0) white(.95f) else white(if (now != null) .5f else .26f); c.drawCircle(at.x + v.x * r * .62f, at.y + v.y * r * .62f, r * .5f, fill)
        }
    }
    private var cross: Path? = null

    private val Shown = 3000L
    private val fade = Runnable { invalidate() }
    private val arrow by lazy { val u = 1.25f * dp; Path().apply { moveTo(0f, 0f); lineTo(0f, 16 * u); lineTo(3.7f * u, 12.6f * u); lineTo(6.2f * u, 18.4f * u); lineTo(8.7f * u, 17.3f * u); lineTo(6.2f * u, 11.7f * u); lineTo(11.2f * u, 11.4f * u); close() } }
    private fun drawTip(c: Canvas) {
        if (tipX < 0 || !(glides || SystemClock.uptimeMillis() - tipAt < Shown) || to.held()) return
        val p = to.pointer() ?: return; val (ox, oy) = origin(); val s = scale(); val x = ox + tipX * s; val y = oy + tipY * s
        if (p.picture != null) { val k = maxOf(s, 26 * dp / maxOf(p.picture.height, 1).coerceAtMost(32)); c.drawBitmap(p.picture, null, android.graphics.RectF(x - p.x * k, y - p.y * k, x + (p.picture.width - p.x) * k, y + (p.picture.height - p.y) * k), fill.apply { color = white(1f); isFilterBitmap = true }) }
        else { c.save(); c.translate(x, y); fill.color = black; fill.style = Paint.Style.STROKE; fill.strokeWidth = 2.4f * dp; fill.strokeJoin = Paint.Join.ROUND; c.drawPath(arrow, fill); fill.style = Paint.Style.FILL; fill.color = white(1f); c.drawPath(arrow, fill); c.restore() }
    }

    override fun onDraw(c: Canvas) {
        drawGlass(c); drawTip(c)
    }
    private fun drawGlass(c: Canvas) {
        if (aside) return
        val mx = menuX(); val my = menuY(); val opening = fingers.values.any { it.job == Job.Menu }
        if (!arranging) { disc(c, mx, my, knobSize * .8f, opening); icon(c, if (padded) "mark.medium" else "line.3.horizontal", mx, my, knobSize * .8f, if (opening) black else white(.85f)) }
        if (!layout.shown && !arranging) return
        plan?.let { if (padded) { drawPad(c, it); return } }
        for ((i, k) in layout.knobs.withIndex()) {
            val x = k.x * width; val y = k.y * height; val r = size(k); val on = if (arranging) chosen == i else fingers.values.any { it.job == Job.Knob && it.knob == i }
            disc(c, x, y, r, on)
            val ink = if (on) black else white(.9f)
            when (k.act) {
                -1 -> icon(c, "scope", x, y, r * 1.05f, ink)
                else -> { val s = Keys.name(k.act); word.color = ink; word.textSize = r * when { s.length == 1 -> .86f; s.length < 4 -> .62f; s.length < 6 -> .5f; else -> .36f }; c.drawText(s, x, y - (word.ascent() + word.descent()) / 2, word) }
            }
        }
        if (layout.walk == Walk.Finger) return
        val f = fingers.values.firstOrNull { it.job == Job.Stick }
        val x = f?.x ?: (width * .15f); val y = f?.y ?: (height * .68f)
        fill.color = android.graphics.Color.argb(50, 0, 0, 0); c.drawCircle(x, y, stickSize, fill); fill.color = white(.08f); c.drawCircle(x, y, stickSize, fill)
        var vx = 0f; var vy = 0f; if (f != null) { vx = (f.nx - f.x) / stickSize; vy = (f.ny - f.y) / stickSize; val n = hypot(vx, vy); if (n > 1) { vx /= n; vy /= n } }
        val running = KeyEvent.KEYCODE_SHIFT_LEFT in walkKeys
        fill.color = if (running) white(.95f) else white(if (f != null) .5f else .2f); c.drawCircle(x + vx * stickSize * .62f, y + vy * stickSize * .62f, stickSize * .44f, fill)
        if (running) icon(c, "figure.run", x + vx * stickSize * .62f, y + vy * stickSize * .62f, stickSize * .46f, black)
    }
}
