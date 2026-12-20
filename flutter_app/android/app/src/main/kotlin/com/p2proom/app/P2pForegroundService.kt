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
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            createChannel()
            val title = intent?.getStringExtra("title") ?: "P2P Room Active"
            val body = intent?.getStringExtra("body") ?: "Connected for chat, calls & file transfer"
            val wantsMediaProjection = intent?.getBooleanExtra("mediaProjection", false) ?: false

            val launchIntent = Intent(this, MainActivity::class.java).apply {
                this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setContentTitle(if (wantsMediaProjection) "Sharing screen · P2P Room" else title)
                .setContentText(
                    if (wantsMediaProjection) "Screen share active in your encrypted P2P call" else body
                )
                .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
                .setOngoing(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setContentIntent(pendingIntent)
                .build()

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
                    if (hasMic) {
                        baseType = baseType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                    }
                    if (hasLoc) {
                        baseType = baseType or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                    }
                }
                if (wantsMediaProjection) {
                    try {
                        startForeground(
                            NOTIFICATION_ID,
                            notification,
                            baseType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                        )
                    } catch (_: Throwable) {
                        // Fallback if OEM/OS rejects combining or promoting FGS types
                        try {
                            startForeground(
                                NOTIFICATION_ID,
                                notification,
                                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                            )
                        } catch (_: Throwable) {
                            startForeground(NOTIFICATION_ID, notification, baseType)
                        }
                    }
                } else {
                    startForeground(NOTIFICATION_ID, notification, baseType)
                }
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Throwable) {
            // Prevent Android 12+ ForegroundServiceStartNotAllowedException / permission crashes
            stopSelf()
        }

        return START_NOT_STICKY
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
