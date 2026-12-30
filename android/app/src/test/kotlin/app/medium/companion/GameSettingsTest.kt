package app.medium.companion

import org.junit.Assert.*
import org.junit.Test

class GameSettingsTest {
    @Test fun anUntouchedGameStartsAsBefore() { assertTrue(Tune().environment().isEmpty()); assertEquals(720, Tune().lines); assertNull(Tune().args); assertEquals("", Tune().text()); assertEquals("-a=b -c", Tune.of(Tune(args = "-a=b -c").text()).args); assertEquals(Tune(), Tune.of("")) }
    @Test fun whatIsSetComesBack() {
        val t = Tune(1080, 30, "2.6.2", false, Tune.Care.Careful, ""); assertEquals(t, Tune.of(t.text()))
        for (c in Tune.Care.entries) assertEquals(c, Tune.of(Tune(care = c).text()).care)
    }
    @Test fun nonsenseCountsAsUntouched() = assertEquals(Tune(), Tune.of("lines=7\nlimit=-3\ndxvk=9.9\ncare=Wild\nrubbish"))
    @Test fun theEngineIsTold() {
        assertEquals(listOf("DXVK_CONFIG=dxgi.maxFrameRate = 40;d3d9.maxFrameRate = 40", "VKD3D_FRAME_RATE=40"), Tune(limit = 40).environment())
        assertEquals(listOf("MEDIUM_DXVK=2.6.2", "MEDIUM_NO12=1"), Tune(dxvk = "2.6.2", twelve = false).environment())
        assertEquals(listOf("FEX_X87REDUCEDPRECISION=1"), Tune(care = Tune.Care.Fast).environment()); for (c in Tune.Care.entries) assertFalse(Tune(care = c).environment().any { "TSOENABLED=0" in it })
    }
}
