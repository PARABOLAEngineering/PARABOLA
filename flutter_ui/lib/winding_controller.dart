import 'utils/civil_time.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'ffi_bridge.dart';
import 'models/varga_catalog.dart';
import 'timeline/timeline_models.dart';

/// Manages all state for chart analysis and continuous watch-hand chart winding.
class WindingController extends ChangeNotifier {
  final double natalJd;
  double currentJd;
  final double lat;
  final double lon;
  String hsys;
  int? siderealAyanamsa;
  Map<String, dynamic>? siderealConfig;
  List<int> bodyIds;
  Map<String, dynamic>? chartOptions;

  Map<String, dynamic>? analysis;
  List<Map<String, dynamic>> planets = [];
  List<Map<String, dynamic>> lots = [];
  List<Map<String, dynamic>> aspects = [];
  List<Map<String, dynamic>> midpoints = [];
  List<double> cusps = [];
  List<double> ascmc = [];

  double asc = 0.0;
  double mc = 0.0;
  double dsc = 180.0;
  double ic = 180.0;
  double armc = 0.0;
  double vertex = 0.0;
  bool isDayChart = true;
  String ephemerisSource = '';
  String utcDatetime = '';

  /// The chart's current moment for people: local time at its place
  /// (or the device's when it has no place), in their clock style.
  String get displayMoment =>
      formatChartMoment(currentJd, lat: lat, lon: lon, hasLocation: hasLocation);

  /// The birth (base) moment, same style.
  String get displayNatalMoment =>
      formatChartMoment(natalJd, lat: lat, lon: lon, hasLocation: hasLocation);
  String zodiacMode = 'Tropical';
  double ayanamsaDeg = 0.0;
  double lahiriAyanamsaDeg = 23.853222;
  double trueObliquityDeg = 23.4393;
  String? reproducibilityFingerprint;
  Map<String, dynamic>? siderealDiagnostics;
  Map<String, dynamic>? dashaSummary;

  // ── Graphical Vedic D1–D150 State & Cached 22-Division Suite ─────────────
  String vargaDivision = 'D1';
  Map<String, dynamic> vargaConventions = const {};
  Map<String, dynamic>? vargaMeta;
  Map<String, Map<String, dynamic>> vargaSuiteByCode = const {};
  Map<String, dynamic>? vargaSuiteSummary;
  String? _vargaSuiteCacheKey;
  bool vargaSuiteLoading = false;

  // ── NASA 300-Asteroid Overlay Cache ──────────────────────────────────────
  List<Map<String, dynamic>> asteroids = const [];
  int asteroidTotalCount = 0;

  int get vargaDivisor => vargaMetaForCode(vargaDivision).divisor;

  Map<String, dynamic> effectiveChartOptions() => <String, dynamic>{
        ...?chartOptions,
        'vargaDivision': normalizeVargaCode(vargaDivision),
        if (vargaConventions.isNotEmpty) 'vargaConventions': vargaConventions,
      };

  bool get isSidereal =>
      siderealAyanamsa != null ||
      siderealConfig != null ||
      zodiacMode.toLowerCase().contains('sidereal');

  // Sparse / uncertainty metadata
  bool hasLocation;
  bool hasHouses = true;
  double windowHours = 0.0;
  String uncertaintyNote = '';
  Map<String, dynamic>? sparseQuery;

  bool isLoading = false;
  String? errorMessage;

  // ── Continuous Drag / Watch-Hand Winding State ──────────────────────────────
  bool isDragging = false;
  int? dragPlanetIndex;
  int? dragPlanetId;
  double? dragTargetLon;
  double? resolvedDragJd;
  bool dragForward = true;
  bool isSearching = false;

