package app.medium.companion

import android.view.KeyEvent.*
import org.junit.Assert.*
import org.junit.Test

class TouchTest {
    @Test fun stickBecomesKeys() {
        val l = Layout(Walk.Wasd); assertEquals(emptySet<Int>(), walking(0f, -1f, Layout()))
        assertEquals(emptySet<Int>(), walking(.1f, .1f, l))
        assertEquals(setOf(KEYCODE_W), walking(0f, -1f, l)); assertEquals(setOf(KEYCODE_S, KEYCODE_D), walking(.7f, .7f, l)); assertEquals(setOf(KEYCODE_A), walking(-1f, .1f, l))
        assertTrue(KEYCODE_SHIFT_LEFT in walking(0f, -1.8f, l)); assertFalse(KEYCODE_SHIFT_LEFT in walking(0f, -1.8f, l.copy(run = false)))
        assertEquals(setOf(KEYCODE_DPAD_UP), walking(0f, -1f, l.copy(walk = Walk.Arrows))); assertEquals(emptySet<Int>(), walking(0f, -1f, l.copy(walk = Walk.Finger)))
    }
}
