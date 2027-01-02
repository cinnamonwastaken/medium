package app.medium.companion

/** Where a game stands for its player, as on the Mac (Model/Marks.swift). Nothing sets it by itself. */
enum class Stage(val word: String) { Playing("playing"), Finished("finished"), Later("later") }

object Stages {
    fun key(app: Int?, id: String) = app?.let { "steam/$it" } ?: id
    /** null also for a word a newer Medium wrote; the word itself stays in the file. */
    fun of(all: Map<String, String>, key: String) = Stage.entries.firstOrNull { it.word == all[key] }
    /** What a stage adds where games are ranked; finished ones are taken out before. */
    fun bonus(s: Stage?) = when (s) { Stage.Playing -> 0.35; Stage.Later -> 0.25; else -> 0.0 }
    /** The dice: every game has a chance, a marked one a bigger one. `r` in [0, 1); null with nothing to draw from. */
    fun draw(bonuses: List<Double>, r: Double): Int? {
        var left = r * bonuses.sumOf { 1 + it }
        for ((i, b) in bonuses.withIndex()) { left -= 1 + b; if (left < 0) return i }
        return if (bonuses.isEmpty()) null else bonuses.lastIndex
    }
}

/** The rows below the covers on Home, in the user's order. */
object HomeRows {
    val all = listOf("playing", "second", "later", "almost")
    fun order(saved: List<String>) = saved.filter { it in all }.distinct() + all.filter { it !in saved }
    fun move(order: List<String>, row: String, by: Int): List<String> {
        val i = order.indexOf(row)
        return if (i < 0) order else order.toMutableList().apply { removeAt(i); add((i + by).coerceIn(0, order.lastIndex), row) }
    }
}
