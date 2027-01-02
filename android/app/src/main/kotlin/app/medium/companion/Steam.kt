package app.medium.companion

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

data class Price(val now: String, val before: String?, val off: Int, val ends: Long)
data class Item(val app: Int, val name: String, val price: Price?, val free: Boolean, val soon: Boolean, val text: String, val by: String, val review: String, val good: Int, val shown: Boolean,
                val cover: List<String>, val hero: List<String>, val header: List<String>,
                /** Steam's words for it, the most used first, how often each was given, and for how many players it is. */
                val tags: List<Int> = emptyList(), val weights: List<Double> = emptyList(), val players: List<Int> = emptyList(), val reviews: Int = 0, val more: More = More())
data class Gift(val shop: String, val name: String, val picture: String?, val link: String, val before: String?, val ends: Long)

/** Steam's public shop answers and CheapShark's list of giveaways: no account, no key. The Mac and the Windows edition ask the same. */
object Steam {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    val lang get() = if (Locale.getDefault().language == "de") "german" else "english"
    private val land get() = Locale.getDefault().country.takeIf { it.length == 2 } ?: "US"
    private val kept = ConcurrentHashMap<String, Pair<Long, Any>>()

    private suspend fun <T : Any> kept(key: String, minutes: Int = 30, ask: suspend () -> T?): T? {
        @Suppress("UNCHECKED_CAST") val old = kept["$key $lang $land"] as Pair<Long, T>?
        if (old != null && System.currentTimeMillis() - old.first < minutes * 60_000) return old.second
        val new = withContext(Dispatchers.Default) { ask() }   // reading the answers takes frames on the main thread
        if (new != null) kept["$key $lang $land"] = System.currentTimeMillis() to new
        if (kept.size > 40) kept.entries.minByOrNull { it.value.first }?.let { kept.remove(it.key) }
        return new ?: old?.second
    }

    private fun get(url: String): String? = runCatching {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 8000; c.readTimeout = 12000; c.setRequestProperty("User-Agent", "Medium")
        try { if (c.responseCode == 200) c.inputStream.use { String(it.readBytes()) } else null } finally { c.disconnect() }
    }.getOrNull()
    private suspend fun ask(url: String): String? = withContext(Dispatchers.IO) { get(url) ?: run { delay(1200); get(url) } }
    private fun q(s: String) = URLEncoder.encode(s, "UTF-8")

    private fun results(more: String) = "https://store.steampowered.com/search/results/?start=0&count=50&category1=998&infinite=1&cc=$land&l=$lang&$more"
    private val number = Regex("data-ds-appid=\"(\\d{1,9})\"")
    fun ids(page: String?): List<Int>? = page?.let { runCatching { JSONObject(it).getString("results_html") }.getOrNull() }?.let { h -> number.findAll(h).map { it.groupValues[1].toInt() }.distinct().toList() }

