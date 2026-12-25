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
data class Own(val id: String, val name: String, val app: Int?, val exe: String, val args: String, val bytes: Long, val of: String?, val last: Long = 0, val min: Int = 0) {
    fun json(): JSONObject = JSONObject().put("id", id).put("name", name).put("app", app ?: 0).put("exe", exe).put("args", args).put("bytes", bytes).put("of", of ?: "").put("last", last).put("min", min)
    val game get() = Game("here:$id", app, name, min, true, false, false, last)
    companion object { fun of(o: JSONObject) = Own(o.getString("id"), o.getString("name"), o.optInt("app").takeIf { it > 0 }, o.getString("exe"), o.optString("args"), o.optLong("bytes"), o.text("of"), o.optLong("last"), o.optInt("min")) }
}
data class Copying(val of: String, val name: String, val done: Long, val total: Long) { val part get() = if (total > 0) (done.toDouble() / total).toFloat().coerceIn(0f, 1f) else 0f }

/** The games on this phone. */
object Here {
    var games by mutableStateOf<List<Own>>(emptyList()); private set
    var copying by mutableStateOf<Copying?>(null); private set
    @Volatile private var stop = false
    private val file get() = File(App.now.filesDir, "here.json")
    private val played get() = File(App.now.filesDir, "played")

    fun load() {
        var all = runCatching { JSONArray(file.readText()).objects().map(Own::of) }.getOrDefault(emptyList())
        // What the game's own window noted when it ended: "id minutes".
        val lines = runCatching { played.readLines() }.getOrDefault(emptyList())
        if (lines.isNotEmpty()) { played.delete(); for (l in lines) { val (id, m) = l.split(' ').takeIf { it.size == 2 } ?: continue; all = all.map { if (it.id == id) it.copy(min = it.min + (m.toIntOrNull() ?: 0)) else it } }; write(all) }
        games = all
    }
    private fun write(all: List<Own>) { val t = File(file.path + ".new"); t.writeText(JSONArray(all.map { it.json() }).toString()); t.renameTo(file) }
    private fun set(all: List<Own>) { write(all); ui { games = all } }

    fun of(g: Game?): Own? = g?.let { games.firstOrNull { o -> "here:${o.id}" == g.id || o.of == g.id || o.app != null && o.app == g.app } }
    /** Both libraries as one: a game that is here and on the computer shows once. */
    fun all(): List<Game> { val own = games.associateWith { o -> Shelf.games.firstOrNull { it.id == o.of || o.app != null && it.app == o.app } }
        return (own.map { (o, g) -> g?.copy(installed = true, last = maxOf(g.last, o.last)) ?: o.game } + Shelf.games.filter { g -> own.values.none { it?.id == g.id } }).sortedWith(compareByDescending<Game> { it.last }.thenByDescending { it.min }.thenBy { it.name.lowercase() }).distinctBy { it.id } }

