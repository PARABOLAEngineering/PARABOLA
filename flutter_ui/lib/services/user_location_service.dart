import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../ffi_bridge.dart';
import '../theme.dart';
import 'platform_service.dart';

/// Cross-platform user location service for "Here & Now" skies and presumptive
/// default case locations (backed by CoreLocation, Android LocationManager,
/// Windows GeoCoordinateWatcher / TimeZone, Linux GeoClue2 / tzdata, and
/// offline GeoNames reverse-geocoding in Rust).
class UserLocationService extends ChangeNotifier {
  UserLocationService._();

  static final UserLocationService instance = UserLocationService._();

  DetectedUserLocationConfig? _cached;
  DetectedUserLocationConfig? _overrideForTest;
  bool _detecting = false;
  bool _attempted = false;
  Future<DetectedUserLocationConfig>? _inflight;

  DetectedUserLocationConfig get currentLocation =>
      _overrideForTest ??
      _cached ??
      AppThemeController.instance.userLocation ??
      const DetectedUserLocationConfig();

  bool get hasDetectedLocation => !currentLocation.isFallback;
  bool get isDetecting => _detecting;

  @visibleForTesting
  void setDetectedLocationForTest(DetectedUserLocationConfig? loc) {
    _overrideForTest = loc;
    _cached = loc;
    _attempted = loc != null;
    if (loc != null) {
      AppThemeController.instance.setUserLocationConfig(loc, notify: false);
    }
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _cached = null;
    _overrideForTest = null;
    _detecting = false;
    _attempted = false;
    _inflight = null;
  }

