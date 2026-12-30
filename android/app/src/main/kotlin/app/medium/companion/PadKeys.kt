package app.medium.companion

import android.os.SystemClock
import android.view.Choreographer
import android.view.KeyEvent
import java.io.File
import kotlin.math.abs
import kotlin.math.hypot

/**
 * A real controller in a game that only knows keyboard and mouse: its buttons are keys, its sticks walk and move the mouse.
 * On when such a game is played with keys or with the finger as the mouse; with "Controller" the game gets the controller itself.
 */
class PadKeys(private val to: GameInput, private val layout: () -> Layout, private val aim: (Float, Float) -> Unit) : Choreographer.FrameCallback {
    private var now = PadState(); private var held = emptySet<Int>(); private var last = 0L; private var running = false; private var wheel = 0f

    fun set(s: PadState) {
        now = s; val want = wanted(s, layout())
        for (a in held - want) press(a, false); for (a in want - held) press(a, true)
        held = want
        if (!running && moving(s)) { running = true; last = 0L; Choreographer.getInstance().postFrameCallback(this) }
    }
    fun clear() = set(PadState())
    private fun press(a: Int, down: Boolean) = when { a in -3..-1 -> to.mouse(Mouse.button(-a, down), 0, 0, 0); a == -4 -> if (down) to.mouse(Mouse.WHEEL, 0, 0, 120) else Unit; a == -5 -> if (down) to.mouse(Mouse.WHEEL, 0, 0, -120) else Unit; else -> to.key(a, down) }

    override fun doFrame(t: Long) {
        if (!moving(now)) { running = false; return }
        val s = if (last == 0L) .008f else ((t - last) / 1e9f).coerceIn(0f, .05f); last = t; val l = layout()
        val mouse = l.walk == Walk.Finger; val x = if (mouse) now.lx else now.rx; val y = if (mouse) now.ly else now.ry
        val (vx, vy) = speed(x, y); if (vx != 0f || vy != 0f) aim(vx * s * l.look, -vy * s * l.look)
        if (mouse && abs(now.ry) > Rest) { wheel += now.ry * s * 14; while (abs(wheel) >= 1) { val d = if (wheel > 0) 1 else -1; wheel -= d; to.mouse(Mouse.WHEEL, 0, 0, 120 * d) } }
        Choreographer.getInstance().postFrameCallback(this)
    }

    companion object {
        const val Rest = .16f
        private fun moving(s: PadState) = hypot(s.rx, s.ry) > Rest || hypot(s.lx, s.ly) > Rest
        /** Pixels of Windows a second: slow near the middle for aiming, quick at the edge. */
        fun speed(x: Float, y: Float): Pair<Float, Float> { val n = hypot(x, y); if (n <= Rest) return 0f to 0f; val p = ((n - Rest) / (.98f - Rest)).coerceAtMost(1f); val v = (120f * p + 780f * p * p) / n; return x * v to y * v }

        private val play = listOf(Btn.A to KeyEvent.KEYCODE_SPACE, Btn.B to KeyEvent.KEYCODE_CTRL_LEFT, Btn.X to KeyEvent.KEYCODE_R, Btn.Y to KeyEvent.KEYCODE_E, Btn.LB to KeyEvent.KEYCODE_Q, Btn.RB to KeyEvent.KEYCODE_F, Btn.LS to KeyEvent.KEYCODE_SHIFT_LEFT, Btn.RS to -3)
        private val point = listOf(Btn.A to -1, Btn.B to -2, Btn.X to KeyEvent.KEYCODE_SPACE, Btn.Y to KeyEvent.KEYCODE_ENTER, Btn.LB to -5, Btn.RB to -4, Btn.LS to -3, Btn.RS to -3)
        private val both = listOf(Btn.START to KeyEvent.KEYCODE_ESCAPE, Btn.BACK to KeyEvent.KEYCODE_TAB, Btn.UP to KeyEvent.KEYCODE_DPAD_UP, Btn.DOWN to KeyEvent.KEYCODE_DPAD_DOWN, Btn.LEFT to KeyEvent.KEYCODE_DPAD_LEFT, Btn.RIGHT to KeyEvent.KEYCODE_DPAD_RIGHT)
        /** Everything the controller holds down right now, as keys and mouse buttons (see [Knob.act]). */
        fun wanted(s: PadState, l: Layout): Set<Int> = buildSet {
            for ((b, k) in (if (l.walk == Walk.Finger) point else play) + both) if (s.buttons and b != 0) add(k)
            if (s.rt > 90) add(-1); if (s.lt > 90) add(-2)
            addAll(walking(s.lx, -s.ly, l.copy(run = false)))
        }
    }
}

/** Whether a game looks for a controller at all: every way to one goes through one of these libraries. */
object PadUse {
    private val ways = Regex("(xinput\\w*|dinput8?|gameinput|windows\\.gaming\\.input|hid)\\.dll", RegexOption.IGNORE_CASE)
    fun uses(maps: Sequence<String>) = maps.any { l -> ways.matches(l.substringAfterLast('/')) }
    /** null: the game is not running, or cannot be looked at. Reads files, not for the main thread. */
    fun game(program: String): Boolean? {
        val exe = program.substringAfterLast('\\').substringAfterLast('/'); var found: Boolean? = null
        for (p in File("/proc").listFiles { f -> f.name.all(Char::isDigit) }.orEmpty()) runCatching {
            val c = File(p, "cmdline").readBytes().toString(Charsets.UTF_8).substringBefore('\u0000')
            // Windows' own programs are no games; a launcher may start the game under another name.
            if (c.length < 3 || c[1] != ':' || c.startsWith("c:\\windows", true) && !c.endsWith(exe, true)) return@runCatching
            if (File(p, "maps").useLines { uses(it) }) found = true else if (found == null) found = false
        }
        return found
    }
}
