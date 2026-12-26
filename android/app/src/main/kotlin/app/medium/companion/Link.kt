package app.medium.companion

import android.net.Uri
import android.os.Process
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.DataInputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.locks.LockSupport

/** One Medium this phone belongs to. */
data class Host(val id: String, val name: String, val platform: String, val hosts: List<String>, val port: Int, val key: String) {
    fun json() = JSONObject().put("id", id).put("name", name).put("platform", platform).put("hosts", JSONArray(hosts)).put("port", port).put("key", key)
    companion object {
        fun of(o: JSONObject) = Host(o.getString("id"), o.getString("name"), o.optString("platform"), o.getJSONArray("hosts").strings(), o.getInt("port"), o.getString("key"))
    }
}

/** What the QR code says. */
data class Offer(val home: Host) {
    companion object {
        fun of(link: String): Offer? = runCatching {
            val u = Uri.parse(link)
            if (!u.scheme.equals("medium", true) || !u.host.equals("pair", true)) return null
            fun q(k: String) = u.getQueryParameter(u.queryParameterNames.first { it.equals(k, true) })!!
            val key = java.util.Base64.getUrlDecoder().decode(q("k"))
            // Only addresses of a home network: a link from elsewhere must not lead the phone out into the internet.
            val hosts = q("h").split(",").filter(::isLocal).take(6)
            if (key.size != 32 || hosts.isEmpty()) return null
            Offer(Host(q("i").take(64), q("n").take(60), "", hosts, q("p").toInt().also { require(it in 1024..65535) }, Wire.b64(key)))
        }.getOrNull()

        fun isLocal(h: String): Boolean {
            val p = h.split(".").map { it.toIntOrNull() ?: return false }
            if (p.size != 4 || p.any { it !in 0..255 }) return false
            // Development builds may talk to a test server through the cable.
            if (p == listOf(127, 0, 0, 1)) return App.now.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
            return p[0] == 10 || p[0] == 192 && p[1] == 168 || p[0] == 172 && p[1] in 16..31 || p[0] == 169 && p[1] == 254 || p[0] == 100 && p[1] in 64..127
        }
    }
}

/**
 * The connection to Medium. It lives while the app is in front, looks for Medium again when the address changed, and passes
 * everything it hears to [Shelf]. `state` is for the screen.
 */
object Link {
    enum class State { None, Searching, Connected }

    var state by mutableStateOf(State.None); private set
    var home by mutableStateOf<Host?>(null); private set
    /** The code did not work: too old, or another network. */
    var pairFailed by mutableStateOf(false)
    var pairing by mutableStateOf(false); private set

    @Volatile private var wanted = false
    @Volatile private var offer: Offer? = null
    /** With a new code the computer may first have to ask its user whether Medium may accept connections: the phone tries on meanwhile. */
    @Volatile private var until = 0L
    @Volatile private var refused = 0
    @Volatile private var reached = false
    /** Connected, then closed by the other side before it said anything. */
    @Volatile private var dropped = false
    @Volatile private var socket: Socket? = null
    private var worker: Thread? = null
    private val out = Executors.newSingleThreadExecutor { Thread(it, "medium-out") }
    private class Session(val socket: Socket, val c2s: ByteArray, val s2c: ByteArray, val udp: ByteArray) {
        var sent = 0L
        @Volatile var tag: ByteArray? = null
        /** Never the same number twice under one key, also when the controller is opened again. */
        val packets = java.util.concurrent.atomic.AtomicLong()
    }
    @Volatile private var session: Session? = null

    fun load() { if (home == null) home = Keep.home(); if (home != null && state == State.None) state = State.Searching }

    /** Each start gets a thread of its own; an older one sees that it is out of date and ends. */
    @Volatile private var round = 0
    fun start() { if (wanted) { LockSupport.unpark(worker); return }; wanted = true; val mine = ++round; worker = Thread({ run(mine) }, "medium-link").also { it.isDaemon = true; it.start() } }
    fun stop() { wanted = false; round++; Pad.stop(); drop(); LockSupport.unpark(worker) }
    private fun drop() { val s = socket; socket = null; Thread { runCatching { s?.close() } }.start() }

    fun cancel() { offer = null; pairing = false; drop() }
    fun pair(o: Offer) { offer = o; until = System.nanoTime() + 90_000_000_000; refused = 0; pairFailed = false; pairing = true; drop(); start() }
    fun forget() { home = null; offer = null; Keep.forget(); Shelf.clear(); state = State.None; drop(); Me.again() }

