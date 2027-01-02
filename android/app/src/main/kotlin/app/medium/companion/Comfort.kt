package app.medium.companion

/** What Steam says about a game beyond its shop card. Everything is empty where Steam said nothing. */
data class Lang(val id: Int, val menus: Boolean, val voices: Boolean, val subtitles: Boolean)
data class More(val type: Int = 0, val features: List<Int> = emptyList(), val languages: List<Lang> = emptyList(), val franchises: List<String> = emptyList(),
                val developers: List<String> = emptyList(), val publishers: List<String> = emptyList(), val demos: List<Int> = emptyList(), val released: Long = 0, val adult: Boolean = false) {
    companion object {
        /** One entry of GetItems' `store_items`, read into maps. */
        fun of(o: Map<*, *>): More {
            fun map(v: Any?) = v as? Map<*, *>
            fun list(v: Any?) = (v as? List<*>).orEmpty()
            fun num(v: Any?) = (v as? Number)?.toLong() ?: 0L
            fun names(v: Any?) = list(v).mapNotNull { map(it)?.get("name") as? String }.filter { it.isNotBlank() }
            val basic = map(o["basic_info"]); val release = map(o["release"])
            return More(num(o["type"]).toInt(), list(map(o["categories"])?.get("feature_categoryids")).map { num(it).toInt() }.filter { it > 0 },
                list(o["supported_languages"]).mapNotNull(::map).map { Lang(num(it["elanguage"]).toInt(), it["supported"] == true, it["full_audio"] == true, it["subtitles"] == true) },
                names(basic?.get("franchises")), names(basic?.get("developers")), names(basic?.get("publishers")),
                list(map(o["related_items"])?.get("demos")).map { num(map(it)?.get("appid")).toInt() }.filter { it > 0 }.distinct(),
                listOf("original_steam_release_date", "original_release_date", "steam_release_date").map { num(release?.get(it)) }.filter { it > 0 }.minOrNull() ?: 0)
        }
    }
}

enum class Speech { Voices, VoicesMenus, Subtitles, Menus, Nothing }

/** "Fits my life" and "Speaks my language". */
object Comfort {
    val main = listOf(79, 74, 67)
    val more = listOf(78, 64, 65, 66, 71, 75, 76)
    /** Only where Steam answered at all: a missing number is never a "no". */
    fun known(features: List<Int>) = features.any { it in 64..82 }
    fun name(id: Int) = when (id) {
        79 -> t("Save anytime", "Jederzeit speichern"); 74 -> t("No quick reactions needed", "Keine schnellen Reaktionen nötig"); 67 -> t("Camera shake can be turned off", "Kamerawackeln abschaltbar")
        78 -> t("Difficulty can be adjusted", "Schwierigkeit einstellbar"); 64 -> t("Text size can be adjusted", "Textgröße einstellbar"); 65 -> t("Subtitle options", "Untertitel einstellbar")
        66 -> t("Color alternatives", "Andere Farben wählbar"); 71 -> t("Narrated menus", "Menüs werden vorgelesen"); 75 -> t("Keyboard only", "Nur mit Tastatur"); else -> t("Mouse only", "Nur mit Maus")
    }

    /** Steam's number for a language of the system; 0, English, for one Steam does not list. */
    fun language(code: String, country: String) = when (code) {
        "de" -> 1; "fr" -> 2; "it" -> 3; "ko" -> 4; "es" -> if (country.isEmpty() || country == "ES") 5 else 27; "zh" -> if (country in listOf("TW", "HK", "MO")) 7 else 6
        "ru" -> 8; "th" -> 9; "ja" -> 10; "pt" -> if (country == "BR") 22 else 11; "pl" -> 12; "da" -> 13; "nl" -> 14; "fi" -> 15; "no", "nb", "nn" -> 16; "sv" -> 17
        "hu" -> 18; "cs" -> 19; "ro" -> 20; "tr" -> 21; "bg" -> 23; "el" -> 24; "ar" -> 25; "uk" -> 26; "vi" -> 28; else -> 0
    }
    val languages = listOf(0 to ("English" to "Englisch"), 1 to ("German" to "Deutsch"), 2 to ("French" to "Französisch"), 3 to ("Italian" to "Italienisch"), 4 to ("Korean" to "Koreanisch"),
        5 to ("Spanish" to "Spanisch"), 27 to ("Latin American Spanish" to "Spanisch (Lateinamerika)"), 6 to ("Simplified Chinese" to "Chinesisch (vereinfacht)"), 7 to ("Traditional Chinese" to "Chinesisch (traditionell)"),
        8 to ("Russian" to "Russisch"), 9 to ("Thai" to "Thai"), 10 to ("Japanese" to "Japanisch"), 11 to ("Portuguese" to "Portugiesisch"), 22 to ("Brazilian Portuguese" to "Portugiesisch (Brasilien)"),
        12 to ("Polish" to "Polnisch"), 13 to ("Danish" to "Dänisch"), 14 to ("Dutch" to "Niederländisch"), 15 to ("Finnish" to "Finnisch"), 16 to ("Norwegian" to "Norwegisch"), 17 to ("Swedish" to "Schwedisch"),
        18 to ("Hungarian" to "Ungarisch"), 19 to ("Czech" to "Tschechisch"), 20 to ("Romanian" to "Rumänisch"), 21 to ("Turkish" to "Türkisch"), 23 to ("Bulgarian" to "Bulgarisch"), 24 to ("Greek" to "Griechisch"),
        25 to ("Arabic" to "Arabisch"), 26 to ("Ukrainian" to "Ukrainisch"), 28 to ("Vietnamese" to "Vietnamesisch"))
    fun languageName(id: Int) = languages.firstOrNull { it.first == id }?.second?.let { t(it.first, it.second) } ?: "?"

    /** null: Steam gave no list. */
    fun speech(all: List<Lang>, want: Int): Speech? {
        if (all.isEmpty()) return null
        val l = all.firstOrNull { it.id == want } ?: return Speech.Nothing
        return when { l.voices && l.subtitles -> Speech.Voices; l.voices -> Speech.VoicesMenus; l.subtitles -> Speech.Subtitles; l.menus -> Speech.Menus; else -> Speech.Nothing }
    }
    fun line(s: Speech, want: Int) = languageName(want).let { n -> when (s) {
        Speech.Voices -> t("$n: voices, subtitles, menus", "$n: Stimmen, Untertitel, Menüs"); Speech.VoicesMenus -> t("$n: voices and menus", "$n: Stimmen und Menüs")
        Speech.Subtitles -> t("$n: subtitles and menus", "$n: Untertitel und Menüs"); Speech.Menus -> t("$n: menus only", "$n: nur Menüs"); Speech.Nothing -> t("Not in $n", "Nicht auf $n")
    } }
}

/** What the shop and the library are filtered by. `speaks`: 0 off, 1 in my language, 2 with voices. */
data class Wants(val features: Set<Int> = emptySet(), val speaks: Int = 0) {
    val on get() = features.isNotEmpty() || speaks != 0
    /** A game Steam says nothing about is left out. */
    fun takes(m: More?, language: Int): Boolean {
        if (!on) return true
        if (m == null || !m.features.containsAll(features)) return false
        if (speaks == 0) return true
        val s = Comfort.speech(m.languages, language) ?: return false
        return if (speaks == 2) s == Speech.Voices || s == Speech.VoicesMenus else s != Speech.Nothing
    }
}
