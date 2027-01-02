package app.medium.companion

/** A game with most of its achievements and some still missing. `next`: the missing one most players have. */
data class Almost(val app: Int, val name: String, val done: Int, val total: Int, val next: String, val detail: String, val share: Double, val hidden: Boolean) {
    val part get() = done.toDouble() / total.coerceAtLeast(1)
}

object AlmostRules {
    const val PerDay = 20
    fun of(app: Int, name: String, all: List<Trophy>): Almost? {
        val done = all.count { it.done }
        if (all.isEmpty() || done == all.size || done * 10 < all.size * 6) return null
        val next = all.filter { !it.done }.maxByOrNull { it.share }!!
        return Almost(app, name, done, all.size, next.name, if (next.hidden) "" else next.detail, next.share, next.hidden)
    }
    fun top(all: List<Almost>) = all.sortedWith(compareByDescending<Almost> { it.part }.thenBy { it.total - it.done }.thenBy { it.name.lowercase() }).take(20)
    /** Which games are asked next: the most played first, again after a week or after playing. `asked`: when, in seconds. `today`: how many were asked today. */
    fun due(games: List<Game>, asked: Map<Int, Long>, today: Int, now: Long): List<Int> =
        games.filter { g -> val a = asked[g.app]; g.app != null && g.min > 0 && (a == null || now - a > 7 * 86400 || g.last > a) }
            .sortedByDescending { it.min }.mapNotNull { it.app }.take((PerDay - today).coerceAtLeast(0))
}
