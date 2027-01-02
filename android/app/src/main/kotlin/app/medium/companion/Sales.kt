package app.medium.companion

import android.Manifest
import android.app.Application
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

class App : Application() {
    override fun onCreate() {
        super.onCreate(); now = this
        // Windows games run in a process of their own; the rest of the app is not needed there.
        if (getProcessName().endsWith(":windows")) { Reports.load(); return }
        Reports.load(); Shelf.load(); Here.load(); Collections.load(); Link.load(); Me.load(); Marks.load(); Seen.load(); AlmostDone.begin()
        Thread { Art.tidy(); Here.tidy() }.start()
    }
    companion object { lateinit var now: App; private set }
}

/** Looks twice a day whether a game of the wish list costs less, and says so once per discount. */
class Sales : JobService() {
    private var work: Job? = null
    override fun onStartJob(p: JobParameters): Boolean {
        work = CoroutineScope(Dispatchers.IO).launch {
            val found = Steam.items(Keep.wishes())
            if (found != null) {
                val now = found.filter { (it.price?.off ?: 0) > 0 }
                for (i in fresh(now, Keep.told).take(6)) tell(i)
                Keep.told = kept(found, Keep.told)
            }
            refunds()
            jobFinished(p, found == null)
        }
        return true
    }
    override fun onStopJob(p: JobParameters): Boolean { work?.cancel(); return true }

    /** Once per game, when the usual refund time runs out. Only with the yes given for messages. */
    private suspend fun refunds() {
        if (Shelf.mini || android.os.Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val now = System.currentTimeMillis() / 1000
        val near = Me.games.mapNotNull { g -> val app = g.app ?: return@mapNotNull null
            if ("$app" in Keep.warned) null else Refund.left(Seen.all[app] ?: 0, maxOf(g.min, Here.games.firstOrNull { it.app == app }?.min ?: 0), now)?.takeIf { it.soon }?.let { app to (g.name to it) } }
        if (near.isEmpty()) return
        val known = Steam.items(near.map { it.first })?.associateBy { it.app } ?: return
        val m = getSystemService(NotificationManager::class.java)
        m.createNotificationChannel(NotificationChannel("refund", t("Refund reminders", "Erinnerungen ans Zurückgeben"), NotificationManager.IMPORTANCE_DEFAULT))
        for ((app, what) in near) {
            if (known[app]?.free != false) continue
            val (name, left) = what; val line = RefundWords.line(left)
            val open = PendingIntent.getActivity(this, app, Intent(this, MainActivity::class.java).setData(Uri.parse("medium://game/$app")), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            m.notify("refund", app, Notification.Builder(this, "refund").setSmallIcon(R.drawable.ic_small).setContentTitle(name).setContentText(line).setStyle(Notification.BigTextStyle().bigText(line)).setContentIntent(open).setAutoCancel(true).build())
            Keep.warned = Keep.warned + "$app"
        }
    }

    private fun tell(i: Item) {
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED && android.os.Build.VERSION.SDK_INT >= 33) return
        val m = getSystemService(NotificationManager::class.java)
        m.createNotificationChannel(NotificationChannel("sales", t("Wishlist sales", "Angebote der Wunschliste"), NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(this, i.app, Intent(this, MainActivity::class.java).setData(Uri.parse("medium://game/${i.app}")), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        m.notify(i.app, Notification.Builder(this, "sales").setSmallIcon(R.drawable.ic_small).setContentTitle(i.name)
            .setContentText(t("${i.price!!.off} % off: ${i.price.now} instead of ${i.price.before}", "${i.price.off} % günstiger: ${i.price.now} statt ${i.price.before}")).setContentIntent(open).setAutoCancel(true).build())
    }

    companion object {
        private fun mark(i: Item) = "${i.app}:${i.price?.off}"
        /** What was told stays noted for wishes Steam said nothing about this time, or they would be told twice. */
        fun kept(found: List<Item>, told: Set<String>): Set<String> { val asked = found.map { "${it.app}" }.toSet(); return found.filter { (it.price?.off ?: 0) > 0 }.map(::mark).toSet() + told.filter { it.substringBefore(':') !in asked } }
        fun fresh(now: List<Item>, told: Set<String>) = now.filter { mark(it) !in told }.sortedByDescending { it.price?.off }
        fun plan(on: Boolean) {
            Keep.tellSales = on
            val s = App.now.getSystemService(JobScheduler::class.java)
            if (on) s.schedule(JobInfo.Builder(1, ComponentName(App.now, Sales::class.java)).setPeriodic(12L * 3600_000).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true).build()) else s.cancel(1)
        }
    }
}
