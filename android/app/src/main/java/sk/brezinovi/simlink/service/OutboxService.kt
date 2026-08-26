package sk.brezinovi.simlink.service

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.FirebaseMessaging
import sk.brezinovi.simlink.MainActivity
import sk.brezinovi.simlink.R
import sk.brezinovi.simlink.data.TokenStore
import sk.brezinovi.simlink.net.ApiClient
import sk.brezinovi.simlink.sms.SimReporter
import sk.brezinovi.simlink.sms.SmsReader
import sk.brezinovi.simlink.sms.SmsSender
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import android.app.PendingIntent

/**
 * Foreground service that sends queued outbound SMS. Delivery is push-driven:
 * the server sends a content-free FCM "wake" ping (handled by SimMessagingService)
 * which triggers an immediate, non-blocking outbox pull. A slow fallback tick
 * catches anything a dropped/delayed push missed and doubles as the "phone is
 * online" check-in. The tick is an AlarmManager allow-while-idle alarm, not a
 * coroutine timer: with the screen off Android puts the CPU into Doze, where
 * plain timers never fire and the network is cut — the alarm wakes the CPU and
 * grants a short network window even then. No long-lived connections.
 */
class OutboxService : Service() {

    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    private val sender by lazy { SmsSender(this) }
    private val api by lazy { ApiClient(this) }
    private var started = false

    override fun onCreate() {
        super.onCreate()
        startForegroundCompat()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!TokenStore.hasToken(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!started) {
            started = true
            scope.launch { runCatching { SimReporter.report(this@OutboxService) } }
            registerFcmToken()
        }
        // Every start (FCM wake, fallback tick, activity resume, sticky restart)
        // pulls once and re-arms the fallback tick.
        scope.launch { pullAndSend() }
        scheduleTick()
        return START_STICKY
    }

    private fun scheduleTick() {
        // Same PendingIntent => replaces the previous tick.
        getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + FALLBACK_INTERVAL_MS,
            tickIntent()
        )
    }

    private fun tickIntent(): PendingIntent = PendingIntent.getForegroundService(
        this, 0,
        Intent(this, OutboxService::class.java).setAction(ACTION_PULL_NOW),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    private fun pullAndSend() {
        try {
            api.pollOutbox().forEach { sender.send(it) }
        } catch (_: Exception) {
            // Best-effort; the next FCM wake or fallback tick retries.
        }
        pullAndAnswerReads()
    }

    // Answer any pending read-requests by reading the device's SMS provider and
    // uploading the rows. A failed read (e.g. READ_SMS not granted) is reported
    // back so the agent gets a clear error instead of polling forever.
    private fun pullAndAnswerReads() {
        val requests = try {
            api.pollReadRequests()
        } catch (_: Exception) {
            return
        }
        requests.forEach { req ->
            try {
                api.reportReadResults(req.id, SmsReader.read(this, req))
            } catch (_: SecurityException) {
                api.reportReadResults(
                    req.id, emptyList(),
                    error = "READ_SMS permission not granted on the phone. Open SimLink and allow SMS access."
                )
            } catch (e: Exception) {
                api.reportReadResults(req.id, emptyList(), error = e.message ?: "read failed")
            }
        }
    }

    private fun registerFcmToken() {
        FirebaseMessaging.getInstance().token.addOnSuccessListener { token ->
            scope.launch { runCatching { api.registerFcmToken(token) } }
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startForegroundCompat() {
        createChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    getString(R.string.relay_channel_name),
                    NotificationManager.IMPORTANCE_LOW
                )
            )
        }
    }

    private fun buildNotification(): Notification {
        val openApp = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(getString(R.string.relay_notification_title))
            .setContentText(getString(R.string.relay_notification_text))
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setOngoing(true)
            .setContentIntent(openApp)
            .build()
    }

    companion object {
        const val NOTIF_ID = 1
        const val CHANNEL_ID = "sms_relay"
        const val ACTION_PULL_NOW = "sk.brezinovi.simlink.PULL_NOW"
        // Inexact and Doze-throttled (>= ~9 min in deep sleep); the server's
        // online window (Device::ONLINE_WINDOW) is sized for that.
        private const val FALLBACK_INTERVAL_MS = 5 * 60_000L

        fun start(context: Context) {
            if (!TokenStore.hasToken(context)) return
            ContextCompat.startForegroundService(
                context, Intent(context, OutboxService::class.java)
            )
        }

        // Called from the FCM wake to pull queued outbound SMS immediately.
        fun pullNow(context: Context) {
            if (!TokenStore.hasToken(context)) return
            ContextCompat.startForegroundService(
                context,
                Intent(context, OutboxService::class.java).setAction(ACTION_PULL_NOW)
            )
        }
    }
}
