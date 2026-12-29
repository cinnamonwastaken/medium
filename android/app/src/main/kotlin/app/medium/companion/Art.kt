package app.medium.companion

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

/** Pictures: decoded at the size they are shown, kept in memory and on the phone. */
object Art {
    private val memory = object : LruCache<String, Bitmap>(((Runtime.getRuntime().maxMemory() / 1024) / 4).toInt()) { override fun sizeOf(k: String, b: Bitmap) = b.byteCount / 1024 }
    private val gate = Semaphore(6)
    private val folder get() = File(App.now.cacheDir, "art").apply { mkdirs() }

    private fun file(url: String) = File(folder, MessageDigest.getInstance("SHA-1").digest(url.toByteArray()).joinToString("") { "%02x".format(it) })
    fun ready(url: String?, wide: Int): Bitmap? = url?.let { memory["$it@$wide"] }

    /** One download per picture, however many ask for it at once: the others find its file. */
    private val turns = Array(64) { Mutex() }
    /** Pictures that did not come, and until when they are not asked for again. */
    private val missed = ConcurrentHashMap<String, Long>()
    private fun miss(url: String, minutes: Int) { missed[url] = System.currentTimeMillis() + minutes * 60_000L }

    suspend fun load(url: String, wide: Int): Bitmap? = ready(url, wide) ?: withContext(Dispatchers.IO) {
        turns[url.hashCode().mod(turns.size)].withLock {
            val f = file(url)
            ready(url, wide) ?: if (!f.exists() && (missed[url] ?: 0) > System.currentTimeMillis()) null else gate.withPermit { decode(url, f, wide) }
        }
    }
    private fun decode(url: String, f: File, wide: Int): Bitmap? {
        if (!f.exists() && !fetch(url, f)) return null
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        if (o.outWidth <= 0) { f.delete(); miss(url, 30); return null }
        var s = 1; while (o.outWidth / (s * 2) >= wide) s *= 2
        return BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = s })?.also { memory.put("$url@$wide", it) }
    }
    suspend fun first(urls: List<String>, wide: Int): Bitmap? { for (u in urls) load(u, wide)?.let { return it }; return null }

    private fun fetch(url: String, to: File): Boolean {
        if (!url.startsWith("https://")) return false
        val part = File(to.path + ".${Thread.currentThread().id}")
        var code = 0
        val got = runCatching {
            val c = URL(url).openConnection() as HttpURLConnection
            c.connectTimeout = 8000; c.readTimeout = 15000
            try {
                code = c.responseCode
                if (code == 200) c.inputStream.use { i -> part.outputStream().use { i.copyTo(it) } }
                code == 200 && part.renameTo(to)
            } finally { c.disconnect() }
        }.getOrDefault(false)
        part.delete()   // what a broken download left; after a good one there is nothing here
        // A picture that does not exist stays missing for long; a bad network may be good again soon.
        if (!got) miss(url, if (code == 404) 30 else 1)
        return got
    }

    /** Keeps the folder below 150 MB; the oldest go first. */
    fun tidy() { val all = folder.listFiles().orEmpty().sortedByDescending { it.lastModified() }; var sum = 0L; for (f in all) { sum += f.length(); if (sum > 150L shl 20) f.delete() } }
}

enum class Kind { Cover, Hero, Header }

