package org.deptoftheunseen.PARABOLA

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.graphics.drawable.GradientDrawable
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import java.io.File
import java.io.FileOutputStream
import java.util.EnumMap
import java.util.concurrent.atomic.AtomicBoolean

class QrScannerActivity : Activity() {
    companion object {
        private const val REQ_CAMERA_PERM = 4001
        private const val REQ_PICK_IMAGE = 4002
        const val EXTRA_PAYLOADS = "payloads"
        const val EXTRA_FALLBACK_IMAGE_PATH = "fallback_image_path"
        private val MULTIPART_REGEX = Regex("^parabola://v1/p/(\\d+)/(\\d+)/([0-9a-f]{8})/(.+)$")
    }

    private lateinit var textureView: TextureView
    private lateinit var statusText: TextView
    private lateinit var subStatusText: TextView
    private lateinit var progressBar: ProgressBar
    private lateinit var torchBtn: Button
    private lateinit var permissionFallback: LinearLayout

    private var cameraManager: CameraManager? = null
    private var cameraId: String? = null
    private var sensorOrientation: Int = 90
    private var previewWidth: Int = 1280
    private var previewHeight: Int = 720

    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var imageReader: ImageReader? = null

    private var hasFlash: Boolean = false
    private var torchEnabled: Boolean = false
    private var completed: Boolean = false

    private val isDecoding = AtomicBoolean(false)
    private var lastDecodeAttemptMs: Long = 0L
    private var frameCounter: Int = 0

    private var activeMultipartHash: String? = null
    private var activeMultipartTotal: Int = 0
    private val capturedMultipartFrames = linkedMapOf<Int, String>()