    suspend fun items(ids: List<Int>): List<Item>? = withContext(Dispatchers.Default) {
        val all = mutableListOf<Item>()
        for (part in ids.distinct().chunked(50)) {
            val input = JSONObject().put("ids", JSONArray(part.map { JSONObject().put("appid", it) })).put("context", JSONObject().put("language", lang).put("country_code", land).put("steam_realm", 1))
                .put("data_request", wanted())
            val a = ask("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + q(input.toString())) ?: return@withContext all.ifEmpty { null }
            all += parse(a)
        }
        if (known.size > 3000) known.clear()   // their pictures' places stay in Places
        if (knownIn != lang) { known.clear(); knownIn = lang }; all.forEach { known[it.app] = it }; withContext(Dispatchers.IO) { Places.keep(all) }
        all.sortedBy { ids.indexOf(it.app) }
    }

    private fun wanted() = JSONObject().put("include_tag_count", 12).put("include_basic_info", true).put("include_reviews", true).put("include_platforms", true).put("include_release", true).put("include_assets", true).put("include_all_purchase_options", true).put("include_supported_languages", true)

    /** Well-liked games with one of Steam's words. */
    suspend fun tagged(tag: Int) = kept("tag $tag", 240) {
        val filters = JSONObject().put("released_only", true).put("type_filters", JSONObject().put("include_games", true)).put("tagids_must_match", JSONArray(listOf(JSONObject().put("tagids", JSONArray(listOf("$tag"))))))
        val input = JSONObject().put("query", JSONObject().put("start", 0).put("count", 50).put("sort", 12).put("filters", filters)).put("context", JSONObject().put("language", lang).put("country_code", land).put("steam_realm", 1)).put("data_request", wanted())
        ask("https://api.steampowered.com/IStoreQueryService/Query/v1/?input_json=" + q(input.toString()))?.let { a -> parse(a).also { all -> if (knownIn != lang) { known.clear(); knownIn = lang }; all.forEach { known[it.app] = it }; withContext(Dispatchers.IO) { Places.keep(all) } }.filter { it.shown }.ifEmpty { null } }
    }

    fun parse(answer: String): List<Item> {
        val list = runCatching { JSONObject(answer).getJSONObject("response").getJSONArray("store_items") }.getOrNull() ?: return emptyList()
        return list.objects().mapNotNull { o ->
            val app = o.optInt("appid"); val name = o.text("name")
            if (app <= 0 || name == null) return@mapNotNull null
            val buy = o.optJSONObject("best_purchase_option")
            fun nice(s: String?) = s?.replace(Regex("(\\d)€"), "$1\u00a0€")
            val price = nice(buy?.text("formatted_final_price"))?.let {
                Price(it, nice(buy!!.text("formatted_original_price")), buy.optInt("discount_pct"), buy.optJSONArray("active_discounts")?.objects().orEmpty().map { d -> d.optLong("discount_end_date") }.filter { e -> e > 0 }.minOrNull() ?: 0)
            }
            val adult = o.optJSONArray("content_descriptorids")?.let { a -> (0 until a.length()).any { a.optInt(it) == 3 || a.optInt(it) == 4 } } == true
            val basic = o.optJSONObject("basic_info"); val review = o.optJSONObject("reviews")?.optJSONObject("summary_filtered")
            val words = o.optJSONArray("tags")?.objects().orEmpty().map { it.optInt("tagid") to it.optDouble("weight", 1.0) }.filter { it.first > 0 }.sortedByDescending { it.second }
            val players = o.optJSONObject("categories")?.optJSONArray("supported_player_categoryids")?.let { a -> (0 until a.length()).map { a.optInt(it) } }.orEmpty()
            val art = o.optJSONObject("assets"); val form = art?.text("asset_url_format")
            fun pictures(key: String, plain: String) = listOfNotNull(art?.text(key)?.let { f -> form?.let { "https://shared.fastly.steamstatic.com/store_item_assets/" + it.replace("\${FILENAME}", f) } }, "https://cdn.cloudflare.steamstatic.com/steam/apps/$app/$plain")
            Item(app, name, price, o.optBoolean("is_free"), o.optJSONObject("release")?.optBoolean("is_coming_soon") == true, android.text.Html.fromHtml(basic?.optString("short_description").orEmpty(), 0)?.toString().orEmpty(),
                basic?.optJSONArray("developers")?.optJSONObject(0)?.optString("name").orEmpty(), review?.optString("review_score_label").orEmpty(), review?.optInt("percent_positive") ?: 0,
                o.optInt("type") == 0 && !adult && o.optJSONObject("platforms")?.optBoolean("windows", true) != false,
                pictures("library_capsule", "library_600x900.jpg"), pictures("library_hero", "library_hero.jpg"), pictures("header", "header.jpg"),
                words.map { it.first }, words.map { it.second }, players, review?.optInt("review_count") ?: 0,
                runCatching { More.of(Updates.Json(o.toString()).all() as Map<*, *>) }.getOrDefault(More()).copy(adult = adult))
        }
    }

    /** Every lookup of the next moment goes into one request. */
    val known = ConcurrentHashMap<Int, Item>()
    @Volatile private var knownIn = ""
    private val waiting = mutableMapOf<Int, CompletableDeferred<Item?>>()
    /** Apps without an answer, and until when they are not asked for again. */
    private val missed = ConcurrentHashMap<Int, Long>()
    suspend fun one(app: Int): Item? {
        // What is known was written in the language of that moment.
        if (knownIn != lang) { known.clear(); knownIn = lang }
        known[app]?.let { return it }
        if ((missed[app] ?: 0) > System.currentTimeMillis()) return null
        val d = synchronized(waiting) {
            waiting[app] ?: CompletableDeferred<Item?>().also { d ->
                if (waiting.isEmpty()) scope.launch {
                    delay(30)
                    val all = synchronized(waiting) { waiting.toMap().also { waiting.clear() } }
                    val answer = runCatching { items(all.keys.toList()) }.getOrNull()
                    val got = answer.orEmpty().associateBy { it.app }
                    // Steam does not have it: long. No answer, or perhaps only half of one: soon again.
                    all.forEach { (a, w) -> if (got[a] == null) missed[a] = System.currentTimeMillis() + (if (answer == null || all.size > 50) 1 else 30) * 60_000L; w.complete(got[a]) }
                }
                waiting[app] = d
            }
        }
        return d.await()
    }

    enum class Row { Top, Deals, New }
    suspend fun row(r: Row) = kept("row $r") {
        ids(ask(results(when (r) { Row.Top -> "filter=topsellers"; Row.Deals -> "specials=1"; Row.New -> "filter=popularnew&sort_by=Released_DESC" })))?.let { items(it.take(30)) }?.filter { it.shown }
    }
    suspend fun search(term: String) = kept("search $term") { ids(ask(results("term=" + q(term))))?.let { items(it.take(24)) }?.filter { it.shown } }

    /** Every game Steam finds under a name, for the series. */
    suspend fun named(term: String) = kept("series $term", 240) { ids(ask(results("term=" + q(term))))?.let { items(it.take(40)) }?.filter { it.shown } }

    /** null: Steam does not answer. */
    suspend fun addOns(app: Int): List<Item>? = kept("dlc $app", 240) {
        val numbers = ask("https://store.steampowered.com/api/appdetails?appids=$app&cc=$land&l=$lang")?.let { a -> runCatching { dlc(a, app) }.getOrNull() }
        if (numbers == null) null else if (numbers.isEmpty()) emptyList<Item>() else items(numbers.take(60))
    }
    private fun dlc(answer: String, app: Int): List<Int> {
        val a = JSONObject(answer).getJSONObject("$app").optJSONObject("data")?.optJSONArray("dlc") ?: return emptyList()
        return List(a.length()) { a.optInt(it) }.filter { it > 0 }
    }

    suspend fun gifts(): List<Gift>? = kept("gifts", 60) {
        val s = ids(ask(results("maxprice=free&specials=1")))?.let { if (it.isEmpty()) emptyList() else items(it) }?.filter { it.shown && it.price?.off == 100 }
            ?.map { Gift("Steam", it.name, it.header.first(), "https://store.steampowered.com/app/${it.app}", it.price!!.before, it.price.ends) }
        val o = ask("https://www.cheapshark.com/api/1.0/deals?storeID=7,25&upperPrice=0&onSale=1&pageSize=60")?.let { shark(it, System.currentTimeMillis() / 1000) }
        if (s == null && o == null) null else o.orEmpty() + s.orEmpty()
    }

    /** CheapShark lets anybody use its list; its one condition is that people reach a deal through its own link. Only what became free within 8 days is a gift. */
    fun shark(answer: String, now: Long): List<Gift> = runCatching { JSONArray(answer).objects() }.getOrDefault(emptyList()).mapNotNull { d ->
        val shop = when (d.optString("storeID")) { "7" -> "GOG"; "25" -> "Epic Games"; else -> return@mapNotNull null }
        val id = d.optString("dealID"); val before = d.optString("normalPrice").toDoubleOrNull() ?: 0.0
        if (id.isEmpty() || !id.all { it.isLetterOrDigit() && it.code < 128 || it in "%-._~" } || d.optString("salePrice").toDoubleOrNull() != 0.0 || before <= 0 || now - d.optLong("lastChange") > 8 * 86400) return@mapNotNull null
        Gift(shop, d.optString("title"), d.text("thumb")?.takeIf { it.startsWith("https://") }, "https://www.cheapshark.com/redirect?dealID=$id", "$" + d.optString("normalPrice"), 0)
    }.distinctBy { it.name }
}