/** The colours a game's art gives the window: `glow` at the top, `tint` for grounds. */
class Haze(val glow: androidx.compose.ui.graphics.Color, val tint: androidx.compose.ui.graphics.Color)
private val hazes = LruCache<Int, Haze>(24)
@Composable fun haze(app: Int?): State<Haze?> = produceState(app?.let { hazes[it] }, app) {
    // The state outlives the game it was made for: the new one's always goes in, the old one stays only until it is there.
    value = app?.let { a -> hazes[a] ?: Art.first(pictures(a).of(Kind.Hero), 240)?.let { b -> withContext(Dispatchers.Default) { soften(b) } }?.also { hazes.put(a, it) } }
}
/** The art's own colour: the hue most of its vivid points share. An average of all points gave brown for nearly every game. */
private fun soften(from: Bitmap): Haze {
    val w = 48; val h = 24; val b = Bitmap.createScaledBitmap(from.copy(Bitmap.Config.ARGB_8888, false), w, h, true); val p = IntArray(w * h).also { b.getPixels(it, 0, w, 0, 0, w, h) }
    val (hue, sat) = hue(p)
    fun colour(s: Float, v: Float) = androidx.compose.ui.graphics.Color(android.graphics.Color.HSVToColor(floatArrayOf(hue, s, v)))
    return Haze(colour(sat, 0.4f), colour(sat * 0.92f, 0.21f))
}
/** Hue in degrees and how strong the ground may be coloured with it. */
fun hue(points: IntArray): Pair<Float, Float> {
    val bins = FloatArray(24); val x = FloatArray(24); var all = 0f
    for (c in points) {
        val r = (c shr 16 and 255) / 255f; val g = (c shr 8 and 255) / 255f; val b = (c and 255) / 255f
        val top = maxOf(r, g, b); val d = top - minOf(r, g, b); if (d < 0.04f) continue
        val a = (when (top) { r -> ((g - b) / d + 6f) % 6f; g -> (b - r) / d + 2f; else -> (r - g) / d + 4f }) * 60f
        val i = (a / 15f).toInt().coerceIn(0, 23); val weight = d * d; bins[i] += weight; x[i] += weight * a; all += d
    }
    // Neighbours count with it, so that one colour on the border of two bins does not lose.
    val i = (0..23).maxBy { bins[it] + 0.5f * (bins[(it + 1) % 24] + bins[(it + 23) % 24]) }
    if (bins[i] == 0f) return 225f to 0.16f
    return x[i] / bins[i] to (0.2f + all / points.size * 1.5f).coerceAtMost(0.66f)
}

/** Where a game's pictures lie. Kept from the last time, so that they stand there at once after a start instead of waiting for Steam. */
object Places {
    private val file get() = File(App.now.filesDir, "pictures.json")
    private val all = java.util.concurrent.ConcurrentHashMap<Int, Item>()
    private var ready = false
    private fun strings(a: org.json.JSONArray?) = a?.let { l -> (0 until l.length()).map { l.optString(it) } }.orEmpty()
    @Synchronized private fun load() {
        if (ready) return; ready = true
        runCatching { val o = org.json.JSONObject(file.readText()); for (k in o.keys()) { val a = o.getJSONArray(k); all[k.toInt()] = bare(k.toInt(), strings(a.optJSONArray(0)), strings(a.optJSONArray(1)), strings(a.optJSONArray(2))) } }
    }
    operator fun get(app: Int): Item? { load(); return all[app] }
    private val writing = Any()
    fun keep(new: List<Item>) {
        load(); var fresh = false
        for (i in new) { val o = all[i.app]; if (o == null || o.cover != i.cover || o.hero != i.hero || o.header != i.header) { all[i.app] = i; fresh = true } }
        if (!fresh) return
        // A lock of its own: get() on the main thread must not wait for the disk.
        synchronized(writing) {
            val o = org.json.JSONObject(); for ((k, i) in all.entries.take(800)) o.put("$k", org.json.JSONArray(listOf(i.cover, i.hero, i.header).map { org.json.JSONArray(it) }))
            runCatching { val t = File(file.path + ".new"); t.writeText(o.toString()); t.renameTo(file) }
        }
    }
}
private fun bare(app: Int, cover: List<String>, hero: List<String>, header: List<String>) = Item(app, "", null, false, false, "", "", "", 0, true, cover, hero, header)
private suspend fun pictures(app: Int) = Steam.known[app] ?: withContext(Dispatchers.IO) { Places[app] } ?: Steam.one(app) ?: bare(app, listOf(plain(app, "library_600x900.jpg")), listOf(plain(app, "library_hero.jpg")), listOf(plain(app, "header.jpg")))

/** A game's picture, or null until it is there. */
@Composable fun art(app: Int?, kind: Kind, wide: Int): State<ImageBitmap?> = produceState<ImageBitmap?>(app?.let { a -> Steam.known[a] ?: Places[a] }?.let { i -> i.of(kind).firstNotNullOfOrNull { Art.ready(it, wide) } }?.asImageBitmap(), app, kind, wide) {
    if (app == null) { value = null; return@produceState }
    val i = pictures(app)
    value = (Art.first(i.of(kind), wide) ?: if (kind != Kind.Header) Art.first(i.header, wide) else null)?.asImageBitmap()
}
@Composable fun picture(url: String?, wide: Int): State<ImageBitmap?> = produceState(Art.ready(url, wide)?.asImageBitmap(), url, wide) { value = url?.let { Art.load(it, wide) }?.asImageBitmap() }
private fun plain(app: Int, f: String) = "https://cdn.cloudflare.steamstatic.com/steam/apps/$app/$f"
fun Item.of(k: Kind) = when (k) { Kind.Cover -> cover; Kind.Hero -> hero; Kind.Header -> header }
