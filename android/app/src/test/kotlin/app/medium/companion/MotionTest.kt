package app.medium.companion

import org.junit.Assert.*
import org.junit.Test

class MotionTest {
    private fun jolt(s: Shake, at: Long) = s.take(25f, 0f, 9.81f, at)

    @Test fun shakeNeedsThreeJolts() {
        val s = Shake()
        assertFalse(s.take(0f, 0f, 9.81f, 0)); assertFalse(jolt(s, 100)); assertFalse(jolt(s, 150)); assertFalse(jolt(s, 300)); assertTrue(jolt(s, 500))
        // Quiet for a while after it.
        assertFalse(jolt(s, 700)); assertFalse(jolt(s, 900)); assertFalse(jolt(s, 1100))
        assertFalse(jolt(s, 2100)); assertFalse(jolt(s, 2300)); assertTrue(jolt(s, 2500))
    }
    @Test fun slowBumpsAreNoShake() {
        val s = Shake()
        for (i in 0..5) assertFalse(jolt(s, i * 1000L))
    }
    @Test fun sevenQuickTaps() {
        val t = Taps()
        for (i in 0..5) assertFalse(t.tap(i * 200L))
        assertTrue(t.tap(1200))
        assertFalse(t.tap(1300))
        val slow = Taps()
        for (i in 0..5) assertFalse(slow.tap(i * 200L))
        assertFalse(slow.tap(3000))
    }
    @Test fun discSlowsAndStands() {
        var v = 3000f; var n = 0
        while (v != 0f && n < 100_000) { val next = Spin.coast(v, 1f / 120); assertTrue(next < v); v = next; n++ }
        assertEquals(0f, v); assertTrue(n / 120f in 5f..30f)
        assertEquals(0f, Spin.coast(0f, 0.01f)); assertTrue(Spin.coast(-3000f, 0.01f) > -3000f)
    }
    @Test fun pushesAddUp() {
        assertEquals(5000f, Spin.released(2000f, 3000f)); assertEquals(-3000f, Spin.released(2000f, -3000f))
        assertEquals(0f, Spin.released(2000f, 0f)); assertEquals(Spin.Most, Spin.released(8000f, 8000f))
        assertEquals(1000f, Spin.push(listOf(0L to 0f, 20L to 20f, 40L to 40f), 40))
        assertEquals(0f, Spin.push(listOf(0L to 0f, 20L to 90f), 500))
        assertEquals(20f, Spin.step(170f, -170f)); assertEquals(-20f, Spin.step(-170f, 170f))
    }
    @Test fun speedWords() {
        assertNull(Spin.times(100f)); assertEquals("1x", Spin.times(360f)); assertEquals("4x", Spin.times(-1200f))
        assertEquals("16x", Spin.times(3000f)); assertEquals("52x", Spin.times(7200f))
    }
}
