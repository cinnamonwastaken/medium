package app.medium.companion

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Games somebody put together by hand. A game counts by its Steam number, so it stays in its collection whether the computer or the account names it. */
data class Shelved(val name: String, val games: List<String>) { fun has(g: Game) = Collections.key(g) in games }

object Collections {
    private val file get() = File(App.now.filesDir, "collections.json")
    var all by mutableStateOf<List<Shelved>>(emptyList()); private set
    fun key(g: Game) = g.app?.let { "app:$it" } ?: g.id
    fun load() { runCatching { read(file.readText()) }.getOrNull()?.let { l -> ui { all = l } } }
    fun read(s: String) = JSONArray(s).objects().map { o -> Shelved(o.getString("name"), o.getJSONArray("games").strings()) }
    fun text(l: List<Shelved>) = JSONArray(l.map { JSONObject().put("name", it.name).put("games", JSONArray(it.games)) }).toString()
    private fun set(l: List<Shelved>) { all = l; runCatching { val n = File(file.path + ".new"); n.writeText(text(l)); n.renameTo(file) } }
    private fun clean(s: String) = s.trim().take(40)
    /** The name itself, or null when it is empty or taken. */
    private fun free(s: String, but: String? = null) = clean(s).takeIf { n -> n.isNotEmpty() && all.none { it.name.equals(n, true) && it.name != but } }
    fun add(name: String, first: Game? = null): Boolean { val n = free(name) ?: return false; set(all + Shelved(n, listOfNotNull(first?.let(::key)))); return true }
    fun rename(from: String, to: String): Boolean { val n = free(to, from) ?: return false; set(all.map { if (it.name == from) it.copy(name = n) else it }); return true }
    fun remove(name: String) = set(all.filter { it.name != name })
    fun toggle(name: String, g: Game) { val k = key(g); set(all.map { if (it.name != name) it else it.copy(games = if (k in it.games) it.games - k else it.games + k) }) }
}

/** A name, with the button that takes it. */
@Composable private fun NameField(start: String, hint: String, ok: String, take: (String) -> Boolean) {
    var word by remember { mutableStateOf(start) }; var taken by remember { mutableStateOf(false) }
    fun go() { if (word.isNotBlank()) { if (take(word)) word = "" else taken = true } }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).height(46.dp).clip(CircleShape).background(Soft).padding(horizontal = 18.dp), verticalAlignment = Alignment.CenterVertically) {
            BasicTextField(word, { word = it.take(40); taken = false }, Modifier.weight(1f), textStyle = type(16.sp), singleLine = true, cursorBrush = SolidColor(Color.White),
                keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), keyboardActions = KeyboardActions { go() },
                decorationBox = { f -> Box { if (word.isEmpty()) Words(hint, 16.sp, color = Quiet, lines = 1); f() } })
        }
        if (word.isNotBlank()) Second(ok) { go() }
    }
    if (taken) Words(t("You already have a collection with this name.", "Eine Sammlung mit diesem Namen gibt es schon."), 13.sp, color = Quiet)
}

