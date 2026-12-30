package app.medium.companion

import android.content.Context
import android.system.Os
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.util.zip.GZIPInputStream

/**
 * Windows on the phone: Wine, FEX, DXVK, vkd3d-proton and Zink travel packed inside the app (ci/build-android-engine.sh) and are unpacked once.
 * `files/engine` is the engine, `files/windows` drive C:, `files/games` the games (drive G:).
 */
object Windows {
    fun games(c: Context) = File(c.filesDir, "games")
    private fun engine(c: Context) = File(c.filesDir, "engine")
    fun home(c: Context) = File(c.filesDir, "windows")
    fun packed(c: Context): String? = runCatching { c.assets.open("engine.version").use { String(it.readBytes()).trim() } }.getOrNull()

    /** Everything a game needs before it can start. Quick when it is all there. */
    fun prepare(c: Context, env: Map<String, String>, say: (String) -> Unit) {
        val want = packed(c); val at = engine(c)
        if (want != null && runCatching { File(at, "version").readText() }.getOrNull() != want) {
            val fresh = File(c.filesDir, "engine.new"); fresh.deleteRecursively()
            val size = c.assets.openFd("engine.pack").use { it.length }
            if (c.filesDir.usableSpace < size * 5) throw Here.Trouble(t("Not enough space: Windows needs about 1 GB on the phone.", "Zu wenig Platz: Windows braucht etwa 1 GB auf dem Handy."))
            var told = -1
            c.assets.open("engine.pack").use { raw ->
                val counted = object : InputStream() { var n = 0L; override fun read() = raw.read().also { if (it >= 0) n++ }; override fun read(b: ByteArray, o: Int, l: Int) = raw.read(b, o, l).also { if (it > 0) n += it } }
                Tar.unpack(GZIPInputStream(counted, 1 shl 16), fresh) { val p = (counted.n * 100 / size).toInt(); if (p != told) { told = p; say(t("Unpacking Windows, only once: $p %", "Windows wird ausgepackt, nur einmal: $p %")) } }
            }
            File(fresh, "version").writeText(want)
            at.deleteRecursively()
            if (!fresh.renameTo(at)) throw IOException("engine")
        }
        games(c).mkdirs()
        val ready = File(home(c), ".medium"); val version = "1 ${want ?: "dev"}"
        // A phone that lost its power in the middle of writing leaves empty registry files, and Windows never started again with them.
        // Only the empty ones go; Windows writes them anew, and everything in its folders, saves above all, stays.
        val torn = torn(home(c)); if (torn.isNotEmpty()) { for (f in torn) f.delete(); ready.delete() }
        if (runCatching { ready.readText() }.getOrNull() == version) return
        say(t("Setting up Windows, only once", "Windows wird eingerichtet, nur einmal"))
        val stamp = File(home(c), ".update-timestamp"); val booted = File(home(c), ".booted")
        val dirs = listOf("system32", "syswow64").map { File(home(c), "drive_c/windows/$it") }
        // Files a game's own installer put there: real ones, not links to the engine.
        var foreign = emptySet<String>()
        if (!booted.exists() && !ready.exists() && torn.isEmpty()) {
            // A first setup that was cut short looks complete but is not. Nothing has been played there yet.
            home(c).deleteRecursively(); home(c).mkdirs()
            run(c, env, "wineboot.exe", "--init"); booted.writeText("1")
        } else {
            // A newer engine: its new files and registry entries come in, saves and what games installed stay.
            foreign = dirs.flatMap { it.listFiles().orEmpty().toList() }.filter { !java.nio.file.Files.isSymbolicLink(it.toPath()) }.map { it.path }.toSet()
            for (f in dirs.flatMap { it.listFiles().orEmpty().toList() }) if (java.nio.file.Files.isSymbolicLink(f.toPath())) f.delete()
            stamp.delete(); run(c, env, "wineboot.exe", "-u"); booted.writeText("1")
        }
        stamp.writeText("disable\n")   // the folder follows the engine through links, Wine need not copy again
        link(c, foreign)
        val drives = File(home(c), "dosdevices"); val g = File(drives, "g:"); if (runCatching { Os.readlink(g.path) }.isFailure) Os.symlink("../../games", g.path)
        // A crashed game ends instead of waiting behind a dialog nobody sees.
        val reg = File(home(c), "user.reg"); if (!reg.readText().contains("[Software\\\\Wine\\\\WineDbg]")) reg.appendText("\n[Software\\\\Wine\\\\WineDbg]\n\"ShowCrashDialog\"=dword:00000000\n")
        ready.writeText(version)
    }

