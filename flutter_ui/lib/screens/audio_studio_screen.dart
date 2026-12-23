import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../services/audio_playback.dart';
import '../services/export_file.dart';
import '../services/platform_service.dart';
import '../theme.dart';
import '../widgets/ios_chrome.dart' show resolveLocalVaultRoot;

// ─── Cosmic octaves ──────────────────────────────────────────────────────────

const double _day = 86400.0;

/// A period octaved up into hearing: f = (1/T)·2^n, with n the smallest
/// octave count that lifts f to at least [kCosmicFloorHz] (so 125–250 Hz).
class CosmicTone {
  final String name;
  final String basis;
  final double periodSec;
  const CosmicTone(this.name, this.basis, this.periodSec);

  String nameIn(AppLocalizations l) => switch (name) {
        'Earth day' => l.featAudioToneEarthDay,
        'Earth year (Sun)' => l.featAudioToneEarthYear,
        _ => localizeAstroName(l, name),
      };

  String basisIn(AppLocalizations l) {
    final i = basis.indexOf(', ');
    final value = basis.substring(i + 2);
    return switch (basis.substring(0, i)) {
      'mean solar day' => l.featAudioBasisSolarDay(value),
      'tropical year' => l.featAudioBasisTropicalYear(value),
      'synodic month' => l.featAudioBasisSynodicMonth(value),
      'sidereal orbit' => l.featAudioBasisSiderealOrbit(value),
      _ => basis,
    };
  }

  int get octaves => cosmicOctaves(periodSec);
  double get hz => cosmicHz(periodSec);
}

const double kCosmicFloorHz = 125;

int cosmicOctaves(double periodSec) {
  var f = 1 / periodSec;
  var n = 0;
  while (f < kCosmicFloorHz) {
    f *= 2;
    n++;
  }
  return n;
}

double cosmicHz(double periodSec) => math.pow(2, cosmicOctaves(periodSec)) / periodSec;

/// Earth day is the mean solar day (86 400 s), as in Cousto's cosmic octave;
/// planets use sidereal orbital periods (NASA planetary fact sheets).
const kPlanetaryTones = <CosmicTone>[
  CosmicTone('Earth day', 'mean solar day, 86 400 s', _day),
  CosmicTone('Earth year (Sun)', 'tropical year, 365.24219 d', 365.24219 * _day),
  CosmicTone('Moon', 'synodic month, 29.530589 d', 29.530589 * _day),
  CosmicTone('Mercury', 'sidereal orbit, 87.969 d', 87.969 * _day),
  CosmicTone('Venus', 'sidereal orbit, 224.701 d', 224.701 * _day),
  CosmicTone('Mars', 'sidereal orbit, 686.980 d', 686.980 * _day),
  CosmicTone('Jupiter', 'sidereal orbit, 4332.589 d', 4332.589 * _day),
  CosmicTone('Saturn', 'sidereal orbit, 10759.22 d', 10759.22 * _day),
  CosmicTone('Uranus', 'sidereal orbit, 30685.4 d', 30685.4 * _day),
  CosmicTone('Neptune', 'sidereal orbit, 60189 d', 60189 * _day),
  CosmicTone('Pluto', 'sidereal orbit, 90560 d', 90560 * _day),
];

// ─── Project model (immutable, so undo is a stack of snapshots) ──────────────

const double kMinClipSec = 0.05;
const double kMaxProjectSec = 2 * 3600;
const _keep = Object();
int _idSeq = 0;
String newClipId() => '${DateTime.now().microsecondsSinceEpoch}_${_idSeq++}';

class AudioClipModel {
  final String id;
  final String label;
  final String? path;
  final double? toneHz;
  final double startSec;
  final double endSec;
  final double gainDb;
  final double fadeInSec;
  final double fadeOutSec;
  final double? overlayAtSec;
  /// Length of the source file (tones: the 2 h project cap).
  final double sourceDurationSec;

  const AudioClipModel({
    required this.id,
    required this.label,
    this.path,
    this.toneHz,
    required this.startSec,
    required this.endSec,
    this.gainDb = 0,
    this.fadeInSec = 0,
    this.fadeOutSec = 0,
    this.overlayAtSec,
    required this.sourceDurationSec,
  });

  factory AudioClipModel.tone(double hz, {required String label, double seconds = 10, double gainDb = -12}) =>
      AudioClipModel(
        id: newClipId(),
        label: label,
        toneHz: hz,
        startSec: 0,
        endSec: seconds,
        gainDb: gainDb,
        fadeInSec: 0.5,
        fadeOutSec: 0.5,
        sourceDurationSec: kMaxProjectSec,
      );

  bool get isTone => path == null;
  double get lengthSec => endSec - startSec;

  AudioClipModel copyWith({
    String? id,
    String? label,
    double? toneHz,
    double? startSec,
    double? endSec,
    double? gainDb,
    double? fadeInSec,
    double? fadeOutSec,
    Object? overlayAtSec = _keep,
  }) =>
      AudioClipModel(
        id: id ?? this.id,
        label: label ?? this.label,
        path: path,
        toneHz: toneHz ?? this.toneHz,
        startSec: startSec ?? this.startSec,
        endSec: endSec ?? this.endSec,
        gainDb: gainDb ?? this.gainDb,
        fadeInSec: fadeInSec ?? this.fadeInSec,
        fadeOutSec: fadeOutSec ?? this.fadeOutSec,
        overlayAtSec: identical(overlayAtSec, _keep) ? this.overlayAtSec : overlayAtSec as double?,
        sourceDurationSec: sourceDurationSec,
      );

  /// Trim the in-point, keeping at least [kMinClipSec] and fades inside the clip.
  AudioClipModel withIn(double sec) => _fitFades(copyWith(startSec: sec.clamp(0, endSec - kMinClipSec).toDouble()));