/** In which collections a game stands. */
@Composable fun ShelveSheet(g: Game) = Sheet({ Nav.shelving = null }) {
    Words(t("Collections", "Sammlungen"), 25.sp, 700); Words(g.name, 15.sp, color = Quiet, lines = 1)
    Column(Modifier.heightIn(max = 300.dp).verticalScroll(rememberScrollState())) {
        for (c in Collections.all) key(c.name) {
            Row(Modifier.fillMaxWidth().tap(c.name) { Collections.toggle(c.name, g) }.height(50.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Words(c.name, 17.sp, 600, modifier = Modifier.weight(1f), lines = 1); if (c.has(g)) Icon("checkmark", 20.dp)
            }
        }
    }
    NameField("", t("New collection", "Neue Sammlung"), t("Create", "Anlegen")) { Collections.add(it, g) }
}

/** A collection's own name, and its end. The games stay in the library. */
@Composable fun CollectionSheet(name: String, moved: (String?) -> Unit) = Sheet({ Nav.sorting = null }) {
    var sure by remember { mutableStateOf(false) }
    Words(name, 25.sp, 700, lines = 1)
    Words(t("Open a game and press the folder to put it in here.", "Öffne ein Spiel und drück auf den Ordner, um es hier hineinzulegen."), 15.sp, color = Quiet)
    NameField(name, t("Name", "Name"), t("Rename", "Umbenennen")) { new -> Collections.rename(name, new).also { if (it) { moved(new.trim().take(40)); Nav.sorting = null } } }
    Second(if (sure) t("Press again to delete the collection", "Zum Löschen der Sammlung nochmal") else t("Delete collection", "Sammlung löschen"), "trash") { if (sure) { Collections.remove(name); moved(null); Nav.sorting = null } else sure = true }
}

/** "What fits today?": time, mood, and one answer. */
@Composable fun TonightSheet() = Sheet({ Nav.tonight = false }) {
    var pace by remember { mutableStateOf(Pace.Any) }; var mood by remember { mutableStateOf(Mood.Any) }; var seed by remember { mutableIntStateOf((0..100_000).random()) }; var at by remember { mutableIntStateOf(0) }
    val games = remember { Here.all() }
    val facts by produceState(emptyMap<Int, Item>()) { val apps = games.sortedByDescending { it.installed }.mapNotNull { it.app }.distinct().take(300); if (apps.isNotEmpty()) value = Steam.items(apps).orEmpty().associateBy { it.app } }
    // The first answer stays when Steam's words arrive, unless somebody asked for a mood or a time.
    val known = if (pace == Pace.Any && mood == Mood.Any) emptyMap() else facts
    val list = remember(games, known, pace, mood, seed) { Picks.tonight(games, known, mood, pace, seed, System.currentTimeMillis() / 1000) }
    val tumble = remember { Animatable(0f) }; val rolls = seed * 31 + at; val first = remember { rolls }
    LaunchedEffect(rolls) { if (rolls != first) { tumble.snapTo(0f); tumble.animateTo(360f, tween(480, easing = FastOutSlowInEasing)) } }
    Words(t("What fits today?", "Was passt heute?"), 25.sp, 700)
    Words(t("Time", "Zeit"), 13.sp, color = Quiet, modifier = Modifier.padding(top = 4.dp))
    Choice(listOf(Pace.Any to t("Any", "Egal"), Pace.Short to t("Short", "Kurz"), Pace.Long to t("All evening", "Ganzer Abend")), pace, size = 16.sp) { pace = it; at = 0 }
    Words(t("Mood", "Stimmung"), 13.sp, color = Quiet, modifier = Modifier.padding(top = 4.dp))
    Choice(listOf(Mood.Any to t("Any", "Egal"), Mood.Relaxed to t("Calm", "Ruhig"), Mood.Story to t("Story", "Geschichte"), Mood.Challenge to t("Hard", "Fordernd")), mood, size = 16.sp) { mood = it; at = 0 }
    val g = list.getOrNull(at)
    if (g == null) { Words(t("Medium needs a few games for this first.", "Dafür braucht Medium erst ein paar Spiele."), 15.sp, color = Quiet, modifier = Modifier.padding(vertical = 20.dp)); return@Sheet }
    val own = Here.of(g)
    Row(Modifier.padding(top = 10.dp).height(168.dp), Arrangement.spacedBy(18.dp), Alignment.CenterVertically) {
        Case(g.app, g.name, Modifier.size(112.dp, 168.dp))
        Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) {
            Words(g.name, 21.sp, 700, lines = 3)
            Words(if (g.min == 0) t("Never played", "Noch nie gespielt") else t("Played ${hours(g.min)}", "${hours(g.min)} gespielt"), 14.sp, color = Quiet)
            g.app?.let { facts[it] }?.takeIf { it.reviews > 0 }?.let { Words(t("${it.good}% like it", "${it.good} % mögen es"), 14.sp, color = Quiet) }
            Words(if (own != null) t("Ready on this phone", "Bereit auf diesem Handy") else if (g.installed) t("Ready on your computer", "Bereit auf deinem Computer") else t("Not installed yet", "Noch nicht installiert"), 14.sp, color = Quiet)
        }
    }
    Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        if (own != null && !own.unfinished) Main(t("Play", "Spielen"), "play.fill") { Nav.tonight = false; Here.play(own) } else Main(t("Go to game", "Zum Spiel"), null) { Nav.tonight = false; Nav.open(g) }
        if (list.size > 1) Row(Modifier.tap { if (at + 1 >= minOf(list.size, 12)) { seed++; at = 0 } else at++ }.height(46.dp).clip(CircleShape).background(Soft).padding(horizontal = 18.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) {
            Icon("dice", 18.dp, modifier = Modifier.graphicsLayer { rotationZ = tumble.value }); Words(t("Another", "Anderes"), 15.sp, 500, lines = 1)
        }
    }
}

