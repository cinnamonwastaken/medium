package app.medium.companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import org.winehq.wine.WineActivity
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** A Windows game that lies on this phone. `exe` is the way to its program inside the game's folder. `of`: the same game in Medium on the computer. */
data class Own(val id: String, val name: String, val app: Int?, val exe: String, val args: String, val bytes: Long, val of: String?, val last: Long = 0, val min: Int = 0, val steam: Boolean = false, val unfinished: Boolean = false) {
    /** Came from Steam onto this phone: Steam also brings its updates. */
    val fromSteam get() = id.startsWith("s")
    fun json(): JSONObject = JSONObject().put("id", id).put("name", name).put("app", app ?: 0).put("exe", exe).put("args", args).put("bytes", bytes).put("of", of ?: "").put("last", last).put("min", min).put("steam", steam).put("unfinished", unfinished)
    val game get() = Game("here:$id", app, name, min, true, false, false, last)
    companion object { fun of(o: JSONObject) = Own(o.getString("id"), o.getString("name"), o.optInt("app").takeIf { it > 0 }, o.getString("exe"), o.optString("args"), o.optLong("bytes"), o.text("of"), o.optLong("last"), o.optInt("min"), o.optBoolean("steam"), o.optBoolean("unfinished")) }
}
data class Copying(val of: String, val name: String, val done: Long, val total: Long) { val part get() = if (total > 0) (done.toDouble() / total).toFloat().coerceIn(0f, 1f) else 0f }

/** The games on this phone. */
object Here {
    var games by mutableStateOf<List<Own>>(emptyList()); private set
    /** The truth, changed only under the lock: the copy's thread and the main thread both do. `games` follows for the screen. */
    @Volatile private var list = emptyList<Own>()
    var copying by mutableStateOf<Copying?>(null); private set
    /** The copy that has just arrived, for the tick above the bar. */
    var arrived by mutableStateOf<Copying?>(null)
    @Volatile private var stop = false
    private val file get() = File(App.now.filesDir, "here.json")
    private val played get() = File(App.now.filesDir, "played")

    @Synchronized fun load() {
        var all = runCatching { JSONArray(file.readText()).objects().map(Own::of) }.getOrDefault(emptyList())
        // What the game's own window noted when it ended: "id minutes".
        val lines = runCatching { played.readLines() }.getOrDefault(emptyList())
        if (lines.isNotEmpty()) { played.delete(); for (l in lines) { val (id, m) = l.split(' ').takeIf { it.size == 2 } ?: continue; all = all.map { if (it.id == id) it.copy(min = it.min + (m.toIntOrNull() ?: 0)) else it } }; write(all) }
        list = all; ui { games = list }
    }
    private fun write(all: List<Own>) { val t = File(file.path + ".new"); t.writeText(JSONArray(all.map { it.json() }).toString()); t.renameTo(file) }
    @Synchronized private fun set(change: (List<Own>) -> List<Own>) { list = change(list); write(list); ui { games = list } }

    fun of(g: Game?): Own? = g?.let { games.firstOrNull { o -> "here:${o.id}" == g.id || o.of == g.id || o.app != null && o.app == g.app } }
    /** Both libraries as one: a game that is here and on the computer shows once. */
    fun all(): List<Game> {
        val far = Shelf.games.mapNotNull { it.app }.toHashSet(); val steam = Me.games.associateBy { it.app }
        // The computer's entry knows more; the account's fills in what is missing there.
        val every = Shelf.games.map { g -> steam[g.app]?.let { s -> g.copy(min = maxOf(g.min, s.min), last = maxOf(g.last, s.last)) } ?: g } + Me.games.filter { it.app !in far }
        val byId = every.associateBy { it.id }; val byApp = every.filter { it.app != null }.associateBy { it.app }
        val own = games.associateWith { o -> byId[o.of] ?: o.app?.let { byApp[it] } }; val taken = own.values.mapNotNull { it?.id }.toHashSet()
        return (own.map { (o, g) -> g?.copy(installed = true, last = maxOf(g.last, o.last), min = maxOf(g.min, o.min)) ?: o.game } + every.filter { it.id !in taken }).sortedWith(compareByDescending<Game> { it.last }.thenByDescending { it.min }.thenBy { it.name.lowercase() }).distinctBy { it.id } }

