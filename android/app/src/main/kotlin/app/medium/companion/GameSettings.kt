package app.medium.companion

import android.content.Context
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * What the player set for one game on this phone. Everything left alone is what Medium does anyway, so an untouched game starts exactly as before.
 * It lies beside the list of games and not in it: an update of the game writes its entry anew.
 */
data class Tune(val lines: Int = LINES, val limit: Int = 0, val dxvk: String = "", val twelve: Boolean = true, val care: Care = Care.Normal, val args: String? = null) {
    /**
     * Fast: FEX calculates old floating point maths (x87) with 64 instead of 80 bits. Own 32-bit test on the Nothing Phone (3): 43.6 ms before, 24.0 after.
     * Leaving out the order in which processor cores see each other's memory was tried too: 3.2 ms before, 2.9 after in 64 bit, and games crash with it, so it is not offered.
     * Careful: keeps that order for vectors and copies too, which FEX leaves out by itself.
     */
    enum class Care { Fast, Normal, Careful }

    /** One NAME=value each, for WineActivity. The names were read from the sources of the versions in our engine; look again when one changes. */
    fun environment(): List<String> = buildList {
        // 3.2.1 no longer knows DXVK_FRAME_RATE, DXVK_CONFIG works in both. DirectX 12 has its own.
        if (limit > 0) { add("DXVK_CONFIG=dxgi.maxFrameRate = $limit;d3d9.maxFrameRate = $limit"); add("VKD3D_FRAME_RATE=$limit") }
        if (dxvk.isNotEmpty()) add("MEDIUM_DXVK=$dxvk")
        if (!twelve) add("MEDIUM_NO12=1")
        when (care) { Care.Fast -> add("FEX_X87REDUCEDPRECISION=1"); Care.Careful -> { add("FEX_VECTORTSOENABLED=1"); add("FEX_MEMCPYSETTSOENABLED=1") }; Care.Normal -> {} }
    }
    /** One name=value per line; what is left alone is not written. */
    fun text(): String = buildList {
        if (lines != LINES) add("lines=$lines"); if (limit != 0) add("limit=$limit"); if (dxvk.isNotEmpty()) add("dxvk=$dxvk"); if (!twelve) add("twelve=no")
        if (care != Care.Normal) add("care=${care.name}"); args?.let { add("args=" + it.replace('\n', ' ')) }
    }.joinToString("\n")
    companion object {
        /** The height Windows' screen has on a phone, unless somebody chose another. */
        const val LINES = 720
        /** A value no version of Medium knows (any more) counts as untouched. */
        fun of(text: String): Tune { val m = text.lines().filter { '=' in it }.associate { it.substringBefore('=') to it.substringAfter('=') }
            return Tune(m["lines"]?.toIntOrNull()?.takeIf { it in heights } ?: LINES, m["limit"]?.toIntOrNull()?.takeIf { it in limits } ?: 0, m["dxvk"]?.takeIf { v -> Dxvk.entries.any { it.version == v } }.orEmpty(),
                m["twelve"] != "no", Care.entries.firstOrNull { it.name == m["care"] } ?: Care.Normal, m["args"]) }
        val heights = listOf(480, 540, 720, 900, 1080)
        val limits = listOf(0, 30, 40, 60, 90)
    }
}

/** The settings of all games on this phone, by the game's id. */
object Tunes {
    private val p get() = App.now.getSharedPreferences("tunes", Context.MODE_PRIVATE)
    fun of(id: String): Tune = Tune.of(p.getString(id, "")!!)
    fun set(id: String, t: Tune) = p.edit().apply { if (t == Tune()) remove(id) else putString(id, t.text()) }.apply()
    fun drop(id: String) = p.edit().remove(id).apply()
}