/** What the user likes. Every press counts at once. */
@OptIn(ExperimentalLayoutApi::class)
@Composable fun TastePage() = Column(Modifier.fillMaxSize().statusBarsPadding().soft().verticalScroll(rememberScrollState()).padding(20.dp).navigationBarsPadding(), Arrangement.spacedBy(10.dp)) {
    val s = Nav.taste
    fun set(n: Taste) { Nav.taste = n; Keep.taste(n) }
    Round("chevron.left", t("Back", "Zurück")) { Nav.tasting = false }
    Words(t("Your taste", "Dein Geschmack"), 31.sp, 700, modifier = Modifier.padding(top = 10.dp))
    Words(t("Medium picks games for the shop with this. Your answers stay on this phone.", "Damit sucht Medium Spiele für den Shop aus. Deine Antworten bleiben auf diesem Handy."), 15.sp, color = Quiet)
    @Composable fun Title(x: String) = Words(x, 20.sp, 700, modifier = Modifier.padding(top = 18.dp, bottom = 2.dp))
    @Composable fun <T> Many(all: List<Pair<T, String>>, chosen: List<T>, flip: (T) -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
        for ((v, name) in all) { val on = v in chosen
            Box(Modifier.tap(name) { flip(v) }.height(40.dp).clip(CircleShape).background(Color.White.copy(if (on) 0.28f else 0.08f)).padding(horizontal = 16.dp), Alignment.Center) { Words(name, 15.sp, if (on) 600 else 500, if (on) Color.White else Quiet, lines = 1) } }
    }
    Title(t("What do you like to play?", "Was spielst du gern?"))
    Many(Genre.entries.map { it to TasteWords.title(it) }, s.genres) { set(s.copy(genres = if (it in s.genres) s.genres - it else s.genres + it)) }
    Title(t("With whom?", "Mit wem?"))
    Choice(listOf(Company.Both to t("Either", "Egal"), Company.Alone to t("Alone", "Allein"), Company.Friends to t("With friends", "Mit Freunden")), s.company, size = 16.sp) { set(s.copy(company = it)) }
    Title(t("How long?", "Wie lange?"))
    Choice(listOf(Pace.Any to t("Any", "Egal"), Pace.Short to t("Short rounds", "Kurze Runden"), Pace.Long to t("Long evenings", "Lange Abende")), s.pace, size = 16.sp) { set(s.copy(pace = it)) }
    Title(t("In what mood?", "In welcher Stimmung?"))
    Choice(listOf(Mood.Any to t("Any", "Egal"), Mood.Relaxed to t("Calm", "Ruhig"), Mood.Story to t("Story", "Geschichte"), Mood.Challenge to t("Hard", "Fordernd")), s.mood, size = 16.sp) { set(s.copy(mood = it)) }
    for ((title, tags) in TasteWords.groups) { Title(title); Many(tags, s.tags) { set(s.copy(tags = if (it in s.tags) s.tags - it else s.tags + it)) } }
    Spacer(Modifier.height(30.dp))
}
