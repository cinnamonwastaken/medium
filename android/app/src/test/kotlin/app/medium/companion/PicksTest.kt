package app.medium.companion

import org.junit.Assert.*
import org.junit.Test

class PicksTest {
    private fun item(app: Int, tags: List<Int>, players: List<Int> = listOf(2), good: Int = 90) = Item(app, "$app", null, false, false, "", "", "", good, true, emptyList(), emptyList(), emptyList(), tags, tags.indices.map { 100.0 - it * 10 }, players, 5000)
    private fun game(app: Int, inst: Boolean = false, min: Int = 60, last: Long = 0, lock: Boolean = false) = Game("steam:$app", app, "$app", min, inst, false, lock, last)

    @Test fun tasteDecides() {
        val puzzle = item(1, listOf(1664, 5537)); val horror = item(2, listOf(1667, 3978)); val both = item(3, listOf(1664, 1667)); val none = item(4, listOf(701))
        val t = Taste(listOf(Genre.Puzzle)); val list = Picks.choose(listOf(none, horror, puzzle, both, puzzle), t, 5).map { it.app }
        assertFalse(4 in list); assertFalse(2 in list); assertEquals(setOf(1, 3), list.toSet()); assertEquals(2, list.size)
        // Who plays alone gets nothing that only works with others.
        assertTrue(Picks.score(puzzle, t.copy(company = Company.Alone), 5)!! > Picks.score(item(1, listOf(1664, 5537), listOf(1)), t.copy(company = Company.Alone), 5)!!)
    }
    @Test fun tonightFollowsTheMood() {
        val facts = mapOf(1 to item(1, listOf(1654, 97376)), 2 to item(2, listOf(4026, 29482))); val all = listOf(game(1), game(2), game(3, lock = true))
        for (seed in 0..20) { assertEquals(1, Picks.tonight(all, facts, Mood.Relaxed, Pace.Any, seed, 1_000_000).first().app); assertEquals(2, Picks.tonight(all, facts, Mood.Challenge, Pace.Any, seed, 1_000_000).first().app) }
        assertTrue(Picks.tonight(all, facts, Mood.Any, Pace.Any, 1, 1_000_000).none { it.locked })
    }
    @Test fun collectionsKnowTheirGames() { val s = Shelved("Für Lena", listOf("app:620", "here:x")); assertTrue(s.has(game(620))); assertFalse(s.has(game(621))) }
    @Test fun damagedProgramsAreNoticed() {
        val f = java.io.File.createTempFile("program", ".exe"); val good = ByteArray(200).also { it[0] = 'M'.code.toByte(); it[1] = 'Z'.code.toByte(); it[60] = 0x80.toByte(); it[128] = 'P'.code.toByte(); it[129] = 'E'.code.toByte() }
        f.writeBytes(good); assertTrue(Here.isProgram(f)); f.writeBytes(good.copyOf(100)); assertFalse(Here.isProgram(f)); f.writeText("MZ broken"); assertFalse(Here.isProgram(f)); f.writeBytes(ByteArray(300)); assertFalse(Here.isProgram(f)); f.delete()
    }
}
