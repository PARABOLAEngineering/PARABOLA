import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;

import '../utils/civil_time.dart';
import '../ffi_bridge.dart';
import 'timeline_models.dart';

/// Reusable controller driving YouTube-style timeline scrubbing, auto-generated
/// epoch/return timelines, chapter navigation, zoom stack, and playback over any
/// span supported by DE441 (`-13,199 BCE .. +17,191 CE`).
class TimelineController extends ChangeNotifier {
  final ValueChanged<double>? onJdChanged;

  TimelineSpecModel _spec;
  TimelineManifestModel? _manifest;
  TimelineFrameModel? _currentFrame;
  final List<TimelineSpecModel> _zoomStack = [];

  double _currentJd;
  double? _hoverProgress;
  bool _isScrubbing = false;
  bool _isLoadingManifest = false;
  String? _errorMessage;

  bool _isPlaying = false;
  double _playbackSpeed = 1.0; // 0.5x | 1.0x | 2.0x | 5.0x | 10.0x
  Timer? _playTimer;

  static const List<double> _speedCycle = [0.5, 1.0, 2.0, 5.0, 10.0];

  TimelineController({
    TimelineSpecModel? initialSpec,
    double? initialJd,
    this.onJdChanged,
  })  : _spec = initialSpec ??
            TimelineSpecModel(
              title: '1-Year Sky Timeline',
              jdStartUt: (initialJd ?? nowUtcJd()) - 182.625,
              jdEndUt: (initialJd ?? nowUtcJd()) + 182.625,
              hasLocation: true,
              lat: 51.4779,
              lon: -0.0015,
              locationName: 'Greenwich, UK',
            ),
        _currentJd = initialJd ?? nowUtcJd();

  TimelineSpecModel get spec => _manifest?.spec ?? _spec;
  TimelineManifestModel? get manifest => _manifest;
  TimelineFrameModel? get currentFrame => _currentFrame;
  double get currentJd => _currentJd;
  bool get isScrubbing => _isScrubbing;
  double? get hoverProgress => _hoverProgress;
  bool get isLoadingManifest => _isLoadingManifest;
  String? get errorMessage => _errorMessage;
  bool get isPlaying => _isPlaying;
  double get playbackSpeed => _playbackSpeed;
  bool get canZoomOut => _zoomStack.isNotEmpty;

  double get progress {
    final s = spec;
    return ((_currentJd - s.jdStartUt) / s.spanDays).clamp(0.0, 1.0);
  }

  List<TimelineChapterModel> get chapters => _manifest?.chapters ?? const [];
  List<TimelineKeyframeModel> get keyframes => _manifest?.keyframes ?? const [];

  bool get isPersonalTransitContext =>
      (_manifest?.activityMode == 'transits') ||
      spec.activityMode == 'transits' ||
      spec.referenceCharts.isNotEmpty ||
      spec.referenceJdUt != null;

  List<TimelineChapterModel> get importantTransitChapters {
    if (!isPersonalTransitContext) return const [];
    return chapters
        .where(
          (c) =>
              c.category == 'peak' ||
              c.category == 'return' ||
              c.category == 'custom',
        )
        .toList();
  }

  List<TimelineActivityTrackModel> get availableActivityTracks =>
      _manifest?.activityTracks ?? const [];

  List<TimelineActivityTrackModel> activeActivityTracks(List<String> enabledIds) {
    final tracks = availableActivityTracks;
    if (tracks.isEmpty) return const [];
    final allowed = enabledIds.map((e) => e.trim().toLowerCase()).toSet();
    return tracks.where((t) => allowed.contains(t.id.toLowerCase())).toList();
  }

  List<TimelineChapterModel> importantChaptersForLenses(List<String> enabledIds) {
    if (!isPersonalTransitContext) return const [];
    final tracks = availableActivityTracks;
    if (tracks.isEmpty) {
      return enabledIds.contains('transits')
          ? importantTransitChapters
          : const [];
    }
    final active = activeActivityTracks(enabledIds);
    final merged = <TimelineChapterModel>[];
    for (final t in active) {
      merged.addAll(t.chapters);
    }
    merged.sort((a, b) => a.jdUt.compareTo(b.jdUt));
    return merged;
  }

