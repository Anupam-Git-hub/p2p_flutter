package com.p2proom.app

import android.app.PictureInPictureParams
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

class MainActivity : FlutterActivity() {
    private val channelName = "com.p2proom.app/native"
    private var methodChannel: MethodChannel? = null
    private var initialLink: String? = null

    private fun extractLink(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.action == Intent.ACTION_VIEW) {
            return intent.dataString
        }
        if (intent.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            return intent.getStringExtra(Intent.EXTRA_TEXT)
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialLink = extractLink(intent)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val link = initialLink
                    initialLink = null
                    result.success(link)
                }
                "deriveRoomKeys" -> {
                    val password = call.argument<String>("password")
                    val salt = call.argument<ByteArray>("salt")
                    val iterations = call.argument<Int>("iterations") ?: 100000
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                        password == null ||
                        salt == null ||
                        password.any { it.code > 127 }
                    ) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val factory = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                            val spec = PBEKeySpec(password.toCharArray(), salt, iterations, 512)
                            val derived = factory.generateSecret(spec).encoded
                            val roomPreimage = derived.copyOfRange(0, 32)
                            val aesKey = derived.copyOfRange(32, 64)
                            val hashBytes = MessageDigest.getInstance("SHA-256").digest(roomPreimage)
                            val hex = hashBytes.joinToString("") { "%02x".format(it) }
                            val payload = hashMapOf<String, Any>(
                                "roomHash" to hex,
                                "aesKey" to aesKey
                            )
                            runOnUiThread { result.success(payload) }
                        } catch (_: Throwable) {
                            runOnUiThread { result.success(null) }
                        }
                    }.start()
                }
                "getAndroidSdkInt" -> {
                    result.success(Build.VERSION.SDK_INT)
                }
                "startForegroundService" -> {
                    val title = call.argument<String>("title") ?: "P2P Room Active"
                    val body = call.argument<String>("body") ?: "Encrypted P2P session running"
                    val intent = Intent(this, P2pForegroundService::class.java).apply {
                        putExtra("title", title)
                        putExtra("body", body)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "startScreenShareService" -> {
                    val title = call.argument<String>("title") ?: "Sharing screen · P2P Room"
                    val body = call.argument<String>("body")
                        ?: "Screen share active in your encrypted P2P call"
                    if (ScreenShareService.isRunning) {
                        result.success(hashMapOf<String, Any?>("ok" to true, "error" to null))
                        return@setMethodCallHandler
                    }
                    val token = ScreenShareService.nextToken()
                    val replied = AtomicBoolean(false)
                    val handler = Handler(Looper.getMainLooper())
                    lateinit var timeoutRunnable: Runnable
                    val finish: (Boolean, String?) -> Unit = { ok, error ->
                        if (replied.compareAndSet(false, true)) {
                            handler.removeCallbacks(timeoutRunnable)
                            ScreenShareService.clearPending(token)
                            runOnUiThread {
                                result.success(hashMapOf<String, Any?>("ok" to ok, "error" to error))
                            }
                        }
                    }
                    timeoutRunnable = Runnable {
                        finish(false, "Timed out starting screen share service")
                    }
                    ScreenShareService.registerPending(token, finish)
                    handler.postDelayed(timeoutRunnable, 3000)

                    val intent = Intent(this, ScreenShareService::class.java).apply {
                        putExtra(ScreenShareService.EXTRA_TOKEN, token)
                        putExtra("title", title)
                        putExtra("body", body)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                    } catch (t: Throwable) {
                        finish(false, "${t.javaClass.simpleName}: ${t.message ?: "failed"}")
                    }
                }
                "stopScreenShareService" -> {
                    try {
                        stopService(Intent(this, ScreenShareService::class.java))
                    } catch (_: Throwable) {
                    }
                    result.success(true)
                }
                "setMediaProjectionForeground" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    if (!active) {
                        try {
                            stopService(Intent(this, ScreenShareService::class.java))
                        } catch (_: Throwable) {
                        }
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    val title = call.argument<String>("title") ?: "Sharing screen · P2P Room"
                    val body = call.argument<String>("body")
                        ?: "Screen share active in your encrypted P2P call"
                    if (ScreenShareService.isRunning) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    val token = ScreenShareService.nextToken()
                    val replied = AtomicBoolean(false)
                    val handler = Handler(Looper.getMainLooper())
                    lateinit var timeoutRunnable: Runnable
                    val finish: (Boolean, String?) -> Unit = { ok, _ ->
                        if (replied.compareAndSet(false, true)) {
                            handler.removeCallbacks(timeoutRunnable)
                            ScreenShareService.clearPending(token)
                            runOnUiThread { result.success(ok) }
                        }
                    }
                    timeoutRunnable = Runnable { finish(false, null) }
                    ScreenShareService.registerPending(token, finish)
                    handler.postDelayed(timeoutRunnable, 3000)
                    val intent = Intent(this, ScreenShareService::class.java).apply {
                        putExtra(ScreenShareService.EXTRA_TOKEN, token)
                        putExtra("title", title)
                        putExtra("body", body)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                    } catch (_: Throwable) {
                        finish(false, null)
                    }
                }
                "stopForegroundService" -> {
                    try {
                        stopService(Intent(this, ScreenShareService::class.java))
                    } catch (_: Throwable) {
                    }
                    try {
                        stopService(Intent(this, P2pForegroundService::class.java))
                    } catch (_: Throwable) {
                    }
                    result.success(true)
                }
                "enterPip" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(16, 9))
                                .build()
                            result.success(enterPictureInPictureMode(params))
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractLink(intent)
        if (!link.isNullOrBlank()) {
            methodChannel?.invokeMethod("onDeepLink", link)
        }
    }
}
