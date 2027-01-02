package app.medium.companion

import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone
import kotlin.math.log10
import kotlin.math.min

/** What the user likes. The same words, numbers and rules as on Windows (Core/Taste.cs) and the Mac (Model/Taste.swift). It stays on this phone; Steam is only asked for games with these words. */
enum class Genre { Action, Adventure, Rpg, Strategy, Simulation, Puzzle, Platformer, Shooter, Horror, Racing, Sports, Rhythm, Roguelike, Sandbox, Story, Cozy }
enum class Company { Both, Alone, Friends }
enum class Pace { Any, Short, Long }
enum class Mood { Any, Relaxed, Story, Challenge }

data class Taste(val genres: List<Genre> = emptyList(), val tags: List<Int> = emptyList(), val company: Company = Company.Both, val pace: Pace = Pace.Any, val mood: Mood = Mood.Any) {
    val empty get() = genres.isEmpty() && tags.isEmpty()
    fun json(): JSONObject = JSONObject().put("genres", JSONArray(genres.map { it.name })).put("tags", JSONArray(tags)).put("company", company.name).put("pace", pace.name).put("mood", mood.name)
    companion object {
        private inline fun <reified T : Enum<T>> one(s: String?, usual: T) = enumValues<T>().firstOrNull { it.name == s } ?: usual
        fun of(o: JSONObject) = Taste(o.optJSONArray("genres")?.let { a -> (0 until a.length()).mapNotNull { i -> Genre.entries.firstOrNull { it.name == a.optString(i) } } }.orEmpty(),
            o.optJSONArray("tags")?.let { a -> (0 until a.length()).map { a.optInt(it) }.filter { it > 0 } }.orEmpty(), one(o.optString("company"), Company.Both), one(o.optString("pace"), Pace.Any), one(o.optString("mood"), Mood.Any))
    }
}