    internal fun torn(home: File) = listOf("system.reg", "user.reg", "userdef.reg").map { File(home, it) }.filter { it.isFile && it.length() == 0L }

    /** Runs a Windows program without a window and waits until Windows has settled. */
    private fun run(c: Context, env: Map<String, String>, vararg what: String) {
        val log = File(c.filesDir, "wine.log")
        fun go(vararg w: String) = ProcessBuilder(*w).directory(home(c)).redirectErrorStream(true).redirectOutput(log).apply { environment().putAll(env); environment().remove("DISPLAY") }.start()
        val p = go(env.getValue("WINEANDROIDLOADER"), *what)
        // Older phones need minutes for the first setup; giving up early would start it over each time.
        if (!p.waitFor(480, java.util.concurrent.TimeUnit.SECONDS)) { p.destroyForcibly(); throw IOException("late") }
        if (p.exitValue() != 0) throw IOException("wineboot ${p.exitValue()}")
        go(env.getValue("WINESERVER"), "-w").waitFor(60, java.util.concurrent.TimeUnit.SECONDS)
    }

    /** Windows' own files are links to the engine: they would take up another gigabyte. DXVK, vkd3d-proton and Zink go in front of Wine's Direct3D and OpenGL; which DXVK it is, `direct3D` decides before each start. */
    private fun link(c: Context, foreign: Set<String>) {
        val lib = File(engine(c), "arm64-v8a/lib/wine"); val windows = File(home(c), "drive_c/windows")
        fun put(from: File, to: File) { to.delete(); Os.symlink(from.path, to.path) }
        for ((from, to, dx) in listOf(Triple("aarch64-windows", "system32", "x64"), Triple("i386-windows", "syswow64", "x86"))) {
            val dir = File(windows, to); if (!dir.isDirectory) continue
            for (f in File(lib, from).listFiles().orEmpty()) { val old = File(dir, f.name); if (old.isFile && old.path !in foreign) put(f, old) }
            for (f in File(lib, "dxvk/$dx").listFiles().orEmpty()) if (f.name.endsWith(".dll")) put(f, File(dir, f.name))
        }
    }

    /**
     * Puts one of the two DXVK versions in front of Wine's Direct3D, before every start. Only links change, so it takes no time and no space.
     * A real file stays: a game's own installer put it there. An engine without the second version keeps the one it has.
     */
    fun direct3D(c: Context, d: Dxvk) {
        val lib = File(engine(c), "arm64-v8a/lib/wine"); val windows = File(home(c), "drive_c/windows")
        for ((to, dx) in listOf("system32" to "x64", "syswow64" to "x86")) for (name in Dxvk.files) {
            val from = File(lib, "${d.folder}/$dx/$name"); val at = File(windows, "$to/$name")
            if (!from.isFile || !at.parentFile!!.isDirectory) continue
            val now = runCatching { Os.readlink(at.path) }.getOrNull()   // null: a real file, or nothing
            if (now == from.path || now == null && at.exists()) continue
            // First the new link beside the old one, then the swap in one step: there is never a moment without the file.
            val fresh = File(at.path + ".new"); fresh.delete(); Os.symlink(from.path, fresh.path); Os.rename(fresh.path, at.path)
        }
    }

