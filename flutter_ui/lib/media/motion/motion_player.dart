import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../ffi_bridge.dart';
import '../production_models.dart';
import 'tooltip_text.dart';

/// Chart at a moment: FullChartAnalysis JSON (planets, aspects, lots, cusps).
typedef ChartAt =
    Map<String, dynamic>? Function(
      double jdUt,
      double lat,
      double lon,
      String hsys,
    );

Map<String, dynamic>? bridgeChartAt(
  double jdUt,
  double lat,
  double lon,
  String hsys,
) {
  if (!ParabolaBridge.isAvailable) return null;
  try {
    return ParabolaBridge().getChartAnalysis(
      jdUt: jdUt,
      lat: lat,
      lon: lon,
      hsys: hsys,
    );
  } catch (_) {
    return null;
  }
}

/// A compiled MediaProductionSpec (camelCase JSON from `compileMotionScript`).
class MotionSpec {
  final Map<String, dynamic> raw;
  final String title;
  final int width;
  final int height;
  final int fpsNum;
  final int fpsDen;
  final double durationSec;
  final double jdStartUt;
  final double jdSpanDays;
  final double lat;
  final double lon;
  final String hsys;
  final MediaSceneKind scene;
  final MediaThemePreset theme;
  final bool transparentBackground;
  final bool scriptDriven;
  final List<MediaOverlaySpec> overlays;
  final List<(double, double)> timeWarp;

  MotionSpec._(this.raw, this.title)
    : width = (raw['width'] as num?)?.toInt() ?? 1280,
      height = (raw['height'] as num?)?.toInt() ?? 720,
      fpsNum = ((raw['fps'] as Map?)?['num'] as num?)?.toInt() ?? 30,
      fpsDen = ((raw['fps'] as Map?)?['den'] as num?)?.toInt() ?? 1,
      durationSec = ((raw['durationSec'] as num?)?.toDouble() ?? 2.0).clamp(
        0.1,
        3600.0,
      ),
      jdStartUt = (raw['jdStartUt'] as num?)?.toDouble() ?? 2451545.0,
      jdSpanDays = (raw['jdSpanDays'] as num?)?.toDouble() ?? 0.0,
      lat = (raw['lat'] as num?)?.toDouble() ?? 51.4779,
      lon = (raw['lon'] as num?)?.toDouble() ?? -0.0015,
      hsys = (raw['hsys'] as String?) ?? 'W',
      scene = MediaSceneKind.fromWire(raw['scene']?.toString()),
      theme = MediaThemePreset.fromWire(raw['theme']?.toString()),
      transparentBackground = raw['transparentBackground'] == true,
      scriptDriven = raw['scriptDriven'] == true,
      overlays = [
        for (final o in (raw['overlays'] as List?) ?? const [])
          if (o is Map) MediaOverlaySpec.fromJson(o.cast<String, dynamic>()),
      ],
      timeWarp = [
        for (final p in (raw['timeWarp'] as List?) ?? const [])
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
            ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ];

  factory MotionSpec.fromJson(Map<String, dynamic> spec, {String title = ''}) =>
      MotionSpec._(spec, title);

  double get fps => fpsDen == 0 ? 30.0 : fpsNum / fpsDen;

  /// Sky progress 0..1 at [t]: piecewise-linear over [timeWarp]. Without a
  /// warp a script holds the start sky; a legacy spec sweeps linearly.
  double warp(double t) {
    final w = timeWarp;
    if (w.isEmpty) {
      return scriptDriven ? 0.0 : (t / durationSec).clamp(0.0, 1.0);
    }
    if (t <= w.first.$1) return w.first.$2;
    for (var i = 1; i < w.length; i++) {
      final (t1, p1) = w[i];
      if (t <= t1) {
        final (t0, p0) = w[i - 1];
        return t1 - t0 < 1e-9 ? p1 : p0 + (p1 - p0) * (t - t0) / (t1 - t0);
      }
    }
    return w.last.$2;
  }

  double jdAt(double t) => jdStartUt + jdSpanDays * warp(t);
}

/// Builds the same MediaFrameCommand the Rust exporter would send for time t,
/// computing the chart in-process. Charts are cached per JD, so a still sky
/// computes once; a time-lapse computes per frame (throttled while playing).
class MotionFrameBuilder {
  final MotionSpec spec;
  final ChartAt chartAt;
  final Map<int, Map<String, dynamic>> _cache = {};
  Map<String, dynamic>? _last;
  final Stopwatch _sinceCompute = Stopwatch();
  int _lastCostUs = 0;

  MotionFrameBuilder(this.spec, {this.chartAt = bridgeChartAt});

  Map<String, dynamic>? chartFor(double jd, {bool live = false}) {
    final key = (jd * 1e6).round();
    final hit = _cache[key];
    if (hit != null) return _last = hit;
    // Adaptive throttle: while playing, spend at most ~half the wall time on
    // chart computation; in between, reuse the last chart.
    if (live &&
        _last != null &&
        _sinceCompute.isRunning &&
        _sinceCompute.elapsedMicroseconds < _lastCostUs * 2) {
      return _last;
    }
    final sw = Stopwatch()..start();
    final chart = chartAt(jd, spec.lat, spec.lon, spec.hsys);
    _lastCostUs = sw.elapsedMicroseconds;
    _sinceCompute
      ..reset()
      ..start();
    if (chart == null) return _last;
    if (_cache.length > 512) _cache.clear();
    _cache[key] = chart;
    return _last = chart;
  }

