package app.medium.companion

/** Steam's usual rule: 14 days after buying and under 2 hours of play. The day of buying is unknown, so it counts from the day the account first showed the game. */
/** Worded as what Steam usually does: Steam decides. */
object RefundWords {
    fun line(l: Refund.Left): String {
        val de = java.util.Locale.getDefault().language == "de"
        val day = java.text.SimpleDateFormat(if (de) "d. MMMM" else "d MMMM", if (de) java.util.Locale.GERMAN else java.util.Locale.ENGLISH).format(l.until * 1000)
        val play = if (l.minutes < 60) "${l.minutes} min" else "${l.minutes / 60} ${t("h", "Std.")}" + if (l.minutes % 60 == 0) "" else " ${l.minutes % 60} min"
        return t("Refund normally possible until about $day · $play of play left", "Rückgabe normalerweise möglich bis etwa $day · noch $play Spielzeit")
    }
}

object Refund {
    const val Days = 14; const val Minutes = 120
    /** `until` in seconds; `soon`: less than 30 minutes of play or less than 2 days are left. */
    data class Left(val until: Long, val minutes: Int, val soon: Boolean)

    /** `seen` 0: owned before Medium began to look, no clock. */
    fun left(seen: Long, played: Int, now: Long): Left? {
        val until = seen + Days * 86400L
        if (seen <= 0 || now >= until || played >= Minutes) return null
        return Left(until, Minutes - played, Minutes - played < 30 || until - now < 2 * 86400)
    }
    /** `old` null: the very first list, everything in it counts as bought long ago. */
    fun see(old: Map<Int, Long>?, apps: List<Int>, now: Long): Map<Int, Long> =
        if (old == null) apps.associateWith { 0L } else old + apps.filter { it !in old }.associateWith { now }
}
