package app.medium.companion

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.util.Locale
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private val main = Handler(Looper.getMainLooper())
fun ui(f: () -> Unit) { if (Looper.myLooper() == Looper.getMainLooper()) f() else main.post(f) }
fun t(en: String, de: String) = if (Locale.getDefault().language == "de") de else en
fun JSONArray.strings() = List(length()) { optString(it) }
fun JSONArray.objects() = List(length()) { optJSONObject(it) }.filterNotNull()
fun JSONObject.text(k: String): String? = if (isNull(k)) null else optString(k).ifEmpty { null }
/** A new file beside the old one, then the swap: a phone that loses its power keeps one of the two whole. */
fun writeWhole(file: File, text: String) { val new = File(file.path + ".new"); new.writeText(text); if (!new.renameTo(file)) throw java.io.IOException("rename") }

/** `min`: played minutes, `last`: seconds since 1970. */
data class Game(val id: String, val app: Int?, val name: String, val min: Int, val installed: Boolean, val favorite: Boolean, val locked: Boolean, val last: Long)
/** state: 0 playing, 1 online, 2 away, 3 offline. */
data class Friend(val id: String, val name: String, val state: Int, val avatar: String?, val game: String?, val app: Int?, val seen: Long)
data class Trophy(val name: String, val detail: String, val icon: String?, val share: Double, val done: Boolean, val at: Long, val hidden: Boolean = false)
data class Loading(val app: Int, val name: String, val title: String, val part: Float, val speed: Double, val paused: Boolean)
data class Running(val id: String, val app: Int?, val name: String, val paused: Boolean, val starting: Boolean)

/** What Medium on the computer told this phone. The library stays on the phone, so it shows at once at the next start. */
/** Medium names what is wrong; the phone says it in its own language. */
fun words(s: String) = when (s) {
    "signin" -> t("Sign in to Steam in Medium on the computer to see your friends.", "Melde dich in Medium am Computer bei Steam an, um deine Freunde zu sehen.")
    "parents" -> t("Only a parent may do that.", "Das dürfen nur deine Eltern.")
    "driver" -> t("Games on Windows need the ViGEmBus driver for this. Medium's settings show how.", "Spiele unter Windows brauchen dafür den Treiber ViGEmBus. Medium zeigt in den Einstellungen, wie.")
    "files" -> t("Medium does not find this game's files on the computer.", "Medium findet die Dateien dieses Spiels am Computer nicht.")
    "steamonly" -> t("This game needs Steam running next to it. That does not work on the phone yet.", "Dieses Spiel braucht ein laufendes Steam daneben. Das geht auf dem Handy noch nicht.")
    "nostore" -> t("This game's store is not installed on the computer.", "Der Store dieses Spiels ist am Computer nicht installiert.")
    "confirm" -> t("Confirm it on the computer: the store asks there.", "Bestätige es am Computer: Der Store fragt dort nach.")
    else -> s
}

object Shelf {
    var games by mutableStateOf<List<Game>>(emptyList()); private set
    var friends by mutableStateOf<List<Friend>>(emptyList()); private set
    var friendsNote by mutableStateOf(""); private set
    var wishes by mutableStateOf<List<Int>>(emptyList()); private set
    val trophies = mutableStateMapOf<Int, List<Trophy>>()
    var loading by mutableStateOf<List<Loading>>(emptyList()); private set
    var running by mutableStateOf<Running?>(null); private set
    /** The phone has no mode for children of its own: locked games say that the computer's is on. */
    val mini get() = games.any { it.locked }
    var note by mutableStateOf<String?>(null)
    private val file get() = File(App.now.filesDir, "library.json")

    fun load() { runCatching { games(JSONObject(file.readText())) }; wishes = Keep.wishes() }
    fun clear() = ui { games = emptyList(); friends = emptyList(); wishes = emptyList(); trophies.clear(); loading = emptyList(); running = null; file.delete(); Keep.wishes(emptyList()) }

    fun wishes(w: List<Int>) { Keep.wishes(w); wishes = w }
    fun friends(f: List<Friend>) { friends = f; friendsNote = "" }

    /** Without the computer nobody knows what runs or loads there. */
    fun away() { loading = emptyList(); running = null }

    /** Last played first, then by playing time, then by name. */
    private fun games(m: JSONObject) {
        val list = m.getJSONArray("games").objects().map {
            Game(it.getString("id"), it.optInt("app").takeIf { a -> a > 0 }, it.getString("name"), it.optInt("min"), it.optBoolean("inst"), it.optBoolean("fav"), it.optBoolean("lock"), it.optDouble("last", 0.0).toLong())
        }.sortedWith(compareByDescending<Game> { it.last }.thenByDescending { it.min }.thenBy { it.name.lowercase() })
        ui { games = list }
    }

