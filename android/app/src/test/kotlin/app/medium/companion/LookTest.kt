package app.medium.companion

import org.junit.Assert.*
import org.junit.Test

class LookTest {
    private fun c(r: Int, g: Int, b: Int) = (255 shl 24) or (r shl 16) or (g shl 8) or b

    @Test fun vividColourWins() {
        // Much dull brown and a little strong blue: the window takes the blue, not a mixture of both.
        val (h, _) = hue(IntArray(100) { if (it < 70) c(70, 60, 52) else c(20, 60, 230) })
        assertTrue("$h", h in 215f..240f)
    }
    @Test fun redOnTheEdgeStaysRed() {
        // Red lies on both sides of 0 degrees.
        val (h, _) = hue(IntArray(100) { if (it % 2 == 0) c(220, 20, 30) else c(220, 30, 20) })
        assertTrue("$h", h < 15f || h > 345f)
    }
    @Test fun greyArtGetsACalmBlue() { assertEquals(225f, hue(IntArray(50) { c(it * 5, it * 5, it * 5) }).first, 0.1f) }
    @Test fun neverGarish() { assertTrue(hue(IntArray(50) { c(255, 0, 0) }).second <= 0.66f) }
}