  double dragStartJd = 0.0;
  double dragStartPlanetLon = 0.0;
  double dragDeltaLon = 0.0;
  double? cachedDragRateDegPerDay;
  bool exactFingerLocked = false;
  List<Map<String, dynamic>> _dragStartPlanets = const [];
  double _dragStartAsc = 0.0;
  double _dragStartMc = 0.0;
  int _refreshSeq = 0;
  bool _disposed = false;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  WindingController({
    required this.currentJd,
    required this.lat,
    required this.lon,
    this.hsys = 'W',
    this.siderealAyanamsa,
    this.siderealConfig,
    List<int>? bodyIds,
    this.chartOptions,
    this.hasLocation = true,
    this.sparseQuery,
    String? initialVargaDivision,
    Map<String, dynamic>? initialVargaConventions,
  })  : natalJd = currentJd,
        dragStartJd = currentJd,
        vargaDivision = normalizeVargaCode(
          initialVargaDivision ?? chartOptions?['vargaDivision'] as String?,
        ),
        vargaConventions = Map<String, dynamic>.from(
          initialVargaConventions ??
              (chartOptions?['vargaConventions'] as Map?)
                  ?.cast<String, dynamic>() ??
              const {},
        ),
        bodyIds = bodyIds ?? List<int>.from(kPlanetIds);

  bool get isWound => (currentJd - natalJd).abs() > 1e-6;

  // ── Step & Navigation Controls ──────────────────────────────────────────────

  Future<void> stepForward({double? days, int? planetIndex}) async {
    final step = days ?? planetDefaultStepDays(planetIndex ?? 0);
    currentJd += step;
    await _refresh();
  }

  Future<void> stepBack({double? days, int? planetIndex}) async {
    final step = days ?? planetDefaultStepDays(planetIndex ?? 0);
    currentJd -= step;
    await _refresh();
  }

  Future<void> jumpToJd(double jd) async {
    currentJd = jd;
    await _refresh();
  }

  /// Directly applies a precomputed [TimelineFrameModel] during scrubbed playback
  /// or interactive time-travel without redundant FFI round-trips.
  void applyTimelineFrame(TimelineFrameModel frame) {
    if (_disposed) return;
    currentJd = frame.jdUt;
    utcDatetime = frame.displayUtc;
    zodiacMode = frame.zodiacMode;
    ayanamsaDeg = frame.ayanamsaDeg;
    ephemerisSource = frame.ephemerisSource;
    isDayChart = frame.isDayChart;
    hasHouses = frame.hasHouses;
    asc = frame.asc;
    mc = frame.mc;
    dsc = frame.dsc;
    ic = frame.ic;
    armc = frame.armc;
    vertex = frame.vertex;
    cusps = frame.cusps;
    ascmc = (hasHouses && cusps.length >= 13) ? [asc, mc, armc, vertex] : const [];
    planets = frame.planets;
    lots = frame.lots;
    aspects = frame.aspects;
    _safeNotify();
  }

  Future<void> updateSettings({
    String? hsys,
    int? siderealAyanamsa,
    bool clearAyanamsa = false,
    Map<String, dynamic>? siderealConfig,
    bool clearSiderealConfig = false,
    List<int>? bodyIds,
    Map<String, dynamic>? chartOptions,
    bool clearChartOptions = false,
  }) async {
    if (hsys != null) this.hsys = hsys;
    if (clearAyanamsa) {
      this.siderealAyanamsa = null;
      this.siderealConfig = null;
    } else if (siderealAyanamsa != null) {
      this.siderealAyanamsa = siderealAyanamsa;
    }
    if (clearSiderealConfig) {
      this.siderealConfig = null;
    } else if (siderealConfig != null) {
      this.siderealConfig = Map<String, dynamic>.from(siderealConfig);
    }
    if (bodyIds != null && bodyIds.isNotEmpty) {
      this.bodyIds = List<int>.from(bodyIds);
    }
    if (clearChartOptions) {
      this.chartOptions = null;
    } else if (chartOptions != null) {
      this.chartOptions = Map<String, dynamic>.from(chartOptions);
      if (chartOptions['vargaDivision'] is String) {
        vargaDivision =
            normalizeVargaCode(chartOptions['vargaDivision'] as String?);
      }
      if (chartOptions['vargaConventions'] is Map) {
        vargaConventions = Map<String, dynamic>.from(
          (chartOptions['vargaConventions'] as Map).cast<String, dynamic>(),
        );
      }
    }
    await _refresh();
  }

