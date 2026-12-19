import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../utils/civil_time.dart';
import '../accessibility/astro_semantics.dart';
import '../feature_gates.dart';
import '../ffi_bridge.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../planetarium/ar/ar_sky_view.dart';
import '../planetarium/planetarium_renderer.dart';
import '../planetarium/constellation_figures.dart';
import '../planetarium/planetarium_scene.dart';
import '../planetarium/sky_math.dart';
import '../services/gamepad/gamepad_service.dart';
import '../services/gamepad/pad_state.dart';
import '../services/keymap.dart';
import '../services/platform_service.dart';
import '../services/cast_session_service.dart';
import '../theme.dart';
import '../widgets/cast_remote_sheet.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/button_ink_well.dart';

class PlanetariumScreen extends StatefulWidget {
  final PlanetariumScene? initialScene;

  const PlanetariumScreen({super.key, this.initialScene});

  @override
  State<PlanetariumScreen> createState() => _PlanetariumScreenState();
}

/// One chart of the open case, as the planetarium needs it.
class _CaseChart {
  final String id;
  final String label;
  final double jdUt;
  final double? lat;
  final double? lon;
  final String? locationName;

  const _CaseChart(this.id, this.label, this.jdUt, this.lat, this.lon, this.locationName);

  static _CaseChart? fromMap(Map<String, dynamic> c) {
    final jd = c['jdUt'];
    // Locked chart items come back without a moment; they cannot be shown.
    if (jd is! num) return null;
    final hasLoc = c['locationKnown'] != false && c['lat'] is num && c['lon'] is num;
    return _CaseChart(
      (c['id'] ?? '').toString(),
      (c['label'] as String?) ?? 'Chart',
      jd.toDouble(),
      hasLoc ? (c['lat'] as num).toDouble() : null,
      hasLoc ? (c['lon'] as num).toDouble() : null,
      hasLoc ? c['locationName'] as String? : null,
    );
  }
}

/// Animated passage from one chart's sky to another's.
class _SkyHop {
  final double fromJd;
  final double toJd;
  final double? fromLat, fromLon, toLat, toLon;
  final int targetIndex;
  final Duration duration;
  Duration? start;

  _SkyHop({
    required this.fromJd,
    required this.toJd,
    required this.fromLat,
    required this.fromLon,
    required this.toLat,
    required this.toLon,
    required this.targetIndex,
  }) : duration = Duration(
          milliseconds: (1000 *
                  (2.5 + 1.5 * math.log((toJd - fromJd).abs() + 1) / math.ln10)
                      .clamp(2.5, 9.0))
              .round(),
        );

  double jdAt(double s) => strobeJd(fromJd, toJd, s);

  ({double? lat, double? lon}) placeAt(double s) {
    if (fromLat == null || fromLon == null || toLat == null || toLon == null) {
      return s < 1.0 ? (lat: fromLat, lon: fromLon) : (lat: toLat, lon: toLon);
    }
    final dLon = ((toLon! - fromLon! + 540.0) % 360.0) - 180.0;
    return (
      lat: fromLat! + (toLat! - fromLat!) * s,
      lon: ((fromLon! + dLon * s + 540.0) % 360.0) - 180.0,
    );
  }
}

