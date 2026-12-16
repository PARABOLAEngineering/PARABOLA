import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/astro_semantics.dart' show announceForAccessibility;
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../media/motion/motion_player.dart';
import '../media/motion/script_lines.dart';
import '../media/production_stage_host.dart';
import '../theme.dart';

const String kMotionStarterScript = '''title "Mercury Rx survival guide"
at 2024-04-01
place 40.71,-74.00
size portrait
fps 30
theme obsidian
0-3     title "MERCURY RETROGRADE" "April 2024"
1-4     tip Mercury sign,degree,rx
4-9     timelapse 3w
5-8     tip Venus "Don't text your ex"
9-12    tip Sun+Moon
9+3     caption "Back up your files" anim fade color #00F0FF
''';

const String kMotionCheatSheet = '''title "My video"          video title
at 2024-04-01            or: at now | at 2460410.5 | at 2024-04-01 18:30 (UTC)
place 40.71,-74.00       latitude,longitude
size portrait            landscape | square | 1080x1920
fps 30
theme obsidian           gold | transparent

Times: S  S-E  S+D   (seconds, or m:ss.f)
0-3   title "BIG TITLE" "subtitle"
1-4   tip Mercury sign,degree,rx      facts: name sign degree house rx speed aspect orb
5-8   tip Venus "Custom text"
9-12  tip Sun+Moon                    the aspect between two bodies + orb
4-9   timelapse 3w                    h d w mo y
9+3   caption "Lower third" anim fade color #00F0FF
2-6   card "text" "sub" at 0.1,0.7 w 0.4
Animations: anim fade | anim slide | anim pop''';

/// Facts record mode can put in a tooltip, with their on-screen labels.
const Map<String, String> _kRecordFields = {
  'sign': 'Sign',
  'degree': 'Degree',
  'house': 'House',
  'rx': 'Retrograde',
  'speed': 'Speed',
  'aspect': 'Aspect',
  'orb': 'Orb',
};

bool get _isDesktop =>
    !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);

String _secs(double s) => '${s.toStringAsFixed(1)} s';

/// Motion Studio: write a short timed script, preview it as a chart video
/// with scripted tooltips, record tooltips by tapping planets, play it clean
/// for a screen recorder, or export a video on desktop.
/// Route args (optional): `{'jdUt': double, 'lat': double, 'lon': double}`.
class MotionStudioScreen extends StatefulWidget {
  const MotionStudioScreen({super.key});

  @override
  State<MotionStudioScreen> createState() => _MotionStudioScreenState();
}