    private val now get() = File(App.now.filesDir, "playing")
    /** The game whose window is open right now. */
    private fun isPlaying(id: String) = runCatching { now.readText() }.getOrNull() == id && App.now.getSystemService(android.app.ActivityManager::class.java).runningAppProcesses.orEmpty().any { it.processName.endsWith(":windows") }
    /** Wine waits for ever on a program that is none, so it is looked at first: "MZ", and "PE" where the header points to. Older kinds of programs are left to Wine. */
    fun check(c: android.content.Context, program: String?) {
        if (program == null || !program.startsWith("g:\\") || !program.endsWith(".exe", true)) return
        val f = File(c.filesDir, "games/" + program.substring(3).replace('\\', '/'))
        if (f.isFile && !isProgram(f)) throw Trouble(t("This program file is damaged or not made for Windows.", "Diese Programmdatei ist beschädigt oder nicht für Windows gemacht."))
    }
    fun isProgram(f: File): Boolean = runCatching { java.io.RandomAccessFile(f, "r").use { r ->
        if (r.length() < 64 || r.read() != 'M'.code || r.read() != 'Z'.code) return false
        r.seek(60); val at = Integer.reverseBytes(r.readInt()).toLong(); if (at < 4 || at + 2 > r.length()) return@use false
        r.seek(at); r.read() in listOf('P'.code, 'N'.code) && r.read() == 'E'.code
    } }.getOrDefault(true)
    fun play(o: Own) {
        val c = App.now; val tune = Tunes.of(o.id); if (!isPlaying(o.id)) runCatching { now.writeText(o.id) }; set { l -> l.map { if (it.id == o.id) it.copy(last = System.currentTimeMillis() / 1000) else it } }
        c.startActivity(Intent(c, WineActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra(WineActivity.EXTRA_PROGRAM, "g:\\${o.id}\\${o.exe.replace('/', '\\')}").putExtra(WineActivity.EXTRA_ARGUMENTS, words(tune.args ?: o.args).toTypedArray())
            .putExtra(WineActivity.EXTRA_NAME, o.name).putExtra(WineActivity.EXTRA_APP, o.app ?: 0).putExtra(WineActivity.EXTRA_ID, o.id)
            .putExtra(WineActivity.EXTRA_LINES, tune.lines).putExtra(WineActivity.EXTRA_ENVIRONMENT, tune.environment().toTypedArray()))
    }
    fun choose(o: Own, exe: String) = set { l -> l.map { if (it.id == o.id) it.copy(exe = exe) else it } }
    fun remove(o: Own) {
        if (isPlaying(o.id)) { Shelf.note = t("End the game first.", "Beende erst das Spiel."); return }
        set { l -> l.filter { it.id != o.id } }; Tunes.drop(o.id); throwAway(o.id)
    }
    /** Renamed at once, so that a new copy of the same game never meets the old one's files; the rest takes its time. */
    private fun throwAway(id: String) { val f = File(Windows.games(App.now), id); File(f.path + ".list").delete(); File(f.path + ".have").delete(); File(f.path + ".files").delete(); val t = File(f.parentFile, ".trash-$id-${System.nanoTime()}"); if (f.renameTo(t)) Thread { t.deleteRecursively() }.start() }
    /** What an interrupted removal or copy left behind. Half a game from the computer stays: its copy goes on there. */
    fun tidy() { val own = list.map { it.id }.toSet(); for (f in Windows.games(App.now).listFiles().orEmpty()) if (f.name.startsWith(".trash-") || f.name.startsWith("f") && f.name !in own && !busy) f.deleteRecursively() }
    private fun folder(g: Game) = "g" + Wire.mac("medium".toByteArray(), g.id.toByteArray()).take(8).joinToString("") { "%02x".format(it) }
    /** A copy that was stopped on its way. */
    fun half(g: Game) = of(g) == null && copying == null && places(g).any { File(Windows.games(App.now), it).isDirectory }
    fun drop(g: Game) = places(g).forEach(::throwAway)
    private fun places(g: Game) = listOfNotNull(folder(g), g.app?.let { "s$it" })
    fun programs(o: Own): List<String> { val root = File(Windows.games(App.now), o.id); return root.walkTopDown().maxDepth(6).filter { it.isFile && it.extension.equals("exe", true) }.map { it.relativeTo(root).path }.filter(Programs::useful).sorted().take(12).toList() }

    fun cancel() { stop = true }
    /** Android gives a copy a few hours at most. */
    fun late() { stop = true; ui { Shelf.note = t("Android stopped the copy. Start it again: what is here already stays.", "Android hat das Kopieren angehalten. Starte es noch einmal: Was schon da ist, bleibt.") } }
    @Volatile var busy = false; private set
    /** One at a time, in a service, so that it goes on while the phone does something else. */
    private fun work(of: String, name: String, what: () -> Unit) {
        if (copying != null) { Shelf.note = t("One game after the other: wait until ${copying?.name} is here.", "Eins nach dem anderen: Warte, bis ${copying?.name} da ist."); return }
        stop = false; busy = true; copying = Copying(of, name, 0, 0); Step.note(Step.Copies)
        runCatching { App.now.startForegroundService(Intent(App.now, CopyService::class.java)) }
        Thread({
            // With the screen off the phone would fall asleep in the middle of it.
            val awake = App.now.getSystemService(android.os.PowerManager::class.java).newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "medium:copy")
            // And Wi-Fi would save power. From Android 14 on this holds only while the screen is on: Android has nothing else.
            @Suppress("DEPRECATION") val wifi = App.now.getSystemService(android.net.wifi.WifiManager::class.java).createWifiLock(android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF, "medium:copy")
            val e = runCatching { awake.acquire(6 * 3600_000L); wifi.acquire(); what() }.exceptionOrNull()
            runCatching { wifi.release() }; runCatching { awake.release() }
            Step.note(if (e == null) Step.Copied else Step.Fails)
            // A lost connection is nobody's fault, and what Medium already explains in words is no riddle.
            if (e != null && !stop && e !is Trouble && App.now.getSystemService(android.net.ConnectivityManager::class.java).activeNetwork != null) Reports.problem("A game could not be copied to the phone", e, name to Shelf.games.firstOrNull { it.id == of }?.app)
            ui { if (e == null) arrived = copying; copying = null; if (e != null && !stop) { android.util.Log.i("Medium", "copy: $e"); Shelf.note = (e as? Trouble)?.message ?: t("$name did not get here completely. Start it again: what is here already stays.", "$name ist nicht ganz angekommen. Starte es noch einmal: Was schon da ist, bleibt.") } }
            busy = false; CopyService.done(); Me.idle()
        }, "medium-copy").start()
    }
    class Trouble(s: String) : IOException(s)
    private var shown = 0L
    private fun tell(of: String, name: String, done: Long, total: Long) { val now = System.nanoTime(); if (now - shown > 250_000_000 || done == total) { shown = now; ui { if (copying != null) copying = Copying(of, name, done, total) }; CopyService.show(name, done, total) } }
    private fun room(need: Long) { if (App.now.filesDir.usableSpace < need + (1L shl 30)) throw Trouble(t("Not enough space on the phone: the game needs ${size(need)}.", "Zu wenig Platz auf dem Handy: Das Spiel braucht ${size(need)}.")) }
    fun size(b: Long) = if (b >= 1L shl 30) "%.1f GB".format(b / 1073741824.0) else "${b shr 20} MB"

