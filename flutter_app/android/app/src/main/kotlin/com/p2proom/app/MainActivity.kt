package com.p2proom.app

import android.Manifest
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.location.LocationManager
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Rational
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.location.LocationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

class MainActivity : FlutterActivity() {
    private val channelName = "com.p2proom.app/native"
    private var methodChannel: MethodChannel? = null
    private var initialLink: String? = null
    private var activeAudioRoute: String = "speaker"
    private var lastCallMuted: Boolean = false
    private var lastInCall: Boolean = false
    private var multicastLock: WifiManager.MulticastLock? = null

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

        P2pForegroundService.actionHandler = { action ->
            runOnUiThread {
                methodChannel?.invokeMethod("onCallNotificationAction", action)
            }
        }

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
                "startForegroundService", "updateCallNotification" -> {
                    val title = call.argument<String>("title") ?: "P2P Room Active"
                    val body = call.argument<String>("body") ?: "Encrypted P2P session running"
                    val inCall = call.argument<Boolean>("inCall") ?: false
                    val micMuted = call.argument<Boolean>("micMuted") ?: false
                    val locationSharing = call.argument<Boolean>("locationSharing") ?: false
                    lastInCall = inCall
                    lastCallMuted = micMuted
                    val intent = Intent(this, P2pForegroundService::class.java).apply {
                        action = P2pForegroundService.ACTION_UPDATE_STATE
                        putExtra("title", title)
                        putExtra("body", body)
                        putExtra("inCall", inCall)
                        putExtra("micMuted", micMuted)
                        putExtra("locationSharing", locationSharing)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        if (inCall && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode) {
                            try {
                                setPictureInPictureParams(buildPipParams())
                            } catch (_: Throwable) {
                            }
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
                "stopForegroundService" -> {
                    lastInCall = false
                    lastCallMuted = false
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
                            lastInCall = call.argument<Boolean>("inCall") ?: lastInCall
                            lastCallMuted = call.argument<Boolean>("micMuted") ?: lastCallMuted
                            val entered = enterPictureInPictureMode(buildPipParams())
                            result.success(entered)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "getAudioOutputs" -> {
                    result.success(queryAudioOutputs())
                }
                "setAudioOutput" -> {
                    val route = call.argument<String>("route") ?: "speaker"
                    result.success(applyAudioOutput(route))
                }
                "resetAudioMode" -> {
                    result.success(resetAudioMode())
                }
                "copyContentUriToFile" -> {
                    val uriStr = call.argument<String>("uri")
                    val destPath = call.argument<String>("destPath")
                    if (uriStr.isNullOrBlank() || destPath.isNullOrBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val ok = copyUriToFile(uriStr, destPath)
                        runOnUiThread { result.success(ok) }
                    }.start()
                }
                "clearTransientCaches" -> {
                    Thread {
                        try {
                            val openCache = File(cacheDir, "open_cache")
                            if (openCache.exists()) {
                                openCache.deleteRecursively()
                            }
                            runOnUiThread { result.success(true) }
                        } catch (_: Throwable) {
                            runOnUiThread { result.success(false) }
                        }
                    }.start()
                }
                "getNearbyReadiness" -> {
                    result.success(queryNearbyReadiness())
                }
                "requestEnableBluetooth" -> {
                    result.success(launchEnableBluetooth())
                }
                "openLocationSettings" -> {
                    result.success(launchLocationSettings())
                }
                "openWifiSettings" -> {
                    result.success(launchWifiSettings())
                }
                "openAppSettings" -> {
                    result.success(launchAppDetailsSettings())
                }
                "setWifiMulticastLock" -> {
                    val enable = call.argument<Boolean>("enabled") ?: false
                    result.success(toggleMulticastLock(enable))
                }
                "saveToDownloads" -> {
                    val srcPath = call.argument<String>("path")
                    val reqName = call.argument<String>("fileName")
                    val reqMime = call.argument<String>("mimeType")
                    if (srcPath.isNullOrBlank()) {
                        result.success(hashMapOf<String, Any?>("ok" to false, "error" to "Missing file path"))
                        return@setMethodCallHandler
                    }
                    val srcFile = File(srcPath)
                    if (!srcFile.exists() || !srcFile.isFile) {
                        result.success(hashMapOf<String, Any?>("ok" to false, "error" to "File not found on device"))
                        return@setMethodCallHandler
                    }
                    val cleanName = sanitizeDisplayFileName(reqName ?: srcFile.name)
                    val mime = resolveMimeType(cleanName, reqMime)
                    Thread {
                        try {
                            val savedLabel = saveFileToPublicDownloads(srcFile, cleanName, mime)
                            runOnUiThread {
                                result.success(
                                    hashMapOf<String, Any?>(
                                        "ok" to true,
                                        "fileName" to savedLabel,
                                        "location" to "Downloads/P2P Room/$savedLabel"
                                    )
                                )
                            }
                        } catch (t: Throwable) {
                            runOnUiThread {
                                result.success(
                                    hashMapOf<String, Any?>(
                                        "ok" to false,
                                        "error" to (t.message ?: "Could not save file to Downloads")
                                    )
                                )
                            }
                        }
                    }.start()
                }
                "openFile" -> {
                    val srcPath = call.argument<String>("path")
                    val reqName = call.argument<String>("fileName")
                    val reqMime = call.argument<String>("mimeType")
                    val forceChooser = call.argument<Boolean>("chooseApp") ?: false
                    if (srcPath.isNullOrBlank()) {
                        result.success(hashMapOf<String, Any?>("ok" to false, "error" to "Missing file path"))
                        return@setMethodCallHandler
                    }
                    val srcFile = File(srcPath)
                    if (!srcFile.exists() || !srcFile.isFile) {
                        result.success(hashMapOf<String, Any?>("ok" to false, "error" to "File not found on device"))
                        return@setMethodCallHandler
                    }
                    val cleanName = sanitizeDisplayFileName(reqName ?: srcFile.name)
                    val mime = resolveMimeType(cleanName, reqMime)

                    // For APK installs on Android 8+, check "Install unknown apps" permission first
                    if (mime == "application/vnd.android.package-archive" &&
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        try {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                        } catch (_: Throwable) {
                        }
                        result.success(
                            hashMapOf<String, Any?>(
                                "ok" to false,
                                "needsInstallPermission" to true,
                                "error" to "Enable 'Allow from this source' for P2P Room, then tap Open again."
                            )
                        )
                        return@setMethodCallHandler
                    }

                    Thread {
                        var stagedToCleanup: File? = null
                        try {
                            val (contentUri, stagedFile) = getShareableContentUri(srcFile, cleanName)
                            stagedToCleanup = stagedFile
                            val primaryIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(contentUri, mime)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            runOnUiThread {
                                fun tryStart(intent: Intent): Boolean {
                                    return try {
                                        startActivity(intent)
                                        true
                                    } catch (_: Throwable) {
                                        false
                                    }
                                }

                                if (forceChooser && mime != "application/vnd.android.package-archive") {
                                    val chooser = Intent.createChooser(primaryIntent, "Open $cleanName").apply {
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    if (tryStart(chooser)) {
                                        result.success(hashMapOf<String, Any?>("ok" to true))
                                        return@runOnUiThread
                                    }
                                }

                                if (tryStart(primaryIntent)) {
                                    result.success(hashMapOf<String, Any?>("ok" to true))
                                    return@runOnUiThread
                                }

                                val lower = cleanName.lowercase()
                                val textLike = mime.startsWith("text/") ||
                                    mime == "application/json" ||
                                    lower.endsWith(".log") ||
                                    lower.endsWith(".md") ||
                                    lower.endsWith(".csv") ||
                                    lower.endsWith(".yaml") ||
                                    lower.endsWith(".yml") ||
                                    lower.endsWith(".ini") ||
                                    lower.endsWith(".conf")
                                if (textLike && mime != "text/plain") {
                                    val txtIntent = Intent(Intent.ACTION_VIEW).apply {
                                        setDataAndType(contentUri, "text/plain")
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    if (tryStart(txtIntent)) {
                                        result.success(hashMapOf<String, Any?>("ok" to true))
                                        return@runOnUiThread
                                    }
                                }

                                if (mime != "application/vnd.android.package-archive") {
                                    val anyIntent = Intent(Intent.ACTION_VIEW).apply {
                                        setDataAndType(contentUri, "*/*")
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    val chooser = Intent.createChooser(anyIntent, "Open $cleanName").apply {
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    if (tryStart(chooser)) {
                                        result.success(hashMapOf<String, Any?>("ok" to true))
                                        return@runOnUiThread
                                    }
                                }

                                try {
                                    stagedToCleanup?.delete()
                                    stagedToCleanup?.parentFile?.takeIf { it.list()?.isEmpty() == true }?.delete()
                                } catch (_: Throwable) {
                                }

                                result.success(
                                    hashMapOf<String, Any?>(
                                        "ok" to false,
                                        "error" to "No app installed to open $cleanName"
                                    )
                                )
                            }
                        } catch (t: Throwable) {
                            try {
                                stagedToCleanup?.delete()
                                stagedToCleanup?.parentFile?.takeIf { it.list()?.isEmpty() == true }?.delete()
                            } catch (_: Throwable) {
                            }
                            runOnUiThread {
                                result.success(
                                    hashMapOf<String, Any?>(
                                        "ok" to false,
                                        "error" to (t.message ?: "Could not prepare file URI")
                                    )
                                )
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun buildPipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val actions = mutableListOf<RemoteAction>()
                val muteIntent = Intent(this, P2pForegroundService::class.java).apply {
                    action = P2pForegroundService.ACTION_TOGGLE_MUTE
                }
                val mutePi = PendingIntent.getService(
                    this,
                    201,
                    muteIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                actions.add(
                    RemoteAction(
                        Icon.createWithResource(
                            this,
                            if (lastCallMuted) android.R.drawable.ic_btn_speak_now
                            else android.R.drawable.ic_lock_silent_mode
                        ),
                        if (lastCallMuted) "Unmute" else "Mute",
                        if (lastCallMuted) "Unmute microphone" else "Mute microphone",
                        mutePi
                    )
                )

                val endIntent = Intent(this, P2pForegroundService::class.java).apply {
                    action = P2pForegroundService.ACTION_END_CALL
                }
                val endPi = PendingIntent.getService(
                    this,
                    202,
                    endIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                actions.add(
                    RemoteAction(
                        Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
                        "Hang Up",
                        "End active call",
                        endPi
                    )
                )
                builder.setActions(actions)
            } catch (_: Throwable) {
            }
        }
        return builder.build()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        methodChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }

    private fun queryAudioOutputs(): HashMap<String, Any?> {
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        var btAvailable = false
        var btName: String? = null
        var wiredAvailable = false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val devices = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            for (d in devices) {
                when (d.type) {
                    AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                    AudioDeviceInfo.TYPE_BLE_HEADSET,
                    AudioDeviceInfo.TYPE_HEARING_AID -> {
                        btAvailable = true
                        val label = d.productName?.toString()?.trim()
                        if (!label.isNullOrEmpty()) btName = label
                    }
                    AudioDeviceInfo.TYPE_WIRED_HEADSET,
                    AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                    AudioDeviceInfo.TYPE_USB_HEADSET -> {
                        wiredAvailable = true
                    }
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val activeDev = am.communicationDevice
                if (activeDev != null) {
                    activeAudioRoute = when (activeDev.type) {
                        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                        AudioDeviceInfo.TYPE_BLE_HEADSET,
                        AudioDeviceInfo.TYPE_HEARING_AID -> "bluetooth"
                        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
                        else -> "earpiece"
                    }
                } else {
                    @Suppress("DEPRECATION")
                    activeAudioRoute = when {
                        am.isBluetoothScoOn -> "bluetooth"
                        am.isSpeakerphoneOn -> "speaker"
                        else -> "earpiece"
                    }
                }
            } else {
                @Suppress("DEPRECATION")
                activeAudioRoute = when {
                    am.isBluetoothScoOn -> "bluetooth"
                    am.isSpeakerphoneOn -> "speaker"
                    else -> "earpiece"
                }
            }
        } else {
            @Suppress("DEPRECATION")
            activeAudioRoute = when {
                am.isBluetoothScoOn -> "bluetooth"
                am.isSpeakerphoneOn -> "speaker"
                else -> "earpiece"
            }
        }

        return hashMapOf(
            "current" to activeAudioRoute,
            "bluetoothAvailable" to btAvailable,
            "bluetoothName" to btName,
            "wiredAvailable" to wiredAvailable
        )
    }

    private fun applyAudioOutput(route: String): HashMap<String, Any?> {
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        try {
            am.mode = AudioManager.MODE_IN_COMMUNICATION
        } catch (_: Throwable) {
        }

        var applied = route
        var error: String? = null

        try {
            when (route) {
                "bluetooth" -> {
                    var routed = false
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        val btDev = am.availableCommunicationDevices.firstOrNull {
                            it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                                it.type == AudioDeviceInfo.TYPE_HEARING_AID
                        }
                        if (btDev != null) {
                            routed = am.setCommunicationDevice(btDev)
                        }
                    }
                    if (!routed) {
                        @Suppress("DEPRECATION")
                        am.isSpeakerphoneOn = false
                        val state = queryAudioOutputs()
                        if (state["bluetoothAvailable"] == true) {
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                                @Suppress("DEPRECATION")
                                am.startBluetoothSco()
                                @Suppress("DEPRECATION")
                                am.isBluetoothScoOn = true
                            } else {
                                // Only A2DP sink is connected (no SCO/BLE voice profile available)
                                applied = "earpiece"
                                error = "Bluetooth device supports media only, not voice calls"
                            }
                        } else {
                            applied = "earpiece"
                            error = "No Bluetooth audio device connected"
                        }
                    } else {
                        @Suppress("DEPRECATION")
                        am.isSpeakerphoneOn = false
                    }
                }
                "speaker" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        am.clearCommunicationDevice()
                        val speaker = am.availableCommunicationDevices.firstOrNull {
                            it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                        }
                        if (speaker != null) {
                            am.setCommunicationDevice(speaker)
                        }
                    }
                    try {
                        @Suppress("DEPRECATION")
                        am.stopBluetoothSco()
                        @Suppress("DEPRECATION")
                        am.isBluetoothScoOn = false
                    } catch (_: Throwable) {
                    }
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = true
                }
                else -> {
                    applied = "earpiece"
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        am.clearCommunicationDevice()
                        val wiredOrEar = am.availableCommunicationDevices.firstOrNull {
                            it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                                it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                                it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES
                        } ?: am.availableCommunicationDevices.firstOrNull {
                            it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                        }
                        if (wiredOrEar != null) {
                            am.setCommunicationDevice(wiredOrEar)
                        }
                    }
                    try {
                        @Suppress("DEPRECATION")
                        am.stopBluetoothSco()
                        @Suppress("DEPRECATION")
                        am.isBluetoothScoOn = false
                    } catch (_: Throwable) {
                    }
                    @Suppress("DEPRECATION")
                    am.isSpeakerphoneOn = false
                }
            }
            activeAudioRoute = applied
        } catch (t: Throwable) {
            error = t.message
        }

        val info = queryAudioOutputs()
        info["applied"] = activeAudioRoute
        info["ok"] = (error == null)
        if (error != null) info["error"] = error
        return info
    }

    private fun resetAudioMode(): Boolean {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                try {
                    am.clearCommunicationDevice()
                } catch (_: Throwable) {
                }
            }
            try {
                @Suppress("DEPRECATION")
                am.stopBluetoothSco()
                @Suppress("DEPRECATION")
                am.isBluetoothScoOn = false
            } catch (_: Throwable) {
            }
            try {
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = false
            } catch (_: Throwable) {
            }
            am.mode = AudioManager.MODE_NORMAL
            activeAudioRoute = "speaker"
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun copyUriToFile(uriStr: String, destPath: String): Boolean {
        return try {
            val uri = Uri.parse(uriStr)
            val destFile = File(destPath)
            destFile.parentFile?.let { if (!it.exists()) it.mkdirs() }
            if (uri.scheme == "content") {
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(destFile).use { output ->
                        val buf = ByteArray(512 * 1024)
                        while (true) {
                            val read = input.read(buf)
                            if (read <= 0) break
                            output.write(buf, 0, read)
                        }
                        output.flush()
                    }
                } ?: return false
                true
            } else {
                val src = if (uri.scheme == "file") File(uri.path ?: uriStr) else File(uriStr)
                if (!src.exists() || !src.isFile) return false
                if (src.absolutePath != destFile.absolutePath) {
                    FileInputStream(src).use { input ->
                        FileOutputStream(destFile).use { output ->
                            val buf = ByteArray(512 * 1024)
                            while (true) {
                                val read = input.read(buf)
                                if (read <= 0) break
                                output.write(buf, 0, read)
                            }
                            output.flush()
                        }
                    }
                }
                true
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun sanitizeDisplayFileName(raw: String): String {
        val stripped = raw.replace(Regex("^\\d{10,14}_"), "").trim()
        val safe = stripped.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim()
        return if (safe.isEmpty()) "p2proom_file" else safe
    }

    private fun resolveMimeType(fileName: String, hintMime: String?): String {
        val lower = fileName.lowercase()
        val extMap = mapOf(
            ".apk" to "application/vnd.android.package-archive",
            ".pdf" to "application/pdf",
            ".zip" to "application/zip",
            ".rar" to "application/vnd.rar",
            ".7z" to "application/x-7z-compressed",
            ".tar" to "application/x-tar",
            ".gz" to "application/gzip",
            ".json" to "application/json",
            ".txt" to "text/plain",
            ".log" to "text/plain",
            ".md" to "text/markdown",
            ".csv" to "text/csv",
            ".xml" to "text/xml",
            ".html" to "text/html",
            ".htm" to "text/html",
            ".doc" to "application/msword",
            ".docx" to "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            ".xls" to "application/vnd.ms-excel",
            ".xlsx" to "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            ".ppt" to "application/vnd.ms-powerpoint",
            ".pptx" to "application/vnd.openxmlformats-officedocument.presentationml.presentation",
            ".jpg" to "image/jpeg",
            ".jpeg" to "image/jpeg",
            ".png" to "image/png",
            ".webp" to "image/webp",
            ".gif" to "image/gif",
            ".heic" to "image/heic",
            ".heif" to "image/heif",
            ".svg" to "image/svg+xml",
            ".avif" to "image/avif",
            ".mp4" to "video/mp4",
            ".mov" to "video/quicktime",
            ".mkv" to "video/x-matroska",
            ".webm" to "video/webm",
            ".avi" to "video/x-msvideo",
            ".3gp" to "video/3gpp",
            ".mp3" to "audio/mpeg",
            ".m4a" to "audio/mp4",
            ".wav" to "audio/wav",
            ".ogg" to "audio/ogg",
            ".opus" to "audio/ogg",
            ".aac" to "audio/aac",
            ".flac" to "audio/flac"
        )
        for ((suffix, mapped) in extMap) {
            if (lower.endsWith(suffix)) return mapped
        }
        val cleanHint = hintMime?.trim()
        if (!cleanHint.isNullOrEmpty() && cleanHint != "application/octet-stream") {
            return cleanHint
        }
        val dot = lower.lastIndexOf('.')
        if (dot >= 0 && dot < lower.length - 1) {
            val ext = lower.substring(dot + 1)
            val fromMap = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            if (!fromMap.isNullOrBlank()) return fromMap
        }
        return "application/octet-stream"
    }

    private fun getShareableContentUri(srcFile: File, cleanName: String): Pair<Uri, File?> {
        val authority = "$packageName.p2pfileprovider"
        val openCacheRoot = File(cacheDir, "open_cache")
        val maxStageBytes = 150L * 1024L * 1024L
        if (srcFile.length() > maxStageBytes && !cleanName.lowercase().endsWith(".apk")) {
            try {
                return Pair(FileProvider.getUriForFile(this, authority, srcFile, cleanName), null)
            } catch (_: Throwable) {
                try {
                    return Pair(FileProvider.getUriForFile(this, authority, srcFile), null)
                } catch (_: Throwable) {
                }
            }
        }
        if (!openCacheRoot.exists()) openCacheRoot.mkdirs()
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("${srcFile.absolutePath}:${srcFile.length()}:${srcFile.lastModified()}".toByteArray(Charsets.UTF_8))
        val key = digest.take(12).joinToString("") { "%02x".format(it) }
        // Prune older open_cache entries so opening multiple files doesn't accumulate disk copies
        try {
            openCacheRoot.listFiles()?.forEach { child ->
                if (child.name != key) {
                    child.deleteRecursively()
                }
            }
        } catch (_: Throwable) {
        }
        val keyDir = File(openCacheRoot, key)
        if (!keyDir.exists()) keyDir.mkdirs()
        val stagedFile = File(keyDir, cleanName)
        if (!stagedFile.exists() || stagedFile.length() != srcFile.length()) {
            FileInputStream(srcFile).use { input ->
                FileOutputStream(stagedFile).use { output ->
                    val buf = ByteArray(512 * 1024)
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        output.write(buf, 0, read)
                    }
                    output.flush()
                }
            }
        }
        return Pair(FileProvider.getUriForFile(this, authority, stagedFile), stagedFile)
    }

    private fun saveFileToPublicDownloads(srcFile: File, fileName: String, mime: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            fun buildValues(mimeValue: String) = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeValue)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/P2P Room")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val itemUri = try {
                resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, buildValues(mime))
            } catch (_: IllegalArgumentException) {
                resolver.insert(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    buildValues("application/octet-stream")
                )
            } ?: throw IllegalStateException("Could not create file in Downloads")

            try {
                resolver.openOutputStream(itemUri)?.use { out ->
                    FileInputStream(srcFile).use { input ->
                        val buf = ByteArray(512 * 1024)
                        while (true) {
                            val read = input.read(buf)
                            if (read <= 0) break
                            out.write(buf, 0, read)
                        }
                        out.flush()
                    }
                } ?: throw IllegalStateException("Could not open Downloads output stream")

                val doneValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(itemUri, doneValues, null, null)
                var finalName = fileName
                resolver.query(itemUri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)
                    ?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            finalName = cursor.getString(0) ?: fileName
                        }
                    }
                return finalName
            } catch (t: Throwable) {
                try {
                    resolver.delete(itemUri, null, null)
                } catch (_: Throwable) {
                }
                throw t
            }
        }

        @Suppress("DEPRECATION")
        val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val appDir = File(downloadsDir, "P2P Room")
        if (!appDir.exists() && !appDir.mkdirs()) {
            throw IllegalStateException("Could not create Downloads/P2P Room folder")
        }
        var dest = File(appDir, fileName)
        if (dest.exists()) {
            val dot = fileName.lastIndexOf('.')
            val base = if (dot > 0) fileName.substring(0, dot) else fileName
            val ext = if (dot > 0) fileName.substring(dot) else ""
            var idx = 1
            while (dest.exists()) {
                dest = File(appDir, "$base ($idx)$ext")
                idx++
            }
        }
        FileInputStream(srcFile).use { input ->
            FileOutputStream(dest).use { out ->
                val buf = ByteArray(512 * 1024)
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    out.write(buf, 0, read)
                }
                out.flush()
            }
        }
        MediaScannerConnection.scanFile(
            applicationContext,
            arrayOf(dest.absolutePath),
            arrayOf(mime),
            null
        )
        return dest.name
    }

