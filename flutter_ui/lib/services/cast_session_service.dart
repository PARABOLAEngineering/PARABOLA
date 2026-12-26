import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../data/world_coastlines.dart' show kGlobeLandRings;
import '../ffi_bridge.dart';
import '../planetarium/planetarium_scene.dart';
import '../screens/wide_stage_screen.dart' show renderTvStagePng;
import '../winding_controller.dart';
import 'cast_stage.dart';
import 'castv2_client.dart';
import 'mdns_cast_discovery.dart';
import 'platform_service.dart';

class CastStageSnapshot {
  final bool connected;
  final String transport;
  final String deviceName;
  final bool frozen;
  final String viewMode;
  final String? caseId;
  final String? caseTitle;
  final String? chartId;
  final String title;
  final String subtitle;
  final double jdUt;
  final double natalJdUt;
  final double lat;
  final double lon;
  final bool hasLocation;
  final String hsys;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;
  final String? reproducibilityFingerprint;
  final int? selectedPlanetIndex;
  final bool showAspects;
  final bool showLots;
  final int zrLotIndex;
  final int ephemerisYear;
  final double globeLat;
  final double globeLon;
  final double globeZoom;
  final bool acg2dMode;
  final double skyAzimuthDeg;
  final double skyAltitudeDeg;
  final double skyFovScale;
  final double orreryYawDeg;
  final double orreryPitchDeg;
  final double orreryZoom;
  final int revision;

  // Live computed data synchronized to the TV / Desktop stage
  final List<Map<String, dynamic>> planets;
  final List<double> cusps;
  final List<Map<String, dynamic>> lots;
  final List<Map<String, dynamic>> aspects;
  final List<Map<String, dynamic>> acgCurves;
  final List<Map<String, dynamic>> acgCities;
  final List<Map<String, dynamic>> acgParans;
  final List<Map<String, dynamic>> zrPeriods;
  final PlanetariumScene? planetariumScene;

  const CastStageSnapshot({
    this.connected = false,
    this.transport = 'none',
    this.deviceName = '',
    this.frozen = false,
    this.viewMode = 'chart',
    this.caseId,
    this.caseTitle,
    this.chartId,
    this.title = 'LIVE SKY (UTC)',
    this.subtitle = 'Greenwich Observatory',
    this.jdUt = 2461000.5,
    this.natalJdUt = 2461000.5,
    this.lat = 51.4779,
    this.lon = -0.0015,
    this.hasLocation = true,
    this.hsys = 'W',
    this.siderealAyanamsa,
    this.siderealConfig,
    this.reproducibilityFingerprint,
    this.selectedPlanetIndex,
    this.showAspects = true,
    this.showLots = true,
    this.zrLotIndex = 0,
    this.ephemerisYear = 2026,
    this.globeLat = 22.0,
    this.globeLon = -35.0,
    this.globeZoom = 1.05,
    this.acg2dMode = false,
    this.skyAzimuthDeg = 180.0,
    this.skyAltitudeDeg = 35.0,
    this.skyFovScale = 1.0,
    this.orreryYawDeg = 35.0,
    this.orreryPitchDeg = 28.0,
    this.orreryZoom = 1.0,
    this.revision = 0,
    this.planets = const [],
    this.cusps = const [],
    this.lots = const [],
    this.aspects = const [],
    this.acgCurves = const [],
    this.acgCities = const [],
    this.acgParans = const [],
    this.zrPeriods = const [],
    this.planetariumScene,
  });

  String? get selectedBodyName {
    final idx = selectedPlanetIndex;
    if (idx == null || idx < 0 || idx >= planets.length) return null;
    return planets[idx]['name'] as String?;
  }

  CastStageSnapshot copyWith({
    bool? connected,
    String? transport,
    String? deviceName,
    bool? frozen,
    String? viewMode,
    Object? caseId = _unset,
    Object? caseTitle = _unset,
    Object? chartId = _unset,
    String? title,
    String? subtitle,
    double? jdUt,
    double? natalJdUt,
    double? lat,
    double? lon,
    bool? hasLocation,
    String? hsys,
    Object? siderealAyanamsa = _unset,
    Object? siderealConfig = _unset,
    Object? reproducibilityFingerprint = _unset,
    Object? selectedPlanetIndex = _unset,
    bool? showAspects,
    bool? showLots,
    int? zrLotIndex,
    int? ephemerisYear,
    double? globeLat,
    double? globeLon,
    double? globeZoom,
    bool? acg2dMode,
    double? skyAzimuthDeg,
    double? skyAltitudeDeg,
    double? skyFovScale,
    double? orreryYawDeg,
    double? orreryPitchDeg,
    double? orreryZoom,
    int? revision,
    List<Map<String, dynamic>>? planets,
    List<double>? cusps,
    List<Map<String, dynamic>>? lots,
    List<Map<String, dynamic>>? aspects,
    List<Map<String, dynamic>>? acgCurves,
    List<Map<String, dynamic>>? acgCities,
    List<Map<String, dynamic>>? acgParans,
    List<Map<String, dynamic>>? zrPeriods,
    Object? planetariumScene = _unset,
  }) {
    return CastStageSnapshot(
      connected: connected ?? this.connected,
      transport: transport ?? this.transport,
      deviceName: deviceName ?? this.deviceName,
      frozen: frozen ?? this.frozen,
      viewMode: viewMode ?? this.viewMode,
      caseId: identical(caseId, _unset) ? this.caseId : caseId as String?,
      caseTitle:
          identical(caseTitle, _unset) ? this.caseTitle : caseTitle as String?,
      chartId: identical(chartId, _unset) ? this.chartId : chartId as String?,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      jdUt: jdUt ?? this.jdUt,
      natalJdUt: natalJdUt ?? this.natalJdUt,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      hasLocation: hasLocation ?? this.hasLocation,
      hsys: hsys ?? this.hsys,
      siderealAyanamsa: identical(siderealAyanamsa, _unset)
          ? this.siderealAyanamsa
          : siderealAyanamsa as int?,
      siderealConfig: identical(siderealConfig, _unset)
          ? this.siderealConfig
          : siderealConfig as Map<String, dynamic>?,
      reproducibilityFingerprint: identical(reproducibilityFingerprint, _unset)
          ? this.reproducibilityFingerprint
          : reproducibilityFingerprint as String?,
      selectedPlanetIndex: identical(selectedPlanetIndex, _unset)
          ? this.selectedPlanetIndex
          : selectedPlanetIndex as int?,
      showAspects: showAspects ?? this.showAspects,
      showLots: showLots ?? this.showLots,
      zrLotIndex: zrLotIndex ?? this.zrLotIndex,
      ephemerisYear: ephemerisYear ?? this.ephemerisYear,
      globeLat: globeLat ?? this.globeLat,
      globeLon: globeLon ?? this.globeLon,
      globeZoom: globeZoom ?? this.globeZoom,
      acg2dMode: acg2dMode ?? this.acg2dMode,
      skyAzimuthDeg: skyAzimuthDeg ?? this.skyAzimuthDeg,
      skyAltitudeDeg: skyAltitudeDeg ?? this.skyAltitudeDeg,
      skyFovScale: skyFovScale ?? this.skyFovScale,
      orreryYawDeg: orreryYawDeg ?? this.orreryYawDeg,
      orreryPitchDeg: orreryPitchDeg ?? this.orreryPitchDeg,
      orreryZoom: orreryZoom ?? this.orreryZoom,
      revision: revision ?? this.revision,
      planets: planets ?? this.planets,
      cusps: cusps ?? this.cusps,
      lots: lots ?? this.lots,
      aspects: aspects ?? this.aspects,
      acgCurves: acgCurves ?? this.acgCurves,
      acgCities: acgCities ?? this.acgCities,
      acgParans: acgParans ?? this.acgParans,
      zrPeriods: zrPeriods ?? this.zrPeriods,
      planetariumScene: identical(planetariumScene, _unset)
          ? this.planetariumScene
          : planetariumScene as PlanetariumScene?,
    );
  }

  CastStageSnapshot mergeRustStage(Map<String, dynamic> m) {
    return copyWith(
      connected: m['connected'] is bool ? m['connected'] as bool : connected,
      transport: (m['transport'] as String?) ?? transport,
      deviceName: (m['deviceName'] as String?) ?? deviceName,
      frozen: m['frozen'] is bool ? m['frozen'] as bool : frozen,
      viewMode: (m['viewMode'] as String?) ?? viewMode,
      caseId: m.containsKey('caseId') ? m['caseId'] as String? : _unset,
      chartId: m.containsKey('chartId') ? m['chartId'] as String? : _unset,
      title: (m['title'] as String?) ?? title,
      subtitle: (m['subtitle'] as String?) ?? subtitle,
      jdUt: (m['jdUt'] as num?)?.toDouble() ?? jdUt,
      natalJdUt: (m['natalJdUt'] as num?)?.toDouble() ?? natalJdUt,
      lat: (m['lat'] as num?)?.toDouble() ?? lat,
      lon: (m['lon'] as num?)?.toDouble() ?? lon,
      hasLocation:
          m['hasLocation'] is bool ? m['hasLocation'] as bool : hasLocation,
      hsys: (m['hsys'] as String?) ?? hsys,
      siderealAyanamsa: m.containsKey('siderealAyanamsa')
          ? (m['siderealAyanamsa'] as num?)?.toInt()
          : _unset,
      siderealConfig: m.containsKey('siderealConfig')
          ? (m['siderealConfig'] as Map?)?.cast<String, dynamic>()
          : _unset,
      reproducibilityFingerprint: m.containsKey('reproducibilityFingerprint')
          ? m['reproducibilityFingerprint'] as String?
          : _unset,
      selectedPlanetIndex: m.containsKey('selectedPlanetIndex')
          ? (m['selectedPlanetIndex'] as num?)?.toInt()
          : _unset,
      showAspects:
          m['showAspects'] is bool ? m['showAspects'] as bool : showAspects,
      showLots: m['showLots'] is bool ? m['showLots'] as bool : showLots,
      zrLotIndex: (m['zrLotIndex'] as num?)?.toInt() ?? zrLotIndex,
      ephemerisYear: (m['ephemerisYear'] as num?)?.toInt() ?? ephemerisYear,
      globeLat: (m['globeLat'] as num?)?.toDouble() ?? globeLat,
      globeLon: (m['globeLon'] as num?)?.toDouble() ?? globeLon,
      globeZoom: (m['globeZoom'] as num?)?.toDouble() ?? globeZoom,
      acg2dMode: m['acg2dMode'] is bool ? m['acg2dMode'] as bool : acg2dMode,
      skyAzimuthDeg:
          (m['skyAzimuthDeg'] as num?)?.toDouble() ?? skyAzimuthDeg,
      skyAltitudeDeg:
          (m['skyAltitudeDeg'] as num?)?.toDouble() ?? skyAltitudeDeg,
      skyFovScale: (m['skyFovScale'] as num?)?.toDouble() ?? skyFovScale,
      orreryYawDeg: (m['orreryYawDeg'] as num?)?.toDouble() ?? orreryYawDeg,
      orreryPitchDeg:
          (m['orreryPitchDeg'] as num?)?.toDouble() ?? orreryPitchDeg,
      orreryZoom: (m['orreryZoom'] as num?)?.toDouble() ?? orreryZoom,
      revision: (m['revision'] as num?)?.toInt() ?? revision,
    );
  }

