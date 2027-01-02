package app.medium.companion

import android.app.ActivityManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.provider.Settings
import androidx.compose.runtime.*
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/** What a release says about the Android app. */
data class Release(val version: String, val code: Long, val size: Long, val sha256: String, val en: String, val de: String, val news: List<Point> = emptyList()) {
    /** What is new as a list: an icon and, in each language, a title and a sentence. Older releases only have the text. */
    data class Point(val icon: String, val en: Pair<String, String>, val de: Pair<String, String>)
}

/** The parts that need no phone: reading the release's file, the rules, and fetching the package. */
object Updates {
    const val Site = "https://github.com/cinnamonwastaken/medium/releases/latest/download/"
    const val Name = "Medium-Android.apk"
    const val Listed = "medium-update.json"
    const val Most = 64 * 1024
    const val Largest = 1L shl 30
    const val Day = 24 * 3600_000L
    const val Hour = 3600_000L

    fun allowed(u: URL) = u.protocol == "https" && u.userInfo == null && (u.port == -1 || u.port == 443) && u.host.lowercase().let { it == "github.com" || it.endsWith(".githubusercontent.com") }

    fun parse(text: String): Release? = runCatching {
        require(text.toByteArray().size <= Most)
        val all = Json(text).all() as Map<*, *>; require(all["format"] == 1L)
        val a = all["android"] as Map<*, *>; require(a["file"] == Name)
        val version = a["version"] as String; require(version.length <= 20 && Regex("\\d+(\\.\\d+){1,3}").matches(version))
        val code = a["code"] as Long; require(code > 0)
        val size = a["size"] as Long; require(size in 1..Largest)
        val sum = (a["sha256"] as String).lowercase(); require(Regex("[0-9a-f]{64}").matches(sum))
        val notes = all["notes"] as? Map<*, *>
        Release(version, code, size, sum, (notes?.get("en") as? String).orEmpty().take(1500), (notes?.get("de") as? String).orEmpty().take(1500),
            (all["news"] as? List<*>).orEmpty().mapNotNull { i ->
                i as? Map<*, *> ?: return@mapNotNull null
                if ((i["in"] as? List<*>)?.contains("android") == false) return@mapNotNull null
                fun words(l: String) = (i[l] as? List<*>)?.takeIf { it.size == 2 }?.let { w -> ((w[0] as? String) ?: return@let null).take(80) to ((w[1] as? String) ?: return@let null).take(300) }
                Release.Point((i["icon"] as? String).orEmpty().takeIf { Regex("[a-z0-9.]{1,60}").matches(it) } ?: "sparkles", words("en") ?: return@mapNotNull null, words("de") ?: return@mapNotNull null)
            }.take(8))
    }.getOrNull()

    fun newer(r: Release, own: Long) = r.code > own
    /** So much time has passed, a day where nothing else is said. A clock that was set back does not stop it for good. */
    fun due(now: Long, last: Long, every: Long = Day) = now - last >= every || now < last
    /** The pop-up may come on its own: not skipped, and not put off within the last day. A newer version asks at once. */
    fun asks(code: Long, skipped: Long, later: Long, until: Long, now: Long) = code != skipped && (code != later || now >= until)

    fun file(dir: File, r: Release) = File(dir, "Medium-${r.code}-${r.sha256.take(8)}.apk")
    /** Away with packages that are not newer than the app in use, and with anything that is not the wanted release's. */
    fun tidy(dir: File, own: Long, wanted: Release?) {
        for (f in dir.listFiles().orEmpty()) {
            val code = Regex("Medium-(\\d+)-.*").matchEntire(f.name)?.groupValues?.get(1)?.toLongOrNull()
            if (code == null || code <= own || wanted != null && !f.name.startsWith(file(dir, wanted).name)) f.delete()
        }
    }

