package app.medium.companion

/** Once a week, one game of one's own that hardly got a try. */
object Chance {
    /** The ISO week as year and number: the seed that keeps the choice all week. */
    fun week(day: java.time.LocalDate) = day.get(java.time.temporal.IsoFields.WEEK_BASED_YEAR) * 100 + day.get(java.time.temporal.IsoFields.WEEK_OF_WEEK_BASED_YEAR)

    /** What the library alone says: under 90 minutes, not touched for 60 days, without a stage, not turned down. */
    fun idle(g: Game, now: Long, stage: Stage?, never: Set<Int>) = g.app != null && !g.locked && g.min < 90 && now - g.last > 60 * 86400 && stage == null && g.app !in never

    /** What fits the taste best of the well liked ones; among those that fit nothing, the best liked. */
    fun pick(all: List<Item>, taste: Taste, week: Int, skipped: Set<Int>): Item? =
        all.filter { it.app !in skipped && it.good >= 75 && it.reviews > 0 }.maxByOrNull { Picks.score(it, taste, week) ?: (it.good / 100.0 + 0.1 * Picks.noise(week, it.app) - 10) }

    /** The most played game that shares three of the first six words with this one. `played`: games with their minutes. */
    fun because(i: Item, played: List<Pair<Item, Int>>): Item? = played.filter { (o, min) -> o.app != i.app && min >= 60 && o.tags.take(6).count { it in i.tags.take(6) } >= 3 }.maxByOrNull { it.second }?.first
}