    private fun run(mine: Int) {
        var pause = 300L; var closed = 0; var said = false
        while (round == mine) {
            val o = offer; val h = o?.home ?: home
            if (h == null) { LockSupport.parkNanos(400_000_000); continue }
            if (state != State.Connected) ui { state = State.Searching }
            val was = System.nanoTime(); reached = false; dropped = false
            val ok = runCatching { talk(h, o != null, mine) }.onFailure { android.util.Log.i("Medium", "link: ${it.javaClass.simpleName}") }
            // While macOS asks its user about Medium, its firewall takes connections and drops them at once: only an answer from Medium itself counts.
            if (o != null && offer === o && ok.isFailure) { if (reached) refused++; if (refused < 3 && System.nanoTime() < until) { if (round == mine) LockSupport.parkNanos(700_000_000); continue } }
            if (o != null && offer === o) { offer = null; ui { pairing = false; pairFailed = ok.isFailure; if (pairFailed && home != null) Shelf.note = t("That did not work. Show a new code and try again; both have to be in the same Wi-Fi.", "Das hat nicht geklappt. Zeig einen neuen Code an und versuch es noch einmal; beide müssen im selben WLAN sein.") } }
            // The computer is there and hangs up each time: it no longer knows this phone.
            if (o == null) { if (ok.isFailure && dropped) closed++ else closed = 0; if (closed == 5 && !said) { said = true; ui { Shelf.note = t("Medium on your computer does not know this phone any more. Show a new code there and connect again.", "Medium an deinem Computer kennt dieses Handy nicht mehr. Zeig dort einen neuen Code an und verbinde es neu.") } } }
            Pad.lost()
            if (round != mine) return
            ui { state = if (home == null) State.None else State.Searching; Shelf.away() }
            if (System.nanoTime() - was > 5_000_000_000) pause = 300
            LockSupport.parkNanos(pause * 1_000_000); pause = (pause * 2).coerceAtMost(4000)
        }
    }

    /** Asks the whole network where Medium is; only the right one can answer. */
    private fun find(h: Host): String? = runCatching {
        DatagramSocket().use { s ->
            s.broadcast = true; s.soTimeout = 700
            val ask = Wire.random(16); val key = Wire.unb64(h.key)!!
            val d = byteArrayOf(2) + ask + Wire.sign(key, "find", ask)
            val to = java.net.NetworkInterface.getNetworkInterfaces().toList().filter { it.isUp && !it.isLoopback }.flatMap { n -> n.interfaceAddresses.mapNotNull { it.broadcast } } + InetAddress.getByName("255.255.255.255")
            to.forEach { runCatching { s.send(DatagramPacket(d, d.size, it, h.port)) } }
            val p = DatagramPacket(ByteArray(64), 64)
            while (true) {
                s.receive(p)
                if (p.length == 17 && p.data[0] == 3.toByte() && Wire.same(p.data.copyOfRange(1, 17), Wire.sign(key, "here", ask))) return p.address.hostAddress
            }
            @Suppress("UNREACHABLE_CODE") null
        }
    }.getOrNull()

    private fun connect(h: Host): Socket {
        val hosts = h.hosts.toMutableList()
        find(h)?.let { hosts.remove(it); hosts.add(0, it) }
        var last: Exception = java.io.IOException("no address")
        for (a in hosts) try {
            val s = Socket(); s.tcpNoDelay = true; s.keepAlive = true
            s.connect(InetSocketAddress(a, h.port), 1500)
            return s
        } catch (e: java.io.IOException) { last = e }
        throw last
    }

    private fun talk(h: Host, isNew: Boolean, round: Int) {
        val s = connect(h); var own: Session? = null
        // Meanwhile the app may have gone and come back: then a newer thread does this.
        if (this.round != round) { s.close(); return }
        socket = s; watch(s)
        try { s.use {
            val i = DataInputStream(s.getInputStream().buffered()); val o = s.getOutputStream()
            s.soTimeout = 6000
            val mine = Wire.random(16)
            Wire.write(o, JSONObject().put("v", 1).put("i", Keep.me()).put("n", Wire.b64(mine)).put("pair", isNew).toString().toByteArray())
            val answer = try { Wire.read(i, 2048) } catch (e: java.io.IOException) { dropped = e !is java.net.SocketTimeoutException; throw e }
            val salt = mine + Wire.unb64(JSONObject(String(answer)).getString("n"))!!
            reached = true
            val secret = Wire.unb64(h.key)!!
            val me = Session(s, Wire.key(secret, salt, "medium c2s"), Wire.key(secret, salt, "medium s2c"), Wire.key(secret, salt, "medium udp"))
            session = me; own = me
            say("hello") { put("name", Keep.phoneName()) }
            var heard = 0L
            while (true) {
                val d = Wire.open(Wire.read(i), me.s2c, heard++)
                // One message that makes no sense is left out; the line stays.
                val m = runCatching { JSONObject(String(d)) }.getOrNull() ?: continue
                if (m.optString("t") == "welcome") {
                    s.soTimeout = 0
                    me.tag = Wire.unb64(m.getString("tag"))
                    val here = s.inetAddress.hostAddress!!
                    val now = h.copy(name = m.optString("name", h.name).take(60), platform = m.optString("platform"), hosts = (listOf(here) + h.hosts).distinct().take(6), key = m.optString("key").ifEmpty { h.key })
                    Keep.home(now)
                    offer = null
                    ui { if (home?.id != now.id) Shelf.clear(); home = now; state = State.Connected; pairing = false; pairFailed = false }
                    say("library"); say("wishes"); say("friends")
                    Pad.back()
                } else runCatching { Shelf.take(m) }.onFailure { android.util.Log.i("Medium", "message: ${it.javaClass.simpleName}") }
            }
        } } finally { if (session === own) session = null }
    }

