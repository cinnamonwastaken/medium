package app.medium.companion

import android.content.Intent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

/**
 * May Medium send reports? The two answers for everything first, then each kind by itself, then what a report looks like at the developer's.
 * The same order and words stand in launcher's CrashReportViews.swift and windows/Medium/UI/UpdateViews.cs. What it says, what `Reports` lets through and PRIVACY.md have to stay the same.
 */
@Composable fun ReportSheet(changes: Boolean = false, close: () -> Unit) {
    val before = remember { if (changes) Reports.said.kinds else emptySet() }
    var chosen by remember { mutableStateOf(before) }; var shows by remember { mutableStateOf(false) }
    fun answer(kinds: Set<Reports.Kind>) { Reports.choose(kinds); close() }
    Sheet({ if (!changes) Reports.leave(); close() }) {
        val room = LocalConfiguration.current.screenHeightDp.dp
        Column(Modifier.weight(1f, false).heightIn(max = room - 150.dp).verticalScroll(rememberScrollState()), Arrangement.spacedBy(16.dp)) {
            LinkPicture(50.dp)
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Words(t("May Medium send\nerror reports?", "Darf Medium\nFehlerberichte senden?"), 25.sp, 700, center = true, modifier = Modifier.semantics { heading() })
                Words(t("They help the developer fix what breaks.\nNothing is sent without your consent.", "Sie helfen dem Entwickler, Fehler zu beheben.\nOhne deine Einwilligung wird nichts gesendet."), 14.sp, color = Quiet, center = true)
            }
            // Yes is the white one (owner's wish); no is as large, beside it, and just as quick.
            Row(Modifier.fillMaxWidth().padding(top = 2.dp), Arrangement.spacedBy(12.dp)) {
                Bright(t("Allow All", "Alles erlauben"), modifier = Modifier.weight(1f)) { answer(Reports.Kind.entries.toSet()) }
                Second(t("Don’t Allow", "Nicht erlauben"), modifier = Modifier.weight(1f)) { answer(emptySet()) }
            }
            Words(t("Allow All includes recordings of Medium’s pages\nwith all texts and pictures covered, never a game.", "Alles erlauben umfasst Aufnahmen von Mediums Seiten\nmit verdeckten Texten und Bildern, nie ein Spiel."), 13.sp, color = Quiet, center = true, modifier = Modifier.fillMaxWidth())
            Words(t("Or choose yourself", "Oder wähle selbst"), 17.sp, 600, modifier = Modifier.padding(top = 8.dp).semantics { heading() })
            for (g in Reports.Group.entries) Row(Modifier.fillMaxWidth().tap(g.title()) { chosen = g.turned(chosen) }.semantics { stateDescription = if (g.isOn(chosen)) t("On", "An") else t("Off", "Aus") }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { Words(g.title(), 15.sp, 600); Words(g.text(), 13.sp, color = Quiet) }
                Switch(g.isOn(chosen))
            }
            Column(Modifier.padding(top = 8.dp), Arrangement.spacedBy(12.dp)) {
                Fact("lock.fill", t("Never your name, account, passwords or files. A random number shows which reports belong together.", "Nie dein Name, Konto, Passwörter oder Dateien. Eine zufällige Nummer zeigt, welche Berichte zusammengehören."))
                Fact("globe", t("Kept at Sentry in the EU for 90 days at most. The title (the error or your words) also goes to a private channel at Discord in the USA and stays until deleted. Only the developer reads them.", "Liegt bei Sentry in der EU, höchstens 90 Tage. Die Überschrift (der Fehler oder deine Worte) geht auch in einen privaten Kanal bei Discord in den USA und bleibt dort, bis sie gelöscht wird. Nur der Entwickler liest mit."))
                Fact("arrow.counterclockwise", t("You can change it in Settings at any time.", "Du kannst es jederzeit in den Einstellungen ändern."))
            }
            Second(if (shows) t("Hide the example", "Beispiel ausblenden") else t("What a report looks like", "So sieht ein Bericht aus"), modifier = Modifier.fillMaxWidth()) { shows = !shows }
            if (shows) {
                Words(t("This is all the developer receives, here from your phone. Only what happened is made up.", "Das ist alles, was beim Entwickler ankommt, hier von deinem Handy. Nur was passiert ist, ist ausgedacht."), 13.sp, color = Quiet)
                val d by produceState<Draft?>(null, chosen) { value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { Reports.example(chosen) } }
                d?.let { Lines(it) }
                Words(t("For technical reasons, Sentry sees your IP address while sending. It is not in the report.", "Beim Senden sieht Sentry technisch bedingt deine IP-Adresse. Sie steht nicht im Bericht."), 13.sp, color = Quiet)
                Words(t("Privacy at Sentry", "Datenschutz bei Sentry"), 14.sp, 600, modifier = Modifier.tap { runCatching { App.now.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://sentry.io/privacy/")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }.padding(vertical = 6.dp))
            }
        }
        // Stays in sight, and only once something was chosen by hand.
        if (chosen != before) Main(if (chosen.isEmpty()) t("Save", "Sichern") else t("Allow Selection", "Auswahl erlauben"), null, Modifier.fillMaxWidth()) { answer(chosen) }
    }
}

/** A report as the developer gets it: a title and what belongs to it. */
@Composable fun Lines(d: Draft) = Column(Modifier.fillMaxWidth().clip(androidx.compose.foundation.shape.RoundedCornerShape(18.dp)).background(Color.Black.copy(0.28f)).padding(16.dp), Arrangement.spacedBy(9.dp)) {
    val all = d.lines()
    Words(all.first().second, 15.sp, 600, modifier = Modifier.padding(bottom = 2.dp))
    for ((name, text) in all.drop(1)) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Words(name, 12.5.sp, color = Quiet, modifier = Modifier.width(108.dp)); Words(text, 12.5.sp, modifier = Modifier.weight(1f)) }
}

/** Right after something went wrong: one report, with everything that is in it. Goes out only with the press. */
@Composable fun OfferSheet(d: Draft, close: () -> Unit) = Sheet(close) {
    val room = LocalConfiguration.current.screenHeightDp.dp
    Column(Modifier.weight(1f, false).heightIn(max = room - 170.dp).verticalScroll(rememberScrollState()), Arrangement.spacedBy(12.dp)) {
        Words(t("Send a report about it?", "Einen Bericht darüber senden?"), 22.sp, 700)
        Words(t("It goes to Medium’s developer and is stored by Sentry in the EU for 90 days at most. Its title also goes to the developer’s private channel at Discord (USA). This is all of it:", "Er geht an den Entwickler von Medium und liegt bei Sentry in der EU, höchstens 90 Tage. Die Überschrift geht auch in den privaten Kanal des Entwicklers bei Discord (USA). Das ist der ganze Inhalt:"), 14.sp, color = Quiet)
        Lines(d)
        Words(t("Don’t ask again", "Nicht mehr fragen"), 14.sp, 600, modifier = Modifier.tap { Reports.offers(false); close() }.padding(vertical = 6.dp))
    }
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Second(t("Don’t Send", "Nicht senden"), modifier = Modifier.weight(1f)) { close() }
        Second(t("Send", "Senden"), modifier = Modifier.weight(1f)) { Reports.send(d, true); close() }
    }
}