  TimelineKeyframeModel? keyframeForProgress(double p) {
    final kfs = keyframes;
    if (kfs.isEmpty) return null;
    final idx = (p.clamp(0.0, 1.0) * (kfs.length - 1)).round().clamp(0, kfs.length - 1);
    return kfs[idx];
  }

  TimelineChapterModel? activeChapterForProgress(double p) =>
      activeChapterForProgressAndLenses(p, const ['transits']);

  TimelineChapterModel? activeChapterForProgressAndLenses(
    double p,
    List<String> enabledIds,
  ) {
    final transits = importantChaptersForLenses(enabledIds);
    if (transits.isEmpty) return null;
    TimelineChapterModel? best;
    var bestDist = 0.036;
    for (final c in transits) {
      final d = (c.progress - p).abs();
      if (d <= bestDist) {
        bestDist = d;
        best = c;
      }
    }
    return best;
  }

  List<({TimelineActivityTrackModel track, String label, double score})>
      activeLensReadoutsAtProgress(double p, List<String> enabledIds) {
    final active = activeActivityTracks(enabledIds);
    if (active.isEmpty) return const [];
    final clampedP = p.clamp(0.0, 1.0);
    final out = <({TimelineActivityTrackModel track, String label, double score})>[];
    for (final track in active) {
      if (track.scores.isEmpty) continue;
      final idx = (clampedP * (track.scores.length - 1))
          .round()
          .clamp(0, track.scores.length - 1);
      final score = track.scores[idx];
      final rawLabel = idx < track.labels.length ? track.labels[idx] : null;
      final lbl = (rawLabel != null && rawLabel.trim().isNotEmpty)
          ? rawLabel
          : '${track.symbol} ${track.shortLabel}';
      out.add((track: track, label: lbl, score: score));
    }
    return out;
  }

  String previewDisplayAtProgress(double p) {
    final s = spec;
    final jd = s.jdStartUt + s.spanDays * p.clamp(0.0, 1.0);
    return displayAt(jd);
  }

  /// A moment on this timeline for people: local civil time at the
  /// timeline's place (the device's when it has none).
  String displayAt(double jd) => formatChartMoment(jd,
      lat: spec.lat, lon: spec.lon, hasLocation: spec.hasLocation);

  /// The same moment split into year / date / clock, so a scrubber can make
  /// the year the thing you see first.
  CivilMomentParts momentPartsAt(double jd, {BuildContext? context}) =>
      chartMomentParts(
        jd,
        lat: spec.lat,
        lon: spec.lon,
        hasLocation: spec.hasLocation,
        context: context,
      );

  CivilMomentParts previewMomentPartsAtProgress(double p, {BuildContext? context}) {
    final s = spec;
    final jd = s.jdStartUt + s.spanDays * p.clamp(0.0, 1.0);
    return momentPartsAt(jd, context: context);
  }