    fun take(m: JSONObject) {
        when (m.optString("t")) {
            "library" -> { games(m); runCatching { writeWhole(file, m.toString()) } }
            "wishes" -> { val w = m.getJSONArray("apps").let { a -> List(a.length()) { a.optInt(it) } }.filter { it > 0 }; Keep.wishes(w); ui { wishes = w } }
            "friends" -> {
                val f = m.getJSONArray("list").objects().map { Friend(it.getString("id"), it.getString("name"), it.optInt("state", 3), it.text("avatar"), it.text("game"), it.optInt("app").takeIf { a -> a > 0 }, it.optDouble("seen", 0.0).toLong()) }
                    .sortedWith(compareBy<Friend> { it.state }.thenByDescending { it.seen }.thenBy { it.name.lowercase() })
                ui { friends = f; friendsNote = words(m.optString("note")) }
            }
            "achievements" -> {
                val a = m.getJSONArray("list").objects().map { Trophy(it.getString("name"), it.optString("detail"), it.text("icon"), it.optDouble("share", 0.0), it.optBoolean("done"), it.optDouble("at", 0.0).toLong()) }
                    .sortedWith(compareByDescending<Trophy> { it.done }.thenByDescending { it.at }.thenByDescending { it.share })
                val app = m.getInt("app")
                ui { trophies[app] = a }
            }
            "state" -> {
                val d = m.optJSONArray("downloads")?.objects().orEmpty().map { Loading(it.optInt("app"), it.optString("name"), it.optString("title"), it.optDouble("part", -1.0).toFloat(), it.optDouble("speed", 0.0), it.optBoolean("paused")) }
                val r = m.optJSONObject("running")?.let { Running(it.getString("id"), it.optInt("app").takeIf { a -> a > 0 }, it.getString("name"), it.optBoolean("paused"), it.optBoolean("starting")) }
                ui { loading = d; running = r }
            }
            "rumble" -> Link.Pad.rumble?.invoke(m.optInt("l"), m.optInt("r"))
            "note" -> ui { note = words(m.optString("text")) }
        }
    }
}

/** Small things that outlive the app. The key to Medium is encrypted by Android's own key store. */
object Keep {
    private val p get() = App.now.getSharedPreferences("medium", Context.MODE_PRIVATE)
    fun me(): String = p.getString("me", null) ?: UUID.randomUUID().toString().also { p.edit().putString("me", it).apply() }
    fun phoneName(): String = (Settings.Global.getString(App.now.contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL).take(60)

    private fun master(): SecretKey {
        val s = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (s.getKey("medium", null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance("AES", "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder("medium", KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT).setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
        }.generateKey()
    }
    fun secret(name: String, text: String?) {
        if (text == null) { p.edit().remove(name).apply(); return }
        val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, master()) }
        p.edit().putString(name, Wire.b64(c.iv + c.doFinal(text.toByteArray()))).apply()
    }
    fun secret(name: String): String? = runCatching {
        val d = Wire.unb64(p.getString(name, null) ?: return null)!!
        val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, master(), GCMParameterSpec(128, d, 0, 12)) }
        String(c.doFinal(d, 12, d.size - 12))
    }.getOrNull()
    fun home(h: Host) = secret("home", h.json().toString())
    fun home(): Host? = secret("home")?.let { runCatching { Host.of(JSONObject(it)) }.getOrNull() }
    fun forget() = p.edit().remove("home").apply()

    fun wishes(w: List<Int>) = p.edit().putString("wishes", w.joinToString(",")).apply()
    fun wishes() = p.getString("wishes", "")!!.split(",").mapNotNull { it.toIntOrNull() }
    fun taste(): Taste = runCatching { Taste.of(JSONObject(p.getString("taste", "{}")!!)) }.getOrDefault(Taste())
    fun taste(t: Taste) = p.edit().putString("taste", t.json().toString()).apply()
    var tellSales: Boolean get() = p.getBoolean("sales", false); set(v) = p.edit().putBoolean("sales", v).apply()
    /** Discounts already told, as "app:percent". */
    var told: Set<String> get() = p.getStringSet("told", emptySet())!!; set(v) = p.edit().putStringSet("told", v).apply()
    var askedToTell: Boolean get() = p.getBoolean("askedToTell", false); set(v) = p.edit().putBoolean("askedToTell", v).apply()
    /** Whether shaking the phone picks a game, and whether discs turn. */
    var shakes: Boolean get() = p.getBoolean("shakes", true); set(v) = p.edit().putBoolean("shakes", v).apply()
    var discs: Boolean get() = p.getBoolean("discs", true); set(v) = p.edit().putBoolean("discs", v).apply()
    /** The library's order: 0 last played, 1 by name, 2 most played. */
    var order: Int get() = p.getInt("order", 0); set(v) = p.edit().putInt("order", v).apply()
    var buzz: Boolean get() = p.getBoolean("buzz", true); set(v) = p.edit().putBoolean("buzz", v).apply()
    /** The card after a game. */
    var recap: Boolean get() = p.getBoolean("recap", true); set(v) = p.edit().putBoolean("recap", v).apply()
    /** The games' language; -1: the system's. */
    var language: Int get() = p.getInt("language", -1); set(v) = p.edit().putInt("language", v).apply()
    var rows: List<String> get() = HomeRows.order(p.getString("rows", "")!!.split(",")); set(v) = p.edit().putString("rows", v.joinToString(",")).apply()
    var rowsOff: Set<String> get() = p.getStringSet("rowsOff", emptySet())!!; set(v) = p.edit().putStringSet("rowsOff", v).apply()
    /** "Never again" of the second chance. */
    var never: Set<Int> get() = p.getStringSet("never", emptySet())!!.mapNotNull { it.toIntOrNull() }.toSet(); set(v) = p.edit().putStringSet("never", v.map { "$it" }.toSet()).apply()
    /** The week's second chance: week, game, and the ones passed over, as numbers. */
    var chance: List<Int> get() = p.getString("chance", "")!!.split(",").mapNotNull { it.toIntOrNull() }; set(v) = p.edit().putString("chance", v.joinToString(",")).apply()
    /** Games already warned about their refund time. */
    var warned: Set<String> get() = p.getStringSet("warned", emptySet())!!; set(v) = p.edit().putStringSet("warned", v).apply()
}