/** The user says what is wrong. Goes out with the press, whatever else is switched off. */
@Composable fun ProblemSheet(game: Pair<String, Int?>? = null, log: () -> List<String> = { emptyList() }, close: () -> Unit) {
    var about by remember { mutableStateOf<String?>(null) }; var words by remember { mutableStateOf("") }; var sent by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope()
    val room = LocalConfiguration.current.screenHeightDp.dp
    if (sent) LaunchedEffect(Unit) { kotlinx.coroutines.delay(1800); close() }
    Sheet(close) {
        if (sent) { Words(if (Reports.opinion(about)) t("Thank you for your feedback.", "Danke für dein Feedback.") else t("Thank you, your report is on its way.", "Danke, dein Bericht ist unterwegs."), 20.sp, 600, center = true, modifier = Modifier.fillMaxWidth().padding(vertical = 40.dp)); return@Sheet }
        Column(Modifier.weight(1f, false).heightIn(max = room - 190.dp).verticalScroll(rememberScrollState()), Arrangement.spacedBy(14.dp)) {
            Words(t("Feedback and problems", "Feedback und Probleme"), 23.sp, 700, modifier = Modifier.semantics { heading() })
            Words(t("Medium is still a beta. Tell me what’s missing, what you like or what doesn’t work. I’ll look at it as soon as I can.", "Medium ist noch eine Beta. Sag mir, was fehlt, was dir gefällt oder was nicht klappt. Ich sehe es mir so bald wie möglich an."), 14.sp, color = Quiet)
            for ((key, name) in listOf("Idea" to t("I have an idea", "Ich habe eine Idee"), "Likes something" to t("I like something", "Mir gefällt etwas"), "Looks wrong" to t("Something looks wrong", "Etwas sieht falsch aus"), "Engine" to t("A game doesn’t run properly", "Ein Spiel läuft nicht richtig"), "Hangs or crashes" to t("Medium hangs or crashes", "Medium hängt oder stürzt ab"),
                "Controls" to t("The controls don’t work", "Die Steuerung klappt nicht"), "" to t("Something else", "Etwas anderes")))
                Row(Modifier.fillMaxWidth().tap(name) { about = key }.padding(vertical = 5.dp).semantics { stateDescription = if (about == key) t("Chosen", "Gewählt") else "" }, Arrangement.SpaceBetween, Alignment.CenterVertically) {
                    Words(name, 16.sp, 600, Color.White.copy(if (about == null || about == key) 1f else 0.55f)); if (about == key) Icon("checkmark", 18.dp)
                }
            androidx.compose.foundation.text.BasicTextField(words, { words = it.take(1000) }, Modifier.fillMaxWidth().heightIn(min = 96.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(20.dp)).background(Soft).padding(18.dp, 15.dp), textStyle = type(16.sp),
                cursorBrush = androidx.compose.ui.graphics.SolidColor(Color.White), decorationBox = { f -> Box { if (words.isEmpty()) Words(when (about) { "Idea" -> t("What would you like?", "Was wünschst du dir?"); "Likes something" -> t("What do you like?", "Was gefällt dir?"); else -> t("What happened? (optional)", "Was ist passiert? (freiwillig)") }, 16.sp, color = Quiet); f() } })
            Words(if (Reports.opinion(about)) t("Included: only your words, Medium’s version and the version of Android.\nThe report is stored at Sentry (EU), its title with your words also at Discord (USA).\nPlease write no names or passwords.", "Mit dabei: nur deine Worte, Mediums Version und die von Android.\nDer Bericht liegt bei Sentry (EU), seine Überschrift mit deinen Worten auch bei Discord (USA).\nSchreib bitte keine Namen oder Passwörter dazu.") else t((if (game?.second != null) "Included: which game, its error lines, which phone," else if (game != null) "Included: the game’s error lines, which phone," else "Included: which phone,") + " its graphics chip, power and heat, Medium’s version, last steps and settings.\nThe report is stored at Sentry (EU), its title with your words also at Discord (USA).\nPlease write no names or passwords.", (if (game?.second != null) "Mit dabei: welches Spiel, seine Fehlerzeilen, welches Handy," else if (game != null) "Mit dabei: die Fehlerzeilen des Spiels, welches Handy," else "Mit dabei: welches Handy,") + " sein Grafikchip, Strom und Wärme, Mediums Version, letzte Schritte und Einstellungen.\nDer Bericht liegt bei Sentry (EU), seine Überschrift mit deinen Worten auch bei Discord (USA).\nSchreib bitte keine Namen oder Passwörter dazu."), 13.sp, color = Quiet)
        }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Second(t("Cancel", "Abbrechen"), modifier = Modifier.weight(1f)) { close() }
            about?.takeUnless { Reports.opinion(it) && words.isBlank() }?.let { a -> Main(if (Reports.opinion(a)) t("Send", "Senden") else t("Send Report", "Bericht senden"), null, Modifier.weight(1f)) { sent = true; scope.launch(kotlinx.coroutines.Dispatchers.IO) { Reports.send(Reports.byHand(a, words, game, log()), true) } } }
        }
    }
}

