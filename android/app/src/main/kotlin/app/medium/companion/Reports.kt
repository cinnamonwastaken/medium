package app.medium.companion

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.PowerManager
import androidx.compose.runtime.*
import io.sentry.Sentry
import io.sentry.SentryEvent
import io.sentry.SentryLevel
import io.sentry.SentryOptions
import io.sentry.android.core.SentryAndroid
import io.sentry.protocol.Message
import io.sentry.protocol.SentryStackTrace
import io.sentry.protocol.User
import java.io.File
import java.util.UUID

/** What Medium did last, in words from a fixed list. In a file, because Windows games run in a process of their own. */
enum class Step { Opens, Copies, Copied, Updates, Prepares, Starts, Plays, Ends, Fails;
    companion object {
        private val file get() = File(App.now.filesDir, "steps")
        @Synchronized fun note(s: Step) { runCatching { val l = (if (file.exists()) file.readLines() else emptyList()).takeLast(19) + "${System.currentTimeMillis()} ${s.name}"; file.writeText(l.joinToString("\n")) } }
        fun last(now: Long = System.currentTimeMillis()): List<String> = runCatching { told(file.readLines(), now) }.getOrDefault(emptyList())
        fun told(lines: List<String>, now: Long): List<String> = lines.mapNotNull { l -> val (at, s) = l.split(' ', limit = 2).takeIf { it.size == 2 } ?: return@mapNotNull null
            if (entries.none { it.name == s }) null else at.toLongOrNull()?.let { "$s, ${(now - it).coerceAtLeast(0) / 1000} s before" } }
    }
}

/** A report that is put together, but not sent. `what` stands in English: it is the title in Sentry. */
class Draft(val what: String, val tags: Map<String, String> = emptyMap(), val more: Map<String, List<String>> = emptyMap(), val group: List<String> = listOf(what)) {
    /** Everything in it, line by line: what the user sees is what leaves. */
    fun lines(): List<Pair<String, String>> = listOf(t("What", "Was") to what) + Reports.names.mapNotNull { (key, name) ->
        (tags[key]?.takeIf { it.isNotEmpty() }?.let { if (key == "hz") "$it Hz" else it } ?: more[key]?.takeIf { it.isNotEmpty() }?.joinToString("\n"))?.let { name() to it } }
}

/**
 * Reports about crashes and about what did not work, sent to Sentry (stored in the EU). Each kind is off until the user says yes to it.
 * The same rules stand in windows/Medium/Core/Reports.cs and launcher's CrashReports.swift: change all three together.
 */
object Reports {
    // Not a secret: it only lets somebody send reports, not read them.
    private const val Address = "https://67a6e6dd5ac18666c6ebf81ad6ccd52f@o4512669631578112.ingest.de.sentry.io/4512669642522704"

    enum class Kind { Crashes, Problems, Speed, Names, Number, Replay }

    /** What the question offers: three choices (owner's wish) and, only on the phone, recordings. The random number goes along with every yes and is named in the text. The first three stand in launcher's CrashReports.swift and windows/Medium/UI/UpdateViews.cs. */
    enum class Group(val kinds: Set<Kind>) { Errors(setOf(Kind.Crashes, Kind.Problems)), Performance(setOf(Kind.Speed)), Names(setOf(Kind.Names)), Replay(setOf(Kind.Replay));
        fun title() = when (this) { Errors -> t("Crashes and errors", "Abstürze und Fehler"); Performance -> t("Performance", "Leistung"); Names -> t("Name of the game", "Name des Spiels"); Replay -> t("Screen recordings", "Bildschirmaufnahmen") }
        fun text() = when (this) {
            Errors -> t("What failed, where and on which phone, with power and heat.", "Was scheiterte, wo und auf welchem Handy, mit Strom und Wärme.")
            Performance -> t("How long opening, starting a game and pages take.", "Wie lange Öffnen, Spielstart und Seiten dauern.")
            Names -> t("Only for games from Steam.", "Nur bei Spielen von Steam.")
            Replay -> t("Medium’s pages as a video, with all texts and pictures covered. Never a game.", "Mediums Seiten als Video, alle Texte und Bilder verdeckt. Nie ein Spiel.")
        }
        fun isOn(all: Set<Kind>) = kinds.any { it in all }
        fun turned(all: Set<Kind>): Set<Kind> {
            val out = if (isOn(all)) all - kinds else all + kinds
            return if (out.any { it == Kind.Crashes || it == Kind.Problems || it == Kind.Speed || it == Kind.Replay }) out + Kind.Number else out - Kind.Number
        }
    }

