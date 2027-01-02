package app.medium.companion

import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException

/** The user's own Steam account on this phone. Name and password go to Steam alone and are not kept. */
object Me {
    enum class Step { None, Asking, Open, Failed }
    var step by mutableStateOf(Step.None); private set
    /** What went wrong, in a sentence. */
    var why by mutableStateOf<String?>(null); private set
    /** What Steam wants to see: a code from its app (3) or from a mail (2), none (0); and whether its app can be asked. */
    @Volatile var code = 0; private set
    @Volatile var app = false; private set
    @Volatile private var attempt: Pair<Long, Long>? = null
    var name by mutableStateOf<String?>(null); private set
    var games by mutableStateOf<List<Game>>(emptyList()); private set
    /** Whether this account owns it: then it can come from Steam onto this phone. */
    fun has(app: Int?) = app != null && !ended && ids.contains(app)
    private val ids by derivedStateOf { games.mapNotNull { it.app }.toHashSet() }
    /** Steam ended the sign-in: it needs a new yes. */
    var ended by mutableStateOf(false); private set
    val signedIn get() = name != null

    @Volatile private var token: String? = null
    @Volatile private var turn = 0
    /** The line of a sign-in that is going on. */
    @Volatile private var asking: Cm? = null
    private var asked = 0L
    private val file get() = File(App.now.filesDir, "steam.json")

    fun load() {
        val s = Keep.secret("steam")?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return
        token = s.text("token") ?: return; name = s.optString("name"); ended = s.optBoolean("ended")
        games = runCatching { JSONArray(file.readText()).objects().map(::game) }.getOrDefault(emptyList())
    }
    private fun game(o: JSONObject) = Game("steam:${o.getInt("app")}", o.getInt("app"), o.getString("name"), o.optInt("min"), false, false, false, o.optLong("last"))
    private fun keep() = Keep.secret("steam", token?.let { JSONObject().put("token", it).put("name", name).put("ended", ended).toString() })

    /** Name and password go to Steam once, the password locked with Steam's own key, and are kept nowhere. Then it stays with this
     *  attempt until Steam's answer, also while the Steam app is in front and this one sleeps. */
    fun begin(account: String, password: String) {
        val mine = ++turn; step = Step.Asking; why = null
        fun here(f: () -> Unit) = ui { if (turn == mine) f() }
        Thread({
            var cm: Cm? = null
            try {
                cm = Cm().connect(); asking = cm
                val b = Login.begin(cm, account, password, "Medium (${android.os.Build.MODEL})")   // the phone's model, not the name its owner gave it
                var client = b.num(1); val request = b.bytes(2); val every = Login.pause(Float.fromBits(b.int(3))); val end = System.currentTimeMillis() + 10 * 60_000
                val ways = b.all(4).map { it.int(1) }
                if (ways.isNotEmpty() && ways.none { it in 1..5 }) throw SteamNo(0, "no way")
                code = if (3 in ways) 3 else if (2 in ways) 2 else 0; app = 4 in ways; attempt = client to b.num(5)
                here { step = if (1 in ways || ways.isEmpty()) Step.Asking else Step.Open }
                var missed = 0
                while (turn == mine) {
                    Thread.sleep((every * 1000).toLong())
                    if (System.currentTimeMillis() > end) throw SteamNo(27, "late")
                    val r = try { val c = cm?.takeIf { it.alive } ?: Cm().connect().also { cm = it; asking = it }; c.call("Authentication.PollAuthSessionStatus#1", Put().num(1, client).put(2, request)).also { missed = 0 } }
                        catch (e: SteamNo) { throw e } catch (e: IOException) { cm?.close(); cm = null; if (++missed > 8) throw e; continue }
                    if (r.num(1) != 0L) { client = r.num(1); attempt = client to b.num(5) }
                    if (r.has(3)) {
                        val t = r.text(3); val who = r.text(6).ifEmpty { account }
                        here { token = t; name = who; ended = false; games = emptyList(); keep(); step = Step.None; asked = 0; Thread { drop(); ui { refresh() } }.start(); Shelf.note = t("Signed in as $who.", "Angemeldet als $who.") }
                        return@Thread
                    }
                }
            } catch (e: Exception) { android.util.Log.i("Medium", "sign-in: $e"); here { step = Step.Failed; why = reason(e) } } finally { cm?.close() }
        }, "steam-signin").start()
    }
    private fun reason(e: Exception) = when ((e as? SteamNo)?.code) {
        5 -> t("Steam does not know this name with this password. The name is the one you sign in with, not your profile name.", "Steam kennt diesen Namen mit diesem Passwort nicht. Gemeint ist der Name, mit dem du dich anmeldest, nicht dein Profilname.")
        84, 87 -> t("Too many attempts. Steam wants you to wait a while.", "Zu viele Versuche. Steam möchte, dass du eine Weile wartest.")
        9, 27 -> t("It took too long, or it was declined. Try it again.", "Es hat zu lange gedauert oder wurde abgelehnt. Versuch es noch einmal.")
        null -> t("Steam is not reachable right now.", "Steam ist gerade nicht erreichbar.")
        else -> t("Steam did not accept it (${e.code}). Try it again later.", "Steam hat es nicht angenommen (${e.code}). Versuch es später noch einmal.")
    }
    /** The code from the Steam app or the mail. */
    fun send(text: String) {
        val mine = turn; val (client, id) = attempt ?: return; val kind = code; why = null
        Thread {
            try { Cm().connect().use { Login.code(it, client, id, text, kind) } }
            catch (e: Exception) { android.util.Log.i("Medium", "code: $e"); if ((e as? SteamNo)?.code != 29) ui { if (turn == mine) why = if (e is SteamNo) t("That code is not right, or it is too old.", "Dieser Code stimmt nicht oder ist zu alt.") else reason(e) } }
        }.start()
    }
    fun cancel() { turn++; step = Step.None; why = null; attempt = null }
    fun signOut() { turn++; token = null; name = null; ended = false; games = emptyList(); keep(); file.delete(); if (Link.home == null) Shelf.clear(); Thread { drop() }.start() }