@Composable private fun Fact(icon: String, text: String) = Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) { Icon(icon, 18.dp, modifier = Modifier.padding(top = 1.dp)); Words(text, 13.5.sp, color = Quiet, modifier = Modifier.weight(1f)) }

/** A switch in white, as in the Mac edition. The row around it takes the touch. */
@Composable fun Switch(on: Boolean) {
    val k by animateFloatAsState(if (on) 1f else 0f, spring(1f, 700f), label = "switch")
    Canvas(Modifier.size(46.dp, 28.dp)) {
        drawRoundRect(Color.White.copy(0.16f + 0.79f * k), cornerRadius = CornerRadius(size.height / 2))
        val r = size.height / 2 - 3.5.dp.toPx(); val from = size.height / 2
        drawCircle(androidx.compose.ui.graphics.lerp(Color.White, Color(0xFF14161B), k), r, Offset(from + (size.width - size.height) * k, size.height / 2))
    }
}

/** Sentry and Medium in white, and six dots between them that turn like a loading sign: two times round, then they rest. */
@Composable private fun LinkPicture(size: Dp) = Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = t("From Medium to Sentry", "Von Medium zu Sentry") }, Arrangement.spacedBy(size * 0.55f, Alignment.CenterHorizontally)) {
    // Comes over from Medium once and stays.
    val way = remember { Animatable(if (still) 1f else 0f) }
    LaunchedEffect(Unit) { if (!still) { kotlinx.coroutines.delay(450); way.animateTo(1f, spring(0.75f, 120f)) } }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) { Box(Modifier.size(size), Alignment.Center) { Icon("mark.medium", size * 0.86f) }; Words("Medium", 14.sp, 600) }
    Box(Modifier.size(size).graphicsLayer { translationX = (way.value - 1) * size.toPx() * 0.4f; alpha = 0.8f * way.value.coerceIn(0f, 1f) }, Alignment.Center) { Icon("arrow.right", size * 0.6f) }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) { Icon("mark.sentry", size); Words("Sentry", 14.sp, 600) }
}
