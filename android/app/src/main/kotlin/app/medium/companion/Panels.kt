package app.medium.companion

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The soft panels everything stands on, as in the settings of the Mac and Windows editions. Rows sit 6 dp inside, so their corners follow the panel's. */
val PanelGround = Color.White.copy(alpha = 0.075f)
private val Outer = 24.dp; private val Inner = 18.dp

/** A row in a panel lights up as a whole while it is held; it does not shrink, or the panel would seem to break. */
@Composable fun Modifier.press(label: String? = null, act: () -> Unit): Modifier {
    var down by remember { mutableStateOf(false) }; val now by rememberUpdatedState(act); val feel = LocalHapticFeedback.current
    // Comes a moment late, so that nothing flickers under a finger that only scrolls.
    val lit = animateFloatAsState(if (down) 1f else 0f, if (down) tween(90, 50) else tween(220), label = "lit")
    return clip(RoundedCornerShape(Inner)).drawBehind { if (lit.value > 0f) drawRoundRect(Color.White.copy(0.1f * lit.value), cornerRadius = CornerRadius(Inner.toPx())) }
        .semantics(mergeDescendants = true) { role = Role.Button; if (label != null) contentDescription = label; onClick { now(); true } }
        .pointerInput(Unit) { detectTapGestures(onPress = { down = true; tryAwaitRelease(); down = false }, onTap = { feel.performHapticFeedback(HapticFeedbackType.ContextClick); now() }) }
}

@Composable fun Panel(title: String? = null, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) = Column(modifier.fillMaxWidth()) {
    if (title != null) Title(title)
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(Outer)).background(PanelGround).padding(6.dp), content = content)
}
/** The name above a panel, in line with what stands inside. */
@Composable fun Title(name: String) = Words(name, 17.sp, 600, modifier = Modifier.padding(start = 20.dp, bottom = 10.dp).semantics { heading() })
/** Text and buttons in a panel, where no row is. */
@Composable fun ColumnScope.Inside(content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxWidth().padding(14.dp, 12.dp), Arrangement.spacedBy(12.dp), content = content)
/** One of many rows that share a panel in a long list: only the first and the last one are round. */
fun Modifier.slab(first: Boolean, last: Boolean): Modifier { val a = if (first) Outer else 0.dp; val b = if (last) Outer else 0.dp; return fillMaxWidth().clip(RoundedCornerShape(a, a, b, b)).background(PanelGround).padding(start = 6.dp, end = 6.dp, top = if (first) 6.dp else 0.dp, bottom = if (last) 6.dp else 0.dp) }

/** One line of a panel: what it is, one sentence at most, and at the end a switch, a value or an arrow. All of them end at one line. */
@Composable fun Setting(icon: String?, title: String, text: String = "", value: String = "", on: Boolean? = null, end: String? = "chevron.right", act: () -> Unit) = Row(
    Modifier.press(title, act).semantics { if (on != null) stateDescription = if (on) t("On", "An") else t("Off", "Aus") else if (value.isNotEmpty()) stateDescription = value }.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 14.dp, vertical = 9.dp),
    Arrangement.spacedBy(15.dp), Alignment.CenterVertically) {
    if (icon != null) Icon(icon, 23.dp)
    Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) { Words(title, 16.sp, 500, lines = 2); if (text.isNotEmpty()) Words(text, 13.sp, color = Quiet, lines = 4, even = true) }
    if (on != null) Switch(on) else {
        if (value.isNotEmpty()) Words(value, 14.sp, color = Quiet, modifier = Modifier.widthIn(max = 130.dp), lines = 1)
        if (end != null) Icon(end, 15.dp, Quiet)
    }
}

/** A panel that is one button: a number, what it counts, and the disc of the game that has most of it, half inside as in a case. Two of them beside each other are equally high. */
@Composable fun RowScope.Tile(icon: String, value: String, title: String, app: Int?, act: () -> Unit) = Box(Modifier.weight(1f).fillMaxHeight().clip(RoundedCornerShape(Outer)).background(PanelGround)) {
    // Large letters need the room themselves.
    if (app != null && LocalDensity.current.fontScale < 1.2f) Disc(app, 100.dp, false, Modifier.align(Alignment.CenterEnd).offset(56.dp))
    Column(Modifier.padding(6.dp).press(title, act).semantics { stateDescription = value }.fillMaxSize().padding(14.dp, 12.dp)) {
        Icon(icon, 23.dp)
        Spacer(Modifier.height(20.dp))   // the same in both, so that the numbers stand on one line
        Words(value, 25.sp, 700, lines = 1)
        Words(title, 13.sp, color = Quiet, lines = 2, even = true)
    }
}

/** One of a few answers as equal fields; the chosen one is lit. In a panel they stand close; `apart`: without one, each on a ground of its own. */
@Composable fun <T> Pick(all: List<Pair<T, String>>, chosen: T?, columns: Int = all.size, apart: Boolean = false, pick: (T) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(if (apart) 8.dp else 0.dp)) {
    // The same weight for all of them: bolder words would need another line.
    for (row in all.chunked(columns)) Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(if (apart) 8.dp else 0.dp)) { for ((v, name) in row) {
        val on = animateFloatAsState(if (v == chosen) 1f else 0f, tween(140), label = "pick")
        Box(Modifier.weight(1f).fillMaxHeight().drawBehind { val a = if (apart) 0.08f + 0.2f * on.value else 0.18f * on.value; if (a > 0f) drawRoundRect(Color.White.copy(a), cornerRadius = CornerRadius(Inner.toPx())) }.press(name) { pick(v) }.semantics { selected = v == chosen }.heightIn(min = 50.dp).padding(horizontal = 6.dp, vertical = 7.dp), Alignment.Center) {
            Words(name, 14.5.sp, 600, if (v == chosen || chosen == null) Color.White else Quiet, center = true, lines = 2, even = true)
        }
    } }
}
/** How many of `n` answers fit beside each other: with large letters four words need two lines. */
@Composable fun beside(n: Int) = if (n > 3 && LocalDensity.current.fontScale > 1.15f) 2 else n

/** A sheet's two answers, equally wide. */
@Composable fun Answers(no: String, yes: String?, leave: () -> Unit, act: () -> Unit) = Row(Modifier.fillMaxWidth().padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    Second(no, modifier = Modifier.weight(1f), act = leave)
    if (yes != null) Bright(yes, Modifier.weight(1f), act)
}

/** An empty page: a sign, a sentence and what to do about it. */
@Composable fun Nothing(icon: String, title: String, text: String, action: String? = null, act: () -> Unit = {}) = Column(Modifier.fillMaxWidth().padding(horizontal = 40.dp).padding(top = 84.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
    Icon(icon, 52.dp, modifier = Modifier.sway())
    Words(title, 21.sp, 700, center = true, modifier = Modifier.padding(top = 10.dp), even = true)
    Words(text, 15.sp, color = Quiet, center = true, even = true)
    if (action != null) Box(Modifier.padding(top = 12.dp)) { Second(action, act = act) }
}