    /**
     * Which question the user answered. **Raise it whenever reports hold something new**: then everybody is asked again after the update,
     * and nothing new goes along before that. The same number in all three editions; ReportsTest notices a change of `names` without it.
     */
    const val Words = 6
    /** What a report may hold, in the order it is shown. Nothing else leaves (`strip`). */
    val names: List<Pair<String, () -> String>> = listOf(
        "error" to { t("Message", "Meldung") }, "times" to { t("Times", "Zeiten") }, "place" to { t("Place in the program", "Stelle im Programm") }, "code" to { t("Error code", "Fehlercode") }, "app" to { t("Game", "Spiel") }, "steam" to { t("Steam number", "Steam-Nummer") },
        "log" to { t("Error lines", "Fehlerzeilen") }, "after" to { t("Time until then", "Zeit bis dahin") }, "steps" to { t("Last steps", "Letzte Schritte") },
        "gpu" to { t("Graphics chip", "Grafikchip") }, "driver" to { t("Driver", "Treiber") }, "hz" to { t("Display", "Bildschirm") }, "power" to { t("Power", "Strom") }, "heat" to { t("Heat", "Wärme") },
        "model" to { t("Phone", "Handy") }, "cpu" to { t("Processor", "Prozessor") }, "ram" to { t("Memory", "Arbeitsspeicher") }, "free" to { t("Free storage", "Freier Speicherplatz") },
        "versions" to { t("Versions", "Versionen") }, "engine" to { t("Windows engine", "Windows-Engine") }, "settings" to { t("Settings", "Einstellungen") }, "number" to { t("Random number", "Zufällige Nummer") }, "discord" to { t("Notice at Discord", "Nachricht bei Discord") })
    /** Only these go along with a problem, not with a crash. */
    private val onlyProblems = setOf("gpu", "driver", "hz", "power", "heat")

    /** The user's answer, in a file: two processes read it, and a no has to count in both at once. `words`: the question it was given to. */
    data class Said(val kinds: Set<Kind> = emptySet(), val words: Int = 0, val number: String? = null, val offers: Boolean = true, val asked: Int = words) {
        fun text() = listOf("words $words", "kinds " + kinds.joinToString(",") { it.name }, "number " + (number ?: ""), "offers $offers", "asked $asked").joinToString("\n")
        companion object { fun of(s: String): Said { val m = s.lines().associate { it.substringBefore(' ') to it.substringAfter(' ', "") }
            return Said(m["kinds"].orEmpty().split(',').mapNotNull { n -> Kind.entries.firstOrNull { it.name == n } }.toSet(), m["words"]?.toIntOrNull() ?: 0, m["number"]?.ifEmpty { null }, m["offers"] != "false", m["asked"]?.toIntOrNull() ?: 0) } }
    }
    private val file get() = File(App.now.filesDir, "reports")
    /** Read anew each time. Without the file: the one switch of before 0.8.0. */
    fun now(): Said = runCatching { Said.of(file.readText()) }.getOrElse { if (App.now.getSharedPreferences("medium", Context.MODE_PRIVATE).getBoolean("reports", false)) Said(setOf(Kind.Crashes)) else Said() }
    private fun keep(s: Said) { val f = File(file.path + ".new"); f.writeText(s.text()); f.renameTo(file); said = s }

    var said by mutableStateOf(Said()); private set
    var ask by mutableStateOf(false); private set
    /** Something went wrong and no yes covers it: the user is asked then and there, and sees what is in the report. */
    var offer by mutableStateOf<Draft?>(null)

    /** Copies for development neither ask nor send, unless somebody tries the way itself. */
    private val trial get() = App.now.packageName.endsWith(".dev")
    private val mayAsk get() = !trial || File(App.now.filesDir, "ask").exists()
    private val windows get() = android.app.Application.getProcessName().endsWith(":windows")