  /// Switches the active graphical Vedic division (`D1`–`D150`) and optional
  /// lineage conventions, recomputing the full chart analysis in place.
  Future<void> setVarga(
    String division, {
    Map<String, dynamic>? conventions,
  }) async {
    final norm = normalizeVargaCode(division);
    vargaDivision = norm;
    if (conventions != null) {
      vargaConventions = Map<String, dynamic>.from(conventions);
    }
    await _refresh();
  }

  /// Fetches and memoizes all 22 Varga summaries (`D1`–`D150`) for the current
  /// epoch + ayanamsa + conventions, falling back to deterministic Dart
  /// harmonic projection when FFI is unavailable in widget tests.
  Future<void> ensureVargaSuiteCached({
    Map<String, dynamic>? overrideConventions,
    bool force = false,
  }) async {
    final conv = overrideConventions ?? vargaConventions;
    final key =
        '${currentJd.toStringAsFixed(6)}|$lat|$lon|${siderealAyanamsa ?? 1}|${conv['d2']}|${conv['d3']}|${conv['d24']}|${conv['d30']}|${conv['d60']}|${conv['d108']}|${conv['d150']}';
    if (!force && _vargaSuiteCacheKey == key && vargaSuiteByCode.isNotEmpty) {
      return;
    }
    vargaSuiteLoading = true;
    _safeNotify();
    try {
      Map<String, dynamic>? rep;
      if (ParabolaBridge.isAvailable) {
        final raw = await ParabolaBridge().getVargaSuite(
          jdUt: currentJd,
          lat: lat,
          lon: lon,
          hsys: hsys,
          ayanamsa: siderealAyanamsa ?? 1,
          conventions: conv,
        );
        rep = (raw['report'] as Map?)?.cast<String, dynamic>();
      }
      final Map<String, Map<String, dynamic>> map = {};
      if (rep != null) {
        final charts = (rep['charts'] as List?) ?? const [];
        for (final item in charts) {
          if (item is Map) {
            final c = item.cast<String, dynamic>();
            final code = normalizeVargaCode(c['varga'] as String?);
            map[code] = c;
          }
        }
        vargaSuiteSummary = rep;
      } else {
        // Offline / FFI-free test fallback
        for (final m in kVargaDivisions22) {
          final vAsc = (asc * m.divisor) % 360.0;
          final ascSign = (vAsc ~/ 30) % 12;
          final bList = planets.map((p) {
            final plon = (((((p['lon'] as num?)?.toDouble() ?? 0.0) * m.divisor) %
                    360.0) +
                360.0) %
                360.0;
            final s = (plon ~/ 30) % 12;
            return <String, dynamic>{
              'id': p['id'],
              'name': p['name'],
              'signIndex': s,
              'signName': kSignNames[s],
              'degInSign': plon % 30.0,
              'houseWholeSign': ((s - ascSign + 12) % 12) + 1,
              'partIndex': 0,
            };
          }).toList();
          map[m.code] = {
            'varga': m.code,
            'title': '${m.code} (${m.sanskrit})',
            'englishName': m.english,
            'domain': m.domain,
            'ascSignIndex': ascSign,
            'ascSignName': kSignNames[ascSign],
            'ascDegInSign': vAsc % 30.0,
            'bodies': bList,
          };
        }
        vargaSuiteSummary = const {
          'vargottamaBodies': <String>[],
          'pushkaraNavamsaBodies': <String>[],
          'pushkaraBhagaBodies': <String>[],
        };
      }
      vargaSuiteByCode = map;
      _vargaSuiteCacheKey = key;
    } catch (_) {
      // Keep UI responsive on transient errors
    } finally {
      vargaSuiteLoading = false;
      _safeNotify();
    }
  }

  // ── Continuous Watch-Hand Drag API ──────────────────────────────────────────

