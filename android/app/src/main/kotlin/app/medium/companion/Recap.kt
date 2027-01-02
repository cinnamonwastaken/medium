package app.medium.companion

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject
import java.io.File

/** A round on this phone that ended well. `at`: when, in seconds. */
data class Ended(val id: String, val name: String, val app: Int?, val at: Long, val minutes: Int)

/** The card after a game. The game's window is a process of its own, so the round waits in a file. */
object Recap {
    var waiting by mutableStateOf<Ended?>(null)
    private fun file(c: Context) = File(c.filesDir, "recap.json")

    fun due(e: Ended, now: Long, on: Boolean, mini: Boolean) = on && !mini && e.minutes >= 5 && now - e.at < 12 * 3600

    /** Called by the game's window. */
    fun note(c: Context, id: String, name: String, app: Int, minutes: Int) {
        runCatching { writeWhole(file(c), JSONObject().put("id", id).put("name", name).put("app", app).put("at", System.currentTimeMillis() / 1000).put("min", minutes).toString()) }
    }
    fun look() {
        val e = runCatching { JSONObject(file(App.now).readText()).let { o -> Ended(o.getString("id"), o.getString("name"), o.optInt("app").takeIf { it > 0 }, o.getLong("at"), o.getInt("min")) } }.getOrNull() ?: return
        if (due(e, System.currentTimeMillis() / 1000, Keep.recap, Shelf.mini)) waiting = e else file(App.now).delete()
    }
    /** Shown once: gone as soon as it stands on the screen. */
    fun shown() { file(App.now).delete() }
}
