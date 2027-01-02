package app.medium.companion

/** Which games are one series, the same rule in every edition. */
object Series {
    private val editions = listOf("game of the year edition", "goty edition", "director's cut", "director’s cut", "the final cut", "definitive edition", "enhanced edition",
        "special edition", "complete edition", "deluxe edition", "ultimate edition", "legendary edition", "gold edition", "anniversary edition", "farewell edition", "remastered", "goty")
    /** Too common to say that two games belong together. */
    private val common = setOf("the", "dark", "world", "super", "war", "star", "city", "dead", "last", "space", "life", "game", "little", "simulator")
    private val numbers = Regex("\\s+(\\d+|II|III|IV|V|VI|VII|VIII|IX|X|XI|XII|XIII|XIV|XV|XVI|XVII|XVIII|XIX|XX)$")

    private fun clean(name: String) = name.filter { it !in "™®©" }.trim()
    fun withoutEditions(name: String): String {
        var s = clean(name)
        while (true) {
            val e = editions.firstOrNull { s.endsWith(" $it", true) } ?: return s
            s = s.dropLast(e.length).trimEnd(' ', '-', '–', '—', ':')
        }
    }
    /** The name up to its subtitle, without edition words and numbers. */
    fun stem(name: String): String {
        var s = clean(name)
        val cut = listOf(":", " - ", " – ").map { s.indexOf(it) }.filter { it > 0 }.minOrNull()
        if (cut != null) s = s.take(cut)
        s = withoutEditions(s.trim())
        while (true) { val less = s.replace(numbers, "").trim(); if (less == s) return s; s = less }
    }
    fun usable(stem: String) = stem.count { it.isLetter() } >= 4 && stem.lowercase() !in common
    private fun plain(s: String) = s.lowercase().filter { it.isLetterOrDigit() }
    private fun franchise(s: String) = plain(s.replace(Regex("(?i)\\b(franchise|series|collection)\\b"), ""))
    private fun share(a: List<String>, b: List<String>) = a.any { x -> b.any { plain(x) == plain(it) } }

    fun belongs(of: Item, other: Item): Boolean {
        val mine = of.more.franchises.map(::franchise).filter { it.isNotEmpty() }
        if (other.more.franchises.any { franchise(it) in mine }) return true
        val s = stem(of.name)
        if (!usable(s) || !share(of.more.developers, other.more.developers) && !share(of.more.publishers, other.more.publishers)) return false
        val name = clean(other.name)
        return stem(other.name).equals(s, true) || name.startsWith(s, true) && (name.length == s.length || name[s.length] == ' ' || name[s.length] == ':')
    }

    /** In the order of first release, announced ones at the end; empty below two games. Of several editions the open one stays, else the owned one, else the newest. */
    fun of(game: Item, found: List<Item>, owned: Set<Int>): List<Item> {
        if (game.more.type != 0) return emptyList()
        val all = (listOf(game) + found.filter { belongs(game, it) }).filter { it.more.type == 0 }.distinctBy { it.app }
        val one = all.groupBy { plain(withoutEditions(it.name)) }.values.map { same -> same.sortedWith(compareByDescending<Item> { it.app == game.app }.thenByDescending { it.app in owned }.thenByDescending { it.more.released }).first() }
        return if (one.size < 2) emptyList() else one.sortedWith(compareBy<Item> { it.soon }.thenBy { if (it.more.released > 0) it.more.released else Long.MAX_VALUE }.thenBy { it.app })
    }
    /** The first one after the last played that is not played; announced ones cannot be next. */
    fun next(all: List<Item>, played: (Int) -> Boolean): Int? = all.drop(all.indexOfLast { played(it.app) } + 1).firstOrNull { !it.soon && !played(it.app) }?.app
}

/** A page's add-ons: soundtracks last. */
object AddOns { fun order(all: List<Item>) = all.sortedBy { it.more.type == 11 } }