    fun sum(f: File): String {
        val d = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { i -> val b = ByteArray(1 shl 16); while (true) { val n = i.read(b); if (n < 0) break; d.update(b, 0, n) } }
        return d.digest().joinToString("") { "%02x".format(it) }
    }

    /** An answer to "from this byte on": where it really starts, and its bytes. */
    class Answer(val code: Int, val from: Long, val body: InputStream)
    /** The file is not what the release said. */
    class Wrong : IOException("not the file of the release")

    /** Brings the package here and goes on where an earlier try stopped. Only a file of the right size and sum gets the final name. */
    fun fetch(dir: File, r: Release, open: (Long) -> Answer, stopped: () -> Boolean, tell: (Long) -> Unit): File {
        val whole = file(dir, r)
        if (whole.isFile && whole.length() == r.size && sum(whole) == r.sha256) return whole
        whole.delete(); dir.mkdirs()
        val part = File(whole.path + ".part")
        if (part.length() > r.size) part.delete()
        var have = part.length()
        if (have < r.size) {
            val a = open(have)
            a.body.use { body ->
                if (a.code == 416) { part.delete(); throw IOException("range") }
                if (a.code == 206 && a.from != have || a.code != 200 && a.code != 206) throw IOException("status ${a.code}")
                if (a.code == 200) have = 0
                FileOutputStream(part, have > 0).use { out ->
                    val b = ByteArray(1 shl 16)
                    while (true) {
                        if (stopped()) throw IOException("stopped")
                        val n = body.read(b); if (n < 0) break
                        have += n
                        if (have > r.size) { out.close(); part.delete(); throw Wrong() }
                        out.write(b, 0, n); tell(have)
                    }
                }
            }
        }
        if (part.length() != r.size) throw IOException("cut off")
        if (sum(part) != r.sha256) { part.delete(); throw Wrong() }
        if (!part.renameTo(whole)) throw IOException("rename")
        return whole
    }

    /** Just enough of JSON for one small file, so that it can be tested without a phone. */
    internal class Json(val s: String) {
        var i = 0; var deep = 0
        fun all(): Any? = value().also { space(); require(i == s.length) }
        private fun space() { while (i < s.length && s[i] in " \t\r\n") i++ }
        private fun take(c: Char): Boolean { space(); return (i < s.length && s[i] == c).also { if (it) i++ } }
        private fun value(): Any? {
            space(); require(deep < 8)
            if (take('{')) { deep++; val m = HashMap<String, Any?>(); if (!take('}')) { do { require(take('"')); val k = string(); require(take(':')); m[k] = value() } while (take(',')); require(take('}')) }; deep--; return m }
            if (take('[')) { deep++; val l = ArrayList<Any?>(); if (!take(']')) { do l.add(value()) while (take(',')); require(take(']')) }; deep--; return l }
            if (take('"')) return string()
            val start = i; while (i < s.length && s[i] !in ",}] \t\r\n") i++
            return when (val w = s.substring(start, i)) { "true" -> true; "false" -> false; "null" -> null; else -> w.toLongOrNull() ?: w.toDouble() }
        }
        private fun string(): String {
            val b = StringBuilder()
            while (true) {
                var c = s[i++]
                if (c == '"') return b.toString()
                if (c == '\\') { c = s[i++]; c = when (c) { 'n' -> '\n'; 't' -> '\t'; 'r' -> '\r'; 'b' -> '\b'; 'f' -> 12.toChar(); 'u' -> s.substring(i, i + 4).toInt(16).toChar().also { i += 4 }; '"', '\\', '/' -> c; else -> throw IllegalArgumentException() } }
                b.append(c)
            }
        }
    }
}

/** Updates inside Medium: looks at every start and every hour, asks, and hands the package to Android. Nothing installs without a press. */
object Update {
    enum class Phase { Idle, Allow, Loading, Waiting }
    var found by mutableStateOf<Release?>(null); private set
    /** The pop-up is wanted; MainActivity shows it when nothing else is in the way. */
    var show by mutableStateOf(false); private set
    var phase by mutableStateOf(Phase.Idle); private set
    var done by mutableLongStateOf(0L); private set
    var say by mutableStateOf<String?>(null); private set
    var looking by mutableStateOf(false); private set
    var on by mutableStateOf(true); private set

