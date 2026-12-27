package app.medium.companion

import org.junit.Assert.*
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** The file has to lie exactly as rosetta/xinput/xinput.c (PHONE) reads it. */
class GamePadTest {
    @Test fun writesWhatTheGameReads() {
        val b = ByteBuffer.allocate(GamePad.Size).order(ByteOrder.LITTLE_ENDIAN); val w = GamePad.Writer(b)
        assertEquals(0x4441504d, b.getInt(0)); w.on(true); assertEquals(1, b.getInt(4))
        val before = b.getInt(28); w.set(PadState(Btn.A or Btn.LB, lt = 200, lx = 1f, ry = -1f))
        assertEquals(0, b.getInt(12) and 1); assertEquals(before + 1, b.getInt(28))
        assertEquals(Btn.A or Btn.LB, b.getShort(16).toInt() and 0xffff); assertEquals(200, b.get(18).toInt() and 0xff)
        assertEquals(32767, b.getShort(20).toInt()); assertEquals(-32767, b.getShort(26).toInt())
        b.putShort(32, 40000.toShort()); val beat = b.getInt(8); assertEquals(40000 to 0, w.tick()); assertEquals(beat + 1, b.getInt(8))
    }
}
