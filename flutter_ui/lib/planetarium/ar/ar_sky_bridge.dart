import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ArSkyAttitude {
  final double azimuthDeg;
  final double altitudeDeg;
  final double rollDeg;
  final double fovDeg;
  final bool fromSensorHardware;

  const ArSkyAttitude({
    required this.azimuthDeg,
    required this.altitudeDeg,
    this.rollDeg = 0.0,
    this.fovDeg = 58.0,
    this.fromSensorHardware = false,
  });

  ArSkyAttitude copyWith({
    double? azimuthDeg,
    double? altitudeDeg,
    double? rollDeg,
    double? fovDeg,
    bool? fromSensorHardware,
  }) =>
      ArSkyAttitude(
        azimuthDeg: ((azimuthDeg ?? this.azimuthDeg) % 360.0 + 360.0) % 360.0,
        altitudeDeg: (altitudeDeg ?? this.altitudeDeg).clamp(-89.0, 89.0),
        rollDeg: rollDeg ?? this.rollDeg,
        fovDeg: (fovDeg ?? this.fovDeg).clamp(24.0, 105.0),
        fromSensorHardware: fromSensorHardware ?? this.fromSensorHardware,
      );
}

class ArSessionStartResult {
  final int? textureId;
  final bool hasCamera;
  final bool hasSensors;
  final String statusMessage;

  const ArSessionStartResult({
    this.textureId,
    this.hasCamera = false,
    this.hasSensors = false,
    this.statusMessage = 'Simulated AR Starfield Active',
  });
}

/// Strictly isolated bridge for AR Camera + Gyroscope Sky Superimposition.
/// Any missing plugin, permission denial, or hardware failure falls back
/// cleanly to manual / simulated AR without throwing or disrupting other screens.
class ArSkyBridge {
  ArSkyBridge._();

  static final ArSkyBridge instance = ArSkyBridge._();

  static const MethodChannel _channel =
      MethodChannel('science.deptoftheunseen.parabola/ar_sky');
  static const EventChannel _attitudeChannel =
      EventChannel('science.deptoftheunseen.parabola/ar_sky/attitude');

  /// Test & desktop simulation hook to bypass native hardware channels cleanly.
  static bool debugForceSimulatedCamera = false;

  StreamSubscription<dynamic>? _sensorSub;
  final StreamController<ArSkyAttitude> _attitudeCtrl =
      StreamController<ArSkyAttitude>.broadcast();

  ArSkyAttitude _currentAttitude =
      const ArSkyAttitude(azimuthDeg: 180.0, altitudeDeg: 32.0);
  int? _activeTextureId;
  bool _hasHardwareCamera = false;
  bool _hasHardwareSensors = false;
  bool _running = false;
  String _statusMessage = 'Ready';

  Stream<ArSkyAttitude> get attitudeStream => _attitudeCtrl.stream;
  ArSkyAttitude get currentAttitude => _currentAttitude;
  int? get activeTextureId => _activeTextureId;
  bool get hasHardwareCamera => _hasHardwareCamera;
  bool get hasHardwareSensors => _hasHardwareSensors;
  bool get isRunning => _running;
  String get statusMessage => _statusMessage;

