package com.p2proom.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import java.util.concurrent.atomic.AtomicLong

/**
 * Isolated foreground service dedicated solely to MediaProjection screen sharing.
 *
 * Uses monotonically increasing tokens so a delayed onDestroy() from a previous
 * session can never cancel or fail a newly started screen-share request.
 */
class ScreenShareService : Service() {
    companion object {
        const val CHANNEL_ID = "p2p_room_screen_share_channel"
        const val NOTIFICATION_ID = 4092
        const val EXTRA_TOKEN = "startToken"

        private val tokenGen = AtomicLong(0L)

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        private var activeToken: Long = 0L

        @Volatile
        private var readyCallback: ((Boolean, String?) -> Unit)? = null

        fun nextToken(): Long = tokenGen.incrementAndGet()

        fun registerPending(token: Long, cb: ((Boolean, String?) -> Unit)?) {
            activeToken = token
            readyCallback = cb
        }

        fun clearPending(token: Long) {
            if (activeToken == token) {
                readyCallback = null
            }
        }

        private fun notifyReadyForToken(token: Long, ok: Boolean, error: String?) {
            if (token != 0L && token != activeToken) return
            val cb = readyCallback
            readyCallback = null
            cb?.invoke(ok, error)
        }
    }

    private var instanceToken: Long = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val token = intent?.getLongExtra(EXTRA_TOKEN, 0L) ?: 0L
        if (token != 0L) {
            instanceToken = token
        }
        try {
            createChannel()
            val title = intent?.getStringExtra("title") ?: "Sharing screen · P2P Room"
            val body = intent?.getStringExtra("body")
                ?: "Screen share active in your encrypted P2P call"

            val launchIntent = Intent(this, MainActivity::class.java).apply {
                this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                this,
                1,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setContentTitle(title)
                .setContentText(body)
                .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
                .setOngoing(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .setContentIntent(pendingIntent)
                .build()

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }

            isRunning = true
            notifyReadyForToken(instanceToken, true, null)
        } catch (t: Throwable) {
            if (instanceToken == activeToken || instanceToken == 0L) {
                isRunning = false
            }
            notifyReadyForToken(
                instanceToken,
                false,
                "${t.javaClass.simpleName}: ${t.message ?: "failed"}"
            )
            try {
                stopSelf()
            } catch (_: Throwable) {
            }
        }

        // Never auto-restart without a fresh MediaProjection consent token.
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (instanceToken == activeToken || activeToken == 0L) {
            isRunning = false
        }
        notifyReadyForToken(instanceToken, false, "Task removed")
        try {
            stopSelf()
        } catch (_: Throwable) {
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (instanceToken == activeToken || activeToken == 0L) {
            isRunning = false
        }
        notifyReadyForToken(instanceToken, false, "Service destroyed")
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {
        }
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "P2P Room Screen Share",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shown while you are sharing your screen in a P2P call."
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }
}
