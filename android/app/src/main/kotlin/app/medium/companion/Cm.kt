package app.medium.companion

import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.EOFException
import java.io.IOException
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.URL
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicLong
import java.util.zip.GZIPInputStream
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

/** Writes Google's protobuf format, as much of it as Steam's messages need. */
class Put {
    private val o = ByteArrayOutputStream()
    private fun raw(x: Long) { var v = x; while (v and 0x7F.inv() != 0L) { o.write((v.toInt() and 0x7F) or 0x80); v = v ushr 7 }; o.write(v.toInt()) }
    fun num(n: Int, v: Long) = apply { raw((n shl 3).toLong()); raw(v) }
    fun num(n: Int, v: Int) = num(n, v.toLong())
    fun yes(n: Int) = num(n, 1L)
    fun fix64(n: Int, v: Long) = apply { raw((n shl 3 or 1).toLong()); for (i in 0..7) o.write((v ushr (8 * i)).toInt() and 0xFF) }
    fun fix32(n: Int, v: Int) = apply { raw((n shl 3 or 5).toLong()); for (i in 0..3) o.write((v ushr (8 * i)) and 0xFF) }
    fun put(n: Int, d: ByteArray) = apply { raw((n shl 3 or 2).toLong()); raw(d.size.toLong()); o.write(d) }
    fun put(n: Int, s: String) = put(n, s.toByteArray())
    fun put(n: Int, p: Put) = put(n, p.done())
    fun done(): ByteArray = o.toByteArray()
}

/** Reads it: every field by its number. */
class Got(d: ByteArray, from: Int = 0, to: Int = d.size) {
    private val f = HashMap<Int, MutableList<Any>>()
    init {
        var at = from
        fun raw(): Long { var r = 0L; var s = 0; while (true) { if (at >= to || s > 63) throw IOException("protobuf"); val b = d[at++].toInt(); r = r or ((b and 0x7F).toLong() shl s); if (b and 0x80 == 0) return r; s += 7 } }
        fun fixed(n: Int): Long { if (at + n > to) throw IOException("protobuf"); var r = 0L; for (i in 0 until n) r = r or ((d[at + i].toLong() and 0xFF) shl (8 * i)); at += n; return r }
        while (at < to) {
            val k = raw().toInt()
            f.getOrPut(k ushr 3) { ArrayList(1) } += when (k and 7) { 0 -> raw(); 1 -> fixed(8); 5 -> fixed(4); 2 -> { val n = raw(); if (n < 0 || n > to - at) throw IOException("protobuf"); d.copyOfRange(at, at + n.toInt()).also { at += n.toInt() } }; else -> throw IOException("protobuf") }
        }
    }
    fun num(n: Int) = f[n]?.lastOrNull() as? Long ?: 0L
    fun int(n: Int) = num(n).toInt()
    fun has(n: Int) = n in f
    fun yes(n: Int) = num(n) != 0L
    fun bytes(n: Int) = f[n]?.lastOrNull() as? ByteArray ?: ByteArray(0)
    fun text(n: Int) = String(bytes(n))
    fun all(n: Int): List<Got> = f[n].orEmpty().filterIsInstance<ByteArray>().map { Got(it) }
    /** Repeated numbers come one by one or packed into one field. */
    fun nums(n: Int): List<Long> = f[n].orEmpty().flatMap { x -> if (x is ByteArray) { val out = ArrayList<Long>(); var v = 0L; var s = 0; for (b in x) { v = v or ((b.toLong() and 0x7F) shl s); if (b >= 0) { out += v; v = 0; s = 0 } else s += 7 }; out } else listOf(x as Long) }
}

/** Steam answered, but not with a yes. The numbers are Steam's own (5 wrong or expired sign-in, 15 not allowed, 84 too many tries). */
class SteamNo(val code: Int, what: String) : IOException("$what: $code")