  void loadSpec(
    TimelineSpecModel nextSpec, {
    double? initialJd,
    bool pushZoom = false,
  }) {
    stopPlayback(notify: false);
    if (pushZoom) {
      _zoomStack.add(_spec);
    } else {
      _zoomStack.clear();
    }
    _spec = nextSpec;
    // A stale manifest describes a different span/title. Serving it through
    // `spec` would make the dock claim a window it is not showing (the header
    // reverted to the old title when the FFI build returned null).
    _manifest = null;
    _isLoadingManifest = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final raw = ParabolaBridge().buildTimelineManifest(nextSpec.toWire());
      if (raw != null) {
        _manifest = TimelineManifestModel.fromWire(raw);
        _spec = _manifest!.spec;
      }

      final targetJd = (initialJd ?? _currentJd)
          .clamp(spec.jdStartUt, spec.jdEndUt);
      _currentJd = targetJd;
      _evaluateAtCurrentJd();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoadingManifest = false;
      notifyListeners();
    }
  }

  void loadAuto(Map<String, dynamic> request) {
    stopPlayback(notify: false);
    _zoomStack.clear();
    _manifest = null;
    _isLoadingManifest = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final raw = ParabolaBridge().generateAutoTimeline(request);
      if (raw != null) {
        _manifest = TimelineManifestModel.fromWire(raw);
        _spec = _manifest!.spec;
        _currentJd =
            ((request['centerJdUt'] as num?)?.toDouble() ?? _spec.jdStartUt)
                .clamp(_spec.jdStartUt, _spec.jdEndUt);
        _evaluateAtCurrentJd();
      }
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoadingManifest = false;
      notifyListeners();
    }
  }

  void beginScrub() {
    stopPlayback(notify: false);
    _isScrubbing = true;
    notifyListeners();
  }

  void scrubToProgress(double p) {
    final norm = p.clamp(0.0, 1.0);
    final s = spec;
    _currentJd = s.jdStartUt + s.spanDays * norm;
    _hoverProgress = norm;
    _evaluateAtCurrentJd();
    onJdChanged?.call(_currentJd);
    notifyListeners();
  }

  void endScrub() {
    _isScrubbing = false;
    _hoverProgress = null;
    notifyListeners();
  }

  void setHoverProgress(double? p) {
    final next = p?.clamp(0.0, 1.0);
    if (_hoverProgress == next) return;
    _hoverProgress = next;
    notifyListeners();
  }

  void seekJd(double jd) {
    final s = spec;
    _currentJd = jd.clamp(s.jdStartUt, s.jdEndUt);
    _evaluateAtCurrentJd();
    onJdChanged?.call(_currentJd);
    notifyListeners();
  }

  void stepByFraction(double delta) {
    final nextP = (progress + delta).clamp(0.0, 1.0);
    scrubToProgress(nextP);
    _hoverProgress = null;
    notifyListeners();
  }

  void jumpToChapter(TimelineChapterModel chapter) {
    stopPlayback(notify: false);
    seekJd(chapter.jdUt);
  }

  TimelineChapterModel? jumpToNextChapter({List<String>? enabledLenses}) {
    final transits = enabledLenses != null
        ? importantChaptersForLenses(enabledLenses)
        : importantTransitChapters;
    if (transits.isNotEmpty) {
      final next =
          transits.where((c) => c.jdUt > _currentJd + 1e-4).firstOrNull ??
              transits.first;
      jumpToChapter(next);
      return next;
    }
    final peaks = keyframes.where((k) => k.isActivityPeak).toList();
    if (peaks.isNotEmpty) {
      final nextPeak =
          peaks.where((k) => k.jdUt > _currentJd + 1e-4).firstOrNull ??
              peaks.first;
      stopPlayback(notify: false);
      seekJd(nextPeak.jdUt);
      return null;
    }
    stepByFraction(0.05);
    return null;
  }

  TimelineChapterModel? jumpToPreviousChapter({List<String>? enabledLenses}) {
    final transits = enabledLenses != null
        ? importantChaptersForLenses(enabledLenses)
        : importantTransitChapters;
    if (transits.isNotEmpty) {
      final prev = transits.lastWhere(
        (c) => c.jdUt < _currentJd - 1e-4,
        orElse: () => transits.last,
      );
      jumpToChapter(prev);
      return prev;
    }
    final peaks = keyframes.where((k) => k.isActivityPeak).toList();
    if (peaks.isNotEmpty) {
      final prevPeak = peaks.lastWhere(
        (k) => k.jdUt < _currentJd - 1e-4,
        orElse: () => peaks.last,
      );
      stopPlayback(notify: false);
      seekJd(prevPeak.jdUt);
      return null;
    }
    stepByFraction(-0.05);
    return null;
  }

  void zoomInAroundCurrent({double factor = 0.2}) {
    final s = spec;
    final halfSpan = math.max(1.0 / 24.0, (s.spanDays * factor) * 0.5);
    final nextStart = _currentJd - halfSpan;
    final nextEnd = _currentJd + halfSpan;
    loadSpec(
      s.copyWith(
        title: '${s.title ?? 'Timeline'} (Zoomed)',
        jdStartUt: nextStart,
        jdEndUt: nextEnd,
      ),
      initialJd: _currentJd,
      pushZoom: true,
    );
  }

  void zoomOut() {
    if (_zoomStack.isEmpty) return;
    final prev = _zoomStack.removeLast();
    stopPlayback(notify: false);
    _spec = prev;
    _manifest = null;
    _isLoadingManifest = true;
    notifyListeners();
    try {
      final raw = ParabolaBridge().buildTimelineManifest(prev.toWire());
      if (raw != null) _manifest = TimelineManifestModel.fromWire(raw);
      _currentJd = _currentJd.clamp(prev.jdStartUt, prev.jdEndUt);
      _evaluateAtCurrentJd();
    } finally {
      _isLoadingManifest = false;
      notifyListeners();
    }
  }

  void cyclePlaybackSpeed() {
    final idx = _speedCycle.indexOf(_playbackSpeed);
    _playbackSpeed = _speedCycle[(idx + 1) % _speedCycle.length];
    notifyListeners();
  }

  void togglePlayPause() {
    if (_isPlaying) {
      stopPlayback();
      return;
    }
    _isPlaying = true;
    notifyListeners();
    _playTimer?.cancel();
    _playTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!_isPlaying) return;
      var nextP = progress + (0.004 * _playbackSpeed);
      if (nextP >= 1.0) nextP = 0.0;
      _currentJd = spec.jdStartUt + spec.spanDays * nextP;
      _evaluateAtCurrentJd();
      onJdChanged?.call(_currentJd);
      notifyListeners();
    });
  }

  void stopPlayback({bool notify = true}) {
    _playTimer?.cancel();
    _playTimer = null;
    if (_isPlaying) {
      _isPlaying = false;
      if (notify) notifyListeners();
    }
  }

  void loadFullEphemeris({double? anchorJd, List<TimelineReferenceChartModel>? refs}) {
    final activeRefs = refs ?? spec.referenceCharts;
    loadSpec(
      spec.copyWith(
        title: 'Full DE441 Ephemeris (~30,000 Years)',
        jdStartUt: kDe441MinJd,
        jdEndUt: kDe441MaxJd,
        referenceCharts: activeRefs,
        keyframeCount: 209,
      ),
      initialJd: anchorJd ?? _currentJd,
    );
  }

  void loadRollingWindow({
    required double centerJd,
    double halfYears = kDefaultRollingTransitHalfYears,
    double? referenceJdUt,
    List<TimelineReferenceChartModel>? refs,
  }) {
    final half = halfYears.clamp(0.25, 30.0);
    final halfDays = half * 365.25;
    final activeRefs = refs ?? spec.referenceCharts;
    final refJd = referenceJdUt ?? spec.referenceJdUt;
    final hasTransits = activeRefs.isNotEmpty || refJd != null;
    final start =
        (centerJd - halfDays).clamp(kDe441MinJd, kDe441MaxJd - 30.0);
    final end = (centerJd + halfDays).clamp(start + 30.0, kDe441MaxJd);
    final halfLabel =
        (half - half.roundToDouble()).abs() < 1e-6 ? '${half.round()}' : '$half';
    loadSpec(
      spec.copyWith(
        title: 'Transit Horizon (±${halfLabel}Y)',
        jdStartUt: start,
        jdEndUt: end,
        referenceJdUt: refJd,
        referenceCharts: activeRefs,
        activityMode: hasTransits ? 'transits' : 'mundane',
        keyframeCount: 161,
      ),
      initialJd: centerJd.clamp(start, end),
    );
  }

  void loadLifeSpan({
    required double birthJd,
    double years = kDefaultLifeSpanYears,
    List<TimelineReferenceChartModel>? refs,
  }) {
    final spanYears = years.clamp(1.0, 200.0);
    final activeRefs = refs ?? spec.referenceCharts;
    final start = birthJd.clamp(kDe441MinJd, kDe441MaxJd - 365.25);
    final end = (start + spanYears * 365.25).clamp(start + 30.0, kDe441MaxJd);
    loadSpec(
      spec.copyWith(
        title: '${spanYears.round()}-Year Orbital Cycle Map',
        jdStartUt: start,
        jdEndUt: end,
        referenceJdUt: birthJd,
        referenceCharts: activeRefs,
        keyframeCount: 193,
      ),
      initialJd: _currentJd.clamp(start, end),
    );
  }

  void _evaluateAtCurrentJd() {
    final raw = ParabolaBridge().evaluateTimelineFrame(spec.toWire(), _currentJd);
    _currentFrame = raw == null ? null : TimelineFrameModel.fromWire(raw);
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    super.dispose();
  }
}
