package app.medium.companion

import android.content.Context
import androidx.compose.runtime.*
import io.sentry.Sentry
import io.sentry.SentryEvent
import io.sentry.SentryOptions
import io.sentry.android.core.SentryAndroid
import io.sentry.protocol.SentryStackTrace

/**
 * Reports about crashes of Medium itself, sent to Sentry (stored in the EU). Off until the user says yes.
 * The same rules stand in windows/Medium/Core/Reports.cs and launcher's CrashReports.swift: change all three together.
 */
object Reports {
    // Not a secret: it only lets somebody send reports, not read them.
    private const val Address = "https://67a6e6dd5ac18666c6ebf81ad6ccd52f@o4512669631578112.ingest.de.sentry.io/4512669642522704"
    private val p get() = App.now.getSharedPreferences("medium", Context.MODE_PRIVATE)
    var on by mutableStateOf(false); private set
    var ask by mutableStateOf(false); private set

    /** Copies for development neither ask nor send. */
    private val real get() = !App.now.packageName.endsWith(".dev")

    fun load() { on = p.getBoolean("reports", false); ask = real && !p.contains("reports"); follow() }
    fun answer(yes: Boolean) { on = yes; ask = false; p.edit().putBoolean("reports", yes).apply(); follow() }

    private fun follow() {
        if (!on || !real) { if (Sentry.isEnabled()) Sentry.close(); return }
        if (!Sentry.isEnabled()) SentryAndroid.init(App.now) { o ->
            o.dsn = Address; o.environment = "production"; o.release = "medium-android@" + Update.version
            o.proguardUuid = java.util.UUID.nameUUIDFromBytes("medium-android@${Update.version}".toByteArray()).toString()   // see ci/sentry-symbols.sh
            o.isSendDefaultPii = false; o.maxBreadcrumbs = 0; o.isEnableAutoSessionTracking = false; o.isSendClientReports = false
            o.isAnrEnabled = false; o.isAttachScreenshot = false; o.isAttachViewHierarchy = false; o.isCollectAdditionalContext = false
            o.isEnableUserInteractionBreadcrumbs = false; o.isEnableUserInteractionTracing = false; o.tracesSampleRate = null
            o.beforeSend = SentryOptions.BeforeSendCallback { e, _ -> strip(e) }
        }
    }

    /** Only what names the place in the code, the version and the system stays. Whatever cannot be cleaned is not sent. */
    fun strip(e: SentryEvent): SentryEvent? = runCatching {
        e.user = null; e.serverName = null; e.request = null; e.breadcrumbs = null; e.message = null; e.transaction = null; e.extras = null; e.tags = null
        val os = e.contexts.operatingSystem; val device = e.contexts.device
        for (k in e.contexts.keys().toList()) e.contexts.remove(k)
        if (os != null) e.contexts.setOperatingSystem(os)
        if (device != null) e.contexts.setDevice(io.sentry.protocol.Device().apply { model = device.model; manufacturer = device.manufacturer; archs = device.archs })
        for (x in e.exceptions.orEmpty()) { x.value = clean(x.value); x.mechanism?.data = null; strip(x.stacktrace) }
        for (t in e.threads.orEmpty()) strip(t.stacktrace)
        e
    }.getOrNull()
    private fun strip(s: SentryStackTrace?) { for (f in s?.frames.orEmpty()) { f.absPath = null; f.vars = null } }

    /** A message without what could name somebody or their games: quotes, paths, links, addresses, long numbers. */
    fun clean(text: String?): String? = text?.let { rules.fold(it) { t, (from, to) -> from.replace(t, to) }.take(300) }
    private val rules = listOf(
        Regex("""[A-Za-z][A-Za-z0-9+.\-]*://\S+""") to "<link>",
        Regex("""[^\s@]+@[^\s@]+\.[^\s@]+""") to "<address>",
        // From the first quotation mark of a line to its last: a name may hold one itself.
        Regex("""(?<!\w)['"„“”‘‚«»`].*['"“”’‘»«`](?!\w)""") to "<text>",
        // Names hold spaces, so nobody knows where a path ends: the rest of the line goes.
        Regex("""(?<!\w)([A-Za-z]:[\\/]|\\\\|~?/(?=\S)).*""") to "<path>",
        Regex("""(?<![0-9A-Fa-fxX])\d{5,}""") to "<number>")
}
