package app.medium.companion

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import org.json.JSONObject
import java.io.File

/** The small files beside the library, each written whole so that an empty battery leaves the old one. */
private fun keep(name: String, o: JSONObject) { runCatching { writeWhole(File(App.now.filesDir, name), o.toString()) } }
private fun read(name: String) = runCatching { JSONObject(File(App.now.filesDir, name).readText()) }.getOrNull()
private fun JSONObject.words(): Map<String, String> = keys().asSequence().associateWith { optString(it) }

/** The stages of the games (`Stage`). Names are kept too: a game of the shop put aside for later is in no library. */
object Marks {
    var all by mutableStateOf<Map<String, String>>(emptyMap()); private set
    var names by mutableStateOf<Map<String, String>>(emptyMap()); private set
    fun load() { val o = read("stages.json") ?: return; all = o.optJSONObject("stages")?.words().orEmpty(); names = o.optJSONObject("names")?.words().orEmpty() }
    fun of(key: String) = Stages.of(all, key)
    fun stage(g: Game) = of(Stages.key(g.app, g.id))
    fun set(key: String, name: String, s: Stage?) {
        all = if (s == null) all - key else all + (key to s.word); names = if (s == null) names - key else names + (key to name)
        keep("stages.json", JSONObject().put("stages", JSONObject(all)).put("names", JSONObject(names)))
    }
    /** The games of a stage, last played first; then those only the shop knows. */
    fun games(s: Stage, library: List<Game>): List<Game> {
        val own = library.filter { stage(it) == s && !it.locked }; val taken = library.map { Stages.key(it.app, it.id) }.toHashSet()
        return own + all.filter { it.value == s.word && it.key !in taken }.mapNotNull { (k, _) -> k.removePrefix("steam/").toIntOrNull()?.let { Game(k, it, names[k].orEmpty(), 0, false, false, false, 0) } }
    }
}

/** The day each game of the account was first seen, for the refund clock. */
object Seen {
    var all by mutableStateOf<Map<Int, Long>>(emptyMap()); private set
    private var who = 0L
    fun load() { val o = read("seen.json") ?: return; who = o.optLong("id"); all = o.optJSONObject("apps")?.let { a -> a.keys().asSequence().mapNotNull { k -> k.toIntOrNull()?.let { it to a.optLong(k) } }.toMap() }.orEmpty() }
    /** Another account starts over, or everything it owns would look newly bought. An empty list is no list. */
    @Synchronized fun take(id: Long, apps: List<Int>) {
        if (apps.isEmpty()) return
        val new = Refund.see(all.takeIf { who == id && it.isNotEmpty() }, apps, System.currentTimeMillis() / 1000)
        if (new == all && who == id) return
        who = id; all = new
        keep("seen.json", JSONObject().put("id", id).put("apps", JSONObject(new.mapKeys { "${it.key}" })))
    }
}

/** "Almost done", fetched little by little while Medium is open, and kept on the phone. */
object AlmostDone {
    var all by mutableStateOf<List<Almost>>(emptyList()); private set
    private var games = JSONObject()
    private var day = 0; private var today = 0; private var who = ""
    private var ready = false

    private fun load() {
        if (ready) return; ready = true
        val o = read("almost.json") ?: return; who = o.optString("who"); day = o.optInt("day"); today = o.optInt("count"); games = o.optJSONObject("games") ?: JSONObject(); show()
    }
    private fun show() {
        all = AlmostRules.top(games.keys().asSequence().toList().mapNotNull { k -> val g = games.getJSONObject(k); val total = g.optInt("total")
            if (total == 0) null else Almost(k.toInt(), g.optString("name"), g.optInt("done"), total, g.optString("next"), g.optString("detail"), g.optDouble("share"), g.optBoolean("hidden")) })
    }
    /** Two games at a time, only on a network that costs nothing and never beside a game. Runs on the main thread, the questions do not. */
    suspend fun step() {
        if (!Me.signedIn || Me.ended) return
        load()
        if (who != Me.name) { who = Me.name.orEmpty(); games = JSONObject(); all = emptyList() }
        val metered = runCatching { App.now.getSystemService(android.net.ConnectivityManager::class.java).isActiveNetworkMetered }.getOrDefault(true)
        if (metered || Shelf.running != null || Here.copying != null) return
        if (day != Picks.today) { day = Picks.today; today = 0 }
        val own = Me.games; val now = System.currentTimeMillis() / 1000
        val asked = games.keys().asSequence().toList().associate { it.toInt() to games.getJSONObject(it).optLong("at") }
        val due = AlmostRules.due(own, asked, today, now).take(2); if (due.isEmpty()) return
        today += due.size
        val got = coroutineScope { due.map { app -> async(Dispatchers.IO) { app to Me.trophies(app) } }.awaitAll() }
        for ((app, t) in got) {
            if (t == null) continue
            val a = AlmostRules.of(app, own.firstOrNull { it.app == app }?.name.orEmpty(), t)
            val o = JSONObject().put("at", now)
            if (a != null) o.put("name", a.name).put("done", a.done).put("total", a.total).put("next", a.next).put("detail", a.detail).put("share", a.share).put("hidden", a.hidden)
            games.put("$app", o)
        }
        keep("almost.json", JSONObject().put("who", who).put("day", day).put("count", today).put("games", games)); show()
    }
    /** At the start, so the page does not wait for the first questions. */
    fun begin() { if (Me.signedIn) { load(); if (who != Me.name) all = emptyList() } }
}
