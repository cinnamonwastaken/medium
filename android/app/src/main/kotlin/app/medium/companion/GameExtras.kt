package app.medium.companion

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar
import java.util.Locale

// What a game's page, the shop and the library gained: stages, "fits my life", languages, add-ons, the series, the refund clock.

/** The language games should speak: the one chosen in the settings, else the system's. */
fun myLanguage() = Nav.language.takeIf { it >= 0 } ?: Comfort.language(Locale.getDefault().language, Locale.getDefault().country)

fun stageWord(s: Stage) = when (s) { Stage.Playing -> t("Playing", "Spiele ich gerade"); Stage.Finished -> t("Finished", "Durchgespielt"); Stage.Later -> t("Later", "Für später") }
fun stageIcon(s: Stage) = when (s) { Stage.Playing -> "gamecontroller"; Stage.Finished -> "checkmark.circle.fill"; Stage.Later -> "clock" }

/** One stage or none: pressing the chosen one takes it away. */
@Composable fun StageSheet(key: String, name: String) = Sheet({ Nav.staging = null }) {
    val now = Marks.of(key)
    Words(name, 23.sp, 700, lines = 2)
    Panel { for (s in Stage.entries) Setting(stageIcon(s), stageWord(s), end = if (now == s) "checkmark" else null) { Marks.set(key, name, if (now == s) null else s); Nav.staging = null } }
}

@Composable fun FitsPart(i: Item) {
    var all by remember(i.app) { mutableStateOf(false) }
    val main = Comfort.main.filter { it in i.more.features }; val more = Comfort.more.filter { it in i.more.features }
    val want = myLanguage(); val speech = Comfort.speech(i.more.languages, want)
    if (Comfort.known(i.more.features) && (main.isNotEmpty() || more.isNotEmpty())) Panel(t("Fits my life", "Passt in mein Leben"), Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
        val shown = if (all) main + more else main
        if (shown.isNotEmpty()) Inside { for (f in shown) Words(Comfort.name(f), 15.sp) }
        if (!all && more.isNotEmpty()) Setting(null, t("Show all", "Alle zeigen"), end = "chevron.down") { all = true }
    }
    if (speech != null) Panel(modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) { Setting("globe", Comfort.line(speech, want)) { Nav.tongues = i } }
}

@Composable fun TongueSheet(i: Item) = Sheet({ Nav.tongues = null }) {
    Words(t("Languages", "Sprachen"), 23.sp, 700)
    Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) { Panel {
        for (l in i.more.languages.sortedBy { Comfort.languageName(it.id) }) {
            val has = listOfNotNull(if (l.voices) t("voices", "Stimmen") else null, if (l.subtitles) t("subtitles", "Untertitel") else null, if (l.menus) t("menus", "Menüs") else null)
            Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 9.dp)) { Words(Comfort.languageName(l.id), 16.sp, 500); Words(has.joinToString(", "), 13.sp, color = Quiet) }
        }
    } }
}

@Composable fun LanguageSheet() = Sheet({ Nav.choosing = false }) {
    fun pick(n: Int) { Nav.language = n; Keep.language = n; Nav.choosing = false }
    Words(t("Game language", "Sprache der Spiele"), 23.sp, 700)
    Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) { Panel {
        Setting(null, t("As the phone", "Wie das Handy"), end = if (Nav.language < 0) "checkmark" else null) { pick(-1) }
        for ((n, name) in Comfort.languages) Setting(null, t(name.first, name.second), end = if (Nav.language == n) "checkmark" else null) { pick(n) }
    } }
}

/** The filters of the shop and the library. */
@Composable fun FilterParts() {
    val w = Nav.wants
    Panel { for (f in Comfort.main) Setting(null, Comfort.name(f), on = f in w.features) { Nav.wants = w.copy(features = if (f in w.features) w.features - f else w.features + f) } }
    Panel(t("In my language", "In meiner Sprache") + " · " + Comfort.languageName(myLanguage())) { Pick(listOf(0 to t("Off", "Aus"), 1 to t("Any", "Egal wie"), 2 to t("With voices", "Mit Stimmen")), w.speaks) { Nav.wants = w.copy(speaks = it) } }
    if (w.on) Words(LeftOut(), 13.sp, color = Quiet, modifier = Modifier.padding(horizontal = 20.dp))
}
fun LeftOut() = t("Games without this information are left out.", "Spiele ohne diese Angaben fehlen.")
@Composable fun FilterSheet() = Sheet({ Nav.filtering = false }) {
    Words("Filter", 23.sp, 700)
    Column(Modifier.weight(1f, false).verticalScroll(rememberScrollState()), Arrangement.spacedBy(14.dp)) { FilterParts() }
}