    // MARK: The line to Steam

    private var cm: Cm? = null
    @Synchronized private fun drop() { cm?.close(); cm = null }
    /** Signed in and ready; one for everything. Blocks. */
    @Synchronized fun line(): Cm {
        cm?.takeIf { it.alive }?.let { return it }
        val t = token ?: throw IOException("signed out"); val c = Cm().connect()
        try { c.signIn(name, t) } catch (e: SteamNo) {
            c.close()
            // Wrong, expired or taken back. Anything else is Steam's own trouble and passes.
            if (e.code in setOf(5, 15, 26, 27, 63, 65, 123)) ui { if (token == t) { ended = true; keep() } }
            throw e
        } catch (e: IOException) { c.close(); throw e }
        if (token != t) { c.close(); throw IOException("signed out") }
        cm = c; return c
    }
    private val rest = Runnable { if (!Here.busy) Thread { drop() }.start() }
    private val hand = android.os.Handler(android.os.Looper.getMainLooper())
    fun front(yes: Boolean) { hand.removeCallbacks(rest); if (yes) { away = false; asking?.takeIf { step == Step.Open }?.let { a -> Thread { a.close() }.start() }; refresh() } else { away = true; hand.postDelayed(rest, 30_000) } }
    @Volatile private var away = false
    /** A download has ended while nobody looks: its line need not stay open. */
    fun idle() { if (away) Thread { drop() }.start() }

    private fun <T> ask(what: (Cm) -> T): T? { if (token == null || ended) return null; val t = token; return try { what(line()).takeIf { token == t } } catch (e: Exception) { android.util.Log.i("Medium", "steam: $e"); null } }

    /** Without the computer the wish list comes from Steam. */
    fun again() { asked = 0; refresh() }
    /** The library and the wish list; at most every ten minutes. */
    fun refresh() {
        if (token == null || ended || System.currentTimeMillis() - asked < 600_000) return; asked = System.currentTimeMillis()
        Thread({
            var who = 0L
            val all = ask { c -> who = c.steamId; owned(c, who) }
            if (all == null) { asked = 0; return@Thread }
            Seen.take(who, all.mapNotNull { it.app })
            runCatching { val f = File(file.path + ".new"); f.writeText(JSONArray(all.map { JSONObject().put("app", it.app).put("name", it.name).put("min", it.min).put("last", it.last) }).toString()); f.renameTo(file) }
            ui { if (signedIn) games = all }
            val wishes = ask { c -> c.call("Wishlist.GetWishlist#1", Put().fix64(1, c.steamId)).all(1).map { it.int(1) to it.int(2) }.filter { it.first > 0 }.sortedBy { if (it.second > 0) it.second else Int.MAX_VALUE }.map { it.first } }
            if (wishes != null) ui { if (Link.home == null) Shelf.wishes(wishes) }
        }, "steam-library").start()
    }
    private fun owned(c: Cm, who: Long) = c.call("Player.GetOwnedGames#1", Put().num(1, who).yes(2).yes(3).put(7, Steam.lang)).all(2).filter { it.int(1) > 0 && it.has(2) }
        .map { Game("steam:${it.int(1)}", it.int(1), it.text(2), it.int(4), false, false, false, it.num(11).takeIf { s -> s > 86400 } ?: 0) }

    /** How much a game takes on this phone; 0: not for Windows. Blocks. */
    fun size(app: Int): Long = line().info(listOf(app))[app]?.let { Depot.plan(app, it, Steam.lang) }?.size ?: 0