  static List<Map<String, dynamic>> _maps(Object? v) => [
    for (final e in (v as List?) ?? const [])
      if (e is Map) e.cast<String, dynamic>(),
  ];

  static List<double> _doubles(Object? v) => [
    for (final e in (v as List?) ?? const [])
      if (e is num) e.toDouble(),
  ];

  MediaSceneStaticData staticData() {
    final chart = chartFor(spec.jdStartUt);
    return MediaSceneStaticData(
      title: spec.title.isEmpty ? 'PARABOLA' : spec.title,
      lat: spec.lat,
      lon: spec.lon,
      natalCusps: _doubles(chart?['cusps']),
      natalPlanets: _maps(chart?['planets']),
    );
  }

  MediaFrameCommand frameAt(double t, {bool live = false}) {
    final jd = spec.jdAt(t);
    final chart = chartFor(jd, live: live);
    return MediaFrameCommand(
      frameIndex: (t * spec.fps).floor(),
      timestampUs: (t * 1e6).round(),
      fpsNum: spec.fpsNum,
      fpsDen: spec.fpsDen,
      width: spec.width,
      height: spec.height,
      sceneKind: spec.scene,
      themePreset: spec.theme,
      transparentBackground: spec.transparentBackground,
      jdUt: jd,
      planets: _maps(chart?['planets']),
      aspects: _maps(chart?['aspects']),
      lots: _maps(chart?['lots']),
      cusps: _doubles(chart?['cusps']),
      overlays: spec.overlays,
    );
  }
}

/// What a screen reader should say when [ov] appears in [frame].
String spokenOverlay(MediaOverlaySpec ov, MediaFrameCommand frame) {
  if (ov.kind == OverlayKind.tooltip) {
    return resolveTooltipText(
      ov,
      planets: frame.planets,
      aspects: frame.aspects,
    ).spoken;
  }
  return [ov.text, ov.subtitle].where((s) => s.trim().isNotEmpty).join(', ');
}

/// In-app transport for a compiled motion script, ticking with the display.
class MotionPlayer extends ChangeNotifier {
  late final Ticker _ticker;
  MotionFrameBuilder? _builder;
  final ValueNotifier<MediaFrameCommand> frame = ValueNotifier(
    const MediaFrameCommand(),
  );
  final ValueNotifier<MediaSceneStaticData> staticData = ValueNotifier(
    const MediaSceneStaticData(),
  );

  /// Called with the spoken text of each overlay as it pops during playback.
  void Function(String spoken)? onOverlayShown;

  double _position = 0;
  double _tickOrigin = 0;
  bool loop = false;
  final Set<int> _shown = {};

  MotionPlayer({required TickerProvider vsync, this.onOverlayShown}) {
    _ticker = vsync.createTicker(_onTick);
  }

  MotionFrameBuilder? get builder => _builder;
  MotionSpec? get spec => _builder?.spec;
  double get position => _position;
  double get duration => _builder?.spec.durationSec ?? 0;
  bool get playing => _ticker.isActive;

  void load(MotionFrameBuilder builder) {
    _ticker.stop();
    _builder = builder;
    staticData.value = builder.staticData();
    seek(0);
  }

  void play() {
    if (_builder == null) return;
    if (_position >= duration - 1e-3) _position = 0;
    _tickOrigin = _position;
    // From the top, overlays at t=0 (a title) still get announced.
    _position == 0 ? _shown.clear() : _syncShown();
    _ticker
      ..stop()
      ..start();
    notifyListeners();
  }

  void pause() {
    _ticker.stop();
    notifyListeners();
  }

  void toggle() => playing ? pause() : play();

  void seek(double t) {
    final b = _builder;
    if (b == null) return;
    _position = t.clamp(0.0, duration);
    frame.value = b.frameAt(_position);
    _syncShown();
    if (playing) {
      _tickOrigin = _position;
      _ticker
        ..stop()
        ..start();
    }
    notifyListeners();
  }

  /// Marks overlays already on screen at the current time as announced, so
  /// seeking into the middle of one doesn't read it out.
  void _syncShown() {
    _shown
      ..clear()
      ..addAll(_activeAt(_position));
  }

  Iterable<int> _activeAt(double t) sync* {
    final ovs = _builder?.spec.overlays ?? const [];
    for (var i = 0; i < ovs.length; i++) {
      if (t >= ovs[i].startSec && t <= ovs[i].endSec) yield i;
    }
  }

  void _onTick(Duration elapsed) {
    final b = _builder;
    if (b == null) return;
    var t = _tickOrigin + elapsed.inMicroseconds / 1e6;
    if (t >= duration) {
      if (loop) {
        t %= duration;
        if (t < _position) _shown.clear();
      } else {
        t = duration;
        _ticker.stop();
      }
    }
    _position = t;
    final f = b.frameAt(t, live: true);
    frame.value = f;
    final active = _activeAt(t).toSet();
    _shown.retainAll(active);
    for (final i in active.difference(_shown)) {
      _shown.add(i);
      final spoken = spokenOverlay(b.spec.overlays[i], f);
      if (spoken.isNotEmpty) onOverlayShown?.call(spoken);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    frame.dispose();
    staticData.dispose();
    super.dispose();
  }
}