  void beginDrag(int planetIndex) {
    if (!currentJd.isFinite) return;
    isDragging = true;
    isSearching = false;
    dragPlanetIndex = planetIndex;
    dragPlanetId = (planetIndex >= 0 && planetIndex < planets.length)
        ? (planets[planetIndex]['id'] as num?)?.toInt()
        : null;
    dragStartJd = currentJd;
    dragStartPlanetLon = (planetIndex >= 0 && planetIndex < planets.length)
        ? ((planets[planetIndex]['lon'] as num?)?.toDouble() ?? 0.0)
        : 0.0;
    dragDeltaLon = 0.0;
    dragTargetLon = dragStartPlanetLon;
    resolvedDragJd = currentJd;
    dragForward = true;
    cachedDragRateDegPerDay = null;
    exactFingerLocked = false;
    _dragStartPlanets =
        planets.map((p) => Map<String, dynamic>.from(p)).toList();
    _dragStartAsc = asc;
    _dragStartMc = mc;
    _safeNotify();
  }

  /// Synchronously winds the chart by [unwrappedDeltaDeg] relative to
  /// [dragStartPlanetLon], using Laminar One kinematics (`windChartByAngle`)
  /// with cached secular rate and exact finger lock for monotonic luminaries/nodes.
  void updateDragDelta(double unwrappedDeltaDeg) {
    final idx = dragPlanetIndex;
    if (!isDragging ||
        idx == null ||
        idx < 0 ||
        (dragPlanetId == null && idx >= planets.length) ||
        !unwrappedDeltaDeg.isFinite ||
        !dragStartJd.isFinite) {
      return;
    }

    final scaledDelta = unwrappedDeltaDeg / vargaDivisor;
    final stepDelta = unwrappedDeltaDeg - dragDeltaLon;
    dragDeltaLon = unwrappedDeltaDeg;
    dragTargetLon =
        (((dragStartPlanetLon + unwrappedDeltaDeg) % 360.0) + 360.0) % 360.0;

    final seId = dragPlanetId ??
        ((idx < _dragStartPlanets.length)
            ? (_dragStartPlanets[idx]['id'] as num?)?.toInt()
            : null) ??
        ((idx < planets.length)
            ? (planets[idx]['id'] as num?)?.toInt()
            : null) ??
        kPlanetIds[idx.clamp(0, kPlanetIds.length - 1)];
    final prevJd = currentJd;

    try {
      if (ParabolaBridge.isAvailable) {
        final req = <String, dynamic>{
          'startJdUt': dragStartJd,
          'planetId': seId,
          'deltaLonDeg': scaledDelta,
          'hasLocation': hasLocation,
          'lat': lat,
          'lon': lon,
          'hsys': hsys,
          if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
          if (siderealConfig != null) 'siderealConfig': siderealConfig,
          'bodyIds': bodyIds,
          'chartOptions': effectiveChartOptions(),
          if (cachedDragRateDegPerDay != null)
            'cachedRateDegPerDay': cachedDragRateDegPerDay,
          // Lets the core keep the dragged body exactly under the finger
          // (through stations and retrograde loops) by tracking from here.
          if (prevJd.isFinite) 'prevJdUt': prevJd,
        };
        final res = ParabolaBridge().windChartByAngle(req);
        if (res != null && isDragging) {
          cachedDragRateDegPerDay ??=
              (res['effectiveRateDegPerDay'] as num?)?.toDouble();
          exactFingerLocked = res['exactFingerLocked'] == true;
          final rawNextJd = (res['jdUt'] as num?)?.toDouble() ??
              (res['jd_ut'] as num?)?.toDouble();
          final nextJd =
              (rawNextJd != null && rawNextJd.isFinite) ? rawNextJd : currentJd;
          if ((nextJd - prevJd).abs() > 1e-8) {
            dragForward = nextJd >= prevJd;
          } else if (stepDelta.abs() > 1e-4) {
            final rateSign = (cachedDragRateDegPerDay ?? 1.0) >= 0 ? 1.0 : -1.0;
            dragForward = (stepDelta * rateSign) >= 0;
          }
          currentJd = nextJd;
          resolvedDragJd = nextJd;
          _applyAnalysis(res);
          _safeNotify();
          return;
        }
      }

      // Pure-Dart synchronous kinematics fallback (used in FFI-free test envs)
      _applyPureDartFallbackWind(
        seId: seId,
        unwrappedDeltaDeg: scaledDelta,
        stepDelta: stepDelta,
        prevJd: prevJd,
      );
    } catch (e) {
      debugPrint('WindingController.updateDragDelta error: $e');
    }
  }

