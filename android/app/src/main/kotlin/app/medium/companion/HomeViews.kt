package app.medium.companion

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// The rows below the covers, "Almost done", and the card after a game.

fun rowName(row: String) = when (row) { "playing" -> t("Playing", "Spiele ich gerade"); "later" -> t("Later", "Für später"); "almost" -> t("Almost done", "Fast geschafft"); else -> t("Second chance", "Zweite Chance") }

/** The week's second chance and why it is there. */
data class Offered(val game: Game, val why: String)

@Composable fun chance(games: List<Game>): State<Offered?> = produceState<Offered?>(null, games.map { it.id to it.min }.hashCode(), Marks.all, Nav.chanceTurn, Nav.taste) {
    val now = System.currentTimeMillis() / 1000; val week = Chance.week(java.time.LocalDate.now()); val never = Keep.never
    // Kept as: week, game, the ones passed over.
    val saved = Keep.chance.takeIf { it.firstOrNull() == week }.orEmpty(); val skipped = saved.drop(2).toSet()
    val mine = games.filter { it.app != null }.associateBy { it.app!! }
    val kept = saved.getOrNull(1)?.takeIf { a -> val g = mine[a]; a !in skipped && a !in never && g != null && !g.locked && Marks.stage(g) == null }
    val apps = if (kept != null) listOf(kept) else mine.values.filter { Chance.idle(it, now, Marks.stage(it), never) && it.app !in skipped }.mapNotNull { it.app }.sortedBy { Picks.noise(week, it) }.take(200)
    if (apps.isEmpty()) { value = null; return@produceState }
    val played = mine.values.filter { it.min >= 60 }.sortedByDescending { it.min }.take(20)
    val facts = Steam.items(apps + played.mapNotNull { it.app }) ?: return@produceState
    val known = facts.associateBy { it.app }; val wanted = apps.toSet()
    val pick = if (kept != null) known[kept] else Chance.pick(facts.filter { it.app in wanted }, Nav.taste, week, skipped)
    val game = pick?.let { mine[it.app] }
    if (pick == null || game == null) { value = null; return@produceState }
    Keep.chance = listOf(week, pick.app) + skipped
    val like = Chance.because(pick, played.mapNotNull { g -> known[g.app]?.let { it to g.min } })
    value = Offered(game, if (like != null) t("Because you play ${like.name}", "Weil du ${like.name} spielst")
        else if (game.min == 0) t("${pick.good}% like it, and you haven't played it yet", "${pick.good} % mögen es, und du hast es noch nicht gespielt")
        else t("${pick.good}% like it, and you have played ${game.min} minutes", "${pick.good} % mögen es, und du hast ${game.min} Minuten gespielt"))
}

private fun almost() = Here.all().filter { it.locked }.mapNotNull { it.app }.toSet().let { shut -> AlmostDone.all.filter { it.app !in shut } }

/** The rows that have something to show, in the user's order. */
@Composable fun homeRows(games: List<Game>, offered: Offered?) = Nav.rows.filter { row -> row !in Nav.rowsOff && when (row) {
    "playing" -> Marks.games(Stage.Playing, games).isNotEmpty(); "later" -> Marks.games(Stage.Later, games).isNotEmpty()
    "almost" -> Me.signedIn && almost().isNotEmpty(); else -> offered != null
} }

@Composable fun HomeRowsPart(rows: List<String>, games: List<Game>, offered: Offered?) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(22.dp)) {
    for (row in rows) key(row) {
        when (row) {
            "playing" -> Covers(rowName(row), Marks.games(Stage.Playing, games))
            "later" -> Covers(rowName(row), Marks.games(Stage.Later, games))
            "almost" -> Column {
                Words(rowName(row), 20.sp, 700, modifier = Modifier.tap { Nav.almost = true }.padding(horizontal = 20.dp, vertical = 8.dp))
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    items(almost(), { it.app }) { a -> Column(Modifier.tap(a.name) { Nav.open(a.app, a.name) }.width(104.dp)) {
                        Case(a.app, a.name, Modifier.size(104.dp, 156.dp), 360)
                        Words(t("${a.done} of ${a.total}", "${a.done} von ${a.total}"), 12.sp, color = Quiet, modifier = Modifier.padding(top = 6.dp), lines = 1)
                    } }
                }
            }
            else -> offered?.let { SecondCard(it) }
        }
    }
}