/** A WebSocket (RFC 6455), only the side that calls. */
private class Socket(host: String, port: Int, path: String) {
    private val s = SSLSocketFactory.getDefault().createSocket() as SSLSocket; private val i: DataInputStream; private val o: OutputStream; private val r = java.security.SecureRandom()
    init {
        try {
            s.connect(InetSocketAddress(host, port), 8000); s.soTimeout = 8000; s.tcpNoDelay = true
            s.sslParameters = s.sslParameters.apply { endpointIdentificationAlgorithm = "HTTPS"; serverNames = listOf(javax.net.ssl.SNIHostName(host)) }
            s.startHandshake(); i = DataInputStream(s.inputStream.buffered()); o = s.outputStream
            val key = java.util.Base64.getEncoder().encodeToString(ByteArray(16).also(r::nextBytes))
            o.write("GET $path HTTP/1.1\r\nHost: $host:$port\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: $key\r\nSec-WebSocket-Version: 13\r\n\r\n".toByteArray()); o.flush()
            val head = StringBuilder(); while (!head.endsWith("\r\n\r\n")) { if (head.length > 16384) throw IOException("websocket"); head.append(i.readUnsignedByte().toChar()) }
            val want = java.util.Base64.getEncoder().encodeToString(java.security.MessageDigest.getInstance("SHA-1").digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").toByteArray()))
            if (!head.startsWith("HTTP/1.1 101") || !head.contains(want)) throw IOException("websocket " + head.lines().first())
            s.soTimeout = 90_000
        } catch (e: Throwable) { runCatching { s.close() }; throw e }
    }
    @Synchronized private fun send(kind: Int, d: ByteArray) {
        val h = ByteArrayOutputStream(); h.write(0x80 or kind)
        when { d.size < 126 -> h.write(0x80 or d.size); d.size < 65536 -> { h.write(0x80 or 126); h.write(d.size shr 8); h.write(d.size and 0xFF) }; else -> { h.write(0x80 or 127); for (x in 7 downTo 0) h.write((d.size.toLong() ushr (8 * x)).toInt() and 0xFF) } }
        val m = ByteArray(4).also(r::nextBytes); h.write(m); for (x in d.indices) h.write(d[x].toInt() xor m[x and 3].toInt()); o.write(h.toByteArray()); o.flush()
    }
    fun send(d: ByteArray) = send(2, d)
    fun next(): ByteArray {
        val all = ByteArrayOutputStream()
        while (true) {
            val a = i.readUnsignedByte(); val b = i.readUnsignedByte(); var n = (b and 0x7F).toLong(); if (n == 126L) n = i.readUnsignedShort().toLong() else if (n == 127L) n = i.readLong()
            if (n < 0 || n + all.size() > 64L shl 20) throw IOException("websocket"); val d = ByteArray(n.toInt()); i.readFully(d)
            when (a and 15) { 8 -> throw EOFException("closed"); 9 -> send(10, d); 10 -> {}; else -> { all.write(d); if (a and 0x80 != 0) return all.toByteArray() } }
        }
    }
    fun close() { runCatching { s.close() } }
}

/** A line to Steam itself, as its own client has one: signs in, asks questions, gets answers. Everything here blocks: never on the main thread. */
class Cm : AutoCloseable {
    private class Reply(val head: Got, val body: ByteArray)
    private class Ask(val many: Boolean) { val parts = ArrayList<Got>(); val done = CompletableFuture<Reply>() }
    private lateinit var s: Socket
    private val jobs = AtomicLong(1); private val open = ConcurrentHashMap<Long, Ask>(); private val logon = CompletableFuture<Reply>()
    @Volatile private var id = 0L; @Volatile private var session = 0; @Volatile private var over: IOException? = null
    /** Where Steam thinks this phone is; its servers nearby are sorted by it. */
    @Volatile var cell = 0; private set
    val steamId get() = id
    val alive get() = over == null

    fun connect() = apply {
        val all = servers(); var last: Exception? = null
        for (h in all.take(6)) try { s = Socket(h.substringBefore(':'), h.substringAfter(':', "443").toInt(), "/cmsocket/"); last = null; break } catch (e: IOException) { last = e }
        last?.let { throw it }
        send(HELLO, Put().num(1, PROTOCOL).done(), 0, null)
        Thread({ try { while (true) take(s.next()) } catch (e: Exception) { end(if (e is IOException) e else IOException(e)) } }, "steam").apply { isDaemon = true }.start()
    }
    private fun end(e: IOException) { if (over == null) over = e; s.close(); for (a in open.values) a.done.completeExceptionally(e); logon.completeExceptionally(e) }
    override fun close() { if (::s.isInitialized) { runCatching { if (id != 0L && over == null) send(LOGOFF, ByteArray(0), 0, null) }; end(IOException("closed")) } }

