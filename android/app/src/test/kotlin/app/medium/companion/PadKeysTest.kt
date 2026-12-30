package app.medium.companion

import android.view.KeyEvent.*
import org.junit.Assert.*
import org.junit.Test

class PadKeysTest {
    @Test fun buttonsBecomeKeys() {
        val keys = Layout(Walk.Wasd); val mouse = Layout(Walk.Finger)
        assertEquals(emptySet<Int>(), PadKeys.wanted(PadState(), keys))
        assertEquals(setOf(KEYCODE_SPACE, KEYCODE_W), PadKeys.wanted(PadState(Btn.A, ly = 1f), keys))
        assertEquals(setOf(KEYCODE_DPAD_LEFT), PadKeys.wanted(PadState(lx = -1f), Layout(Walk.Arrows)))
        assertEquals(setOf(-1, -2), PadKeys.wanted(PadState(lt = 255, rt = 255), keys))
        // The left stick is the pointer there and presses nothing; A clicks.
        assertEquals(setOf(-1), PadKeys.wanted(PadState(Btn.A, lx = 1f), mouse))
        assertEquals(setOf(KEYCODE_ESCAPE, KEYCODE_DPAD_UP), PadKeys.wanted(PadState(Btn.START or Btn.UP), mouse))
    }
    @Test fun sticksRestInTheMiddleAndReachTheEdge() {
        assertEquals(0f to 0f, PadKeys.speed(.1f, .1f)); assertEquals(900f, PadKeys.speed(1f, 0f).first, .5f); assertTrue(PadKeys.speed(.4f, 0f).first in 20f..200f); assertEquals(-900f, PadKeys.speed(0f, -1f).second, .5f)
    }
    @Test fun knowsWhetherAGameLooksForAController() {
        fun line(f: String) = "7f00-7f10 r-xp 00000000 fe:2c 1234   /data/data/x/files/$f"
        for (f in listOf("wine/dxvk/x64/xinput1_4.dll", "wine/aarch64-windows/dinput8.dll", "a/windows.gaming.input.dll", "a/HID.dll")) assertTrue(f, PadUse.uses(sequenceOf(line("ntdll.dll"), line(f))))
        assertFalse(PadUse.uses(sequenceOf(line("ntdll.dll"), line("user32.dll"), line("hidden.dll"))))
    }
}