class _PlanetariumScreenState extends State<PlanetariumScreen>
    with TickerProviderStateMixin {
  double _natalJd = 2451545.0;
  double _jdUt = 2451545.0;
  double? _lat;
  double? _lon;
  String? _locationName;
  String _chartLabel = 'PARABOLA SKY';

  PlanetariumMode _mode = PlanetariumMode.nightSky;
  String _rendererId = 'vector_canvas';
  late PlanetariumCameraState _camera;
  PlanetariumDisplayOptions _options = const PlanetariumDisplayOptions();

  PlanetariumScene? _scene;
  bool _loading = false;
  bool _playing = false;
  Timer? _playTimer;
  bool _initializedArgs = false;

  // Winding: the sky turns smoothly inside a one-day window around _anchorJd,
  // rotated client-side between native keyframes.
  late final Ticker _ticker = createTicker(_onTick);
  Duration? _lastTick;
  DiurnalSky? _sky;
  double _anchorJd = 2451545.0;
  int _windDir = 0;
  int _windRateIdx = 1;
  /// The scrubbable window, ± this many days around the anchor moment.
  /// Remembered for the rest of the session.
  static double _sessionWindowHalfDays = 0.5;
  double _windowHalfDays = _sessionWindowHalfDays;
  static const List<(double, String)> _windowOptions = [
    (1 / 24, '1h'),
    (0.25, '6h'),
    (0.5, '12h'),
    (1, '1d'),
    (3, '3d'),
    (7, '1w'),
    (30, '1mo'),
    (182.625, '6mo'),
    (365.25, '1y'),
  ];
  String get _windowLabel => _windowOptions
      .firstWhere((o) => o.$1 == _windowHalfDays,
          orElse: () => (_windowHalfDays, '${_windowHalfDays}d'))
      .$2;

  /// Slow, medium and fast: a full sweep of the window takes 96, 24 or 12 s.
  List<double> get _windRatesHoursPerSec {
    final spanH = _windowHalfDays * 48.0;
    return [spanH / 96.0, spanH / 24.0, spanH / 12.0];
  }
  static const double _keyframeEveryDays = 15.0 / 1440.0;

  // Charts of the open case, oldest first.
  List<_CaseChart> _caseCharts = const [];
  int _caseIndex = -1;
  int _overlayIndex = -1;
  ChartSkyOverlay? _overlay;
  _SkyHop? _hop;
  int _lastHopFetchUs = 0;
  String? _caseTitle;

  // Pointer & selection state
  Size _viewportSize = Size.zero;
  double _gestureStartScale = 1.0;
  Offset? _lastFocalPoint;
  PlanetariumHit? _hoveredHit;
  Offset? _hoverPos;
  PlanetariumHit? _selectedHit;

  // Fling momentum: a friction sim over pan pixels, applied through _panBy.
  late final AnimationController _momentum;
  Offset _momentumDir = Offset.zero;
  double _momentumLastPx = 0.0;

  // Two-finger twist winding: engaged past a slop, measured from that point
  // so the sky does not jump when it engages.
  bool _twistEngaged = false;
  double _twistRotAtEngage = 0.0;
  double _twistJdAtEngage = 0.0;

  @override
  void dispose() {
    GamepadService.instance.analogHandlers.remove(_onPadAnalog);
    _momentum.dispose();
    _ticker.dispose();
    _playTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _momentum = AnimationController.unbounded(vsync: this)
      ..addListener(_onMomentumTick);
    GamepadService.instance.analogHandlers.add(_onPadAnalog);
    // Meshes load once per app run; repaint when they arrive.
    ConstellationFigureLibrary.instance.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  double get _framingAltitude =>
      PlanetariumCameraState.framingAltitudeDeg(MediaQuery.sizeOf(context));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initializedArgs) return;
    _initializedArgs = true;
    _camera = PlanetariumCameraState(altitudeDeg: _framingAltitude);

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      final jd = (args['jdUt'] ?? args['jd']) as num?;
      _natalJd = jd?.toDouble() ?? nowUtcJd();
      _jdUt = _natalJd;
      _lat = (args['lat'] as num?)?.toDouble();
      _lon = (args['lon'] as num?)?.toDouble();
      _locationName = args['locationName'] as String?;
      _chartLabel = (args['label'] as String?) ?? _chartLabel;
      if (args['initialMode'] == 'solarSystem') {
        _mode = PlanetariumMode.solarSystem;
      }
      _loadCaseCharts(args);
    } else {
      _natalJd = nowUtcJd();
      _jdUt = _natalJd;
    }

    _anchorJd = _natalJd;
    if (widget.initialScene != null) {
      _jdUt = widget.initialScene!.jdUt;
      _natalJd = _jdUt;
      _anchorJd = _jdUt;
      _sky = DiurnalSky(widget.initialScene!);
      _overlay = ChartSkyOverlay.fromScene(widget.initialScene!, _currentLabel);
      _scene = widget.initialScene!.withOverlay(_overlay);
    } else {
      _loadFrame();
      final key = _sky?.key;
      if (key != null && _overlay == null) {
        _overlay = ChartSkyOverlay.fromScene(key, _currentLabel);
        _scene = _scene?.withOverlay(_overlay);
      }
    }
  }

  void _loadCaseCharts(Map<String, dynamic> args) {
    List<dynamic>? raw = args['caseCharts'] as List?;
    final caseId = args['caseId'] as String?;
    if (raw == null && caseId != null && ParabolaBridge.isAvailable) {
      raw = ParabolaBridge().getCase(caseId)?['charts'] as List?;
    }
    if (raw == null) return;
    final charts = raw
        .whereType<Map>()
        .map((m) => _CaseChart.fromMap(m.cast<String, dynamic>()))
        .whereType<_CaseChart>()
        .toList()
      ..sort((a, b) => a.jdUt.compareTo(b.jdUt));
    if (charts.length < 2) return;
    _caseTitle = args['caseTitle'] as String?;
    final chartId = args['chartId'] as String?;
    var idx = charts.indexWhere((c) => c.id == chartId);
    if (idx < 0) {
      // No id: pick the chart whose moment the view opened on.
      var best = double.infinity;
      for (var i = 0; i < charts.length; i++) {
        final d = (charts[i].jdUt - _natalJd).abs();
        if (d < best) {
          best = d;
          idx = i;
        }
      }
    }
    _caseCharts = charts;
    _caseIndex = idx;
    _overlayIndex = idx;
  }

  String get _currentLabel => _caseIndex >= 0 && _caseIndex < _caseCharts.length
      ? _caseCharts[_caseIndex].label
      : _chartLabel;

  String get _titleLabel => _caseIndex >= 0 && _caseIndex < _caseCharts.length
      ? '${_caseTitle ?? l10nOf(context).toolPlanCase} — ${_caseCharts[_caseIndex].label}'
      : _chartLabel;

  bool get _canFetch => widget.initialScene == null && ParabolaBridge.isAvailable;

  PlanetariumScene? _fetchKey(double jd, double? lat, double? lon) {
    if (!_canFetch) {
      if (widget.initialScene != null) return null;
      return PlanetariumScene.demoFallback(
        jdUt: jd,
        hasObserver: lat != null && lon != null,
        lat: lat ?? 0.0,
        lon: lon ?? 0.0,
      );
    }
    final raw = ParabolaBridge().getPlanetariumFrame(jdUt: jd, lat: lat, lon: lon);
    return raw == null ? null : PlanetariumScene.fromJson(raw);
  }

  /// Shows the sky at [jd], rotating the current keyframe when it is close
  /// enough and fetching a new one from the core otherwise.
  void _showAt(double jd, {bool forceKey = false}) {
    final key = _sky?.key;
    final sameKey = key != null &&
        !forceKey &&
        (key.hasObserver == (_lat != null && _lon != null)) &&
        (_lat == null || (key.lat - _lat!).abs() < 1e-9) &&
        (_lon == null || (key.lon - _lon!).abs() < 1e-9) &&
        ((jd - key.jdUt).abs() < _keyframeEveryDays || !_canFetch);
    if (!sameKey) {
      final next = _fetchKey(jd, _lat, _lon);
      if (next != null) _sky = DiurnalSky(next);
    }
    final sky = _sky;
    _jdUt = jd;
    if (sky != null) _scene = sky.at(jd).withOverlay(_overlay);
  }

  Future<void> _loadFrame() async {
    setState(() {
      _showAt(_jdUt, forceKey: true);
      _loading = false;
    });
  }

  /// Jumps (no animation) and makes the new moment the centre of the winding window.
  void _jumpTo(double jd) {
    _stopWinding();
    setState(() {
      _anchorJd = jd;
      _showAt(jd);
    });
  }

  /// Hands this moment and place to PARABOLA Sky, the Vision Pro companion.
  Future<void> _openImmersiveSky() async {
    final opened = await ParabolaPlatformService.instance.openExternalUrl(
      Uri(scheme: 'parabola-sky', host: 'v1', path: '/sky', queryParameters: {
        'jd': '$_jdUt',
        if (_lat != null && _lon != null) ...{
          'lat': '$_lat',
          'lon': '$_lon',
          'place': _locationName ?? '',
        },
      }).toString(),
    );
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10nOf(context).toolPlanSkyAppMissing)),
    );
  }

  void _stepTime(double deltaDays) => _jumpTo(_jdUt + deltaDays);

  // ── Winding ────────────────────────────────────────────────────────────────

  void _wind(int dir) {
    if (_hop != null) return;
    if (_windDir == dir) {
      _stopWinding();
      return;
    }
    // Starting at the edge of the window re-centres it so play always has room.
    final edge = _anchorJd + dir * _windowHalfDays;
    if ((edge - _jdUt) * dir <= 1e-9) _anchorJd = _jdUt;
    setState(() => _windDir = dir);
    _startTicker();
  }

  void _stopWinding() {
    if (_windDir == 0) return;
    setState(() => _windDir = 0);
  }

  void _startTicker() {
    _lastTick = null;
    if (!_ticker.isActive) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == null ? 0.0 : (elapsed - _lastTick!).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final hop = _hop;
    if (hop != null) {
      _advanceHop(hop, elapsed);
      return;
    }
    if (_windDir == 0) {
      _ticker.stop();
      return;
    }
    final rateDays = _windRatesHoursPerSec[_windRateIdx] / 24.0;
    final lo = _anchorJd - _windowHalfDays, hi = _anchorJd + _windowHalfDays;
    var jd = _jdUt + _windDir * rateDays * dt;
    final atEdge = jd <= lo || jd >= hi;
    jd = jd.clamp(lo, hi);
    setState(() {
      _showAt(jd);
      if (atEdge) _windDir = 0;
    });
  }

  void _togglePlayback() {
    if (_mode != PlanetariumMode.solarSystem) {
      _wind(1);
      return;
    }
    // The orrery spans months, so it keeps whole-day steps.
    setState(() => _playing = !_playing);
    _playTimer?.cancel();
    if (_playing) {
      _playTimer = Timer.periodic(const Duration(milliseconds: 140), (_) {
        if (!mounted || !_playing) return;
        setState(() => _showAt(_jdUt + 1.0));
      });
    }
  }

  // ── Case charts ──────────────────────────────────────────────────────────

  /// Builds the overlay for chart [i] from its own sky at its own moment.
  void _setOverlay(int i) {
    final c = _caseCharts[i];
    final key = _fetchKey(c.jdUt, c.lat, c.lon);
    if (key == null) return;
    setState(() {
      _overlayIndex = i;
      _overlay = ChartSkyOverlay.fromScene(key, c.label);
      _options = _options.copyWith(showChartOverlay: true);
      _scene = _scene?.withOverlay(_overlay);
    });
    announceForAccessibility(context, l10nOf(context).toolPlanSuperimposedAnnounce(c.label));
  }

  void _arriveAt(int i) {
    final c = _caseCharts[i];
    _stopWinding();
    setState(() {
      _hop = null;
      _caseIndex = i;
      _natalJd = c.jdUt;
      _anchorJd = c.jdUt;
      _lat = c.lat;
      _lon = c.lon;
      _locationName = c.locationName;
      _showAt(c.jdUt, forceKey: true);
    });
    announceForAccessibility(context, l10nOf(context).toolPlanSkyOfAnnounce(c.label, formatChartMoment(c.jdUt, lat: c.lat, lon: c.lon, hasLocation: c.lat != null)));
  }

  void _hopTo(int i) {
    if (i < 0 || i >= _caseCharts.length || i == _caseIndex) return;
    if (_hop != null) {
      _cancelHop();
      return;
    }
    final c = _caseCharts[i];
    _stopWinding();
    _playing = false;
    _playTimer?.cancel();
    setState(() {
      _hop = _SkyHop(
        fromJd: _jdUt,
        toJd: c.jdUt,
        fromLat: _lat,
        fromLon: _lon,
        toLat: c.lat,
        toLon: c.lon,
        targetIndex: i,
      );
    });
    _startTicker();
  }

  /// Stops where the passage is; that moment becomes the new winding centre.
  void _cancelHop() {
    setState(() {
      _hop = null;
      _anchorJd = _jdUt;
    });
  }

  void _advanceHop(_SkyHop hop, Duration elapsed) {
    hop.start ??= elapsed;
    final t = ((elapsed - hop.start!).inMicroseconds / hop.duration.inMicroseconds)
        .clamp(0.0, 1.0);
    if (t >= 1.0) {
      _arriveAt(hop.targetIndex);
      return;
    }
    // Each sample is a native frame; ~14 fps keeps the UI thread free.
    final nowUs = elapsed.inMicroseconds;
    if (nowUs - _lastHopFetchUs < 70000) return;
    _lastHopFetchUs = nowUs;
    final s = Curves.easeInOutCubic.transform(t);
    final place = hop.placeAt(s);
    setState(() {
      _lat = place.lat;
      _lon = place.lon;
      _showAt(hop.jdAt(s));
    });
  }

  PlanetariumRenderStrategy get _activeStrategy =>
      PlanetariumRendererRegistry.instance.getById(_rendererId);

  void _handleHover(Offset localPos) {
    final scene = _scene;
    if (scene == null || _viewportSize.isEmpty) return;
    final hit = _activeStrategy.hitTest(
      size: _viewportSize,
      localPosition: localPos,
      scene: scene,
      mode: _mode,
      camera: _camera,
      options: _options,
    );
    setState(() {
      _hoveredHit = hit;
      _hoverPos = localPos;
    });
  }

  /// A planet's card gains its osculating orbit (a, e, i, period, Sun distance).
  PlanetariumHit _withOrbit(PlanetariumHit hit) {
    final id = hit.kind == 'body' ? int.tryParse(hit.id.replaceFirst('body_', '')) : null;
    if (id == null || id < 2 || id > 9 || !ParabolaBridge.isAvailable) return hit;
    try {
      final list = ParabolaBridge().getPlanetaryPhenomena(jdUt: _jdUt, bodyId: id);
      final o = list.isEmpty ? null : list.first['orbit'];
      if (o is! Map) return hit;
      String f(String k, int d) => ((o[k] as num).toDouble()).toStringAsFixed(d);
      final l10n = l10nOf(context);
      return PlanetariumHit(
        kind: hit.kind,
        id: hit.id,
        name: hit.name,
        subtitle: hit.subtitle,
        detailLines: [
          ...hit.detailLines,
          l10n.chartOrbitElements(f('semiMajorAxisAu', 3), f('eccentricity', 4),
              f('inclinationDeg', 2), f('siderealPeriodYears', 2)),
          l10n.chartOrbitDistance(f('perihelionAu', 2), f('aphelionAu', 2)),
        ],
        screenPos: hit.screenPos,
        kbSlug: hit.kbSlug,
      );
    } catch (_) {
      return hit;
    }
  }

  void _handleTap(Offset localPos) {
    _stopMomentum();
    final scene = _scene;
    if (scene == null || _viewportSize.isEmpty) return;
    final hit = _activeStrategy.hitTest(
      size: _viewportSize,
      localPosition: localPos,
      scene: scene,
      mode: _mode,
      camera: _camera,
      options: _options,
    );
    final shown = hit == null ? null : _withOrbit(hit);
    setState(() {
      _selectedHit = shown;
    });
    if (hit != null) {
      announceForAccessibility(
        context,
        'Selected ${hit.name}. ${hit.subtitle}. ${hit.detailLines.join(". ")}',
      );
    }
  }

  /// Per-pixel pan shared by the drag and the fling: the view follows the
  /// finger 1:1, so both phases must use one formula.
  void _panBy(Offset delta) {
    if (_mode == PlanetariumMode.nightSky) {
      final sens = 0.24 / _camera.fovScale;
      _camera = _camera.copyWith(
        azimuthDeg: (_camera.azimuthDeg - delta.dx * sens) % 360.0,
        altitudeDeg:
            (_camera.altitudeDeg + delta.dy * sens).clamp(-89.0, 89.0),
      );
    } else {
      _camera = _camera.copyWith(
        orreryYawDeg: (_camera.orreryYawDeg + delta.dx * 0.4) % 360.0,
        orreryPitchDeg:
            (_camera.orreryPitchDeg + delta.dy * 0.4).clamp(-89.0, 89.0),
      );
    }
  }

  void _startMomentum(Offset velocityPx) {
    final speed = velocityPx.distance;
    if (speed <= 80 || MediaQuery.disableAnimationsOf(context)) return;
    _momentum.stop();
    _momentumDir = velocityPx / speed;
    _momentumLastPx = 0.0;
    _momentum.animateWith(FrictionSimulation(0.135, 0.0, speed));
  }

  /// Right stick looks around, triggers zoom.
  bool _onPadAnalog(PadState s, double dt) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (_mode != PlanetariumMode.nightSky && _mode != PlanetariumMode.solarSystem) return false;
    final look = Offset(s.rx, s.ry) * 500 * dt;
    final zoom = s.rt - s.lt;
    if (look == Offset.zero && zoom == 0) return true;
    _stopMomentum();
    final by = math.exp(zoom * 1.2 * dt);
    setState(() {
      if (zoom != 0) {
        _camera = _mode == PlanetariumMode.nightSky
            ? _camera.copyWith(fovScale: (_camera.fovScale * by).clamp(0.45, 4.5))
            : _camera.copyWith(orreryZoom: (_camera.orreryZoom * by).clamp(0.4, 5.0));
      }
      _panBy(-look); // the stick points where to look; a drag pulls the sky
    });
    return true;
  }

  void _stopMomentum() {
    _momentum.stop();
    _momentumDir = Offset.zero;
  }

  void _onMomentumTick() {
    final px = _momentum.value;
    final delta = _momentumDir * (px - _momentumLastPx);
    _momentumLastPx = px;
    if (delta == Offset.zero) return;
    setState(() => _panBy(delta));
  }

  Future<void> _pickObserverCity() async {
    final ctrl = TextEditingController();
    List<Map<String, dynamic>> results = ParabolaBridge.isAvailable
        ? ParabolaBridge().searchCities('New York', limit: 8)
        : const [];
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l10nOf(context).toolPlanObserverHorizonLocation),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  decoration: InputDecoration(
                    labelText: l10nOf(context).toolPlanSearchCityLabel,
                    prefixIcon: const Icon(PIcons.search_rounded),
                  ),
                  onChanged: (q) {
                    if (ParabolaBridge.isAvailable && q.trim().isNotEmpty) {
                      setDialogState(() {
                        results = ParabolaBridge().searchCities(q, limit: 8);
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 220,
                  child: results.isEmpty
                      ? Center(
                          child: Text(
                            l10nOf(context).toolPlanTypeACityNameEGDenverTokyoZermatt,
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.builder(
                          itemCount: results.length,
                          itemBuilder: (_, i) {
                            final c = results[i];
                            final name =
                                '${c['name']}, ${c['admin1'] ?? ''} ${c['country'] ?? ''}'
                                    .trim();
                            return ListTile(
                              dense: true,
                              title: Text(name,
                                  style: TextStyle(
                                      color: AppTheme.text, fontSize: 13)),
                              subtitle: Text(
                                '${(c['lat'] as num).toStringAsFixed(2)}°, ${(c['lon'] as num).toStringAsFixed(2)}° • Pop ${c['population']}',
                                style: TextStyle(
                                    color: AppTheme.textMuted, fontSize: 11),
                              ),
                              onTap: () => Navigator.pop(ctx, c),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10nOf(context).actionCancel),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (picked != null && mounted) {
      setState(() {
        _lat = (picked['lat'] as num).toDouble();
        _lon = (picked['lon'] as num).toDouble();
        _locationName =
            '${picked['name']}, ${picked['country'] ?? ''}'.trim();
      });
      await _loadFrame();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strategies = PlanetariumRendererRegistry.instance.available;
    final currentStrategy = _activeStrategy;
    if (!strategies.any((s) => s.id == _rendererId)) {
      _rendererId = currentStrategy.id;
    }

    return KeymapScope(
      autofocus: true,
      handlers: {
        'chart.step_forward': () => _stepTime(1),
        'chart.step_back': () => _stepTime(-1),
        'chart.now': () => _jumpTo(nowUtcJd()),
      },
      child: _buildScreen(context, strategies, currentStrategy),
    );
  }

  Widget _buildScreen(BuildContext context, List<PlanetariumRenderStrategy> strategies,
      PlanetariumRenderStrategy currentStrategy) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l10nOf(context).toolPlanTitle} • $_titleLabel',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
            ButtonInkWell(
              key: const Key('planetarium_location_btn'),
              onTap: _pickObserverCity,
              child: Text(
                _locationName != null
                    ? '$_locationName${_scene != null ? ' • ${_scene!.horizonScenery.archetypeLabel}' : ''}'
                    : (_lat != null && _lon != null
                        ? '${_scene?.horizonScenery.nearestCityName ?? l10nOf(context).toolPlanObserver} (${formatDecimal(_lat!, 2)}°, ${formatDecimal(_lon!, 2)}°)'
                        : l10nOf(context).toolPlanTapToSetObserverHorizonLocation),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
            ),
          ],
        ),
        actions: [
          const LanguageQuickToggleButton(),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: currentStrategy.id,
                isExpanded: true,
                dropdownColor: AppTheme.surfaceHighlight,
                iconEnabledColor: AppTheme.secondary,
                style: TextStyle(color: AppTheme.text, fontSize: 12),
                items: strategies
                    .map(
                      (s) => DropdownMenuItem<String>(
                        value: s.id,
                        child: Text(
                          s.displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _rendererId = v);
                },
              ),
            ),
          ),
          if (ParabolaFeatureGates.castingEnabled &&
              AppThemeController.instance.workspacePreferences.showCastIcon)
            IconButton(
              tooltip: l10nOf(context).toolPlanCastPlanetariumToWideDisplay,
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: Size.square(40),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(PIcons.cast_rounded,
                  color: AppTheme.secondary, size: 19),
              onPressed: () {
                CastSessionService.instance.syncContext(
                  viewMode: _mode == PlanetariumMode.solarSystem
                      ? 'planetarium_solar'
                      : 'planetarium_sky',
                  title: '${l10nOf(context).toolPlanTitle} • $_titleLabel',
                  subtitle: _locationName ?? l10nOf(context).toolPlanGeocentric,
                  jdUt: _jdUt,
                  natalJdUt: _natalJd,
                  lat: _lat,
                  lon: _lon,
                  hasLocation: _lat != null && _lon != null,
                  skyAzimuthDeg: _camera.azimuthDeg,
                  skyAltitudeDeg: _camera.altitudeDeg,
                  skyFovScale: _camera.fovScale,
                  planetariumScene: _scene,
                );
                showCastConnectSheet(context);
              },
            ),
          if (_caseCharts.length > 1)
            IconButton(
              key: const Key('planetarium_case_charts_btn'),
              tooltip: l10nOf(context).toolPlanChartsInThisCase,
              visualDensity: AppDensity.compact,
              icon: Icon(PIcons.collections_bookmark_rounded,
                  color: AppTheme.secondary),
              onPressed: _showCaseChartsSheet,
            ),
          if (ParabolaPlatformService.instance.isVisionPro)
            IconButton(
              tooltip: l10nOf(context).toolPlanStandInside,
              visualDensity: AppDensity.compact,
              icon: Icon(PIcons.view_in_ar_rounded, color: AppTheme.secondary),
              onPressed: _openImmersiveSky,
            ),
          IconButton(
            tooltip: l10nOf(context).toolPlanResetCameraView,
            visualDensity: AppDensity.compact,
            icon: Icon(PIcons.center_focus_strong_rounded,
                color: AppTheme.text),
            onPressed: () {
              _stopMomentum();
              setState(() {
                _camera = PlanetariumCameraState(altitudeDeg: _framingAltitude);
              });
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          _buildModeBar(),
          Expanded(
            child: _scene == null
                ? Center(
                    child: CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary)),
                  )
                : _buildViewportStack(currentStrategy, _scene!),
          ),
          _buildControlDock(),
        ],
      ),
    );
  }

  Widget _buildModeBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          _modeChip(
            label: l10nOf(context).toolPlanNightSky,
            icon: PIcons.nights_stay_rounded,
            selected: _mode == PlanetariumMode.nightSky,
            onTap: () => setState(() => _mode = PlanetariumMode.nightSky),
          ),
          _modeChip(
            label: l10nOf(context).toolPlanSolarSystem,
            icon: PIcons.public_rounded,
            selected: _mode == PlanetariumMode.solarSystem,
            onTap: () => setState(() => _mode = PlanetariumMode.solarSystem),
          ),
          if (ParabolaFeatureGates.arSkyCameraEnabled)
            _modeChip(
              chipKey: const Key('planetarium_ar_mode_btn'),
              label: l10nOf(context).toolPlanArCamera,
              icon: PIcons.view_in_ar_rounded,
              selected: _mode == PlanetariumMode.arSky,
              onTap: () => setState(() => _mode = PlanetariumMode.arSky),
            ),
          Text(
            formatChartMoment(_jdUt, lat: _lat, lon: _lon, hasLocation: _lat != null),
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 12,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip({
    Key? chipKey,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: chipKey,
      color: selected
          ? AppTheme.primary.withValues(alpha: 0.24)
          : AppTheme.surfaceHighlight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? AppTheme.primary : AppTheme.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ButtonInkWell(
        onTap: () {
          // A mode change stops any fling aimed at the old view.
          _stopMomentum();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 14,
                  color: selected ? AppTheme.secondary : AppTheme.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppTheme.text : AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildViewportStack(
      PlanetariumRenderStrategy strategy, PlanetariumScene scene) {
    if (_mode == PlanetariumMode.arSky &&
        ParabolaFeatureGates.arSkyCameraEnabled) {
      return PlanetariumArSkyView(
        scene: scene,
        options: _options,
        initialAzimuthDeg: _camera.azimuthDeg,
        initialAltitudeDeg: _camera.altitudeDeg,
        onExitAr: () => setState(() {
          _stopMomentum();
          _mode = PlanetariumMode.nightSky;
        }),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = constraints.biggest;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: (signal) {
                  if (signal is PointerScrollEvent) {
                    final dy = signal.scrollDelta.dy;
                    setState(() {
                      if (_mode == PlanetariumMode.nightSky) {
                        _camera = _camera.copyWith(
                          fovScale: (_camera.fovScale * (dy < 0 ? 1.12 : 0.89))
                              .clamp(0.45, 4.5),
                        );
                      } else {
                        _camera = _camera.copyWith(
                          orreryZoom:
                              (_camera.orreryZoom * (dy < 0 ? 1.12 : 0.89))
                                  .clamp(0.4, 5.0),
                        );
                      }
                    });
                  }
                },
                child: MouseRegion(
                  onHover: (ev) => _handleHover(ev.localPosition),
                  onExit: (_) => setState(() {
                    _hoveredHit = null;
                    _hoverPos = null;
                  }),
                  child: GestureDetector(
                    // Screen readers reach each body through the painter instead.
                    excludeFromSemantics: true,
                    onScaleStart: (details) {
                      _stopMomentum();
                      _twistEngaged = false;
                      _lastFocalPoint = details.localFocalPoint;
                      _gestureStartScale = _mode == PlanetariumMode.nightSky
                          ? _camera.fovScale
                          : _camera.orreryZoom;
                    },
                    onScaleUpdate: (details) {
                      final prev = _lastFocalPoint ?? details.localFocalPoint;
                      final delta = details.localFocalPoint - prev;
                      _lastFocalPoint = details.localFocalPoint;

                      // Two-finger twist winds time in the night sky: one full
                      // clockwise turn is one day. A pinch that has begun to
                      // zoom stays a pinch.
                      if (!_twistEngaged &&
                          _mode == PlanetariumMode.nightSky &&
                          _hop == null &&
                          details.pointerCount >= 2 &&
                          details.rotation.abs() > 0.2 &&
                          (details.scale - 1.0).abs() < 0.15) {
                        _twistEngaged = true;
                        _twistRotAtEngage = details.rotation;
                        _twistJdAtEngage = _jdUt;
                        _stopWinding();
                      }
                      if (_twistEngaged) {
                        if (details.pointerCount < 2) return;
                        final lo = _anchorJd - _windowHalfDays;
                        final hi = _anchorJd + _windowHalfDays;
                        final jd = (_twistJdAtEngage +
                                (details.rotation - _twistRotAtEngage) /
                                    (2 * math.pi))
                            .clamp(lo, hi);
                        setState(() => _showAt(jd));
                        return;
                      }
                      setState(() {
                        if (details.scale != 1.0) {
                          _camera = _mode == PlanetariumMode.nightSky
                              ? _camera.copyWith(
                                  fovScale: (_gestureStartScale * details.scale)
                                      .clamp(0.45, 4.5),
                                )
                              : _camera.copyWith(
                                  orreryZoom: (_gestureStartScale *
                                          details.scale)
                                      .clamp(0.4, 5.0),
                                );
                        }
                        _panBy(delta);
                      });
                    },
                    onScaleEnd: (details) {
                      // One-finger fling only; twists end by settling the sky.
                      if (_twistEngaged || details.pointerCount > 1) return;
                      _startMomentum(details.velocity.pixelsPerSecond);
                    },
                    onTapUp: (details) => _handleTap(details.localPosition),
                    child: strategy.buildViewport(
                      scene: scene,
                      mode: _mode,
                      camera: _camera,
                      options: _options,
                      selectedTargetId: _selectedHit?.id,
                      hoveredTargetId: _hoveredHit?.id,
                      onHover: (hit, pos) => setState(() {
                        _hoveredHit = hit;
                        _hoverPos = pos;
                      }),
                      onTap: (hit) => setState(() => _selectedHit = hit == null ? null : _withOrbit(hit)),
                    ),
                  ),
                ),
              ),
            ),

            // Top-left sky coordinates telemetry
            Positioned(
              top: 10,
              left: 10,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (_viewportSize.width - 20.0).clamp(160.0, 9999.0),
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    _hop != null
                        ? '${l10nOf(context).toolPlanWindingTo(_caseCharts[_hop!.targetIndex].label)} • ${formatChartMoment(_jdUt, lat: _lat, lon: _lon, hasLocation: _lat != null)}'
                        : _mode == PlanetariumMode.nightSky
                        ? (scene.hasObserver
                            ? 'Az ${_camera.azimuthDeg.toStringAsFixed(0)}° • Alt ${_camera.altitudeDeg.toStringAsFixed(0)}° • LST ${scene.lstDeg.toStringAsFixed(1)}° • ${scene.horizonScenery.archetypeLabel}${_options.translucentGround ? ' • ${l10nOf(context).toolPlanTranslucentGround}' : ''}'
                            : l10nOf(context).toolPlanRaDecDome)
                        : '${l10nOf(context).toolPlanOrreryPitch(_camera.orreryPitchDeg.toStringAsFixed(0))} • ${_camera.logDistanceScale ? l10nOf(context).toolPlanLogAu : l10nOf(context).toolPlanLinearAu}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),

            if (_loading)
              Positioned(
                top: 10,
                right: 12,
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(AppTheme.secondary)),
                ),
              ),

            // Bottom-left quick camera presets
            Positioned(
              bottom: 10,
              left: 10,
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: _mode == PlanetariumMode.nightSky
                    ? [
                        _camBtn('N', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 0, altitudeDeg: _framingAltitude))),
                        _camBtn('E', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 90, altitudeDeg: _framingAltitude))),
                        _camBtn('S', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 180, altitudeDeg: _framingAltitude))),
                        _camBtn('W', () => setState(() => _camera = _camera.copyWith(azimuthDeg: 270, altitudeDeg: _framingAltitude))),
                        _camBtn(l10nOf(context).toolPlanZenith, () => setState(() => _camera = _camera.copyWith(altitudeDeg: 88))),
                      ]
                    : [
                        _camBtn(l10nOf(context).toolPlanTop, () => setState(() => _camera = _camera.copyWith(orreryPitchDeg: 89))),
                        _camBtn(l10nOf(context).toolPlanOblique, () => setState(() => _camera = _camera.copyWith(orreryPitchDeg: 28, orreryYawDeg: -35))),
                        _camBtn(l10nOf(context).toolPlanEdge, () => setState(() => _camera = _camera.copyWith(orreryPitchDeg: 4))),
                        _camBtn(
                          _camera.logDistanceScale ? l10nOf(context).toolPlanLogAu : l10nOf(context).toolPlanLinearAu,
                          () => setState(() => _camera = _camera.copyWith(
                              logDistanceScale: !_camera.logDistanceScale)),
                        ),
                      ],
              ),
            ),

            // Hover Tooltip
            if (_hoveredHit != null && _hoverPos != null)
              Positioned(
                left: (_hoverPos!.dx + 14)
                    .clamp(8.0, (_viewportSize.width - 230).clamp(8.0, 9999.0)),
                top: (_hoverPos!.dy - 54)
                    .clamp(8.0, (_viewportSize.height - 95).clamp(8.0, 9999.0)),
                child: IgnorePointer(
                  child: Container(
                    width: 220,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.surface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.6)),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _hoveredHit!.name,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _hoveredHit!.subtitle,
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          l10nOf(context).toolPlanClickToInspect,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Pinned Inspector Card
            if (_selectedHit != null)
              Positioned(
                top: 10,
                right: 10,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth:
                        (_viewportSize.width - 20.0).clamp(180.0, 270.0),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.primary.withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _selectedHit!.name,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: l10nOf(context).toolPlanClearSelection,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: Icon(PIcons.close_rounded,
                                size: 17, color: AppTheme.textMuted),
                            onPressed: () =>
                                setState(() => _selectedHit = null),
                          ),
                        ],
                      ),
                      Text(
                        _selectedHit!.subtitle,
                        style: TextStyle(
                            color: AppTheme.secondary, fontSize: 11),
                      ),
                      const SizedBox(height: 6),
                      ..._selectedHit!.detailLines.map(
                        (l) => Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            l,
                            style: TextStyle(
                                color: AppTheme.text, fontSize: 11),
                          ),
                        ),
                      ),
                      if (_selectedHit!.kbSlug.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          _selectedHit!.kbSlug,
                          style: TextStyle(
                            color: AppTheme.primaryText,
                            fontSize: 10,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ],
                  ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _camBtn(String label, VoidCallback onTap) {
    return Material(
      color: AppTheme.surface.withValues(alpha: 0.86),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AppTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ButtonInkWell(
        onTap: () {
          _stopMomentum();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControlDock() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_caseCharts.length > 1)
                  _iconBtn(
                    key: const Key('planetarium_prev_chart_btn'),
                    icon: PIcons.fast_rewind_rounded,
                    tooltip: _caseIndex > 0
                        ? l10nOf(context).toolPlanWindBackTo(_caseCharts[_caseIndex - 1].label)
                        : l10nOf(context).toolPlanNoEarlierChartInThisCase,
                    onTap: _caseIndex > 0 && (_hop == null || _hop!.targetIndex < _caseIndex)
                        ? () => _hopTo(_caseIndex - 1)
                        : null,
                    active: _hop != null && _hop!.targetIndex < _caseIndex,
                  ),
                _timeBtn('-1d', () => _stepTime(-1.0)),
                _timeBtn('-1h', () => _stepTime(-1.0 / 24.0)),
                if (_mode != PlanetariumMode.solarSystem)
                  _iconBtn(
                    key: const Key('planetarium_wind_back_btn'),
                    icon: _windDir < 0 ? PIcons.pause_rounded : PIcons.replay_rounded,
                    tooltip: l10nOf(context).toolPlanWindTheSkyBackward,
                    onTap: _hop == null ? () => _wind(-1) : null,
                    active: _windDir < 0,
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ElevatedButton.icon(
                    key: const Key('planetarium_wind_fwd_btn'),
                    onPressed: _hop == null ? _togglePlayback : null,
                    icon: Icon(
                      (_mode == PlanetariumMode.solarSystem ? _playing : _windDir > 0)
                          ? PIcons.pause_rounded
                          : PIcons.play_arrow_rounded,
                      size: 16,
                    ),
                    label: Text(
                        (_mode == PlanetariumMode.solarSystem ? _playing : _windDir > 0)
                            ? l10nOf(context).toolPlanPause
                            : (_mode == PlanetariumMode.solarSystem ? l10nOf(context).toolPlanAnimate : l10nOf(context).toolPlanWind)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: AppTheme.onPrimary,
                      visualDensity: AppDensity.compact,
                    ),
                  ),
                ),
                if (_mode != PlanetariumMode.solarSystem)
                  _timeBtn(
                    _windRateLabel(_windRatesHoursPerSec[_windRateIdx]),
                    () => setState(() => _windRateIdx =
                        (_windRateIdx + 1) % _windRatesHoursPerSec.length),
                  ),
                _timeBtn('+1h', () => _stepTime(1.0 / 24.0)),
                _timeBtn('+1d', () => _stepTime(1.0)),
                _timeBtn('+30d', () => _stepTime(30.0)),
                _timeBtn(l10nOf(context).toolPlanNow, () => _jumpTo(nowUtcJd())),
                _timeBtn(l10nOf(context).toolPlanChartTime, () => _jumpTo(_natalJd)),
                if (_caseCharts.length > 1)
                  _iconBtn(
                    key: const Key('planetarium_next_chart_btn'),
                    icon: PIcons.fast_forward_rounded,
                    tooltip: _caseIndex < _caseCharts.length - 1
                        ? l10nOf(context).toolPlanWindForwardTo(_caseCharts[_caseIndex + 1].label)
                        : l10nOf(context).toolPlanNoLaterChartInThisCase,
                    onTap: _caseIndex < _caseCharts.length - 1 &&
                            (_hop == null || _hop!.targetIndex > _caseIndex)
                        ? () => _hopTo(_caseIndex + 1)
                        : null,
                    active: _hop != null && _hop!.targetIndex > _caseIndex,
                  ),
              ],
            ),
          ),
          if (_mode != PlanetariumMode.solarSystem && _hop == null)
            _buildWindingScrubber(),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _mode == PlanetariumMode.nightSky ||
                      _mode == PlanetariumMode.arSky
                  ? [
                      _layerChip(
                        l10nOf(context).toolPlanTranslucentGround,
                        _options.translucentGround,
                        (v) => _options = _options.copyWith(translucentGround: v),
                        chipKey: const Key('planetarium_translucent_ground_chip'),
                        onChangedAnnounce: (v) => announceForAccessibility(
                          context,
                          v
                              ? l10nOf(context).toolPlanTranslucentGroundEnabledBelowHorizonPlanetsA
                              : l10nOf(context).toolPlanOpaqueDarkSkyHorizonRestored,
                        ),
                      ),
                      _layerChip(l10nOf(context).toolPlanConstellations, _options.showConstellations,
                          (v) => _options = _options.copyWith(showConstellations: v)),
                      _layerChip(l10nOf(context).toolPlanStarLabels, _options.showStarLabels,
                          (v) => _options = _options.copyWith(showStarLabels: v)),
                      _layerChip(l10nOf(context).toolPlanEcliptic, _options.showEcliptic,
                          (v) => _options = _options.copyWith(showEcliptic: v)),
                      _layerChip(l10nOf(context).toolPlanEquator, _options.showEquator,
                          (v) => _options = _options.copyWith(showEquator: v)),
                      _layerChip(l10nOf(context).toolPlanHorizon, _options.showHorizon,
                          (v) => _options = _options.copyWith(showHorizon: v)),
                      _layerChip(l10nOf(context).toolPlanHouses, _options.showHouses,
                          (v) => _options = _options.copyWith(showHouses: v)),
                      _layerChip(l10nOf(context).toolPlanDarkSky, _options.darkSky,
                          (v) => _options = _options.copyWith(darkSky: v)),
                      _layerChip(l10nOf(context).toolPlanAnglesVertex, _options.showAngles,
                          (v) => _options = _options.copyWith(showAngles: v),
                          chipKey: const Key('planetarium_angles_chip')),
                      _layerChip(l10nOf(context).toolPlanLots, _options.showLots,
                          (v) => _options = _options.copyWith(showLots: v),
                          chipKey: const Key('planetarium_lots_chip')),
                      _layerChip(l10nOf(context).toolPlanAtlasFigures, _options.showConstellationFigures,
                          (v) => _options = _options.copyWith(showConstellationFigures: v),
                          chipKey: const Key('planetarium_atlas_figures_chip')),
                      _layerChip(l10nOf(context).toolPlanSignFigures, _options.showSignPictograms,
                          (v) => _options = _options.copyWith(showSignPictograms: v),
                          chipKey: const Key('planetarium_sign_pictograms_chip')),
                      _layerChip(l10nOf(context).toolPlanNakshatras, _options.showNakshatraPictograms,
                          (v) => _options = _options.copyWith(showNakshatraPictograms: v),
                          chipKey: const Key('planetarium_nakshatra_pictograms_chip')),
                      if (_overlay != null)
                        _layerChip(
                          l10nOf(context).toolPlanSuperimpose(_overlay!.label),
                          _options.showChartOverlay,
                          (v) => _options = _options.copyWith(showChartOverlay: v),
                          chipKey: const Key('planetarium_chart_overlay_chip'),
                        ),
                    ]
                  : [
                      _layerChip(l10nOf(context).toolPlanOrbits, _options.showOrbits,
                          (v) => _options = _options.copyWith(showOrbits: v)),
                      _layerChip(l10nOf(context).toolPlanZodiacSightline, _options.showSightline,
                          (v) => _options = _options.copyWith(showSightline: v)),
                    ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  static String _windRateLabel(double hoursPerSec) {
    if (hoursPerSec < 1) return '${(hoursPerSec * 60).round()} min/s';
    if (hoursPerSec < 24) return '${hoursPerSec.round()} h/s';
    final d = hoursPerSec / 24.0;
    return '${d < 10 ? d.toStringAsFixed(1) : d.round()} d/s';
  }

  void _setWindow(double halfDays) {
    _stopWinding();
    setState(() {
      _windowHalfDays = halfDays;
      _sessionWindowHalfDays = halfDays;
      _anchorJd = _jdUt;
    });
  }

  /// Scrubs within the one-day winding window centred on the anchor moment.
  Widget _buildWindingScrubber() {
    final lo = _anchorJd - _windowHalfDays, hi = _anchorJd + _windowHalfDays;
    final offsetH = (_jdUt - _anchorJd) * 24.0;
    final sign = offsetH >= 0 ? '+' : '−';
    final h = offsetH.abs();
    final label = h >= 48
        ? '$sign${(h / 24).toStringAsFixed(h >= 240 ? 0 : 1)}d'
        : '$sign${h.floor()}h ${((h - h.floor()) * 60).round().toString().padLeft(2, '0')}m';
    return Row(
      children: [
        PopupMenuButton<double>(
          key: const Key('planetarium_window_picker'),
          tooltip: l10nOf(context).toolPlanScrubWindow,
          initialValue: _windowHalfDays,
          onSelected: _setWindow,
          itemBuilder: (_) => [
            for (final o in _windowOptions)
              PopupMenuItem(value: o.$1, child: Text('± ${o.$2}')),
          ],
          child: Semantics(
            button: true,
            child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('±$_windowLabel',
                    style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
                Icon(PIcons.expand_more_rounded,
                    size: 14, color: AppTheme.textMuted),
              ],
            ),
          ),
          ),
        ),
        Expanded(
          child: Slider.adaptive(
            key: const Key('planetarium_wind_scrubber'),
            value: _jdUt.clamp(lo, hi),
            min: lo,
            max: hi,
            label: label,
            semanticFormatterCallback: (_) => l10nOf(context).toolPlanFromCentre(label),
            onChanged: (v) {
              _stopWinding();
              setState(() => _showAt(v));
            },
          ),
        ),
        const SizedBox(width: 8),
        Text(label,
            style: TextStyle(
                color: AppTheme.secondary, fontSize: 11, fontFamily: 'monospace')),
      ],
    );
  }

  Widget _iconBtn({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: IconButton.outlined(
        key: key,
        tooltip: tooltip,
        onPressed: onTap,
        isSelected: active,
        visualDensity: AppDensity.compact,
        icon: Icon(icon, size: 18),
      ),
    );
  }

  Future<void> _showCaseChartsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                l10nOf(context).toolPlanChartsHeading,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
            for (var i = 0; i < _caseCharts.length; i++)
              ListTile(
                selected: i == _caseIndex,
                leading: Icon(
                  i == _caseIndex ? PIcons.visibility_rounded : PIcons.public_rounded,
                  color: i == _caseIndex ? AppTheme.secondary : AppTheme.textMuted,
                ),
                title: Text(_caseCharts[i].label,
                    style: TextStyle(color: AppTheme.text, fontSize: 13)),
                subtitle: Text(
                  '${formatChartMoment(_caseCharts[i].jdUt, lat: _caseCharts[i].lat, lon: _caseCharts[i].lon, hasLocation: _caseCharts[i].lat != null)}${_caseCharts[i].locationName != null ? ' • ${_caseCharts[i].locationName}' : ''}',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                trailing: IconButton(
                  tooltip: l10nOf(context).toolPlanSuperimposeThisChartOnTheSky,
                  isSelected: i == _overlayIndex && _options.showChartOverlay,
                  icon: const Icon(PIcons.layers_outlined),
                  selectedIcon: Icon(PIcons.layers_rounded, color: AppTheme.success),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _setOverlay(i);
                  },
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _hopTo(i);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _timeBtn(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.text,
          side: BorderSide(color: AppTheme.border),
          visualDensity: AppDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    );
  }

  Widget _layerChip(
    String label,
    bool active,
    PlanetariumDisplayOptions Function(bool) updater, {
    Key? chipKey,
    ValueChanged<bool>? onChangedAnnounce,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        key: chipKey,
        label: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : AppTheme.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        selected: active,
        selectedColor: AppTheme.primary.withValues(alpha: 0.8),
        backgroundColor: AppTheme.surfaceHighlight,
        side: BorderSide(color: active ? AppTheme.primary : AppTheme.border),
        onSelected: (v) {
          setState(() => _options = updater(v));
          onChangedAnnounce?.call(v);
        },
      ),
    );
  }
}