  /// Trim the out-point, within the source.
  AudioClipModel withOut(double sec) =>
      _fitFades(copyWith(endSec: sec.clamp(startSec + kMinClipSec, sourceDurationSec).toDouble()));

  static AudioClipModel _fitFades(AudioClipModel c) => c.copyWith(
        fadeInSec: math.min(c.fadeInSec, c.lengthSec),
        fadeOutSec: math.min(c.fadeOutSec, c.lengthSec),
      );

  Map<String, dynamic> toEngine() => {
        if (path != null) 'path': path,
        if (toneHz != null) 'toneHz': toneHz,
        'startSec': startSec,
        'endSec': endSec,
        'gainDb': gainDb,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
        if (overlayAtSec != null) 'overlayAtSec': overlayAtSec,
      };

  Map<String, dynamic> toJson() =>
      {...toEngine(), 'id': id, 'label': label, 'sourceDurationSec': sourceDurationSec};

  factory AudioClipModel.fromJson(Map m) {
    double n(String k, [double d = 0]) => (m[k] as num?)?.toDouble() ?? d;
    return AudioClipModel(
      id: (m['id'] as String?) ?? newClipId(),
      label: (m['label'] as String?) ?? 'Clip',
      path: m['path'] as String?,
      toneHz: (m['toneHz'] as num?)?.toDouble(),
      startSec: n('startSec'),
      endSec: n('endSec'),
      gainDb: n('gainDb'),
      fadeInSec: n('fadeInSec'),
      fadeOutSec: n('fadeOutSec'),
      overlayAtSec: (m['overlayAtSec'] as num?)?.toDouble(),
      sourceDurationSec: n('sourceDurationSec', kMaxProjectSec),
    );
  }
}

class AudioProjectModel {
  final List<AudioClipModel> clips;
  final bool normalize;
  final double masterGainDb;
  const AudioProjectModel({this.clips = const [], this.normalize = false, this.masterGainDb = 0});

  AudioProjectModel copyWith({List<AudioClipModel>? clips, bool? normalize, double? masterGainDb}) =>
      AudioProjectModel(
        clips: clips ?? this.clips,
        normalize: normalize ?? this.normalize,
        masterGainDb: masterGainDb ?? this.masterGainDb,
      );

  Map<String, dynamic> toEngine() => {
        'clips': [for (final c in clips) c.toEngine()],
        'normalize': normalize,
        'masterGainDb': masterGainDb,
        'sampleRate': 48000,
      };

  Map<String, dynamic> toJson() => {...toEngine(), 'clips': [for (final c in clips) c.toJson()]};

  factory AudioProjectModel.fromJson(Map m) => AudioProjectModel(
        clips: [for (final c in (m['clips'] as List? ?? const [])) if (c is Map) AudioClipModel.fromJson(c)],
        normalize: m['normalize'] == true,
        masterGainDb: (m['masterGainDb'] as num?)?.toDouble() ?? 0,
      );

  /// Where each clip starts on the timeline, as the core lays them out:
  /// appended clips go at the current end, overlays at their own time.
  List<double> get starts {
    var end = 0.0;
    final out = <double>[];
    for (final c in clips) {
      final s = c.overlayAtSec ?? end;
      out.add(s);
      end = math.max(end, s + c.lengthSec);
    }
    return out;
  }

  double get durationSec {
    final s = starts;
    var end = 0.0;
    for (var i = 0; i < clips.length; i++) {
      end = math.max(end, s[i] + clips[i].lengthSec);
    }
    return end;
  }

  AudioProjectModel replace(int i, AudioClipModel c) => copyWith(clips: [...clips]..[i] = c);
  AudioProjectModel insert(int i, AudioClipModel c) => copyWith(clips: [...clips]..insert(i, c));
  AudioProjectModel removeAt(int i) => copyWith(clips: [...clips]..removeAt(i));
  AudioProjectModel move(int from, int to) {
    final l = [...clips];
    l.insert(to.clamp(0, l.length - 1), l.removeAt(from));
    return copyWith(clips: l);
  }

  /// The clip index [splitAt] would cut at timeline time [t] (appended clips win over overlays), or null.
  int? clipIndexAt(double t) {
    final s = starts;
    int? overlay;
    for (var i = 0; i < clips.length; i++) {
      if (t > s[i] + kMinClipSec && t < s[i] + clips[i].lengthSec - kMinClipSec) {
        if (clips[i].overlayAtSec == null) return i;
        overlay ??= i;
      }
    }
    return overlay;
  }

  /// Cuts the clip under timeline time [t] into two; unchanged when nothing is there.
  AudioProjectModel splitAt(double t) {
    final i = clipIndexAt(t);
    if (i == null) return this;
    final c = clips[i];
    final cut = c.startSec + (t - starts[i]);
    final a = c.copyWith(endSec: cut, fadeOutSec: 0, fadeInSec: math.min(c.fadeInSec, cut - c.startSec));
    final b = c.copyWith(
      id: newClipId(),
      startSec: cut,
      fadeInSec: 0,
      fadeOutSec: math.min(c.fadeOutSec, c.endSec - cut),
      overlayAtSec: c.overlayAtSec == null ? _keep : t,
    );
    return copyWith(clips: [...clips]..replaceRange(i, i + 1, [a, b]));
  }
}

/// Undo/redo over immutable snapshots.
class UndoStack<T> {
  final int limit;
  final _undo = <T>[];
  final _redo = <T>[];
  UndoStack({this.limit = 200});

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Call with the state as it was before a change.
  void record(T before) {
    _undo.add(before);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
  }

  T? undo(T current) {
    if (_undo.isEmpty) return null;
    _redo.add(current);
    return _undo.removeLast();
  }

  T? redo(T current) {
    if (_redo.isEmpty) return null;
    _undo.add(current);
    return _redo.removeLast();
  }
}

// ─── Spoken / printed formats ────────────────────────────────────────────────