    private fun queryNearbyReadiness(): HashMap<String, Any?> {
        val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val btAdapter = btManager?.adapter
        val btSupported = btAdapter != null
        val btEnabled = try {
            btAdapter?.isEnabled == true
        } catch (_: Throwable) {
            false
        }

        val locManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        val locEnabled = if (locManager != null) {
            try {
                LocationManagerCompat.isLocationEnabled(locManager)
            } catch (_: Throwable) {
                false
            }
        } else {
            false
        }

        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val wifiEnabled = try {
            wifiManager?.isWifiEnabled == true
        } catch (_: Throwable) {
            false
        }

        return hashMapOf(
            "bluetoothSupported" to btSupported,
            "bluetoothEnabled" to btEnabled,
            "locationEnabled" to locEnabled,
            "wifiEnabled" to wifiEnabled,
            "sdkInt" to Build.VERSION.SDK_INT
        )
    }

    private fun launchEnableBluetooth(): Boolean {
        return try {
            val hasConnect = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.BLUETOOTH_CONNECT
                ) == PackageManager.PERMISSION_GRANTED
            if (hasConnect) {
                val intent = Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)
                startActivity(intent)
                true
            } else {
                startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                true
            }
        } catch (_: Throwable) {
            try {
                startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    private fun launchLocationSettings(): Boolean {
        return try {
            startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun launchWifiSettings(): Boolean {
        return try {
            startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun launchAppDetailsSettings(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)
            )
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun toggleMulticastLock(enable: Boolean): Boolean {
        return try {
            if (enable) {
                if (multicastLock == null) {
                    val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                    multicastLock = wm?.createMulticastLock("p2proom_lan_discovery")?.apply {
                        setReferenceCounted(false)
                    }
                }
                if (multicastLock?.isHeld == false) {
                    multicastLock?.acquire()
                }
            } else {
                if (multicastLock?.isHeld == true) {
                    multicastLock?.release()
                }
            }
            true
        } catch (_: Throwable) {
            false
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

    override fun onDestroy() {
        toggleMulticastLock(false)
        super.onDestroy()
    }
}