/** Everything that can be set for one game on this phone: a line each with what is chosen, and one line at a time open. It counts from the next start on. */
@Composable fun GameSheet(first: Own) = Sheet({ Nav.tuning = null }) {
    val own = Here.games.firstOrNull { it.id == first.id } ?: first
    var tune by remember(own.id) { mutableStateOf(Tunes.of(own.id)) }; var open by remember { mutableStateOf<String?>(null) }
    fun set(t: Tune) { tune = t; Tunes.set(own.id, t) }
    val programs by produceState(emptyList<String>(), own.id) { value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Here.programs(own) } }
    @Composable fun Line(icon: String, title: String, value: String, note: String, answers: @Composable () -> Unit) = Column(Modifier.animateContentSize(tween(200))) {
        val here = open == title
        Setting(icon, title, value = value, end = if (here) "chevron.down" else "chevron.right") { open = if (here) null else title }
        if (here) { Spacer(Modifier.height(4.dp)); answers(); if (note.isNotEmpty()) Words(note, 13.sp, color = Quiet, modifier = Modifier.padding(start = 14.dp, end = 14.dp, top = 14.dp, bottom = 16.dp), lines = 6, even = true) else Spacer(Modifier.height(8.dp)) }
    }
    val height = androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp.dp; val scroll = rememberScrollState()
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Words(t("Game settings", "Spieleinstellungen"), 25.sp, 700, lines = 1)
        Words(t("From the next start on", "Gilt ab dem nächsten Start"), 15.sp, color = Quiet, lines = 1)
    }
    // Never under the clock at the top; at the bottom it fades out where more follows.
    Column(Modifier.weight(1f, false).heightIn(max = height * 0.68f).ends(scroll).verticalScroll(scroll), Arrangement.spacedBy(12.dp)) {
        Panel {
            Line("display", t("Resolution", "Auflösung"), "${tune.lines}p", "") {
                Pick(Tune.heights.map { it to "${it}p" }, tune.lines, few(5)) { set(tune.copy(lines = it)) } }
            Line("timer", t("Frame limit", "Bildrate begrenzen"), if (tune.limit == 0) t("Off", "Aus") else "${tune.limit}", "") {
                Pick(Tune.limits.map { it to if (it == 0) t("Off", "Aus") else "$it" }, tune.limit, few(5)) { set(tune.copy(limit = it)) } }
            val cares = listOf(Tune.Care.Fast to t("Fast", "Schnell"), Tune.Care.Normal to "Normal", Tune.Care.Careful to t("Careful", "Vorsichtig"))
            Line("cpu", t("Processor", "Prozessor"), cares.first { it.first == tune.care }.second, when (tune.care) {
                Tune.Care.Fast -> t("For old games: rounds more coarsely. Now and then something may look or move wrong.", "Für alte Spiele: Rundet gröber. Ab und zu kann etwas falsch aussehen oder sich falsch bewegen.")
                Tune.Care.Normal -> t("Right for almost every game.", "Passt für fast jedes Spiel.")
                Tune.Care.Careful -> t("For games that crash now and then. Costs speed.", "Für Spiele, die ab und zu abstürzen. Kostet Tempo.") }) {
                Pick(cares, tune.care) { set(tune.copy(care = it)) } }
            val kinds = listOf("" to t("Automatic", "Automatisch"), Dxvk.New.version to t("Newer", "Neuer"), Dxvk.Old.version to t("Older", "Älter"))
            Line("cube", "DirectX 8–11", kinds.first { it.first == tune.dxvk }.second, t("Your phone draws DirectX games through a translation, and there are two versions of it. Try the other one if a game looks wrong or does not start.", "Dein Handy zeichnet DirectX-Spiele über eine Übersetzung, und davon gibt es zwei Versionen. Nimm die andere, wenn ein Spiel falsch aussieht oder nicht startet.")) {
                Pick(kinds, tune.dxvk) { set(tune.copy(dxvk = it)) } }
            Setting("square.stack.3d.up", "DirectX 12", t("Without it, many games use DirectX 11.", "Ohne nehmen viele Spiele DirectX 11."), on = tune.twelve) { set(tune.copy(twelve = !tune.twelve)) }
        }
        Panel {
            if (programs.size > 1) Line("doc.text", t("Program", "Programm"), own.exe.substringAfterLast('/'), "") {
                for (e in programs) Setting(null, e.substringAfterLast('/'), e.substringBeforeLast('/', ""), end = if (e == own.exe) "checkmark" else null) { Here.choose(own, e) } }
            Line("list.bullet", t("Start options", "Startoptionen"), tune.args ?: own.args, t("Words the game gets at its start, as in Steam's launch options. -windowed opens many games in a window, -dx11 makes some use DirectX 11.", "Wörter, die das Spiel beim Start bekommt, wie Steams Startoptionen. -windowed öffnet viele Spiele im Fenster, mit -dx11 nehmen manche DirectX 11.")) {
                var word by remember(own.id) { mutableStateOf(tune.args ?: own.args) }; val focus = LocalFocusManager.current
                // Unchanged options stay the game's own: an update of the game may bring others.
                BasicTextField(word, { word = it.take(300); set(tune.copy(args = word.trim().takeIf { w -> w != own.args.trim() })) }, Modifier.padding(horizontal = 8.dp).fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Color.White.copy(.08f)).padding(14.dp, 13.dp), textStyle = type(16.sp), cursorBrush = SolidColor(Color.White),
                    keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done), keyboardActions = KeyboardActions { focus.clearFocus() },
                    decorationBox = { f -> Box { if (word.isEmpty()) Words(t("For example -windowed", "Zum Beispiel -windowed"), 16.sp, color = Quiet, lines = 1); f() } })
            }
            if (own.fromSteam) Setting("checkmark.shield", t("Check the files", "Dateien prüfen")) { Nav.tuning = null; Here.steam(Here.all().firstOrNull { Here.of(it)?.id == own.id } ?: own.game, true) }
        }
        // Only where there is something to take back. The chosen program stays.
        if (tune != Tune()) Second(t("Back to normal", "Alles auf normal"), "arrow.counterclockwise", Modifier.fillMaxWidth()) { open = null; set(Tune()) }
    }
}
/** Five answers fit beside each other with ordinary letters only. */
@Composable private fun few(n: Int) = if (androidx.compose.ui.platform.LocalDensity.current.fontScale > 1.15f) 3 else n
/** A list in a sheet fades out at an end only while something goes on there. */
private fun Modifier.ends(s: androidx.compose.foundation.ScrollState) = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent(); val far = 28.dp.toPx()
    val above = (s.value / far).coerceIn(0f, 1f); val below = ((s.maxValue - s.value) / far).coerceIn(0f, 1f)
    if (above > 0f) drawRect(Brush.verticalGradient(listOf(Color.Black.copy(1 - above), Color.Black), 0f, far), size = Size(size.width, far), blendMode = BlendMode.DstIn)
    if (below > 0f) drawRect(Brush.verticalGradient(listOf(Color.Black, Color.Black.copy(1 - below)), size.height - far, size.height), Offset(0f, size.height - far), Size(size.width, far), blendMode = BlendMode.DstIn)
}