    fun load() { said = now(); if (windows) { follow(); return }; ask = mayAsk && said.asked < Words; follow(); Step.note(Step.Opens); Thread { runCatching(::ends) }.start() }
    fun choose(kinds: Set<Kind>) { ask = false; keep(now().let { it.copy(kinds, Words, if (Kind.Number in kinds) it.number ?: UUID.randomUUID().toString() else null, asked = Words) }); follow() }
    /** Left without an answer: what was on before goes on as before, without anything new. */
    fun leave() { ask = false; keep(now().copy(asked = Words)) }
    fun renew() = keep(now().copy(number = UUID.randomUUID().toString()))
    fun offers(on: Boolean) = keep(now().copy(offers = on))

    private fun follow() { val want = now().kinds.any { it == Kind.Crashes || it == Kind.Problems || it == Kind.Speed || it == Kind.Replay }; if (Sentry.isEnabled()) Sentry.close(); if (want && !trial) begin(now().kinds) }
    @Volatile private var byHand = false
    private fun begin(kinds: Set<Kind>) = SentryAndroid.init(App.now) { o ->
        o.dsn = Address; o.environment = "production"; o.release = "medium-android@" + Update.version
        // Two processes, two outboxes.
        if (windows) o.cacheDirPath = File(App.now.cacheDir, "sentry-windows").path
        o.proguardUuid = UUID.nameUUIDFromBytes("medium-android@${Update.version}".toByteArray()).toString()   // see ci/sentry-symbols.sh
        o.isSendDefaultPii = false; o.maxBreadcrumbs = 0; o.isEnableAutoSessionTracking = false; o.isSendClientReports = false
        o.isEnableUncaughtExceptionHandler = Kind.Crashes in kinds; o.isAnrEnabled = Kind.Problems in kinds && !windows
        o.isAttachScreenshot = false; o.isAttachViewHierarchy = false; o.isCollectAdditionalContext = false; o.isAttachAnrThreadDump = false
        o.isAttachStacktrace = false  // would add where Medium wrote the report, which helps nobody and is not shown to the user
        o.isEnableUserInteractionBreadcrumbs = false; o.isEnableUserInteractionTracing = false; 
        // Only what `Timing` measured itself.
        o.isEnableAutoActivityLifecycleTracing = false; o.isEnablePerformanceV2 = false; o.isEnableFramesTracking = false; o.tracesSampleRate = if (Kind.Speed in kinds) 1.0 else null
        o.beforeSendTransaction = SentryOptions.BeforeSendTransactionCallback { x, _ -> runCatching { val s = now(); if (Kind.Speed in s.kinds && s.words >= Words) strip(x, phone(), s.number) else null }.getOrNull() }
        o.beforeSend = SentryOptions.BeforeSendCallback { e, _ -> runCatching { let(e) }.getOrNull() }
        // Recordings of Medium's own pages: the half minute before an error, and one visit in ten as a whole. Never in a game's process.
        val films = !windows && Kind.Replay in kinds && now().words >= Words
        o.sessionReplay.onErrorSampleRate = if (films) 1.0 else null; o.sessionReplay.sessionSampleRate = if (films) 0.1 else null
        o.sessionReplay.setMaskAllText(true); o.sessionReplay.setMaskAllImages(true); o.sessionReplay.isCaptureSurfaceViews = false; o.sessionReplay.isNetworkCaptureBodies = false
        o.sessionReplay.setBeforeErrorSampling { e, _ -> runCatching { goes(e) && Kind.Replay in now().kinds }.getOrDefault(false) }
        o.beforeSendReplay = SentryOptions.BeforeSendReplayCallback { r, _ -> runCatching { val s = now(); if (Kind.Replay in s.kinds && s.words >= Words) strip(r, phone(), s.number) else null }.getOrNull() }
    }
    /** The last word before something leaves: the answer as it stands now. */
    private fun let(e: SentryEvent): SentryEvent? {
        if (!goes(e)) return null
        val s = now(); val hand = byHand && e.getTag("kind") == "byhand"; val stuck = stuck(e)
        val own = e.getTag("kind") != null
        // A crash of Medium brings along what a crash report may hold, once that has been said yes to.
        val more = if (!own && s.words >= Words) crash(stuck) else null
        return strip(e, if (hand) null else s.number, more)
    }
    private fun stuck(e: SentryEvent) = e.exceptions.orEmpty().any { it.mechanism?.type?.contains("ANR", true) == true || it.mechanism?.type == "AppExitInfo" }
    /** Whether a yes covers this one, or the user has just pressed Send. */
    private fun goes(e: SentryEvent) = byHand && e.getTag("kind") == "byhand" || (if (stuck(e) || e.getTag("kind") == "problem") Kind.Problems else Kind.Crashes) in now().kinds
    private fun crash(stuck: Boolean) = Draft("", if (stuck) phone() + power() else phone(), mapOf("steps" to Step.last(), "settings" to settings()))

