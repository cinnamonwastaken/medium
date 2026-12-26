package app.medium.companion

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/** One package of a game's files. */
data class Part(val depot: Int, val manifest: Long, val size: Long, val dlc: Boolean)
class Piece(val sha: String, val crc: Int, val at: Long, val size: Int, val packed: Int)
class Entry(val path: String, val size: Long, val folder: Boolean, val pieces: List<Piece>)
/** What Steam says about a game: its packages for Windows and how it starts. */
class Plan(val app: Int, val name: String, val parts: List<Part>, val exe: String?, val args: String) { val size get() = parts.sumOf { it.size } }

data class Bit(val at: Long, val size: Int, val crc: Int)
/** A file as one version of it looks. */
data class Form(val size: Long, val bits: List<Bit>)
/** A file Steam put into a game's folder. `sure`: it was brought to exactly its one form; otherwise a run stopped on the way. */
data class Placed(val path: String, val depot: Int, val sure: Boolean, val forms: List<Form>)

/** The list of what Steam put into a game's folder, beside it: only that is ever taken away again. Keys are the paths in small letters. */
object Record {
    /** No list, or a damaged one: nothing is known, so nothing is deleted. */
    fun read(f: File): Map<String, Placed> = runCatching {
        f.readLines().associate { line ->
            val (path, depot, sure, forms) = line.split('\t')
            path.lowercase() to Placed(path, depot.toInt(), sure == "1", forms.split('|').map { s ->
                val w = s.split(','); Form(w[0].toLong(), w.drop(1).map { b -> val (at, size, crc) = b.split(':'); Bit(at.toLong(), size.toInt(), crc.toInt()) })
            })
        }
    }.getOrDefault(emptyMap())
    fun write(f: File, all: Collection<Placed>) {
        val t = File(f.path + ".new")
        t.bufferedWriter().use { o -> for (p in all) o.appendLine("${p.path}\t${p.depot}\t${if (p.sure) 1 else 0}\t" + p.forms.joinToString("|") { m -> (listOf("${m.size}") + m.bits.map { "${it.at}:${it.size}:${it.crc}" }).joinToString(",") }) }
        if (!t.renameTo(f)) throw IOException("list")
    }
    /** Steam's entry for this file is the one it was last brought to. */
    fun same(old: Placed?, new: Placed) = old != null && old.sure && old.forms == new.forms
    /** The list while a run is under way: a file about to change may be found in its old form or the new one. */
    fun pending(old: Map<String, Placed>, new: Map<String, Placed>, check: Boolean): Collection<Placed> =
        (old + new.mapValues { (low, n) -> val o = old[low]; if (!check && same(o, n)) o!! else n.copy(sure = false, forms = (o?.forms.orEmpty() + n.forms).distinct()) }).values

    private fun matches(f: File, m: Form): Boolean {
        if (f.length() != m.size) return false
        return RandomAccessFile(f, "r").use { r -> m.bits.all { b -> val d = ByteArray(b.size); r.seek(b.at); r.readFully(d); Depot.sum(d) == b.crc } }
    }
    /** Deletes files that are still as Steam left them: one the game has written to since is the game's now. `keep`: folders that stay even when empty. */
    fun clear(root: File, gone: Collection<Placed>, keep: Set<String>) {
        val top = root.canonicalFile
        for (p in gone) runCatching {
            val f = Here.inside(root, p.path)
            // Inside the folder, and not by way of a link to somewhere else in it.
            if (f == File(top, p.path) && f.isFile && p.forms.any { matches(f, it) } && f.delete()) {
                var dir = f.parentFile; var rel = p.path
                while (dir != null && dir != top) { rel = rel.substringBeforeLast('/', ""); if (rel.lowercase() in keep || !dir.delete()) break; dir = dir.parentFile }
            }
        }
    }
}