    private fun send(kind: Int, body: ByteArray, job: Long, target: String?) {
        over?.let { throw it }
        val h = Put(); if (id != 0L) h.fix64(1, id); if (session != 0) h.num(2, session); if (job != 0L) h.fix64(10, job); if (target != null) h.put(12, target).num(32, 1)
        val head = h.done(); val d = java.nio.ByteBuffer.allocate(8 + head.size + body.size).order(java.nio.ByteOrder.LITTLE_ENDIAN); d.putInt(kind or PROTO).putInt(head.size).put(head).put(body); s.send(d.array())
    }
    private fun take(d: ByteArray) {
        val b = java.nio.ByteBuffer.wrap(d).order(java.nio.ByteOrder.LITTLE_ENDIAN); if (d.size < 8) return; val kind = b.int; if (kind and PROTO == 0) return
        val n = b.int; if (n < 0 || n > d.size - 8) return; val head = Got(d, 8, 8 + n); val body = d.copyOfRange(8 + n, d.size)
        when (val k = kind and PROTO.inv()) {
            MULTI -> { val m = Got(body); val all = if (m.int(1) > 0) GZIPInputStream(m.bytes(2).inputStream()).readBytes() else m.bytes(2); var at = 0
                while (at + 4 <= all.size) { val l = java.nio.ByteBuffer.wrap(all, at, 4).order(java.nio.ByteOrder.LITTLE_ENDIAN).int; at += 4; if (l < 0 || l > all.size - at) break; take(all.copyOfRange(at, at + l)); at += l } }
            LOGGED_ON -> { val m = Got(body); if (m.int(1) == 1) { id = head.num(1); session = head.int(2); cell = m.int(7); beat(m.int(3).coerceIn(5, 60)) }; logon.complete(Reply(head, body)) }
            LOGGED_OFF -> end(SteamNo(Got(body).int(1), "signed off"))
            else -> { val a = open[head.num(11)] ?: return
                // A long list comes in several parts.
                if (a.many) { val g = Got(body); a.parts += g; if (k == INFO + 1 && g.yes(6)) return }
                open.remove(head.num(11)); a.done.complete(Reply(head, body)) }
        }
    }
    private fun beat(every: Int) = Thread({ try { while (over == null) { Thread.sleep(every * 1000L); send(BEAT, ByteArray(0), 0, null) } } catch (_: Exception) { } }, "steam-beat").apply { isDaemon = true }.start()
    private fun <T> wait(f: CompletableFuture<T>, s: Long = 25): T = try { f.get(s, TimeUnit.SECONDS) } catch (e: ExecutionException) { throw e.cause as? IOException ?: IOException(e.cause) } catch (_: TimeoutException) { throw IOException("Steam does not answer") }
    private fun ask(kind: Int, body: ByteArray, target: String? = null, many: Boolean = false): Pair<Reply, List<Got>> {
        val job = jobs.getAndIncrement(); val a = Ask(many); open[job] = a
        try { send(kind, body, job, target); return wait(a.done) to a.parts } finally { open.remove(job) }
    }

    /** One of Steam's services, "Player.GetOwnedGames#1". */
    fun call(name: String, body: Put = Put()): Got {
        val (r, _) = ask(if (id == 0L) CALL_BEFORE else CALL, body.done(), name); val e = r.head.int(13); if (e != 1 && e != 0) throw SteamNo(e, name); return Got(r.body)
    }

    /** With what Steam gave at the sign-in, or with nothing: then only what is open to everybody. */
    fun signIn(account: String?, token: String?) {
        id = if (token == null) (1L shl 56) or (10L shl 52) else Jwt.steamId(token)?.toLong() ?: throw IOException("token")
        val m = Put().num(1, PROTOCOL).num(5, 1771).put(6, "english").num(7, if (token == null) 0 else 16)
        // A number of its own: with the same one Steam would throw out the client at home in the same network.
        m.put(11, Put().fix32(1, java.security.SecureRandom().nextInt()))
        if (token != null) m.put(50, account ?: "").yes(8).yes(102).put(96, "Medium").put(108, token)
        send(LOGON, m.done(), 0, null)
        val r = wait(logon); val e = Got(r.body).int(1); if (e != 1) { id = 0; throw SteamNo(e, "sign-in") }
    }

    /** What Steam knows about games, as its own text format. */
    fun info(apps: List<Int>): Map<Int, Vdf> {
        val tokens = ask(TOKEN, Put().apply { for (a in apps) num(2, a) }.done()).let { Got(it.first.body) }.all(3).associate { it.int(1) to it.num(2) }
        val (_, parts) = ask(INFO, Put().apply { for (a in apps) put(2, Put().num(1, a).num(2, tokens[a] ?: 0L)) }.num(3, 0).done(), many = true)
        val out = HashMap<Int, Vdf>()
        for (p in parts) for (a in p.all(1)) {
            var d = a.bytes(5)
            // Very long ones lie on a server beside it.
            if (d.isEmpty() && p.has(8)) d = runCatching { GZIPInputStream(Web.bytes("https://${p.text(8)}/appinfo/${a.int(1)}/sha/${a.bytes(4).joinToString("") { "%02x".format(it) }}.txt.gz", 32 shl 20).inputStream()).readBytes() }.getOrDefault(d)
            if (d.isNotEmpty()) out[a.int(1)] = Vdf.read(String(d).trimEnd('\u0000'))
        }
        return out
    }
    fun depotKey(app: Int, depot: Int): ByteArray { val g = Got(ask(DEPOT_KEY, Put().num(1, depot).num(2, app).done()).first.body); if (g.int(1) != 1) throw SteamNo(g.int(1), "depot $depot"); return g.bytes(3) }