    /** Something did not work. Sent with a yes given before; otherwise, with `asks`, the user is asked on the spot. */
    fun problem(what: String, error: Throwable? = null, app: Pair<String, Int?>? = null, code: String? = null, log: List<String> = emptyList(), said: String? = null, after: String? = null, asks: Boolean = true): Draft? {
        val s = now(); val sends = Kind.Problems in s.kinds && s.words >= Words && Sentry.isEnabled()
        if (!sends && !(mayAsk && s.offers)) return null
        val message = said?.let(::clean) ?: error?.let { it.javaClass.simpleName + (clean(it.message)?.let { m -> ": $m" } ?: "") }
        val tags = phone() + power() + buildMap {
            put("kind", if (sends) "problem" else "byhand"); code?.let { put("code", it) }; after?.let { put("after", it) }
            // Only games of Steam are named: own programs can be called anything. On the spot the user reads it first.
            if (app?.second != null && (!sends || Kind.Names in s.kinds)) { put("app", app.first.take(60)); put("steam", "${app.second}") }
        }
        val d = Draft(what, tags, buildMap { message?.let { put("error", listOf(it)) }; if (log.isNotEmpty()) put("log", log); put("steps", Step.last()); put("settings", settings()) },
            listOf(what, code ?: "", pattern(message ?: ""), pattern(log.firstOrNull() ?: "")))
        if (sends) { send(d); return null }
        if (asks) offer(d)
        return d
    }
    /** The same thing is asked about once a day at most. */
    private fun offer(d: Draft) = ui {
        val p = App.now.getSharedPreferences("offers", Context.MODE_PRIVATE); val key = d.group.joinToString("|").hashCode().toString()
        if (offer == null && System.currentTimeMillis() - p.getLong(key, 0) > 86_400_000) { p.edit().putLong(key, System.currentTimeMillis()).apply(); offer = d }
    }
    /** What the user writes by hand. One entry per report: in a common one, only the first person's words would ever be seen. The same title as on the Mac and Windows. */
    /** An idea or praise is no problem: only the words, the version and the system go along. */
    fun opinion(about: String?) = about == "Idea" || about == "Likes something"
    internal fun named(game: Pair<String, Int?>?) = game?.second?.let { mapOf("app" to game.first.take(60), "steam" to "$it") } ?: emptyMap()
    /** `game` and `log`: the game the window was opened over, named only when it comes from Steam, and its last error lines. */
    fun byHand(about: String, words: String, game: Pair<String, Int?>? = null, log: List<String> = emptyList()): Draft {
        val said = words.trim().replace(Regex("\\s+"), " "); val short = if (said.length > 90) said.take(90).trimEnd() + "…" else said.ifEmpty { "nothing written" }
        if (opinion(about)) return Draft("Report ($about): $short", mapOf("kind" to "byhand", "discord" to "yes"), mapOf("error" to clean(said, 1000)!!.chunked(300).filter { it.isNotBlank() }), listOf("byhand", UUID.randomUUID().toString()))
        return Draft((if (about.isEmpty()) "Report: " else "Report ($about): ") + short, phone() + power() + ("kind" to "byhand") + named(game),
            mapOf("error" to clean(said, 1000)!!.chunked(300).filter { it.isNotBlank() }, "log" to log, "steps" to Step.last(), "settings" to settings()).filterValues { it.isNotEmpty() }, listOf("byhand", UUID.randomUUID().toString()))
    }
    /** The user has read it and pressed Send: it goes out also when everything else is off. */
    fun send(d: Draft, hand: Boolean = false) {
        if (trial) return
        last = Thread { synchronized(this) {
            val off = !Sentry.isEnabled(); if (off) { if (!hand) return@Thread; begin(emptySet()) }
            byHand = hand
            Sentry.captureEvent(event(d)); if (off || hand) Sentry.flush(8000)
            byHand = false; if (off) Sentry.close()
        } }.apply { start() }
    }
    @Volatile private var last: Thread? = null
    /** Before Medium ends its own process: a report that was just written gets two seconds to leave. What is not gone by then lies on the phone and goes the next time. */
    fun settle() { runCatching { last?.join(1000); if (Sentry.isEnabled()) Sentry.flush(1000) } }
    internal fun event(d: Draft) = SentryEvent().apply {
        message = Message().apply { message = d.what }; level = SentryLevel.ERROR; fingerprints = d.group
        d.tags.forEach { (k, v) -> setTag(k, v) }; contexts.put("medium", d.more)
    }