    private val p get() = App.now.getSharedPreferences("medium", Context.MODE_PRIVATE)
    private val dir get() = File(App.now.cacheDir, "update")
    private val installer get() = App.now.packageManager.packageInstaller
    private val info get() = App.now.packageManager.getPackageInfo(App.now.packageName, 0)
    val version get() = info.versionName.orEmpty()
    private val own get() = info.longVersionCode
    private val debug get() = App.now.packageName.endsWith(".dev")
    private var front = false
    private var session = -1
    private var question: Intent? = null   // Android's own question, waiting for the app to be in front
    private var sent = false
    private var starts = true

    private class Run { @Volatile var stop = false; @Volatile var line: HttpURLConnection? = null }
    private var run: Run? = null
    private val one = Any()

    fun load() {
        on = p.getBoolean("update.on", true)
        if (phase != Phase.Idle) return
        found = p.getString("update.found", null)?.let(Updates::parse)?.takeIf { Updates.newer(it, own) }
        val wanted = found; val code = own
        Thread { synchronized(one) { if (run == null) Updates.tidy(dir, code, wanted) } }.start()
    }
    fun looks(yes: Boolean) { on = yes; p.edit().putBoolean("update.on", yes).apply() }

    private fun playing() = App.now.getSystemService(ActivityManager::class.java).runningAppProcesses.orEmpty().any { it.processName.endsWith(":windows") }
    private fun hindrance(): String? = when {
        playing() || Nav.playing -> t("End the game first, then update.", "Beende erst das Spiel, dann aktualisiere.")
        Here.busy -> t("A game is still on its way to this phone. Update after that.", "Ein Spiel wird noch auf dieses Handy geladen. Aktualisiere danach.")
        else -> null
    }

    /** The look by itself, now and then while Medium is in front. */
    fun tick() {
        if (debug || !on || !front || phase != Phase.Idle || playing()) return
        if (starts || Updates.due(System.currentTimeMillis(), p.getLong("update.looked", 0), Updates.Hour)) { starts = false; ask(false) } else offer()
    }
    private fun offer() {
        val r = found ?: return
        if (Updates.asks(r.code, p.getLong("update.skip", 0), p.getLong("update.later", 0), p.getLong("update.after", 0), System.currentTimeMillis())) show = true
    }

    fun ask(byHand: Boolean) {
        if (looking || phase != Phase.Idle) return
        looking = true; say = null
        Thread {
            var answered = false
            val r = runCatching {
                val c = line(Updates.Site + Updates.Listed, 0, null)
                try {
                    answered = true
                    if (c.responseCode != 200) throw IOException("status ${c.responseCode}")
                    val bytes = c.inputStream.use { i -> val b = ByteArray(Updates.Most + 1); var n = 0; while (n < b.size) { val m = i.read(b, n, b.size - n); if (m < 0) break; n += m }; b.copyOf(n) }
                    String(bytes).let { s -> Updates.parse(s)?.let { it to s } }
                } finally { c.disconnect() }
            }.getOrNull()
            ui {
                looking = false
                if (answered) p.edit().putLong("update.looked", System.currentTimeMillis()).apply()
                when {
                    r == null -> if (byHand) say = t("Medium could not look for updates right now.", "Medium konnte gerade nicht nach Updates sehen.") else if (on) offer()   // one that is known already
                    !Updates.newer(r.first, own) -> { found = null; p.edit().remove("update.found").apply(); if (byHand) say = t("Medium is up to date.", "Medium ist auf dem neuesten Stand.") }
                    else -> { found = r.first; p.edit().putString("update.found", r.second).apply(); if (byHand) show = true else if (on) offer() }
                }
            }
        }.start()
    }