String fmtTime(double sec) {
  final tenths = (sec * 10).round();
  final whole = tenths ~/ 10;
  final h = whole ~/ 3600, m = (whole % 3600) ~/ 60, s = whole % 60;
  final base = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
  return tenths % 10 == 0 ? base : '$base.${tenths % 10}';
}

String _num(double v) {
  final r = (v * 10).round() / 10;
  final t = r == r.roundToDouble() ? r.toInt().toString() : r.toStringAsFixed(1);
  return t.replaceFirst('-', '−');
}

String fmtDb(double db) => '${_num(db)} dB';

AppLocalizations _en() => lookupAppLocalizations(const Locale('en'));

String clipSemanticsLabel(int index, int count, AudioClipModel c, [AppLocalizations? l10n]) {
  final l = l10n ?? _en();
  final parts = <String>[
    l.featAudioClipRange(fmtTime(c.startSec), fmtTime(c.endSec)),
    l.featAudioGain(fmtDb(c.gainDb)),
    if (c.fadeInSec > 0) l.featAudioFadeInSec(_num(c.fadeInSec)),
    if (c.fadeOutSec > 0) l.featAudioFadeOutSec(_num(c.fadeOutSec)),
    if (c.overlayAtSec != null) l.featAudioOverlaidAt(fmtTime(c.overlayAtSec!)),
  ];
  return l.featAudioClipLabel(index + 1, count, c.label, parts.join(', '));
}

String waveformSemanticsLabel(AudioClipModel c, List<List<double>>? peaks, [AppLocalizations? l10n]) {
  final l = l10n ?? _en();
  if (c.isTone) return l.featAudioSineLabel('${c.toneHz?.toStringAsFixed(2)}', fmtTime(c.lengthSec));
  if (peaks == null || peaks.isEmpty) return l.featAudioWaveLoading(fmtTime(c.sourceDurationSec));
  final peak = peaks.fold<double>(0, (m, p) => math.max(m, math.max(p[0].abs(), p[1].abs())));
  final level = peak <= 0 ? l.featAudioSilent : l.featAudioPeakDbfs(_num(20 * math.log(peak) / math.ln10));
  return l.featAudioWaveLabel(fmtTime(c.sourceDurationSec), level, fmtTime(c.startSec), fmtTime(c.endSec));
}

String _baseName(String p) => p.split(RegExp(r'[\\/]')).last;

List<(String, String)> _shortcuts(AppLocalizations l) => [
      (l.featAudioKeySpace, l.featAudioDoPlay),
      ('S', l.featAudioDoSplit),
      (l.featAudioKeyDelete, l.featAudioDoDelete),
      ('Ctrl+Z', l.featAudioDoUndo),
      (l.featAudioKeyRedo, l.featAudioDoRedo),
      (l.featAudioKeyLeftRight, l.featAudioDoIn),
      (l.featAudioKeyDownUp, l.featAudioDoOut),
      (l.featAudioKeyShiftArrows, l.featAudioDoNudge),
      (l.featAudioKeyAltUpDown, l.featAudioDoMove),
      ('Tab', l.featAudioDoTab),
      (l.featAudioKeyF1, l.featAudioDoHelp),
    ];

// ─── Screen ──────────────────────────────────────────────────────────────────

/// Audio Studio: a non-destructive audio editor (trim, split, fades, gain,
/// overlays, planetary tones) rendered by the core. [storageDir] overrides
/// where projects and exports are kept (tests).
class AudioStudioScreen extends StatefulWidget {
  final AudioProjectModel? initialProject;
  final Directory? storageDir;
  const AudioStudioScreen({super.key, this.initialProject, this.storageDir});

  @override
  State<AudioStudioScreen> createState() => _AudioStudioScreenState();
}

class _AudioStudioScreenState extends State<AudioStudioScreen> {
  AudioProjectModel _project = const AudioProjectModel();
  final _history = UndoStack<AudioProjectModel>();
  final _playback = AudioPlayback();
  final _pathCtrl = TextEditingController();
  final _nodes = <String, FocusNode>{};
  final _peaks = <String, List<List<double>>>{};
  List<String> _recent = const [];
  String _name = 'Untitled';
  AppLocalizations get _l => l10nOf(context);
  String get _shownName => _name == 'Untitled' ? _l.featAudioUntitled : _name;
  String _format = 'wav';
  int? _selected;
  bool _busy = false;
  bool _seekWasPlaying = false;
  String? _lastExport;
  String? _previewKey;
  Map<String, dynamic>? _preview;

  static bool get _desktop => Platform.isLinux || Platform.isMacOS || Platform.isWindows;
  static String get _sep => Platform.pathSeparator;
  Directory get _store => widget.storageDir ?? Directory('${resolveLocalVaultRoot().path}${_sep}audio_projects');
  File get _autosaveFile => File('${_store.path}$_sep${'_autosave.json'}');
  File get _recentFile => File('${_store.path}$_sep${'_recent.json'}');

  @override
  void initState() {
    super.initState();
    _playback.addListener(_onTick);
    final init = widget.initialProject;
    if (init != null) {
      _project = init;
      _probeAll();
    } else {
      _loadAutosave();
    }
    _loadRecent();
  }

  @override
  void dispose() {
    _playback.removeListener(_onTick);
    _playback.dispose();
    _pathCtrl.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  // ── announcements / errors ──

  void _announce(String msg, {bool snack = true}) {
    if (!mounted) return;
    SemanticsService.sendAnnouncement(View.of(context), msg, TextDirection.ltr);
    if (snack) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _err(Object e) => e is NoAudioPlayerError ? _l.featAudioNoPlayer : e is StateError ? e.message : '$e';

  // ── edits ──

  void _commit(AudioProjectModel next, {int? select}) {
    _history.record(_project);
    setState(() {
      _project = next;
      _selected = select ?? (_selected == null ? null : math.min(_selected!, next.clips.length - 1));
      if (_selected != null && _selected! < 0) _selected = null;
    });
    _focusSelected();
    _autosave();
  }

  void _focusSelected() {
    final i = _selected;
    if (i == null || i >= _project.clips.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && i < _project.clips.length) _nodeFor(_project.clips[i].id).requestFocus();
    });
  }

