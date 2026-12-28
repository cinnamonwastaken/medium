package app.medium.companion

import io.sentry.SentryEvent
import io.sentry.protocol.Message
import io.sentry.protocol.User
import org.junit.Assert.*
import org.junit.Test

class ReportsTest {
    @Test fun reportsNameNobody() {
        for ((from, to) in listOf(
            "Could not find file 'C:\\Users\\Ann\\it's.txt'." to "Could not find file <text>.",
            "open failed: /data/user/0/My Game/save.dat" to "open failed: <path>",
            "GET https://example.com/a?id=5 failed" to "GET <link> failed",
            "mail ann@example.com, id 76561198000000000" to "mail <address> id <number>",
            "Index 7 out of bounds for length 3" to "Index 7 out of bounds for length 3")) assertEquals(to, Reports.clean(from))
        assertEquals(null, Reports.clean(null)); assertEquals(300, Reports.clean("a b ".repeat(200))!!.length)
    }

    /** Reports hold something new? Then raise `Reports.Words`, so that everybody is asked again, and change this line with it. */
    @Test fun moreInReportsMeansAskingAgain() = assertEquals("5 error times place code app steam log after steps gpu driver hz power heat model cpu ram free versions engine settings number discord",
        "${Reports.Words} " + Reports.names.joinToString(" ") { it.first })

    @Test fun onlyWhatIsListedLeaves() {
        val e = Reports.event(Draft("A Windows game ended", mapOf("kind" to "problem", "gpu" to "Adreno", "owner" to "Ann", "steam" to "620 x"), mapOf("log" to listOf("err: C:\\Users\\Ann"), "secret" to listOf("x")))).apply {
            user = User().apply { email = "ann@example.com" }; serverName = "phone"; setExtra("a", "b") }
        val s = Reports.strip(e, "n1")!!
        assertEquals(mapOf("kind" to "problem", "gpu" to "Adreno", "steam" to "620"), s.tags); assertEquals(mapOf("log" to listOf("err: <path>")), s.contexts["medium"])
        assertEquals("n1", s.user!!.id); assertNull(s.user!!.email); assertNull(s.serverName); assertTrue(s.extras.isNullOrEmpty()); assertEquals("A Windows game ended", s.message!!.message)
        // Not Medium's own: its words go, and a crash gets only what is handed to it.
        val c = Reports.strip(SentryEvent().apply { message = Message().apply { message = "secret" }; setTag("app", "x") }, null, Draft("", mapOf("ram" to "12 GB")))!!
        assertNull(c.message); assertNull(c.user); assertEquals("12 GB", c.tags!!["ram"])
    }

    @Test fun answersAreKept() {
        val s = Reports.Said(setOf(Reports.Kind.Problems, Reports.Kind.Number), 3, "abc", false); assertEquals(s, Reports.Said.of(s.text())); assertEquals(Reports.Said(), Reports.Said.of(""))
        assertEquals(listOf("Starts, 5 s before"), Step.told(listOf("1000 Starts", "2000 Somebody", "x"), 6000))
    }

    @Test fun writtenReportsHaveNoTrace() {
        val e = SentryEvent().apply { setTag("kind", "byhand"); threads = listOf(io.sentry.protocol.SentryThread()) }
        assertTrue(Reports.strip(e)!!.threads.isNullOrEmpty())
    }

    @Test fun errorLines() {
        val log = "0024:err:module:import_dll Library a.dll not found\n0024:err:module:import_dll Library a.dll not found\ninfo:  hello\nerr:   readMonitorEdidFromKey: Failed to get EDID reg key size\nwine: Unhandled page fault on read access to 0000000000000010\nerr:steam:x secret"
        assertEquals(listOf("err:module:import_dll Library a.dll not found", "wine: Unhandled page fault on read access to 0x10"), Reports.errors(log))
        assertEquals("0800.78", Chip.driver("OpenGL ES 3.2 V@0800.78 (GIT@abc)")); assertEquals("v1.r38p1", Chip.driver("OpenGL ES 3.2 v1.r38p1-01eac0"))
    }

    /** A report written over a game names it when it comes from Steam, and carries the last error lines; an idea carries neither. */
    @Test fun aReportOverAGameSaysWhich() {
        val log = Reports.errors("info: x\nMESA: error: zink: could not create swapchain\nerr:   D3D11: no view", true)
        assertEquals(listOf("MESA: error: zink: could not create swapchain", "err:   D3D11: no view"), log)
        assertEquals(listOf("err:   D3D11: no view"), Reports.errors("MESA: error: x\nerr:   D3D11: no view"))
        assertEquals(mapOf("app" to "Space Haven", "steam" to "979110"), Reports.named("Space Haven" to 979110)); assertTrue(Reports.named("My secret tool" to null).isEmpty()); assertTrue(Reports.named(null).isEmpty())
        val idea = Reports.byHand("Idea", "more", "Space Haven" to 979110, log); assertNull(idea.tags["app"]); assertNull(idea.more["log"])
    }

    /** Only what Medium measured itself leaves. */
    @Test fun timesSayWhatTookLong() {
        val sent = mutableListOf<io.sentry.protocol.SentryTransaction>()
        io.sentry.Sentry.init { o -> o.dsn = "http://k@127.0.0.1:47992/1"; o.tracesSampleRate = 1.0
            o.beforeSendTransaction = io.sentry.SentryOptions.BeforeSendTransactionCallback { x, _ -> x.setTag("app", "Hades"); x.setExtra("a", "b"); Reports.strip(x, mapOf("model" to "Phone", "free" to "x"), "n1")?.also { sent += it } } }
        Timing.make("Start a game", 1_000_000, 1_031_000, true, arrayOf(Timing.Part("Windows", 1_000_000, 1_012_000), Timing.Part("Game", 1_012_000, 1_031_000)))
        Timing.make("Start a game", 1_000_000, 1_031_000, true, arrayOf(Timing.Part("Hades", 1_000_000, 1_012_000)))
        io.sentry.Sentry.flush(3000); io.sentry.Sentry.close()
        val s = sent.single(); assertEquals(mapOf("kind" to "speed", "model" to "Phone"), s.tags); assertEquals("n1", s.user!!.id); assertTrue(s.extras.isNullOrEmpty())
        assertEquals(1000.0, s.startTimestamp, .001); assertEquals(1031.0, s.timestamp!!, .001); assertEquals(listOf(12.0, 19.0), s.spans.map { it.timestamp!! - it.startTimestamp })
        assertTrue(s.spans.all { it.data.isNullOrEmpty() }); assertEquals(setOf("trace"), s.contexts.keys().toList().toSet() - "os")
    }

    /** Three choices stand for all kinds; the random number comes and goes with them. */
    @Test fun threeChoicesCoverEveryKind() {
        assertEquals(Reports.Kind.entries.toSet(), Reports.Group.entries.fold(emptySet<Reports.Kind>()) { all, g -> g.turned(all) })
        assertEquals(setOf(Reports.Kind.Names), Reports.Group.Errors.turned(setOf(Reports.Kind.Crashes, Reports.Kind.Problems, Reports.Kind.Number, Reports.Kind.Names)))
    }
}