/** Gets a game of one's own from Steam's servers, as Steam's client does: only what the account owns has a key. */
object Depot {
    /** `language`: Steam's word for it ("german"). Null: nothing for Windows there. */
    fun plan(app: Int, v: Vdf, language: String): Plan? {
        class D(val p: Part, val arch: String)
        val all = v["depots"]?.kids.orEmpty().mapNotNull { (k, d) ->
            val id = k.toIntOrNull() ?: return@mapNotNull null
            // Shared packages (Visual C++, DirectX) come with Medium's own Windows.
            if (d.str("sharedinstall") == "1" || d.str("depotfromapp").let { it.isNotEmpty() && it != "$app" }) return@mapNotNull null
            val os = d.str("config", "oslist"); if (os.isNotEmpty() && "windows" !in os.split(',')) return@mapNotNull null
            val lang = d.str("config", "language"); if (lang.isNotEmpty() && lang != language) return@mapNotNull null
            if (d.str("config", "lowviolence") == "1") return@mapNotNull null
            val m = d.at("manifests", "public") ?: return@mapNotNull null
            val gid = (m.text ?: m.str("gid")).toULongOrNull()?.toLong() ?: return@mapNotNull null
            D(Part(id, gid, (m.str("size").ifEmpty { d.str("maxsize") }).toLongOrNull() ?: 0, d.str("dlcappid").isNotEmpty()), d.str("config", "osarch"))
        }
        if (all.isEmpty()) return null
        // Both kinds of the same game: the one for 64 bit is enough.
        val parts = (if (all.any { it.arch == "64" && !it.p.dlc }) all.filter { it.arch != "32" } else all).map { it.p }
        val starts = v.at("config", "launch")?.kids?.values.orEmpty().filter { l -> l.str("executable").endsWith(".exe", true) && l.str("config", "oslist").let { it.isEmpty() || "windows" in it.split(',') } && l.str("config", "betakey").isEmpty() && l.str("config", "ownsdlc").isEmpty() }
        val best = starts.minByOrNull { l -> (when (l.str("type")) { "default" -> 0; "none", "" -> 1; "option1" -> 2; else -> 5 }) + (if (l.str("config", "osarch") == "32" && parts.size < all.size) 3 else 0) }
        return Plan(app, v.str("common", "name"), parts, best?.str("executable")?.replace('\\', '/')?.removePrefix("./")?.trimStart('/'), best?.str("arguments").orEmpty())
    }

    private fun open(d: ByteArray, key: ByteArray): ByteArray {
        val k = SecretKeySpec(key, "AES"); if (d.size < 32) throw IOException("piece")
        val iv = Cipher.getInstance("AES/ECB/NoPadding").run { init(Cipher.DECRYPT_MODE, k); doFinal(d, 0, 16) }
        return try { Cipher.getInstance("AES/CBC/PKCS5Padding").run { init(Cipher.DECRYPT_MODE, k, IvParameterSpec(iv)); doFinal(d, 16, d.size - 16) } } catch (e: java.security.GeneralSecurityException) { throw IOException(e) }
    }

    fun manifest(zip: ByteArray, key: ByteArray): List<Entry> {
        val d = Unpack.zip(zip); val b = ByteBuffer.wrap(d).order(java.nio.ByteOrder.LITTLE_ENDIAN); var files: Got? = null; var meta: Got? = null
        while (b.remaining() >= 8) { val kind = b.int; val n = b.int; if (n < 0 || n > b.remaining()) break; val at = b.position(); if (kind == 0x71F617D0) files = Got(d, at, at + n) else if (kind == 0x1F4812BE) meta = Got(d, at, at + n); b.position(at + n) }
        val f = files ?: throw IOException("manifest"); val hidden = meta?.yes(4) == true
        return f.all(1).mapNotNull { m ->
            val name = m.text(1).let { if (hidden) String(open(java.util.Base64.getMimeDecoder().decode(it), key)).trimEnd('\u0000') else it }.replace('\\', '/')
            val flags = m.int(3); if (flags and 512 != 0) return@mapNotNull null   // links exist only for other systems
            Entry(name, m.num(2), flags and 64 != 0, m.all(6).map { c -> Piece(c.bytes(1).joinToString("") { "%02x".format(it) }, c.int(2), c.num(3), c.int(4), c.int(5)) })
        }
    }

    /** Steam's sum over a piece: Adler-32, but counting from 0. */
    fun sum(d: ByteArray, n: Int = d.size): Int { val a = java.util.zip.Adler32().apply { update(d, 0, n) }.value; val lo = ((a and 0xFFFF) + 65520) % 65521; val hi = ((a ushr 16) + 65521 - n % 65521) % 65521; return ((hi shl 16) or lo).toInt() }

    class Stopped : IOException("stopped")