    private val qrReader = QRCodeReader()
    private val decodeHints: Map<DecodeHintType, Any> = EnumMap<DecodeHintType, Any>(DecodeHintType::class.java).apply {
        put(DecodeHintType.TRY_HARDER, true)
        put(DecodeHintType.CHARACTER_SET, "UTF-8")
        put(DecodeHintType.POSSIBLE_FORMATS, listOf(BarcodeFormat.QR_CODE))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cameraManager = getSystemService(Context.CAMERA_SERVICE) as? CameraManager
        buildUi()
        ensureCameraPermissionOrFallback()
    }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        v.toFloat(),
        resources.displayMetrics
    ).toInt()

    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#070B12"))
        }

        textureView = TextureView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
            surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
                    applyPreviewTransform(width, height)
                    tryOpenCameraIfPermitted()
                }

                override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {
                    applyPreviewTransform(width, height)
                }

                override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
                    closeCamera()
                    return true
                }

                override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {}
            }
        }
        root.addView(textureView)

        val reticle = ScannerOverlayView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }
        root.addView(reticle)

        // Top controls bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(38), dp(16), dp(12))
            setBackgroundColor(Color.parseColor("#AA070B12"))
        }
        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        titleCol.addView(TextView(this).apply {
            text = "PARABOLA QR SCANNER"
            setTextColor(Color.parseColor("#EDF2FA"))
            textSize = 15f
            paint.isFakeBoldText = true
            letterSpacing = 0.08f
        })
        titleCol.addView(TextView(this).apply {
            text = "Point at single or animated case QR"
            setTextColor(Color.parseColor("#8E9BB5"))
            textSize = 12f
        })
        topBar.addView(titleCol)

        torchBtn = styledActionButton("FLASH", Color.parseColor("#172133"), Color.parseColor("#7CE0F4")) {
            toggleTorch()
        }.apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(8) }
        }
        topBar.addView(torchBtn)

        val closeBtn = styledActionButton("CLOSE", Color.parseColor("#172133"), Color.parseColor("#EDF2FA")) {
            setResult(RESULT_CANCELED)
            finish()
        }
        topBar.addView(closeBtn)

        root.addView(topBar, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
            Gravity.TOP
        ))

        // Bottom status + pick image bar
        val bottomCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(18), dp(16), dp(18), dp(24))
            setBackgroundColor(Color.parseColor("#CC0A101B"))
        }

        statusText = TextView(this).apply {
            text = "Align QR code inside frame"
            setTextColor(Color.parseColor("#EDF2FA"))
            textSize = 14f
            paint.isFakeBoldText = true
        }
        bottomCard.addView(statusText)

        subStatusText = TextView(this).apply {
            text = "Supports compressed chart & animated multipart case QR streams"
            setTextColor(Color.parseColor("#8E9BB5"))
            textSize = 12f
            setPadding(0, dp(4), 0, dp(8))
        }
        bottomCard.addView(subStatusText)

        progressBar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            visibility = View.GONE
            max = 100
            progress = 0
            setPadding(0, dp(4), 0, dp(10))
        }
        bottomCard.addView(progressBar)

        val pickBtn = styledActionButton("PICK QR IMAGE FROM DEVICE", Color.parseColor("#5E8BFF"), Color.WHITE) {
            launchImagePicker()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
            )
        }
        bottomCard.addView(pickBtn)

        root.addView(bottomCard, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
            Gravity.BOTTOM
        ))

        // Camera permission denied / unavailable fallback
        permissionFallback = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(28), dp(28), dp(28))
            setBackgroundColor(Color.parseColor("#E6070B12"))
            visibility = View.GONE
        }
        permissionFallback.addView(TextView(this).apply {
            text = "Camera Access Needed for Live Scan"
            setTextColor(Color.parseColor("#EDF2FA"))
            textSize = 16f
            paint.isFakeBoldText = true
            gravity = Gravity.CENTER
        })
        permissionFallback.addView(TextView(this).apply {
            text = "Grant camera permission to scan PARABOLA QR codes live, or pick a saved QR screenshot directly from your device."
            setTextColor(Color.parseColor("#8E9BB5"))
            textSize = 13f
            gravity = Gravity.CENTER
            setPadding(0, dp(10), 0, dp(18))
        })
        permissionFallback.addView(styledActionButton("PICK QR IMAGE", Color.parseColor("#5E8BFF"), Color.WHITE) {
            launchImagePicker()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(dp(240), ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(10)
            }
        })
        permissionFallback.addView(styledActionButton("GRANT CAMERA PERMISSION", Color.parseColor("#172133"), Color.parseColor("#7CE0F4")) {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
            }
            startActivity(intent)
        }.apply {
            layoutParams = LinearLayout.LayoutParams(dp(240), ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(10)
            }
        })
        permissionFallback.addView(styledActionButton("CANCEL", Color.parseColor("#172133"), Color.parseColor("#8E9BB5")) {
            setResult(RESULT_CANCELED)
            finish()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(dp(240), ViewGroup.LayoutParams.WRAP_CONTENT)
        })

        root.addView(permissionFallback, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        ))

        setContentView(root)
    }

    private fun styledActionButton(label: String, bgColor: Int, fgColor: Int, onClick: () -> Unit): Button {
        return Button(this).apply {
            text = label
            setTextColor(fgColor)
            textSize = 12f
            paint.isFakeBoldText = true
            isAllCaps = false
            setPadding(dp(14), dp(10), dp(14), dp(10))
            background = GradientDrawable().apply {
                setColor(bgColor)
                cornerRadius = dp(10).toFloat()
                setStroke(dp(1), Color.parseColor("#33FFFFFF"))
            }
            setOnClickListener { onClick() }
        }
    }

    private fun ensureCameraPermissionOrFallback() {
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            permissionFallback.visibility = View.GONE
            if (textureView.isAvailable) {
                tryOpenCameraIfPermitted()
            }
        } else {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_CAMERA_PERM)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CAMERA_PERM) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                permissionFallback.visibility = View.GONE
                if (textureView.isAvailable) {
                    tryOpenCameraIfPermitted()
                }
            } else {
                permissionFallback.visibility = View.VISIBLE
            }
        }
    }

    override fun onResume() {
        super.onResume()
        startBackgroundThread()
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            permissionFallback.visibility = View.GONE
            if (textureView.isAvailable) {
                tryOpenCameraIfPermitted()
            }
        }
    }

    override fun onPause() {
        closeCamera()
        stopBackgroundThread()
        super.onPause()
    }

    private fun startBackgroundThread() {
        if (cameraThread == null) {
            cameraThread = HandlerThread("ParabolaCameraThread").also {
                it.start()
                cameraHandler = Handler(it.looper)
            }
        }
    }

    private fun stopBackgroundThread() {
        cameraThread?.quitSafely()
        try {
            cameraThread?.join()
        } catch (_: InterruptedException) {
        }
        cameraThread = null
        cameraHandler = null
    }

    private fun selectCamera(): String? {
        val mgr = cameraManager ?: return null
        val ids = mgr.cameraIdList
        var chosen: String? = null
        for (id in ids) {
            val chars = mgr.getCameraCharacteristics(id)
            val facing = chars.get(CameraCharacteristics.LENS_FACING)
            if (facing == CameraCharacteristics.LENS_FACING_BACK) {
                chosen = id
                break
            }
        }
        if (chosen == null && ids.isNotEmpty()) {
            chosen = ids[0]
        }
        if (chosen != null) {
            val chars = mgr.getCameraCharacteristics(chosen)
            sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
            hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val sizes = map?.getOutputSizes(SurfaceTexture::class.java)
            if (sizes != null && sizes.isNotEmpty()) {
                val target = sizes
                    .filter { it.width <= 1920 && it.height <= 1080 }
                    .maxByOrNull { minOf(it.width, 1280) * minOf(it.height, 960) }
                    ?: sizes[0]
                previewWidth = target.width
                previewHeight = target.height
            }
            runOnUiThread {
                torchBtn.visibility = if (hasFlash) View.VISIBLE else View.GONE
            }
        }
        return chosen
    }

    private fun applyPreviewTransform(viewWidth: Int, viewHeight: Int) {
        if (viewWidth <= 0 || viewHeight <= 0 || previewWidth <= 0 || previewHeight <= 0) return
        val matrix = Matrix()
        val viewRect = RectF(0f, 0f, viewWidth.toFloat(), viewHeight.toFloat())
        val rotated = sensorOrientation == 90 || sensorOrientation == 270
        val bufW = if (rotated) previewHeight.toFloat() else previewWidth.toFloat()
        val bufH = if (rotated) previewWidth.toFloat() else previewHeight.toFloat()
        val scale = maxOf(viewRect.width() / bufW, viewRect.height() / bufH)
        val scaledW = bufW * scale
        val scaledH = bufH * scale
        val dx = (viewRect.width() - scaledW) / 2f
        val dy = (viewRect.height() - scaledH) / 2f
        matrix.setScale(scaledW / viewRect.width(), scaledH / viewRect.height(), 0f, 0f)
        matrix.postTranslate(dx, dy)
        textureView.setTransform(matrix)
    }

    private fun tryOpenCameraIfPermitted() {
        if (completed || cameraDevice != null) return
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) return
        startBackgroundThread()
        val mgr = cameraManager ?: return
        val id = selectCamera() ?: run {
            runOnUiThread { permissionFallback.visibility = View.VISIBLE }
            return
        }
        cameraId = id

        val analysisW = minOf(previewWidth, 1280)
        val analysisH = minOf(previewHeight, 960)
        imageReader = ImageReader.newInstance(analysisW, analysisH, android.graphics.ImageFormat.YUV_420_888, 2).apply {
            setOnImageAvailableListener({ reader ->
                val img = try {
                    reader.acquireLatestImage()
                } catch (_: Throwable) {
                    null
                } ?: return@setOnImageAvailableListener

                try {
                    val now = System.currentTimeMillis()
                    if (!completed && now - lastDecodeAttemptMs >= 110 && isDecoding.compareAndSet(false, true)) {
                        lastDecodeAttemptMs = now
                        try {
                            decodeCameraImage(img)
                        } finally {
                            isDecoding.set(false)
                        }
                    }
                } finally {
                    img.close()
                }
            }, cameraHandler)
        }

        try {
            mgr.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    cameraDevice = camera
                    createCaptureSession()
                }

                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    cameraDevice = null
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    cameraDevice = null
                    runOnUiThread {
                        statusText.text = "Camera unavailable (code $error)"
                        permissionFallback.visibility = View.VISIBLE
                    }
                }
            }, cameraHandler)
        } catch (_: SecurityException) {
            runOnUiThread { permissionFallback.visibility = View.VISIBLE }
        } catch (_: Throwable) {
            runOnUiThread { permissionFallback.visibility = View.VISIBLE }
        }
    }

    private fun createCaptureSession() {
        val cam = cameraDevice ?: return
        val st = textureView.surfaceTexture ?: return
        val reader = imageReader ?: return
        st.setDefaultBufferSize(previewWidth, previewHeight)
        runOnUiThread { applyPreviewTransform(textureView.width, textureView.height) }

        val previewSurface = Surface(st)
        val targets = listOf(previewSurface, reader.surface)

        try {
            previewBuilder = cam.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(previewSurface)
                addTarget(reader.surface)
                set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
                if (torchEnabled && hasFlash) {
                    set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                }
            }

            @Suppress("DEPRECATION")
            cam.createCaptureSession(targets, object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (cameraDevice == null) return
                    captureSession = session
                    val req = previewBuilder?.build() ?: return
                    try {
                        session.setRepeatingRequest(req, null, cameraHandler)
                    } catch (_: Throwable) {
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {}
            }, cameraHandler)
        } catch (_: Throwable) {
        }
    }

    private fun toggleTorch() {
        if (!hasFlash) return
        torchEnabled = !torchEnabled
        torchBtn.text = if (torchEnabled) "FLASH ON" else "FLASH"
        val builder = previewBuilder ?: return
        val session = captureSession ?: return
        try {
            builder.set(
                CaptureRequest.FLASH_MODE,
                if (torchEnabled) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF
            )
            session.setRepeatingRequest(builder.build(), null, cameraHandler)
        } catch (_: Throwable) {
        }
    }

    private fun closeCamera() {
        try {
            captureSession?.close()
        } catch (_: Throwable) {
        }
        captureSession = null
        try {
            cameraDevice?.close()
        } catch (_: Throwable) {
        }
        cameraDevice = null
        try {
            imageReader?.close()
        } catch (_: Throwable) {
        }
        imageReader = null
    }

    private fun decodeCameraImage(image: android.media.Image) {
        val plane = image.planes.firstOrNull() ?: return
        val w = image.width
        val h = image.height
        val rowStride = plane.rowStride
        val pixelStride = plane.pixelStride
        val buf = plane.buffer
        val yData = ByteArray(w * h)
        if (pixelStride == 1 && rowStride == w) {
            buf.get(yData)
        } else {
            val rowBuf = ByteArray(rowStride)
            for (y in 0 until h) {
                val rem = buf.remaining()
                val toRead = minOf(rowStride, rem)
                if (toRead <= 0) break
                buf.get(rowBuf, 0, toRead)
                if (pixelStride == 1) {
                    System.arraycopy(rowBuf, 0, yData, y * w, minOf(w, toRead))
                } else {
                    for (x in 0 until w) {
                        val idx = x * pixelStride
                        if (idx < toRead) yData[y * w + x] = rowBuf[idx]
                    }
                }
            }
        }

        frameCounter++
        val source: LuminanceSource = if (frameCounter % 3 == 0) {
            PlanarYUVLuminanceSource(yData, w, h, 0, 0, w, h, false)
        } else {
            val side = (minOf(w, h) * 0.78).toInt().coerceAtLeast(16)
            val left = ((w - side) / 2).coerceAtLeast(0)
            val top = ((h - side) / 2).coerceAtLeast(0)
            PlanarYUVLuminanceSource(yData, w, h, left, top, side, side, false)
        }

        val text = decodeZxingSource(source) ?: return
        runOnUiThread { handleDecodedText(text) }
    }

    private fun decodeZxingSource(source: LuminanceSource): String? {
        try {
            val bitmap = BinaryBitmap(HybridBinarizer(source))
            return qrReader.decode(bitmap, decodeHints).text
        } catch (_: Throwable) {
        } finally {
            qrReader.reset()
        }
        try {
            val invBitmap = BinaryBitmap(HybridBinarizer(source.invert()))
            return qrReader.decode(invBitmap, decodeHints).text
        } catch (_: Throwable) {
        } finally {
            qrReader.reset()
        }
        return null
    }

    private fun handleDecodedText(rawText: String) {
        if (completed) return
        val trimmed = rawText.trim()
        if (trimmed.isEmpty()) return

        val m = MULTIPART_REGEX.matchEntire(trimmed)
        if (m == null) {
            completed = true
            textureView.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
            val res = Intent().apply {
                putStringArrayListExtra(EXTRA_PAYLOADS, arrayListOf(trimmed))
            }
            setResult(RESULT_OK, res)
            finish()
            return
        }

        val idx = m.groupValues[1].toIntOrNull() ?: return
        val total = m.groupValues[2].toIntOrNull() ?: return
        val hash8 = m.groupValues[3]
        if (total <= 0 || idx <= 0 || idx > total) return

        if (activeMultipartHash != hash8 || activeMultipartTotal != total) {
            activeMultipartHash = hash8
            activeMultipartTotal = total
            capturedMultipartFrames.clear()
        }

        val isNew = !capturedMultipartFrames.containsKey(idx)
        capturedMultipartFrames[idx] = trimmed
        if (isNew) {
            textureView.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        }

        val count = capturedMultipartFrames.size
        progressBar.visibility = View.VISIBLE
        progressBar.progress = ((count * 100) / total).coerceIn(0, 100)
        statusText.text = "Animated QR: captured $count of $total frames"
        subStatusText.text = "Keep camera aimed while frames cycle (hash $hash8)"

        if (count >= total) {
            val ordered = ArrayList<String>(total)
            for (i in 1..total) {
                capturedMultipartFrames[i]?.let { ordered.add(it) }
            }
            if (ordered.size == total) {
                completed = true
                textureView.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
                val res = Intent().apply {
                    putStringArrayListExtra(EXTRA_PAYLOADS, ordered)
                }
                setResult(RESULT_OK, res)
                finish()
            }
        }
    }

    private fun launchImagePicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
        }
        startActivityForResult(intent, REQ_PICK_IMAGE)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_IMAGE && resultCode == RESULT_OK) {
            val uri = data?.data ?: return
            Thread {
                val decoded = tryDecodeBitmapUri(uri)
                if (decoded != null) {
                    runOnUiThread { handleDecodedText(decoded) }
                    return@Thread
                }
                val stagedPath = stagePickedImageFallback(uri)
                runOnUiThread {
                    if (stagedPath != null) {
                        completed = true
                        val res = Intent().apply {
                            putExtra(EXTRA_FALLBACK_IMAGE_PATH, stagedPath)
                        }
                        setResult(RESULT_OK, res)
                        finish()
                    } else {
                        statusText.text = "Could not read selected image"
                    }
                }
            }.start()
        }
    }

    private fun tryDecodeBitmapUri(uri: Uri): String? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            val maxDim = maxOf(bounds.outWidth, bounds.outHeight)
            while (maxDim / sample > 1600) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val bmp: Bitmap = contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, opts)
            } ?: return null

            val w = bmp.width
            val h = bmp.height
            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            bmp.recycle()
            decodeZxingSource(RGBLuminanceSource(w, h, pixels))
        } catch (_: Throwable) {
            null
        }
    }

    private fun stagePickedImageFallback(uri: Uri): String? {
        return try {
            var name = "qr_image.png"
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val n = c.getString(idx)
                        if (!n.isNullOrBlank()) name = n.replace(Regex("[/\\\\]"), "_")
                    }
                }
            }
            val dir = File(cacheDir, "picked_qr/${System.nanoTime()}").apply { mkdirs() }
            val dest = File(dir, name)
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(dest).use { output -> input.copyTo(output) }
            }
            dest.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    private class ScannerOverlayView(context: Context) : View(context) {
        private val dimPaint = Paint().apply {
            color = Color.parseColor("#88070B12")
            style = Paint.Style.FILL
        }
        private val clearPaint = Paint().apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
        }
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#7CE0F4")
            style = Paint.Style.STROKE
            strokeWidth = 5f
        }
        private val cornerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#5E8BFF")
            style = Paint.Style.STROKE
            strokeWidth = 9f
            strokeCap = Paint.Cap.ROUND
        }

        init {
            setLayerType(LAYER_TYPE_HARDWARE, null)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            val boxSize = (minOf(w, h) * 0.68f).coerceIn(220f, 640f)
            val left = (w - boxSize) / 2f
            val top = (h - boxSize) / 2f
            val rect = RectF(left, top, left + boxSize, top + boxSize)

            canvas.drawRect(0f, 0f, w, h, dimPaint)
            canvas.drawRoundRect(rect, 24f, 24f, clearPaint)
            borderPaint.alpha = 110
            canvas.drawRoundRect(rect, 24f, 24f, borderPaint)

            val cLen = boxSize * 0.14f
            val corners = Path().apply {
                // Top-left
                moveTo(left, top + cLen); lineTo(left, top + 18f)
                quadTo(left, top, left + 18f, top); lineTo(left + cLen, top)
                // Top-right
                moveTo(left + boxSize - cLen, top); lineTo(left + boxSize - 18f, top)
                quadTo(left + boxSize, top, left + boxSize, top + 18f); lineTo(left + boxSize, top + cLen)
                // Bottom-left
                moveTo(left, top + boxSize - cLen); lineTo(left, top + boxSize - 18f)
                quadTo(left, top + boxSize, left + 18f, top + boxSize); lineTo(left + cLen, top + boxSize)
                // Bottom-right
                moveTo(left + boxSize - cLen, top + boxSize); lineTo(left + boxSize - 18f, top + boxSize)
                quadTo(left + boxSize, top + boxSize, left + boxSize, top + boxSize - 18f)
                lineTo(left + boxSize, top + boxSize - cLen)
            }
            canvas.drawPath(corners, cornerPaint)
        }
    }
}