    /**
     * Gets a game of one's own from Steam, or brings it up to date. `check`: looks at every file again.
     * Without Steam running beside it, games that insist on it do not start; Medium does not get around that.
     */
    fun steam(g: Game, check: Boolean = false) { val app = g.app ?: return; val old = of(g)?.takeIf { it.fromSteam }
        if (old != null && isPlaying(old.id)) { Shelf.note = t("End the game first.", "Beende erst das Spiel."); return }
        work(g.id, g.name) {
            val id = "s$app"; val root = File(Windows.games(App.now), id); if (check) File(root.path + ".have").delete()
            val cm = try { Me.line() } catch (e: SteamNo) { throw Trouble(if (Me.ended) t("Steam wants you to sign in again. You find it in the settings.", "Steam möchte, dass du dich neu anmeldest. Das geht in den Einstellungen.") else t("Steam does not let Medium in right now. Try again in a few minutes.", "Steam lässt Medium gerade nicht herein. Versuch es in ein paar Minuten noch einmal.")) }
            val plan = cm.info(listOf(app))[app]?.let { Depot.plan(app, it, Steam.lang) } ?: throw Trouble(t("Steam has no Windows version of this game.", "Von diesem Spiel gibt es bei Steam keine Windows-Version."))
            val files = try { Depot.fetch(cm, plan, root, { stop }, ::room, { a, b -> tell(g.id, g.name, a, b) }, change = { set { l -> l.map { if (it.id == id) it.copy(unfinished = true) else it } } }) } catch (e: SteamNo) { android.util.Log.i("Medium", "steam: $e"); throw Trouble(t("Steam does not hand out this game's files to your account.", "Steam gibt die Dateien dieses Spiels für dein Konto nicht heraus.")) }
            val exe = plan.exe?.let { e -> files.firstOrNull { it.first.equals(e, true) }?.first } ?: Programs.best(files, g.name) ?: throw Trouble(t("Medium found no Windows program in this game.", "Medium hat in diesem Spiel kein Windows-Programm gefunden."))
            val talks = files.any { it.first.substringAfterLast('/').lowercase().let { n -> n == "steam_api.dll" || n == "steam_api64.dll" } }
            // What the user chose stays, as long as the file is still there.
            val kept = old?.exe?.takeIf { e -> files.any { it.first == e } }
            set { l -> l.filter { it.id != id } + Own(id, g.name, app, kept ?: exe, if (kept != null) old.args else plan.args, files.sumOf { it.second }, null, old?.last ?: 0, old?.min ?: 0, talks) }
            ui { Shelf.note = if (old != null) t("${g.name} is up to date.", "${g.name} ist auf dem neuesten Stand.") else t("${g.name} is on this phone now.", "${g.name} ist jetzt auf diesem Handy.") }
        } }

