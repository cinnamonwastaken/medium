package app.medium.companion

import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

/** Medium's typeface and icons, the same files as in the Mac edition. */
val Bricolage by lazy {
    FontFamily(listOf(400, 500, 600, 700).map { w -> Font("BricolageGrotesque.ttf", App.now.assets, FontWeight(w), variationSettings = FontVariation.Settings(FontVariation.weight(w), FontVariation.Setting("opsz", 24f))) })
}
val Quiet = Color.White.copy(alpha = 0.66f)
val Soft = Color.White.copy(alpha = 0.1f)
val still: Boolean get() = Settings.Global.getFloat(App.now.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

fun type(size: TextUnit, weight: Int = 400, color: Color = Color.White) = TextStyle(color = color, fontSize = size, fontFamily = Bricolage, fontWeight = FontWeight(weight), lineHeight = size * 1.3f)

@Composable fun Words(s: String, size: TextUnit = 15.sp, weight: Int = 400, color: Color = Color.White, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE, center: Boolean = false, even: Boolean = false) =
    // `even`: lines of about the same length, so that no word stands alone on the last one.
    BasicText(s, modifier, type(size, weight, color).let { if (center) it.copy(textAlign = TextAlign.Center) else it }.let { if (even) it.copy(lineBreak = androidx.compose.ui.text.style.LineBreak.Heading) else it }, maxLines = lines, overflow = TextOverflow.Ellipsis)

private val shapes = mutableMapOf<String, Path>()
/** Icons drawn as lines instead of filled shapes, and how thick. */
private val lines = mutableMapOf<String, Float>()
private val thick = Regex("stroke-width=\"([\\d.]+)\"")
private val box = Regex("<rect x=\"([\\d.]+)\" y=\"([\\d.]+)\" width=\"([\\d.]+)\" height=\"([\\d.]+)\" rx=\"([\\d.]+)\"")
private val find = Regex(" d=\"([^\"]+)\"")
fun iconShape(name: String): Path = shape(name)
private fun shape(name: String) = shapes.getOrPut(name) {
    val svg = App.now.assets.open("$name.svg").use { String(it.readBytes()) }
    thick.find(svg)?.let { lines[name] = it.groupValues[1].toFloat() }
    Path().apply { find.findAll(svg).forEach { addPath(PathParser().parsePathString(it.groupValues[1]).toPath()) }
        // The pause sign is made of two rectangles.
        for (r in box.findAll(svg)) { val (x, y, w, h, c) = r.destructured; addRoundRect(androidx.compose.ui.geometry.RoundRect(x.toFloat(), y.toFloat(), x.toFloat() + w.toFloat(), y.toFloat() + h.toFloat(), androidx.compose.ui.geometry.CornerRadius(c.toFloat()))) }
    }
}
/** Whether Medium has this icon: a newer release may name one that came later. */
fun known(name: String) = runCatching { shape(name) }.isSuccess
@Composable fun Icon(name: String, size: Dp = 22.dp, color: Color = Color.White, modifier: Modifier = Modifier) {
    val p = remember(name) { shape(name) }
    Canvas(modifier.size(size)) { scale(this.size.width / 256f, Offset.Zero) { drawPath(p, color, style = lines[name]?.let { androidx.compose.ui.graphics.drawscope.Stroke(it, cap = androidx.compose.ui.graphics.StrokeCap.Round) } ?: androidx.compose.ui.graphics.drawscope.Fill) } }
}

/** Pressing makes a control a little smaller and gives a tick; no ripple, no frame. */
@Composable fun Modifier.tap(label: String? = null, enabled: Boolean = true, long: (() -> Unit)? = null, act: () -> Unit): Modifier {
    var down by remember { mutableStateOf(false) }
    val s by animateFloatAsState(if (down) 0.95f else 1f, if (down) spring(1f, 4000f) else spring(0.6f, 900f), label = "press")
    val feel = LocalHapticFeedback.current; val now by rememberUpdatedState(act); val held by rememberUpdatedState(long)
    val hold: ((Offset) -> Unit)? = if (long == null) null else ({ feel.performHapticFeedback(HapticFeedbackType.LongPress); held?.invoke() })
    return graphicsLayer { scaleX = s; scaleY = s }.semantics(mergeDescendants = true) { role = Role.Button; if (label != null) contentDescription = label; onClick { now(); true }; if (long != null) onLongClick { held?.invoke(); true } }
        .pointerInput(enabled, long != null) { if (enabled) detectTapGestures(onLongPress = hold, onPress = { down = true; tryAwaitRelease(); down = false }, onTap = { feel.performHapticFeedback(HapticFeedbackType.ContextClick); now() }) }
}

/** The one white button of a page. */
@Composable fun Main(text: String, icon: String?, modifier: Modifier = Modifier, act: () -> Unit) {
    // As a game starts, the play sign steps forward once.
    val step = remember { Animatable(0f) }; val scope = rememberCoroutineScope()
    Row(modifier.tap { if (icon == "play.fill") scope.launch { step.animateTo(1f, tween(110)); step.animateTo(0f, tween(190)) }; act() }.height(52.dp).clip(CircleShape).background(Color.White).padding(horizontal = 26.dp), Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        if (icon != null) Icon(icon, 20.dp, Color.Black, Modifier.graphicsLayer { translationX = step.value * 3.dp.toPx() })
        if (text.endsWith("%")) Rolling(text, 16.sp, 600, Color.Black) else Words(text, 16.sp, 600, Color.Black, lines = 1)
    }
}
@Composable fun Second(text: String, icon: String? = null, modifier: Modifier = Modifier, act: () -> Unit) = Row(modifier.tap(act = act).height(46.dp).clip(CircleShape).background(Soft).padding(horizontal = 20.dp), Arrangement.spacedBy(9.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
    if (icon != null) Icon(icon, 18.dp)
    Words(text, 15.sp, 500, lines = 1)
}
/** `Second` in white: the one to press, beside a second one of the same size. */
@Composable fun Bright(text: String, modifier: Modifier = Modifier, act: () -> Unit) = Row(modifier.tap(act = act).height(46.dp).clip(CircleShape).background(Color.White).padding(horizontal = 20.dp), Arrangement.Center, Alignment.CenterVertically) {
    Words(text, 15.sp, 600, Color.Black, lines = 1)
}
@Composable fun Round(icon: String, label: String, size: Dp = 46.dp, modifier: Modifier = Modifier, ground: Color = Soft, act: () -> Unit) = Box(modifier.tap(label, act = act).size(size).clip(CircleShape).background(ground), Alignment.Center) { Icon(icon, size * 0.44f) }

/** Choices as words; the chosen one is bright, a short line slides below it. */
@Composable fun <T> Choice(all: List<Pair<T, String>>, chosen: T, modifier: Modifier = Modifier, size: TextUnit = 17.sp, pick: (T) -> Unit) = Row(modifier, Arrangement.spacedBy(22.dp)) {
    for ((v, name) in all) {
        val on by animateFloatAsState(if (v == chosen) 1f else 0f, spring(1f, 500f), label = "choice")
        Words(name, size, 600, Color.White.copy(alpha = 0.55f + 0.45f * on), Modifier.tap { pick(v) }.padding(vertical = 10.dp).drawBehind {
            if (on > 0.01f) drawRoundRect(Color.White, Offset(this.size.width / 2 * (1 - on), this.size.height + 1.dp.toPx()), androidx.compose.ui.geometry.Size(this.size.width * on, 2.dp.toPx()), androidx.compose.ui.geometry.CornerRadius(2f))
        }, 1)
    }
}

private const val Come = 0.34f; private const val Go = 0.17f; private const val Spread = 0.15f; private const val Pause = 0.06f
/** How far letter `i` of `n` is, `t` seconds after the start: the one that leads goes first. As on the Mac (LetterTurn) and on Windows (Turning). */
fun part(t: Float, i: Int, n: Int, way: Int, spread: Float, takes: Float) = ((t - spread * (if (n < 2) 0f else (if (way > 0) i else n - 1 - i) / (n - 1f))) / takes).coerceIn(0f, 1f)

private class Line(val text: String, val shape: TextLayoutResult, val way: Int) { val time = Animatable(0f); var leaving = false; var start = -Pause }

/** One line around the middle. When it changes, its letters turn over one after the other in the direction the covers go. */
@Composable fun Turning(text: String, way: Int, size: TextUnit, weight: Int = 700, color: Color = Color.White, modifier: Modifier = Modifier) {
    val measure = rememberTextMeasurer(24); val lines = remember { mutableStateListOf<Line>() }; val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    var wide by remember { mutableStateOf(0) }
    LaunchedEffect(text, wide) {
        if (wide == 0) return@LaunchedEffect
        var at = size; var m = measure.measure(text, type(at, weight, color), maxLines = 1, softWrap = false)
        if (m.size.width > wide) { at = (size.value * maxOf(0.62f, wide.toFloat() / m.size.width * 0.99f)).sp; m = measure.measure(text, type(at, weight, color), TextOverflow.Ellipsis, false, 1, androidx.compose.ui.unit.Constraints(maxWidth = wide)) }
        val old = lines.lastOrNull()
        if (old?.text == text && old.shape.layoutInput.constraints.maxWidth == m.layoutInput.constraints.maxWidth) return@LaunchedEffect
        val new = Line(text, m, way)
        if (old == null || old.text == text || way == 0) { new.time.snapTo(9f); lines.clear(); lines += new; return@LaunchedEffect }
        while (lines.size > 2) lines.removeAt(0)
        lines += new
        scope.launch { new.time.animateTo(Come + Spread + Pause, tween(((Come + Spread + Pause) * 1000).toInt(), easing = LinearEasing)) }
        if (!old.leaving) scope.launch {
            val gone = Line(old.text, old.shape, way).apply { leaving = true }
            val i = lines.indexOf(old); if (i >= 0) lines[i] = gone
            gone.time.animateTo(Go + Spread * 0.6f, tween(((Go + Spread * 0.6f) * 1000).toInt(), easing = LinearEasing)); lines.remove(gone)
        }
    }
    Canvas(modifier.fillMaxWidth().height(with(density) { (size * 1.36f).toDp() }).clipToBounds().clearAndSetSemantics { contentDescription = text; covered() }) {
        if (wide != this.size.width.toInt()) wide = this.size.width.toInt()
        for (l in lines) {
            val m = l.shape; val left = (this.size.width - m.size.width) / 2; val top = (this.size.height - m.size.height) / 2; val t = l.time.value
            if (!l.leaving && t >= Come + Spread + Pause) { drawText(m, color, Offset(left, top)); continue }
            val n = l.text.length; val far = size.toPx() * 0.62f; val middle = this.size.height / 2
            // Whole characters only: emoji and accents stay together.
            val cuts = android.icu.text.BreakIterator.getCharacterInstance().apply { setText(l.text) }; var a = cuts.first(); var b = cuts.next()
            while (b != android.icu.text.BreakIterator.DONE) {
                val box = runCatching { m.getPathForRange(a, b).getBounds() }.getOrNull()
                if (box != null && box.width > 0 && !l.text.substring(a, b).isBlank()) {
                    val came = if (l.leaving) 1f else 1 - (1 - part(t - Pause, a, n, l.way, Spread, Come)).pow(3); val gone = if (l.leaving) part(t, a, n, l.way, Spread * 0.6f, Go) else 0f
                    fun smooth(v: Float) = v.coerceIn(0f, 1f).let { it * it * (3 - 2 * it) }
                    val seen = smooth(came * 1.25f) * (1 - smooth(gone))
                    if (seen > 0.01f) {
                        val angle = ((1 - came) * 1.45f - gone * gone * 1.45f) * l.way
                        withTransform({
                            translate(left + box.center.x + l.way * far * ((1 - came) - gone * gone), middle)
                            transform(Matrix().apply { this[0, 0] = cos(angle); this[0, 1] = sin(angle) * 0.1f })
                            translate(-box.center.x, top - middle)
                            clipRect(box.left - 1, box.top, box.right + 1, box.bottom)
                        }) { drawText(m, color, alpha = seen) }
                    }
                }
                a = b; b = cuts.next()
            }
        }
    }
}