    /** A computer that sleeps or loses its network says no goodbye: Android asks it every few seconds and ends the line after about 20. */
    private fun watch(s: Socket) { runCatching { android.os.ParcelFileDescriptor.fromSocket(s).use { p ->
        for ((name, v) in listOf(4 to 8, 5 to 4, 6 to 3)) android.system.Os.setsockoptInt(p.fileDescriptor, android.system.OsConstants.IPPROTO_TCP, name, v)   // TCP_KEEPIDLE, KEEPINTVL, KEEPCNT
        android.system.Os.setsockoptInt(p.fileDescriptor, android.system.OsConstants.IPPROTO_TCP, android.system.OsConstants.TCP_USER_TIMEOUT, 20_000)
    } } }

    fun say(t: String, more: JSONObject.() -> Unit = {}) {
        val d = JSONObject().put("t", t).apply(more).toString().toByteArray()
        out.execute { session?.let { s -> runCatching { Wire.write(s.socket.getOutputStream(), Wire.seal(d, s.c2s, s.sent++)) }.onFailure { runCatching { s.socket.close() } } } }
    }

    /** A second line only for a game's files, so that a big copy never holds up the controller. */
    class Copy : java.io.Closeable {
        private val s: Socket; private val i: DataInputStream; private val me: Session; private var heard = 0L; private var first = true
        init {
            val h = home ?: throw java.io.IOException("not paired")
            s = connect(h)
            try {
                watch(s); s.soTimeout = 20_000; i = DataInputStream(s.getInputStream().buffered(1 shl 17))
                val mine = Wire.random(16); Wire.write(s.getOutputStream(), JSONObject().put("v", 1).put("i", Keep.me()).put("n", Wire.b64(mine)).put("pair", false).toString().toByteArray())
                val salt = mine + Wire.unb64(JSONObject(String(Wire.read(i, 2048))).getString("n"))!!; val key = Wire.unb64(h.key)!!
                me = Session(s, Wire.key(key, salt, "medium c2s"), Wire.key(key, salt, "medium s2c"), Wire.key(key, salt, "medium udp"))
            } catch (e: Exception) { close(); throw e }
        }
        private fun send(o: JSONObject) = Wire.write(s.getOutputStream(), Wire.seal(o.toString().toByteArray(), me.c2s, me.sent++))
        private fun next(most: Int = 48 shl 20) = Wire.open(Wire.read(i, most), me.s2c, heard++)
        fun list(id: String): JSONObject {
            send(JSONObject().put("t", "files").put("id", id))
            while (true) { val m = JSONObject(String(next())); when (m.optString("t")) { "files" -> return m; "note" -> throw Here.Trouble(words(m.optString("text"))); else -> {} } }
        }
        fun ask(n: Int, at: Long, size: Int) = send(JSONObject().put("t", "file").put("n", n).put("at", at).put("size", size))
        /** One piece: a zero byte, then the content. */
        fun piece(): ByteArray { while (true) { val d = next(); if (d[0] == 0.toByte()) return d } }
        override fun close() { runCatching { s.close() } }
    }

    /** The controller's packets, on a thread of their own that does nothing else. */
    object Pad {
        @Volatile private var now = PadState()
        @Volatile private var on = false
        private var sender: Thread? = null
        /** Stopped and started again at once: the old thread sees that it is out of date. */
        @Volatile private var turn = 0
        @Volatile var battery = 255
        /** What the game wants to be felt: 0…65535 each. */
        @Volatile var rumble: ((Int, Int) -> Unit)? = null

        fun start() { if (on) return; on = true; now = PadState(); say("pad") { put("on", true) }; val mine = ++turn; sender = Thread({ run(mine) }, "medium-pad").also { it.start() } }
        fun stop() { if (!on) return; on = false; now = PadState(); LockSupport.unpark(sender); say("pad") { put("on", false) } }
        fun set(s: PadState) { if (s != now) { now = s; LockSupport.unpark(sender) } }
        internal fun lost() { rumble?.invoke(0, 0) }
        internal fun back() { if (on) say("pad") { put("on", true) } }

        private fun run(mine: Int) {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_DISPLAY)
            val u = DatagramSocket(); runCatching { u.trafficClass = 0xB8 }   // Wi-Fi's fast lane
            var last: PadState? = null
            while (on && turn == mine) {
                val s = session; val tag = s?.tag; val state = now
                if (s == null || tag == null) { LockSupport.parkNanos(50_000_000); continue }
                val changed = state != last
                // A changed state goes twice, so that one lost packet does not cost the button.
                repeat(if (changed) 2 else 1) {
                    val n = s.packets.getAndIncrement()
                    val body = Wire.seal(state.bytes(battery), s.udp, n)
                    val d = ByteBuffer.allocate(13 + body.size).put(1).put(tag).putLong(n).put(body).array()
                    runCatching { u.send(DatagramPacket(d, d.size, s.socket.inetAddress, s.socket.port)) }
                }
                last = state
                if (now == state) LockSupport.parkNanos(if (state == PadState()) 100_000_000 else 30_000_000)
            }
            u.close()
        }
    }
}
