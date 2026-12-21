package com.p2proom.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class P2pForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "p2p_room_active_channel"
        const val NOTIFICATION_ID = 4091
        const val ACTION_TOGGLE_MUTE = "com.p2proom.app.ACTION_TOGGLE_MUTE"
        const val ACTION_END_CALL = "com.p2proom.app.ACTION_END_CALL"
        const val ACTION_UPDATE_STATE = "com.p2proom.app.ACTION_UPDATE_STATE"

        @Volatile
        var actionHandler: ((String) -> Unit)? = null

        @Volatile
        var lastTitle: String = "P2P Room Active"

        @Volatile
        var lastBody: String = "Connected for chat, calls & file transfer"

        @Volatile
        var lastInCall: Boolean = false

        @Volatile
        var lastMicMuted: Boolean = false

        @Volatile
        var lastLocationSharing: Boolean = false
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == ACTION_TOGGLE_MUTE) {
            if (!lastInCall) {
                return START_NOT_STICKY
            }
            val handler = actionHandler
            if (handler != null) {
                lastMicMuted = !lastMicMuted
                handler.invoke("toggleMute")
            }
            postNotification(lastTitle, lastBody, lastInCall, lastMicMuted, lastLocationSharing)
            return START_NOT_STICKY
        }
        if (action == ACTION_END_CALL) {
            lastInCall = false
            lastMicMuted = false
            actionHandler?.invoke("endCall")
            postNotification(
                lastTitle,
                "Connected for chat, calls & file transfer",
                inCall = false,
                micMuted = false,
                locationSharing = lastLocationSharing
            )
            return START_NOT_STICKY
        }

        val title = intent?.getStringExtra("title") ?: lastTitle
        val body = intent?.getStringExtra("body") ?: lastBody
        val inCall = if (intent?.hasExtra("inCall") == true) {
            intent.getBooleanExtra("inCall", false)
        } else {
            lastInCall
        }
        val micMuted = if (intent?.hasExtra("micMuted") == true) {
            intent.getBooleanExtra("micMuted", false)
        } else {
            lastMicMuted
        }
        val locationSharing = if (intent?.hasExtra("locationSharing") == true) {
            intent.getBooleanExtra("locationSharing", false)
        } else {
            lastLocationSharing
        }

        lastTitle = title
        lastBody = body
        lastInCall = inCall
        lastMicMuted = micMuted
        lastLocationSharing = locationSharing

        postNotification(title, body, inCall, micMuted, locationSharing)
        return START_NOT_STICKY
    }

    private fun postNotification(
        title: String,
        body: String,
        inCall: Boolean,
        micMuted: Boolean,
        locationSharing: Boolean
    ) {
        try {
            createChannel()

            val launchIntent = Intent(this, MainActivity::class.java).apply {
                this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val builder = NotificationCompat.Builder(this, CHANNEL_ID)
                .setContentTitle(title)
                .setContentText(body)
                .setSmallIcon(
                    if (inCall) android.R.drawable.stat_sys_phone_call
                    else android.R.drawable.stat_sys_data_bluetooth
                )
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setCategory(
                    if (inCall) NotificationCompat.CATEGORY_CALL
                    else NotificationCompat.CATEGORY_SERVICE
                )
                .setPriority(
                    if (inCall) NotificationCompat.PRIORITY_DEFAULT
                    else NotificationCompat.PRIORITY_LOW
                )
                .setContentIntent(pendingIntent)

            if (inCall) {
                val muteIntent = Intent(this, P2pForegroundService::class.java).apply {
                    this.action = ACTION_TOGGLE_MUTE
                }
                val mutePi = PendingIntent.getService(
                    this,
                    101,
                    muteIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                builder.addAction(
                    if (micMuted) android.R.drawable.ic_btn_speak_now
                    else android.R.drawable.ic_lock_silent_mode,
                    if (micMuted) "Unmute" else "Mute",
                    mutePi
                )

                val endIntent = Intent(this, P2pForegroundService::class.java).apply {
                    this.action = ACTION_END_CALL
                }
                val endPi = PendingIntent.getService(
                    this,
                    102,
                    endIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                builder.addAction(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Hang Up",
                    endPi
                )
            }

            val notification: Notification = builder.build()

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                var baseType = ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val hasMic = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECORD_AUDIO
                    ) == PackageManager.PERMISSION_GRANTED
                    val hasLoc = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.ACCESS_FINE_LOCATION
                    ) == PackageManager.PERMISSION_GRANTED
                    if (inCall && hasMic) {
                        baseType = baseType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                    }
                    if (locationSharing && hasLoc) {
                        baseType = baseType or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                    }
                }
                try {
                    startForeground(NOTIFICATION_ID, notification, baseType)
                } catch (_: Throwable) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                    )
                }
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Throwable) {
            stopSelf()
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "P2P Room Session",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps active P2P calls, Nearby Bluetooth/Wi-Fi file transfers, and live GPS running."
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }
}