    /** Follows redirects itself, so that none leads anywhere else. Nothing about the phone goes along. */
    private fun line(url: String, from: Long, r: Run?): HttpURLConnection {
        var u = URL(url)
        repeat(6) {
            if (!Updates.allowed(u)) throw IOException("not allowed")
            val c = u.openConnection() as HttpURLConnection
            c.instanceFollowRedirects = false; c.connectTimeout = 8000; c.readTimeout = 20000
            c.setRequestProperty("User-Agent", "Medium"); c.setRequestProperty("Accept-Encoding", "identity")
            if (from > 0) c.setRequestProperty("Range", "bytes=$from-")
            r?.line = c
            if (c.responseCode !in listOf(301, 302, 303, 307, 308)) return c
            u = URL(u, c.getHeaderField("Location") ?: throw IOException("no way")); c.disconnect()
        }
        throw IOException("too many ways")
    }

    fun open() { say = null; show = true }
    fun later() { show = false; if (phase == Phase.Idle) p.edit().putLong("update.after", System.currentTimeMillis() + Updates.Day).putLong("update.later", found?.code ?: 0).apply() }
    fun skip() { show = false; found?.let { p.edit().putLong("update.skip", it.code).apply() } }

    /** The press on "Update". */
    fun start() {
        val r = found ?: return
        if (phase == Phase.Loading || phase == Phase.Waiting) return
        hindrance()?.let { phase = Phase.Idle; fail(it); return }
        say = null
        if (!App.now.packageManager.canRequestPackageInstalls()) { phase = Phase.Allow; sent = false; return }
        if (App.now.cacheDir.usableSpace < 3 * r.size) { phase = Phase.Idle; fail(t("There is not enough free space on the phone for the update.", "Auf dem Handy ist nicht genug Platz für das Update.")); return }
        phase = Phase.Loading; done = 0
        val mine = Run(); run = mine
        Thread({
            var shown = 0L
            val result = runCatching {
                synchronized(one) {
                    Updates.fetch(dir, r, { from ->
                        val c = line(Updates.Site + Updates.Name, from, mine); val code = c.responseCode
                        val begin = c.getHeaderField("Content-Range")?.let { Regex("bytes (\\d+)-").find(it)?.groupValues?.get(1)?.toLongOrNull() } ?: -1L
                        Updates.Answer(code, begin, if (code == 200 || code == 206) c.inputStream else ByteArray(0).inputStream())
                    }, { mine.stop }, { n -> val now = System.nanoTime(); if (now - shown > 200_000_000 || n == r.size) { shown = now; ui { if (run === mine) done = n } } })
                }
            }
            mine.line?.disconnect()
            ui {
                if (run !== mine) return@ui
                run = null
                val file = result.getOrNull()
                if (file != null) install(file)
                else {
                    phase = Phase.Idle
                    if (result.exceptionOrNull() is Updates.Wrong) {
                        // The release changed, or the file is damaged: look again.
                        found = null; p.edit().remove("update.found").remove("update.looked").apply()
                        fail(t("The file did not match the release, so Medium threw it away. Look for updates again.", "Die Datei passte nicht zur Version, deshalb hat Medium sie verworfen. Sieh noch einmal nach Updates."))
                    } else fail(t("The download stopped. Press Update again: what is here already stays.", "Der Download wurde unterbrochen. Drück noch einmal auf Aktualisieren: Was schon da ist, bleibt."))
                }
            }
        }, "medium-update").start()
    }

    fun cancel() {
        run?.let { r -> r.stop = true; Thread { r.line?.disconnect() }.start() }; run = null
        val s = session; session = -1; question = null
        if (s >= 0) runCatching { installer.abandonSession(s) }
        phase = Phase.Idle; say = null
    }

    private fun fail(s: String) { say = s; if (!show && !Nav.settings) Shelf.note = s }