    /** A game was closed: Medium ends that process itself, which looks to Android as if something had killed it. */
    fun closes() { runCatching { File(App.now.filesDir, "closed").let { f -> f.writeText(((if (f.exists()) f.readLines() else emptyList()).takeLast(19) + "${android.os.Process.myPid()} ${System.currentTimeMillis()}").joinToString("\n")) } } }
    /** Numbers of processes come again after a while, so the time has to fit too. */
    internal fun closed(notes: String, pid: Int, at: Long) = notes.lines().any { l -> val p = l.split(' '); p.size == 2 && p[0] == "$pid" && p[1].toLongOrNull()?.let { at - it in -2_000..15_000 } == true }

    /** Android writes down how a program ended. A fault in native code or too little memory leaves nothing else behind. */
    private fun ends() {
        val own = runCatching { File(App.now.filesDir, "closed").readText() }.getOrDefault("")
        val p = App.now.getSharedPreferences("offers", Context.MODE_PRIVATE); val since = p.getLong("ends", System.currentTimeMillis()); p.edit().putLong("ends", System.currentTimeMillis()).apply()
        if (Kind.Crashes !in now().kinds || now().words < Words || trial) return
        for (x in App.now.getSystemService(ActivityManager::class.java).getHistoricalProcessExitReasons(null, 0, 8)) {
            if (x.timestamp <= since || closed(own, x.pid, x.timestamp)) continue
            val why = when (x.reason) { ApplicationExitInfo.REASON_CRASH_NATIVE -> "native crash"; ApplicationExitInfo.REASON_LOW_MEMORY -> "too little memory"; ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "used too much"; ApplicationExitInfo.REASON_SIGNALED -> "signal ${x.status}"; else -> null } ?: continue
            // In the background Android may end a program at any time; that is no fault.
            if (x.reason != ApplicationExitInfo.REASON_CRASH_NATIVE && x.importance > ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE) continue
            val part = if (x.processName.endsWith(":windows")) "a Windows game" else "Medium"
            send(Draft("Android ended $part", phone() + mapOf("kind" to "ended", "code" to why), mapOf("error" to listOf("used ${x.pss shr 10} MB"), "steps" to Step.last(x.timestamp), "settings" to settings()), listOf("ended", part, why)))
        }
    }

    // What goes along.