    private val now get() = File(App.now.filesDir, "playing")
    /** The game whose window is open right now. */
    private fun isPlaying(id: String) = runCatching { now.readText() }.getOrNull() == id && App.now.getSystemService(android.app.ActivityManager::class.java).runningAppProcesses.orEmpty().any { it.processName.endsWith(":windows") }
    fun play(o: Own) {
        val c = App.now; if (!isPlaying(o.id)) runCatching { now.writeText(o.id) }; set(games.map { if (it.id == o.id) it.copy(last = System.currentTimeMillis() / 1000) else it })
        c.startActivity(Intent(c, WineActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra(WineActivity.EXTRA_PROGRAM, "g:\\${o.id}\\${o.exe.replace('/', '\\')}").putExtra(WineActivity.EXTRA_ARGUMENTS, words(o.args).toTypedArray())
            .putExtra(WineActivity.EXTRA_NAME, o.name).putExtra(WineActivity.EXTRA_APP, o.app ?: 0).putExtra(WineActivity.EXTRA_ID, o.id))
    }
    fun choose(o: Own, exe: String) = set(games.map { if (it.id == o.id) it.copy(exe = exe) else it })
    fun remove(o: Own) {
        if (isPlaying(o.id)) { Shelf.note = t("End the game first.", "Beende erst das Spiel."); return }
        set(games.filter { it.id != o.id }); throwAway(o.id)
    }
    /** Renamed at once, so that a new copy of the same game never meets the old one's files; the rest takes its time. */
    private fun throwAway(id: String) { val f = File(Windows.games(App.now), id); val t = File(f.parentFile, ".trash-$id-${System.nanoTime()}"); if (f.renameTo(t)) Thread { t.deleteRecursively() }.start() }
    /** What an interrupted removal or copy left behind. Half a game from the computer stays: its copy goes on there. */
    fun tidy() { val own = games.map { it.id }.toSet(); for (f in Windows.games(App.now).listFiles().orEmpty()) if (f.name.startsWith(".trash-") || f.name.startsWith("f") && f.name !in own && !busy) f.deleteRecursively() }
    private fun folder(g: Game) = "g" + Wire.mac("medium".toByteArray(), g.id.toByteArray()).take(8).joinToString("") { "%02x".format(it) }
    /** A copy that was stopped on its way. */
    fun half(g: Game) = of(g) == null && copying == null && File(Windows.games(App.now), folder(g)).isDirectory
    fun drop(g: Game) = throwAway(folder(g))
    fun programs(o: Own): List<String> { val root = File(Windows.games(App.now), o.id); return root.walkTopDown().maxDepth(6).filter { it.isFile && it.extension.equals("exe", true) }.map { it.relativeTo(root).path }.filter(Programs::useful).sorted().take(12).toList() }

    fun cancel() { stop = true }
    /** Android gives a copy a few hours at most. */
    fun late() { stop = true; ui { Shelf.note = t("Android stopped the copy. Start it again: what is here already stays.", "Android hat das Kopieren angehalten. Starte es noch einmal: Was schon da ist, bleibt.") } }
    @Volatile var busy = false; private set
    /** One at a time, in a service, so that it goes on while the phone does something else. */
    private fun work(of: String, name: String, what: () -> Unit) {
        if (copying != null) { Shelf.note = t("One game after the other: wait until ${copying?.name} is here.", "Eins nach dem anderen: Warte, bis ${copying?.name} da ist."); return }
        stop = false; busy = true; copying = Copying(of, name, 0, 0)
        runCatching { App.now.startForegroundService(Intent(App.now, CopyService::class.java)) }
        Thread({
            // With the screen off the phone would fall asleep in the middle of it.
            val awake = App.now.getSystemService(android.os.PowerManager::class.java).newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "medium:copy")
            val e = runCatching { awake.acquire(6 * 3600_000L); what() }.exceptionOrNull()
            runCatching { awake.release() }
            ui { copying = null; if (e != null && !stop) { android.util.Log.i("Medium", "copy: $e"); Shelf.note = (e as? Trouble)?.message ?: t("$name did not get here completely. Start it again: what is here already stays.", "$name ist nicht ganz angekommen. Starte es noch einmal: Was schon da ist, bleibt.") } }
            busy = false; CopyService.done()
        }, "medium-copy").start()
    }
    class Trouble(s: String) : IOException(s)
    private var shown = 0L
    private fun tell(of: String, name: String, done: Long, total: Long) { val now = System.nanoTime(); if (now - shown > 250_000_000 || done == total) { shown = now; ui { if (copying != null) copying = Copying(of, name, done, total) }; CopyService.show(name, done, total) } }
    private fun room(need: Long) { if (App.now.filesDir.usableSpace < need + (1L shl 30)) throw Trouble(t("Not enough space on the phone: the game needs ${size(need)}.", "Zu wenig Platz auf dem Handy: Das Spiel braucht ${size(need)}.")) }
    fun size(b: Long) = if (b >= 1L shl 30) "%.1f GB".format(b / 1073741824.0) else "${b shr 20} MB"

