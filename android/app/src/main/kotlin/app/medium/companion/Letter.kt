package app.medium.companion

import android.content.Context
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** How Medium is made and why, in its developer's words: once by itself, then in the settings. The same words stand in the Mac's LetterView.swift and in windows/Medium/UI/Letter.cs. */
@Composable fun LetterSheet(close: () -> Unit) {
    fun done() { App.now.getSharedPreferences("medium", Context.MODE_PRIVATE).edit().putBoolean("letter", true).apply(); close() }
    val room = LocalConfiguration.current.screenHeightDp.dp
    Sheet(::done) {
        Column(Modifier.weight(1f, false).heightIn(max = room - 190.dp).verticalScroll(rememberScrollState()), Arrangement.spacedBy(20.dp)) {
            Words(t("What you should know about Medium", "Das solltest du über Medium wissen"), 23.sp, 700, modifier = Modifier.semantics { heading() }, even = true)
            Part("sparkles", t("Made with AI", "Mit KI gemacht"),
                t("I couldn’t have written all this code on my own. Claude, an AI by Anthropic, writes it. I bring the ideas, test what comes out and decide what ends up in Medium.", "Allein hätte ich diesen ganzen Code nicht schreiben können. Das macht Claude, eine KI von Anthropic. Von mir kommen die Ideen, ich teste, was dabei entsteht, und entscheide, was in Medium landet."))
            Part("person", t("If that’s not for you", "Wenn das nichts für dich ist"),
                t("People see AI differently, and that’s okay. If you don’t want to use AI-written code, you’re welcome not to use Medium. I just want you to know before you start.", "Über KI denkt jeder anders, und das ist in Ordnung. Wenn du keinen Code von einer KI nutzen möchtest, musst du Medium nicht verwenden. Mir ist nur wichtig, dass du es vorher weißt."))
            Part("hammer", t("Still a hobby", "Noch immer ein Hobby"),
                t("Most games I wanted to play only ran on Windows. That’s how it started. Medium is free and still a beta, and every bit of feedback makes it better.", "Die meisten Spiele, die ich spielen wollte, liefen nur auf Windows. So fing es an. Medium ist kostenlos und noch eine Beta, und jedes Feedback macht es besser."))
            Part("heart", t("Thank you", "Danke"),
                t("To everyone behind Wine, DXMT, DXVK, FEX and the many other open projects inside Medium.", "An alle hinter Wine, DXMT, DXVK, FEX und den vielen anderen offenen Projekten, die in Medium stecken.")) {
                Second(t("The People Behind It", "Die Menschen dahinter")) { done(); Nav.licences = true }
            }
            Words(t("From the developer of Medium", "Vom Entwickler von Medium") + "\n" + t("The code is public on GitHub. Medium is not affiliated with or endorsed by Anthropic.", "Der Code ist öffentlich auf GitHub. Medium gehört nicht zu Anthropic und wird nicht von Anthropic unterstützt."), 13.sp, color = Quiet)
        }
        Main(t("Continue", "Weiter"), null, Modifier.fillMaxWidth()) { done() }
    }
}

@Composable private fun Part(icon: String, title: String, vararg words: String, more: (@Composable () -> Unit)? = null) = Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
    Icon(icon, 25.dp)
    Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { Words(title, 17.sp, 700, modifier = Modifier.semantics { heading() }); for (w in words) Words(w, 14.5.sp, color = Quiet); if (more != null) Box(Modifier.padding(top = 4.dp)) { more() } }
}