  Future<DetectedUserLocationConfig> ensureDetected({
    bool forceRefresh = false,
    bool promptPermission = true,
  }) async {
    if (_overrideForTest != null && !forceRefresh) {
      return _overrideForTest!;
    }
    if (!forceRefresh && _attempted && _cached != null && !_cached!.isFallback) {
      return _cached!;
    }
    if (_inflight != null && !forceRefresh) {
      return _inflight!;
    }

    final hasTestOverride =
        ParabolaPlatformService.instance.hasDetectLocationOverride;
    if (Platform.environment.containsKey('FLUTTER_TEST') && !hasTestOverride) {
      return currentLocation;
    }

    final future = _runDetection(promptPermission: promptPermission);
    _inflight = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight, future)) {
        _inflight = null;
      }
    }
  }

  Future<DetectedUserLocationConfig> _runDetection({
    required bool promptPermission,
  }) async {
    _detecting = true;
    notifyListeners();

    try {
      final rawOs =
          await ParabolaPlatformService.instance.detectCurrentLocation(
        promptPermission: promptPermission,
      );
      final osLat = (rawOs?['lat'] as num?)?.toDouble();
      final osLon = (rawOs?['lon'] as num?)?.toDouble();
      final osTz = (rawOs?['timezone'] as String?)?.trim();
      final osName = (rawOs?['locationName'] as String?)?.trim();
      final osSource = (rawOs?['source'] as String?)?.trim();

      DetectedUserLocationConfig resolved = currentLocation;

      if (osName != null &&
          osName.isNotEmpty &&
          osLat != null &&
          osLon != null) {
        resolved = DetectedUserLocationConfig(
          lat: osLat,
          lon: osLon,
          locationName: osName,
          timezone: (osTz != null && osTz.isNotEmpty) ? osTz : 'UTC',
          source: (osSource != null && osSource.isNotEmpty)
              ? osSource
              : 'os_location',
          detectedAtUtc: DateTime.now().toUtc().toIso8601String(),
        );
      } else if (ParabolaBridge.isAvailable &&
          (!Platform.environment.containsKey('FLUTTER_TEST') ||
              Platform.environment.containsKey('PARABOLA_VAULT_DIR'))) {
        try {
          final rustRes = ParabolaBridge().detectUserLocation(
            lat: osLat,
            lon: osLon,
            timezoneHint: osTz,
            source: osSource,
            persist: !Platform.environment.containsKey('FLUTTER_TEST'),
          );
          if (rustRes != null && rustRes['location'] is Map) {
            resolved = DetectedUserLocationConfig.fromWire(
              (rustRes['location'] as Map).cast<String, dynamic>(),
            );
          }
        } catch (_) {}
      }

      if (resolved.isFallback && osLat != null && osLon != null) {
        resolved = DetectedUserLocationConfig(
          lat: osLat,
          lon: osLon,
          locationName: (osName != null && osName.isNotEmpty)
              ? osName
              : '${osLat.toStringAsFixed(2)}°, ${osLon.toStringAsFixed(2)}°',
          timezone: (osTz != null && osTz.isNotEmpty) ? osTz : 'UTC',
          source: (osSource != null && osSource.isNotEmpty)
              ? osSource
              : 'os_location',
          detectedAtUtc: DateTime.now().toUtc().toIso8601String(),
        );
      }

      _attempted = true;
      _cached = resolved;
      AppThemeController.instance.setUserLocationConfig(resolved);
      return resolved;
    } finally {
      _detecting = false;
      notifyListeners();
    }
  }

  void setManualLocation({
    required double lat,
    required double lon,
    String? locationName,
    String? timezone,
  }) {
    var next = DetectedUserLocationConfig(
      lat: lat,
      lon: lon,
      locationName: (locationName != null && locationName.trim().isNotEmpty)
          ? locationName.trim()
          : '${lat.toStringAsFixed(2)}°, ${lon.toStringAsFixed(2)}°',
      timezone: (timezone != null && timezone.trim().isNotEmpty)
          ? timezone.trim()
          : 'UTC',
      source: 'manual',
      detectedAtUtc: DateTime.now().toUtc().toIso8601String(),
    );

    if (ParabolaBridge.isAvailable &&
        (!Platform.environment.containsKey('FLUTTER_TEST') ||
            Platform.environment.containsKey('PARABOLA_VAULT_DIR'))) {
      try {
        final rustRes = ParabolaBridge().setUserLocation(
          lat: lat,
          lon: lon,
          locationName: locationName,
          timezone: timezone,
          source: 'manual',
        );
        if (rustRes != null && rustRes['location'] is Map) {
          next = DetectedUserLocationConfig.fromWire(
            (rustRes['location'] as Map).cast<String, dynamic>(),
          );
        }
      } catch (_) {}
    }

    _overrideForTest = null;
    _cached = next;
    _attempted = true;
    AppThemeController.instance.setUserLocationConfig(next);
    notifyListeners();
  }

  /// Resolves the most recently cast chart's location inside an existing case so
  /// adding charts within a case defaults to the case's latest location rather
  /// than overriding it with the user's current GPS location.
  static Map<String, dynamic>? mostRecentChartLocationInCase(
    List<dynamic> charts,
  ) {
    final candidates = <({
      int order,
      DateTime? created,
      Map<String, dynamic> loc,
    })>[];

    for (var i = 0; i < charts.length; i++) {
      final raw = charts[i];
      if (raw is! Map) continue;
      final ch = raw.cast<String, dynamic>();
      if (ch['locationKnown'] == false) continue;

      final lat = (ch['lat'] as num?)?.toDouble();
      final lon = (ch['lon'] as num?)?.toDouble();
      final name = ((ch['locationName'] as String?) ??
              (ch['location'] as String?) ??
              '')
          .trim();
      final tz = ((ch['timezone'] as String?) ?? 'UTC').trim();

      final hasCoords = lat != null && lon != null && lat.isFinite && lon.isFinite;
      if (!hasCoords && name.isEmpty) continue;
      if (hasCoords && lat == 0.0 && lon == 0.0 && name.isEmpty) continue;

      final displayName = name.isNotEmpty
          ? name
          : '${lat!.toStringAsFixed(2)}°, ${lon!.toStringAsFixed(2)}°';
      final createdStr = ((ch['createdUtc'] as String?) ?? '').trim();
      final parsedCreated =
          createdStr.isNotEmpty ? DateTime.tryParse(createdStr) : null;

      candidates.add((
        order: i,
        created: parsedCreated,
        loc: {
          'name': displayName,
          if (lat != null) 'lat': lat,
          if (lon != null) 'lon': lon,
          'timezone': tz.isNotEmpty ? tz : 'UTC',
        },
      ));
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      if (a.created != null && b.created != null) {
        final cmp = b.created!.compareTo(a.created!);
        if (cmp != 0) return cmp;
      } else if (a.created != null || b.created != null) {
        return a.created != null ? -1 : 1;
      }
      return b.order.compareTo(a.order);
    });
    return candidates.first.loc;
  }
}