    /** Brings a game over from Medium on the computer. */
    fun fetch(g: Game) = work(g.id, g.name) {
        val id = folder(g)
        val root = File(Windows.games(App.now), id)
        Link.Copy().use { l ->
            root.mkdirs(); val m = l.list(g.id); val list = m.getJSONArray("list")
            class F(val n: Int, val to: File, val size: Long, val stamp: String)
            val files = (0 until list.length()).map { n -> val a = list.getJSONArray(n); F(n, inside(root, a.getString(0)), a.getLong(1), "${a.getLong(1)}:${a.optLong(2)}") }
            // Half a copy goes on, but not with files of another version: what has changed on the computer since comes anew.
            val notes = File(root.path + ".list"); val before = runCatching { JSONObject(notes.readText()) }.getOrNull()
            if (before != null) for ((i, f) in files.withIndex()) if (before.optString(list.getJSONArray(i).getString(0)) != f.stamp) { f.to.delete(); File(f.to.path + ".part").delete() }
            notes.writeText(JSONObject().apply { for ((i, f) in files.withIndex()) put(list.getJSONArray(i).getString(0), f.stamp) }.toString())
            val total = files.sumOf { it.size }; val have = files.associateWith { f -> if (f.to.length() >= f.size && f.to.isFile) f.size else 0L }
            room(total - have.values.sum()); var done = have.values.sum(); tell(g.id, g.name, done, total)
            for (f in files) {
                if (have.getValue(f) == f.size && f.to.exists()) continue
                f.to.parentFile!!.mkdirs(); val part = File(f.to.path + ".part"); var at = part.length().coerceAtMost(f.size)
                RandomAccessFile(part, "rw").use { o ->
                    o.setLength(at); o.seek(at); done += at; var asked = at
                    while (at < f.size) {
                        if (stop) throw IOException("stopped")
                        // Four pieces under way at once: waiting for each answer would cost half the speed.
                        while (asked < f.size && asked - at < 4L * PIECE) { val n = minOf(PIECE.toLong(), f.size - asked).toInt(); l.ask(f.n, asked, n); asked += n }
                        val d = l.piece(); if (d.size - 1 != minOf(PIECE.toLong(), f.size - at).toInt()) throw IOException("file changed"); o.write(d, 1, d.size - 1); at += d.size - 1; done += d.size - 1; tell(g.id, g.name, done, total)
                    }
                }
                swap(part, f.to)
            }
            val exe = m.optString("exe").ifEmpty { Programs.best(files.map { it.to.relativeTo(root.canonicalFile).path to it.size }, g.name) ?: throw Trouble(t("Medium found no Windows program in this game.", "Medium hat in diesem Spiel kein Windows-Programm gefunden.")) }.let { inside(root, it).relativeTo(root.canonicalFile).path }
            set { l -> l.filter { it.id != id } + Own(id, g.name, g.app, exe, m.optString("args"), total, g.id) }; notes.delete()
        }
        ui { Shelf.note = t("${g.name} is on this phone now.", "${g.name} ist jetzt auf diesem Handy.") }
    }
    private const val PIECE = 1 shl 20
    /** In one step: there is never a moment without the file that was there. */
    fun swap(new: File, to: File) { java.nio.file.Files.move(new.toPath(), to.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING, java.nio.file.StandardCopyOption.ATOMIC_MOVE) }
    /** Names come from another computer: they stay inside the game's folder. */
    fun inside(root: File, path: String): File { val f = File(root, path.replace('\\', '/')).canonicalFile; if (!f.path.startsWith(root.canonicalPath + "/")) throw IOException("bad path"); return f }

