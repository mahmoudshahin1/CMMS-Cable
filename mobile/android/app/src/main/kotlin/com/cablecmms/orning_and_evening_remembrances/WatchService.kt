package com.cablecmms.orning_and_evening_remembrances

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.security.cert.CertificateFactory
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManagerFactory

/**
 * The phones have no internet, so Google's push cannot reach them. While someone is
 * signed in, this asks the factory server for their new notifications and shows them,
 * also with the app closed. The server ends it when the shift changes.
 */
class WatchService : Service() {
    companion object {
        /** While the app is on screen it shows its own pop-up. */
        @Volatile
        var appVisible = false

        @Volatile
        var running = false

        /** Starting and ending never cross each other. */
        private val lock = Any()

        const val EXTRA_ORDER = "cmms_work_order_id"
        const val EXTRA_NOTIFICATION = "cmms_notification_id"

        private const val PREFS = "cmms_watch"
        private const val ONGOING_CHANNEL = "cmms_watch"
        private const val ALERT_CHANNEL = "work_order_alerts"
        private const val ONGOING_ID = 41
        private const val EVERY_MS = 20_000L
        private const val LONGEST_SHIFT_MS = 25L * 60 * 60 * 1000

        fun start(context: Context, url: String, key: String, secret: String, arabic: Boolean, until: Long) {
            synchronized(lock) {
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                    .putString("url", url.trimEnd('/'))
                    .putString("key", key)
                    .putString("secret", secret)
                    .putBoolean("arabic", arabic)
                    .putLong("until", until)
                    .apply()
                ContextCompat.startForegroundService(context, Intent(context, WatchService::class.java))
            }
        }

        /** At sign-out: nothing of this person stays on a shared phone. */
        fun stop(context: Context) {
            synchronized(lock) {
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
                (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancelAll()
                context.stopService(Intent(context, WatchService::class.java))
            }
        }
    }

    private var thread: HandlerThread? = null
    private var handler: Handler? = null
    private var wake: PowerManager.WakeLock? = null
    private var lastStart = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStart = startId
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arabic = prefs.getBoolean("arabic", true)
        try {
            createChannels(arabic)
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(ONGOING_ID, ongoing(arabic), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(ONGOING_ID, ongoing(arabic))
            }
        } catch (e: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (prefs.getString("secret", null) == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (thread == null) {
            thread = HandlerThread("cmms-watch").also {
                it.start()
                handler = Handler(it.looper)
            }
            // Keeps asking with the screen off; never longer than a shift.
            wake = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "cmms:watch")
                .apply { setReferenceCounted(false) }
        }
        running = true
        val left = prefs.getLong("until", 0L) - System.currentTimeMillis()
        wake?.acquire(left.coerceIn(60_000L, LONGEST_SHIFT_MS))
        handler?.removeCallbacks(poll)
        handler?.post(poll)
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        handler?.removeCallbacksAndMessages(null)
        thread?.quitSafely()
        thread = null
        handler = null
        if (wake?.isHeld == true) wake?.release()
        super.onDestroy()
    }

    private val poll: Runnable = object : Runnable {
        override fun run() {
            try {
                ask()
            } catch (e: Exception) {
                // The server is out of reach for now; ask again.
            }
            handler?.postDelayed(this, EVERY_MS)
        }
    }

    private fun ask() {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val secret = prefs.getString("secret", null) ?: return
        // The shift is over, whether or not the server can be reached to say so.
        if (System.currentTimeMillis() >= prefs.getLong("until", 0L)) {
            end(secret)
            return
        }
        val url = prefs.getString("url", null) ?: return
        val key = prefs.getString("key", null) ?: return
        val connection = URL("$url/rest/v1/rpc/rpc_poll_notifications").openConnection() as HttpURLConnection
        val answer: JSONObject
        try {
            if (connection is HttpsURLConnection) trustFactory(connection)
            connection.requestMethod = "POST"
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            connection.doOutput = true
            connection.setRequestProperty("apikey", key)
            connection.setRequestProperty("Authorization", "Bearer $key")
            connection.setRequestProperty("Content-Type", "application/json")
            connection.outputStream.use { it.write(JSONObject().put("p_secret", secret).toString().toByteArray()) }
            if (connection.responseCode != 200) return
            answer = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
        } finally {
            connection.disconnect()
        }
        synchronized(lock) {
            // Signed out, or someone else in, while we were asking: this answer is not theirs.
            if (prefs.getString("secret", null) != secret) return
            if (!answer.optBoolean("ok")) {
                end(secret)
                return
            }
            val items = answer.optJSONArray("items") ?: return
            val shown = prefs.getStringSet("shown", emptySet()) ?: emptySet()
            val now = HashSet<String>()
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                val id = item.getString("id")
                now.add(id)
                if (!shown.contains(id) && !appVisible) show(item, prefs.getBoolean("arabic", true))
            }
            // Everything announced this shift, so nothing is announced as new twice.
            prefs.edit().putStringSet("shown", HashSet(shown).apply { addAll(now) }).apply()
        }
    }