class _MotionStudioScreenState extends State<MotionStudioScreen>
    with SingleTickerProviderStateMixin {
  final _script = TextEditingController(text: kMotionStarterScript);
  final _scriptFocus = FocusNode();
  final _recordText = TextEditingController();
  late final MotionPlayer _player;
  final Set<String> _recordFields = {'sign', 'degree', 'rx'};

  String? _error;
  List<String> _warnings = const [];
  Map<String, dynamic>? _spec;
  bool _recording = false;
  String? _lastRecorded;
  bool _exporting = false;
  String? _exportStatus;
  double? _argJd, _argLat, _argLon;
  bool _argsRead = false;

  @override
  void initState() {
    super.initState();
    _player = MotionPlayer(
      vsync: this,
      onOverlayShown: (s) {
        if (mounted) announceForAccessibility(context, s);
      },
    )..addListener(_onPlayerTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsRead) return;
    _argsRead = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _argJd = (args['jdUt'] as num?)?.toDouble();
      _argLat = (args['lat'] as num?)?.toDouble();
      _argLon = (args['lon'] as num?)?.toDouble();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _compile(quiet: true);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    _script.dispose();
    _scriptFocus.dispose();
    _recordText.dispose();
    super.dispose();
  }

  void _announce(String msg) => announceForAccessibility(context, msg);

  void _onPlayerTick() {
    // Record mode ends by itself when playback reaches the end.
    if (_recording && !_player.playing) _stopRecording();
  }

  bool _compile({bool quiet = false}) {
    if (!ParabolaBridge.isAvailable) {
      setState(
        () => _error =
            l10nOf(context).toolMotionNoCore,
      );
      return false;
    }
    Map<String, dynamic>? res;
    try {
      res = ParabolaBridge().compileMotionScript(
        _script.text,
        jdNow: _argJd ?? nowUtcJd(),
        lat: _argLat,
        lon: _argLon,
      );
    } catch (e) {
      res = {'error': '$e'};
    }
    final err = res == null ? l10nOf(context).toolMotionTheCompilerReturnedNothing : res['error'];
    final spec = res?['spec'];
    if (err != null || spec is! Map) {
      var msg = (err ?? l10nOf(context).toolMotionTheCompilerReturnedNoVideoSpec).toString();
      if (msg.contains('unknown variant `CompileMotionScript`')) {
        msg = l10nOf(context).toolMotionNoCompiler;
      }
      setState(() {
        _error = msg;
        _warnings = const [];
      });
      if (!quiet) _announce(l10nOf(context).toolMotionScriptError(msg));
      return false;
    }
    final title = (res!['title'] ?? '').toString();
    final s = MotionSpec.fromJson(spec.cast<String, dynamic>(), title: title);
    _player.load(MotionFrameBuilder(s));
    setState(() {
      _spec = spec.cast<String, dynamic>();
      _error = null;
      _warnings = [
        for (final w in (res!['warnings'] as List?) ?? const []) '$w',
      ];
    });
    if (!quiet) {
      _announce(
        l10nOf(context).toolMotionCompiled(_secs(s.durationSec), s.overlays.length, _warnings.length),
      );
    }
    return true;
  }

  void _jumpToLine(int line) {
    final lines = _script.text.split('\n');
    var offset = 0;
    for (var i = 0; i < line - 1 && i < lines.length; i++) {
      offset += lines[i].length + 1;
    }
    offset = offset.clamp(0, _script.text.length);
    _script.selection = TextSelection.collapsed(offset: offset);
    _scriptFocus.requestFocus();
  }

  void _appendLine(String line, String spoken) {
    _script.text = appendScriptLine(_script.text, line);
    setState(() => _lastRecorded = line);
    _announce(spoken);
  }

  void _onBodyTap(String body) {
    final text = _recordText.text.trim();
    final fields = [
      for (final f in _kRecordFields.keys)
        if (_recordFields.contains(f)) f,
    ];
    final t = _player.position;
    _appendLine(
      formatTipLine(t, body, fields: fields, text: text),
      l10nOf(context).toolMotionAddedTooltip(localizeAstroName(l10nOf(context), body), _secs(t)),
    );
  }

  void _captionNow() {
    final t = _player.position;
    final text = _recordText.text.trim();
    _appendLine(
      formatCaptionLine(t, text.isEmpty ? l10nOf(context).toolMotionYourCaption : text),
      l10nOf(context).toolMotionAddedCaption(_secs(t)),
    );
  }

  void _startRecording() {
    if (_player.spec == null && !_compile()) return;
    _player
      ..loop = false
      ..seek(0);
    setState(() {
      _recording = true;
      _lastRecorded = null;
    });
    _player.play();
    _announce(l10nOf(context).toolMotionRecordingAnnounce);
  }

  void _stopRecording() {
    if (!_recording) return;
    setState(
      () => _recording = false,
    ); // before pause(): its notify re-enters here
    _player.pause();
    _announce(l10nOf(context).toolMotionRecordingStopped);
    _compile();
  }

  Future<void> _playClean() async {
    final builder = _player.builder;
    if (builder == null) return;
    _player.pause();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            _CleanPlaybackPage(builder: builder, loop: _player.loop),
      ),
    );
  }

  String _defaultOutputPath() {
    final env = Platform.environment;
    final home = env['HOME'] ?? env['USERPROFILE'];
    var dir = Directory.systemTemp.path;
    if (home != null) {
      final videos = Directory('$home${Platform.pathSeparator}Videos');
      dir = videos.existsSync() ? videos.path : home;
    }
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    return '$dir${Platform.pathSeparator}parabola_motion_$stamp.mp4';
  }

  Future<void> _export() async {
    final spec = _spec;
    if (spec == null || _exporting) return;
    final out = _defaultOutputPath();
    setState(() {
      _exporting = true;
      _exportStatus = null;
    });
    _announce(l10nOf(context).toolMotionExportingAnnounce);
    String status;
    try {
      // Runs in a background isolate; rendering spawns ffmpeg + a worker.
      final res = await ParabolaBridge().dispatchIntentAsync({
        'RenderMediaProduction': {
          'spec': {...spec, 'outputPath': out, 'encodeVideo': true},
        },
      });
      final result = res is Map && res['MediaProduction'] is Map
          ? (res['MediaProduction'] as Map)['result']
          : null;
      status = result is Map
          ? l10nOf(context).toolMotionSavedTo('${result['outputPath'] ?? out}')
          : l10nOf(context).toolMotionExportFailed('$res');
    } catch (e) {
      status = l10nOf(context).toolMotionExportFailed('$e');
    }
    if (!mounted) return;
    setState(() {
      _exporting = false;
      _exportStatus = status;
    });
    _announce(status);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10nOf(context).toolMotionMotionStudio)),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 900;
            final previewH = (c.maxHeight * (wide ? 0.58 : 0.5)).clamp(
              180.0,
              900.0,
            );
            final controls = [
              SizedBox(
                height: previewH,
                child: Center(child: _preview()),
              ),
              _transport(),
              const SizedBox(height: 8),
              _recordSection(),
              const SizedBox(height: 12),
              _actions(),
            ];
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _editor(expands: true)),
                          ..._editorFooter(),
                        ],
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    flex: 6,
                    child: ListView(
                      key: const Key('motion_studio_list'),
                      padding: const EdgeInsets.all(16),
                      children: controls,
                    ),
                  ),
                ],
              );
            }
            return ListView(
              key: const Key('motion_studio_list'),
              padding: const EdgeInsets.all(12),
              children: [
                ...controls,
                const SizedBox(height: 16),
                _editor(expands: false),
                ..._editorFooter(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _editor({required bool expands}) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            _compile,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _compile,
      },
      child: TextField(
        key: const Key('motion_script_editor'),
        controller: _script,
        focusNode: _scriptFocus,
        expands: expands,
        maxLines: expands ? null : 22,
        minLines: expands ? null : 12,
        textAlignVertical: TextAlignVertical.top,
        keyboardType: TextInputType.multiline,
        autocorrect: false,
        enableSuggestions: false,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontFamilyFallback: ['RobotoMono', 'Menlo', 'Consolas'],
          fontSize: 13,
          height: 1.4,
        ),
        decoration: InputDecoration(
          labelText: l10nOf(context).toolMotionMotionScript,
          helperText: l10nOf(context).toolMotionCtrlEnterCompiles,
          alignLabelWithHint: true,
          border: OutlineInputBorder(),
        ),
      ),
    );
  }

  List<Widget> _editorFooter() {
    final lineNo = _error == null ? null : errorLineNumber(_error!);
    return [
      const SizedBox(height: 10),
      Row(
        children: [
          FilledButton.icon(
            key: const Key('motion_compile_btn'),
            onPressed: _compile,
            icon: const Icon(PIcons.bolt_rounded),
            label: Text(l10nOf(context).toolMotionCompile),
          ),
          const SizedBox(width: 12),
          if (_error == null && _spec != null)
            Flexible(
              child: Text(
                l10nOf(context).toolMotionReady(_secs(_player.duration)),
                style: TextStyle(color: AppTheme.success),
              ),
            ),
        ],
      ),
      if (_error != null)
        Semantics(
          liveRegion: true,
          child: Container(
            key: const Key('motion_error'),
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.error.withAlpha(28),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.error.withAlpha(140)),
            ),
            child: Row(
              children: [
                Icon(PIcons.error_outline_rounded, color: AppTheme.error),
                const SizedBox(width: 8),
                if (lineNo != null) ...[
                  ActionChip(
                    label: Text(l10nOf(context).toolMotionLine(lineNo)),
                    tooltip: l10nOf(context).toolMotionGoToLine(lineNo),
                    onPressed: () => _jumpToLine(lineNo),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    _error!,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      for (final w in _warnings)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Icon(
                PIcons.warning_amber_rounded,
                size: 18,
                color: AppTheme.warning,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(w)),
              if (errorLineNumber(w) case final n?)
                TextButton(
                  onPressed: () => _jumpToLine(n),
                  child: Text(l10nOf(context).toolMotionLine(n)),
                ),
            ],
          ),
        ),
      const SizedBox(height: 6),
      ExpansionTile(
        key: const Key('motion_cheatsheet'),
        tilePadding: EdgeInsets.zero,
        title: Text(l10nOf(context).toolMotionScriptCheatSheet),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                kMotionCheatSheet,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _preview() {
    return ListenableBuilder(
      listenable: _player,
      builder: (context, _) {
        final spec = _player.spec;
        if (spec == null) {
          return AspectRatio(
            aspectRatio: 9 / 16,
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Text(
                l10nOf(context).toolMotionCompileTheScriptToPreviewIt,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
          );
        }
        return Semantics(
          container: true,
          label: _recording
              ? l10nOf(context).toolMotionPreviewRecordingPlanetsAreButtonsThatAddTool
              : l10nOf(context).toolMotionVideoPreview,
          child: AspectRatio(
            aspectRatio: spec.width / spec.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: _recording ? AppTheme.error : AppTheme.border,
                  width: _recording ? 2 : 1,
                ),
              ),
              child: ClipRect(
                child: FittedBox(
                  child: SizedBox(
                    width: spec.width.toDouble(),
                    height: spec.height.toDouble(),
                    child: ProductionStageHost(
                      key: const Key('motion_preview_stage'),
                      frameListenable: _player.frame,
                      staticListenable: _player.staticData,
                      onBodyTap: _recording ? _onBodyTap : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _transport() {
    return ListenableBuilder(
      listenable: _player,
      builder: (context, _) {
        final has = _player.spec != null;
        final dur = _player.duration;
        return Column(
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('motion_play_btn'),
                  tooltip: _player.playing ? l10nOf(context).toolMotionPause : l10nOf(context).toolMotionPlay,
                  onPressed: has ? _player.toggle : null,
                  icon: Icon(
                    _player.playing
                        ? PIcons.pause_rounded
                        : PIcons.play_arrow_rounded,
                  ),
                ),
                IconButton(
                  key: const Key('motion_restart_btn'),
                  tooltip: l10nOf(context).toolMotionBackToStart,
                  onPressed: has ? () => _player.seek(0) : null,
                  icon: const Icon(PIcons.replay_rounded),
                ),
                Expanded(
                  child: Slider(
                    key: const Key('motion_scrubber'),
                    value: _player.position.clamp(0.0, dur <= 0 ? 1.0 : dur),
                    max: dur <= 0 ? 1.0 : dur,
                    onChanged: has ? _player.seek : null,
                    label: _secs(_player.position),
                    semanticFormatterCallback: (v) =>
                        l10nOf(context).toolMotionPositionOf(_secs(v), _secs(dur)),
                  ),
                ),
                IconButton(
                  key: const Key('motion_loop_btn'),
                  tooltip: _player.loop ? l10nOf(context).toolMotionLoopOn : l10nOf(context).toolMotionLoopOff,
                  isSelected: _player.loop,
                  onPressed: () => setState(() => _player.loop = !_player.loop),
                  icon: Icon(
                    PIcons.replay_rounded,
                    color: _player.loop ? AppTheme.secondary : null,
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: ExcludeSemantics(
                child: Text(
                  '${_player.position.toStringAsFixed(1)} / ${dur.toStringAsFixed(1)} s',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _recordSection() {
    final has = _spec != null || _player.spec != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              key: const Key('motion_record_btn'),
              onPressed: has || ParabolaBridge.isAvailable
                  ? (_recording ? _stopRecording : _startRecording)
                  : null,
              icon: Icon(
                _recording
                    ? PIcons.stop_circle_outlined
                    : PIcons.videocam_rounded,
              ),
              label: Text(_recording ? l10nOf(context).toolMotionStopRecording : l10nOf(context).toolMotionRecord),
            ),
            OutlinedButton.icon(
              key: const Key('motion_caption_btn'),
              onPressed: has ? _captionNow : null,
              icon: const Icon(PIcons.text_fields_rounded),
              label: Text(l10nOf(context).toolMotionCaptionAtNow),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _recording
              ? l10nOf(context).toolMotionTapPlanetsOnThePreviewToAddTooltipsAtTheCurr
              : l10nOf(context).toolMotionRecordPlaysFromTheStartEachPlanetYouTapAddsA,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Semantics(
          container: true,
          label: l10nOf(context).toolMotionFactsRecordedTooltipsShow,
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final e in _kRecordFields.entries)
                FilterChip(
                  key: Key('motion_field_${e.key}'),
                  label: Text(switch (e.key) {
                    'sign' => l10nOf(context).toolMotionFieldSign,
                    'degree' => l10nOf(context).toolMotionFieldDegree,
                    'house' => l10nOf(context).toolMotionFieldHouse,
                    'rx' => l10nOf(context).toolMotionFieldRetrograde,
                    'speed' => l10nOf(context).toolMotionFieldSpeed,
                    'aspect' => l10nOf(context).toolMotionFieldAspect,
                    'orb' => l10nOf(context).toolMotionFieldOrb,
                    _ => e.value,
                  }),
                  selected: _recordFields.contains(e.key),
                  onSelected: (on) => setState(
                    () => on
                        ? _recordFields.add(e.key)
                        : _recordFields.remove(e.key),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('motion_record_text'),
          controller: _recordText,
          decoration: InputDecoration(
            labelText: l10nOf(context).toolMotionCustomTextOptional,
            helperText: l10nOf(context).toolMotionUsedInsteadOfTheFactsAboveAndForCaptions,
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        if (_lastRecorded != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Added: $_lastRecorded',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _actions() {
    final has = _player.spec != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('motion_play_clean_btn'),
              onPressed: has ? _playClean : null,
              icon: const Icon(PIcons.play_circle_fill_rounded),
              label: Text(l10nOf(context).toolMotionPlayClean),
            ),
            if (_isDesktop)
              OutlinedButton.icon(
                key: const Key('motion_export_btn'),
                onPressed: has && !_exporting ? _export : null,
                icon: _exporting
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(PIcons.file_download_outlined),
                label: Text(_exporting ? l10nOf(context).toolMotionExporting : l10nOf(context).toolMotionExportVideo),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (!_isDesktop)
          Text(
            l10nOf(context).toolMotionScreenRecorderHint,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
        if (_exportStatus != null)
          Semantics(
            liveRegion: true,
            child: SelectableText(
              _exportStatus!,
              key: const Key('motion_export_status'),
            ),
          ),
      ],
    );
  }
}

/// Chrome-free full-screen playback with a 3-2-1 countdown, for the OS
/// screen recorder. Tap or press Escape to exit.
class _CleanPlaybackPage extends StatefulWidget {
  final MotionFrameBuilder builder;
  final bool loop;

  const _CleanPlaybackPage({required this.builder, required this.loop});

  @override
  State<_CleanPlaybackPage> createState() => _CleanPlaybackPageState();
}

class _CleanPlaybackPageState extends State<_CleanPlaybackPage>
    with SingleTickerProviderStateMixin {
  late final MotionPlayer _player;
  Timer? _timer;
  int _countdown = 3;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _player =
        MotionPlayer(
            vsync: this,
            onOverlayShown: (s) {
              if (mounted) announceForAccessibility(context, s);
            },
          )
          ..loop = widget.loop
          ..load(widget.builder);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _countdown--);
      if (_countdown <= 0) {
        t.cancel();
        _player.play();
      } else {
        announceForAccessibility(context, '$_countdown');
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        announceForAccessibility(
          context,
          l10nOf(context).toolMotionCleanPlaybackStartsIn3TapAnywhereToExit,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.builder.spec;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        skipTraversal: true, // holds the keys for the page; not a stop itself
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Semantics(
          button: true,
          label: l10nOf(context).toolMotionCleanPlaybackTapToExit,
          child: GestureDetector(
            key: const Key('motion_clean_exit'),
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: FittedBox(
                    child: SizedBox(
                      width: spec.width.toDouble(),
                      height: spec.height.toDouble(),
                      child: ProductionStageHost(
                        frameListenable: _player.frame,
                        staticListenable: _player.staticData,
                      ),
                    ),
                  ),
                ),
                if (_countdown > 0)
                  Center(
                    child: ExcludeSemantics(
                      child: Text(
                        '$_countdown',
                        style: TextStyle(
                          fontSize: 120,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.secondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
