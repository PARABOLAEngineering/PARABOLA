package science.deptoftheunseen.parabola

import android.app.Presentation
import android.content.Context
import android.os.Bundle
import android.view.Display
import android.view.WindowManager
import android.widget.FrameLayout
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * A second copy of the app at desktop size, on an HDMI / Miracast screen or on the hidden
 * screen that [ParabolaCastDisplay] streams to a Chromecast. The phone is its trackpad.
 */
class ParabolaTvPresentation(
    outerContext: Context,
    display: Display,
    private var latestStateJson: String
) : Presentation(outerContext, display) {

    companion object {
        const val STAGE_CHANNEL = "science.deptoftheunseen.parabola/external_stage"
    }

    private var flutterEngine: FlutterEngine? = null
    private var flutterView: FlutterView? = null
    private var stageChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Typing comes from the phone; without this the phone's own keyboard would pop up.
        window?.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)

        val appCtx = context.applicationContext
        val loader = FlutterInjector.instance().flutterLoader()
        if (!loader.initialized()) {
            loader.startInitialization(appCtx)
        }
        loader.ensureInitializationComplete(appCtx, null)

        val engine = FlutterEngine(appCtx)
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, STAGE_CHANNEL)
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialStageState" -> result.success(latestStateJson)
                else -> result.notImplemented()
            }
        }
        stageChannel = ch

        val view = FlutterView(context, FlutterTextureView(context))
        view.attachToFlutterEngine(engine)
        val container = FrameLayout(context)
        container.addView(
            view,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )
        setContentView(container)

        val entrypoint = DartExecutor.DartEntrypoint(
            loader.findAppBundlePath(),
            "externalDisplayMain"
        )
        engine.dartExecutor.executeDartEntrypoint(entrypoint)
        engine.lifecycleChannel.appIsResumed()

        flutterEngine = engine
        flutterView = view
    }

    fun pushStageState(stateJson: String) {
        latestStateJson = stateJson
        stageChannel?.invokeMethod("onStageStateUpdated", stateJson)
    }

    /** Pointer moves, clicks and typing from the phone. */
    fun stageInput(input: Any?) {
        stageChannel?.invokeMethod("onStageInput", input)
    }

    override fun onStop() {
        flutterView?.detachFromFlutterEngine()
        flutterEngine?.lifecycleChannel?.appIsDetached()
        flutterEngine?.destroy()
        flutterEngine = null
        flutterView = null
        stageChannel = null
        super.onStop()
    }
}
