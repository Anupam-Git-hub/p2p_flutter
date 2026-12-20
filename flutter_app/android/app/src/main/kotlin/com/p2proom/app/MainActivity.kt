package com.p2proom.app

import android.app.PictureInPictureParams
import android.content.Intent
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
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
                "startForegroundService" -> {
                    val title = call.argument<String>("title") ?: "P2P Room Active"
                    val body = call.argument<String>("body") ?: "Encrypted P2P session running"
                    val mediaProjection = call.argument<Boolean>("mediaProjection") ?: false
                    val intent = Intent(this, P2pForegroundService::class.java).apply {
                        putExtra("title", title)
                        putExtra("body", body)
                        putExtra("mediaProjection", mediaProjection)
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
                "setMediaProjectionForeground" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    val title = call.argument<String>("title") ?: "P2P Room Active"
                    val body = call.argument<String>("body") ?: "Encrypted P2P session running"
                    val intent = Intent(this, P2pForegroundService::class.java).apply {
                        putExtra("title", title)
                        putExtra("body", body)
                        putExtra("mediaProjection", active)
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
                "stopForegroundService" -> {
                    stopService(Intent(this, P2pForegroundService::class.java))
                    result.success(true)
                }
                "enterPip" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val params = PictureInPictureParams.Builder()
                            .setAspectRatio(Rational(16, 9))
                            .build()
                        result.success(enterPictureInPictureMode(params))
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