object TasteWords {
    fun title(g: Genre) = when (g) {
        Genre.Action -> "Action"; Genre.Adventure -> t("Adventure", "Abenteuer"); Genre.Rpg -> t("Role-playing", "Rollenspiele"); Genre.Strategy -> t("Strategy", "Strategie"); Genre.Simulation -> t("Simulation", "Simulationen")
        Genre.Puzzle -> t("Puzzles", "Rätsel"); Genre.Platformer -> t("Platformers", "Jump ’n’ Runs"); Genre.Shooter -> t("Shooters", "Shooter"); Genre.Horror -> "Horror"; Genre.Racing -> t("Racing", "Rennspiele"); Genre.Sports -> t("Sports", "Sportspiele")
        Genre.Rhythm -> t("Music", "Musikspiele"); Genre.Roguelike -> "Roguelikes"; Genre.Sandbox -> t("Building and survival", "Bauen und Überleben"); Genre.Story -> t("Stories", "Geschichten"); Genre.Cozy -> t("Cozy", "Gemütliches")
    }
    /** Steam's words for it, the most fitting first. */
    fun tags(g: Genre) = when (g) {
        Genre.Action -> listOf(19, 1646, 4106, 4158, 3955); Genre.Adventure -> listOf(21, 3834, 4106, 1698); Genre.Rpg -> listOf(122, 4231, 4474, 4434, 17305, 21725); Genre.Strategy -> listOf(9, 1741, 1676, 14139, 4364, 1670, 1645)
        Genre.Simulation -> listOf(599, 4328, 10235, 87918, 12472, 1100687); Genre.Puzzle -> listOf(1664, 5537, 6129, 1730, 1738); Genre.Platformer -> listOf(1625, 5379, 5395, 3877, 1628); Genre.Shooter -> listOf(1774, 1663, 3814, 4637, 1023537)
        Genre.Horror -> listOf(1667, 3978, 1721, 7432); Genre.Racing -> listOf(699, 1644, 1100687, 4102); Genre.Sports -> listOf(701, 1254546, 7038, 1753, 5914); Genre.Rhythm -> listOf(1752, 1621)
        Genre.Roguelike -> listOf(1716, 3959, 42804, 1091588); Genre.Sandbox -> listOf(3810, 1662, 1643, 1702, 7332, 1100689); Genre.Story -> listOf(1742, 3799, 7702, 6426, 5900); Genre.Cozy -> listOf(97376, 1654, 552282, 87918)
    }
    fun tags(m: Mood) = when (m) { Mood.Relaxed -> listOf(1654, 97376, 552282, 5350, 87918); Mood.Story -> listOf(1742, 7702, 6426, 42152, 6971); Mood.Challenge -> listOf(4026, 29482, 3877, 1759, 11095); Mood.Any -> emptyList() }
    fun tags(p: Pace) = when (p) { Pace.Short -> listOf(4234, 1773, 3959, 1716, 5154, 1665, 7178, 597, 8093); Pace.Long -> listOf(1695, 122, 4364, 1670, 7332, 3810, 220585, 4474, 4434, 1754, 255534); Pace.Any -> emptyList() }
    /** Finer answers than the genres, grouped so that they read as questions. */
    val groups: List<Pair<String, List<Pair<Int, String>>>> get() = listOf(
        t("Worlds", "Welten") to listOf(1684 to "Fantasy", 3942 to "Sci-Fi", 1755 to t("Space", "Weltraum"), 4115 to "Cyberpunk", 4172 to t("Medieval", "Mittelalter"), 3835 to t("Post-apocalyptic", "Postapokalypse"), 1659 to "Zombies", 1681 to t("Pirates", "Piraten"), 16094 to t("Mythology", "Mythologie"), 1777 to "Steampunk", 1647 to t("Wild West", "Wilder Westen"), 9157 to t("Underwater", "Unterwasser"), 30358 to t("Nature", "Natur"), 9626 to t("Animals", "Tiere"), 7432 to "Lovecraft"),
        t("Gameplay", "Spielweise") to listOf(1695 to t("Open world", "Offene Welt"), 1677 to t("Turn-based", "Rundenbasiert"), 7332 to t("Base building", "Basisbau"), 32322 to t("Deckbuilding", "Deckbau"), 1628 to "Metroidvania", 29482 to "Soulslike", 1687 to t("Stealth", "Schleichen"), 255534 to t("Automation", "Automatisieren"), 1662 to t("Survival", "Überleben"), 1702 to t("Crafting", "Herstellen"), 3834 to t("Exploration", "Erkunden"), 1645 to "Tower Defense", 916648 to t("Creature collecting", "Kreaturen sammeln"), 5613 to t("Investigation", "Ermitteln"), 4885 to "Bullet Hell", 3968 to t("Physics", "Physik")),
        t("Look", "Look") to listOf(3964 to t("Pixel art", "Pixelgrafik"), 4085 to "Anime", 6815 to t("Hand-drawn", "Handgezeichnet"), 4175 to t("Realistic", "Realistisch"), 4004 to "Retro", 4726 to t("Cute", "Niedlich"), 4094 to t("Minimalist", "Schlicht"), 4342 to t("Dark", "Düster")),
        t("Feeling", "Gefühl") to listOf(4166 to t("Atmospheric", "Atmosphärisch"), 4136 to t("Funny", "Witzig"), 5608 to t("Emotional", "Berührend"), 5716 to t("Mysterious", "Rätselhaft"), 1734 to t("Fast", "Schnell"), 4026 to t("Tough", "Knackig schwer"), 6426 to t("Choices matter", "Eigene Entscheidungen"), 14720 to t("Nostalgic", "Nostalgisch"))
    )
}

/** Which games fit. Same input, same result; `day` only lets games that fit equally well take turns. */
object Picks {
    /** How much of a word a game has, 0…1, measured against its most used one. */
    fun share(f: Item, tag: Int): Double { val i = f.tags.indexOf(tag); return if (i < 0) 0.0 else if (f.weights.size == f.tags.size && f.weights[0] > 0) f.weights[i] / f.weights[0] else 1 - i / f.tags.size.toDouble() }
    private fun best(f: Item, tags: List<Int>) = tags.maxOfOrNull { share(f, it) } ?: 0.0
    internal fun noise(seed: Int, id: Int): Double { var h = (seed * 73856093) xor (id * 19349663); h = h xor (h ushr 13); h *= 0x5bd1e995; h = h xor (h ushr 15); return (h.toUInt() % 10000u).toInt() / 10000.0 }

