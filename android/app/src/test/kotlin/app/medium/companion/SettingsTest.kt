package app.medium.companion

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsTest {
    @Test fun `the search takes words in any order, parts of them and other spellings`() {
        val row = arrayOf("Aussehen und Gefühl", "Schütteln wählt ein Spiel", "Auf Home, statt des Würfels", "random zufall shake")
        for (s in listOf("schütteln", "SCHUTTELN", "spiel wählt", "  zufall ", "gefuhl shake", "")) assertTrue(s, answers(s, *row))
        for (s in listOf("discord", "schütteln discord")) assertFalse(s, answers(s, *row))
        assertTrue(answers("grosse", "Größte zuerst, große Spiele"))
    }
}