    private fun install(file: File) {
        hindrance()?.let { phase = Phase.Idle; fail(it); return }
        phase = Phase.Waiting; question = null
        val context = App.now
        val mine = Run(); run = mine
        Thread {
            var id = -1
            val e = runCatching {
                val i = installer
                for (old in i.mySessions) runCatching { i.abandonSession(old.sessionId) }
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setAppPackageName(context.packageName); params.setSize(file.length())
                id = i.createSession(params)
                i.openSession(id).use { s ->
                    s.openWrite("Medium", 0, file.length()).use { out -> file.inputStream().use { it.copyTo(out, 1 shl 16) }; s.fsync(out) }
                    var go = false
                    // Cancelled while it was being written: then it is not handed over.
                    val wait = java.util.concurrent.CountDownLatch(1)
                    ui { go = run === mine; if (go) session = id; wait.countDown() }
                    wait.await()
                    if (!go) throw IOException("cancelled")
                    // Mutable, because Android writes its answer into it; the receiver is named and not exported.
                    s.commit(PendingIntent.getBroadcast(context, id, Intent(context, UpdateStatus::class.java), PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT).intentSender)
                }
            }.exceptionOrNull()
            if (e != null) {
                android.util.Log.i("Medium", "update: $e")
                if (id >= 0) runCatching { installer.abandonSession(id) }
                ui { if (run === mine) { phase = Phase.Idle; session = -1; fail(t("Android could not take the update. Medium stays as it is.", "Android konnte das Update nicht annehmen. Medium bleibt, wie es ist.")) } }
            }
        }.start()
    }

    /** Android's answer. */
    fun status(i: Intent) {
        val id = i.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        // An answer about one that was given up.
        if (id != session) return
        val status = i.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            question = if (android.os.Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java) else @Suppress("DEPRECATION") i.getParcelableExtra(Intent.EXTRA_INTENT)
            if (front) pass()
            return
        }
        session = -1; question = null; phase = Phase.Idle
        if (status == PackageInstaller.STATUS_SUCCESS) { found = null; show = false; p.edit().remove("update.found").apply(); dir.deleteRecursively(); return }
        android.util.Log.i("Medium", "update: $status ${i.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
        fail(when (status) {
            PackageInstaller.STATUS_FAILURE_ABORTED -> t("Not updated. Medium stays as it is.", "Nicht aktualisiert. Medium bleibt, wie es ist.")
            PackageInstaller.STATUS_FAILURE_CONFLICT, PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> t("Android will not put this update over your Medium: it is signed differently or does not fit this phone. Nothing changed.", "Android legt dieses Update nicht über dein Medium: Es ist anders signiert oder passt nicht zu diesem Handy. Nichts hat sich geändert.")
            PackageInstaller.STATUS_FAILURE_STORAGE -> t("There is not enough free space on the phone for the update.", "Auf dem Handy ist nicht genug Platz für das Update.")
            PackageInstaller.STATUS_FAILURE_BLOCKED -> t("This phone stopped the installation. Medium stays as it is.", "Dieses Handy hat die Installation angehalten. Medium bleibt, wie es ist.")
            else -> t("Android could not install the update. Medium stays as it is.", "Android konnte das Update nicht installieren. Medium bleibt, wie es ist.")
        })
    }
    private fun pass() {
        val q = question ?: return; question = null
        runCatching { App.now.startActivity(q.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.onFailure { cancel(); fail(t("Android could not install the update. Medium stays as it is.", "Android konnte das Update nicht installieren. Medium bleibt, wie es ist.")) }
    }

    /** Android's page where Medium is allowed to install its updates. */
    fun allow() {
        sent = true
        runCatching { App.now.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${App.now.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }
    fun front(here: Boolean) {
        front = here
        if (!here) return
        pass()
        if (phase == Phase.Allow && sent && App.now.packageManager.canRequestPackageInstalls()) start()
        if (!starts) tick()   // back in Medium after a while
    }
}

class UpdateStatus : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) = Update.status(i)
}