  static List<Map<String, dynamic>>? _castMapList(dynamic raw) {
    if (raw is! List) return null;
    return raw
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  CastStageSnapshot mergeFullPayload(Map<String, dynamic> m) {
    final base = mergeRustStage(m);
    final rawCusps = m['cusps'];
    final cuspsList = rawCusps is List
        ? rawCusps.whereType<num>().map((e) => e.toDouble()).toList()
        : null;
    final rawScene = m['planetariumScene'];
    final parsedScene = rawScene is Map
        ? PlanetariumScene.fromJson(rawScene.cast<String, dynamic>())
        : null;
    return base.copyWith(
      caseTitle: m.containsKey('caseTitle') ? m['caseTitle'] as String? : _unset,
      planets: _castMapList(m['planets']),
      cusps: cuspsList,
      lots: _castMapList(m['lots']),
      aspects: _castMapList(m['aspects']),
      acgCurves: _castMapList(m['acgCurves']),
      acgCities: _castMapList(m['acgCities']),
      acgParans: _castMapList(m['acgParans']),
      zrPeriods: _castMapList(m['zrPeriods']),
      planetariumScene: parsedScene ?? _unset,
    );
  }

  Map<String, dynamic> toJson({bool includeScenePayload = true}) {
    return {
      'connected': connected,
      'transport': transport,
      'deviceName': deviceName,
      'frozen': frozen,
      'viewMode': viewMode,
      'caseId': caseId,
      'caseTitle': caseTitle,
      'chartId': chartId,
      'title': title,
      'subtitle': subtitle,
      'jdUt': jdUt,
      'natalJdUt': natalJdUt,
      'lat': lat,
      'lon': lon,
      'hasLocation': hasLocation,
      'hsys': hsys,
      'siderealAyanamsa': siderealAyanamsa,
      if (siderealConfig != null) 'siderealConfig': siderealConfig,
      if (reproducibilityFingerprint != null)
        'reproducibilityFingerprint': reproducibilityFingerprint,
      'selectedPlanetIndex': selectedPlanetIndex,
      'showAspects': showAspects,
      'showLots': showLots,
      'zrLotIndex': zrLotIndex,
      'ephemerisYear': ephemerisYear,
      'globeLat': globeLat,
      'globeLon': globeLon,
      'globeZoom': globeZoom,
      'acg2dMode': acg2dMode,
      'skyAzimuthDeg': skyAzimuthDeg,
      'skyAltitudeDeg': skyAltitudeDeg,
      'skyFovScale': skyFovScale,
      'orreryYawDeg': orreryYawDeg,
      'orreryPitchDeg': orreryPitchDeg,
      'orreryZoom': orreryZoom,
      'revision': revision,
      if (includeScenePayload) ...{
        'planets': planets,
        'cusps': cusps,
        'lots': lots,
        'aspects': aspects,
        'acgCurves': acgCurves,
        'acgCities': acgCities,
        'acgParans': acgParans,
        'zrPeriods': zrPeriods,
        if (planetariumScene != null)
          'planetariumScene': planetariumScene!.toJson(),
      },
    };
  }

  /// Maps snapshot fields cleanly onto Rust `CastStageState` (all required fields present).
  Map<String, dynamic> toRustStageMap() {
    final base = toJson(includeScenePayload: false);
    base['secondaryChartId'] = null;
    return base;
  }
}

const Object _unset = Object();

/// Manages synchronized Wide-Display / Chromecast / AirPlay / LAN Receiver state
/// across Rust core intents, native secondary FlutterEngines (`Presentation` /
/// AirPlay `UIScreen`), and a zero-dependency pure-Dart HTTP + WebSocket stage.
class CastSessionService extends ChangeNotifier {
  static final CastSessionService instance = CastSessionService._internal();

  CastStageSnapshot _state = _initialDefaultState();
  bool _peekPhoneUi = false;
  bool _live = false;
  bool _followQueued = false;
  ExternalDisplayStatus _externalDisplay = const ExternalDisplayStatus();

  HttpServer? _lanServer;
  String? _lanServerUrl;
  // Counts stops, so a start that was still waiting knows it was cancelled.
  int _lanStops = 0;
  // Unguessable first path segment: the stage carries birth data, and the
  // server listens on the whole LAN, so only holders of the URL get in.
  String _lanToken = '';
  Uint8List? _tvFrame;
  int _tvFrameRev = -1;
  final Set<WebSocket> _wsClients = {};
  WebSocket? _remoteClientWs;
  CastV2Client? _castV2Client;
  DiscoveredCastDevice? _activeCastDevice;
  Timer? _castFramePushDebounce;
  List<DiscoveredCastDevice> _discoveredDevices = const [];
  bool _isScanningDevices = false;

  /// Optional test hook to inject an in-memory [CastV2Client] without real TLS hardware.
  Future<CastV2Client> Function(DiscoveredCastDevice dev)?
      castV2ClientFactoryOverride;

  StreamSubscription<ExternalDisplayStatus>? _extSub;
  bool _listenersAttached = false;

  CastSessionService._internal() {
    _attachPlatformListeners();
  }

  static CastStageSnapshot _initialDefaultState() {
    final nowJd = nowUtcJd();
    return CastStageSnapshot(
      jdUt: nowJd,
      natalJdUt: nowJd,
      ephemerisYear: DateTime.now().toUtc().year,
    );
  }

  CastStageSnapshot get state => _state;
  bool get isCasting =>
      _state.connected ||
      _live ||
      _externalDisplay.connected ||
      _wsClients.isNotEmpty ||
      _remoteClientWs != null;

  /// The TV runs the real app at desktop size, and the phone is its trackpad.
  /// Otherwise it shows still pictures or the browser page.
  bool get isLive => _live || _externalDisplay.connected;
  bool get peekPhoneUi => _peekPhoneUi;
  ExternalDisplayStatus get externalDisplay => _externalDisplay;
  bool get lanServerRunning => _lanServer != null;
  String? get lanServerUrl => _lanServerUrl;
  int get connectedWebClients => _wsClients.length;
  List<DiscoveredCastDevice> get discoveredDevices => _discoveredDevices;
  bool get isScanningDevices => _isScanningDevices;