  FocusNode _nodeFor(String id) => _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'clip $id'));

  void _undo() {
    final prev = _history.undo(_project);
    if (prev == null) return _announce(_l.featAudioNothingUndo, snack: false);
    setState(() => _project = prev);
    _clampSelection();
    _announce(_l.featAudioUndone, snack: false);
    _autosave();
  }

  void _redo() {
    final next = _history.redo(_project);
    if (next == null) return _announce(_l.featAudioNothingRedo, snack: false);
    setState(() => _project = next);
    _clampSelection();
    _announce(_l.featAudioRedone, snack: false);
    _autosave();
  }

  void _clampSelection() {
    if (_selected != null && _selected! >= _project.clips.length) {
      setState(() => _selected = _project.clips.isEmpty ? null : _project.clips.length - 1);
    }
  }

  Future<void> _addFile(String rawPath) async {
    var path = rawPath.trim();
    if (path.isEmpty) return;
    setState(() => _busy = true);
    try {
      final info = await ParabolaBridge().probeAudio(path);
      final c = AudioClipModel(
        id: newClipId(),
        label: _baseName(path),
        path: path,
        startSec: 0,
        endSec: (info['durationSec'] as num).toDouble(),
        sourceDurationSec: (info['durationSec'] as num).toDouble(),
      );
      _peaks[path] = _peaksOf(info);
      _commit(_project.insert(_project.clips.length, c), select: _project.clips.length);
      _pathCtrl.clear();
      _announce(_l.featAudioAddedLong(c.label, fmtTime(c.lengthSec)));
    } catch (e) {
      _announce(_l.featAudioCouldNotAdd(path, _err(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _browse() async {
    final files = await ParabolaPlatformService.instance.pickMediaFiles(allowMultiple: true, mimeTypes: const ['audio/*']);
    for (final f in files) {
      var path = f.path;
      if (f.isTemporary) {
        // Picker copies on Android live in the cache; keep our own copy so the project survives.
        final dir = Directory('${_store.path}${_sep}sources');
        await dir.create(recursive: true);
        path = (await File(f.path).copy('${dir.path}$_sep${newClipId()}_${f.name}')).path;
      }
      await _addFile(path);
    }
  }

  void _addTone(AudioClipModel tone) {
    _commit(_project.insert(_project.clips.length, tone), select: _project.clips.length);
    _announce(_l.featAudioAdded(tone.label));
  }

  List<List<double>> _peaksOf(Map<String, dynamic> info) => [
        for (final p in (info['peaks'] as List? ?? const []))
          if (p is List && p.length == 2) [(p[0] as num).toDouble(), (p[1] as num).toDouble()],
      ];

  Future<void> _probeAll() async {
    for (final c in _project.clips) {
      final p = c.path;
      if (p == null || _peaks.containsKey(p)) continue;
      try {
        final info = await ParabolaBridge().probeAudio(p);
        if (mounted) setState(() => _peaks[p] = _peaksOf(info));
      } catch (_) {
        // Missing source: the clip still shows; rendering reports the error.
      }
    }
  }

  void _split() {
    final t = _playback.positionSec;
    final i = _project.clipIndexAt(t);
    if (i == null) return _announce(_l.featAudioNoClipAt(fmtTime(t)));
    _commit(_project.splitAt(t), select: i + 1);
    _announce(_l.featAudioSplitAt(_project.clips[i].label, fmtTime(t)), snack: false);
  }

  void _delete(int i) {
    final label = _project.clips[i].label;
    _commit(_project.removeAt(i), select: _project.clips.length > 1 ? math.min(i, _project.clips.length - 2) : null);
    _announce(_l.featAudioDeleted(label), snack: false);
  }

  void _duplicate(int i) {
    _commit(_project.insert(i + 1, _project.clips[i].copyWith(id: newClipId())), select: i + 1);
    _announce(_l.featAudioDuplicated(_project.clips[i].label), snack: false);
  }

  void _move(int i, int to) {
    if (to < 0 || to >= _project.clips.length || to == i) return;
    _commit(_project.move(i, to), select: to);
    _announce(_l.featAudioMovedTo(to + 1, _project.clips.length), snack: false);
  }

  void _nudge(int i, {required bool inPoint, required double by}) {
    final c = _project.clips[i];
    final next = inPoint ? c.withIn(c.startSec + by) : c.withOut(c.endSec + by);
    _commit(_project.replace(i, next));
    _announce(inPoint ? _l.featAudioIn(fmtTime(next.startSec)) : _l.featAudioOut(fmtTime(next.endSec)), snack: false);
  }

  // Slider drags: one undo step per gesture.
  void _gestureStart() => _history.record(_project);
  void _live(AudioProjectModel next) => setState(() => _project = next);

  // ── persistence ──

  Future<void> _autosave() async {
    try {
      await _store.create(recursive: true);
      await _autosaveFile.writeAsString(jsonEncode({'name': _name, 'project': _project.toJson()}));
    } catch (_) {
      // Autosave is best effort; Save reports errors.
    }
  }

  Future<void> _loadAutosave() async {
    try {
      if (!await _autosaveFile.exists()) return;
      final m = jsonDecode(await _autosaveFile.readAsString()) as Map;
      if (!mounted) return;
      setState(() {
        _name = (m['name'] as String?) ?? _name;
        _project = AudioProjectModel.fromJson(m['project'] as Map);
      });
      _probeAll();
    } catch (_) {}
  }

  Future<void> _loadRecent() async {
    try {
      if (!await _recentFile.exists()) return;
      final l = (jsonDecode(await _recentFile.readAsString()) as List).whereType<String>();
      final alive = [for (final p in l) if (await File(p).exists()) p];
      if (mounted) setState(() => _recent = alive);
    } catch (_) {}
  }

  Future<void> _rememberRender(String path) async {
    setState(() => _recent = [path, ..._recent.where((p) => p != path)].take(10).toList());
    try {
      await _store.create(recursive: true);
      await _recentFile.writeAsString(jsonEncode(_recent));
    } catch (_) {}
  }

  String _slug(String s) {
    final t = s.trim().replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').replaceAll(' ', '_');
    return t.isEmpty ? 'untitled' : t;
  }

  Future<void> _saveAs() async {
    final ctrl = TextEditingController(text: _shownName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_l.featAudioSaveProject),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: _l.featAudioProjectName),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_l.actionCancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(_l.actionSave)),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    try {
      await _store.create(recursive: true);
      final f = File('${_store.path}$_sep${_slug(name)}.json');
      await f.writeAsString(jsonEncode({'name': name.trim(), 'savedAt': DateTime.now().toIso8601String(), 'project': _project.toJson()}));
      setState(() => _name = name.trim());
      _autosave();
      _announce(_l.featAudioSavedTo(name.trim(), f.path));
    } catch (e) {
      _announce(_l.featAudioCouldNotSave(_err(e)));
    }
  }

  Future<void> _openSaved() async {
    final files = <File>[];
    try {
      if (await _store.exists()) {
        await for (final e in _store.list()) {
          if (e is File && e.path.endsWith('.json') && !_baseName(e.path).startsWith('_')) files.add(e);
        }
      }
    } catch (_) {}
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    if (!mounted) return;
    final picked = await showModalBottomSheet<File>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Semantics(header: true, child: Text(_l.featAudioSavedProjects))),
          if (files.isEmpty) ListTile(title: Text(_l.featAudioNoSaved)),
          for (final f in files)
            ListTile(
              title: Text(_baseName(f.path).replaceAll('.json', '').replaceAll('_', ' ')),
              subtitle: Text(_l.featAudioSavedAt(f.lastModifiedSync().toLocal().toString().substring(0, 16))),
              onTap: () => Navigator.pop(ctx, f),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    try {
      final m = jsonDecode(await picked.readAsString()) as Map;
      _commit(AudioProjectModel.fromJson(m['project'] as Map), select: null);
      setState(() => _name = (m['name'] as String?) ?? _name);
      _probeAll();
      _announce(_l.featAudioOpened(_shownName, _project.clips.length));
    } catch (e) {
      _announce(_l.featAudioCouldNotOpen(_err(e)));
    }
  }

  // ── render / play / export ──

  Future<Map<String, dynamic>> _renderPreview() async {
    final key = jsonEncode(_project.toEngine());
    final cached = _preview;
    if (cached != null && key == _previewKey && File(cached['path'] as String).existsSync()) return cached;
    final out = '${Directory.systemTemp.path}${_sep}parabola_audio_preview.wav';
    final res = await ParabolaBridge().renderAudio(_project.toEngine(), out);
    _preview = res;
    _previewKey = key;
    return res;
  }

  Future<void> _togglePlay() async {
    if (_playback.playing) {
      await _playback.stop();
      return _announce(_l.featAudioStoppedAt(fmtTime(_playback.positionSec)), snack: false);
    }
    if (_project.clips.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final r = await _renderPreview();
      final dur = (r['durationSec'] as num).toDouble();
      final from = _playback.positionSec >= dur - 0.05 ? 0.0 : _playback.positionSec;
      await _playback.play(r['path'] as String, durationSec: dur, fromSec: from);
      _announce(_l.featAudioPlayingFrom(fmtTime(from)), snack: false);
    } catch (e) {
      _announce(_l.featAudioCouldNotPlay(_err(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    if (_project.clips.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final fileName = '${_slug(_name)}.$_format';
      final file = (widget.storageDir != null || !_desktop)
          ? await uniqueExportFile(fileName, downloadsDir: '${_store.parent.path}${_sep}audio_exports')
          : await uniqueExportFile(fileName);
      final r = await ParabolaBridge().renderAudio(_project.toEngine(), file!.path);
      final path = r['path'] as String;
      setState(() => _lastExport = path);
      await _rememberRender(path);
      _announce(_l.featAudioExported(
          fmtTime((r['durationSec'] as num).toDouble()), _num((r['peakDbfs'] as num).toDouble()), path));
    } catch (e) {
      _announce(_l.featAudioExportFailed(_err(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showHelp() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Semantics(
            header: true,
            child: Text(_l.featAudioShortcuts, style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 8),
          for (final (k, what) in _shortcuts(_l))
            MergeSemantics(
              child: ListTile(
                dense: true,
                leading: SizedBox(width: 150, child: Text(k, style: TextStyle(color: AppTheme.gold, fontWeight: FontWeight.w600))),
                title: Text(what, style: TextStyle(color: AppTheme.text)),
              ),
            ),
          Text(_l.featAudioShortcutsNote,
              style: TextStyle(color: AppTheme.textMuted)),
        ]),
      ),
    );
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final step = hw.isShiftPressed ? 1.0 : 0.1;
    if (k == LogicalKeyboardKey.space) {
      if (e is KeyDownEvent) _togglePlay();
    } else if (ctrl && k == LogicalKeyboardKey.keyZ) {
      hw.isShiftPressed ? _redo() : _undo();
    } else if (ctrl && k == LogicalKeyboardKey.keyY) {
      _redo();
    } else if (!ctrl && k == LogicalKeyboardKey.keyS) {
      _split();
    } else if (k == LogicalKeyboardKey.f1 || e.character == '?') {
      _showHelp();
    } else {
      final i = _selected;
      if (i == null || i >= _project.clips.length || ctrl) return KeyEventResult.ignored;
      if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
        _delete(i);
      } else if (hw.isAltPressed && k == LogicalKeyboardKey.arrowUp) {
        _move(i, i - 1);
      } else if (hw.isAltPressed && k == LogicalKeyboardKey.arrowDown) {
        _move(i, i + 1);
      } else if (k == LogicalKeyboardKey.arrowLeft) {
        _nudge(i, inPoint: true, by: -step);
      } else if (k == LogicalKeyboardKey.arrowRight) {
        _nudge(i, inPoint: true, by: step);
      } else if (k == LogicalKeyboardKey.arrowDown) {
        _nudge(i, inPoint: false, by: -step);
      } else if (k == LogicalKeyboardKey.arrowUp) {
        _nudge(i, inPoint: false, by: step);
      } else {
        return KeyEventResult.ignored;
      }
    }
    return KeyEventResult.handled;
  }

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    final dur = _project.durationSec;
    final pos = math.min(_playback.positionSec, dur);
    return Focus(
      autofocus: true,
      skipTraversal: true, // holds the keys for the page; not a stop itself
      onKeyEvent: _onKey,
      child: Scaffold(
        key: const Key('audio_studio_screen'),
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          title: Text(_l.featAudioTitle(_shownName)),
          actions: [
            IconButton(
              tooltip: _l.featAudioUndoTip,
              onPressed: _history.canUndo ? _undo : null,
              icon: const Icon(PIcons.undo_rounded),
            ),
            IconButton(
              tooltip: _l.featAudioRedoTip,
              onPressed: _history.canRedo ? _redo : null,
              icon: const Icon(CupertinoIcons.arrow_uturn_right),
            ),
            IconButton(tooltip: _l.featAudioOpenSaved, onPressed: _openSaved, icon: const Icon(PIcons.folder_open_rounded)),
            IconButton(tooltip: _l.featAudioSaveProject, onPressed: _saveAs, icon: const Icon(PIcons.save_rounded)),
            IconButton(tooltip: _l.featAudioShortcutsTip, onPressed: _showHelp, icon: const Icon(PIcons.keyboard_rounded)),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _importSection(),
            const SizedBox(height: 12),
            _transport(pos, dur),
            const SizedBox(height: 12),
            if (_project.clips.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(_l.featAudioNoClips,
                    textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textMuted)),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _project.clips.length,
                onReorderItem: _move,
                itemBuilder: (ctx, i) => _clipCard(i, _project.starts[i]),
              ),
            const SizedBox(height: 12),
            _projectSection(),
            const SizedBox(height: 12),
            _exportSection(),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: AppTheme.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            header: true,
            child: Text(title, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 8),
          ...children,
        ]),
        ),
      );

  Widget _importSection() => _section(_l.featAudioAddAudio, [
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('audio_path_field'),
              controller: _pathCtrl,
              decoration: InputDecoration(labelText: _l.featAudioFilePath, hintText: '/path/to/narration.wav'),
              onSubmitted: _addFile,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: _busy ? null : () => _addFile(_pathCtrl.text), child: Text(_l.featAudioAdd)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : _browse,
            icon: const Icon(PIcons.folder_open_rounded),
            label: Text(_l.featAudioBrowse),
          ),
          OutlinedButton.icon(
            key: const Key('audio_add_tone'),
            onPressed: () => _addTone(AudioClipModel.tone(440, label: _l.featAudioToneLabel('440'), seconds: 5)),
            icon: const Icon(PIcons.add_rounded),
            label: Text(_l.featAudioAddTone),
          ),
          MenuAnchor(
            menuChildren: [
              for (final t in kPlanetaryTones)
                MenuItemButton(
                  onPressed: () => _addTone(AudioClipModel.tone(t.hz, label: '${t.nameIn(_l)} ${t.hz.toStringAsFixed(2)} Hz')),
                  child: Text(_l.featAudioToneMenu(t.nameIn(_l), t.hz.toStringAsFixed(2), '${t.octaves}', t.basisIn(_l))),
                ),
            ],
            builder: (ctx, menu, _) => OutlinedButton.icon(
              key: const Key('audio_planetary_tone'),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              icon: const Icon(PIcons.public_rounded),
              label: Text(_l.featAudioAddPlanetary),
            ),
          ),
        ]),
        if (_recent.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(header: true, child: Text(_l.featAudioRecent, style: TextStyle(color: AppTheme.textMuted))),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final p in _recent)
              ActionChip(
                label: Text(_baseName(p)),
                tooltip: _l.featAudioAddAsClip(p),
                onPressed: _busy ? null : () => _addFile(p),
              ),
          ]),
        ],
      ]);

  Widget _transport(double pos, double dur) => _section(_l.featAudioPlayback, [
        Row(children: [
          IconButton.filled(
            key: const Key('audio_play'),
            tooltip: _playback.playing ? _l.featAudioStopTip : _l.featAudioPlayTip,
            onPressed: _project.clips.isEmpty || (_busy && !_playback.playing) ? null : _togglePlay,
            icon: Icon(_playback.playing ? PIcons.stop_circle_outlined : PIcons.play_arrow_rounded),
          ),
          Expanded(
            child: Slider(
              key: const Key('audio_seek'),
              value: pos.clamp(0, math.max(dur, 0.01)).toDouble(),
              max: math.max(dur, 0.01),
              semanticFormatterCallback: (v) => _l.featAudioPlayhead(fmtTime(v), fmtTime(dur)),
              onChangeStart: (_) {
                _seekWasPlaying = _playback.playing;
                _playback.stop();
              },
              onChanged: (v) => _playback.seek(v),
              onChangeEnd: (_) {
                if (_seekWasPlaying) _togglePlay();
              },
            ),
          ),
          // Capped so large text wraps the time instead of squeezing the slider out.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: ExcludeSemantics(child: Text('${fmtTime(pos)} / ${fmtTime(dur)}', style: TextStyle(color: AppTheme.text))),
          ),
        ]),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _project.clips.isEmpty ? null : _split,
            icon: const Icon(PIcons.vertical_split_rounded),
            label: Text(_l.featAudioSplitBtn),
          ),
          if (_busy) Semantics(label: _l.featAudioWorking, child: const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
        ]),
        if (!_desktop && !Platform.isAndroid && !Platform.isIOS)
          Text(_l.featAudioNoPlayback, style: TextStyle(color: AppTheme.textMuted)),
      ]);

  Widget _clipCard(int i, double at) {
    final c = _project.clips[i];
    final n = _project.clips.length;
    final selected = _selected == i;
    final node = _nodeFor(c.id);
    void set(AudioClipModel next) => _commit(_project.replace(i, next));
    return Padding(
      key: ValueKey(c.id),
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        container: true,
        selected: selected,
        label: clipSemanticsLabel(i, n, c, _l),
        child: Focus(
          focusNode: node,
          onFocusChange: (f) {
            if (f && _selected != i) setState(() => _selected = i);
          },
          child: GestureDetector(
            onTap: () {
              setState(() => _selected = i);
              node.requestFocus();
            },
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHighlight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: selected ? AppTheme.primary : AppTheme.border, width: selected ? 2 : 1),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(CupertinoIcons.line_horizontal_3, color: AppTheme.textMuted),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        '${i + 1}. ${c.label}  ·  ${_l.featAudioAt(fmtTime(at))}${c.overlayAtSec != null ? _l.featAudioOverlay : ''}',
                        style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(tooltip: _l.featAudioMoveUp, onPressed: i > 0 ? () => _move(i, i - 1) : null, icon: const Icon(PIcons.keyboard_arrow_up_rounded)),
                  IconButton(tooltip: _l.featAudioMoveDown, onPressed: i < n - 1 ? () => _move(i, i + 1) : null, icon: const Icon(PIcons.keyboard_arrow_down_rounded)),
                  IconButton(tooltip: _l.featAudioDuplicate, onPressed: () => _duplicate(i), icon: const Icon(PIcons.copy_rounded)),
                  IconButton(tooltip: _l.actionDelete, onPressed: () => _delete(i), icon: Icon(PIcons.delete_outline_rounded, color: AppTheme.error)),
                ]),
                _Waveform(
                  clip: c,
                  peaks: c.path == null ? null : _peaks[c.path],
                  playheadSec: _playback.positionSec - at,
                  onDragStart: _gestureStart,
                  onIn: (s) => _live(_project.replace(i, c.withIn(s))),
                  onOut: (s) => _live(_project.replace(i, c.withOut(s))),
                  onDragEnd: _autosave,
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (c.isTone)
                    _NumField(
                      label: _l.featAudioToneHz,
                      value: c.toneHz ?? 440,
                      onSubmit: (v) => v > 0 && v < 24000 ? set(c.copyWith(toneHz: v, label: _l.featAudioToneLabel(v.toStringAsFixed(2)))) : null,
                    ),
                  _NumField(label: c.isTone ? _l.featAudioStartS : _l.featAudioInS, value: c.startSec, onSubmit: (v) => set(c.withIn(v))),
                  _NumField(label: c.isTone ? _l.featAudioEndS : _l.featAudioOutS, value: c.endSec, onSubmit: (v) => set(c.withOut(v))),
                  _NumField(
                    label: _l.featAudioOverlayAtS,
                    value: c.overlayAtSec,
                    hint: _l.featAudioAppendHint,
                    onSubmit: (v) => set(c.copyWith(overlayAtSec: v.clamp(0, kMaxProjectSec).toDouble())),
                    onClear: () => set(c.copyWith(overlayAtSec: null)),
                  ),
                  _slider(_l.featAudioGainLabel, c.gainDb, -24, 12, fmtDb, (v) => _project.replace(i, c.copyWith(gainDb: (v * 2).round() / 2))),
                  _slider(_l.featAudioFadeIn, c.fadeInSec, 0, math.min(10, c.lengthSec), (v) => '${_num(v)} s',
                      (v) => _project.replace(i, c.copyWith(fadeInSec: (v * 10).round() / 10))),
                  _slider(_l.featAudioFadeOut, c.fadeOutSec, 0, math.min(10, c.lengthSec), (v) => '${_num(v)} s',
                      (v) => _project.replace(i, c.copyWith(fadeOutSec: (v * 10).round() / 10))),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max, String Function(double) fmt,
      AudioProjectModel Function(double) apply) {
    final hi = math.max(max, min + 0.01);
    return SizedBox(
      width: 230,
      child: Row(children: [
        // Long translations or large text wrap the label instead of squeezing the slider out.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: ExcludeSemantics(child: Text('$label ${fmt(value)}', style: TextStyle(color: AppTheme.text, fontSize: 12))),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, hi).toDouble(),
            min: min,
            max: hi,
            label: fmt(value),
            semanticFormatterCallback: (v) => '$label ${fmt(v)}',
            onChangeStart: (_) => _gestureStart(),
            onChanged: (v) => _live(apply(v)),
            onChangeEnd: (_) => _autosave(),
          ),
        ),
      ]),
    );
  }

  Widget _projectSection() => _section(_l.featAudioProject, [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(_l.featAudioNormalize),
          value: _project.normalize,
          onChanged: (v) => _commit(_project.copyWith(normalize: v)),
        ),
        _slider(_l.featAudioMasterGain, _project.masterGainDb, -24, 12, fmtDb,
            (v) => _project.copyWith(masterGainDb: (v * 2).round() / 2)),
        Text(_l.featAudioLength(fmtTime(_project.durationSec)), style: TextStyle(color: AppTheme.textMuted)),
      ]);

  Widget _exportSection() => _section(_l.featAudioExport, [
        Row(children: [
          DropdownButton<String>(
            value: _format,
            items: [
              const DropdownMenuItem(value: 'wav', child: Text('WAV')),
              if (_desktop)
                for (final f in const ['mp3', 'm4a', 'ogg', 'flac'])
                  DropdownMenuItem(value: f, child: Text(_l.featAudioNeedsFfmpeg(f.toUpperCase()))),
            ],
            onChanged: (v) => setState(() => _format = v ?? 'wav'),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            key: const Key('audio_export'),
            onPressed: _project.clips.isEmpty || _busy ? null : _export,
            icon: const Icon(PIcons.save_alt_rounded),
            label: Text(_l.featAudioExport),
          ),
        ]),
        if (_lastExport != null) ...[
          const SizedBox(height: 8),
          SelectableText(_l.featAudioExportSavedTo(_lastExport!), key: const Key('audio_export_path'), style: TextStyle(color: AppTheme.success)),
        ],
      ]);
}