    /**
     * Brings the folder to what the plan says. What is right already stays: a stopped download goes on, an update only gets what changed.
     * A file whose entry Steam has not changed is left alone, whatever the game made of it; without `.have` every file is looked at.
     * `change` is called once, before the first file is touched. Returns the files with their sizes.
     */
    fun fetch(cm: Cm, plan: Plan, root: File, stop: () -> Boolean, room: (Long) -> Unit, tell: (Long, Long) -> Unit, change: () -> Unit = {}): List<Pair<String, Long>> {
        root.mkdirs(); val hosts = Hosts(cm); val keys = HashMap<Int, ByteArray>(); val files = LinkedHashMap<String, Triple<Entry, Part, File>>(); val spelled = HashMap<String, String>()
        val list = File(root.path + ".files"); val old = Record.read(list); val spare = HashSet<Int>()
        // Folders keep the spelling they got here, or an update would set up a second one beside them.
        for (o in old.values) { var low = ""; var real = ""; for (w in o.path.split('/')) { low = if (low.isEmpty()) w.lowercase() else "$low/${w.lowercase()}"; real = if (real.isEmpty()) w else "$real/$w"; spelled.putIfAbsent(low, real) } }
        for (p in plan.parts) {
            if (stop()) throw Stopped()
            // Extras the account does not own have no key; the game itself has to have one.
            val key = try { cm.depotKey(plan.app, p.depot) } catch (e: SteamNo) { if (p.dlc) { spare += p.depot; continue } else throw e }
            val code = cm.call("ContentServerDirectory.GetManifestRequestCode#1", Put().num(1, plan.app).num(2, p.depot).num(3, p.manifest).put(4, "public")).num(1)
            keys[p.depot] = key
            for (e in manifest(hosts.get("depot/${p.depot}/manifest/${java.lang.Long.toUnsignedString(p.manifest)}/5/${java.lang.Long.toUnsignedString(code)}", 256 shl 20), key)) {
                // Windows takes "Data" and "data" for the same folder, this phone does not: one spelling for all.
                var low = ""; var real = ""
                for (w in e.path.split('/').filter { it.isNotEmpty() && it != "." }) { low = if (low.isEmpty()) w.lowercase() else "$low/${w.lowercase()}"; real = spelled.getOrPut(low) { if (real.isEmpty()) w else "$real/$w" } }
                if (real.isEmpty()) continue
                files[low] = Triple(Entry(real, e.size, e.folder, e.pieces), p, Here.inside(root, real))
            }
        }
        if (files.isEmpty()) throw IOException("no files")
        class Job(val file: File, val piece: Piece, val key: ByteArray, val depot: Int, val mark: Long)
        val jobs = ArrayList<Job>(); var mark = 0L; for ((e, p, f) in files.values) if (!e.folder) for (c in e.pieces) jobs += Job(f, c, keys.getValue(p.depot), p.depot, mark++)
        val total = jobs.sumOf { it.piece.size.toLong() }; val done = AtomicLong()
        // One byte for each piece that is safely here, below the name of exactly these packages.
        val name = plan.parts.filter { it.depot in keys }.joinToString(",") { "${it.depot}:${it.manifest}" }.toByteArray(); val have = File(root.path + ".have")
        val now = files.filterValues { !it.first.folder }.mapValues { (_, v) -> val (e, p, _) = v; Placed(e.path, p.depot, true, listOf(Form(e.size, e.pieces.map { Bit(it.at, it.size, it.crc) }))) }
        val check = !have.exists(); val still = if (check) emptySet() else now.filter { (low, n) -> Record.same(old[low], n) && files.getValue(low).third.isFile }.keys.map { files.getValue(it).third }.toHashSet()
        // Noted before anything is written: what a stopped run leaves half done is looked at again, and can still be taken away later.
        Record.write(list, Record.pending(old, now, check))
        val touched = lazy { change() }; val marks = RandomAccessFile(have, "rw")
        val had: ByteArray; val base = name.size + 4L
        try {
            val same = runCatching { marks.length() == base + jobs.size && marks.readInt() == name.size && ByteArray(name.size).also(marks::readFully).contentEquals(name) }.getOrDefault(false)
            had = ByteArray(jobs.size); if (same) { marks.seek(base); marks.readFully(had) } else { marks.setLength(0); marks.writeInt(name.size); marks.write(name); marks.write(had) }
            // What was not there before needs no look at what is in it.
            val fresh = files.values.filter { !it.first.folder && !it.third.exists() }.map { it.third }.toHashSet()
            // A file that is gone loses its marks, or it would come back full of zeros. An unchanged one counts as here.
            for (j in jobs) { val set: Byte = if (j.file in fresh) 0 else if (j.file in still) 1 else continue; val i = j.mark.toInt(); if (had[i] != set) { had[i] = set; marks.seek(base + i); marks.write(set.toInt()) } }
            for ((e, _, f) in files.values) if (e.folder) f.mkdirs() else { f.parentFile!!.mkdirs(); if (f !in still && (e.size == 0L && f.length() != 0L || !f.exists())) { touched.value; RandomAccessFile(f, "rw").use { it.setLength(e.size) } } }
            room(jobs.filter { had[it.mark.toInt()] == 0.toByte() }.groupBy { it.file }.entries.sumOf { (f, l) -> maxOf(0L, minOf(l.sumOf { it.piece.size.toLong() }, l.maxOf { it.piece.at + it.piece.size } - runCatching { android.system.Os.stat(f.path).st_blocks * 512 }.getOrDefault(0L))) })
            tell(0, total)
            val open = ConcurrentHashMap<File, RandomAccessFile>(); val left = ConcurrentHashMap<File, AtomicInteger>(); for (j in jobs) left.getOrPut(j.file) { AtomicInteger() }.incrementAndGet()
            fun file(f: File) = open.computeIfAbsent(f) { RandomAccessFile(it, "rw") }
            val next = AtomicInteger(); val wrong = AtomicReference<Throwable>()
            fun load(j: Job): ByteArray {
                var tries = 0
                while (true) try {
                    val x = Unpack.chunk(open(hosts.get("depot/${j.depot}/chunk/${j.piece.sha}", j.piece.packed + 65536), j.key), j.piece.size)
                    if (x.size != j.piece.size || sum(x) != j.piece.crc) throw IOException("piece is damaged"); return x
                } catch (e: Exception) { if (e !is IOException && e !is IndexOutOfBoundsException || ++tries > 5 || stop() || wrong.get() != null) throw e; Thread.sleep(400L * tries * tries) }
            }
            fun one(j: Job) {
                val c = j.piece; val ch = file(j.file).channel
                if (had[j.mark.toInt()] == 0.toByte()) {
                    val old = if (j.file in fresh || j.file.length() < c.at + c.size) null else ByteArray(c.size).also { b -> val w = ByteBuffer.wrap(b); while (w.hasRemaining()) if (ch.read(w, c.at + w.position()) < 0) break }
                    if (old == null || sum(old) != c.crc) {
                        val w = ByteBuffer.wrap(load(j)); touched.value; while (w.hasRemaining()) ch.write(w, c.at + w.position())
                    }
                    synchronized(marks) { marks.seek(base + j.mark); marks.write(1) }
                }
                tell(done.addAndGet(c.size.toLong()), total)
                // Many games have more files than a program may hold open.
                if (left.getValue(j.file).decrementAndGet() == 0) open.remove(j.file)?.close()
            }
            val workers = List(WORKERS) { Thread({ try { while (wrong.get() == null) { if (stop()) throw Stopped(); one(jobs[next.getAndIncrement().also { if (it >= jobs.size) return@Thread }]) } } catch (e: Throwable) { wrong.compareAndSet(null, e) } }, "steam-get-$it").apply { start() } }
            workers.forEach { it.join() }; open.values.forEach { runCatching { it.close() } }
            wrong.get()?.let { throw it as? IOException ?: IOException(it) }
            for ((e, _, f) in files.values) if (!e.folder && f !in still && f.length() != e.size) { touched.value; RandomAccessFile(f, "rw").use { it.setLength(e.size) } }
        } finally { marks.close() }
        // Only now, with the new version whole: what Steam put here before and no longer has goes. Extras without a key this time stay.
        val gone = old.filter { (low, o) -> low !in files && o.depot !in spare }
        Record.clear(root, gone.values, files.keys.flatMap { k -> k.split('/').runningReduce { a, b -> "$a/$b" } }.toSet())
        Record.write(list, now.values + old.filter { (low, o) -> low !in files && o.depot in spare }.values)
        return files.values.filter { !it.first.folder }.map { it.first.path to it.first.size }
    }
    private const val WORKERS = 8

    /** Steam's servers nearby; one that fails goes to the back. */
    private class Hosts(cm: Cm) {
        private val all: List<String> = cm.call("ContentServerDirectory.GetServersForSteamPipe#1", Put().num(1, cm.cell).num(2, 20)).all(1).filter { it.text(1).let { t -> t == "SteamCache" || t == "CDN" } && !it.yes(7) && it.text(12) != "none" && !it.has(13) }.sortedBy { Float.fromBits(it.int(5)) }.map { it.text(9).ifEmpty { it.text(8) } }.filter { Regex("[A-Za-z0-9.-]+").matches(it) }.distinct().ifEmpty { throw IOException("no server for downloads") }
        private val at = AtomicInteger()
        fun get(path: String, max: Int): ByteArray { val n = at.get(); try { return Web.bytes("https://${all[n % all.size]}/$path", max) } catch (e: IOException) { at.compareAndSet(n, n + 1); throw e } }
    }
}
