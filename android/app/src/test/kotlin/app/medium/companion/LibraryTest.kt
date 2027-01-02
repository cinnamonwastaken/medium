package app.medium.companion

import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

class LibraryTest {
    private fun item(app: Int, name: String = "$app", dev: String = "Maker", released: Long = app.toLong(), good: Int = 90, type: Int = 0, franchise: String? = null, soon: Boolean = false, tags: List<Int> = emptyList()) =
        Item(app, name, null, false, soon, "", "", "", good, true, emptyList(), emptyList(), emptyList(), tags, tags.indices.map { 100.0 - it * 10 }, listOf(2), 500,
            More(type = type, franchises = listOfNotNull(franchise), developers = listOf(dev), publishers = listOf(dev), released = released))
    private fun game(app: Int?, min: Int = 0, last: Long = 0, lock: Boolean = false) = Game(app?.let { "steam:$it" } ?: "here:x", app, "$app", min, false, false, lock, last)

    @Test fun stages() {
        val all = mapOf("steam/620" to "finished", "here:x" to "paused")
        assertEquals(Stage.Finished, Stages.of(all, Stages.key(620, "steam:620")))
        assertNull(Stages.of(all, "here:x")); assertNull(Stages.of(all, "steam/1"))
        assertEquals("here:x", Stages.key(null, "here:x"))
        assertTrue(Stages.bonus(Stage.Playing) > Stages.bonus(Stage.Later)); assertEquals(0.0, Stages.bonus(null), 0.0)
        assertNull(Stages.draw(emptyList(), 0.5)); assertEquals(0, Stages.draw(listOf(0.0, 1.0), 0.32)); assertEquals(1, Stages.draw(listOf(0.0, 1.0), 0.34)); assertEquals(1, Stages.draw(listOf(0.0, 0.0), 0.999999))
    }
    @Test fun homeRows() {
        assertEquals(HomeRows.all, HomeRows.order(listOf("")))
        assertEquals(listOf("later", "playing", "second", "almost"), HomeRows.order(listOf("later", "gone", "later")))
        assertEquals(listOf("second", "playing", "later", "almost"), HomeRows.move(HomeRows.all, "second", -1))
        assertEquals(HomeRows.all, HomeRows.move(HomeRows.all, "playing", -1))
    }
    @Test fun finishedNeverComesUpAndMarkedOnesComeSooner() {
        val t = Taste(listOf(Genre.Puzzle)); val items = listOf(item(1, tags = listOf(1664)), item(2, tags = listOf(1664)), item(3, tags = listOf(1664)))
        val list = Picks.choose(items, t, 5) { when (it) { 1 -> Stage.Finished; 3 -> Stage.Playing; else -> null } }
        assertEquals(listOf(3, 2), list.map { it.app })
        val tonight = Picks.tonight(listOf(game(1), game(2)), emptyMap(), Mood.Any, Pace.Any, 1, 1_000_000) { if (it.app == 1) Stage.Finished else null }
        assertEquals(listOf(2), tonight.map { it.app })
    }
    @Test fun refundClock() {
        val day = 86400L; val bought = 1_000 * day
        assertEquals(Refund.Left(bought + 14 * day, 80, false), Refund.left(bought, 40, bought + day))
        assertTrue(Refund.left(bought, 91, bought + day)!!.soon); assertTrue(Refund.left(bought, 0, bought + 13 * day)!!.soon)
        assertNull(Refund.left(bought, 120, bought)); assertNull(Refund.left(bought, 0, bought + 14 * day)); assertNull(Refund.left(0, 0, bought))
        val first = Refund.see(null, listOf(1, 2), 500); assertEquals(mapOf(1 to 0L, 2 to 0L), first)
        assertEquals(mapOf(1 to 0L, 2 to 0L, 3 to 900L), Refund.see(first, listOf(1, 3), 900))
    }
    @Test fun steamsWordsAreRead() {
        val m = More.of(Updates.Json("""{"appid":5,"type":0,"categories":{"feature_categoryids":[79,67]},
            "supported_languages":[{"elanguage":0,"supported":true,"full_audio":true,"subtitles":true},{"elanguage":1,"supported":true,"full_audio":false,"subtitles":true}],
            "basic_info":{"franchises":[7,{"name":"Portal"}],"developers":[{"name":"Valve"}]},"related_items":{"demos":[{"appid":9},{"appid":9}]},
            "release":{"steam_release_date":200,"original_release_date":100,"original_steam_release_date":0}}""").all() as Map<*, *>)
        assertEquals(listOf(79, 67), m.features); assertEquals(listOf("Portal"), m.franchises); assertEquals(listOf("Valve"), m.developers)
        assertEquals(listOf(9), m.demos); assertEquals(100L, m.released); assertEquals(2, m.languages.size)
        assertEquals(More(), More.of(emptyMap<String, Any>()))
    }
    @Test fun comfortAndLanguages() {
        assertFalse(Comfort.known(listOf(2, 22))); assertTrue(Comfort.known(listOf(2, 64)))
        val langs = listOf(Lang(0, true, true, true), Lang(1, true, false, true), Lang(2, true, false, false), Lang(3, true, true, false))
        assertEquals(Speech.Voices, Comfort.speech(langs, 0)); assertEquals(Speech.Subtitles, Comfort.speech(langs, 1)); assertEquals(Speech.Menus, Comfort.speech(langs, 2))
        assertEquals(Speech.VoicesMenus, Comfort.speech(langs, 3)); assertEquals(Speech.Nothing, Comfort.speech(langs, 4)); assertNull(Comfort.speech(emptyList(), 1))
        assertEquals(1, Comfort.language("de", "AT")); assertEquals(22, Comfort.language("pt", "BR")); assertEquals(11, Comfort.language("pt", "PT")); assertEquals(0, Comfort.language("xx", ""))
        val m = More(features = listOf(79, 74), languages = langs)
        assertTrue(Wants().takes(null, 1)); assertFalse(Wants(setOf(79)).takes(null, 1)); assertTrue(Wants(setOf(79, 74)).takes(m, 1)); assertFalse(Wants(setOf(79, 67)).takes(m, 1))
        assertTrue(Wants(speaks = 1).takes(m, 1)); assertFalse(Wants(speaks = 2).takes(m, 1)); assertTrue(Wants(speaks = 2).takes(m, 0)); assertFalse(Wants(speaks = 1).takes(More(), 1))
    }
    @Test fun series() {
        val portal = item(400, "Portal", "Valve"); val two = item(620, "Portal 2", "Valve")
        val found = listOf(two, item(1, "Portal Knights", "Keen"), item(2, "Bridge Constructor Portal", "Other"), item(3, "Portal 2 Soundtrack", "Valve", type = 11))
        assertEquals(listOf(400, 620), Series.of(portal, found, emptySet()).map { it.app })
        val w1 = item(20900, "The Witcher: Enhanced Edition Director's Cut", "CDPR", 100); val w2 = item(20920, "The Witcher 2: Assassins of Kings Enhanced Edition", "CDPR", 200)
        val w3 = item(292030, "The Witcher® 3: Wild Hunt", "CDPR", 300); val other = item(544750, "SOULCALIBUR VI", "Namco", 250)
        assertEquals(listOf(20900, 20920, 292030), Series.of(w3, listOf(other, w2, w1), emptySet()).map { it.app })
        assertTrue(Series.of(portal, emptyList(), emptySet()).isEmpty())
        // Two editions of one game: the owned one, else the newest.
        val again = item(700, "Portal 2 Remastered", "Valve", 900)
        assertEquals(listOf(400, 700), Series.of(portal, listOf(two, again), emptySet()).map { it.app })
        assertEquals(listOf(400, 620), Series.of(portal, listOf(two, again), setOf(620)).map { it.app })
        // By Steam's franchise name, and announced ones last.
        val a = item(10, "Alpha", franchise = "Nova Series"); val b = item(11, "Beta", "Else", franchise = "NOVA"); val c = item(12, "Gamma", franchise = "Nova", released = 0, soon = true)
        assertEquals(listOf(10, 11, 12), Series.of(a, listOf(c, b), emptySet()).map { it.app })
        assertFalse(Series.usable("Dark")); assertFalse(Series.usable("Ys")); assertEquals("Hades", Series.stem("Hades II"))
        val all = listOf(portal, two, item(900, "Portal 3", soon = true))
        assertEquals(620, Series.next(all) { it == 400 }); assertEquals(400, Series.next(all) { false }); assertNull(Series.next(all) { it == 620 })
    }
    @Test fun soundtracksComeLast() { assertEquals(listOf(2, 1), AddOns.order(listOf(item(1, type = 11), item(2, type = 4))).map { it.app }) }
    @Test fun almostDone() {
        fun trophies(done: Int, missing: List<Double>, hidden: Boolean = false) = List(done) { Trophy("d$it", "", null, 50.0, true, 1) } + missing.map { Trophy("m$it", "how", null, it, false, 0, hidden) }
        assertNull(AlmostRules.of(1, "a", trophies(0, listOf(1.0)))); assertNull(AlmostRules.of(1, "a", trophies(5, emptyList()))); assertNull(AlmostRules.of(1, "a", trophies(1, listOf(1.0))))
        val a = AlmostRules.of(1, "a", trophies(3, listOf(4.0, 12.0)))!!; assertEquals("m12.0" to "how", a.next to a.detail); assertEquals(3 to 5, a.done to a.total)
        assertEquals("", AlmostRules.of(1, "a", trophies(3, listOf(4.0), true))!!.detail)
        val b = AlmostRules.of(2, "b", trophies(9, listOf(1.0)))!!; assertEquals(listOf(2, 1), AlmostRules.top(listOf(a, b)).map { it.app })
        val day = 86400L; val now = 100 * day
        val games = listOf(game(1, 10, 0), game(2, 500, 0), game(3, 100, now - day), game(4, 0, 0), game(5, 50, 0))
        assertEquals(listOf(2, 3, 5, 1), AlmostRules.due(games, mapOf(3 to now - 2 * day, 5 to now - 8 * day), 0, now))
        assertEquals(listOf(2, 5), AlmostRules.due(games, mapOf(3 to now, 1 to now), 0, now)); assertEquals(1, AlmostRules.due(games, emptyMap(), 19, now).size); assertTrue(AlmostRules.due(games, emptyMap(), 20, now).isEmpty())
    }
    @Test fun secondChance() {
        assertEquals(202653, Chance.week(LocalDate.of(2027, 1, 2))); assertEquals(202701, Chance.week(LocalDate.of(2027, 1, 4)))
        val now = 10_000_000L
        assertTrue(Chance.idle(game(1, 40), now, null, emptySet())); assertFalse(Chance.idle(game(1, 90), now, null, emptySet()))
        assertFalse(Chance.idle(game(1, 40, now - 1000), now, null, emptySet())); assertFalse(Chance.idle(game(1), now, Stage.Finished, emptySet())); assertFalse(Chance.idle(game(1), now, Stage.Later, emptySet())); assertFalse(Chance.idle(game(1), now, null, setOf(1)))
        assertFalse(Chance.idle(game(1, lock = true), now, null, emptySet())); assertFalse(Chance.idle(game(null), now, null, emptySet()))
        val taste = Taste(listOf(Genre.Puzzle)); val all = listOf(item(1, good = 99), item(2, good = 80, tags = listOf(1664)), item(3, good = 60, tags = listOf(1664)))
        assertEquals(2, Chance.pick(all, taste, 202701, emptySet())!!.app); assertEquals(1, Chance.pick(all, taste, 202701, setOf(2))!!.app); assertNull(Chance.pick(all, taste, 202701, setOf(1, 2)))
        val shared = item(5, tags = listOf(1, 2, 3)); assertEquals(6, Chance.because(shared, listOf(item(6, tags = listOf(3, 2, 1)) to 300, item(7, tags = listOf(1)) to 900))!!.app)
    }
    @Test fun recapIsShortLived() {
        val e = Ended("x", "A", null, 1000, 5)
        assertTrue(Recap.due(e, 1001, true, false)); assertFalse(Recap.due(e, 1000 + 12 * 3600, true, false))
        assertFalse(Recap.due(e, 1001, false, false)); assertFalse(Recap.due(e, 1001, true, true)); assertFalse(Recap.due(e.copy(minutes = 4), 1001, true, false))
    }
    @Test fun aStrangeWaitingTimeStillWaits() {
        assertEquals(5f, Login.pause(Float.NaN)); assertEquals(2f, Login.pause(0f)); assertEquals(2f, Login.pause(Float.NEGATIVE_INFINITY)); assertEquals(10f, Login.pause(Float.POSITIVE_INFINITY))
    }
    @Test fun filesAreReplacedInOneStep() {
        val dir = java.nio.file.Files.createTempDirectory("medium").toFile(); val to = java.io.File(dir, "game.dat"); val part = java.io.File(dir, "game.dat.part")
        to.writeText("old"); part.writeText("new"); Here.swap(part, to); assertEquals("new", to.readText()); assertFalse(part.exists())
        writeWhole(to, "newer"); assertEquals("newer", to.readText()); assertEquals(listOf("game.dat"), dir.list()!!.toList())
        dir.deleteRecursively()
    }
}