class _NumField extends StatefulWidget {
  final String label;
  final double? value;
  final String? hint;
  final void Function(double) onSubmit;
  final VoidCallback? onClear;
  const _NumField({required this.label, required this.value, required this.onSubmit, this.hint, this.onClear});

  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final _ctrl = TextEditingController(text: _text(widget.value));
  String _text(double? v) => v == null ? '' : ((v * 100).round() / 100).toString();

  @override
  void didUpdateWidget(_NumField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _ctrl.text = _text(widget.value);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit(String s) {
    final t = s.trim();
    if (t.isEmpty && widget.onClear != null) return widget.onClear!();
    final v = double.tryParse(t);
    if (v == null) {
      _ctrl.text = _text(widget.value);
      return;
    }
    widget.onSubmit(v);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 110,
        child: Focus(
          onFocusChange: (f) {
            if (!f && _ctrl.text != _text(widget.value)) _submit(_ctrl.text);
          },
          child: TextField(
            controller: _ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, isDense: true),
            onSubmitted: _submit,
          ),
        ),
      );
}

/// Min/max waveform with draggable in/out handles. Tones draw a flat band.
class _Waveform extends StatefulWidget {
  final AudioClipModel clip;
  final List<List<double>>? peaks;
  final double playheadSec;
  final VoidCallback onDragStart;
  final void Function(double) onIn;
  final void Function(double) onOut;
  final VoidCallback onDragEnd;
  const _Waveform({
    required this.clip,
    required this.peaks,
    required this.playheadSec,
    required this.onDragStart,
    required this.onIn,
    required this.onOut,
    required this.onDragEnd,
  });