  Future<ArSessionStartResult> startSession({
    double initialAzimuthDeg = 180.0,
    double initialAltitudeDeg = 32.0,
  }) async {
    _currentAttitude = ArSkyAttitude(
      azimuthDeg: ((initialAzimuthDeg % 360.0) + 360.0) % 360.0,
      altitudeDeg: initialAltitudeDeg.clamp(-89.0, 89.0),
      fromSensorHardware: false,
    );

    if (debugForceSimulatedCamera) {
      _activeTextureId = null;
      _hasHardwareCamera = false;
      _hasHardwareSensors = false;
      _running = true;
      _statusMessage = 'Simulated AR Camera Viewfinder (Manual / Test Aim)';
      _attitudeCtrl.add(_currentAttitude);
      return ArSessionStartResult(
        textureId: null,
        hasCamera: false,
        hasSensors: false,
        statusMessage: _statusMessage,
      );
    }

    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('startArSky');
      final texId = (raw?['textureId'] as num?)?.toInt();
      final camOk = raw?['hasCamera'] == true && texId != null;
      final sensorOk = raw?['hasSensors'] == true;
      final reason = raw?['status'] as String?;

      _activeTextureId = camOk ? texId : null;
      _hasHardwareCamera = camOk;
      _hasHardwareSensors = sensorOk;
      _running = true;
      _statusMessage = reason ??
          (camOk
              ? (sensorOk
                  ? 'Live Camera + Motion AR Locked'
                  : 'Live Camera (Touch to Pan Sky)')
              : 'Optical Simulation (Drag or Preset to Aim)');

      if (sensorOk) {
        await _sensorSub?.cancel();
        _sensorSub = _attitudeChannel.receiveBroadcastStream().listen(
          (event) {
            if (event is Map) {
              final az = (event['azimuthDeg'] as num?)?.toDouble();
              final alt = (event['altitudeDeg'] as num?)?.toDouble();
              final roll = (event['rollDeg'] as num?)?.toDouble() ?? 0.0;
              if (az != null && alt != null) {
                _currentAttitude = ArSkyAttitude(
                  azimuthDeg: ((az % 360.0) + 360.0) % 360.0,
                  altitudeDeg: alt.clamp(-89.0, 89.0),
                  rollDeg: roll,
                  fovDeg: _currentAttitude.fovDeg,
                  fromSensorHardware: true,
                );
                if (!_attitudeCtrl.isClosed) {
                  _attitudeCtrl.add(_currentAttitude);
                }
              }
            }
          },
          onError: (_) {
            _hasHardwareSensors = false;
          },
        );
      }

      if (!_attitudeCtrl.isClosed) _attitudeCtrl.add(_currentAttitude);
      return ArSessionStartResult(
        textureId: _activeTextureId,
        hasCamera: _hasHardwareCamera,
        hasSensors: _hasHardwareSensors,
        statusMessage: _statusMessage,
      );
    } catch (e) {
      if (kDebugMode) {
        // Silent graceful fallback on desktop / missing permissions
      }
      _activeTextureId = null;
      _hasHardwareCamera = false;
      _hasHardwareSensors = false;
      _running = true;
      _statusMessage = 'AR Optical Simulation • Drag or tap presets to point at Jupiter';
      if (!_attitudeCtrl.isClosed) _attitudeCtrl.add(_currentAttitude);
      return ArSessionStartResult(
        textureId: null,
        hasCamera: false,
        hasSensors: false,
        statusMessage: _statusMessage,
      );
    }
  }

  Future<void> stopSession() async {
    _running = false;
    await _sensorSub?.cancel();
    _sensorSub = null;
    if (_activeTextureId != null || _hasHardwareCamera || _hasHardwareSensors) {
      try {
        await _channel.invokeMethod('stopArSky');
      } catch (_) {}
    }
    _activeTextureId = null;
    _hasHardwareCamera = false;
    _hasHardwareSensors = false;
  }

  /// Moves AR aim manually (drag gesture or quick target focus on desktop/tests).
  void setManualAttitude({
    required double azimuthDeg,
    required double altitudeDeg,
    double? fovDeg,
  }) {
    _currentAttitude = _currentAttitude.copyWith(
      azimuthDeg: azimuthDeg,
      altitudeDeg: altitudeDeg,
      fovDeg: fovDeg,
      fromSensorHardware: false,
    );
    if (!_attitudeCtrl.isClosed) {
      _attitudeCtrl.add(_currentAttitude);
    }
  }

  /// Injects a test attitude event as if the phone rotated toward an Azimuth/Altitude.
  void debugInjectAttitude({
    required double azimuthDeg,
    required double altitudeDeg,
    double rollDeg = 0.0,
    double fovDeg = 58.0,
  }) {
    _currentAttitude = ArSkyAttitude(
      azimuthDeg: ((azimuthDeg % 360.0) + 360.0) % 360.0,
      altitudeDeg: altitudeDeg.clamp(-89.0, 89.0),
      rollDeg: rollDeg,
      fovDeg: fovDeg.clamp(24.0, 105.0),
      fromSensorHardware: true,
    );
    if (!_attitudeCtrl.isClosed) {
      _attitudeCtrl.add(_currentAttitude);
    }
  }
}