    companion object {
        private const val PROTO = 0x80000000.toInt(); private const val PROTOCOL = 65581
        private const val MULTI = 1; private const val CALL = 151; private const val CALL_BEFORE = 9804; private const val BEAT = 703; private const val LOGOFF = 706; private const val LOGGED_ON = 751; private const val LOGGED_OFF = 757
        private const val DEPOT_KEY = 5438; private const val LOGON = 5514; private const val INFO = 8903; private const val TOKEN = 8905; private const val HELLO = 9805
        private fun servers(): List<String> {
            val t = String(Web.bytes("https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/?cellid=0&cmtype=websockets", 1 shl 20))
            return Regex("\"endpoint\"\\s*:\\s*\"([A-Za-z0-9.-]+\\.steamserver\\.net:\\d+)\"").findAll(t).map { it.groupValues[1] }.toList().ifEmpty { throw IOException("no server of Steam's") }
        }
    }
}

/** A plain question to a web server. */
object Web {
    fun bytes(url: String, max: Int): ByteArray {
        val c = URL(url).openConnection() as HttpURLConnection; c.connectTimeout = 8000; c.readTimeout = 20000; c.setRequestProperty("User-Agent", "Valve/Steam HTTP Client 1.0"); c.setRequestProperty("Accept-Encoding", "identity")
        val code = c.responseCode; if (code != 200) { runCatching { c.errorStream?.close() }; throw Status(code) }
        // Read to its end and closed, the connection serves the next piece, too.
        return c.inputStream.use { i -> val o = ByteArrayOutputStream(maxOf(c.contentLength, 1024).coerceAtMost(max)); val b = ByteArray(1 shl 16); while (true) { val n = i.read(b); if (n < 0) break; if (o.size() + n > max) throw IOException("too long"); o.write(b, 0, n) }; if (c.contentLength > 0 && o.size() != c.contentLength) throw EOFException(); o.toByteArray() }
    }
    class Status(val code: Int) : IOException("status $code")
}

/** The readable part of Steam's keys. Whether they are real is Steam's business. */
object Jwt {
    private fun claims(t: String) = runCatching { String(java.util.Base64.getUrlDecoder().decode(t.split('.')[1])) }.getOrNull()
    fun steamId(t: String) = claims(t)?.let { Regex("\"sub\"\\s*:\\s*\"(\\d+)\"").find(it)?.groupValues?.get(1) }
    fun until(t: String) = claims(t)?.let { Regex("\"exp\"\\s*:\\s*(\\d+)").find(it)?.groupValues?.get(1)?.toLong() } ?: 0L
}

/** Valve's text format: names with a text or with more names inside. */
class Vdf(val text: String? = null) {
    val kids = LinkedHashMap<String, Vdf>()
    operator fun get(k: String): Vdf? = kids[k.lowercase()]
    fun at(vararg way: String): Vdf? = way.fold(this as Vdf?) { v, k -> v?.get(k) }
    fun str(vararg way: String): String = at(*way)?.text.orEmpty()
    companion object {
        fun read(s: String): Vdf {
            var i = 0; val open = Any(); val shut = Any()
            fun next(): Any? {
                while (i < s.length) { val c = s[i]; if (c.isWhitespace()) i++ else if (c == '/' && s.startsWith("//", i)) { while (i < s.length && s[i] != '\n') i++ } else break }
                if (i >= s.length) return null
                return when (s[i]) { '{' -> { i++; open }; '}' -> { i++; shut }
                    '"' -> { i++; val b = StringBuilder(); while (i < s.length && s[i] != '"') { if (s[i] == '\\' && i + 1 < s.length) { i++; b.append(when (s[i]) { 'n' -> '\n'; 't' -> '\t'; else -> s[i] }) } else b.append(s[i]); i++ }; i++; b.toString() }
                    else -> { val from = i; while (i < s.length && !s[i].isWhitespace() && s[i] !in "{}\"") i++; s.substring(from, i) } }
            }
            fun fill(v: Vdf, deep: Int) { while (true) { val k = next(); if (k !is String) return; val w = next() ?: return; if (w === open) { if (deep > 60) throw IOException("vdf"); fill(v.kids.getOrPut(k.lowercase()) { Vdf() }, deep + 1) } else if (w is String) v.kids[k.lowercase()] = Vdf(w) else return } }
            return Vdf().also { fill(it, 0) }.let { r -> r.kids.values.singleOrNull()?.takeIf { it.text == null } ?: r }
        }
    }
}
