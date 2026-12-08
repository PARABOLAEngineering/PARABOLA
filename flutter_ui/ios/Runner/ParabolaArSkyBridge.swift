import AVFoundation
import CoreMotion
import CoreVideo
import Flutter

/// Isolated iOS AR Camera (AVCaptureSession FlutterTexture) + CoreMotion attitude
/// bridge for PARABOLA Planetarium AR mode.
final class ParabolaArSkyBridge: NSObject,
    FlutterTexture,
    FlutterStreamHandler,
    AVCaptureVideoDataOutputSampleBufferDelegate
{
    static let methodChannelName = "science.deptoftheunseen.parabola/ar_sky"
    static let eventChannelName = "science.deptoftheunseen.parabola/ar_sky/attitude"

    private weak var textureRegistry: FlutterTextureRegistry?
    private var textureId: Int64 = -1

    private var captureSession: AVCaptureSession?
    private let videoQueue = DispatchQueue(label: "science.deptoftheunseen.parabola.arvideo")
    private let lock = NSLock()
    private var latestPixelBuffer: CVPixelBuffer?

    private let motionManager = CMMotionManager()
    private var eventSink: FlutterEventSink?

    func register(registrar: FlutterPluginRegistrar) {
        textureRegistry = registrar.textures()
        let method = FlutterMethodChannel(
            name: Self.methodChannelName,
            binaryMessenger: registrar.messenger()
        )
        method.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }
        let events = FlutterEventChannel(
            name: Self.eventChannelName,
            binaryMessenger: registrar.messenger()
        )
        events.setStreamHandler(self)
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startArSky":
            startArSky(result: result)
        case "stopArSky":
            stopAll()
            result(true)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startArSky(result: @escaping FlutterResult) {
        let motionAvailable = motionManager.isDeviceMotionAvailable
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        if auth == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in }
            result([
                "hasCamera": false,
                "hasSensors": motionAvailable,
                "status": "Camera permission requested • Motion AR active",
            ])
            return
        }
        guard auth == .authorized,
              let registry = textureRegistry,
              let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device)
        else {
            result([
                "hasCamera": false,
                "hasSensors": motionAvailable,
                "status": "Simulated Optical View",
            ])
            return
        }

        stopCameraOnly()
        let texId = registry.register(self)
        textureId = texId

        let session = AVCaptureSession()
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(output) { session.addOutput(output) }

        captureSession = session
        videoQueue.async {
            session.startRunning()
        }

        result([
            "textureId": texId,
            "hasCamera": true,
            "hasSensors": motionAvailable,
            "status": motionAvailable ? "Live Camera + CoreMotion AR" : "Live Camera (Touch to Aim)",
        ])
    }

    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
        lock.lock()
        defer { lock.unlock() }
        guard let buf = latestPixelBuffer else { return nil }
        return Unmanaged.passRetained(buf)
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let buf = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock()
        latestPixelBuffer = buf
        lock.unlock()
        if textureId >= 0 {
            textureRegistry?.textureFrameAvailable(textureId)
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        guard motionManager.isDeviceMotionAvailable else { return nil }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(
            using: .xTrueNorthZVertical,
            to: .main
        ) { [weak self] motion, _ in
            guard let motion = motion, let sink = self?.eventSink else { return }
            let m = motion.attitude.rotationMatrix
            // Back camera forward axis is -Z in device coordinates: m.m33 vertical component
            let altRad = asin((-m.m33).clamped(to: -1.0...1.0))
            let azRad = atan2(-m.m13, -m.m23)
            var azDeg = azRad * 180.0 / .pi
            while azDeg < 0 { azDeg += 360.0 }
            while azDeg >= 360 { azDeg -= 360.0 }
            let altDeg = (altRad * 180.0 / .pi).clamped(to: -89.0...89.0)
            sink([
                "azimuthDeg": azDeg,
                "altitudeDeg": altDeg,
                "rollDeg": motion.attitude.roll * 180.0 / .pi,
            ])
        }
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        motionManager.stopDeviceMotionUpdates()
        return nil
    }

    private func stopCameraOnly() {
        captureSession?.stopRunning()
        captureSession = nil
        if textureId >= 0 {
            textureRegistry?.unregisterTexture(textureId)
            textureId = -1
        }
        lock.lock()
        latestPixelBuffer = nil
        lock.unlock()
    }

    func stopAll() {
        motionManager.stopDeviceMotionUpdates()
        eventSink = nil
        stopCameraOnly()
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