  /// Backward-compatible target longitude wrapper that converts [targetLon] into
  /// a continuous signed increment onto [dragDeltaLon].
  void updateDragTarget(double targetLon, {bool forward = true}) {
    final curTarget = dragTargetLon ?? dragStartPlanetLon;
    var d = (targetLon - curTarget) % 360.0;
    if (d > 180.0) d -= 360.0;
    if (d < -180.0) d += 360.0;
    updateDragDelta(dragDeltaLon + d);
  }

  /// Finalizes drag smoothly at the already-computed live [currentJd] without
  /// triggering a jarring post-release reload/flash.
  Future<void> commitDrag() async {
    if (currentJd.isFinite) {
      dragStartJd = currentJd;
    }
    isDragging = false;
    isSearching = false;
    dragPlanetIndex = null;
    dragPlanetId = null;
    dragTargetLon = null;
    resolvedDragJd = null;
    cachedDragRateDegPerDay = null;
    exactFingerLocked = false;
    _dragStartPlanets = const [];
    _dragStartAsc = 0.0;
    _dragStartMc = 0.0;
    _safeNotify();
  }

  Future<void> cancelDrag() async {
    if (_disposed || !isDragging) return;
    final restoreJd = dragStartJd;
    isDragging = false;
    isSearching = false;
    dragPlanetIndex = null;
    dragPlanetId = null;
    dragTargetLon = null;
    resolvedDragJd = null;
    cachedDragRateDegPerDay = null;
    exactFingerLocked = false;
    _dragStartPlanets = const [];
    _dragStartAsc = 0.0;
    _dragStartMc = 0.0;
    if (restoreJd.isFinite) {
      currentJd = restoreJd;
    }
    await _refresh();
  }

  // ── Internal helpers ────────────────────────────────────────────────────────

  static double _fallbackRateBySeId(int seId) {
    switch (seId) {
      case 0:
      case 2:
      case 3:
        return 360.0 / 365.242189;
      case 1:
        return 13.17635815;
      case 4:
        return 0.524033;
      case 5:
        return 360.0 / 4332.59;
      case 6:
        return 360.0 / 10759.22;
      case 7:
        return 360.0 / 30688.5;
      case 8:
        return 360.0 / 60182.0;
      case 9:
        return 360.0 / 90560.0;
      case 10:
      case 11:
        return -0.052953808;
      case 12:
        return 0.11140408;
      case 15:
        return 360.0 / 18432.0;
      default:
        return 360.0 / 1680.0;
    }
  }

  void _applyPureDartFallbackWind({
    required int seId,
    required double unwrappedDeltaDeg,
    required double stepDelta,
    required double prevJd,
  }) {
    final rate = cachedDragRateDegPerDay ?? _fallbackRateBySeId(seId);
    cachedDragRateDegPerDay ??= rate;
    exactFingerLocked = seId == 0 || seId == 1 || seId == 10 || seId == 12;

    final nextJd = dragStartJd + unwrappedDeltaDeg / rate;
    final dt = nextJd - dragStartJd;
    if ((nextJd - prevJd).abs() > 1e-8) {
      dragForward = nextJd >= prevJd;
    } else if (stepDelta.abs() > 1e-4) {
      dragForward = (stepDelta * rate) >= 0;
    }
    currentJd = nextJd;
    resolvedDragJd = nextJd;
    utcDatetime = formatJdUtc(nextJd);

    final baseList =
        _dragStartPlanets.isNotEmpty ? _dragStartPlanets : planets;
    planets = baseList.map((raw) {
      final p = Map<String, dynamic>.from(raw);
      final bid = (p['id'] as num?)?.toInt() ?? 0;
      final baseLon = (p['lon'] as num?)?.toDouble() ?? 0.0;
      final bRate = _fallbackRateBySeId(bid);
      final nextLon = (((baseLon + dt * bRate) % 360.0) + 360.0) % 360.0;
      final deg = (nextLon % 30.0).floor();
      final min = (((nextLon % 30.0) - deg) * 60.0).floor();
      final sec = ((((nextLon % 30.0) - deg) * 60.0 - min) * 60.0).floor();
      final si = (nextLon ~/ 30) % 12;
      final signName = kSignNames[si];
      p['lon'] = nextLon;
      p['signIndex'] = si;
      p['signName'] = signName;
      p['deg'] = deg;
      p['min'] = min;
      p['sec'] = sec;
      p['angle'] = (nextLon + 180.0) % 360.0;
      p['formatted'] =
          '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\'${sec.toString().padLeft(2, '0')}" $signName';
      return p;
    }).toList();

    if (hasLocation && hasHouses && cusps.length >= 13) {
      final rot = dt * 360.985647;
      asc = (((_dragStartAsc + rot) % 360.0) + 360.0) % 360.0;
      mc = (((_dragStartMc + rot) % 360.0) + 360.0) % 360.0;
      dsc = (asc + 180.0) % 360.0;
      ic = (mc + 180.0) % 360.0;
      cusps = List<double>.generate(13, (i) {
        if (i == 0) return 0.0;
        return (asc + (i - 1) * 30.0) % 360.0;
      });
    }
    _safeNotify();
  }

