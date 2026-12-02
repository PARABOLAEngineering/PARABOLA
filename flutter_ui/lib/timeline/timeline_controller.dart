import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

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
      if (ParabolaBridge.isAvailable) {
        final raw = ParabolaBridge().buildTimelineManifest(nextSpec.toWire());
        if (raw != null) {
          _manifest = TimelineManifestModel.fromWire(raw);
          _spec = _manifest!.spec;
        }
      } else {
        _manifest = _synthesizeFallbackManifest(nextSpec);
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
      if (ParabolaBridge.isAvailable) {
        final raw = ParabolaBridge().generateAutoTimeline(request);
        if (raw != null) {
          _manifest = TimelineManifestModel.fromWire(raw);
          _spec = _manifest!.spec;
          _currentJd =
              ((request['centerJdUt'] as num?)?.toDouble() ?? _spec.jdStartUt)
                  .clamp(_spec.jdStartUt, _spec.jdEndUt);
          _evaluateAtCurrentJd();
        }
      } else {
        final center = (request['centerJdUt'] as num?)?.toDouble() ?? nowUtcJd();
        final kind = (request['kind'] as String?) ?? 'current_year';
        final isPersonalAuto = kind == 'saturn_return' ||
            kind == 'case_life_span' ||
            request['caseId'] != null;
        final fallbackSpec = TimelineSpecModel(
          title: 'Auto Timeline ($kind)',
          jdStartUt: center - 15.0,
          jdEndUt: center + 15.0,
          hasLocation: request['hasLocation'] != false,
          lat: (request['lat'] as num?)?.toDouble() ?? _spec.lat,
          lon: (request['lon'] as num?)?.toDouble() ?? _spec.lon,
          locationName: (request['locationName'] as String?) ?? _spec.locationName,
          referenceJdUt: isPersonalAuto ? center : null,
          activityMode: isPersonalAuto ? 'transits' : 'mundane',
        );
        _manifest = _synthesizeFallbackManifest(fallbackSpec);
        _spec = fallbackSpec;
        _currentJd = center.clamp(_spec.jdStartUt, _spec.jdEndUt);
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
      if (ParabolaBridge.isAvailable) {
        final raw = ParabolaBridge().buildTimelineManifest(prev.toWire());
        if (raw != null) _manifest = TimelineManifestModel.fromWire(raw);
      } else {
        _manifest = _synthesizeFallbackManifest(prev);
      }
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
    if (ParabolaBridge.isAvailable) {
      final raw = ParabolaBridge().evaluateTimelineFrame(spec.toWire(), _currentJd);
      if (raw != null) {
        _currentFrame = TimelineFrameModel.fromWire(raw);
        return;
      }
    }
    _currentFrame = _synthesizeFallbackFrame(spec, _currentJd);
  }

  TimelineManifestModel _synthesizeFallbackManifest(TimelineSpecModel s) {
    final isTransits =
        s.activityMode == 'transits' || s.referenceCharts.isNotEmpty || s.referenceJdUt != null;
    final kfs = List<TimelineKeyframeModel>.generate(49, (i) {
      final p = i / 48.0;
      final jd = s.jdStartUt + s.spanDays * p;
      final wave = (0.50 +
              0.38 * math.sin(p * math.pi * 5.0 - 0.6) +
              0.22 * math.cos(p * math.pi * 11.0))
          .clamp(0.08, 1.0);
      final isPeak = wave >= 0.78 && (i % 7 == 2 || i % 11 == 5);
      final label = isPeak
          ? (isTransits ? '♄☌♄ Lifecycle Transit Peak' : '♃☌♄ Outer Synodic Peak')
          : null;
      return TimelineKeyframeModel(
        index: i,
        progress: p,
        jdUt: jd,
        displayUtc: deepTimeJdToDisplayUtc(jd),
        sunSign: kSignNames[((jd / 30.4).floor()) % 12],
        moonSign: kSignNames[((jd / 2.28).floor()) % 12],
        moonPhaseAngle: (jd * 12.19) % 360.0,
        tightAspectScore: wave,
        activityScore: wave * 10.0,
        activityNormalized: wave,
        activityLabel: label,
        isActivityPeak: isPeak,
        retrogradeCount: 2,
      );
    });
    final chapters = isTransits
        ? [
            TimelineChapterModel(
              id: 'fb_p1',
              jdUt: s.jdStartUt + s.spanDays * 0.15,
              progress: 0.15,
              displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.15),
              title: 'Saturn Conjunction Sun',
              category: 'peak',
              glyph: '♄☌☉',
            ),
            TimelineChapterModel(
              id: 'fb_mid',
              jdUt: s.jdStartUt + s.spanDays * 0.5,
              progress: 0.5,
              displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.5),
              title: 'Major Return Window',
              category: 'return',
              glyph: '♄☌',
            ),
            TimelineChapterModel(
              id: 'fb_late',
              jdUt: s.jdStartUt + s.spanDays * 0.85,
              progress: 0.85,
              displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.85),
              title: 'Jupiter Trine Moon',
              category: 'peak',
              glyph: '♃△☽',
            ),
          ]
        : [
            TimelineChapterModel(
              id: 'fb_start',
              jdUt: s.jdStartUt + s.spanDays * 0.1,
              progress: 0.1,
              displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.1),
              title: 'Sun enters Next Sign',
              category: 'ingress',
              glyph: '☉',
            ),
            TimelineChapterModel(
              id: 'fb_mid',
              jdUt: s.jdStartUt + s.spanDays * 0.5,
              progress: 0.5,
              displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.5),
              title: 'Full Moon',
              category: 'lunation',
              glyph: '🌕',
            ),
            TimelineChapterModel(
              id: 'fb_late',
              jdUt: s.jdStartUt + s.spanDays * 0.85,
              progress: 0.85,
              displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.85),
              title: 'Saturn Stations Direct',
              category: 'station',
              glyph: '♄',
            ),
          ];
    final List<TimelineActivityTrackModel> fallbackTracks = isTransits
        ? _buildFallbackPersonalActivityTracks(s, kfs, chapters)
        : const [];
    return TimelineManifestModel(
      spec: s,
      spanDays: s.spanDays,
      spanHumanLabel: s.spanDays > 365000
          ? '${(s.spanDays / 365.25).round()} years'
          : '${s.spanDays.round()} days',
      startDisplayUtc: deepTimeJdToDisplayUtc(s.jdStartUt),
      endDisplayUtc: deepTimeJdToDisplayUtc(s.jdEndUt),
      referencePlanets: const [],
      referenceRings: const [],
      activityMode: isTransits ? 'transits' : 'mundane',
      peakActivityScore: 9.8,
      ephemerisMinJd: kDe441MinJd,
      ephemerisMaxJd: kDe441MaxJd,
      keyframes: kfs,
      chapters: chapters,
      activityTracks: fallbackTracks,
    );
  }

  List<TimelineActivityTrackModel> _buildFallbackPersonalActivityTracks(
    TimelineSpecModel s,
    List<TimelineKeyframeModel> kfs,
    List<TimelineChapterModel> baseTransitChapters,
  ) {
    TimelineActivityTrackModel mkTrack({
      required String id,
      required String label,
      required String shortLabel,
      required String symbol,
      required String tradition,
      required String colorHex,
      required String category,
      required String kbSlug,
      required double phaseShift,
      required double freq,
      required String peakTitleA,
      required String peakTitleB,
    }) {
      final scores = List<double>.generate(kfs.length, (i) {
        final p = i / math.max(1, kfs.length - 1);
        return (0.42 + 0.48 * math.sin(p * math.pi * freq + phaseShift)).clamp(0.05, 1.0);
      });
      final labels = List<String?>.generate(kfs.length, (i) {
        return scores[i] >= 0.72 ? '$symbol $shortLabel PEAK' : '$symbol $shortLabel';
      });
      final chs = [
        TimelineChapterModel(
          id: 'fb_${id}_1',
          jdUt: s.jdStartUt + s.spanDays * 0.25,
          progress: 0.25,
          displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.25),
          title: peakTitleA,
          category: category,
          glyph: symbol,
          lensId: id,
        ),
        TimelineChapterModel(
          id: 'fb_${id}_2',
          jdUt: s.jdStartUt + s.spanDays * 0.72,
          progress: 0.72,
          displayUtc: deepTimeJdToDisplayUtc(s.jdStartUt + s.spanDays * 0.72),
          title: peakTitleB,
          category: category,
          glyph: symbol,
          lensId: id,
        ),
      ];
      return TimelineActivityTrackModel(
        id: id,
        label: label,
        shortLabel: shortLabel,
        symbol: symbol,
        tradition: tradition,
        colorHex: colorHex,
        description: label,
        scores: scores,
        labels: labels,
        peakIndices: const [12, 34],
        chapters: chs,
        kbSlug: kbSlug,
      );
    }

    return [
      TimelineActivityTrackModel(
        id: 'transits',
        label: 'Personal Transits & Returns',
        shortLabel: 'Transits',
        symbol: '🪐',
        tradition: 'modern',
        colorHex: '#38BDF8',
        description: 'Transiting planets activating natal chart.',
        scores: kfs.map((k) => k.activityNormalized).toList(),
        labels: kfs.map((k) => k.activityLabel).toList(),
        peakIndices: [
          for (var i = 0; i < kfs.length; i++)
            if (kfs[i].isActivityPeak) i,
        ],
        chapters: baseTransitChapters
            .map(
              (c) => TimelineChapterModel(
                id: c.id,
                jdUt: c.jdUt,
                progress: c.progress,
                displayUtc: c.displayUtc,
                title: c.title,
                category: c.category,
                glyph: c.glyph,
                lensId: 'transits',
              ),
            )
            .toList(),
        kbSlug: 'kb://transits/saturn-return',
      ),
      if (s.hasLocation)
        mkTrack(
          id: 'zr_spirit',
          label: 'ZR Spirit (Hellenistic Peak)',
          shortLabel: 'ZR Spirit',
          symbol: '℧',
          tradition: 'hellenistic',
          colorHex: '#B57BFF',
          category: 'zr',
          kbSlug: 'kb://traditions/zodiacal-releasing',
          phaseShift: 0.4,
          freq: 4.0,
          peakTitleA: 'ZR Spirit LB -> Leo',
          peakTitleB: 'ZR Spirit Aquarius/Scorpio',
        ),
      if (s.hasLocation)
        mkTrack(
          id: 'zr_fortune',
          label: 'ZR Fortune (Health & Circumstance)',
          shortLabel: 'ZR Fortune',
          symbol: '℧',
          tradition: 'hellenistic',
          colorHex: '#2DD4BF',
          category: 'zr',
          kbSlug: 'kb://traditions/zodiacal-releasing',
          phaseShift: 1.3,
          freq: 3.5,
          peakTitleA: 'ZR Fortune Cancer/Libra',
          peakTitleB: 'ZR Fortune LB -> Capricorn',
        ),
      mkTrack(
        id: 'progressions',
        label: 'Secondary Progressions',
        shortLabel: 'Progressions',
        symbol: '◐',
        tradition: 'modern',
        colorHex: '#F472B6',
        category: 'progression',
        kbSlug: 'kb://bodies/moon',
        phaseShift: 0.9,
        freq: 6.0,
        peakTitleA: '☽☌☉ Progressed New Moon',
        peakTitleB: '☿ Prog. Mercury Stations Direct',
      ),
      mkTrack(
        id: 'solar_arc',
        label: 'Solar Arc Directions',
        shortLabel: 'Solar Arc',
        symbol: '⌖',
        tradition: 'uranian',
        colorHex: '#FBBF24',
        category: 'solar_arc',
        kbSlug: 'kb://traditions/uranian-midpoints-90-dial',
        phaseShift: 2.1,
        freq: 5.0,
        peakTitleA: 'SA Sun Conjunct MC',
        peakTitleB: 'SA Venus Square Saturn',
      ),
      mkTrack(
        id: 'profections',
        label: 'Profections & Firdaria',
        shortLabel: 'Prof/Firdaria',
        symbol: '⏳',
        tradition: 'medieval',
        colorHex: '#F59E0B',
        category: 'profection',
        kbSlug: 'kb://traditions/annual-profections',
        phaseShift: 0.1,
        freq: 4.5,
        peakTitleA: 'Age 24: 1stH Profection',
        peakTitleB: 'Age 31: Firdaria -> Moon',
      ),
    ];
  }

  TimelineFrameModel _synthesizeFallbackFrame(TimelineSpecModel s, double jd) {
    final p = ((jd - s.jdStartUt) / s.spanDays).clamp(0.0, 1.0);
    final sunLon = (280.0 + (jd - 2451545.0) * 0.9856) % 360.0;
    final moonLon = (223.0 + (jd - 2451545.0) * 13.176) % 360.0;
    final ascDeg = s.hasLocation ? ((jd - 2451545.0) * 360.9856 + s.lon) % 360.0 : 0.0;
    final cusps = s.hasLocation
        ? List<double>.generate(13, (i) => i == 0 ? 0.0 : (ascDeg + (i - 1) * 30.0) % 360.0)
        : const <double>[];

    Map<String, dynamic> mkBody(int id, String name, double lonDeg, double speed) {
      final norm = lonDeg % 360.0;
      final si = (norm ~/ 30) % 12;
      final d = (norm % 30.0).floor();
      return decoratePlanetMapForWheel({
        'id': id,
        'name': name,
        'lon': norm,
        'lat': 0.0,
        'dist': 1.0,
        'speedLon': speed,
        'isRetrograde': speed < 0,
        'isOutOfBounds': false,
        'signIndex': si,
        'signName': kSignNames[si],
        'deg': d,
        'min': (((norm % 30.0) - d) * 60).floor(),
        'sec': 0,
        'house': s.hasLocation ? (((norm - ascDeg) % 360.0) ~/ 30) + 1 : 0,
      });
    }

    final planets = [
      mkBody(0, 'Sun', sunLon, 0.99),
      mkBody(1, 'Moon', moonLon, 13.17),
      mkBody(5, 'Jupiter', (25.0 + (jd - 2451545.0) * 0.083) % 360.0, 0.08),
      mkBody(6, 'Saturn', (40.0 + (jd - 2451545.0) * 0.033) % 360.0, 0.03),
    ];

    return TimelineFrameModel(
      jdUt: jd,
      progress: p,
      displayUtc: deepTimeJdToDisplayUtc(jd),
      zodiacMode: 'Tropical',
      ayanamsaDeg: 0.0,
      ephemerisSource: 'Pure-Dart Fallback',
      hasLocation: s.hasLocation,
      hasHouses: s.hasLocation,
      locationName: s.hasLocation ? (s.locationName ?? 'Location') : 'Geocentric Sky (No Houses)',
      lat: s.lat,
      lon: s.lon,
      hsys: s.hsys,
      isDayChart: true,
      asc: ascDeg,
      mc: (ascDeg + 270.0) % 360.0,
      dsc: (ascDeg + 180.0) % 360.0,
      ic: (ascDeg + 90.0) % 360.0,
      cusps: cusps,
      planets: planets,
      lots: const [],
      aspects: const [],
      crossAspects: const [],
      moonPhaseName: 'Waxing',
      moonPhaseAngle: (moonLon - sunLon) % 360.0,
    );
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    super.dispose();
  }
}
