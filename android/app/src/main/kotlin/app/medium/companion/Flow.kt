package app.medium.companion

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.runtime.produceState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.preferredFrameRate
import androidx.compose.ui.zIndex
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

/** A game's case: its cover with a narrow spine of light on the left. */
@Composable fun Case(app: Int?, name: String, modifier: Modifier = Modifier, wide: Int = 600) {
    val a by art(app, Kind.Cover, wide)
    Box(modifier.clip(RoundedCornerShape(12.dp)).background(Color(0xFF23252B))) {
        val i = a
        if (i != null) Image(i, name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else Words(name, 15.sp, 600, modifier = Modifier.align(Alignment.Center).padding(12.dp), center = true, lines = 4)
        Canvas(Modifier.fillMaxSize()) {
            drawRect(Brush.horizontalGradient(0f to Color.White.copy(0.28f), 0.018f to Color.White.copy(0.05f), 0.03f to Color.Black.copy(0.22f), 0.05f to Color.Transparent))
        }
    }
}

/** The disc: only the game's wide art, no name and no logo. Print and light are two finished pictures; turning only moves the first one. */
@Composable fun Disc(app: Int?, size: Dp, turning: Boolean, modifier: Modifier = Modifier) {
    val a by art(app, Kind.Hero, 900); val px = with(LocalDensity.current) { size.roundToPx() }
    val print by produceState<ImageBitmap?>(null, a, px) { value = withContext(Dispatchers.Default) { print(a, px) } }
    val light by produceState(light[px], px) { if (value == null) value = withContext(Dispatchers.Default) { shine(px) }.also { if (light.size >= 4) light.clear(); light[px] = it } }
    // The angle goes on where it stopped, instead of jumping back.
    // Straight from the screen's own clock: an animation that starts over after each turn loses a frame there.
    val angle = remember { mutableFloatStateOf(0f) }
    LaunchedEffect(turning) { if (turning && !still) { var was = withFrameNanos { it }; while (true) withFrameNanos { now -> angle.floatValue = (angle.floatValue + (now - was).coerceAtMost(50_000_000) * 40e-9f) % 360f; was = now } } }
    Box(modifier.size(size)) {
        print?.let { Image(it, null, Modifier.fillMaxSize().then(if (turning && !still) Modifier.preferredFrameRate(120f) else Modifier).graphicsLayer { rotationZ = angle.floatValue }) }
        light?.let { Image(it, null, Modifier.fillMaxSize()) }
    }
}
private val light = java.util.concurrent.ConcurrentHashMap<Int, ImageBitmap>()
private fun drawn(px: Int, draw: DrawScope.() -> Unit) = ImageBitmap(px, px).also { CanvasDrawScope().draw(Density(1f), LayoutDirection.Ltr, androidx.compose.ui.graphics.Canvas(it), Size(px.toFloat(), px.toFloat()), draw) }
private fun ring(r: Float) = Path().apply { fillType = PathFillType.EvenOdd; addOval(Rect(Offset(r, r), r)); addOval(Rect(Offset(r, r), r * 0.15f)) }
private fun print(art: ImageBitmap?, px: Int) = drawn(px) {
    clipPath(ring(px / 2f)) {
        drawRect(Color(0xFF3A3D45))
        if (art != null) { val s = minOf(art.width, art.height); drawImage(art, IntOffset((art.width - s) / 2, (art.height - s) / 2), IntSize(s, s), IntOffset.Zero, IntSize(px, px), filterQuality = FilterQuality.High) }
    }
}
/** Light lies still while the print turns below it. */
private fun shine(px: Int) = drawn(px) {
    val r = px / 2f; val c = Offset(r, r)
    clipPath(ring(r)) {
        drawCircle(Brush.sweepGradient(listOf(0f, .5f, 0f, 0f, .32f, 0f, 0f, .5f, 0f, 0f, .32f, 0f, 0f).map { Color.White.copy(it * 0.42f) }, c), r, c)
        drawCircle(Color.White.copy(0.35f), r - 1f, c, style = Stroke(2f))
        drawCircle(Color.Black.copy(0.28f), r * 0.27f, c); drawCircle(Color.White.copy(0.3f), r * 0.27f, c, style = Stroke(1.5f))
        drawCircle(Color.White.copy(0.4f), r * 0.155f, c, style = Stroke(2f))
    }
}

/** How far the case steps aside for its disc, and how far the disc's middle comes out, in case widths: together they weigh the same on both sides. */
const val Aside = 0.09f; const val Out = 0.37f

/** Covers one flicks through, the chosen one in the middle with its disc. */
@Composable fun Flow(games: List<Game>, start: Int, modifier: Modifier = Modifier, chosen: (Int, Int) -> Unit, jump: androidx.compose.runtime.MutableState<Int?>, open: (Game) -> Unit) {
    val at = remember(games.map { it.id }.hashCode()) { Animatable(start.coerceIn(0, maxOf(0, games.lastIndex)).toFloat()) }
    val scope = rememberCoroutineScope(); val feel = LocalHapticFeedback.current; val density = LocalDensity.current
    val middle by remember(at) { derivedStateOf { at.value.roundToInt().coerceIn(0, maxOf(0, games.lastIndex)) } }
    var resting by remember { mutableStateOf(true) }
    var last by remember(at) { mutableStateOf(middle) }
    LaunchedEffect(at) { snapshotFlow { middle }.collect { m -> if (m != last) { feel.performHapticFeedback(HapticFeedbackType.SegmentTick); chosen(m, if (m > last) 1 else -1); last = m } } }
    // A little below the middle: the name belongs to the cover, the picture above gets the room.
    BoxWithConstraints(modifier, Alignment.Center) {
        val high = minOf(maxHeight * 0.94f, maxWidth * 0.96f); val wide = high / 1.5f; val step = with(density) { (wide * 0.62f).toPx() }
        fun go(to: Int, speed: Float = 0f) { scope.launch { resting = false; at.animateTo(to.coerceIn(0, games.lastIndex).toFloat(), spring(0.86f, 170f), speed); resting = true } }
        LaunchedEffect(jump.value) { jump.value?.let { go(it); jump.value = null } }
        Box(Modifier.fillMaxSize().draggable(rememberDraggableState { d -> scope.launch { val v = at.value; val over = v < 0 || v > games.lastIndex; at.snapTo((v - d / step * if (over) 0.3f else 1f).coerceIn(-0.4f, games.lastIndex + 0.4f)) } }, Orientation.Horizontal,
            onDragStarted = { resting = false }, onDragStopped = { v -> go((at.value - v / step * 0.16f).roundToInt(), -v / step) }), androidx.compose.ui.BiasAlignment(0f, 0.4f)) {
            val out by animateFloatAsState(if (resting) 1f else 0f, if (resting) spring(0.75f, 160f) else tween(160), label = "disc")
            val size = wide * 0.94f; val room = with(density) { (wide * Aside).toPx() }
            for (i in maxOf(0, middle - 3)..minOf(games.lastIndex, middle + 3)) key(games[i].id) {
                val g = games[i]
                // One shape for case and disc: they lean and move as one.
                Box(Modifier.zIndex(10f - abs(i - middle)).graphicsLayer {
                    val d = i - at.value; val n = d.coerceIn(-1f, 1f)
                    translationX = d * step + n * wide.toPx() * 0.34f - (1 - abs(n)) * out * room
                    rotationY = -n * 46f; cameraDistance = 9f * density.density
                    val s = 1f - 0.2f * abs(n); scaleX = s; scaleY = s
                    alpha = (3.2f - abs(d)).coerceIn(0f, 1f)
                }, Alignment.Center) {
                    if (i == middle) Disc(g.app, size, resting && Nav.discs && Nav.over == 0 && Nav.tab == Tab.Home, Modifier.graphicsLayer { translationX = out * wide.toPx() * Out; rotationZ = (1 - out) * -150f; alpha = if (out < 0.02f) 0f else 1f })
                    Case(g.app, g.name, Modifier.size(wide, high).tap(g.name) { if (i == middle) open(g) else go(i) }.drawWithContent {
                        drawContent(); drawRect(Color.Black.copy(alpha = (abs(i - at.value) * 0.22f).coerceIn(0f, 0.55f)))
                    })
                }
            }
        }
    }
}