    private fun end(secret: String) {
        synchronized(lock) {
            val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            // A newer sign-in has its own secret: leave it alone.
            if (prefs.getString("secret", null) != secret) return
            prefs.edit().clear().apply()
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancelAll()
            stopSelfResult(lastStart)
        }
    }

    private fun show(item: JSONObject, arabic: Boolean) {
        val id = item.getString("id")
        val heading = when (item.optString("kind")) {
            "new_order" -> if (arabic) "بلاغ جديد" else "New fault"
            "transferred" -> if (arabic) "بلاغ اتحوّل ليكم" else "Handed over to you"
            "done" -> if (arabic) "العطل خلص" else "Repair finished"
            "came_back" -> if (arabic) "العطل رجع" else "The fault is back"
            "flow_task" -> if (arabic) "مطلوب ردك" else "Your answer is needed"
            else -> if (arabic) "إشعار" else "Notification"
        }
        val open = Intent(this, MainActivity::class.java)
            // A flow's notice may be about something that is no order.
            .putExtra(EXTRA_ORDER, if (item.isNull("work_order_id")) "" else item.getString("work_order_id"))
            .putExtra(EXTRA_NOTIFICATION, id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(this, id.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(this, ALERT_CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_cmms)
            .setContentTitle("$heading · ${item.optString("title")}")
            .setContentText(item.optString("body"))
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .build()
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(id, 0, notification)
    }

    private fun ongoing(arabic: Boolean): Notification =
        NotificationCompat.Builder(this, ONGOING_CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_cmms)
            .setContentTitle(if (arabic) "متابعة البلاغات شغالة" else "Watching for new faults")
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()

    private fun createChannels(arabic: Boolean) {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(
            NotificationChannel(ONGOING_CHANNEL, if (arabic) "متابعة البلاغات" else "Watching", NotificationManager.IMPORTANCE_LOW)
        )
        manager.createNotificationChannel(
            NotificationChannel(ALERT_CHANNEL, "Work Order Alerts", NotificationManager.IMPORTANCE_HIGH)
        )
    }

    /** The factory's own certificate, when the app was built with one (see FactoryTrust). */
    private fun trustFactory(connection: HttpsURLConnection) {
        val certificate = try {
            assets.open("flutter_assets/assets/certs/factory_ca.pem").use {
                CertificateFactory.getInstance("X.509").generateCertificate(it)
            }
        } catch (e: Exception) {
            return
        }
        val store = KeyStore.getInstance(KeyStore.getDefaultType())
        store.load(null, null)
        store.setCertificateEntry("factory", certificate)
        val trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        trust.init(store)
        val context = SSLContext.getInstance("TLS")
        context.init(null, trust.trustManagers, null)
        connection.sslSocketFactory = context.socketFactory
    }
}
