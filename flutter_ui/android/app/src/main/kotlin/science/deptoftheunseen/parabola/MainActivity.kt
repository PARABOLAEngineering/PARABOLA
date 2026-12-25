package science.deptoftheunseen.parabola

import android.Manifest
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.SearchManager
import android.appwidget.AppWidgetManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.ClipData
import android.content.ContentProviderOperation
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.hardware.display.DisplayManager
import android.hardware.input.InputManager
import android.location.Location
import android.media.MediaPlayer
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.print.PrintManager
import android.provider.ContactsContract
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.Display
import android.view.InputDevice
import android.view.MotionEvent
import android.view.WindowManager
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.KeyStore
import java.security.SecureRandom
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "science.deptoftheunseen.parabola/platform"
        private const val AUDIO_CHANNEL = "parabola/audio"
        private const val REQ_PICK_FILES = 3001
        private const val REQ_SCAN_QR = 3002
        private const val REQ_POST_NOTIFICATIONS = 3003
        private const val REQ_SAVE_DOCUMENT = 3004
        private const val REQ_PICK_CLOUD_TREE = 3005
        private const val REQ_LOCATION = 3006
        private const val REQ_CONFIRM_CREDENTIAL = 3007
        private const val REQ_PICK_CONTACT = 3008
        private const val REQ_CONTACTS_PERM = 3009
        private const val BACKUP_PREFS_NAME = "parabola_backup_prefs"
        private const val VAULT_KEYS_PREFS_NAME = "parabola_vault_keys_prefs"
        private const val VAULT_KEYSTORE_ALIAS = "parabola_vault_master_wrap_v1"
        private const val KEY_CLOUD_TREE_URI = "saf_cloud_tree_uri"
    }

    private var methodChannel: MethodChannel? = null
    private var audioPlayer: MediaPlayer? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingQrResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveSourcePath: String? = null
    private var pendingSaveName: String? = null
    private var pendingCloudTreeResult: MethodChannel.Result? = null
    private var pendingLocationResult: MethodChannel.Result? = null
    private var pendingCredentialResult: MethodChannel.Result? = null
    private var pendingCredentialKeyId: String? = null
    private var pendingPickContactResult: MethodChannel.Result? = null
    private var pendingExportContactResult: MethodChannel.Result? = null
    private var pendingExportContactMap: Map<String, Any?>? = null
    private var pendingNotificationPermResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var initialIncomingPayload: Map<String, Any>? = null
    // Spoken answers for voice-assistant requests (created on first use).
    private var tts: android.speech.tts.TextToSpeech? = null

    private var displayManager: DisplayManager? = null
    private var activePresentation: ParabolaTvPresentation? = null
    private var castDisplay: ParabolaCastDisplay? = null
    private var latestStageStateJson: String = "{}"
    private var suppressPresentation: Boolean = false
    private var arSkyBridge: ParabolaArSkyBridge? = null

    private val padListener = object : InputManager.InputDeviceListener {
        override fun onInputDeviceAdded(deviceId: Int) {}
        override fun onInputDeviceChanged(deviceId: Int) {}
        override fun onInputDeviceRemoved(deviceId: Int) {
            methodChannel?.invokeMethod("onGamepad", listOf(0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0))
        }
    }

    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = syncExternalDisplayState(notifyFlutter = true)
        override fun onDisplayRemoved(displayId: Int) = syncExternalDisplayState(notifyFlutter = true)
        override fun onDisplayChanged(displayId: Int) = syncExternalDisplayState(notifyFlutter = true)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Vault, ephemeris and catalogue env for the Rust core (shared with the chart-wheel widget).
        ParabolaNativeEnv.configure(this)
        super.onCreate(savedInstanceState)
        initialIncomingPayload = parseIncomingIntent(intent)
        val dm = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        displayManager = dm
        dm?.registerDisplayListener(displayListener, Handler(Looper.getMainLooper()))
    }

    override fun onDestroy() {
        releaseAudioPlayer()
        tts?.shutdown()
        tts = null
        try {
            arSkyBridge?.stopAll()
        } catch (_: Throwable) {
        }
        arSkyBridge = null
        displayManager?.unregisterDisplayListener(displayListener)
        stopCastStream()
        (getSystemService(Context.INPUT_SERVICE) as InputManager).unregisterInputDeviceListener(padListener)
        dismissPresentationOnly()
        WatchCommandInbox.onEnqueued = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = parseIncomingIntent(intent) ?: return
        val ch = methodChannel
        if (ch != null) {
            ch.invokeMethod("onIncomingIntent", payload)
        } else {
            initialIncomingPayload = payload
        }
    }

    // Flutter hears controller buttons but not sticks, triggers or most D-pads.
    override fun onGenericMotionEvent(event: MotionEvent): Boolean {
        val device = event.device
        if (device == null || event.action != MotionEvent.ACTION_MOVE ||
            !event.isFromSource(InputDevice.SOURCE_JOYSTICK)
        ) {
            return super.onGenericMotionEvent(event)
        }
        fun axis(id: Int) = event.getAxisValue(id).toDouble()
        fun has(id: Int) = device.getMotionRange(id, event.source) != null
        // Triggers and the right stick come on different axes by brand.
        val sticksOnZ = has(MotionEvent.AXIS_Z) && has(MotionEvent.AXIS_RZ)
        val hatX = axis(MotionEvent.AXIS_HAT_X)
        val hatY = axis(MotionEvent.AXIS_HAT_Y)
        val dpad = (if (hatY < -0.5) 1 else 0) or (if (hatY > 0.5) 2 else 0) or
            (if (hatX < -0.5) 4 else 0) or (if (hatX > 0.5) 8 else 0)
        methodChannel?.invokeMethod("onGamepad", listOf(
            dpad,
            axis(MotionEvent.AXIS_X),
            axis(MotionEvent.AXIS_Y),
            axis(if (sticksOnZ) MotionEvent.AXIS_Z else MotionEvent.AXIS_RX),
            axis(if (sticksOnZ) MotionEvent.AXIS_RZ else MotionEvent.AXIS_RY),
            maxOf(axis(MotionEvent.AXIS_LTRIGGER), axis(MotionEvent.AXIS_BRAKE)),
            maxOf(axis(MotionEvent.AXIS_RTRIGGER), axis(MotionEvent.AXIS_GAS)),
        ))
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // A controller switched off mid-push must not leave its stick held.
        (getSystemService(Context.INPUT_SERVICE) as InputManager).registerInputDeviceListener(padListener, mainHandler)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = ch
        ch.setMethodCallHandler { call, result ->
            handleMethodCall(call, result)
        }
        // Commands from a paired watch (store edition) reach Dart while the app runs.
        WatchCommandInbox.onEnqueued = { runOnUiThread { ch.invokeMethod("onWatchCommands", null) } }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
            .setMethodCallHandler { call, result -> handleAudioCall(call, result) }
        try {
            val bridge = ParabolaArSkyBridge(this, flutterEngine)
            bridge.register()
            arSkyBridge = bridge
        } catch (_: Throwable) {
        }
    }

    /** Audio Studio preview: play(path, startMs), stop(), position() in ms (0 when idle). */
    private fun handleAudioCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "play" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty()) {
                    result.error("BAD_ARGS", "path is required", null)
                    return
                }
                val startMs = call.argument<Number>("startMs")?.toInt() ?: 0
                releaseAudioPlayer()
                val player = MediaPlayer()
                try {
                    player.setDataSource(path)
                    player.prepare()
                    if (startMs > 0) player.seekTo(startMs)
                    player.setOnCompletionListener { if (audioPlayer === it) releaseAudioPlayer() }
                    player.start()
                    audioPlayer = player
                    result.success(true)
                } catch (e: Exception) {
                    player.release()
                    result.error("PLAY_FAILED", e.message ?: "Could not play $path", null)
                }
            }
            "stop" -> {
                releaseAudioPlayer()
                result.success(true)
            }
            "position" -> result.success(
                try {
                    audioPlayer?.currentPosition ?: 0
                } catch (_: IllegalStateException) {
                    0
                }
            )
            else -> result.notImplemented()
        }
    }

    private fun releaseAudioPlayer() {
        val p = audioPlayer ?: return
        audioPlayer = null
        try {
            p.stop()
        } catch (_: IllegalStateException) {
        }
        p.release()
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFiles" -> {
                if (pendingPickResult != null) {
                    result.error("BUSY", "File picker already open", null)
                    return
                }
                pendingPickResult = result
                val allowMultiple = call.argument<Boolean>("allowMultiple") ?: true
                val mimeTypes = call.argument<List<String>>("mimeTypes")
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
                    if (mimeTypes != null && mimeTypes.isNotEmpty()) {
                        type = if (mimeTypes.size == 1) mimeTypes[0] else "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                    } else {
                        type = "*/*"
                    }
                }
                startActivityForResult(intent, REQ_PICK_FILES)
            }

            "scanQrCode" -> {
                if (pendingQrResult != null) {
                    result.error("BUSY", "QR scanner already open", null)
                    return
                }
                pendingQrResult = result
                val intent = Intent(this, QrScannerActivity::class.java)
                startActivityForResult(intent, REQ_SCAN_QR)
            }

            "shareText" -> {
                val text = call.argument<String>("text") ?: ""
                val subject = call.argument<String>("subject") ?: "PARABOLA Chart Share"
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                startActivity(Intent.createChooser(intent, subject))
                result.success(true)
            }

            "shareFile" -> {
                val rawPath = call.argument<String>("path") ?: ""
                val mime = call.argument<String>("mimeType") ?: inferMimeType(rawPath)
                val title = call.argument<String>("title") ?: "Share File"
                val text = call.argument<String>("text")
                val many = call.argument<List<String>>("paths")
                if (many != null && many.size > 1) {
                    // Several files (e.g. a slide carousel) in one share sheet.
                    try {
                        val uris = ArrayList<android.net.Uri>()
                        for (p in many) {
                            val f = ensureFileProviderReachable(File(p))
                            uris.add(FileProvider.getUriForFile(this, "$packageName.fileprovider", f))
                        }
                        val clip = ClipData.newUri(contentResolver, title, uris[0])
                        for (i in 1 until uris.size) clip.addItem(ClipData.Item(uris[i]))
                        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                            type = mime
                            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                            if (!text.isNullOrBlank()) putExtra(Intent.EXTRA_TEXT, text)
                            clipData = clip
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(intent, title))
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                } else try {
                    val shareableFile = ensureFileProviderReachable(File(rawPath))
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareableFile)
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = mime
                        putExtra(Intent.EXTRA_STREAM, uri)
                        if (!text.isNullOrBlank()) {
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        clipData = ClipData.newUri(contentResolver, title, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(intent, title))
                    result.success(true)
                } catch (e: Throwable) {
                    result.error("SHARE_FAILED", e.message, null)
                }
            }

            "shareNearby" -> {
                val rawPath = call.argument<String>("path") ?: ""
                val mime = call.argument<String>("mimeType") ?: inferMimeType(rawPath)
                val title = call.argument<String>("title") ?: "Quick Share"
                val text = call.argument<String>("text")
                try {
                    val shareableFile = ensureFileProviderReachable(File(rawPath))
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareableFile)
                    fun buildSendIntent(action: String): Intent = Intent(action).apply {
                        type = mime
                        putExtra(Intent.EXTRA_STREAM, uri)
                        if (!text.isNullOrBlank()) {
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        clipData = ClipData.newUri(contentResolver, title, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(buildSendIntent(Intent.ACTION_SEND), title))
                    result.success(true)
                } catch (e: Throwable) {
                    result.error("SHARE_NEARBY_FAILED", e.message, null)
                }
            }

            "getExternalDisplayStatus" -> {
                result.success(currentExternalDisplayStatus())
            }

            "discoverCastDevices" -> {
                val timeoutMs = (call.argument<Int>("timeoutMs") ?: 2200).coerceIn(800, 5000)
                discoverLanCastDevices(timeoutMs) { devices ->
                    runOnUiThread { result.success(devices) }
                }
            }

            "openCastPicker" -> {
                suppressPresentation = false
                syncExternalDisplayState(notifyFlutter = true)
                val candidates = listOf(
                    Intent("android.settings.CAST_SETTINGS"),
                    Intent(Settings.ACTION_CAST_SETTINGS),
                    Intent(Settings.ACTION_DISPLAY_SETTINGS)
                )
                var launched = false
                for (cand in candidates) {
                    try {
                        startActivity(cand)
                        launched = true
                        break
                    } catch (_: Throwable) {
                    }
                }
                result.success(launched)
            }

            "pushExternalStageState" -> {
                val rawArg = call.arguments
                val stateJson = call.argument<String>("stateJson")
                    ?: (rawArg as? Map<*, *>)?.let { JSONObject(it).toString() }
                    ?: "{}"
                latestStageStateJson = stateJson
                activePresentation?.pushStageState(stateJson)
                result.success(activePresentation != null)
            }

            "stageInput" -> {
                activePresentation?.stageInput(call.arguments)
                result.success(activePresentation != null)
            }

            "startCastStream" -> startCastStream(call, result)

            "stopCastStream" -> {
                stopCastStream()
                result.success(true)
            }

            "disconnectExternalDisplay" -> {
                suppressPresentation = true
                dismissPresentationOnly()
                methodChannel?.invokeMethod("onExternalDisplayChanged", currentExternalDisplayStatus())
                result.success(true)
            }

            "openFile" -> {
                val rawPath = call.argument<String>("path") ?: ""
                val mime = call.argument<String>("mimeType") ?: inferMimeType(rawPath)
                try {
                    val openableFile = ensureFileProviderReachable(File(rawPath))
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", openableFile)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, mime)
                        clipData = ClipData.newRawUri("", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }

            "printPdf" -> {
                val file = File(call.argument<String>("path") ?: "")
                val title = call.argument<String>("title") ?: "PARABOLA"
                val printer = getSystemService(Context.PRINT_SERVICE) as? PrintManager
                if (!file.isFile || printer == null) {
                    result.success(false)
                } else {
                    try {
                        printer.print(title, PdfFilePrintAdapter(file, title), null)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
            }

            "consumeInitialIncomingIntent" -> {
                val payload = initialIncomingPayload
                initialIncomingPayload = null
                result.success(payload)
            }

            "speak" -> {
                speakText((call.argument<String>("text") ?: "").trim(), call.argument<String>("lang"))
                result.success(true)
            }

            "addCalendarEvent" -> {
                result.success(
                    openCalendarInsert(
                        call.argument<String>("title") ?: "",
                        (call.argument<Number>("startMs") ?: 0).toLong(),
                        (call.argument<Number>("endMs") ?: 0).toLong(),
                        call.argument<String>("description") ?: "",
                        call.argument<String>("location"),
                    )
                )
            }

            "openExternalUrl" -> {
                val url = (call.argument<String>("url") ?: "").trim()
                val ok = openExternalHttpUrl(url)
                result.success(ok)
            }

            "dispatchLocalNotification" -> {
                val title = call.argument<String>("title") ?: "PARABOLA Alert"
                val body = call.argument<String>("body") ?: ""
                val deepLinkUri = call.argument<String>("deepLinkUri")
                val notificationId = call.argument<Int>("notificationId") ?: 1001
                val ok = dispatchLocalAlertNotification(title, body, deepLinkUri, notificationId)
                result.success(ok)
            }

            "saveDocument" -> {
                if (pendingSaveResult != null) {
                    result.error("BUSY", "Save dialog already open", null)
                    return
                }
                val sourcePath = call.argument<String>("sourcePath") ?: ""
                val suggestedName = call.argument<String>("suggestedName") ?: "parabola_backup.parabola-backup"
                val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                val srcFile = File(sourcePath)
                if (!srcFile.isFile) {
                    result.success(mapOf("saved" to false, "error" to "Source backup file missing"))
                    return
                }
                pendingSaveResult = result
                pendingSaveSourcePath = sourcePath
                pendingSaveName = suggestedName
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeType
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                startActivityForResult(intent, REQ_SAVE_DOCUMENT)
            }

            "pickCloudFolder" -> {
                if (pendingCloudTreeResult != null) {
                    result.error("BUSY", "Cloud folder picker already open", null)
                    return
                }
                pendingCloudTreeResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                    )
                }
                startActivityForResult(intent, REQ_PICK_CLOUD_TREE)
            }

            "getCloudFolderStatus" -> {
                result.success(currentCloudFolderStatus())
            }

            "saveToCloudFolder" -> {
                val sourcePath = call.argument<String>("sourcePath") ?: ""
                val fileName = call.argument<String>("fileName") ?: "parabola_backup.parabola-backup"
                Thread {
                    val out = saveFileToPersistedCloudFolder(sourcePath, fileName)
                    runOnUiThread { result.success(out) }
                }.start()
            }

            "listCloudFolderBackups" -> {
                Thread {
                    val out = queryCloudFolderBackups()
                    runOnUiThread { result.success(out) }
                }.start()
            }

            "stageCloudFolderBackup" -> {
                val docId = call.argument<String>("documentId") ?: ""
                val fileName = call.argument<String>("fileName") ?: "restore.parabola-backup"
                Thread {
                    val out = stageCloudFolderDocument(docId, fileName)
                    runOnUiThread { result.success(out) }
                }.start()
            }

            "getMessagingCapabilities" -> {
                val stagingDir = getStickerStagingDir().absolutePath
                result.success(
                    mapOf(
                        "platform" to "android",
                        "supportsRichStickers" to true,
                        "supportsStickerPacks" to true,
                        "googleMessagesAvailable" to false,
                        "iMessageExtensionAvailable" to false,
                        "stickerPackAuthority" to "${packageName}.stickers",
                        "stagingDir" to stagingDir
                    )
                )
            }

            "shareRichSticker" -> {
                val rawPath = call.argument<String>("path") ?: ""
                val title = call.argument<String>("title") ?: "PARABOLA Sticker"
                val altText = call.argument<String>("altText") ?: ""
                val deepLinkUri = call.argument<String>("deepLinkUri") ?: ""
                val preferGmsg = call.argument<Boolean>("preferGoogleMessages") ?: false
                result.success(shareRichStickerViaIntent(rawPath, title, altText, deepLinkUri, preferGmsg))
            }

            "stageNativeStickerPack" -> {
                val notify = call.argument<Boolean>("notify") ?: false
                val dir = getStickerStagingDir()
                if (notify) {
                    try {
                        contentResolver.notifyChange(
                            Uri.parse("content://${packageName}.stickers/stickers"),
                            null
                        )
                    } catch (_: Throwable) {
                    }
                }
                result.success(dir.absolutePath)
            }

            "detectCurrentLocation" -> {
                val promptPermission = call.argument<Boolean>("promptPermission") ?: true
                detectCurrentLocation(promptPermission, result)
            }

            "getPlatformSecurityCapabilities" -> {
                result.success(getPlatformSecurityCapabilities())
            }

            "authenticateAndGetPlatformKey" -> {
                val keyId = call.argument<String>("keyId") ?: "parabola_vault_default"
                val reason = call.argument<String>("reason") ?: "Unlock your encrypted PARABOLA Vault"
                authenticateAndGetPlatformKey(keyId, reason, result)
            }

            "deletePlatformKey" -> {
                val keyId = call.argument<String>("keyId") ?: "parabola_vault_default"
                result.success(deletePlatformKey(keyId))
            }

            "scheduleLocalNotification" -> {
                val notificationId = call.argument<Int>("notificationId") ?: 2001
                val title = call.argument<String>("title") ?: "PARABOLA Alert"
                val body = call.argument<String>("body") ?: ""
                val triggerAtEpochMs = call.argument<Number>("triggerAtEpochMs")?.toLong()
                    ?: (System.currentTimeMillis() + 60_000L)
                val deepLinkUri = call.argument<String>("deepLinkUri")
                val alertId = call.argument<String>("alertId")
                result.success(
                    scheduleLocalAlertNotification(
                        notificationId = notificationId,
                        title = title,
                        body = body,
                        triggerAtEpochMs = triggerAtEpochMs,
                        deepLinkUri = deepLinkUri,
                        alertId = alertId,
                    )
                )
            }

            "requestNotificationPermission" -> requestNotificationPermission(result)

            "getNotificationPermissionStatus" -> result.success(notificationPermissionStatus())

            "openNotificationSettings" -> result.success(openNotificationSettings())

            "consumeFiredAlertIds" -> result.success(ParabolaAlertReceiver.consumeFiredAlertIds(this))

            "cancelScheduledNotification" -> {
                val notificationId = call.argument<Int>("notificationId") ?: 2001
                result.success(cancelScheduledAlertNotification(notificationId))
            }

            "cancelAllScheduledNotifications" -> {
                result.success(cancelAllScheduledAlertNotifications())
            }

            "getContactsCapabilities" -> {
                result.success(getContactsCapabilities())
            }

            "pickSystemContact" -> {
                pickSystemContact(result)
            }

            "exportToSystemContacts" -> {
                @Suppress("UNCHECKED_CAST")
                val contactMap = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                exportToSystemContacts(contactMap, result)
            }

            "getPlatformCapabilities" -> result.success(platformCapabilities())

            "getWidgetCapabilities" -> {
                result.success(
                    mapOf(
                        "supported" to true,
                        "canPinWidgets" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O),
                        "platformKind" to "android",
                        "supportsLockScreen" to false,
                        "setupSummary" to "Pin 2x2 Small, 4x2 Medium, or 4x4 Large AppWidgets or add them via launcher.",
                    ),
                )
            }

            "setWidgetWallpaper" -> {
                try {
                    ParabolaWidgetStore.saveWallpaper(this, call.arguments as? ByteArray)
                    result.success(true)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }

            "getChartWheelWidgetConfig" -> result.success(ChartWheelWidget.loadConfig(this))
            "setChartWheelWidgetConfig" -> {
                try {
                    ChartWheelWidget.saveConfig(this, call.arguments as? String ?: "{}")
                    result.success(true)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }
            "refreshChartWheelWidgets" -> {
                ChartWheelWidget.updateAll(this)
                result.success(true)
            }
            "consumeWatchCommands" -> result.success(WatchCommandInbox.drain(this))
            "syncWidgetTimeline" -> {
                val payload = (call.arguments as? Map<*, *>)
                if (payload == null) {
                    result.success(false)
                } else {
                    try {
                        val jsonStr = org.json.JSONObject(payload).toString()
                        ParabolaWidgetStore.saveTimelineJson(this, jsonStr)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
            }

            "requestPinAndroidWidget" -> {
                val sizeFamily = (call.argument<String>("sizeFamily") ?: "medium").lowercase()
                result.success(requestPinAppWidget(sizeFamily))
            }

            else -> result.notImplemented()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode == REQ_PICK_FILES) {
            val cb = pendingPickResult ?: return
            pendingPickResult = null
            if (resultCode != RESULT_OK || data == null) {
                cb.success(emptyList<Map<String, Any>>())
                return
            }
            val uris = mutableListOf<Uri>()
            val clip = data.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i).uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }
            Thread {
                val out = uris.mapNotNull { stageContentUri(it) }
                runOnUiThread { cb.success(out) }
            }.start()
            return
        }

        if (requestCode == REQ_SCAN_QR) {
            val cb = pendingQrResult ?: return
            pendingQrResult = null
            if (resultCode != RESULT_OK || data == null) {
                cb.success(null)
                return
            }
            val payloads = data.getStringArrayListExtra(QrScannerActivity.EXTRA_PAYLOADS)
            val fallbackPath = data.getStringExtra(QrScannerActivity.EXTRA_FALLBACK_IMAGE_PATH)
            val res = mutableMapOf<String, Any>()
            if (payloads != null && payloads.isNotEmpty()) {
                res["payloads"] = payloads
            }
            if (!fallbackPath.isNullOrBlank()) {
                res["fallbackImagePath"] = fallbackPath
            }
            cb.success(if (res.isEmpty()) null else res)
            return
        }

        if (requestCode == REQ_SAVE_DOCUMENT) {
            val cb = pendingSaveResult ?: return
            val sourcePath = pendingSaveSourcePath
            val suggestedName = pendingSaveName ?: "parabola_backup.parabola-backup"
            pendingSaveResult = null
            pendingSaveSourcePath = null
            pendingSaveName = null
            val destUri = if (resultCode == RESULT_OK) data?.data else null
            if (destUri == null || sourcePath.isNullOrBlank()) {
                cb.success(mapOf("saved" to false))
                return
            }
            Thread {
                val out = try {
                    val src = File(sourcePath)
                    var bytes = 0L
                    contentResolver.openOutputStream(destUri)?.use { os ->
                        FileInputStream(src).use { ins ->
                            bytes = ins.copyTo(os)
                        }
                    }
                    mapOf(
                        "saved" to true,
                        "uri" to destUri.toString(),
                        "name" to suggestedName,
                        "sizeBytes" to bytes
                    )
                } catch (e: Throwable) {
                    mapOf("saved" to false, "error" to (e.message ?: "Write failed"))
                }
                runOnUiThread { cb.success(out) }
            }.start()
            return
        }

        if (requestCode == REQ_PICK_CLOUD_TREE) {
            val cb = pendingCloudTreeResult ?: return
            pendingCloudTreeResult = null
            val treeUri = if (resultCode == RESULT_OK) data?.data else null
            if (treeUri == null) {
                cb.success(null)
                return
            }
            try {
                contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
            } catch (_: Throwable) {
            }
            getSharedPreferences(BACKUP_PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_CLOUD_TREE_URI, treeUri.toString())
                .apply()
            cb.success(
                mapOf(
                    "uri" to treeUri.toString(),
                    "name" to (treeUri.lastPathSegment ?: "Cloud Folder")
                )
            )
            return
        }

        if (requestCode == REQ_CONFIRM_CREDENTIAL) {
            val cb = pendingCredentialResult ?: return
            val keyId = pendingCredentialKeyId ?: "parabola_vault_default"
            pendingCredentialResult = null
            pendingCredentialKeyId = null
            if (resultCode != RESULT_OK) {
                cb.success(null)
                return
            }
            cb.success(resolveOrCreateWrappedPlatformKey(keyId))
            return
        }

        if (requestCode == REQ_PICK_CONTACT) {
            val cb = pendingPickContactResult ?: return
            pendingPickContactResult = null
            val contactUri = if (resultCode == RESULT_OK) data?.data else null
            if (contactUri == null) {
                cb.success(null)
                return
            }
            Thread {
                val parsed = readContactFromUri(contactUri)
                runOnUiThread { cb.success(parsed) }
            }.start()
        }
    }

    private fun parseIncomingIntent(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        val notifDeepLink = intent.getStringExtra(ParabolaAlertReceiver.EXTRA_DEEP_LINK)?.trim()
        if (!notifDeepLink.isNullOrEmpty()) {
            return mapOf(
                "type" to "share_payload",
                "shareText" to notifDeepLink
            )
        }
        val action = intent.action ?: return null

        if (action == Intent.ACTION_VIEW) {
            val uri = intent.data ?: return null
            if (uri.scheme == "parabola") {
                return mapOf(
                    "type" to "share_payload",
                    "shareText" to uri.toString()
                )
            }
            val staged = stageContentUri(uri) ?: return null
            maybeExtractParabolaBundle(staged)?.let { return it }
            return mapOf(
                "type" to "media_file",
                "file" to staged
            )
        }

        // "Search PARABOLA for the Moon": the system search box, and Assistant in the store edition,
        // whose overlay adds Google's own action (its full name may not appear in the default app).
        if (action == Intent.ACTION_SEARCH || action.endsWith(".actions.SEARCH_ACTION")) {
            val query = intent.getStringExtra(SearchManager.QUERY).orEmpty().trim()
            return mapOf(
                "type" to "share_payload",
                "shareText" to "parabola://v1/search?q=" + Uri.encode(query)
            )
        }

        if (action == "android.intent.action.PROCESS_TEXT") {
            val processText = intent.getCharSequenceExtra("android.intent.extra.PROCESS_TEXT")?.toString()
            if (!processText.isNullOrBlank()) {
                return mapOf(
                    "type" to "assistant_text",
                    "shareText" to processText
                )
            }
        }

        if (action == Intent.ACTION_SEND_MULTIPLE) {
            val streamUris = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            }
            if (!streamUris.isNullOrEmpty()) {
                val stagedFiles = streamUris.mapNotNull { stageContentUri(it) }
                if (stagedFiles.isNotEmpty()) {
                    return mapOf(
                        "type" to "import_files",
                        "files" to stagedFiles
                    )
                }
            }
        }

        if (action == Intent.ACTION_SEND) {
            val extraText = intent.getStringExtra(Intent.EXTRA_TEXT)
            if (!extraText.isNullOrBlank() &&
                (extraText.contains("parabola://v1/") || extraText.contains("parabola-bundle-v1"))
            ) {
                return mapOf(
                    "type" to "share_payload",
                    "shareText" to extraText
                )
            }
            val streamUri: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (streamUri != null) {
                val staged = stageContentUri(streamUri) ?: return null
                maybeExtractParabolaBundle(staged)?.let { return it }
                return mapOf(
                    "type" to "media_file",
                    "file" to staged
                )
            }
            if (!extraText.isNullOrBlank()) {
                val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)?.trim()
                val combined = if (!subject.isNullOrBlank() && !extraText.contains(subject)) {
                    "$subject\n$extraText"
                } else {
                    extraText
                }
                return mapOf(
                    "type" to "assistant_text",
                    "shareText" to combined
                )
            }
        }
        return null
    }

    private fun maybeExtractParabolaBundle(staged: Map<String, Any>): Map<String, Any>? {
        val path = staged["path"] as? String ?: return null
        val name = staged["name"] as? String ?: ""
        val mime = staged["mimeType"] as? String ?: ""
        val f = File(path)
        if (!f.exists() || f.length() <= 0 || f.length() > 4L * 1024L * 1024L) return null
        val looksLikeBundle = name.endsWith(".parabola", ignoreCase = true) ||
            mime.contains("parabola", ignoreCase = true)
        return try {
            val text = f.readText(Charsets.UTF_8)
            if ((looksLikeBundle || text.trimStart().startsWith("{")) &&
                text.contains("parabola-bundle-v1")
            ) {
                f.delete()
                mapOf(
                    "type" to "share_payload",
                    "shareText" to text
                )
            } else {
                null
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun currentExternalDisplayStatus(): Map<String, Any> {
        val pres = findPresentationDisplay()
        val connected = pres != null && !suppressPresentation
        return mapOf(
            "connected" to connected,
            "transport" to if (connected) "chromecast" else "none",
            "deviceName" to (pres?.name ?: ""),
            "width" to (pres?.mode?.physicalWidth ?: 0),
            "height" to (pres?.mode?.physicalHeight ?: 0)
        )
    }

    private fun findPresentationDisplay(): Display? {
        val dm = displayManager ?: return null
        val displays = dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)
        return displays.firstOrNull { it.displayId != Display.DEFAULT_DISPLAY }
    }

    /** Shows the app at desktop size on a hidden screen and streams it to the TV. */
    private fun startCastStream(call: MethodCall, result: MethodChannel.Result) {
        stopCastStream()
        dismissPresentationOnly()
        fun int(name: String) = call.argument<Number>(name)!!.toInt()
        Thread {
            // Encoder and socket setup can block; the window itself needs the main thread.
            val cast = try {
                ParabolaCastDisplay(
                    this,
                    java.net.InetAddress.getByName(call.argument<String>("host")!!),
                    int("port"), int("senderSsrc"), int("receiverSsrc"),
                    call.argument<ByteArray>("aesKey")!!, call.argument<ByteArray>("aesIvMask")!!,
                    int("width"), int("height"), int("fps"), int("bitrate"),
                ) {
                    runOnUiThread {
                        stopCastStream()
                        methodChannel?.invokeMethod("onCastStreamStopped", null)
                    }
                }
            } catch (e: Exception) {
                android.util.Log.w("ParabolaCast", "Could not start the TV stream", e)
                null
            }
            runOnUiThread {
                if (cast == null || isDestroyed) {
                    cast?.stop()
                    result.success(false)
                    return@runOnUiThread
                }
                castDisplay = cast
                val shown = presentOn(cast.display)
                // Android turns every screen off with the phone's own.
                if (shown) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else stopCastStream()
                result.success(shown)
            }
        }.start()
    }

    private fun stopCastStream() {
        val cast = castDisplay ?: return
        castDisplay = null
        dismissPresentationOnly()
        cast.stop()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun presentOn(target: Display): Boolean = try {
        val pres = ParabolaTvPresentation(this, target, latestStageStateJson)
        pres.show()
        activePresentation = pres
        true
    } catch (e: Exception) {
        android.util.Log.w("ParabolaCast", "Could not show the app on the second screen", e)
        activePresentation = null
        false
    }

    private fun syncExternalDisplayState(notifyFlutter: Boolean) {
        // While streaming, the hidden screen owns the one second copy of the app.
        if (castDisplay != null) return
        val presDisplay = findPresentationDisplay()
        if (presDisplay != null && !suppressPresentation) {
            val currentId = activePresentation?.display?.displayId
            if (currentId != presDisplay.displayId) {
                dismissPresentationOnly()
                presentOn(presDisplay)
            }
        } else {
            dismissPresentationOnly()
        }
        if (notifyFlutter) {
            methodChannel?.invokeMethod("onExternalDisplayChanged", currentExternalDisplayStatus())
        }
    }

    private fun dismissPresentationOnly() {
        try {
            activePresentation?.dismiss()
        } catch (_: Throwable) {
        }
        activePresentation = null
    }

    private fun discoverLanCastDevices(
        timeoutMs: Int,
        onComplete: (List<Map<String, Any>>) -> Unit
    ) {
        Thread {
            val found = ConcurrentHashMap<String, Map<String, Any>>()
            val resolveLock = Any()
            val nsd = getSystemService(Context.NSD_SERVICE) as? NsdManager
            if (nsd == null) {
                onComplete(emptyList())
                return@Thread
            }

            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val mcastLock = try {
                wifi?.createMulticastLock("parabola_cast_discovery")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } catch (_: Throwable) {
                null
            }

            fun resolveServiceSequential(info: NsdServiceInfo, proto: String) {
                synchronized(resolveLock) {
                    for (attempt in 0 until 3) {
                        val latch = CountDownLatch(1)
                        var retryAlreadyActive = false
                        try {
                            @Suppress("DEPRECATION")
                            nsd.resolveService(info, object : NsdManager.ResolveListener {
                                override fun onResolveFailed(serviceInfo: NsdServiceInfo?, errorCode: Int) {
                                    if (errorCode == NsdManager.FAILURE_ALREADY_ACTIVE) {
                                        retryAlreadyActive = true
                                    }
                                    latch.countDown()
                                }

                                override fun onServiceResolved(resolved: NsdServiceInfo?) {
                                    try {
                                        if (resolved != null) {
                                            @Suppress("DEPRECATION")
                                            val hostAddr = resolved.host?.hostAddress?.trim() ?: ""
                                            if (hostAddr.isNotEmpty()) {
                                                val attrs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                                                    resolved.attributes
                                                } else {
                                                    emptyMap()
                                                }
                                                fun attrStr(k: String): String {
                                                    val b = attrs[k] ?: return ""
                                                    return String(b, Charsets.UTF_8).trim()
                                                }
                                                val rawName = resolved.serviceName
                                                    ?.replace(Regex("-[0-9a-fA-F]{16,}$"), "")
                                                    ?.replace("-", " ")
                                                    ?.trim()
                                                    ?: hostAddr
                                                val friendly = attrStr("fn")
                                                    .ifEmpty { attrStr("n") }
                                                    .ifEmpty { rawName }
                                                val model = attrStr("md").ifEmpty { attrStr("model") }
                                                val id = attrStr("id")
                                                    .ifEmpty { attrStr("deviceid") }
                                                    .ifEmpty { "$proto:$hostAddr:${resolved.port}" }
                                                found[id] = mapOf(
                                                    "id" to id,
                                                    "name" to friendly,
                                                    "model" to model,
                                                    "host" to hostAddr,
                                                    "port" to resolved.port,
                                                    "protocol" to proto
                                                )
                                            }
                                        }
                                    } finally {
                                        latch.countDown()
                                    }
                                }
                            })
                            latch.await(600, TimeUnit.MILLISECONDS)
                        } catch (_: Throwable) {
                            latch.countDown()
                        }
                        if (!retryAlreadyActive || attempt == 2) break
                        try {
                            Thread.sleep(120L)
                        } catch (_: InterruptedException) {
                            break
                        }
                    }
                }
            }

            fun makeListener(proto: String) = object : NsdManager.DiscoveryListener {
                override fun onStartDiscoveryFailed(serviceType: String?, errorCode: Int) {}
                override fun onStopDiscoveryFailed(serviceType: String?, errorCode: Int) {}
                override fun onDiscoveryStarted(serviceType: String?) {}
                override fun onDiscoveryStopped(serviceType: String?) {}
                override fun onServiceLost(serviceInfo: NsdServiceInfo?) {}
                override fun onServiceFound(serviceInfo: NsdServiceInfo?) {
                    if (serviceInfo != null) {
                        Thread { resolveServiceSequential(serviceInfo, proto) }.start()
                    }
                }
            }

            val castListener = makeListener("chromecast")
            val airPlayListener = makeListener("airplay")
            try {
                try {
                    nsd.discoverServices("_googlecast._tcp", NsdManager.PROTOCOL_DNS_SD, castListener)
                } catch (_: Throwable) {
                }
                try {
                    nsd.discoverServices("_airplay._tcp", NsdManager.PROTOCOL_DNS_SD, airPlayListener)
                } catch (_: Throwable) {
                }
                Thread.sleep(timeoutMs.toLong())
            } catch (_: Throwable) {
            } finally {
                try {
                    nsd.stopServiceDiscovery(castListener)
                } catch (_: Throwable) {
                }
                try {
                    nsd.stopServiceDiscovery(airPlayListener)
                } catch (_: Throwable) {
                }
                try {
                    if (mcastLock?.isHeld == true) mcastLock.release()
                } catch (_: Throwable) {
                }
            }

            val sorted = found.values.sortedBy { (it["name"] as? String ?: "").lowercase() }
            onComplete(sorted)
        }.start()
    }

    private fun stageContentUri(uri: Uri): Map<String, Any>? {
        return try {
            var displayName: String? = null
            var reportedSize: Long = -1L
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                    if (nameIdx >= 0) displayName = c.getString(nameIdx)
                    if (sizeIdx >= 0 && !c.isNull(sizeIdx)) reportedSize = c.getLong(sizeIdx)
                }
            }
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)
            val fallbackName = if (!ext.isNullOrBlank()) "attachment.$ext" else "attachment"
            val safeName = (displayName?.takeIf { it.isNotBlank() } ?: uri.lastPathSegment ?: fallbackName)
                .replace(Regex("[/\\\\]"), "_")
                .replace("..", "_")

            val stageDir = File(cacheDir, "picked_media/${System.nanoTime()}").apply { mkdirs() }
            val dest = File(stageDir, safeName)
            var bytesCopied = 0L
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(dest).use { output ->
                    bytesCopied = input.copyTo(output)
                }
            } ?: return null

            val finalSize = if (bytesCopied > 0) bytesCopied else reportedSize.coerceAtLeast(0L)
            mapOf(
                "path" to dest.absolutePath,
                "name" to safeName,
                "sizeBytes" to finalSize,
                "mimeType" to mime
            )
        } catch (_: Throwable) {
            null
        }
    }

    private fun ensureFileProviderReachable(file: File): File {
        val canonical = file.canonicalFile
        val filesRoot = filesDir.canonicalPath
        val cacheRoot = cacheDir.canonicalPath
        if (canonical.path.startsWith(filesRoot) || canonical.path.startsWith(cacheRoot)) {
            return canonical
        }
        val shareDir = File(cacheDir, "shared_out/${System.nanoTime()}").apply { mkdirs() }
        val copy = File(shareDir, canonical.name)
        canonical.copyTo(copy, overwrite = true)
        return copy
    }

    private fun inferMimeType(path: String): String {
        val ext = path.substringAfterLast('.', "").lowercase()
        if (ext.isNotEmpty()) {
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)?.let { return it }
        }
        return when (ext) {
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            "pdf" -> "application/pdf"
            "epub" -> "application/epub+zip"
            "html", "htm" -> "text/html"
            "parabola" -> "application/vnd.parabola+json"
            "parabola-backup" -> "application/vnd.parabola.backup+json"
            "txt", "md", "toml", "csv" -> "text/plain"
            else -> "*/*"
        }
    }

    // The calendar app's own "new event" screen: the user confirms there, and
    // no calendar permission is needed because PARABOLA never touches the data.
    private fun openCalendarInsert(title: String, startMs: Long, endMs: Long, description: String, location: String?): Boolean {
        if (startMs <= 0L) return false
        return try {
            val intent = Intent(Intent.ACTION_INSERT).apply {
                data = android.provider.CalendarContract.Events.CONTENT_URI
                putExtra(android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME, startMs)
                putExtra(android.provider.CalendarContract.EXTRA_EVENT_END_TIME, maxOf(endMs, startMs))
                putExtra(android.provider.CalendarContract.Events.TITLE, title)
                putExtra(android.provider.CalendarContract.Events.DESCRIPTION, description)
                if (!location.isNullOrBlank()) putExtra(android.provider.CalendarContract.Events.EVENT_LOCATION, location)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Throwable) {
            false
        }
    }

    private fun openExternalHttpUrl(rawUrl: String): Boolean {
        if (rawUrl.isEmpty()) return false
        return try {
            val uri = Uri.parse(rawUrl)
            val scheme = uri.scheme?.lowercase() ?: ""
            if (scheme != "https" && scheme != "http") return false
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun dispatchLocalAlertNotification(
        title: String,
        body: String,
        deepLinkUri: String?,
        notificationId: Int,
    ): Boolean {
        return try {
            // Permission is requested up front via requestNotificationPermission;
            // posting returns false when it is missing so the alert stays undelivered.
            ParabolaAlertReceiver.postAlertNotification(
                this,
                title,
                body,
                deepLinkUri,
                notificationId,
            )
        } catch (_: Throwable) {
            false
        }
    }

    private fun getPersistedCloudTreeUri(): Uri? {
        val raw = getSharedPreferences(BACKUP_PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_CLOUD_TREE_URI, null)
            ?.trim()
            ?: return null
        if (raw.isEmpty()) return null
        return try {
            Uri.parse(raw)
        } catch (_: Throwable) {
            null
        }
    }

    private fun currentCloudFolderStatus(): Map<String, Any?> {
        val treeUri = getPersistedCloudTreeUri() ?: return mapOf(
            "configured" to false,
            "uri" to null,
            "writable" to false,
            "name" to null
        )
        val hasPerm = contentResolver.persistedUriPermissions.any {
            it.uri == treeUri && it.isReadPermission
        }
        val writable = contentResolver.persistedUriPermissions.any {
            it.uri == treeUri && it.isWritePermission
        }
        return mapOf(
            "configured" to hasPerm,
            "uri" to treeUri.toString(),
            "writable" to writable,
            "name" to (treeUri.lastPathSegment ?: "Cloud Folder")
        )
    }

    private fun saveFileToPersistedCloudFolder(
        sourcePath: String,
        fileName: String
    ): Map<String, Any?> {
        val treeUri = getPersistedCloudTreeUri() ?: return mapOf(
            "saved" to false,
            "error" to "No Android Storage Access Framework cloud folder selected yet."
        )
        val src = File(sourcePath)
        if (!src.isFile) {
            return mapOf("saved" to false, "error" to "Source backup file missing")
        }
        return try {
            val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(
                treeUri,
                DocumentsContract.getTreeDocumentId(treeUri)
            )
            val createdUri = DocumentsContract.createDocument(
                contentResolver,
                parentDocUri,
                "application/octet-stream",
                fileName
            ) ?: return mapOf(
                "saved" to false,
                "error" to "Cloud provider refused creating '$fileName'"
            )
            var bytes = 0L
            contentResolver.openOutputStream(createdUri)?.use { os ->
                FileInputStream(src).use { ins ->
                    bytes = ins.copyTo(os)
                }
            }
            mapOf(
                "saved" to true,
                "uri" to createdUri.toString(),
                "name" to fileName,
                "sizeBytes" to bytes
            )
        } catch (e: Throwable) {
            mapOf("saved" to false, "error" to (e.message ?: "Failed saving to cloud folder"))
        }
    }

    private fun queryCloudFolderBackups(): List<Map<String, Any?>> {
        val treeUri = getPersistedCloudTreeUri() ?: return emptyList()
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
                treeUri,
                DocumentsContract.getTreeDocumentId(treeUri)
            )
            val proj = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_SIZE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED
            )
            contentResolver.query(childrenUri, proj, null, null, null)?.use { c ->
                val idIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val sizeIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                while (c.moveToNext()) {
                    val docId = if (idIdx >= 0) c.getString(idIdx) else null
                    val name = if (nameIdx >= 0) c.getString(nameIdx) else null
                    if (docId.isNullOrBlank() || name.isNullOrBlank()) continue
                    if (!name.endsWith(".parabola-backup", ignoreCase = true)) continue
                    val size = if (sizeIdx >= 0 && !c.isNull(sizeIdx)) c.getLong(sizeIdx) else 0L
                    val modMs = if (modIdx >= 0 && !c.isNull(modIdx)) c.getLong(modIdx) else 0L
                    out.add(
                        mapOf(
                            "identifier" to docId,
                            "name" to name,
                            "sizeBytes" to size,
                            "modifiedMs" to modMs
                        )
                    )
                }
            }
        } catch (_: Throwable) {
        }
        return out.sortedByDescending { (it["modifiedMs"] as? Long) ?: 0L }
    }

    private fun stageCloudFolderDocument(documentId: String, fileName: String): String? {
        val treeUri = getPersistedCloudTreeUri() ?: return null
        if (documentId.isBlank()) return null
        return try {
            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, documentId)
            val safeName = fileName.replace(Regex("[/\\\\]"), "_").ifBlank { "cloud_restore.parabola-backup" }
            val stageDir = File(cacheDir, "cloud_restore/${System.nanoTime()}").apply { mkdirs() }
            val dest = File(stageDir, safeName)
            contentResolver.openInputStream(docUri)?.use { input ->
                FileOutputStream(dest).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            dest.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    private fun isPackageInstalled(pkg: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(pkg, 0)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun getStickerStagingDir(): File {
        return File(filesDir, "stickers").apply { mkdirs() }
    }

    private fun shareRichStickerViaIntent(
        rawPath: String,
        title: String,
        altText: String,
        deepLinkUri: String,
        preferGoogleMessages: Boolean
    ): Boolean {
        val file = File(rawPath)
        if (!file.isFile) return false
        return try {
            val reachable = ensureFileProviderReachable(file)
            val contentUri = FileProvider.getUriForFile(
                this,
                "${packageName}.fileprovider",
                reachable
            )
            val msgText = buildString {
                if (altText.isNotBlank()) append(altText.trim())
                if (deepLinkUri.isNotBlank()) {
                    if (isNotEmpty()) append('\n')
                    append(deepLinkUri.trim())
                }
            }

            fun buildSendIntent(): Intent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, contentUri)
                if (title.isNotBlank()) putExtra(Intent.EXTRA_SUBJECT, title)
                if (msgText.isNotBlank()) putExtra(Intent.EXTRA_TEXT, msgText)
                clipData = ClipData(
                    if (altText.isNotBlank()) altText else title,
                    arrayOf("image/png"),
                    ClipData.Item(contentUri)
                )
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }

            val chooser = Intent.createChooser(buildSendIntent(), title.ifBlank { "Send PARABOLA Sticker" })
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(chooser)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    private fun detectCurrentLocation(
        promptPermission: Boolean,
        result: MethodChannel.Result
    ) {
        val tz = TimeZone.getDefault().id
        if (!hasLocationPermission()) {
            if (!promptPermission) {
                result.success(mapOf("timezone" to tz, "permissionRequired" to true))
                return
            }
            pendingLocationResult?.success(mapOf("timezone" to tz, "cancelled" to true))
            pendingLocationResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(
                    Manifest.permission.ACCESS_COARSE_LOCATION,
                    Manifest.permission.ACCESS_FINE_LOCATION
                ),
                REQ_LOCATION
            )
            return
        }
        resolveLocationWithPermission(result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val cb = pendingNotificationPermResult ?: return
            pendingNotificationPermResult = null
            cb.success(notificationPermissionStatus())
            return
        }
        if (requestCode == REQ_LOCATION) {
            val cb = pendingLocationResult ?: return
            pendingLocationResult = null
            if (hasLocationPermission()) {
                resolveLocationWithPermission(cb)
            } else {
                cb.success(mapOf("timezone" to TimeZone.getDefault().id, "denied" to true))
            }
            return
        }
        if (requestCode == REQ_CONTACTS_PERM) {
            val exportCb = pendingExportContactResult
            val exportMap = pendingExportContactMap
            if (exportCb != null && exportMap != null) {
                pendingExportContactResult = null
                pendingExportContactMap = null
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    Thread {
                        val ok = insertContactIntoSystemStore(exportMap)
                        runOnUiThread { exportCb.success(ok) }
                    }.start()
                } else {
                    exportCb.success(openInsertContactActivity(exportMap))
                }
                return
            }
            val pickCb = pendingPickContactResult
            if (pickCb != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    launchContactPicker()
                } else {
                    pendingPickContactResult = null
                    pickCb.success(null)
                }
            }
        }
    }

    @Suppress("MissingPermission")
    private fun resolveLocationWithPermission(result: MethodChannel.Result) {
        val tz = TimeZone.getDefault().id
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null) {
            result.success(mapOf("timezone" to tz))
            return
        }

        val providers = listOf(
            LocationManager.NETWORK_PROVIDER,
            LocationManager.GPS_PROVIDER,
            LocationManager.PASSIVE_PROVIDER
        )
        var bestLast: Location? = null
        val nowMs = System.currentTimeMillis()
        for (prov in providers) {
            try {
                val loc = lm.getLastKnownLocation(prov)
                if (loc != null && (nowMs - loc.time) < 15 * 60 * 1000L) {
                    if (bestLast == null || loc.time > bestLast.time) {
                        bestLast = loc
                    }
                }
            } catch (_: Throwable) {
            }
        }
        if (bestLast != null) {
            result.success(
                mapOf(
                    "lat" to bestLast.latitude,
                    "lon" to bestLast.longitude,
                    "timezone" to tz,
                    "source" to "android_location"
                )
            )
            return
        }

        val activeProvider = providers.firstOrNull { p ->
            try {
                lm.isProviderEnabled(p)
            } catch (_: Throwable) {
                false
            }
        }
        if (activeProvider == null) {
            result.success(mapOf("timezone" to tz))
            return
        }

        var completed = false
        var listener: LocationListener? = null
        var cancelSignal: CancellationSignal? = null
        fun finish(payload: Map<String, Any>) {
            if (completed) return
            completed = true
            listener?.let {
                try {
                    lm.removeUpdates(it)
                } catch (_: Throwable) {
                }
            }
            cancelSignal?.cancel()
            runOnUiThread { result.success(payload) }
        }

        val timeoutRunnable = Runnable {
            finish(mapOf("timezone" to TimeZone.getDefault().id, "timeout" to true))
        }
        mainHandler.postDelayed(timeoutRunnable, 8000L)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val signal = CancellationSignal()
                cancelSignal = signal
                lm.getCurrentLocation(activeProvider, signal, mainExecutor) { loc ->
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (loc != null) {
                        finish(
                            mapOf(
                                "lat" to loc.latitude,
                                "lon" to loc.longitude,
                                "timezone" to TimeZone.getDefault().id,
                                "source" to "android_location"
                            )
                        )
                    } else {
                        finish(mapOf("timezone" to TimeZone.getDefault().id))
                    }
                }
            } else {
                val singleListener = object : LocationListener {
                    override fun onLocationChanged(location: Location) {
                        mainHandler.removeCallbacks(timeoutRunnable)
                        finish(
                            mapOf(
                                "lat" to location.latitude,
                                "lon" to location.longitude,
                                "timezone" to TimeZone.getDefault().id,
                                "source" to "android_location"
                            )
                        )
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                    override fun onProviderEnabled(provider: String) {}
                    override fun onProviderDisabled(provider: String) {}
                }
                listener = singleListener
                @Suppress("DEPRECATION")
                lm.requestSingleUpdate(activeProvider, singleListener, Looper.getMainLooper())
            }
        } catch (_: Throwable) {
            mainHandler.removeCallbacks(timeoutRunnable)
            finish(mapOf("timezone" to tz))
        }
    }

    // MARK: - Device capability gates (platform adoption)

    /**
     * Hardware/OS facts the Dart layer uses to hide features that cannot work
     * on this device (for example live camera QR scanning on a camera-less
     * Android TV box). Unknown fields are treated conservatively by Dart.
     */
    private fun platformCapabilities(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as? android.app.ActivityManager
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as? android.app.UiModeManager
        val isTelevision =
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                uiMode?.currentModeType == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION
        val a11y = getSystemService(Context.ACCESSIBILITY_SERVICE) as? android.view.accessibility.AccessibilityManager
        val switchAccessOn = a11y?.getEnabledAccessibilityServiceList(
            android.accessibilityservice.AccessibilityServiceInfo.FEEDBACK_ALL_MASK,
        )?.any { it.id.contains("switchaccess", ignoreCase = true) } == true
        val animatorScale = android.provider.Settings.Global.getFloat(
            contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f,
        )
        return mapOf(
            "platform" to "android",
            "sdkInt" to Build.VERSION.SDK_INT,
            "hasCamera" to packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY),
            "hasTouchscreen" to packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN),
            "isTelevision" to isTelevision,
            "isLowRamDevice" to (am?.isLowRamDevice == true),
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            // Accessibility facts (snapshot at call time).
            "touchExplorationEnabled" to (a11y?.isTouchExplorationEnabled == true),
            "switchAccessEnabled" to switchAccessOn,
            "fontScale" to resources.configuration.fontScale.toDouble(),
            "animationsDisabled" to (animatorScale == 0f),
        )
    }

    // MARK: - FOSS Platform Security (AndroidKeyStore + BiometricPrompt / Keyguard)

    private fun getPlatformSecurityCapabilities(): Map<String, Any> {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val isDeviceSecure = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            km?.isDeviceSecure == true
        } else {
            @Suppress("DEPRECATION")
            km?.isKeyguardSecure == true
        }
        var biometricAvailable = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val bm = getSystemService(BiometricManager::class.java)
            @Suppress("DEPRECATION")
            val authStatus = bm?.canAuthenticate()
            biometricAvailable = authStatus == BiometricManager.BIOMETRIC_SUCCESS
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            biometricAvailable = packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        }
        val keystoreSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
        val available = isDeviceSecure && keystoreSupported
        return mapOf(
            "supported" to available,
            "isDeviceSecure" to isDeviceSecure,
            "biometricAvailable" to biometricAvailable,
            "method" to when {
                biometricAvailable -> "biometric_or_screen_lock"
                isDeviceSecure -> "screen_lock"
                else -> "none"
            },
            "label" to when {
                biometricAvailable -> "Android Biometrics / Screen Lock"
                isDeviceSecure -> "Android Screen Lock"
                else -> "Device Screen Lock Not Set"
            }
        )
    }

    private fun authenticateAndGetPlatformKey(
        keyId: String,
        reason: String,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.success(null)
            return
        }
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val isDeviceSecure = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            km?.isDeviceSecure == true
        } else {
            false
        }
        if (!isDeviceSecure) {
            result.success(null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                authenticateWithFrameworkBiometric(keyId, reason, result)
                return
            } catch (_: Throwable) {
                // Fall back to Keyguard confirm screen lock below.
            }
        }

        launchKeyguardConfirmCredential(keyId, reason, result)
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.P)
    private fun authenticateWithFrameworkBiometric(
        keyId: String,
        reason: String,
        result: MethodChannel.Result,
    ) {
        val builder = BiometricPrompt.Builder(this)
            .setTitle("PARABOLA Vault Security")
            .setDescription(reason)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_WEAK or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            )
        } else {
            @Suppress("DEPRECATION")
            builder.setDeviceCredentialAllowed(true)
        }

        val prompt = builder.build()
        val cancelSignal = CancellationSignal()
        val executor = mainExecutor
        var replied = false
        prompt.authenticate(
            cancelSignal,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                    if (replied) return
                    replied = true
                    val keyB64 = resolveOrCreateWrappedPlatformKey(keyId)
                    runOnUiThread { result.success(keyB64) }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                    if (replied) return
                    replied = true
                    if (errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS ||
                        errorCode == BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT
                    ) {
                        runOnUiThread { launchKeyguardConfirmCredential(keyId, reason, result) }
                    } else {
                        runOnUiThread { result.success(null) }
                    }
                }

                override fun onAuthenticationFailed() {
                    // System UI keeps dialog open until cancelled or max retries.
                }
            }
        )
    }

    private fun launchKeyguardConfirmCredential(
        keyId: String,
        reason: String,
        result: MethodChannel.Result,
    ) {
        if (pendingCredentialResult != null) {
            result.success(null)
            return
        }
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        @Suppress("DEPRECATION")
        val confirmIntent = km?.createConfirmDeviceCredentialIntent("PARABOLA Vault Security", reason)
        if (confirmIntent == null) {
            result.success(null)
            return
        }
        pendingCredentialResult = result
        pendingCredentialKeyId = keyId
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(confirmIntent, REQ_CONFIRM_CREDENTIAL)
        } catch (_: Throwable) {
            pendingCredentialResult = null
            pendingCredentialKeyId = null
            result.success(null)
        }
    }

    private fun getOrCreateKeystoreWrapKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore")
        ks.load(null)
        val existing = ks.getKey(VAULT_KEYSTORE_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            VAULT_KEYSTORE_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        gen.init(spec)
        return gen.generateKey()
    }

    private fun resolveOrCreateWrappedPlatformKey(keyId: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        return try {
            val prefs = getSharedPreferences(VAULT_KEYS_PREFS_NAME, Context.MODE_PRIVATE)
            val prefKey = "wrapped_${keyId.trim().ifEmpty { "default" }}"
            val wrapKey = getOrCreateKeystoreWrapKey()
            val stored = prefs.getString(prefKey, null)
            if (!stored.isNullOrBlank() && stored.contains(":")) {
                val parts = stored.split(":", limit = 2)
                val iv = Base64.decode(parts[0], Base64.NO_WRAP)
                val ct = Base64.decode(parts[1], Base64.NO_WRAP)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, wrapKey, GCMParameterSpec(128, iv))
                val rawKey = cipher.doFinal(ct)
                return Base64.encodeToString(rawKey, Base64.NO_WRAP)
            }
            val rawKey = ByteArray(32)
            SecureRandom().nextBytes(rawKey)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, wrapKey)
            val ct = cipher.doFinal(rawKey)
            val blob = Base64.encodeToString(cipher.iv, Base64.NO_WRAP) +
                ":" + Base64.encodeToString(ct, Base64.NO_WRAP)
            prefs.edit().putString(prefKey, blob).apply()
            Base64.encodeToString(rawKey, Base64.NO_WRAP)
        } catch (_: Throwable) {
            null
        }
    }

    private fun deletePlatformKey(keyId: String): Boolean {
        return try {
            val prefs = getSharedPreferences(VAULT_KEYS_PREFS_NAME, Context.MODE_PRIVATE)
            val prefKey = "wrapped_${keyId.trim().ifEmpty { "default" }}"
            prefs.edit().remove(prefKey).apply()
            true
        } catch (_: Throwable) {
            false
        }
    }

    // MARK: - Scheduled Notifications (AlarmManager)
    // Arming, persistence and boot re-arming live in ParabolaAlertReceiver so
    // ParabolaBootReceiver can restore alarms without an Activity.

    private fun scheduleLocalAlertNotification(
        notificationId: Int,
        title: String,
        body: String,
        triggerAtEpochMs: Long,
        deepLinkUri: String?,
        alertId: String?,
    ): Boolean = ParabolaAlertReceiver.schedule(
        this, notificationId, title, body, triggerAtEpochMs, deepLinkUri, alertId,
    )

    private fun cancelScheduledAlertNotification(notificationId: Int): Boolean =
        ParabolaAlertReceiver.cancel(this, notificationId)

    private fun cancelAllScheduledAlertNotifications(): Boolean =
        ParabolaAlertReceiver.cancelAll(this)

    private fun notificationPermissionStatus(): Map<String, Any> = mapOf(
        "granted" to ParabolaAlertReceiver.canPostNotifications(this),
        "runtimePermissionRequired" to (Build.VERSION.SDK_INT >= 33),
    )

    /**
     * Asks for POST_NOTIFICATIONS (Android 13+) and answers once the user has
     * responded, so the bus never posts into a missing permission.
     */
    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(notificationPermissionStatus())
            return
        }
        if (pendingNotificationPermResult != null) {
            result.success(notificationPermissionStatus())
            return
        }
        pendingNotificationPermResult = result
        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIFICATIONS)
    }

    private fun openNotificationSettings(): Boolean {
        return try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                }
            } else {
                Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                }
            }
            startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: Throwable) {
            false
        }
    }

    // MARK: - Android System Contacts Import & Export

    private fun getContactsCapabilities(): Map<String, Any> {
        return mapOf(
            "supported" to true,
            "canImport" to true,
            "canExport" to true,
            "hasReadPermission" to (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_CONTACTS
            ) == PackageManager.PERMISSION_GRANTED),
            "hasWritePermission" to (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_CONTACTS
            ) == PackageManager.PERMISSION_GRANTED),
            "supportsVCardFallback" to true,
        )
    }

    private fun pickSystemContact(result: MethodChannel.Result) {
        if (pendingPickContactResult != null) {
            result.success(null)
            return
        }
        pendingPickContactResult = result
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CONTACTS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.READ_CONTACTS),
                REQ_CONTACTS_PERM
            )
            return
        }
        launchContactPicker()
    }

    private fun launchContactPicker() {
        try {
            val pickIntent = Intent(Intent.ACTION_PICK, ContactsContract.Contacts.CONTENT_URI)
            @Suppress("DEPRECATION")
            startActivityForResult(pickIntent, REQ_PICK_CONTACT)
        } catch (_: Throwable) {
            val cb = pendingPickContactResult
            pendingPickContactResult = null
            cb?.success(null)
        }
    }

    private fun readContactFromUri(contactUri: Uri): Map<String, Any?>? {
        return try {
            var contactId: String? = null
            var displayName: String? = null
            contentResolver.query(
                contactUri,
                arrayOf(ContactsContract.Contacts._ID, ContactsContract.Contacts.DISPLAY_NAME_PRIMARY),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idIdx = cursor.getColumnIndex(ContactsContract.Contacts._ID)
                    val nameIdx = cursor.getColumnIndex(ContactsContract.Contacts.DISPLAY_NAME_PRIMARY)
                    if (idIdx >= 0) contactId = cursor.getString(idIdx)
                    if (nameIdx >= 0) displayName = cursor.getString(nameIdx)
                }
            }
            val cid = contactId ?: return null

            var phone: String? = null
            var email: String? = null
            var street: String? = null
            var city: String? = null
            var region: String? = null
            var postalCode: String? = null
            var country: String? = null
            var organization: String? = null
            var note: String? = null
            var birthday: String? = null

            val projection = arrayOf(
                ContactsContract.Data.MIMETYPE,
                ContactsContract.Data.DATA1,
                ContactsContract.Data.DATA2,
                ContactsContract.Data.DATA4,
                ContactsContract.Data.DATA7,
                ContactsContract.Data.DATA8,
                ContactsContract.Data.DATA9,
                ContactsContract.Data.DATA10
            )
            contentResolver.query(
                ContactsContract.Data.CONTENT_URI,
                projection,
                "${ContactsContract.Data.CONTACT_ID} = ?",
                arrayOf(cid),
                null
            )?.use { c ->
                val mimeIdx = c.getColumnIndex(ContactsContract.Data.MIMETYPE)
                val d1Idx = c.getColumnIndex(ContactsContract.Data.DATA1)
                val d2Idx = c.getColumnIndex(ContactsContract.Data.DATA2)
                val d4Idx = c.getColumnIndex(ContactsContract.Data.DATA4)
                val d7Idx = c.getColumnIndex(ContactsContract.Data.DATA7)
                val d8Idx = c.getColumnIndex(ContactsContract.Data.DATA8)
                val d9Idx = c.getColumnIndex(ContactsContract.Data.DATA9)
                val d10Idx = c.getColumnIndex(ContactsContract.Data.DATA10)
                while (c.moveToNext()) {
                    val mime = if (mimeIdx >= 0) c.getString(mimeIdx) else continue
                    when (mime) {
                        ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE -> {
                            if (phone == null && d1Idx >= 0) phone = c.getString(d1Idx)?.trim()
                        }
                        ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE -> {
                            if (email == null && d1Idx >= 0) email = c.getString(d1Idx)?.trim()
                        }
                        ContactsContract.CommonDataKinds.StructuredPostal.CONTENT_ITEM_TYPE -> {
                            if (street == null && d4Idx >= 0) street = c.getString(d4Idx)?.trim()
                            if (city == null && d7Idx >= 0) city = c.getString(d7Idx)?.trim()
                            if (region == null && d8Idx >= 0) region = c.getString(d8Idx)?.trim()
                            if (postalCode == null && d9Idx >= 0) postalCode = c.getString(d9Idx)?.trim()
                            if (country == null && d10Idx >= 0) country = c.getString(d10Idx)?.trim()
                        }
                        ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE -> {
                            if (organization == null && d1Idx >= 0) organization = c.getString(d1Idx)?.trim()
                        }
                        ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE -> {
                            if (note == null && d1Idx >= 0) note = c.getString(d1Idx)?.trim()
                        }
                        ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE -> {
                            val eventType = if (d2Idx >= 0) c.getInt(d2Idx) else -1
                            if (birthday == null &&
                                eventType == ContactsContract.CommonDataKinds.Event.TYPE_BIRTHDAY &&
                                d1Idx >= 0
                            ) {
                                birthday = c.getString(d1Idx)?.trim()
                            }
                        }
                    }
                }
            }

            mapOf(
                "fullName" to (displayName ?: ""),
                "phone" to phone,
                "email" to email,
                "streetAddress" to street,
                "city" to city,
                "region" to region,
                "postalCode" to postalCode,
                "country" to country,
                "organization" to organization,
                "notes" to note,
                "birthday" to birthday,
            )
        } catch (_: Throwable) {
            null
        }
    }

    private fun exportToSystemContacts(
        contactMap: Map<String, Any?>,
        result: MethodChannel.Result,
    ) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CONTACTS)
            == PackageManager.PERMISSION_GRANTED
        ) {
            Thread {
                val ok = insertContactIntoSystemStore(contactMap)
                runOnUiThread { result.success(ok) }
            }.start()
            return
        }
        if (pendingExportContactResult == null) {
            pendingExportContactResult = result
            pendingExportContactMap = contactMap
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.WRITE_CONTACTS),
                REQ_CONTACTS_PERM
            )
        } else {
            result.success(openInsertContactActivity(contactMap))
        }
    }

    private fun insertContactIntoSystemStore(contactMap: Map<String, Any?>): Boolean {
        return try {
            val fullName = (contactMap["fullName"] as? String)?.trim().orEmpty()
            val phone = (contactMap["phone"] as? String)?.trim().orEmpty()
            val email = (contactMap["email"] as? String)?.trim().orEmpty()
            val street = (contactMap["streetAddress"] as? String)?.trim().orEmpty()
            val city = (contactMap["city"] as? String)?.trim().orEmpty()
            val region = (contactMap["region"] as? String)?.trim().orEmpty()
            val postalCode = (contactMap["postalCode"] as? String)?.trim().orEmpty()
            val country = (contactMap["country"] as? String)?.trim().orEmpty()
            val org = (contactMap["organization"] as? String)?.trim().orEmpty()
            val notes = (contactMap["notes"] as? String)?.trim().orEmpty()

            val ops = ArrayList<ContentProviderOperation>()
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.RawContacts.CONTENT_URI)
                    .withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, null)
                    .withValue(ContactsContract.RawContacts.ACCOUNT_NAME, null)
                    .build()
            )
            if (fullName.isNotEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE
                        )
                        .withValue(
                            ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME,
                            fullName
                        )
                        .build()
                )
            }
            if (phone.isNotEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE
                        )
                        .withValue(ContactsContract.CommonDataKinds.Phone.NUMBER, phone)
                        .withValue(
                            ContactsContract.CommonDataKinds.Phone.TYPE,
                            ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE
                        )
                        .build()
                )
            }
            if (email.isNotEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE
                        )
                        .withValue(ContactsContract.CommonDataKinds.Email.DATA, email)
                        .withValue(
                            ContactsContract.CommonDataKinds.Email.TYPE,
                            ContactsContract.CommonDataKinds.Email.TYPE_HOME
                        )
                        .build()
                )
            }
            if (street.isNotEmpty() || city.isNotEmpty() || region.isNotEmpty() ||
                postalCode.isNotEmpty() || country.isNotEmpty()
            ) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.StructuredPostal.CONTENT_ITEM_TYPE
                        )
                        .withValue(ContactsContract.CommonDataKinds.StructuredPostal.STREET, street)
                        .withValue(ContactsContract.CommonDataKinds.StructuredPostal.CITY, city)
                        .withValue(ContactsContract.CommonDataKinds.StructuredPostal.REGION, region)
                        .withValue(
                            ContactsContract.CommonDataKinds.StructuredPostal.POSTCODE,
                            postalCode
                        )
                        .withValue(ContactsContract.CommonDataKinds.StructuredPostal.COUNTRY, country)
                        .build()
                )
            }
            if (org.isNotEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Organization.CONTENT_ITEM_TYPE
                        )
                        .withValue(ContactsContract.CommonDataKinds.Organization.COMPANY, org)
                        .build()
                )
            }
            if (notes.isNotEmpty()) {
                ops.add(
                    ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                        .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                        .withValue(
                            ContactsContract.Data.MIMETYPE,
                            ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE
                        )
                        .withValue(ContactsContract.CommonDataKinds.Note.NOTE, notes)
                        .build()
                )
            }
            contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun openInsertContactActivity(contactMap: Map<String, Any?>): Boolean {
        return try {
            val intent = Intent(ContactsContract.Intents.Insert.ACTION).apply {
                type = ContactsContract.RawContacts.CONTENT_TYPE
                (contactMap["fullName"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                    putExtra(ContactsContract.Intents.Insert.NAME, it)
                }
                (contactMap["phone"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                    putExtra(ContactsContract.Intents.Insert.PHONE, it)
                }
                (contactMap["email"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                    putExtra(ContactsContract.Intents.Insert.EMAIL, it)
                }
                (contactMap["organization"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                    putExtra(ContactsContract.Intents.Insert.COMPANY, it)
                }
                (contactMap["notes"] as? String)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                    putExtra(ContactsContract.Intents.Insert.NOTES, it)
                }
                val postalParts = listOfNotNull(
                    (contactMap["streetAddress"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
                    (contactMap["city"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
                    (contactMap["region"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
                    (contactMap["postalCode"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
                    (contactMap["country"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
                )
                if (postalParts.isNotEmpty()) {
                    putExtra(ContactsContract.Intents.Insert.POSTAL, postalParts.joinToString(", "))
                }
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun requestPinAppWidget(sizeFamily: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val mgr = getSystemService(AppWidgetManager::class.java) ?: return false
        if (!mgr.isRequestPinAppWidgetSupported) return false
        val cls = when (sizeFamily) {
            "small" -> ParabolaSmallWidgetProvider::class.java
            "large" -> ParabolaLargeWidgetProvider::class.java
            else -> ParabolaMediumWidgetProvider::class.java
        }
        return try {
            mgr.requestPinAppWidget(ComponentName(this, cls), null, null)
        } catch (_: Throwable) {
            false
        }
    }

    private fun speakText(text: String, lang: String?) {
        if (text.isEmpty()) return
        val say = { engine: android.speech.tts.TextToSpeech ->
            if (!lang.isNullOrBlank()) {
                // Missing voice data keeps the default voice rather than staying silent.
                val r = engine.setLanguage(java.util.Locale.forLanguageTag(lang))
                if (r == android.speech.tts.TextToSpeech.LANG_MISSING_DATA ||
                    r == android.speech.tts.TextToSpeech.LANG_NOT_SUPPORTED
                ) engine.setLanguage(java.util.Locale.getDefault())
            }
            engine.speak(text, android.speech.tts.TextToSpeech.QUEUE_FLUSH, null, "parabola_answer")
        }
        val engine = tts
        if (engine != null) {
            say(engine)
            return
        }
        var created: android.speech.tts.TextToSpeech? = null
        created = android.speech.tts.TextToSpeech(applicationContext) { status ->
            if (status == android.speech.tts.TextToSpeech.SUCCESS) {
                created?.let(say)
            }
        }
        tts = created
    }
}