    /** Brings a game over from Medium on the computer. */
    fun fetch(g: Game) = work(g.id, g.name) {
        val id = folder(g)
        val root = File(Windows.games(App.now), id)
        Link.Copy().use { l ->
            root.mkdirs(); val m = l.list(g.id); val list = m.getJSONArray("list")
            class F(val n: Int, val to: File, val size: Long)
            val files = (0 until list.length()).map { n -> val a = list.getJSONArray(n); F(n, inside(root, a.getString(0)), a.getLong(1)) }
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
                        val d = l.piece(); if (d.size <= 1) throw IOException("file changed"); o.write(d, 1, d.size - 1); at += d.size - 1; done += d.size - 1; tell(g.id, g.name, done, total)
                    }
                }
                f.to.delete(); if (!part.renameTo(f.to)) throw IOException("rename")
            }
            val exe = m.optString("exe").ifEmpty { Programs.best(files.map { it.to.relativeTo(root.canonicalFile).path to it.size }, g.name) ?: throw Trouble(t("Medium found no Windows program in this game.", "Medium hat in diesem Spiel kein Windows-Programm gefunden.")) }.let { inside(root, it).relativeTo(root.canonicalFile).path }
            set(games.filter { it.id != id } + Own(id, g.name, g.app, exe, m.optString("args"), total, g.id))
        }
        ui { Shelf.note = t("${g.name} is on this phone now.", "${g.name} ist jetzt auf diesem Handy.") }
    }
    private const val PIECE = 1 shl 20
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
            val total = files.sumOf { it.size }; room(total); var done = 0L
            val id = "f" + Wire.random(8).joinToString("") { "%02x".format(it) }; val root = File(Windows.games(App.now), id); val buf = ByteArray(1 shl 18)
            try {
                for (f in files) { val to = inside(root, f.path); to.parentFile!!.mkdirs()
                    (r.openInputStream(DocumentsContract.buildDocumentUriUsingTree(tree, f.doc)) ?: throw IOException("open")).use { i -> to.outputStream().use { o -> while (true) { if (stop) throw IOException("stopped"); val n = i.read(buf); if (n < 0) break; o.write(buf, 0, n); done += n; tell("folder", name, done, total) } } } }
            } catch (e: Exception) { root.deleteRecursively(); throw e }
            val app = runCatching { kotlinx.coroutines.runBlocking { Steam.search(name) } }.getOrNull()?.firstOrNull { it.name.filter(Char::isLetterOrDigit).equals(name.filter(Char::isLetterOrDigit), true) }
            if (app != null && games.any { it.app == app.app }) { root.deleteRecursively(); throw Trouble(t("${app.name} is on this phone already.", "${app.name} ist schon auf diesem Handy.")) }
            set(games + Own(id, app?.name ?: name, app?.app, exe, "", total, null))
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
        fun show(name: String, done: Long, total: Long) { runCatching { App.now.getSystemService(NotificationManager::class.java).let { m -> if (m.activeNotifications.any { it.id == NUMBER }) m.notify(NUMBER, note(App.now, name, done, total)) } } }
        private fun note(c: Context, name: String, done: Long, total: Long): Notification {
            c.getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel("copy", t("Copying games", "Spiele kopieren"), NotificationManager.IMPORTANCE_LOW))
            return Notification.Builder(c, "copy").setSmallIcon(R.drawable.ic_small).setContentTitle(name).setContentText(if (total > 0) "${Here.size(done)} / ${Here.size(total)}" else "").setOngoing(true).setOnlyAlertOnce(true)
                .setProgress(1000, if (total > 0) (done * 1000 / total).toInt() else 0, total == 0L).setContentIntent(PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)).build()
        }
    }
}