  @override
  State<_Waveform> createState() => _WaveformState();
}

class _WaveformState extends State<_Waveform> {
  bool _dragIn = true;

  double get _domain => widget.clip.isTone ? math.max(widget.clip.endSec * 2, 10) : math.max(widget.clip.sourceDurationSec, 0.01);

  @override
  Widget build(BuildContext context) {
    final c = widget.clip;
    return Semantics(
      label: waveformSemanticsLabel(c, widget.peaks, l10nOf(context)),
      child: LayoutBuilder(builder: (ctx, box) {
        final w = box.maxWidth;
        double secAt(double dx) => (dx / w).clamp(0, 1) * _domain;
        return GestureDetector(
          onHorizontalDragStart: (d) {
            final s = secAt(d.localPosition.dx);
            _dragIn = (s - c.startSec).abs() <= (s - c.endSec).abs();
            widget.onDragStart();
          },
          onHorizontalDragUpdate: (d) => (_dragIn ? widget.onIn : widget.onOut)(secAt(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => widget.onDragEnd(),
          child: CustomPaint(
            size: Size(w, 64),
            painter: _WavePainter(
              peaks: widget.peaks,
              tone: c.isTone,
              inFrac: c.startSec / _domain,
              outFrac: c.endSec / _domain,
              playFrac: widget.playheadSec >= 0 && widget.playheadSec <= c.lengthSec ? (c.startSec + widget.playheadSec) / _domain : null,
              wave: AppTheme.primary,
              muted: AppTheme.textMuted,
              handle: AppTheme.gold,
              playhead: AppTheme.secondary,
              bg: AppTheme.background,
            ),
          ),
        );
      }),
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<List<double>>? peaks;
  final bool tone;
  final double inFrac, outFrac;
  final double? playFrac;
  final Color wave, muted, handle, playhead, bg;
  _WavePainter({
    required this.peaks,
    required this.tone,
    required this.inFrac,
    required this.outFrac,
    required this.playFrac,
    required this.wave,
    required this.muted,
    required this.handle,
    required this.playhead,
    required this.bg,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, mid = h / 2;
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)), Paint()..color = bg);
    final xIn = inFrac * w, xOut = outFrac * w;
    final p = Paint()..strokeWidth = 1;
    final data = peaks;
    if (tone) {
      canvas.drawRect(Rect.fromLTRB(xIn, mid - h * 0.3, xOut, mid + h * 0.3), Paint()..color = wave.withValues(alpha: 0.6));
    } else if (data != null && data.isNotEmpty) {
      for (var x = 0.0; x < w; x++) {
        final b = data[(x / w * data.length).floor().clamp(0, data.length - 1)];
        p.color = (x >= xIn && x <= xOut) ? wave : muted.withValues(alpha: 0.5);
        canvas.drawLine(Offset(x, mid - b[1] * mid), Offset(x, mid - b[0] * mid + 0.5), p);
      }
    }
    final hp = Paint()
      ..color = handle
      ..strokeWidth = 3;
    canvas.drawLine(Offset(xIn, 0), Offset(xIn, h), hp);
    canvas.drawLine(Offset(xOut, 0), Offset(xOut, h), hp);
    final pf = playFrac;
    if (pf != null) {
      canvas.drawLine(Offset(pf * w, 0), Offset(pf * w, h), Paint()
        ..color = playhead
        ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) =>
      o.peaks != peaks || o.inFrac != inFrac || o.outFrac != outFrac || o.playFrac != playFrac || o.wave != wave || o.tone != tone;
}
