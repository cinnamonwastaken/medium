package app.medium.companion

import android.os.Process
import android.os.SystemClock
import android.view.Choreographer
import io.sentry.Instrumenter
import io.sentry.Sentry
import io.sentry.SentryLongDate
import io.sentry.SpanStatus
import io.sentry.TransactionContext
import io.sentry.TransactionOptions

/**
 * How long things take, sent only with a yes to `Reports.Kind.Speed`: opening Medium, starting a game, pages that came slowly. Words from here only,
 * never which game or what stands on a page. The same names in windows/Medium/Core/Timing.cs and launcher's Timing.swift.
 */
object Timing {
    val kinds = mapOf("Open Medium" to "app.open", "Start a game" to "game.start", "Open a page" to "page.open")
    val steps = setOf("Prepare", "Windows", "Game", "Home", "Library", "Shop", "Friends", "Controller", "Settings")
    /** One step: its name, when it began and when it ended, in milliseconds. */
    class Part(val name: String, val from: Long, val to: Long)

    private var opened = false
    /** Home shows. Counted from the moment Android started the program; when that was for something else, the time says nothing. */
    fun homeComes() {
        if (opened) return; opened = true
        val began = System.currentTimeMillis() - (SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
        if (System.currentTimeMillis() - began > 5000) return
        drawn { now -> send("Open Medium", began, now) }
    }

    private var sent = 0
    fun turned(page: String) {
        if (sent >= 20) return
        val from = System.currentTimeMillis()
        drawn { now -> if (now - from in 250..20_000) { sent++; send("Open a page", from, now, true, Part(page, from, now)) } }
    }
    /** Two frames on, the first one stands on the screen. */
    private fun drawn(then: (Long) -> Unit) = Choreographer.getInstance().run { postFrameCallback { postFrameCallback { then(System.currentTimeMillis()) } } }

    private var start = 0L
    private var ready = 0L
    /** In the game's own process: the window is there, Windows is up, the game draws. */
    fun starts() { start = System.currentTimeMillis(); ready = 0 }
    fun windowsIsUp() { if (ready == 0L) ready = System.currentTimeMillis() }
    fun runs(ok: Boolean = true) {
        val from = start; if (from == 0L) return; start = 0
        val now = System.currentTimeMillis(); val up = ready
        send("Start a game", from, now, ok, *(if (up > from) arrayOf(Part("Windows", from, up), Part("Game", up, now)) else arrayOf(Part("Prepare", from, now))))
    }
    /** Closed by the user before the game was there. */
    fun forget() { start = 0 }

    fun send(what: String, from: Long, to: Long, ok: Boolean = true, vararg parts: Part) { if (to > from && Sentry.isEnabled()) Thread { runCatching { make(what, from, to, ok, parts) } }.start() }
    internal fun make(what: String, from: Long, to: Long, ok: Boolean, parts: Array<out Part>) {
        fun at(ms: Long) = SentryLongDate(ms * 1_000_000)
        val t = Sentry.startTransaction(TransactionContext(what, kinds.getValue(what)), TransactionOptions().apply { startTimestamp = at(from) })
        t.setTag("kind", "speed")
        for (p in parts) t.startChild("step", p.name, at(p.from), Instrumenter.SENTRY).finish(SpanStatus.OK, at(p.to))
        t.finish(if (ok) SpanStatus.OK else SpanStatus.INTERNAL_ERROR, at(to))
    }
}