    /** A game's folder somewhere on the phone or on a drive plugged into it. */
    fun add(tree: Uri) {
        val r = App.now.contentResolver; val top = DocumentsContract.getTreeDocumentId(tree)
        // The permission outlives the window that asked for it.
        runCatching { r.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        val short = top.substringAfterLast(':').substringAfterLast('/').ifEmpty { t("Game", "Spiel") }
        work("folder", short) { try {
            val name = runCatching { r.query(DocumentsContract.buildDocumentUriUsingTree(tree, top), arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } }.getOrNull() ?: short
            class F(val doc: String, val path: String, val size: Long)
            val files = mutableListOf<F>()
            fun walk(doc: String, path: String, deep: Int) {
                if (stop) throw IOException("stopped"); if (deep > 24 || files.size > 200_000) throw Trouble(t("This folder is too big for one game.", "Dieser Ordner ist zu groß für ein Spiel."))
                val dirs = mutableListOf<Pair<String, String>>()
                r.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, doc), arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_SIZE), null, null, null)?.use { while (it.moveToNext()) {
                    val n = it.getString(1); if (it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) dirs += it.getString(0) to "$path$n/" else files += F(it.getString(0), path + n, it.getLong(3)) } }
                for ((d, p) in dirs) walk(d, p, deep + 1)
            }
            walk(top, "", 0)
            val exe = Programs.best(files.map { it.path to it.size }, name) ?: throw Trouble(t("There is no Windows program in this folder. Choose the folder of one game.", "In diesem Ordner liegt kein Windows-Programm. Wähle den Ordner eines Spiels."))
            val app = runCatching { kotlinx.coroutines.runBlocking { Steam.search(name) } }.getOrNull()?.firstOrNull { it.name.filter(Char::isLetterOrDigit).equals(name.filter(Char::isLetterOrDigit), true) }
            fun there() = app != null && list.any { it.app == app.app }
            fun twice() = Trouble(t("${app?.name} is on this phone already.", "${app?.name} ist schon auf diesem Handy."))
            // Asked before the copy, so that nobody waits gigabytes for this; and after it, for what came meanwhile.
            if (there()) throw twice()
            val total = files.sumOf { it.size }; room(total); var done = 0L
            val id = "f" + Wire.random(8).joinToString("") { "%02x".format(it) }; val root = File(Windows.games(App.now), id); val buf = ByteArray(1 shl 18)
            try {
                for (f in files) { val to = inside(root, f.path); to.parentFile!!.mkdirs()
                    (r.openInputStream(DocumentsContract.buildDocumentUriUsingTree(tree, f.doc)) ?: throw IOException("open")).use { i -> to.outputStream().use { o -> while (true) { if (stop) throw IOException("stopped"); val n = i.read(buf); if (n < 0) break; o.write(buf, 0, n); done += n; tell("folder", name, done, total) } } } }
            } catch (e: Exception) { root.deleteRecursively(); throw e }
            if (there()) { root.deleteRecursively(); throw twice() }
            set { it + Own(id, app?.name ?: name, app?.app, exe, "", total, null) }
            ui { Shelf.note = t("${app?.name ?: name} is on this phone now.", "${app?.name ?: name} ist jetzt auf diesem Handy.") }
        } finally { runCatching { r.releasePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION) } } }
    }

    /** Arguments as Windows cuts them: at spaces, except inside quotes. */
    fun words(s: String): List<String> { val out = mutableListOf<String>(); val b = StringBuilder(); var q = false; var any = false
        for (c in s) when { c == '"' -> { q = !q; any = true }; c.isWhitespace() && !q -> { if (any || b.isNotEmpty()) out += b.toString(); b.clear(); any = false }; else -> b.append(c) }
        if (any || b.isNotEmpty()) out += b.toString(); return out }
}