    /** Null: not signed in here, or Steam does not answer. Blocks. */
    fun friends(): List<Friend>? = ask { c ->
        val ids = (c.call("FriendsList.GetFriendsList#1").all(1).firstOrNull() ?: return@ask emptyList()).all(2).filter { it.int(2) == 3 }.map { it.num(1) }
        ids.chunked(50).flatMap { part -> c.call("Player.GetPlayerLinkDetails#1", Put().apply { for (i in part) fix64(1, i) }).all(1) }.mapNotNull { a ->
            val p = a.all(1).firstOrNull() ?: return@mapNotNull null; val more = a.all(2).firstOrNull(); val state = more?.int(1) ?: 0
            // The lower 24 bits are the app; the rest marks mods and games added by hand.
            val app = more?.num(4)?.takeIf { it in 1 until (1L shl 24) }?.toInt(); val game = more?.text(8)?.ifEmpty { null }; val face = p.bytes(9).takeIf { b -> b.size == 20 && b.any { it != 0.toByte() } }?.joinToString("") { "%02x".format(it) }
            Friend(java.lang.Long.toUnsignedString(p.num(1)), p.text(10), if (game != null || app != null) 0 else if (state == 0) 3 else if (state == 3 || state == 4) 2 else 1, face?.let { "https://avatars.fastly.steamstatic.com/${it}_full.jpg" }, game, app, more?.let { m -> m.num(18).takeIf { it > 0 } ?: m.num(17) } ?: 0)
        }.sortedWith(compareBy<Friend> { it.state }.thenByDescending { if (it.state == 3) it.seen else 0 }.thenBy { it.name.lowercase() })
    }
    /** What a friend owns, if their profile shows it. */
    fun gamesOf(f: Friend): List<Game>? = ask { owned(it, java.lang.Long.parseUnsignedLong(f.id)) }

    fun trophies(app: Int): List<Trophy>? = ask { c ->
        val all = c.call("Player.GetGameAchievements#1", Put().num(1, app).put(2, Steam.lang)).all(1).filter { !it.yes(12) }
        val mine = try { c.call("Player.GetUserAchievements#1", Put().num(1, c.steamId).num(2, app)).all(1).associateBy { it.int(1) } } catch (_: SteamNo) { emptyMap() }   // never started
        all.map { a -> val m = mine[a.int(8)]; val got = m?.yes(2) == true
            Trophy(a.text(2).ifEmpty { a.text(1) }, a.text(3), a.text(if (got) 4 else 5).ifEmpty { null }?.let { "https://shared.fastly.steamstatic.com/community_assets/images/apps/$app/$it" }, a.text(7).toDoubleOrNull() ?: 0.0, got, m?.num(3) ?: 0, a.yes(6)) }
            .sortedWith(compareByDescending<Trophy> { it.done }.thenByDescending { it.at }.thenByDescending { it.share })
    }
}

/** Steam's sign-in with name and password. */
object Login {
    /** Seconds between two looks. A strange answer (not a number) must not make the loop ask without a pause. */
    fun pause(asked: Float) = if (asked.isNaN()) 5f else asked.coerceIn(2f, 10f)
    /** The password as Steam wants it: locked with the key it hands out for this one time. */
    fun lock(password: String, mod: String, exp: String): String {
        val key = java.security.KeyFactory.getInstance("RSA").generatePublic(java.security.spec.RSAPublicKeySpec(java.math.BigInteger(mod, 16), java.math.BigInteger(exp, 16)))
        return java.util.Base64.getEncoder().encodeToString(javax.crypto.Cipher.getInstance("RSA/ECB/PKCS1Padding").run { init(javax.crypto.Cipher.ENCRYPT_MODE, key); doFinal(password.toByteArray()) })
    }
    fun begin(c: Cm, account: String, password: String, device: String): Got {
        val k = c.call("Authentication.GetPasswordRSAPublicKey#1", Put().put(1, account))
        return c.call("Authentication.BeginAuthSessionViaCredentials#1", Put().put(1, device).put(2, account).put(3, lock(password, k.text(1), k.text(2))).num(4, k.num(3)).yes(5).num(6, 1).num(7, 1).put(8, "Client")
            .put(9, Put().put(1, device).num(2, 1).num(3, 16)))
    }
    fun code(c: Cm, client: Long, id: Long, text: String, kind: Int) { c.call("Authentication.UpdateAuthSessionWithSteamGuardCode#1", Put().num(1, client).fix64(2, id).put(3, text).num(4, kind)) }
}

/** A game's own news from Steam: patch notes and announcements. */
data class News(val title: String, val link: String, val at: Long) {
    companion object { fun of(app: Int): List<News>? = runCatching {
        JSONObject(String(Web.bytes("https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=$app&count=5&maxlength=1&feeds=steam_community_announcements", 1 shl 20))).getJSONObject("appnews").getJSONArray("newsitems").objects()
            .filter { it.optString("url").startsWith("https://") }.map { News(it.getString("title"), it.getString("url"), it.optLong("date")) }
    }.getOrNull() }
}