  Future<List<DiscoveredCastDevice>> scanForCastDevices() async {
    if (_isScanningDevices) return _discoveredDevices;
    _isScanningDevices = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        ParabolaPlatformService.instance.discoverNativeCastDevices(),
        MdnsCastScanner.scan(),
      ]);
      final merged = <String, DiscoveredCastDevice>{};
      for (final list in results) {
        for (final dev in list) {
          final key = dev.host.isNotEmpty
              ? '${dev.protocol}:${dev.host}:${dev.port}'
              : dev.id;
          merged[key] = dev;
        }
      }
      _discoveredDevices = merged.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return _discoveredDevices;
    } finally {
      _isScanningDevices = false;
      notifyListeners();
    }
  }

  void _attachPlatformListeners() {
    if (_listenersAttached) return;
    _listenersAttached = true;
    _extSub = ParabolaPlatformService.instance.externalDisplayStream
        .listen(_onExternalDisplayChanged);
    StageFollow.instance.addListener(_queueFollow);
    ParabolaPlatformService.instance.onCastStreamStopped = () {
      if (_live) disconnect();
    };
  }

  Future<void> refreshExternalDisplayStatus() async {
    _attachPlatformListeners();
    final status =
        await ParabolaPlatformService.instance.getExternalDisplayStatus();
    _onExternalDisplayChanged(status);
  }

  /// Tells the TV what the phone shows, at most once a frame.
  void _queueFollow() {
    if (!isLive || _state.frozen || _followQueued) return;
    _followQueued = true;
    scheduleMicrotask(() {
      _followQueued = false;
      if (isLive) _pushFollow();
    });
  }

  Future<bool> _pushFollow() =>
      ParabolaPlatformService.instance.pushExternalStageState(StageFollow.instance.toJson());

  void _onExternalDisplayChanged(ExternalDisplayStatus status) {
    _externalDisplay = status;
    if (status.connected) {
      _peekPhoneUi = false;
      _patchAndSync({
        'connected': true,
        'transport': status.transport,
        'deviceName': status.routeName ?? 'External Display',
      });
      _ensureLiveComputation();
      notifyListeners();
    } else if (_resetDisconnectedIfIdle()) {
      notifyListeners();
    }
  }

  bool _resetDisconnectedIfIdle() {
    if (_externalDisplay.connected ||
        _live ||
        _wsClients.isNotEmpty ||
        _remoteClientWs != null ||
        _castV2Client != null) {
      return false;
    }
    _peekPhoneUi = false;
    _state = _state.copyWith(
      connected: false,
      transport: 'none',
      deviceName: '',
    );
    return true;
  }

  void setPeekPhoneUi(bool peek) {
    if (_peekPhoneUi == peek) return;
    _peekPhoneUi = peek;
    notifyListeners();
  }

  Future<void> disconnect() async {
    _live = false;
    await ParabolaPlatformService.instance.stopCastStream();
    _peekPhoneUi = false;
    _castFramePushDebounce?.cancel();
    _castFramePushDebounce = null;
    await _closeCastV2Client();
    await stopLanStageServer();
    await _closeRemoteClientWs();
    await ParabolaPlatformService.instance.disconnectExternalDisplay();

    if (ParabolaBridge.isAvailable) {
      final res = ParabolaBridge().applyCastRemoteAction('disconnect');
      if (res != null) {
        _state = _state.mergeRustStage(res);
      }
    }
    _state = _state.copyWith(
      connected: false,
      frozen: false,
      transport: 'none',
      deviceName: '',
    );
    _broadcastState();
    notifyListeners();
  }

  Future<void> resetForTest() async {
    _live = false;
    _peekPhoneUi = false;
    _externalDisplay = const ExternalDisplayStatus();
    _discoveredDevices = const [];
    _isScanningDevices = false;
    _castFramePushDebounce?.cancel();
    _castFramePushDebounce = null;
    castV2ClientFactoryOverride = null;
    await _closeCastV2Client();
    await stopLanStageServer();
    await _closeRemoteClientWs();
    if (ParabolaBridge.isAvailable) {
      ParabolaBridge().applyCastRemoteAction('disconnect');
    }
    _state = _initialDefaultState();
    notifyListeners();
  }

  Future<void> _closeCastV2Client() async {
    _activeCastDevice = null;
    if (_castV2Client != null) {
      try {
        await _castV2Client!.close();
      } catch (_) {}
      _castV2Client = null;
    }
  }

  void syncContext({
    String? viewMode,
    String? caseId,
    String? caseTitle,
    String? chartId,
    String? title,
    String? subtitle,
    double? jdUt,
    double? natalJdUt,
    double? lat,
    double? lon,
    bool? hasLocation,
    String? hsys,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
    String? reproducibilityFingerprint,
    double? globeLat,
    double? globeLon,
    double? globeZoom,
    bool? acg2dMode,
    double? skyAzimuthDeg,
    double? skyAltitudeDeg,
    double? skyFovScale,
    int? selectedPlanetIndex,
    bool? showAspects,
    bool? showLots,
    List<Map<String, dynamic>>? planets,
    List<double>? cusps,
    List<Map<String, dynamic>>? lots,
    List<Map<String, dynamic>>? aspects,
    List<Map<String, dynamic>>? acgCurves,
    List<Map<String, dynamic>>? acgCities,
    List<Map<String, dynamic>>? acgParans,
    Object? planetariumScene = _unset,
  }) {
    if (_state.frozen) {
      notifyListeners();
      return;
    }

    final patch = <String, dynamic>{
      'viewMode': ?viewMode,
      'caseId': ?caseId,
      'chartId': ?chartId,
      'title': ?title,
      'subtitle': ?subtitle,
      'jdUt': ?jdUt,
      'natalJdUt': ?natalJdUt,
      'lat': ?lat,
      'lon': ?lon,
      'hasLocation': ?hasLocation,
      'hsys': ?hsys,
      'siderealAyanamsa': ?siderealAyanamsa,
      'siderealConfig': ?siderealConfig,
      'reproducibilityFingerprint': ?reproducibilityFingerprint,
      'globeLat': ?globeLat,
      'globeLon': ?globeLon,
      'globeZoom': ?globeZoom,
      'acg2dMode': ?acg2dMode,
      'skyAzimuthDeg': ?skyAzimuthDeg,
      'skyAltitudeDeg': ?skyAltitudeDeg,
      'skyFovScale': ?skyFovScale,
      'selectedPlanetIndex': ?selectedPlanetIndex,
      'showAspects': ?showAspects,
      'showLots': ?showLots,
    };

    _state = _state.copyWith(
      viewMode: viewMode,
      caseId: caseId ?? _unset,
      caseTitle: caseTitle ?? _unset,
      chartId: chartId ?? _unset,
      title: title,
      subtitle: subtitle,
      jdUt: jdUt,
      natalJdUt: natalJdUt,
      lat: lat,
      lon: lon,
      hasLocation: hasLocation,
      hsys: hsys,
      siderealAyanamsa:
          siderealAyanamsa ?? _unset,
      siderealConfig: siderealConfig ?? _unset,
      reproducibilityFingerprint: reproducibilityFingerprint ?? _unset,
      globeLat: globeLat,
      globeLon: globeLon,
      globeZoom: globeZoom,
      acg2dMode: acg2dMode,
      skyAzimuthDeg: skyAzimuthDeg,
      skyAltitudeDeg: skyAltitudeDeg,
      skyFovScale: skyFovScale,
      selectedPlanetIndex:
          selectedPlanetIndex ?? _unset,
      showAspects: showAspects,
      showLots: showLots,
      planets: planets,
      cusps: cusps,
      lots: lots,
      aspects: aspects,
      acgCurves: acgCurves,
      acgCities: acgCities,
      acgParans: acgParans,
      planetariumScene: planetariumScene,
      revision: _state.revision + 1,
    );

    if (patch.isNotEmpty && ParabolaBridge.isAvailable) {
      final res = ParabolaBridge().updateCastStageState(patch);
      if (res != null) {
        _state = _state.mergeRustStage(res);
      }
    }
    _ensureLiveComputation();
    _broadcastState();
    _notifyOutsideBuild();
  }

  bool _notifyQueued = false;

  /// Screens sync the stage from their own change handlers, which can fire
  /// while a frame is building (e.g. a chart loading in didChangeDependencies);
  /// rebuilding listeners then is an error, so defer to after that frame.
  void _notifyOutsideBuild() {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      notifyListeners();
      return;
    }
    if (_notifyQueued) return;
    _notifyQueued = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyQueued = false;
      notifyListeners();
    });
  }

  void syncFromWindingController(
    WindingController w, {
    String? chartTitle,
    String? locationName,
    String? viewMode,
  }) {
    syncContext(
      viewMode: viewMode ?? 'chart',
      title: chartTitle,
      subtitle: locationName,
      jdUt: w.currentJd,
      natalJdUt: w.natalJd,
      lat: w.lat,
      lon: w.lon,
      hasLocation: w.hasLocation,
      hsys: w.hsys,
      siderealAyanamsa: w.siderealAyanamsa,
      siderealConfig: w.siderealConfig,
      reproducibilityFingerprint: w.reproducibilityFingerprint,
      planets: w.planets,
      cusps: w.cusps,
      lots: w.lots,
      aspects: w.aspects,
    );
  }

  void setMode(String mode) {
    applyRemoteAction('set_mode', viewMode: mode);
  }

  void stepTimeDays(double deltaDays) {
    applyRemoteAction('step_time', deltaDays: deltaDays);
  }

  void jumpNow() {
    applyRemoteAction('jump_now');
  }

  void jumpNatal() {
    applyRemoteAction('jump_natal');
  }

  void panViewport(double dx, double dy) {
    applyRemoteAction('pan_viewport', deltaX: dx, deltaY: dy);
  }

  void zoomViewport(double factor) {
    applyRemoteAction('zoom_viewport', zoomFactor: factor);
  }

  void selectPlanet(int? index) {
    applyRemoteAction('select_planet', planetIndex: index);
  }

  void toggleAspects() {
    applyRemoteAction('toggle_aspects');
  }

  void toggleLots() {
    applyRemoteAction('toggle_lots');
  }

  void toggleFreeze() {
    applyRemoteAction('toggle_freeze');
  }

  void loadCaseChartOnStage({
    String? caseId,
    String? caseTitle,
    required Map<String, dynamic> chart,
  }) {
    if (caseId != null) {
      StageFollow.instance.openOnStage('/chart_view', {'caseId': caseId, 'chartId': ?chart['id']});
    }
    final resolvedJd = _resolveChartJdUt(chart) ?? nowUtcJd();
    final lat = (chart['lat'] as num?)?.toDouble();
    final lon = (chart['lon'] as num?)?.toDouble();
    final label = (chart['label'] as String?)?.trim();
    final locName = (chart['locationName'] as String?)?.trim();
    syncContext(
      caseId: caseId,
      caseTitle: caseTitle,
      chartId: chart['id'] as String?,
      title: (label != null && label.isNotEmpty) ? label : 'Case Chart',
      subtitle: (locName != null && locName.isNotEmpty)
          ? locName
          : (lat != null && lon != null
              ? '${lat.toStringAsFixed(2)}°, ${lon.toStringAsFixed(2)}°'
              : 'Houseless Chart'),
      jdUt: resolvedJd,
      natalJdUt: resolvedJd,
      lat: lat ?? 0.0,
      lon: lon ?? 0.0,
      hasLocation: lat != null && lon != null,
      hsys: (chart['hsys'] as String?) ?? 'W',
      siderealAyanamsa: (chart['siderealAyanamsa'] as num?)?.toInt(),
      siderealConfig: (chart['siderealConfig'] as Map?)?.cast<String, dynamic>(),
      reproducibilityFingerprint:
          chart['reproducibilityFingerprint'] as String?,
      planets: const [],
      cusps: const [],
      lots: const [],
      aspects: const [],
      acgCurves: const [],
      acgParans: const [],
      planetariumScene: null,
    );
  }

  double? _resolveChartJdUt(Map<String, dynamic> chart) {
    final direct = (chart['jdUt'] as num?)?.toDouble();
    if (direct != null) return direct;
    final y = (chart['year'] as num?)?.toInt();
    if (y == null) return null;
    final m = (chart['month'] as num?)?.toInt() ?? 1;
    final d = (chart['day'] as num?)?.toInt() ?? 1;
    final timeStr = (chart['timeStr'] as String?) ?? '12:00:00';
    final parts = timeStr.split(':');
    final h = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 12) : 12;
    final min = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final sec = parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
    if (ParabolaBridge.isAvailable) {
      final loc = (chart['locationName'] as String?) ?? '';
      if (loc.isNotEmpty) {
        final resolved = ParabolaBridge().resolveLocalDateTime(
          year: y,
          month: m,
          day: d,
          hour: h,
          minute: min,
          second: sec,
          locationName: loc,
        );
        if (resolved != null) return resolved.jdUt;
      }
    }
    return utcDateTimeToJd(DateTime.utc(y, m, d, h, min, sec));
  }

  void applyRemoteCommandMap(Map<String, dynamic> cmd) {
    final action = (cmd['action'] as String?)?.trim();
    if (action == null || action.isEmpty) return;
    applyRemoteAction(
      action,
      deltaDays: (cmd['deltaDays'] ?? cmd['delta_days'] as num?)?.toDouble(),
      deltaX: (cmd['deltaX'] ?? cmd['delta_x'] as num?)?.toDouble(),
      deltaY: (cmd['deltaY'] ?? cmd['delta_y'] as num?)?.toDouble(),
      zoomFactor:
          (cmd['zoomFactor'] ?? cmd['zoom_factor'] as num?)?.toDouble(),
      viewMode:
          (cmd['viewMode'] ?? cmd['view_mode'] ?? cmd['mode']) as String?,
      planetIndex:
          (cmd['planetIndex'] ?? cmd['planet_index'] as num?)?.toInt(),
    );
  }

  void applyRemoteAction(
    String action, {
    double? deltaDays,
    double? deltaX,
    double? deltaY,
    double? zoomFactor,
    String? viewMode,
    int? planetIndex,
  }) {
    if (_remoteClientWs != null) {
      try {
        _remoteClientWs!.add(jsonEncode({
          'type': 'remote_action',
          'action': action,
          'deltaDays': ?deltaDays,
          'deltaX': ?deltaX,
          'deltaY': ?deltaY,
          'zoomFactor': ?zoomFactor,
          'viewMode': ?viewMode,
          'planetIndex': ?planetIndex,
        }));
      } catch (_) {}
    }

    bool jdChanged = false;
    if (ParabolaBridge.isAvailable) {
      final prevJd = _state.jdUt;
      final res = ParabolaBridge().applyCastRemoteAction(
        action,
        deltaDays: deltaDays,
        deltaX: deltaX,
        deltaY: deltaY,
        zoomFactor: zoomFactor,
        viewMode: viewMode,
        planetIndex: planetIndex,
      );
      if (res != null) {
        _state = _state.mergeRustStage(res);
        jdChanged = (_state.jdUt - prevJd).abs() > 1e-9;
      } else {
        jdChanged = _applyRemoteFallback(
          action,
          deltaDays: deltaDays,
          deltaX: deltaX,
          deltaY: deltaY,
          zoomFactor: zoomFactor,
          viewMode: viewMode,
          planetIndex: planetIndex,
        );
      }
    } else {
      jdChanged = _applyRemoteFallback(
        action,
        deltaDays: deltaDays,
        deltaX: deltaX,
        deltaY: deltaY,
        zoomFactor: zoomFactor,
        viewMode: viewMode,
        planetIndex: planetIndex,
      );
    }

    if (action == 'disconnect') {
      disconnect();
      return;
    }

    if (jdChanged ||
        (_state.viewMode == 'acg_globe' && _state.acgCurves.isEmpty) ||
        (_state.viewMode == 'zr' && _state.zrPeriods.isEmpty) ||
        ((_state.viewMode == 'planetarium_sky' ||
                _state.viewMode == 'planetarium_solar') &&
            _state.planetariumScene == null)) {
      _ensureLiveComputation(forceRecompute: jdChanged);
    }
    _broadcastState();
    notifyListeners();
  }

  bool _applyRemoteFallback(
    String action, {
    double? deltaDays,
    double? deltaX,
    double? deltaY,
    double? zoomFactor,
    String? viewMode,
    int? planetIndex,
  }) {
    final prevJd = _state.jdUt;
    var bump = true;
    switch (action) {
      case 'step_time':
        _state = _state.copyWith(jdUt: _state.jdUt + (deltaDays ?? 1.0));
        break;
      case 'jump_now':
        _state = _state.copyWith(jdUt: nowUtcJd());
        break;
      case 'jump_natal':
        _state = _state.copyWith(jdUt: _state.natalJdUt);
        break;
      case 'pan_viewport':
        final dx = deltaX ?? 0.0;
        final dy = deltaY ?? 0.0;
        if (_state.viewMode == 'planetarium_sky') {
          _state = _state.copyWith(
            skyAzimuthDeg: (_state.skyAzimuthDeg + dx) % 360.0,
            skyAltitudeDeg: (_state.skyAltitudeDeg + dy).clamp(-89.0, 89.0),
          );
        } else if (_state.viewMode == 'planetarium_solar') {
          _state = _state.copyWith(
            orreryYawDeg: (_state.orreryYawDeg + dx) % 360.0,
            orreryPitchDeg: (_state.orreryPitchDeg + dy).clamp(-85.0, 85.0),
          );
        } else {
          var nextLon = (_state.globeLon + dx) % 360.0;
          if (nextLon > 180.0) nextLon -= 360.0;
          if (nextLon < -180.0) nextLon += 360.0;
          _state = _state.copyWith(
            globeLon: nextLon,
            globeLat: (_state.globeLat + dy).clamp(-85.0, 85.0),
          );
        }
        break;
      case 'zoom_viewport':
        final f = (zoomFactor ?? 1.0).clamp(0.25, 4.0);
        if (_state.viewMode == 'planetarium_sky') {
          _state = _state.copyWith(
            skyFovScale: (_state.skyFovScale * f).clamp(0.4, 5.0),
          );
        } else if (_state.viewMode == 'planetarium_solar') {
          _state = _state.copyWith(
            orreryZoom: (_state.orreryZoom * f).clamp(0.4, 5.0),
          );
        } else {
          _state = _state.copyWith(
            globeZoom: (_state.globeZoom * f).clamp(0.4, 5.0),
          );
        }
        break;
      case 'set_mode':
        if (viewMode != null && viewMode.trim().isNotEmpty) {
          _state = _state.copyWith(viewMode: viewMode.trim());
        } else {
          bump = false;
        }
        break;
      case 'select_planet':
        _state = _state.copyWith(selectedPlanetIndex: planetIndex);
        break;
      case 'toggle_aspects':
        _state = _state.copyWith(showAspects: !_state.showAspects);
        break;
      case 'toggle_lots':
        _state = _state.copyWith(showLots: !_state.showLots);
        break;
      case 'toggle_freeze':
        _state = _state.copyWith(frozen: !_state.frozen);
        break;
      case 'disconnect':
        _state = _state.copyWith(
          connected: false,
          frozen: false,
          transport: 'none',
          deviceName: '',
        );
        break;
      default:
        bump = false;
        break;
    }
    if (bump) {
      _state = _state.copyWith(revision: _state.revision + 1);
    }
    return (_state.jdUt - prevJd).abs() > 1e-9;
  }

  void _patchAndSync(Map<String, dynamic> patch) {
    _state = _state.mergeRustStage(patch).copyWith(revision: _state.revision + 1);
    if (ParabolaBridge.isAvailable) {
      final res = ParabolaBridge().updateCastStageState(patch);
      if (res != null) {
        _state = _state.mergeRustStage(res);
      }
    }
    _broadcastState();
  }

  void _ensureLiveComputation({bool forceRecompute = false}) {
    if (!ParabolaBridge.isAvailable) {
      if ((_state.viewMode == 'planetarium_sky' ||
              _state.viewMode == 'planetarium_solar') &&
          (_state.planetariumScene == null || forceRecompute)) {
        _state = _state.copyWith(
          planetariumScene: PlanetariumScene.demoFallback(
            jdUt: _state.jdUt,
            hasObserver: _state.hasLocation,
            lat: _state.lat,
            lon: _state.lon,
          ),
        );
      }
      return;
    }

    final bridge = ParabolaBridge();
    if (_state.planets.isEmpty || forceRecompute) {
      final analysis = bridge.getChartAnalysis(
        jdUt: _state.jdUt,
        lat: _state.lat,
        lon: _state.lon,
        hsys: _state.hsys,
        siderealAyanamsa: _state.siderealAyanamsa,
        siderealConfig: _state.siderealConfig,
      );
      if (analysis != null) {
        _state = _state.copyWith(
          reproducibilityFingerprint:
              analysis['reproducibilityFingerprint'] as String?,
          planets: asMapList(analysis['planets']),
          cusps: _state.hasLocation
              ? ((analysis['cusps'] as List?) ?? const [])
                  .whereType<num>()
                  .map((e) => e.toDouble())
                  .toList()
              : const <double>[],
          lots: _state.hasLocation
              ? asMapList(analysis['lots'])
              : const <Map<String, dynamic>>[],
          aspects: asMapList(analysis['aspects']),
        );
      }
    }

    if (_state.viewMode == 'acg_globe' &&
        (_state.acgCurves.isEmpty || forceRecompute)) {
      final acg = bridge.getAcgMapData(jdUt: _state.jdUt);
      if (acg != null) {
        _state = _state.copyWith(
          acgCurves: asMapList(acg['curves']),
          acgCities: asMapList(acg['cities']),
          acgParans: asMapList(acg['parans']),
        );
      }
    }

    if (_state.viewMode == 'zr' &&
        _state.hasLocation &&
        (_state.zrPeriods.isEmpty || forceRecompute)) {
      final zr = bridge.getZrPeriods(
        jdUt: _state.natalJdUt,
        lat: _state.lat,
        lon: _state.lon,
        hsys: _state.hsys,
        lotIndex: _state.zrLotIndex,
        siderealAyanamsa: _state.siderealAyanamsa,
        siderealConfig: _state.siderealConfig,
      );
      if (zr != null) {
        _state = _state.copyWith(zrPeriods: asMapList(zr['l1']));
      }
    }

    if ((_state.viewMode == 'planetarium_sky' ||
            _state.viewMode == 'planetarium_solar') &&
        (_state.planetariumScene == null || forceRecompute)) {
      final frame = bridge.getPlanetariumFrame(
        jdUt: _state.jdUt,
        lat: _state.hasLocation ? _state.lat : null,
        lon: _state.hasLocation ? _state.lon : null,
      );
      if (frame != null) {
        _state = _state.copyWith(
          planetariumScene: PlanetariumScene.fromJson(frame),
        );
      }
    }
  }

  void _broadcastState() {
    final jsonMap = _state.toJson();
    _queueFollow();
    if (_wsClients.isNotEmpty) {
      final encoded = jsonEncode({'type': 'stage_state', 'state': jsonMap});
      for (final ws in List<WebSocket>.from(_wsClients)) {
        try {
          ws.add(encoded);
        } catch (_) {
          _wsClients.remove(ws);
        }
      }
    }
    _scheduleCastV2FramePush();
  }

  void _scheduleCastV2FramePush() {
    final client = _castV2Client;
    final url = _lanServerUrl;
    if (_live || client == null || client.isClosed || url == null || _activeCastDevice == null) {
      return;
    }
    _castFramePushDebounce?.cancel();
    _castFramePushDebounce = Timer(const Duration(milliseconds: 350), () {
      final active = _castV2Client;
      final baseUrl = _lanServerUrl;
      if (active == null || active.isClosed || baseUrl == null) return;
      final frameUrl =
          '${baseUrl}stage_frame.png?rev=${_state.revision}&t=${DateTime.now().millisecondsSinceEpoch}';
      active.loadStageFrame(
        imageUrl: frameUrl,
        title: _state.title,
        subtitle: _state.subtitle,
      );
    });
  }

  /// Streams the app itself, laid out for a desktop, to the TV's built-in
  /// mirroring receiver. False where the phone or the TV can't; then
  /// [connectToCastDevice] sends still pictures instead.
  Future<bool> _startLiveCast(DiscoveredCastDevice dev) async {
    final platform = ParabolaPlatformService.instance;
    // shortcut: Android only; iPhones and desktops need their own encoder behind startCastStream.
    if (!Platform.isAndroid && platform.startCastStreamOverride == null) return false;
    await _closeCastV2Client();
    CastV2Client? client;
    try {
      final factory = castV2ClientFactoryOverride;
      client = factory != null
          ? await factory(dev)
          : await CastV2Client.connect(dev.host, port: dev.port > 0 ? dev.port : 8009);
      final s = await client.startMirroring();
      if (s != null) {
        await _pushFollow();
        if (await platform.startCastStream({
          'host': dev.host,
          'port': s.udpPort,
          'senderSsrc': s.senderSsrc,
          'receiverSsrc': s.receiverSsrc,
          'aesKey': s.aesKey,
          'aesIvMask': s.aesIvMask,
          'width': s.width,
          'height': s.height,
          'fps': s.fps,
          'bitrate': s.bitrate,
        })) {
          final active = client;
          _castV2Client = active;
          _activeCastDevice = dev;
          _live = true;
          _peekPhoneUi = false;
          // The TV closes the connection when it is switched off or someone else casts.
          unawaited(active.messages.drain<void>().whenComplete(() {
            if (_live && identical(_castV2Client, active)) disconnect();
          }));
          _patchAndSync({'connected': true, 'transport': 'chromecast_live', 'deviceName': dev.name});
          notifyListeners();
          return true;
        }
      }
    } catch (e) {
      debugPrint('Live cast unavailable: $e');
    }
    await client?.close();
    return false;
  }

  /// Connects directly to [dev] over Castv2 TLS (`port 8009`) when Chromecast,
  /// backed by a subnet-matched local LAN `/stage_frame.png` HTTP stream.
  Future<({bool connectedDirect, String? lanUrl, String message})>
      connectToCastDevice(DiscoveredCastDevice dev) async {
    if (dev.isChromecast && dev.host.isNotEmpty && await _startLiveCast(dev)) {
      return (
        connectedDirect: true,
        lanUrl: null,
        message: dev.name,
      );
    }
    final lanUrl = await startLanStageServer(targetHost: dev.host);
    if (lanUrl == null) {
      return (
        connectedDirect: false,
        lanUrl: null,
        message: 'Casting to ${dev.name} was cancelled.',
      );
    }
    if (!dev.isChromecast || dev.host.isEmpty) {
      return (
        connectedDirect: false,
        lanUrl: lanUrl,
        message:
            'Ready for ${dev.name}: select system mirror or open $lanUrl on receiver.',
      );
    }

    await _closeCastV2Client();
    try {
      final factory = castV2ClientFactoryOverride;
      final client = factory != null
          ? await factory(dev)
          : await CastV2Client.connect(dev.host, port: dev.port > 0 ? dev.port : 8009);
      _castV2Client = client;
      _activeCastDevice = dev;
      _peekPhoneUi = false;
      final frameUrl =
          '${lanUrl}stage_frame.png?rev=${_state.revision}&t=${DateTime.now().millisecondsSinceEpoch}';
      final loaded = await client.loadStageFrame(
        imageUrl: frameUrl,
        title: _state.title,
        subtitle: _state.subtitle,
      );
      if (loaded) {
        _patchAndSync({
          'connected': true,
          'transport': 'chromecast_castv2',
          'deviceName': dev.name,
        });
        notifyListeners();
        return (
          connectedDirect: true,
          lanUrl: lanUrl,
          message: 'Casting directly to ${dev.name} (${dev.host}:${dev.port}).',
        );
      }
    } catch (_) {}

    await _closeCastV2Client();
    notifyListeners();
    return (
      connectedDirect: false,
      lanUrl: lanUrl,
      message:
          'Direct Castv2 session unavailable for ${dev.name}; LAN URL $lanUrl ready.',
    );
  }

  // ── Pure-Dart Built-In FOSS LAN Smart-TV / Browser Receiver ─────────────────

  static const List<int> _fallback1x1Png = <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x60, 0x60, 0x60,
    0x00, 0x00, 0x00, 0x05, 0x00, 0x01, 0xA5, 0xF6, 0x45, 0x40, 0x00, 0x00,
    0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ];

  void _applyCorsHeaders(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Methods', 'GET, OPTIONS');
    res.headers.set('Access-Control-Allow-Headers', '*');
  }

  /// The stage's URL, or null if [stopLanStageServer] ran before it was ready.
  Future<String?> startLanStageServer({
    InternetAddress? bindAddress,
    int port = 0,
    String? targetHost,
  }) async {
    final stops = _lanStops;
    final running = _lanServer;
    if (running != null && _lanServerUrl != null) {
      if (targetHost != null && targetHost.trim().isNotEmpty) {
        final matchedIp = await _resolveLanDisplayHost(
          running.address,
          targetHost: targetHost,
        );
        if (stops != _lanStops) return null;
        _lanServerUrl = 'http://$matchedIp:${running.port}/$_lanToken/';
      }
      _ensureLiveComputation();
      return _lanServerUrl;
    }
    _ensureLiveComputation();
    final address = bindAddress ?? InternetAddress.anyIPv4;
    final server = await HttpServer.bind(address, port);
    if (stops != _lanStops) {
      await server.close(force: true);
      return null;
    }
    _lanServer = server;
    final rng = Random.secure();
    _lanToken = List.generate(16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final tokenPrefix = '/$_lanToken';
    final hostIp = await _resolveLanDisplayHost(address, targetHost: targetHost);
    if (stops != _lanStops) return null; // The stop closed the server.
    _lanServerUrl = 'http://$hostIp:${server.port}/$_lanToken/';

    server.listen((HttpRequest req) async {
      try {
        final rawPath = req.uri.path;
        if (rawPath != tokenPrefix && !rawPath.startsWith('$tokenPrefix/')) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final path = rawPath.substring(tokenPrefix.length);
        if (path.isEmpty) {
          await req.response.redirect(Uri.parse('$tokenPrefix/'),
              status: HttpStatus.movedPermanently);
          return;
        }
        _applyCorsHeaders(req.response);
        if (req.method.toUpperCase() == 'OPTIONS') {
          req.response.statusCode = HttpStatus.noContent;
          await req.response.close();
          return;
        }
        if (WebSocketTransformer.isUpgradeRequest(req) &&
            path == '/ws') {
          final ws = await WebSocketTransformer.upgrade(req);
          _wsClients.add(ws);
          _peekPhoneUi = false;
          _ensureLiveComputation();
          if (!_state.connected) {
            _patchAndSync({
              'connected': true,
              'transport': 'lan_web_receiver',
              'deviceName': 'TV / LAN Browser (${req.connectionInfo?.remoteAddress.address ?? hostIp})',
            });
          } else {
            _broadcastState();
          }
          notifyListeners();

          ws.listen(
            (data) {
              if (data is String) {
                try {
                  final msg = jsonDecode(data);
                  if (msg is Map<String, dynamic>) {
                    applyRemoteCommandMap(msg);
                  }
                } catch (_) {}
              }
            },
            onDone: () {
              _wsClients.remove(ws);
              _resetDisconnectedIfIdle();
              notifyListeners();
            },
            onError: (_) => _wsClients.remove(ws),
          );
          return;
        }

        if (path == '/coastlines.json') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.json;
          req.response.headers.set('Cache-Control', 'public, max-age=3600');
          req.response.write(jsonEncode(kGlobeLandRings));
          await req.response.close();
          return;
        }

        if (path == '/state') {
          _ensureLiveComputation();
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.json;
          req.response.headers.set('Cache-Control', 'no-store');
          req.response.write(jsonEncode(_state.toJson()));
          await req.response.close();
          return;
        }

        if (path == '/stage_frame.png') {
          _ensureLiveComputation();
          Uint8List? png;
          // The designed TV workspace; the Rust image is the fallback.
          try {
            final rev = _state.revision;
            if (_tvFrameRev != rev || _tvFrame == null) {
              _tvFrame = await renderTvStagePng(_state);
              _tvFrameRev = rev;
            }
            png = _tvFrame;
          } catch (_) {
            png = null;
          }
          if (png == null && ParabolaBridge.isAvailable) {
            png = ParabolaBridge().renderCastStagePng(
              state: _state.toRustStageMap(),
              width: 1280,
              height: 720,
            );
          }
          final bytes = (png != null && png.isNotEmpty)
              ? png
              : Uint8List.fromList(_fallback1x1Png);
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType('image', 'png');
          req.response.headers.set('Cache-Control', 'no-store');
          req.response.add(bytes);
          await req.response.close();
          return;
        }

        if (path == '/health') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"ok":true,"app":"PARABOLA","revision":${_state.revision}}');
          await req.response.close();
          return;
        }

        _ensureLiveComputation();
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.html;
        req.response.headers.set('Cache-Control', 'no-store');
        req.response.write(_buildLanStageHtml());
        await req.response.close();
      } catch (_) {
        try {
          await req.response.close();
        } catch (_) {}
      }
    });

    notifyListeners();
    return _lanServerUrl;
  }

  Future<void> stopLanStageServer() async {
    _lanStops++;
    for (final ws in List<WebSocket>.from(_wsClients)) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _wsClients.clear();
    if (_lanServer != null) {
      try {
        await _lanServer!.close(force: true);
      } catch (_) {}
      _lanServer = null;
      _lanServerUrl = null;
    }
    notifyListeners();
  }

  Future<bool> connectToRemoteStageWs(String wsUrl) async {
    await _closeRemoteClientWs();
    try {
      final ws = await WebSocket.connect(wsUrl);
      _remoteClientWs = ws;
      _peekPhoneUi = false;
      _state = _state.copyWith(
        connected: true,
        transport: 'lan_ws_remote',
        deviceName: wsUrl,
      );
      ws.listen(
        (raw) {
          if (raw is String) {
            try {
              final decoded = jsonDecode(raw);
              if (decoded is Map && decoded['state'] is Map) {
                final s = (decoded['state'] as Map).cast<String, dynamic>();
                _state = _state.mergeFullPayload(s);
                notifyListeners();
              }
            } catch (_) {}
          }
        },
        onDone: () {
          _remoteClientWs = null;
          _resetDisconnectedIfIdle();
          notifyListeners();
        },
      );
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _closeRemoteClientWs() async {
    if (_remoteClientWs != null) {
      try {
        await _remoteClientWs!.close();
      } catch (_) {}
      _remoteClientWs = null;
    }
  }

  /// Ranks LAN IPv4 addresses by subnet match against [targetHost], adapter kind,
  /// and private RFC1918 preference so Chromecast receives a reachable phone URL.
  static String selectBestLanIpv4(
    List<({String interfaceName, String ip})> candidates, {
    String? targetHost,
  }) {
    final targetParts = (targetHost ?? '').trim().split('.');
    final hasTargetV4 = targetParts.length == 4 &&
        targetParts.every((p) => int.tryParse(p) != null);

    var bestIp = '127.0.0.1';
    var bestScore = -1000000;

    for (final c in candidates) {
      final ip = c.ip.trim();
      if (!MdnsCastScanner.isUsableLanIpv4(ip)) continue;
      final parts = ip.split('.');
      final nic = c.interfaceName.trim().toLowerCase();
      var score = 0;

      if (hasTargetV4 && parts.length == 4) {
        if (parts[0] == targetParts[0] &&
            parts[1] == targetParts[1] &&
            parts[2] == targetParts[2]) {
          score += 1000;
        } else if (parts[0] == targetParts[0] && parts[1] == targetParts[1]) {
          score += 500;
        }
      }

      if (nic.startsWith('wlan') ||
          nic.startsWith('wl') ||
          nic.startsWith('eth') ||
          nic.startsWith('en') ||
          nic.contains('wi-fi') ||
          nic.contains('ethernet')) {
        score += 200;
      }

      if (!MdnsCastScanner.isEligibleLanInterfaceName(nic)) {
        score -= 400;
      }

      final first = int.tryParse(parts[0]) ?? 0;
      final second = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
      if (first == 192 && second == 168 ||
          first == 10 ||
          (first == 172 && second >= 16 && second <= 31)) {
        score += 50;
      }

      if (score > bestScore) {
        bestScore = score;
        bestIp = ip;
      }
    }
    return bestIp;
  }

  Future<String> _resolveLanDisplayHost(
    InternetAddress bound, {
    String? targetHost,
  }) async {
    if (bound.address == '127.0.0.1' || bound.address == '::1') {
      return '127.0.0.1';
    }
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final candidates = <({String interfaceName, String ip})>[];
      for (final nic in interfaces) {
        for (final addr in nic.addresses) {
          if (!addr.isLoopback) {
            candidates.add((interfaceName: nic.name, ip: addr.address));
          }
        }
      }
      if (candidates.isNotEmpty) {
        return selectBestLanIpv4(candidates, targetHost: targetHost);
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  String _buildLanStageHtml() {
    final initialJson = jsonEncode(_state.toJson()).replaceAll('<', r'\u003c');
    return _lanStageHtmlTemplate.replaceFirst(
      '__INITIAL_STATE_JSON__',
      initialJson,
    );
  }

  static const String _lanStageHtmlTemplate = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>PARABOLA — Wide Display Stage</title>
<style>
  :root {
    --bg:#060A10; --panel:rgba(16,23,36,0.86); --card:#0C1320; --border:#23314A;
    --text:#EDF2FA; --muted:#8E9BB5; --accent:#00F0FF; --primary:#7B5EFF; --gold:#F5C85B;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  body {
    background: radial-gradient(circle at 22% 18%, #121D34 0%, var(--bg) 72%);
    color: var(--text);
    font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
    height: 100vh; display: flex; flex-direction: column; overflow: hidden;
  }
  header {
    display: flex; align-items: center; justify-content: space-between; gap: 16px;
    padding: 12px 24px; border-bottom: 1px solid var(--border);
    background: rgba(11,17,28,0.92); backdrop-filter: blur(8px);
  }
  .brand { font-size: 11px; font-weight: 800; letter-spacing: 2.2px; color: var(--accent); }
  .title { font-size: 19px; font-weight: 800; line-height: 1.2; }
  .sub { font-size: 12px; color: var(--muted); }
  .hdr-right { display: flex; align-items: center; gap: 10px; }
  .badge {
    padding: 5px 12px; border-radius: 999px; border: 1px solid var(--border);
    background: var(--card); font-size: 11px; font-weight: 800; letter-spacing: 0.9px;
    color: var(--gold); text-transform: uppercase;
  }
  .ws-dot { width: 9px; height: 9px; border-radius: 50%; background: #4ADE80; box-shadow: 0 0 8px #4ADE80; }
  .ws-dot.offline { background: #F87171; box-shadow: none; }
  .btn {
    background: var(--card); color: var(--text); border: 1px solid var(--border);
    border-radius: 8px; padding: 6px 11px; font-size: 12px; font-weight: 700; cursor: pointer;
  }
  .btn:hover { border-color: var(--accent); color: var(--accent); }
  main {
    flex: 1; display: grid; grid-template-columns: 1.25fr 0.75fr; gap: 18px;
    padding: 16px 24px; min-height: 0;
  }
  @media (max-width: 960px) {
    main { grid-template-columns: 1fr; grid-template-rows: 1.1fr 0.9fr; overflow-y: auto; }
  }
  .panel {
    background: var(--panel); border: 1px solid var(--border); border-radius: 18px;
    padding: 16px; display: flex; flex-direction: column; min-height: 0; overflow: hidden;
  }
  #stagePrimary { align-items: center; justify-content: center; position: relative; }
  #wheel { width: 100%; height: 100%; max-width: 660px; max-height: 660px; }
  #stageCanvas { width: 100%; height: 100%; display: none; border-radius: 12px; cursor: grab; touch-action: none; }
  #zrWrap { width: 100%; height: 100%; display: none; overflow-y: auto; }
  .sidebar { overflow-y: auto; gap: 12px; }
  .sec-hdr { font-size: 11px; font-weight: 800; letter-spacing: 1.4px; color: var(--accent); margin-bottom: 8px; }
  .spotlight {
    background: rgba(245,200,91,0.10); border: 1px solid rgba(245,200,91,0.42);
    border-radius: 12px; padding: 10px 12px; margin-bottom: 10px;
  }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  th, td { padding: 7px 8px; border-bottom: 1px solid rgba(35,49,74,0.55); text-align: left; }
  th { color: var(--muted); font-size: 10px; letter-spacing: 1px; text-transform: uppercase; }
  tbody tr { cursor: pointer; }
  tbody tr:hover { background: rgba(123,94,255,0.12); }
  .sel { background: rgba(0,240,255,0.14); color: var(--accent); font-weight: 700; }
  .chips { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 4px; }
  .chip {
    background: var(--card); border: 1px solid var(--border); border-radius: 8px;
    padding: 4px 8px; font-size: 11px; color: var(--text);
  }
  .rx { color: #FF7878; font-size: 10px; font-weight: 800; margin-left: 3px; }
</style>
</head>
<body>
<header>
  <div>
    <div class="brand">PARABOLA WIDE STAGE</div>
    <div id="title" class="title">PARABOLA Live Stage</div>
    <div id="sub" class="sub">Synchronized Telemetry</div>
  </div>
  <div class="hdr-right">
    <div id="wsDot" class="ws-dot" title="WebSocket Live Sync"></div>
    <div id="badge" class="badge">CHART</div>
    <button class="btn" onclick="toggleFullscreen()">Fullscreen</button>
  </div>
</header>
<main>
  <section id="stagePrimary" class="panel">
    <svg id="wheel" viewBox="-300 -300 600 600"></svg>
    <canvas id="stageCanvas"></canvas>
    <div id="zrWrap"></div>
  </section>
  <section class="panel sidebar">
    <div id="spotlight"></div>
    <div>
      <div class="sec-hdr">PLANETARY TELEMETRY</div>
      <table>
        <thead><tr><th>Body</th><th>Longitude</th><th>House</th></tr></thead>
        <tbody id="rows"></tbody>
      </table>
    </div>
    <div id="aspectsSec" style="margin-top:12px;"></div>
    <div id="lotsSec" style="margin-top:10px;"></div>
  </section>
</main>
<script>
const SIGNS = ["♈","♉","♊","♋","♌","♍","♎","♏","♐","♑","♒","♓"];
const SIGN_NAMES = ["Ari","Tau","Gem","Can","Leo","Vir","Lib","Sco","Sag","Cap","Aqu","Pis"];
const SCOLORS = ["#FF6B6B","#6BCB77","#FFD93D","#4D9FFF"];
const BODY_GLYPHS = {
  "Sun":"☉","Moon":"☽","Mercury":"☿","Venus":"♀","Mars":"♂",
  "Jupiter":"♃","Saturn":"♄","Uranus":"♅","Neptune":"♆","Pluto":"♇",
  "North Node":"☊","True Node":"☊","Mean Node":"☊","South Node":"☋","Chiron":"⚷"
};
const ASPECT_COLORS = {
  "Conjunction":"#F5C85B","Opposition":"#FF4A6B","Trine":"#00E676",
  "Square":"#FF6B6B","Sextile":"#00F0FF","Quincunx":"#AA88FF"
};
const ASPECT_GLYPHS = {
  "Conjunction":"☌","Opposition":"☍","Trine":"△","Square":"□","Sextile":"⚹","Quincunx":"⚻"
};
const PLANET_COLORS = {
  "Sun":"#F5C85B","Moon":"#E0E8FF","Mercury":"#7CE0F4","Venus":"#4ADE80",
  "Mars":"#FF6B6B","Jupiter":"#C084FC","Saturn":"#94A3B8","Uranus":"#38BDF8",
  "Neptune":"#818CF8","Pluto":"#F472B6"
};

let currentState = __INITIAL_STATE_JSON__;
let coastlineRings = [];
let activeWs = null;

fetch("coastlines.json").then(r => r.ok ? r.json() : []).then(rings => {
  if (Array.isArray(rings)) {
    coastlineRings = rings;
    if (currentState.viewMode === "acg_globe") render(currentState);
  }
}).catch(() => {});

function toggleFullscreen() {
  if (!document.fullscreenElement) {
    document.documentElement.requestFullscreen?.().catch(() => {});
  } else {
    document.exitFullscreen?.().catch(() => {});
  }
}

function sendCmd(obj) {
  if (activeWs && activeWs.readyState === 1) {
    activeWs.send(JSON.stringify(obj));
  }
}

function getLon(obj) {
  if (!obj) return 0;
  const v = obj.lon !== undefined && obj.lon !== null ? obj.lon : obj.longitude;
  return Number(v || 0);
}

function bodyGlyph(name) {
  return BODY_GLYPHS[name] || "•";
}

function escHtml(s) {
  return String(s == null ? "" : s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function fmtLon(lon) {
  const norm = ((Number(lon) % 360) + 360) % 360;
  const s = Math.floor(norm / 30);
  const rem = norm % 30;
  const d = Math.floor(rem);
  const m = Math.floor((rem - d) * 60);
  return SIGNS[s] + " " + String(d).padStart(2,"0") + "°" + String(m).padStart(2,"0") + "' " + SIGN_NAMES[s];
}

function signedCircleDiff(fromDeg, toDeg) {
  let d = ((toDeg - fromDeg) % 360 + 360) % 360;
  if (d > 180) d -= 360;
  return d;
}

function computeSpreadLongitudes(rawLons, minGapDeg) {
  const n = rawLons.length;
  if (n <= 1) return rawLons.slice();
  const order = Array.from({length: n}, (_, i) => i)
    .sort((a, b) => (((rawLons[a] % 360) + 360) % 360) - (((rawLons[b] % 360) + 360) % 360));
  const pos = rawLons.map(v => ((v % 360) + 360) % 360);
  for (let iter = 0; iter < 18; iter++) {
    for (let k = 0; k < n; k++) {
      const a = order[k];
      const b = order[(k + 1) % n];
      const sep = signedCircleDiff(pos[a], pos[b]);
      if (sep >= 0 && sep < minGapDeg) {
        const push = (minGapDeg - sep) * 0.45;
        pos[a] = ((pos[a] - push) % 360 + 360) % 360;
        pos[b] = ((pos[b] + push) % 360 + 360) % 360;
      } else if (sep < 0 && sep > -minGapDeg) {
        const push = (minGapDeg + sep) * 0.45;
        pos[a] = ((pos[a] - push) % 360 + 360) % 360;
        pos[b] = ((pos[b] + push) % 360 + 360) % 360;
      }
    }
    for (let i = 0; i < n; i++) {
      const drift = signedCircleDiff(rawLons[i], pos[i]);
      const clamped = Math.max(-16, Math.min(16, drift * 0.92));
      pos[i] = ((rawLons[i] + clamped) % 360 + 360) % 360;
    }
  }
  return pos;
}

function renderChartSvg(st) {
  const svg = document.getElementById("wheel");
  const cusps = st.cusps || [];
  const hasHouses = cusps.length >= 13;
  const asc = hasHouses ? Number(cusps[1] || 0) : (cusps.length > 0 ? Number(cusps[0] || 0) : 0);
  const mc = hasHouses ? Number(cusps[10] || 270) : 270;
  const toRad = (lon) => (((180 + asc - lon) % 360) * Math.PI) / 180;
  const rO = 262, rI = 224, rHO = 220, rHI = hasHouses ? 190 : 210, rCore = rHI - 4, rGlyph = rCore - 28, rAsp = rGlyph - 24;

  let out = '<circle r="' + rO + '" fill="#070B12" stroke="#283856" stroke-width="1.5"/>';
  for (let i = 0; i < 12; i++) {
    const a1 = toRad(i * 30);
    const a2 = toRad((i + 1) * 30);
    const ma = toRad(i * 30 + 15);
    const ix1 = (Math.cos(a1) * rI).toFixed(2), iy1 = (Math.sin(a1) * rI).toFixed(2);
    const ox1 = (Math.cos(a1) * rO).toFixed(2), oy1 = (Math.sin(a1) * rO).toFixed(2);
    const ox2 = (Math.cos(a2) * rO).toFixed(2), oy2 = (Math.sin(a2) * rO).toFixed(2);
    const ix2 = (Math.cos(a2) * rI).toFixed(2), iy2 = (Math.sin(a2) * rI).toFixed(2);
    const sc = SCOLORS[i % 4];
    out += '<path d="M ' + ix1 + ' ' + iy1 + ' L ' + ox1 + ' ' + oy1 +
      ' A ' + rO + ' ' + rO + ' 0 0 0 ' + ox2 + ' ' + oy2 +
      ' L ' + ix2 + ' ' + iy2 + ' A ' + rI + ' ' + rI + ' 0 0 1 ' + ix1 + ' ' + iy1 +
      ' Z" fill="' + sc + '" fill-opacity="0.11" stroke="#283856" stroke-width="1"/>';
    out += '<text x="' + (Math.cos(ma) * ((rO + rI) / 2)).toFixed(1) + '" y="' + (Math.sin(ma) * ((rO + rI) / 2)).toFixed(1) +
      '" fill="' + sc + '" font-size="16" text-anchor="middle" dominant-baseline="central">' + SIGNS[i] + '</text>';
    for (let d = 1; d < 6; d++) {
      const tr = toRad(i * 30 + d * 5);
      out += '<line x1="' + (Math.cos(tr) * rO).toFixed(1) + '" y1="' + (Math.sin(tr) * rO).toFixed(1) +
        '" x2="' + (Math.cos(tr) * (rO - 5)).toFixed(1) + '" y2="' + (Math.sin(tr) * (rO - 5)).toFixed(1) +
        '" stroke="#394B6E" stroke-width="0.9"/>';
    }
  }
  out += '<circle r="' + rHO + '" fill="none" stroke="#283856" stroke-width="1"/>';
  out += '<circle r="' + rHI + '" fill="none" stroke="#283856" stroke-width="1"/>';

  if (hasHouses) {
    for (let i = 1; i <= 12; i++) {
      const c1 = Number(cusps[i] || 0);
      const c2 = Number(cusps[i === 12 ? 1 : i + 1] || 0);
      const r = toRad(c1);
      const isAscAxis = (i === 1 || i === 7);
      const isMcAxis = (i === 4 || i === 10);
      const col = isAscAxis ? "#00F0FF" : (isMcAxis ? "#7B5EFF" : "#283856");
      const sw = isAscAxis ? 2.2 : (isMcAxis ? 1.8 : 1.0);
      out += '<line x1="' + (Math.cos(r) * rHI).toFixed(1) + '" y1="' + (Math.sin(r) * rHI).toFixed(1) +
        '" x2="' + (Math.cos(r) * rHO).toFixed(1) + '" y2="' + (Math.sin(r) * rHO).toFixed(1) +
        '" stroke="' + col + '" stroke-width="' + sw + '"/>';
      let diff = c2 - c1;
      if (diff < 0) diff += 360;
      const mr = toRad(c1 + diff / 2);
      const lr = (rHO + rHI) / 2;
      out += '<text x="' + (Math.cos(mr) * lr).toFixed(1) + '" y="' + (Math.sin(mr) * lr).toFixed(1) +
        '" fill="' + ((isAscAxis || isMcAxis) ? "#00F0FF" : "#8E9BB5") +
        '" font-size="10.5" font-weight="700" text-anchor="middle" dominant-baseline="central">' + i + '</text>';
    }
    const axes = [
      ["ASC", asc, "#00F0FF"], ["DSC", (asc + 180) % 360, "#00F0FF"],
      ["MC", mc, "#7B5EFF"], ["IC", (mc + 180) % 360, "#7B5EFF"]
    ];
    axes.forEach(([lbl, deg, col]) => {
      const r = toRad(deg);
      out += '<circle cx="' + (Math.cos(r) * (rO + 5)).toFixed(1) + '" cy="' + (Math.sin(r) * (rO + 5)).toFixed(1) + '" r="3" fill="' + col + '"/>';
      out += '<text x="' + (Math.cos(r) * (rO + 21)).toFixed(1) + '" y="' + (Math.sin(r) * (rO + 21)).toFixed(1) +
        '" fill="' + col + '" font-size="11" font-weight="800" text-anchor="middle" dominant-baseline="central">' + lbl + '</text>';
    });
  }

  const planets = st.planets || [];
  const lonByName = {};
  planets.forEach(p => { lonByName[p.name] = getLon(p); });

  if (st.showAspects !== false) {
    const aspects = st.aspects || [];
    aspects.forEach(a => {
      const bA = a.bodyA || a.body1;
      const bB = a.bodyB || a.body2;
      const l1 = lonByName[bA], l2 = lonByName[bB];
      if (l1 === undefined || l2 === undefined) return;
      const aName = a.aspectName || a.aspectType || "";
      const col = ASPECT_COLORS[aName] || "#64748B";
      const r1 = toRad(l1), r2 = toRad(l2);
      const selP = (st.selectedPlanetIndex != null && planets[st.selectedPlanetIndex]) ? planets[st.selectedPlanetIndex].name : null;
      const hi = selP && (selP === bA || selP === bB);
      out += '<line x1="' + (Math.cos(r1) * rAsp).toFixed(1) + '" y1="' + (Math.sin(r1) * rAsp).toFixed(1) +
        '" x2="' + (Math.cos(r2) * rAsp).toFixed(1) + '" y2="' + (Math.sin(r2) * rAsp).toFixed(1) +
        '" stroke="' + col + '" stroke-opacity="' + (hi ? "0.9" : "0.38") +
        '" stroke-width="' + (hi ? "2.0" : "1.1") + '"/>';
    });
  }

  if (st.showLots !== false) {
    (st.lots || []).forEach(l => {
      if (l.name !== "Fortune" && l.name !== "Spirit") return;
      const lr = toRad(getLon(l));
      const glyph = l.name === "Fortune" ? "⊗" : "⊕";
      const col = l.name === "Fortune" ? "#F5C85B" : "#00F0FF";
      const lx = Math.cos(lr) * (rAsp - 12), ly = Math.sin(lr) * (rAsp - 12);
      out += '<text x="' + lx.toFixed(1) + '" y="' + ly.toFixed(1) +
        '" fill="' + col + '" font-size="13" font-weight="700" text-anchor="middle" dominant-baseline="central">' + glyph + '</text>';
    });
  }

  const rawLons = planets.map(p => getLon(p));
  const spreadLons = computeSpreadLongitudes(rawLons, 9.5);
  planets.forEach((p, idx) => {
    const tr = toRad(rawLons[idx]);
    const vr = toRad(spreadLons[idx]);
    const isSel = st.selectedPlanetIndex === idx;
    const dx = Math.cos(tr) * rCore, dy = Math.sin(tr) * rCore;
    const gx = Math.cos(vr) * rGlyph, gy = Math.sin(vr) * rGlyph;
    const tx = Math.cos(vr) * (rGlyph + 13), ty = Math.sin(vr) * (rGlyph + 13);
    const col = isSel ? "#F5C85B" : "#EDF2FA";
    out += '<line x1="' + dx.toFixed(1) + '" y1="' + dy.toFixed(1) + '" x2="' + tx.toFixed(1) + '" y2="' + ty.toFixed(1) +
      '" stroke="' + (isSel ? "#00F0FF" : "#7B5EFF") + '" stroke-opacity="' + (isSel ? "0.9" : "0.55") + '" stroke-width="' + (isSel ? "1.6" : "1.0") + '"/>';
    out += '<circle cx="' + dx.toFixed(1) + '" cy="' + dy.toFixed(1) + '" r="' + (isSel ? 4.2 : 3.0) + '" fill="' + (isSel ? "#00F0FF" : "#7B5EFF") + '"/>';
    out += '<g style="cursor:pointer" onclick="sendCmd({action:\'select_planet\',planetIndex:' + idx + '})">';
    if (isSel) {
      out += '<circle cx="' + gx.toFixed(1) + '" cy="' + gy.toFixed(1) + '" r="15" fill="rgba(0,240,255,0.22)" stroke="#00F0FF" stroke-width="1.3"/>';
    }
    const label = escHtml(bodyGlyph(p.name || "") + (p.isRetrograde ? "℞" : ""));
    out += '<text x="' + gx.toFixed(1) + '" y="' + gy.toFixed(1) + '" fill="' + col +
      '" font-size="16.5" font-weight="700" text-anchor="middle" dominant-baseline="central">' + label + '</text></g>';
  });

  svg.innerHTML = out;
}

function renderAcgCanvas(canvas, ctx, st) {
  const w = canvas.width, h = canvas.height;
  ctx.clearRect(0, 0, w, h);
  ctx.fillStyle = "#060B14";
  ctx.fillRect(0, 0, w, h);

  const is2d = !!st.acg2dMode;
  const cx = w / 2, cy = h / 2;
  const radius = Math.min(w, h) * 0.44 * Number(st.globeZoom || 1.0);
  const cLon = Number(st.globeLon || 0) * Math.PI / 180;
  const cLat = Number(st.globeLat || 20) * Math.PI / 180;
  const sLon = Math.sin(cLon), cLn = Math.cos(cLon), sLat = Math.sin(cLat), cLt = Math.cos(cLat);

  function project(lonDeg, latDeg) {
    if (is2d) {
      return { x: ((lonDeg + 180) / 360) * w, y: ((90 - latDeg) / 180) * h, visible: true };
    }
    const lo = lonDeg * Math.PI / 180, la = latDeg * Math.PI / 180;
    const x = Math.cos(la) * Math.sin(lo - cLon);
    const y = Math.cos(cLat) * Math.sin(la) - sLat * Math.cos(la) * Math.cos(lo - cLon);
    const z = sLat * Math.sin(la) + cLt * Math.cos(la) * Math.cos(lo - cLon);
    return { x: cx + x * radius, y: cy - y * radius, visible: z > 0.0 };
  }

  if (!is2d) {
    ctx.beginPath();
    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
    ctx.fillStyle = "#091526";
    ctx.fill();
    ctx.strokeStyle = "#2A4365";
    ctx.lineWidth = 1.6;
    ctx.stroke();
  }

  function strokeProjected(count, lonAt, latAt, fill2d, gapFactor) {
    ctx.beginPath();
    let started = false, prevX = 0;
    for (let i = 0; i < count; i++) {
      const p = project(lonAt(i), latAt(i));
      if (!p.visible || (gapFactor && is2d && started && Math.abs(p.x - prevX) > w * gapFactor)) {
        started = false;
        continue;
      }
      if (!started) { ctx.moveTo(p.x, p.y); started = true; } else { ctx.lineTo(p.x, p.y); }
      prevX = p.x;
    }
    if (fill2d && is2d) ctx.fill();
    ctx.stroke();
  }

  // Graticule
  ctx.strokeStyle = "rgba(100,130,175,0.22)";
  ctx.lineWidth = 0.8;
  for (let lat = -60; lat <= 60; lat += 30) {
    strokeProjected(61, i => -180 + i * 6, () => lat, false, 0);
  }
  for (let lon = -150; lon <= 180; lon += 30) {
    strokeProjected(35, () => lon, i => -85 + i * 5, false, 0);
  }

  // Coastlines
  ctx.strokeStyle = "rgba(148,184,218,0.45)";
  ctx.fillStyle = "rgba(35,62,92,0.42)";
  ctx.lineWidth = 1.0;
  for (const ring of coastlineRings) {
    if (Array.isArray(ring) && ring.length >= 4) {
      strokeProjected(Math.floor(ring.length / 2), i => ring[i * 2], i => ring[i * 2 + 1], true, 0.45);
    }
  }

  // ACG planetary lines
  (st.acgCurves || []).forEach(c => {
    const col = PLANET_COLORS[c.planet] || "#00F0FF";
    ctx.strokeStyle = col;
    ["mc","ic","asc","dsc"].forEach(angle => {
      const segs = c[angle] || [];
      ctx.lineWidth = (angle === "mc" || angle === "asc") ? 2.0 : 1.2;
      ctx.setLineDash((angle === "ic" || angle === "dsc") ? [5, 4] : []);
      segs.forEach(seg => strokeProjected(seg.length, i => seg[i].lon, i => seg[i].lat, false, 0.4));
    });
  });
  ctx.setLineDash([]);

  // Cities & Natal location
  ctx.font = "11px system-ui, sans-serif";
  (st.acgCities || []).slice(0, 40).forEach(city => {
    const p = project(city.lon, city.lat);
    if (!p.visible) return;
    ctx.fillStyle = "#F5C85B";
    ctx.beginPath(); ctx.arc(p.x, p.y, 3.0, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = "#E2E8F0";
    ctx.fillText(city.city || "", p.x + 5, p.y + 3);
  });
  if (st.hasLocation) {
    const bp = project(Number(st.lon || 0), Number(st.lat || 0));
    if (bp.visible) {
      ctx.fillStyle = "#00F0FF";
      ctx.beginPath(); ctx.arc(bp.x, bp.y, 5, 0, Math.PI * 2); ctx.fill();
    }
  }
}

function renderSkyCanvas(canvas, ctx, st) {
  const w = canvas.width, h = canvas.height;
  ctx.fillStyle = "#040812";
  ctx.fillRect(0, 0, w, h);
  const cx = w / 2, cy = h / 2;
  const r = Math.min(w, h) * 0.44 * Number(st.skyFovScale || 1.0);
  const az0 = Number(st.skyAzimuthDeg || 180);

  [0.33, 0.66, 1.0].forEach(f => {
    ctx.beginPath(); ctx.arc(cx, cy, r * f, 0, Math.PI * 2);
    ctx.strokeStyle = f === 1.0 ? "#00F0FF55" : "#23314A";
    ctx.lineWidth = f === 1.0 ? 1.8 : 0.9;
    ctx.stroke();
  });

  function skyPt(azDeg, altDeg) {
    const radAz = ((azDeg - az0) * Math.PI) / 180;
    const radDist = Math.max(0, (90 - altDeg) / 90) * r;
    return { x: cx + Math.sin(radAz) * radDist, y: cy + Math.cos(radAz) * radDist };
  }

  [["N",0],["E",90],["S",180],["W",270]].forEach(([lbl, a]) => {
    const p = skyPt(a, -4);
    ctx.fillStyle = "#00F0FF";
    ctx.font = "bold 12px system-ui";
    ctx.textAlign = "center";
    ctx.fillText(lbl, p.x, p.y);
  });

  const scene = st.planetariumScene;
  if (scene && Array.isArray(scene.stars)) {
    scene.stars.forEach(s => {
      if (s.altitudeDeg < -2) return;
      const p = skyPt(s.azimuthDeg, s.altitudeDeg);
      const sz = Math.max(0.8, 3.0 - Number(s.mag || 2) * 0.45);
      ctx.fillStyle = "rgba(220,235,255,0.75)";
      ctx.beginPath(); ctx.arc(p.x, p.y, sz, 0, Math.PI * 2); ctx.fill();
    });
  }
  const bodies = (scene && scene.bodies) ? scene.bodies : [];
  ctx.textAlign = "left";
  bodies.forEach(b => {
    if (b.name === "Earth") return;
    const p = skyPt(b.azimuthDeg, b.altitudeDeg);
    ctx.fillStyle = b.altitudeDeg >= 0 ? (PLANET_COLORS[b.name] || "#F5C85B") : "#64748B";
    ctx.beginPath(); ctx.arc(p.x, p.y, 5, 0, Math.PI * 2); ctx.fill();
    ctx.font = "13px system-ui";
    ctx.fillText(bodyGlyph(b.name) + " " + b.name, p.x + 8, p.y + 4);
  });
}

function renderOrreryCanvas(canvas, ctx, st) {
  const w = canvas.width, h = canvas.height;
  ctx.fillStyle = "#050914";
  ctx.fillRect(0, 0, w, h);
  const cx = w / 2, cy = h / 2;
  const yaw = Number(st.orreryYawDeg || 35) * Math.PI / 180;
  const pitch = Number(st.orreryPitchDeg || 28) * Math.PI / 180;
  const zoom = Number(st.orreryZoom || 1.0);
  const scale = Math.min(w, h) * 0.42 * zoom / 34.0;

  function proj3(x, y, z) {
    const x1 = x * Math.cos(yaw) - y * Math.sin(yaw);
    const y1 = x * Math.sin(yaw) + y * Math.cos(yaw);
    const y2 = y1 * Math.cos(pitch) - z * Math.sin(pitch);
    const normR = Math.hypot(x1, y2);
    const compressed = normR > 0 ? Math.pow(normR, 0.56) * (scale * 4.5) : 0;
    const k = normR > 0 ? compressed / normR : 0;
    return { x: cx + x1 * k, y: cy - y2 * k };
  }

  ctx.fillStyle = "#F5C85B";
  ctx.beginPath(); ctx.arc(cx, cy, 8, 0, Math.PI * 2); ctx.fill();

  const bodies = (st.planetariumScene && st.planetariumScene.bodies) ? st.planetariumScene.bodies : [];
  bodies.forEach(b => {
    const orbit = b.orbitXyz || [];
    if (orbit.length > 2) {
      ctx.beginPath();
      orbit.forEach((pt, idx) => {
        const sp = proj3(pt[0], pt[1], pt[2]);
        if (idx === 0) ctx.moveTo(sp.x, sp.y); else ctx.lineTo(sp.x, sp.y);
      });
      ctx.strokeStyle = "rgba(123,94,255,0.35)";
      ctx.lineWidth = 1;
      ctx.stroke();
    }
    const bp = proj3(b.helioXAu || 0, b.helioYAu || 0, b.helioZAu || 0);
    ctx.fillStyle = PLANET_COLORS[b.name] || "#00F0FF";
    ctx.beginPath(); ctx.arc(bp.x, bp.y, b.name === "Sun" ? 8 : 5, 0, Math.PI * 2); ctx.fill();
    ctx.font = "12px system-ui";
    ctx.fillText(bodyGlyph(b.name) + " " + b.name, bp.x + 7, bp.y + 4);
  });
}

function renderZrTable(st) {
  const wrap = document.getElementById("zrWrap");
  const rows = st.zrPeriods || [];
  if (!rows.length) {
    wrap.innerHTML = '<div style="color:#8E9BB5;padding:18px;">Step into a chart with birth time & location to compute L1 Zodiacal Releasing periods.</div>';
    return;
  }
  let html = '<div class="sec-hdr">ZODIACAL RELEASING — L1 CHAPTERS</div><table><thead><tr><th>Sign</th><th>Ruler</th><th>Start</th><th>End</th></tr></thead><tbody>';
  rows.forEach(p => {
    html += '<tr><td>' + escHtml(p.sign || "") + '</td><td>' + escHtml(p.ruler || "") + '</td><td>' + escHtml(String(p.start || "").slice(0, 10)) + '</td><td>' + escHtml(String(p.end || "").slice(0, 10)) + '</td></tr>';
  });
  html += '</tbody></table>';
  wrap.innerHTML = html;
}

function render(st) {
  currentState = st;
  document.getElementById("title").textContent = st.title || "PARABOLA Stage";
  document.getElementById("sub").textContent = (st.subtitle || "") + " • JD " + Number(st.jdUt || 0).toFixed(4);
  const mode = st.viewMode || "chart";
  document.getElementById("badge").textContent = mode.toUpperCase() + (st.frozen ? " • FROZEN" : "");

  const svg = document.getElementById("wheel");
  const canvas = document.getElementById("stageCanvas");
  const zrWrap = document.getElementById("zrWrap");

  svg.style.display = "none";
  canvas.style.display = "none";
  zrWrap.style.display = "none";

  if (mode === "acg_globe" || mode === "planetarium_sky" || mode === "planetarium_solar") {
    canvas.style.display = "block";
    const rect = canvas.getBoundingClientRect();
    canvas.width = Math.max(320, Math.floor(rect.width || 800));
    canvas.height = Math.max(240, Math.floor(rect.height || 600));
    const ctx = canvas.getContext("2d");
    if (mode === "acg_globe") renderAcgCanvas(canvas, ctx, st);
    else if (mode === "planetarium_sky") renderSkyCanvas(canvas, ctx, st);
    else renderOrreryCanvas(canvas, ctx, st);
  } else if (mode === "zr") {
    zrWrap.style.display = "block";
    renderZrTable(st);
  } else {
    svg.style.display = "block";
    renderChartSvg(st);
  }

  const planets = st.planets || [];
  const spotEl = document.getElementById("spotlight");
  const selP = (st.selectedPlanetIndex != null && planets[st.selectedPlanetIndex]) ? planets[st.selectedPlanetIndex] : null;
  if (selP) {
    spotEl.innerHTML = '<div class="spotlight"><div style="font-size:11px;font-weight:800;color:var(--gold)">SPOTLIGHT: ' +
      escHtml(bodyGlyph(selP.name)) + ' ' + escHtml(selP.name) + '</div><div style="font-size:13px;font-weight:700;margin-top:3px">' +
      escHtml(fmtLon(getLon(selP))) + (selP.isRetrograde ? ' ℞' : '') + (selP.house ? ' • House ' + escHtml(selP.house) : '') + '</div></div>';
  } else {
    spotEl.innerHTML = "";
  }

  const tbody = document.getElementById("rows");
  tbody.innerHTML = "";
  planets.forEach((p, idx) => {
    const tr = document.createElement("tr");
    if (st.selectedPlanetIndex === idx) tr.className = "sel";
    tr.onclick = () => sendCmd({action:"select_planet", planetIndex: st.selectedPlanetIndex === idx ? null : idx});
    tr.innerHTML = "<td>" + escHtml(bodyGlyph(p.name || "")) + " " + escHtml(p.name || "Body") +
      (p.isRetrograde ? '<span class="rx">℞</span>' : '') + "</td><td>" +
      escHtml(fmtLon(getLon(p))) + "</td><td>" + (p.house ? "H" + escHtml(p.house) : "—") + "</td>";
    tbody.appendChild(tr);
  });

  const aspects = (st.showAspects !== false ? st.aspects : []) || [];
  const aspectsSec = document.getElementById("aspectsSec");
  if (aspects.length) {
    aspectsSec.innerHTML = '<div class="sec-hdr">KEY ASPECTS</div><div class="chips">' +
      aspects.slice(0, 10).map(a => {
        const bA = a.bodyA || a.body1 || "";
        const bB = a.bodyB || a.body2 || "";
        const nm = a.aspectName || a.aspectType || "";
        const orb = Number(a.orbDeg !== undefined ? a.orbDeg : (a.orb || 0)).toFixed(1);
        const col = ASPECT_COLORS[nm] || "#23314A";
        return '<span class="chip" style="border-color:' + col + '55">' + escHtml(bA) + ' ' + escHtml(ASPECT_GLYPHS[nm] || nm) + ' ' + escHtml(bB) + ' (' + escHtml(orb) + '°)</span>';
      }).join("") + '</div>';
  } else {
    aspectsSec.innerHTML = "";
  }

  const lots = (st.showLots !== false ? st.lots : []) || [];
  const lotsSec = document.getElementById("lotsSec");
  if (lots.length) {
    lotsSec.innerHTML = '<div class="sec-hdr">HERMETIC LOTS</div><div class="chips">' +
      lots.slice(0, 4).map(l => '<span class="chip">' + escHtml(l.name || "") + ': ' + escHtml(fmtLon(getLon(l))) + '</span>').join("") + '</div>';
  } else {
    lotsSec.innerHTML = "";
  }
}

(function attachCanvasControls() {
  const canvas = document.getElementById("stageCanvas");
  let dragging = false, lx = 0, ly = 0;
  canvas.addEventListener("pointerdown", e => { dragging = true; lx = e.clientX; ly = e.clientY; });
  window.addEventListener("pointerup", () => { dragging = false; });
  canvas.addEventListener("pointermove", e => {
    if (!dragging) return;
    const dx = e.clientX - lx, dy = e.clientY - ly;
    lx = e.clientX; ly = e.clientY;
    if (Math.hypot(dx, dy) >= 3) {
      sendCmd({action:"pan_viewport", deltaX: -dx * 0.45, deltaY: dy * 0.40});
    }
  });
  canvas.addEventListener("wheel", e => {
    e.preventDefault();
    sendCmd({action:"zoom_viewport", zoomFactor: e.deltaY < 0 ? 1.12 : 0.89});
  }, {passive:false});
})();

render(currentState);
function connectWs() {
  const proto = location.protocol === "https:" ? "wss://" : "ws://";
  const ws = new WebSocket(proto + location.host + location.pathname.replace(/\/?$/, "/") + "ws");
  activeWs = ws;
  const dot = document.getElementById("wsDot");
  ws.onopen = () => dot.classList.remove("offline");
  ws.onmessage = (ev) => {
    try {
      const msg = JSON.parse(ev.data);
      if (msg.state) render(msg.state);
    } catch (_) {}
  };
  ws.onclose = () => { dot.classList.add("offline"); setTimeout(connectWs, 1500); };
}
connectWs();
</script>
</body>
</html>''';

  @override
  void dispose() {
    _extSub?.cancel();
    super.dispose();
  }
}