    /** With every report. `discord`: the question that said so was answered, or everything was on show. Sentry sends its notice to Discord only for those. */
    fun phone(): Map<String, String> {
        val m = ActivityManager.MemoryInfo().also { App.now.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
        return mapOf("model" to "${Build.MANUFACTURER} ${Build.MODEL}", "cpu" to "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}", "ram" to "${Math.round(m.totalMem / 1073741824.0)} GB", "free" to free(App.now.filesDir.usableSpace),
            "versions" to "Medium ${Update.version}, Android ${Build.VERSION.RELEASE}", "engine" to (Windows.packed(App.now)?.take(8) ?: "none"), "discord" to "yes")
    }
    /** With a problem. */
    fun power(): Map<String, String> {
        val b = App.now.getSystemService(android.os.BatteryManager::class.java); val p = App.now.getSystemService(PowerManager::class.java); val (gpu, driver) = Chip.now
        val heat = when (p.currentThermalStatus) { PowerManager.THERMAL_STATUS_NONE -> "cool"; PowerManager.THERMAL_STATUS_LIGHT -> "warm"; PowerManager.THERMAL_STATUS_MODERATE, PowerManager.THERMAL_STATUS_SEVERE -> "hot"; else -> "critical" }
        val hz = App.now.getSystemService(android.hardware.display.DisplayManager::class.java).getDisplay(0)?.refreshRate?.toInt() ?: 0
        return mapOf("gpu" to gpu, "driver" to driver, "hz" to "$hz", "power" to (if (b.isCharging) "plug" else if (p.isPowerSaveMode) "saving" else "battery"), "heat" to heat)
    }
    /** How Medium is set: fixed names, no words of the user's. */
    fun settings(): List<String> = listOf("language ${java.util.Locale.getDefault().language}", "motion ${if (still) "off" else "on"}") +
        // A game's own process knows nothing of these.
        if (windows) emptyList() else listOf("signed in ${if (Me.signedIn) "yes" else "no"}", "paired ${if (Link.home != null) "yes" else "no"}")
    /** In steps: the exact number would single a phone out, and nobody needs it. */
    fun free(b: Long) = when (b / 1_000_000_000) { in Long.MIN_VALUE until 5 -> "under 5 GB"; in 5 until 20 -> "5 to 20 GB"; in 20 until 100 -> "20 to 100 GB"; else -> "over 100 GB" }

    /** The last different error lines of Wine, DXVK, vkd3d-proton, Mesa (OpenGL) and Java, cleaned. Everything else in a log stays here. */
    fun errors(log: String): List<String> {
        val out = mutableListOf<String>(); val seen = HashSet<String>()
        for (l in log.lines().asReversed()) { if (out.size == 15) break
            if (!line.containsMatchIn(l) && !l.startsWith("MESA: error: ") && !javaSays.containsMatchIn(l)) continue
            // Places in the memory of a crashed game, in the way the cleaning leaves alone: they say where it crashed and nothing about anybody.
            val rest = l.replace(Regex("^([0-9a-f]{4}:)+"), "").replace(Regex("\\b0{3,}([0-9A-Fa-f]{1,13})\\b"), "0x$1"); if ("steam" in rest.lowercase() || noise.any { it in rest }) continue
            val c = clean(rest)!!.trim(); if (seen.add(pattern(c))) out += c }
        return out.asReversed()
    }
    private val line = Regex("^([0-9a-f]{4}:)*(err:\\w+:\\w+ |err: |wine: Unhandled )")
    /** How a game written in Java says that it failed: the error, or the part it crashed in. */
    private val javaSays = Regex("^(Exception in thread |Caused by: |#\\s+EXCEPTION_|# [CVJjv]\\s+\\S)")
    /** Whether the log says that the game crashed. Java deals with its crashes itself, so Wine does not see them. */
    fun crashed(log: String) = "wine: Unhandled" in log || "# A fatal error has been detected by the Java Runtime" in log
    /** On every phone, also when all is well. */
    private val noise = listOf("EDID", "display metadata")
    /** The end of a log is what counts, and all that is read. */
    fun tail(f: File): String = runCatching { java.io.RandomAccessFile(f, "r").use { r -> val n = minOf(r.length(), 262_144L).toInt(); r.seek(r.length() - n); String(ByteArray(n).also(r::readFully)) } }.getOrDefault("")
    /** The same line with other numbers in it is the same line. */
    private fun pattern(s: String) = s.replace(Regex("(0x)?[0-9A-Fa-f]*\\d[0-9A-Fa-f]*"), "#").take(80)

    /** What a report from this phone looks like at the developer's. What happened is made up, everything else is real. */
    fun example(kinds: Set<Kind>): Draft {
        val all = kinds.none { it == Kind.Crashes || it == Kind.Problems || it == Kind.Speed }; val number = if (all || Kind.Number in kinds) mapOf("number" to (now().number ?: "3f6c1b52-8a0e-4d7b-9c41-2e5d90a7f418")) else emptyMap()
        val rest = mapOf("steps" to listOf("Opens, 95 s before", "Prepares, 12 s before", "Starts, 9 s before"), "settings" to settings())
        val times = if (all || Kind.Speed in kinds) mapOf("times" to listOf("Open Medium, 0.9 s", "Start a game, 31 s (Windows 12 s, Game 19 s)", "Open a page, Shop, 0.4 s")) else emptyMap()
        if (!all && Kind.Problems !in kinds && Kind.Crashes !in kinds) return Draft("Start a game", phone().filterKeys { it in measured } + number, times)
        if (!all && Kind.Problems !in kinds) return Draft("IllegalStateException", phone() + number, mapOf("error" to listOf("Index 7 out of bounds for length 3"), "place" to listOf("Flow.kt, line 122", "Pages.kt, line 80")) + times + rest)
        return Draft("A Windows game ended right after it started", phone() + power() + number + mapOf("code" to "5", "after" to "9 s") + (if (all || Kind.Names in kinds) mapOf("app" to t("The game’s name", "Name des Spiels"), "steam" to "123456") else emptyMap()),
            mapOf("log" to listOf("err:module:import_dll Library vcruntime140.dll not found")) + times + rest)
    }

    /** Only what is listed in `names`, the place in the code, the version and the system stays. Whatever cannot be cleaned is not sent. */
    fun strip(e: SentryEvent, number: String? = null, extra: Draft? = null): SentryEvent? = runCatching {
        val own = e.getTag("kind") != null
        @Suppress("UNCHECKED_CAST") val more = (if (own) e.contexts["medium"] as? Map<String, List<String>> else null) ?: extra?.more
        // The system would tell its exact build; the version is enough.
        val os = e.contexts.operatingSystem?.let { o -> io.sentry.protocol.OperatingSystem().apply { name = o.name; version = o.version } }
        e.user = number?.let { User().apply { id = it } }; e.serverName = null; e.request = null; e.breadcrumbs = null; e.transaction = null; e.extras = null
        if (!own) e.message = null
        if (e.getTag("kind") == "byhand") e.threads = null
        val tags = (extra?.tags.orEmpty() + e.tags.orEmpty()).filterKeys { k -> k == "kind" || k != "number" && names.any { it.first == k } }
        e.tags = tags.mapValues { (k, v) -> if (k == "steam") v.filter(Char::isDigit).take(8) else clean(v)!! }
        val film = e.contexts["replay"]   // the number of the recording that belongs to it, if there is one
        for (k in e.contexts.keys().toList()) e.contexts.remove(k)
        if (film != null) e.contexts.put("replay", film)
        if (os != null) e.contexts.setOperatingSystem(os)
        if (more != null) e.contexts.put("medium", more.filterKeys { k -> names.any { it.first == k } }.mapValues { (_, v) -> v.map { clean(it) } })
        for (x in e.exceptions.orEmpty()) { x.value = clean(x.value); x.mechanism?.data = null; strip(x.stacktrace) }
        for (t in e.threads.orEmpty()) strip(t.stacktrace)
        e
    }.getOrNull()
    /** A recording: its pictures are covered before they are kept; around them stands only which kind of phone it was. */
    fun strip(r: io.sentry.SentryReplayEvent, phone: Map<String, String>, number: String?): io.sentry.SentryReplayEvent {
        val os = r.contexts.operatingSystem?.let { o -> io.sentry.protocol.OperatingSystem().apply { name = o.name; version = o.version } }
        r.user = number?.let { User().apply { id = it } }; r.serverName = null; r.request = null; r.breadcrumbs = null; r.extras = null; r.urls = emptyList(); r.segmentNames = null
        r.tags = mapOf("kind" to "replay") + phone.filterKeys { it in measured }
        for (k in r.contexts.keys().toList()) r.contexts.remove(k)
        if (os != null) r.contexts.setOperatingSystem(os)
        return r
    }
    /** What goes along with a time. */
    private val measured = setOf("model", "cpu", "ram")
    /** How long something took: what it was, on which kind of phone, and nothing that happened meanwhile. */
    fun strip(x: io.sentry.protocol.SentryTransaction, phone: Map<String, String>, number: String?): io.sentry.protocol.SentryTransaction? {
        if (x.transaction !in Timing.kinds || x.spans.any { it.description !in Timing.steps }) return null
        val os = x.contexts.operatingSystem?.let { o -> io.sentry.protocol.OperatingSystem().apply { name = o.name; version = o.version } }; val trace = x.contexts.trace
        x.user = number?.let { User().apply { id = it } }; x.serverName = null; x.request = null; x.breadcrumbs = null; x.extras = null
        x.tags = mapOf("kind" to "speed") + phone.filterKeys { it in measured }
        for (k in x.contexts.keys().toList()) x.contexts.remove(k)
        if (os != null) x.contexts.setOperatingSystem(os)
        if (trace != null) { trace.data.clear(); x.contexts.setTrace(trace) }
        for (s in x.spans) s.data = emptyMap()
        return x
    }
    private fun strip(s: SentryStackTrace?) { for (f in s?.frames.orEmpty()) { f.absPath = null; f.vars = null } }

    /** A message without what could name somebody or their games: quotes, paths, links, addresses, long numbers. */
    fun clean(text: String?, most: Int = 300): String? = text?.let { rules.fold(it) { t, (from, to) -> from.replace(t, to) }.take(most) }
    private val rules = listOf(
        Regex("""[A-Za-z][A-Za-z0-9+.\-]*://\S+""") to "<link>",
        Regex("""[^\s@]+@[^\s@]+\.[^\s@]+""") to "<address>",
        // From the first quotation mark of a line to its last: a name may hold one itself.
        Regex("""(?<!\w)['"„“”‘‚«»`].*['"“”’‘»«`](?!\w)""") to "<text>",
        // Names hold spaces, so nobody knows where a path ends: the rest of the line goes.
        Regex("""(?<!\w)([A-Za-z]:[\\/]|\\\\|~?/(?=\S)).*""") to "<path>",
        Regex("""(?<![0-9A-Fa-fxX])\d{5,}""") to "<number>")
}

/** The graphics chip and its driver, asked once. */
object Chip {
    val now: Pair<String, String> by lazy { runCatching(::read).getOrDefault("?" to "?") }
    private fun read(): Pair<String, String> {
        val e = android.opengl.EGL14.eglGetDisplay(0); val v = IntArray(2); android.opengl.EGL14.eglInitialize(e, v, 0, v, 1)
        val c = arrayOfNulls<android.opengl.EGLConfig>(1); val n = IntArray(1); val end = android.opengl.EGL14.EGL_NONE
        android.opengl.EGL14.eglChooseConfig(e, intArrayOf(android.opengl.EGL14.EGL_RENDERABLE_TYPE, 4, android.opengl.EGL14.EGL_SURFACE_TYPE, android.opengl.EGL14.EGL_PBUFFER_BIT, end), 0, c, 0, 1, n, 0)
        val x = android.opengl.EGL14.eglCreateContext(e, c[0], android.opengl.EGL14.EGL_NO_CONTEXT, intArrayOf(android.opengl.EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, end), 0)
        val s = android.opengl.EGL14.eglCreatePbufferSurface(e, c[0], intArrayOf(android.opengl.EGL14.EGL_WIDTH, 1, android.opengl.EGL14.EGL_HEIGHT, 1, end), 0)
        // What was current on this thread before stays so.
        val before = Triple(android.opengl.EGL14.eglGetCurrentSurface(android.opengl.EGL14.EGL_DRAW), android.opengl.EGL14.eglGetCurrentSurface(android.opengl.EGL14.EGL_READ), android.opengl.EGL14.eglGetCurrentContext())
        android.opengl.EGL14.eglMakeCurrent(e, s, s, x)
        val chip = android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_RENDERER) ?: "?"; val driver = driver(android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_VERSION) ?: "?")
        android.opengl.EGL14.eglMakeCurrent(e, before.first, before.second, before.third); android.opengl.EGL14.eglDestroySurface(e, s); android.opengl.EGL14.eglDestroyContext(e, x)
        return chip.take(40) to driver
    }
    /** "OpenGL ES 3.2 V@0800.78 (GIT@…)" → "0800.78"; "OpenGL ES 3.2 v1.r38p1-01eac0…" → "v1.r38p1". */
    fun driver(s: String) = Regex("V@([\\d.]+)").find(s)?.groupValues?.get(1) ?: Regex("v\\d[\\w.]*").find(s)?.value?.take(24) ?: s.removePrefix("OpenGL ES ").take(24)
}