@Composable fun RefundLine(i: Item, g: Game) {
    if (Shelf.mini || i.free || !Me.has(i.app)) return
    val left = Refund.left(Seen.all[i.app] ?: 0, g.min, System.currentTimeMillis() / 1000) ?: return
    Words(RefundWords.line(left), 13.sp, if (left.soon) 700 else 400, if (left.soon) androidx.compose.ui.graphics.Color.White else Quiet,
        Modifier.tap { web("https://help.steampowered.com/wizard/HelpWithGame/?appid=${i.app}") }.padding(horizontal = 24.dp, vertical = 10.dp), center = true)
}

@Composable fun AddOnsPart(app: Int) {
    val all by produceState<List<Item>>(emptyList(), app) { value = AddOns.order(Steam.addOns(app).orEmpty().filter { !it.more.adult }) }
    var open by remember(app) { mutableStateOf(false) }
    if (all.isEmpty()) return
    Panel(t("Add-ons", "Erweiterungen"), Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
        for (a in if (open) all else all.take(6)) key(a.app) {
            val p by picture(a.header.firstOrNull(), 300)
            Row(Modifier.press(a.name) { steamPage(a.app) }.fillMaxWidth().padding(8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Box(Modifier.size(99.dp, 46.dp).clip(RoundedCornerShape(11.dp)).background(Soft)) { p?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
                Column(Modifier.weight(1f)) { Words(a.name, 15.sp, 600, lines = 2); Cost(a, 13) }
            }
        }
        if (!open && all.size > 6) Setting(null, t("Show all ${all.size}", "Alle ${all.size} zeigen"), end = "chevron.down") { open = true }
    }
}

private fun year(s: Long) = Calendar.getInstance().apply { timeInMillis = s * 1000 }.get(Calendar.YEAR)

@Composable fun SeriesPart(i: Item) {
    val all by produceState<List<Item>>(emptyList(), i.app) {
        val terms = (listOf(Series.stem(i.name)).filter { Series.usable(it) } + i.more.franchises.take(1)).distinct()
        val found = terms.flatMap { Steam.named(it).orEmpty() }
        value = Series.of(i, found, Here.all().mapNotNull { it.app }.toSet())
    }
    if (all.isEmpty()) return
    val mine = Here.all().filter { it.app != null }.associateBy { it.app }
    fun played(app: Int) = (mine[app]?.min ?: 0) >= 30 || Marks.of(Stages.key(app, "")) == Stage.Finished
    val next = Series.next(all) { played(it) }
    Column(Modifier.padding(vertical = 12.dp)) {
        Words(t("Series", "Die Reihe"), 17.sp, 600, modifier = Modifier.padding(start = 34.dp, bottom = 10.dp))
        LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            items(all, { it.app }) { s ->
                val here = s.app == i.app
                Column((if (here) Modifier else Modifier.tap(s.name) { Nav.open(s.app, s.name) }).width(108.dp)) {
                    Case(s.app, s.name, Modifier.size(108.dp, 162.dp), 360)
                    Words(s.name, 13.sp, 600, modifier = Modifier.padding(top = 8.dp), lines = 2)
                    val state = when { s.soon -> t("coming", "erscheint noch"); played(s.app) -> t("played", "gespielt"); s.app in mine -> t("yours", "deins"); Shelf.mini -> null; s.free -> t("Free", "Kostenlos"); else -> s.price?.now }
                    Words(listOfNotNull(if (s.more.released > 0 && !s.soon) "${year(s.more.released)}" else null, state).joinToString(" · "), 12.sp, color = Quiet, lines = 2)
                    if (here) Words(t("This one", "Dieses hier"), 12.sp, 700, lines = 1) else if (s.app == next) Words(t("Next for you", "Als Nächstes"), 12.sp, 700, lines = 1)
                }
            }
        }
    }
}