/** Which of a folder's programs is the game. */
object Programs {
    private val aside = Regex("unins|setup|install|redist|vc_?red|dxsetup|directx|dotnet|crash|report|handler|helper|cefsub|webhelper|updater|benchmark|easyanticheat|battleye|dxwebsetup|oalinst|ue4prereq|ueprereq|touchup|cleanup", RegexOption.IGNORE_CASE)
    fun useful(path: String) = !aside.containsMatchIn(path)
    fun best(files: List<Pair<String, Long>>, name: String): String? {
        fun plain(s: String) = s.lowercase().filter(Char::isLetterOrDigit)
        val dirs = files.mapNotNull { it.first.substringBeforeLast('/', "").ifEmpty { null } }.flatMap { d -> d.split('/').runningReduce { a, b -> "$a/$b" } }.toSet()
        val exes = files.filter { it.first.endsWith(".exe", true) }
        return (exes.filter { useful(it.first) }.ifEmpty { return null }).maxWithOrNull(compareBy({ (p, size) ->
            val base = p.dropLast(4); val file = plain(base.substringAfterLast('/')); val want = plain(name); var s = 0
            if ("${base}_Data" in dirs) s += 60                                  // Unity
            if (file.endsWith("win64shipping") || file.endsWith("win32shipping")) s += 55   // Unreal
            if (file == want) s += 40 else if (file.isNotEmpty() && want.isNotEmpty() && (want.startsWith(file) || file.startsWith(want))) s += 25
            s - p.count { it == '/' } * 6 + (if (size > 1 shl 20) 5 else 0)
        }, { it.second }))?.first
    }
    /** x86 or x64; anything else is no program for Windows on a PC. */
    fun machine(i: InputStream): Int? { val b = ByteArray(4096); var n = 0; while (n < b.size) { val r = i.read(b, n, b.size - n); if (r < 0) break; n += r }; if (n < 64 || b[0] != 'M'.code.toByte() || b[1] != 'Z'.code.toByte()) return null
        val w = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN); val at = w.getInt(60); return if (at in 0..n - 6 && w.getInt(at) == 0x4550) w.getShort(at + 4).toInt() and 0xFFFF else null }
}

/** Keeps a copy going while the app is not in front. */
class CopyService : Service() {
    override fun onBind(i: Intent?) = null
    override fun onStartCommand(i: Intent?, f: Int, id: Int): Int {
        val c = Here.copying
        runCatching { startForeground(NUMBER, note(this, c?.name ?: "Medium", c?.done ?: 0, c?.total ?: 0), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) }
        if (Here.busy) self = this else stopSelf()
        // The copy may have ended just now.
        if (!Here.busy) stopSelf()
        return START_NOT_STICKY
    }
    override fun onDestroy() { self = null; super.onDestroy() }
    override fun onTimeout(id: Int, type: Int) { Here.late(); stopSelf() }
    companion object {
        @Volatile private var self: CopyService? = null
        /** Only from inside: ending a service that has not shown its message yet makes Android end the whole app. */
        fun done() { self?.stopSelf() }
        private const val NUMBER = 7
        private val channel by lazy { "copy".also { App.now.getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel(it, t("Copying games", "Spiele kopieren"), NotificationManager.IMPORTANCE_LOW)) } }
        fun show(name: String, done: Long, total: Long) { runCatching { App.now.getSystemService(NotificationManager::class.java).let { m -> if (m.activeNotifications.any { it.id == NUMBER }) m.notify(NUMBER, note(App.now, name, done, total)) } } }
        private fun note(c: Context, name: String, done: Long, total: Long): Notification {
            return Notification.Builder(c, channel).setSmallIcon(R.drawable.ic_small).setContentTitle(name).setContentText(if (total > 0) "${Here.size(done)} / ${Here.size(total)}" else "").setOngoing(true).setOnlyAlertOnce(true)
                .setProgress(1000, if (total > 0) (done * 1000 / total).toInt() else 0, total == 0L).setContentIntent(PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)).build()
        }
    }
}
