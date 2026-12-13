package science.deptoftheunseen.parabola

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.os.Handler
import android.os.Looper
import android.view.Surface
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/**
 * Isolated AR Camera + Rotation-Vector attitude bridge for Planetarium AR mode.
 * Any missing hardware, denied permission, or sensor fault degrades safely
 * without disturbing other PARABOLA screens or lifecycle flows.
 */
class ParabolaArSkyBridge(
    private val activity: Activity,
    private val flutterEngine: FlutterEngine,
) : SensorEventListener {

    companion object {
        private const val METHOD_CHANNEL = "science.deptoftheunseen.parabola/ar_sky"
        private const val EVENT_CHANNEL = "science.deptoftheunseen.parabola/ar_sky/attitude"
        private const val REQ_AR_CAMERA = 4101
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var sensorManager: SensorManager? = null
    private var rotationSensor: Sensor? = null
    private var eventSink: EventChannel.EventSink? = null

    private var surfaceEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var previewSurface: Surface? = null

    private val rotMatrix = FloatArray(9)
    private val remappedMatrix = FloatArray(9)
    private val orientation = FloatArray(3)
    private var lastEmitNs: Long = 0L

    fun register() {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                onMethodCall(call, result)
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    startSensors()
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    stopSensors()
                }
            })
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startArSky" -> startArSky(result)
            "stopArSky" -> {
                stopAll()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun startArSky(result: MethodChannel.Result) {
        try {
            val sensorsOk = ensureSensorMetadata()
            val hasPerm = ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.CAMERA,
            ) == PackageManager.PERMISSION_GRANTED

            if (!hasPerm) {
                ActivityCompat.requestPermissions(
                    activity,
                    arrayOf(Manifest.permission.CAMERA),
                    REQ_AR_CAMERA,
                )
                result.success(
                    mapOf(
                        "hasCamera" to false,
                        "hasSensors" to sensorsOk,
                        "status" to if (sensorsOk) {
                            "Camera permission requested • Motion AR active"
                        } else {
                            "Camera permission requested • Manual Aim active"
                        },
                    ),
                )
                return
            }

            val texId = openBackCameraPreview()
            result.success(
                mapOf(
                    "textureId" to texId,
                    "hasCamera" to (texId != null),
                    "hasSensors" to sensorsOk,
                    "status" to if (texId != null && sensorsOk) {
                        "Live Camera + Gyro AR"
                    } else if (texId != null) {
                        "Live Camera (Touch to Aim)"
                    } else {
                        "Simulated Optical View"
                    },
                ),
            )
        } catch (t: Throwable) {
            result.success(
                mapOf(
                    "hasCamera" to false,
                    "hasSensors" to false,
                    "status" to "Simulated AR Fallback (${t.javaClass.simpleName})",
                ),
            )
        }
    }

    private fun ensureSensorMetadata(): Boolean {
        val sm = sensorManager
            ?: (activity.getSystemService(Context.SENSOR_SERVICE) as? SensorManager)
        sensorManager = sm
        val sensor = sm?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        rotationSensor = sensor
        return sensor != null
    }

    private fun startSensors() {
        try {
            if (!ensureSensorMetadata()) return
            rotationSensor?.let {
                sensorManager?.registerListener(
                    this,
                    it,
                    SensorManager.SENSOR_DELAY_UI,
                )
            }
        } catch (_: Throwable) {
        }
    }

    private fun stopSensors() {
        try {
            sensorManager?.unregisterListener(this)
        } catch (_: Throwable) {
        }
    }

    @SuppressLint("MissingPermission")
    private fun openBackCameraPreview(): Long? {
        val camMgr = activity.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            ?: return null
        val backId = camMgr.cameraIdList.firstOrNull { id ->
            val facing = camMgr.getCameraCharacteristics(id)
                .get(CameraCharacteristics.LENS_FACING)
            facing == CameraCharacteristics.LENS_FACING_BACK
        } ?: camMgr.cameraIdList.firstOrNull() ?: return null

        stopCameraOnly()
        val entry = flutterEngine.renderer.createSurfaceTexture()
        entry.surfaceTexture().setDefaultBufferSize(1280, 720)
        val surface = Surface(entry.surfaceTexture())
        surfaceEntry = entry
        previewSurface = surface

        camMgr.openCamera(
            backId,
            object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    cameraDevice = camera
                    try {
                        val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                        req.addTarget(surface)
                        @Suppress("DEPRECATION")
                        camera.createCaptureSession(
                            listOf(surface),
                            object : CameraCaptureSession.StateCallback() {
                                override fun onConfigured(session: CameraCaptureSession) {
                                    captureSession = session
                                    try {
                                        session.setRepeatingRequest(req.build(), null, mainHandler)
                                    } catch (_: Throwable) {
                                    }
                                }

                                override fun onConfigureFailed(session: CameraCaptureSession) {}
                            },
                            mainHandler,
                        )
                    } catch (_: Throwable) {
                    }
                }

                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    cameraDevice = null
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    cameraDevice = null
                }
            },
            mainHandler,
        )
        return entry.id()
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type != Sensor.TYPE_ROTATION_VECTOR) return
        val now = System.nanoTime()
        if (now - lastEmitNs < 25_000_000L) return // ~40 Hz cap
        lastEmitNs = now

        try {
            SensorManager.getRotationMatrixFromVector(rotMatrix, event.values)
            // Remap axes so back camera points along -Z into the sky
            SensorManager.remapCoordinateSystem(
                rotMatrix,
                SensorManager.AXIS_X,
                SensorManager.AXIS_Z,
                remappedMatrix,
            )
            SensorManager.getOrientation(remappedMatrix, orientation)
            val az = ((Math.toDegrees(orientation[0].toDouble()) % 360.0) + 360.0) % 360.0
            val alt = (-Math.toDegrees(orientation[1].toDouble())).coerceIn(-89.0, 89.0)
            val roll = Math.toDegrees(orientation[2].toDouble())
            eventSink?.success(
                mapOf(
                    "azimuthDeg" to az,
                    "altitudeDeg" to alt,
                    "rollDeg" to roll,
                ),
            )
        } catch (_: Throwable) {
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun stopCameraOnly() {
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
            previewSurface?.release()
        } catch (_: Throwable) {
        }
        previewSurface = null
        try {
            surfaceEntry?.release()
        } catch (_: Throwable) {
        }
        surfaceEntry = null
    }

    fun stopAll() {
        stopSensors()
        stopCameraOnly()
    }
}
