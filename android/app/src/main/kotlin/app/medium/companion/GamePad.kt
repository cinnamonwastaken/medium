package app.medium.companion

import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.util.concurrent.atomic.AtomicInteger

/**
 * The controller as Windows games on this phone see it. rosetta/xinput/xinput.c maps the same small file (PHONE), so what is written here is there at once.
 * The Mac writes the same file for games there: launcher's PhoneWire.swift, PhonePadFile.
 */
object GamePad {
    const val Size = 40
    private var to: Writer? = null
    /** Without a controller games show their keys for keyboard and mouse. */
    @Volatile var on = true; set(v) { field = v; to?.on(v) }
    fun set(s: PadState) { to?.set(s) }

    fun begin(a: androidx.activity.ComponentActivity) {
        val f = File(Windows.home(a), "drive_c/medium/controllers/phone.state"); f.parentFile!!.mkdirs()
        val w = RandomAccessFile(f, "rw").use { if (it.length() < Size) it.setLength(Size.toLong()); Writer(it.channel.map(FileChannel.MapMode.READ_WRITE, 0, Size.toLong())) }
        w.on(on); to = w
        val feel = Feel(a); var felt = 0 to 0
        a.lifecycleScope.launch(Dispatchers.Default) {
            // The game takes the controller for gone when this stands still for two seconds.
            a.repeatOnLifecycle(Lifecycle.State.STARTED) { try { while (true) { val r = w.tick(); if (r != felt) { felt = r; feel.rumble(r.first, r.second) }; delay(16) } } finally { felt = 0 to 0; feel.rumble(0, 0) } }
        }
    }

    /** magic, on, beat, seq (odd while it is written), 12 bytes of controller, packet, two motors, battery. */
    class Writer(private val b: ByteBuffer) {
        private var beat: Int; private var packet: Int; private val order = AtomicInteger()
        init { b.order(ByteOrder.LITTLE_ENDIAN); beat = b.getInt(8); packet = b.getInt(28); b.putInt(12, 0); b.putInt(32, 0); b.putInt(36, 255); write(PadState()); b.putInt(0, 0x4441504d) }
        fun on(v: Boolean) { b.putInt(4, if (v) 1 else 0) }
        @Synchronized fun set(s: PadState) = write(s)
        private fun write(s: PadState) {
            b.putInt(12, order.incrementAndGet())
            val d = s.bytes(255); for (i in 0 until 12) b.put(16 + i, d[i])
            b.putInt(28, ++packet); b.putInt(12, order.incrementAndGet())
        }
        fun tick(): Pair<Int, Int> { b.putInt(8, ++beat); return (b.getShort(32).toInt() and 0xffff) to (b.getShort(34).toInt() and 0xffff) }
    }
}