  void _applyAnalysis(Map<String, dynamic> data) {
    final rawVargaDiv = data['vargaDivision'] as String?;
    if (rawVargaDiv != null) {
      vargaDivision = normalizeVargaCode(rawVargaDiv);
    }
    vargaMeta = (data['vargaMeta'] as Map?)?.cast<String, dynamic>();
    analysis = data;
    utcDatetime = (data['utcDatetime'] as String?) ?? formatJdUtc(currentJd);
    zodiacMode = (data['zodiacMode'] as String?) ?? 'Tropical';
    ayanamsaDeg = (data['ayanamsaDeg'] as num?)?.toDouble() ?? 0.0;
    final wireLahiri = (data['lahiriAyanamsaDeg'] as num?)?.toDouble();
    if (wireLahiri != null && wireLahiri > 0.0) {
      lahiriAyanamsaDeg = wireLahiri;
    } else if (isSidereal && ayanamsaDeg > 0.0) {
      lahiriAyanamsaDeg = ayanamsaDeg;
    } else {
      lahiriAyanamsaDeg =
          23.853222 + ((currentJd - 2451545.0) / 365.25) * (50.290966 / 3600.0);
    }
    trueObliquityDeg = (data['trueObliquityDeg'] as num?)?.toDouble() ?? 23.4393;
    reproducibilityFingerprint = data['reproducibilityFingerprint'] as String?;
    siderealDiagnostics =
        (data['siderealDiagnostics'] as Map?)?.cast<String, dynamic>();
    if (data['siderealConfig'] is Map) {
      siderealConfig = (data['siderealConfig'] as Map).cast<String, dynamic>();
    }
    dashaSummary = (data['dashaSummary'] as Map?)?.cast<String, dynamic>();
    ephemerisSource = (data['ephemerisSource'] as String?) ?? '';
    isDayChart = (data['isDayChart'] as bool?) ?? true;
    hasHouses = (data['hasHouses'] as bool?) ?? hasLocation;
    windowHours = (data['windowHours'] as num?)?.toDouble() ?? 0.0;
    uncertaintyNote = (data['uncertaintyNote'] as String?) ?? '';
    asc = (data['asc'] as num?)?.toDouble() ?? 0.0;
    mc = (data['mc'] as num?)?.toDouble() ?? 0.0;
    dsc = (data['dsc'] as num?)?.toDouble() ?? 180.0;
    ic = (data['ic'] as num?)?.toDouble() ?? 180.0;
    armc = (data['armc'] as num?)?.toDouble() ?? 0.0;
    vertex = (data['vertex'] as num?)?.toDouble() ?? 0.0;

    final rawCusps = (data['cusps'] as List?) ?? const [];
    cusps = (hasHouses && rawCusps.length >= 13)
        ? rawCusps.map((e) => (e as num).toDouble()).toList()
        : const [];
    ascmc = (hasHouses && cusps.length >= 13) ? [asc, mc, armc, vertex] : const [];

    final rawPlanets = (data['planets'] as List?) ?? const [];
    planets = rawPlanets.map((raw) {
      final p = (raw as Map).cast<String, dynamic>();
      final name = p['name'] as String? ?? '?';
      final lonDeg = (p['lon'] as num).toDouble();
      final deg = (p['deg'] as num).toInt();
      final min = (p['min'] as num).toInt();
      final sec = (p['sec'] as num).toInt();
      final signName = p['signName'] as String? ?? '';
      return {
        ...p,
        'glyph': bodyGlyph(name),
        'formatted':
            '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\'${sec.toString().padLeft(2, '0')}" $signName',
        'angle': (lonDeg + 180.0) % 360.0,
      };
    }).toList();

    lots = hasHouses
        ? ((data['lots'] as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList()
        : const [];
    aspects = ((data['aspects'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    midpoints = ((data['midpoints'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
  }

  Future<void> _refresh() async {
    if (_disposed) return;
    final int seq = ++_refreshSeq;
    isLoading = true;
    errorMessage = null;
    _safeNotify();

    try {
      final useSparse = (!isWound && sparseQuery != null) || !hasLocation;
      final Map<String, dynamic>? result;
      if (useSparse) {
        final Map<String, dynamic> q;
        if (!isWound && sparseQuery != null) {
          q = {
            ...sparseQuery!,
            'hsys': hsys,
            if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
            if (siderealConfig != null) 'siderealConfig': siderealConfig,
            'bodyIds': bodyIds,
          };
          if (siderealAyanamsa == null) q.remove('siderealAyanamsa');
          if (siderealConfig == null) q.remove('siderealConfig');
        } else {
          final dt = jdToUtcDateTime(currentJd);
          q = {
            'year': dt.year,
            'month': dt.month,
            'day': dt.day,
            'timeType': 'EXACT',
            'timeStr':
                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}',
            if (hasLocation) 'lat': lat,
            if (hasLocation) 'lon': lon,
            if (hasLocation) 'timezone': 'UTC',
            'hsys': hsys,
            if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
            if (siderealConfig != null) 'siderealConfig': siderealConfig,
            'bodyIds': bodyIds,
          };
        }
        result = await compute(_sparseChartIsolate, q);
      } else {
        result = await compute(
          _chartAnalysisIsolate,
          _ChartAnalysisArgs(
            jd: currentJd,
            lat: lat,
            lon: lon,
            hsys: hsys,
            siderealAyanamsa: siderealAyanamsa,
            siderealConfig: siderealConfig,
            bodyIds: bodyIds,
            chartOptions: effectiveChartOptions(),
          ),
        );
      }
      if (_disposed || seq != _refreshSeq) return;
      if (result != null) {
        _applyAnalysis(result);
      } else {
        errorMessage = 'Could not compute chart analysis';
      }
    } catch (e) {
      if (!_disposed && seq == _refreshSeq) {
        errorMessage = e.toString();
      }
    } finally {
      if (seq == _refreshSeq) {
        isLoading = false;
        _safeNotify();
      }
    }
  }

  Future<void> loadInitialChart() => _refresh();
}

// ─── Isolate transfer objects ────────────────────────────────────────────────

class _ChartAnalysisArgs {
  final double jd, lat, lon;
  final String hsys;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;
  final List<int> bodyIds;
  final Map<String, dynamic>? chartOptions;
  const _ChartAnalysisArgs({
    required this.jd,
    required this.lat,
    required this.lon,
    required this.hsys,
    required this.siderealAyanamsa,
    required this.siderealConfig,
    required this.bodyIds,
    this.chartOptions,
  });
}

Map<String, dynamic>? _chartAnalysisIsolate(_ChartAnalysisArgs args) {
  return ParabolaBridge().getChartAnalysis(
    jdUt: args.jd,
    lat: args.lat,
    lon: args.lon,
    hsys: args.hsys,
    siderealAyanamsa: args.siderealAyanamsa,
    siderealConfig: args.siderealConfig,
    bodyIds: args.bodyIds,
    chartOptions: args.chartOptions,
  );
}

Map<String, dynamic>? _sparseChartIsolate(Map<String, dynamic> query) {
  return ParabolaBridge().getSparseChart(query);
}
