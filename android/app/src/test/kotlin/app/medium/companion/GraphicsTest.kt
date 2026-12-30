package app.medium.companion

import org.junit.Assert.*
import org.junit.Test

class GraphicsTest {
    /** Everything either DXVK asks for: a driver that lacks nothing. */
    private val all = Dxvk.New.needs + Dxvk.Old.needs
    /** What Qualcomm's driver 800.77 for the Adreno 810 lacks: MEDIUM-ANDROID-A, and report 54456 at vulkan.gpuinfo.org. */
    private val adreno810 = all - setOf("khrLoadStoreOpNone", "maintenance5", "maintenance6")

    @Test fun theDriverDecides() {
        assertEquals(Dxvk.New, Graphics.pick(all, null))
        assertEquals(Dxvk.Old, Graphics.pick(adreno810, null))
        // A Mali chip lacks what the old one insists on; Medium's change to the new one makes up for it (MEDIUM-ANDROID-3).
        assertEquals(Dxvk.New, Graphics.pick(all - setOf("fillModeNonSolid", "textureCompressionBC", "robustBufferAccess2"), null))
        // Neither fits, or nobody knows: as before.
        assertEquals(Dxvk.New, Graphics.pick(adreno810 - "nullDescriptor", null)); assertEquals(Dxvk.New, Graphics.pick(null, null)); assertEquals(Dxvk.New, Graphics.pick(emptySet(), null))
    }
    @Test fun aTestCopyMayForceOne() {
        assertEquals(Dxvk.Old, Graphics.pick(all, "2.6.2")); assertEquals(Dxvk.New, Graphics.pick(adreno810, "3.2.1")); assertEquals(Dxvk.Old, Graphics.pick(adreno810, "nonsense"))
    }
    @Test fun readsTheAnswer() = assertEquals(setOf("maintenance4", "khrSwapchain"), Graphics.read("api 1.3.284\npush 256\nhas maintenance4\nhas khrSwapchain\n"))

    @Test fun aStartThatCannotWorkIsRemembered() {
        val n = Graphics.noted("", "phone1 engine1", "g:\\1\\Game.exe []", "Lacks a part.\n(maintenance5)")
        assertEquals("Lacks a part.\n(maintenance5)", Graphics.known(n, "phone1 engine1", "G:\\1\\game.exe []"))
        // Another game, other arguments, a new driver or a new engine: worth trying.
        assertNull(Graphics.known(n, "phone1 engine1", "g:\\1\\Game.exe [-dx11]")); assertNull(Graphics.known(n, "phone2 engine1", "g:\\1\\Game.exe []")); assertNull(Graphics.known("", "phone1 engine1", "x"))
        // Once per start, others stay, and an update throws all away.
        val two = Graphics.noted(Graphics.noted(n, "phone1 engine1", "b", "B"), "phone1 engine1", "g:\\1\\Game.exe []", "New")
        assertEquals(3, two.lines().size); assertEquals("New", Graphics.known(two, "phone1 engine1", "g:\\1\\Game.exe []")); assertEquals("B", Graphics.known(two, "phone1 engine1", "b"))
        assertEquals(2, Graphics.noted(two, "phone1 engine2", "c", "C").lines().size)
        // "Try anyway" forgets this one start and leaves the others.
        val less = Graphics.without(two, "g:\\1\\Game.exe []"); assertNull(Graphics.known(less, "phone1 engine1", "g:\\1\\Game.exe []")); assertEquals("B", Graphics.known(less, "phone1 engine1", "b"))
    }
}