    fun score(f: Item, t: Taste, day: Int): Double? {
        val genres = t.genres.map { g -> TasteWords.tags(g).let { maxOf(share(f, it[0]), 0.8 * best(f, it.drop(1))) } }.sortedDescending(); val fine = t.tags.map { 0.9 * share(f, it) }.sortedDescending()
        if (maxOf(genres.firstOrNull() ?: 0.0, fine.firstOrNull() ?: 0.0) < 0.25) return null
        // The best match counts in full, a second word nearly as much: space AND base building.
        var s = (genres.firstOrNull() ?: 0.0) + 0.2 * min(1.0, genres.drop(1).sum()) + (fine.firstOrNull() ?: 0.0) + 0.6 * (fine.getOrNull(1) ?: 0.0) + 0.2 * min(1.0, fine.drop(2).sum())
        s += 0.4 * best(f, TasteWords.tags(t.mood)) + 0.2 * best(f, TasteWords.tags(t.pace)); if (t.mood == Mood.Relaxed) s -= 0.3 * best(f, listOf(4026, 1667, 29482))
        // 1 multiplayer, 2 alone, 9 and 38 together, 39 at one screen.
        val together = f.players.any { it in listOf(1, 9, 24, 38, 39) }; val coop = f.players.any { it in listOf(9, 38, 39) }
        if (t.company == Company.Friends) s += if (coop) 0.35 else if (together) 0.15 else -0.4
        if (t.company == Company.Alone && f.players.isNotEmpty() && 2 !in f.players) s -= 0.8
        return s + 0.2 * (f.good - 70) / 30.0 + 0.03 * min(6.0, log10(maxOf(1, f.reviews).toDouble())) + 0.12 * noise(day, f.app)
    }
    /** `stage`: finished games never come up, marked ones come sooner. */
    fun choose(all: List<Item>, t: Taste, day: Int, count: Int = 24, stage: (Int) -> Stage? = { null }) = all.distinctBy { it.app }.filter { stage(it.app) != Stage.Finished }.mapNotNull { i -> score(i, t, day)?.let { i to it + Stages.bonus(stage(i.app)) } }.sortedByDescending { it.second }.take(count).map { it.first }

    val today get() = Calendar.getInstance().let { ((it.timeInMillis + TimeZone.getDefault().getOffset(it.timeInMillis)) / 86_400_000).toInt() }
    /** null = Steam does not answer. What the user owns stays out. */
    suspend fun forYou(t: Taste, own: Set<Int>, stage: (Int) -> Stage? = { null }): List<Item>? {
        if (t.empty) return emptyList(); val day = today
        val words = (t.genres.sortedBy { noise(day, it.ordinal) }.take(4).map { TasteWords.tags(it)[0] } + t.tags.sortedBy { noise(day, it) }.take(3)).distinct()
        val found = words.mapNotNull { Steam.tagged(it) }; if (found.isEmpty()) return null
        return choose(found.flatten().filter { it.app !in own }, t, day, stage = stage)
    }

    private fun fit(f: Item, mood: Mood, pace: Pace): Double {
        var s = best(f, TasteWords.tags(mood)) + 0.8 * best(f, TasteWords.tags(pace))
        if (mood == Mood.Relaxed) s -= 0.6 * best(f, listOf(4026, 1667, 29482)); if (pace == Pace.Short) s -= 0.3 * best(f, TasteWords.tags(Pace.Long)); return s
    }
    /** The user's own games for right now, from best to last. */
    fun tonight(games: List<Game>, facts: Map<Int, Item>, mood: Mood, pace: Pace, seed: Int, now: Long, stage: (Game) -> Stage? = { null }): List<Game> = games.filter { !it.locked && stage(it) != Stage.Finished }.map { g ->
        val f = g.app?.let { facts[it] }; var s = if (f == null) -0.1 else fit(f, mood, pace) + 0.15 * (f.good - 70) / 30.0
        if (g.installed) s += 0.45   // can start at once
        if (g.min == 0) s += 0.1
        if (g.last > 0 && now - g.last < 2 * 86400) s -= 0.35   // that one is no surprise
        g to s + Stages.bonus(stage(g)) + 0.3 * noise(seed, g.id.hashCode())
    }.sortedByDescending { it.second }.map { it.first }
}