@Composable private fun Covers(title: String, games: List<Game>) = Column {
    Words(title, 20.sp, 700, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        items(games, { it.id }) { g ->
            // A game only the shop knows ("steam/…") has a shop page, not a library one.
            Case(g.app, g.name, Modifier.tap(g.name, long = { Nav.staging = Stages.key(g.app, g.id) to g.name }) { if (g.id.startsWith("steam/")) Nav.open(g.app, g.name) else Nav.open(g) }.size(104.dp, 156.dp), 360)
        }
    }
}

@Composable private fun SecondCard(o: Offered) = Column {
    val g = o.game
    Words(rowName("second"), 20.sp, 700, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
    Panel(modifier = Modifier.padding(horizontal = 20.dp)) { Inside {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Case(g.app, g.name, Modifier.tap(g.name) { Nav.open(g) }.size(86.dp, 129.dp), 360)
            Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) { Words(g.name, 18.sp, 700, lines = 3); Words(o.why, 14.sp, color = Quiet) }
        }
        Act(g, Modifier.fillMaxWidth())
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
            Second(t("Not this one", "Nicht dieses"), modifier = Modifier.weight(1f)) {
                val saved = Keep.chance; if (saved.size >= 2 && g.app != null) Keep.chance = listOf(saved[0], 0) + saved.drop(2) + g.app
                Nav.chanceTurn++
            }
            Second(t("Never again", "Nie wieder"), modifier = Modifier.weight(1f)) { g.app?.let { Keep.never = Keep.never + it }; Nav.chanceTurn++ }
        }
    } }
}

@Composable fun AlmostPage() = Page2(t("Almost done", "Fast geschafft"), { Nav.almost = false }) {
    val all = almost()
    if (all.isEmpty()) Nothing("trophy", t("Nothing yet", "Noch nichts"), t("Games with most of their achievements show here.", "Spiele mit den meisten Erfolgen stehen hier."))
    else Panel { for (a in all) key(a.app) {
        val p by art(a.app, Kind.Header, 300)
        Column(Modifier.press(a.name) { Nav.open(a.app, a.name) }.fillMaxWidth().padding(8.dp), Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(99.dp, 46.dp).clip(RoundedCornerShape(11.dp)).background(Soft)) { p?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
                Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { Words(a.name, 15.sp, 600, lines = 2); Words(t("${a.done} of ${a.total}", "${a.done} von ${a.total}"), 13.sp, color = Quiet); Bar(a.part.toFloat()) }
            }
            val share = if (a.share > 0) " · " + (if (a.share < 10) "%.1f".format(a.share) else "%.0f".format(a.share)) + t("% have it", " % haben ihn") else ""
            Words(t("Easiest: ", "Am leichtesten: ") + a.next + share, 13.sp, lines = 3)
            val detail = if (a.hidden) t("Hidden", "Versteckt") else a.detail
            if (detail.isNotEmpty()) Words(detail, 13.sp, color = Quiet, lines = 3)
        }
    } }
}

/** Once after a round on this phone. */
@Composable fun RecapSheet(e: Ended) {
    LaunchedEffect(e) { Recap.shown() }
    val g = Here.all().firstOrNull { Here.of(it)?.id == e.id }
    val key = Stages.key(g?.app ?: e.app, g?.id ?: "here:${e.id}")
    fun close() { Recap.waiting = null }
    Sheet(::close) {
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
            Case(e.app, e.name, Modifier.size(80.dp, 120.dp), 360)
            Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) { Words(e.name, 21.sp, 700, lines = 3); Words(t("Played ${span(e.minutes)}", "${span(e.minutes)} gespielt"), 15.sp, color = Quiet) }
        }
        Answers(t("Close", "Schließen"), if (Marks.of(key) != Stage.Finished) t("Finished", "Durchgespielt") else null, ::close) { Marks.set(key, e.name, Stage.Finished); close() }
    }
}