    /** Where DirectX 12 writes down why it could not start: Windows' name for the file, and Android's. */
    const val LOG12 = "C:\\windows\\temp\\medium-d3d12.log"
    private fun log12(c: Context) = File(home(c), "drive_c/windows/temp/medium-d3d12.log")
    fun forget12(c: Context) { log12(c).parentFile!!.mkdirs(); log12(c).delete() }
    fun errors12(c: Context): String = Reports.tail(log12(c)).lines().mapNotNull { l -> l.indexOf(":err:").takeIf { it >= 0 }?.let { "err: " + l.substring(it + 5) } }.joinToString("\n")
    fun missing12(c: Context): String? = runCatching { log12(c).useLines { missing12(it) } }.getOrNull()?.let {
        t("This game needs DirectX 12, but this phone's graphics driver lacks a part of it.\n($it)", "Dieses Spiel braucht DirectX 12, aber dem Grafiktreiber dieses Handys fehlt ein Teil davon.\n($it)") }
    private val lacks = Regex(":err:\\w+: (.*(?:Lacking support|not supported|Insufficient descriptor|Failed to create Vulkan (?:device|instance)|No physical device).*)")
    /** The same for DirectX 8 to 11, and for 12 too, which looks for the graphics chip in the same place: DXVK says in Wine's log why it takes none. */
    fun missing(c: Context): String? = missing12(c) ?: runCatching { File(c.filesDir, "wine.log").useLines { missingDx(it) } }.getOrNull()?.let {
        t("This phone's graphics driver lacks a part this game needs.\n($it)", "Dem Grafiktreiber dieses Handys fehlt ein Teil, den dieses Spiel braucht.\n($it)") }
    private val skips = Regex("Skipping: (?:Device does not support required (?:feature|extension) )?'?([^']+?)'?(?: \\(.*)?$")
    /** Only when no chip was left over: with two of them one may be passed over and all is well. */
    fun missingDx(log: Sequence<String>): String? { var what: String? = null; for (l in log) { if (what == null) what = skips.find(l)?.groupValues?.get(1)?.trim()?.take(160); if ("No adapters found" in l) return what }; return null }
    /** The first line of the log in which the driver lacks something. */
    fun missing12(log: Sequence<String>): String? = log.firstNotNullOfOrNull { lacks.find(it) }?.groupValues?.get(1)?.trim()?.take(160)

    fun space(f: File): Long = f.walkBottomUp().onEnter { !java.nio.file.Files.isSymbolicLink(it.toPath()) }.filter { it.isFile }.sumOf { runCatching { Os.lstat(it.path).st_blocks * 512 }.getOrDefault(0L) }
}

/** Just enough of tar for our own package. Long runs of zeros become holes: Windows' files are half empty between their sections. */
object Tar {
    fun unpack(i: InputStream, to: File, tick: () -> Unit = {}) {
        val head = ByteArray(512); val buf = ByteArray(1 shl 16); val root = to.canonicalFile
        fun fill(b: ByteArray, n: Int): Boolean { var at = 0; while (at < n) { val r = i.read(b, at, n - at); if (r < 0) { if (at == 0) return false; throw EOFException() }; at += r }; return true }
        fun text(o: Int, n: Int) = String(head, o, n).substringBefore('\u0000').trim()
        while (fill(head, 512)) {
            if (head.all { it == 0.toByte() }) break
            val name = listOf(text(345, 155), text(0, 100)).filter { it.isNotEmpty() }.joinToString("/"); val size = text(124, 12).toLong(8); val kind = head[156].toInt().toChar()
            val f = File(root, name).canonicalFile
            if (f != root && !f.path.startsWith(root.path + "/")) throw IOException("bad path in package")
            when (kind) {
                '5' -> f.mkdirs()
                '0', '\u0000' -> {
                    f.parentFile!!.mkdirs()
                    RandomAccessFile(f, "rw").use { o ->
                        o.setLength(0); var left = size
                        while (left > 0) { val n = minOf(left, buf.size.toLong()).toInt(); fill(buf, n)
                            var a = 0; while (a < n) { val b = minOf(a + 4096, n); if (zero(buf, a, b)) o.seek(o.filePointer + (b - a)) else o.write(buf, a, b - a); a = b }
                            left -= n }
                        o.setLength(size)
                    }
                    val pad = ((512 - size % 512) % 512).toInt(); if (pad > 0) fill(head, pad)
                }
                else -> throw IOException("tar entry $kind")
            }
            tick()
        }
    }
    private fun zero(b: ByteArray, from: Int, to: Int): Boolean { for (x in from until to) if (b[x] != 0.toByte()) return false; return true }
}
