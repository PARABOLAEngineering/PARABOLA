import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Full-featured Developer Console gated behind Developer Options:
/// - Tab 0: `Intent Bus & Debug` (Diagnostics, Flight Recorder, upgraded Intent Console + Autocomplete)
/// - Tab 1: `PowerGlove Studio` (`powerglove-v1` editor, mobile syntax chips, autocomplete, live validator, `Run & Open in Case` -> `.pcalc.json`)
class AphelionConsoleScreen extends StatefulWidget {
  final int initialTab;
  final String? initialScript;
  final String? targetCaseId;

  const AphelionConsoleScreen({
    super.key,
    this.initialTab = 0,
    this.initialScript,
    this.targetCaseId,
  });

  @override
  State<AphelionConsoleScreen> createState() => _AphelionConsoleScreenState();
}

class _AphelionConsoleScreenState extends State<AphelionConsoleScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _argsApplied = false;

  // Tab 0: Intent Bus & Debug
  final TextEditingController _intentController =
      TextEditingController(text: 'GetCurrentSky');
  bool _diagLoading = true;
  bool _fromDaemon = false;
  Map<String, dynamic> _metrics = const {};
  List<Map<String, dynamic>> _flightEntries = const [];
  String _intentOutput = '';
  List<Map<String, dynamic>> _intentCompletions = const [];

  // Tab 1: PowerGlove Studio
  static const String _defaultScript =
      'TITLE "Saturn-Pluto Conjunct Study"\n'
      'SCAN FROM 2020-01-01 TO 2020-03-01 STEP 2d WHERE aspect(Saturn, Pluto, 0, 2.0)';

  final TextEditingController _scriptController =
      TextEditingController(text: _defaultScript);
  final TextEditingController _calcTitleController = TextEditingController();
  Timer? _validateDebounce;
  Map<String, dynamic>? _validationReport;
  List<Map<String, dynamic>> _scriptCompletions = const [];
  List<Map<String, dynamic>> _recipes = const [];
  List<Map<String, dynamic>> _cases = const [];
  String? _selectedCaseId;
  bool _runningScript = false;
  Map<String, dynamic>? _dryRunResult;
  String? _scriptError;

  static const List<String> _mobileSyntaxChips = [
    'TITLE ""',
    'SCAN FROM 2020-01-01 TO 2020-12-31 STEP 2d WHERE ',
    'SAMPLE FROM 2026-01-01 TO 2026-06-01 STEP 5d COMPUTE ',
    'COMPARE ACROSS ',
    'COMPARE WITH ',
    'aspect(Saturn, Pluto, 0, 2.0)',
    'in_sign(Sun, Aries)',
    'retrograde(Mercury)',
    'AND ',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    if (widget.initialScript != null && widget.initialScript!.trim().isNotEmpty) {
      _scriptController.text = widget.initialScript!;
    }
    _selectedCaseId = widget.targetCaseId;
    _intentController.addListener(_updateIntentCompletions);
    _scriptController.addListener(_onScriptEdited);
    _loadInitialData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsApplied) return;
    _argsApplied = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final rawTab = args['initialTab'];
      final tabIdx = rawTab == 'script' || rawTab == 1 ? 1 : (rawTab is int ? rawTab.clamp(0, 1) : null);
      if (tabIdx != null && tabIdx != _tabController.index) {
        _tabController.animateTo(tabIdx);
      }
      final script = args['initialScript'] as String?;
      if (script != null && script.trim().isNotEmpty) {
        _scriptController.text = script;
      }
      final cid = args['caseId'] as String?;
      if (cid != null && cid.isNotEmpty) {
        _selectedCaseId = cid;
      }
    }
  }

  @override
  void dispose() {
    _validateDebounce?.cancel();
    _tabController.dispose();
    _intentController.dispose();
    _scriptController.dispose();
    _calcTitleController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    await _refreshDiagnostics();
    _loadGuideRecipes();
    _loadCases();
    _updateIntentCompletions();
    _validateNow();
    _updateScriptCompletions();
  }

  void _loadGuideRecipes() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      final guide = ParabolaBridge().getScriptLanguageGuide();
      final list = (guide?['recipes'] as List?)
              ?.whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList() ??
          const <Map<String, dynamic>>[];
      if (mounted) setState(() => _recipes = list);
    } catch (_) {}
  }

  void _loadCases() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      final list = ParabolaBridge().listCases();
      if (mounted) setState(() => _cases = list);
    } catch (_) {}
  }

  Future<void> _refreshDiagnostics() async {
    if (mounted) setState(() => _diagLoading = true);
    try {
      final client = DaemonClient();
      final diagRes = await client.dispatchWithFallback('GetDiagnostics');
      final frRes = await client.dispatchWithFallback('GetFlightRecord');

      final metrics =
          (diagRes.result?['Diagnostics']?['metrics'] as Map?)
              ?.cast<String, dynamic>() ??
          const {};
      final entries =
          ((frRes.result?['FlightRecord']?['entries'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();

      if (mounted) {
        setState(() {
          _fromDaemon = diagRes.fromDaemon;
          _metrics = metrics;
          _flightEntries = entries.reversed.take(25).toList();
          _diagLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _diagLoading = false;
          _intentOutput = 'Diagnostics unavailable: $e';
        });
      }
    }
  }

  String _currentPrefix(TextEditingController ctrl) {
    final text = ctrl.text;
    final pos = ctrl.selection.baseOffset.clamp(0, text.length);
    var start = pos;
    while (start > 0 && !RegExp(r'[\s(,)]').hasMatch(text[start - 1])) {
      start--;
    }
    return text.substring(start, pos);
  }

  void _insertToken(TextEditingController ctrl, String token) {
    final text = ctrl.text;
    final sel = ctrl.selection;
    final pos = (sel.isValid ? sel.baseOffset : text.length).clamp(0, text.length);
    var start = pos;
    while (start > 0 && !RegExp(r'[\s(,)]').hasMatch(text[start - 1])) {
      start--;
    }
    final nextText = text.replaceRange(start, pos, token);
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  void _updateIntentCompletions() {
    if (!ParabolaBridge.isAvailable) return;
    final prefix = _currentPrefix(_intentController);
    try {
      final items = ParabolaBridge().getScriptCompletions(
        prefix: prefix,
        context: 'intent',
      );
      if (mounted) setState(() => _intentCompletions = items.take(8).toList());
    } catch (_) {}
  }

  void _onScriptEdited() {
    _updateScriptCompletions();
    _validateDebounce?.cancel();
    _validateDebounce = Timer(const Duration(milliseconds: 180), _validateNow);
  }

  void _updateScriptCompletions() {
    if (!ParabolaBridge.isAvailable) return;
    final prefix = _currentPrefix(_scriptController);
    try {
      final items = ParabolaBridge().getScriptCompletions(
        prefix: prefix,
        context: 'script',
      );
      if (mounted) setState(() => _scriptCompletions = items.take(10).toList());
    } catch (_) {}
  }

  void _validateNow() {
    if (!ParabolaBridge.isAvailable) return;
    try {
      final rep =
          ParabolaBridge().validateParabolaScript(_scriptController.text);
      if (mounted) setState(() => _validationReport = rep);
    } catch (_) {}
  }

  Future<void> _executeRawIntent() async {
    final expr = _intentController.text.trim();
    if (expr.isEmpty) return;
    final client = DaemonClient();
    dynamic payload = expr;
    if (expr.startsWith('{')) {
      try {
        payload = jsonDecode(expr);
      } catch (e) {
        setState(() => _intentOutput = 'Invalid JSON intent: $e');
        return;
      }
    }
    final res = await client.dispatchWithFallback(payload);
    setState(() {
      _fromDaemon = res.fromDaemon;
      _intentOutput = const JsonEncoder.withIndent('  ').convert(res.result);
    });
    _refreshDiagnostics();
  }

  Future<void> _dryRunScript() async {
    setState(() {
      _runningScript = true;
      _scriptError = null;
    });
    try {
      final res = ParabolaBridge().runParabolaScript(
        script: _scriptController.text,
      );
      if (mounted) {
        setState(() {
          _dryRunResult = res;
          _runningScript = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _scriptError = '$e';
          _runningScript = false;
        });
      }
    }
  }

  Future<void> _runAndOpenInCase() async {
    setState(() {
      _runningScript = true;
      _scriptError = null;
    });
    try {
      final saved = ParabolaBridge().runScriptToCase(
        script: _scriptController.text,
        caseId: _selectedCaseId,
        calcTitle: _calcTitleController.text.trim().isEmpty
            ? null
            : _calcTitleController.text.trim(),
      );
      final savedCase = (saved['case'] as Map?)?.cast<String, dynamic>();
      final calc = (saved['calculation'] as Map?)?.cast<String, dynamic>();
      if (savedCase == null) {
        throw StateError('Missing case response from RunScriptToCase.');
      }
      if (!mounted) return;
      setState(() => _runningScript = false);
      await Navigator.pushNamed(
        context,
        '/case_workspace',
        arguments: {
          'caseId': savedCase['id'],
          'caseTitle': savedCase['title'],
          'initialTab': 'calculations',
          if (calc != null) 'focusCalculationId': calc['id'],
        },
      );
      _loadCases();
    } catch (e) {
      if (mounted) {
        setState(() {
          _scriptError = '$e';
          _runningScript = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final devEnabled = AppThemeController.instance.developerOptionsEnabled;
    if (!devEnabled) {
      return Scaffold(
        appBar: AppBar(title: Text(l10nOf(context).toolConsoleDeveloperConsole)),
        body: Center(
          // Scrolls when large text makes the message taller than the screen.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PIcons.lock_outline_rounded,
                    size: 48, color: AppTheme.textMuted),
                const SizedBox(height: 12),
                Text(
                  l10nOf(context).toolConsoleDeveloperOptionsRequired,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10nOf(context).toolConsoleEnableDeveloperOptionsInThemesAccessibilityA,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10nOf(context).actionBack),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10nOf(context).toolConsoleAphelionDeveloperConsole),
        actions: [
          const LanguageQuickToggleButton(),
          TextButton.icon(
            key: const Key('console_open_script_guide_btn'),
            onPressed: () async {
              final chosenScript =
                  await Navigator.pushNamed(context, '/script_guide');
              if (chosenScript is String &&
                  chosenScript.trim().isNotEmpty &&
                  mounted) {
                setState(() {
                  _scriptController.text = chosenScript;
                  _tabController.animateTo(1);
                });
              }
            },
            icon: const Icon(PIcons.menu_book_rounded, size: 17),
            label: Text(l10nOf(context).toolConsoleLanguageGuide),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              key: Key('console_tab_debug'),
              icon: Icon(PIcons.bug_report_outlined, size: 17),
              text: l10nOf(context).toolConsoleIntentBusDebug,
            ),
            Tab(
              key: Key('console_tab_scripting'),
              icon: Icon(PIcons.code_rounded, size: 17),
              text: 'PowerGlove Studio',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildIntentDebugTab(),
          _buildScriptingStudioTab(),
        ],
      ),
    );
  }

  Widget _buildIntentDebugTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Chip(
              label: Text(
                _fromDaemon ? l10nOf(context).toolConsoleConnectedApheliond : l10nOf(context).toolConsoleInProcessFfi,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _fromDaemon ? AppTheme.success : AppTheme.primaryText,
                ),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: l10nOf(context).toolConsoleRefreshDiagnostics,
              onPressed: _refreshDiagnostics,
              icon: const Icon(PIcons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (_intentCompletions.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _intentCompletions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final item = _intentCompletions[idx];
                return ActionChip(
                  label: Text('${item['label']}',
                      style: const TextStyle(fontSize: 11)),
                  onPressed: () =>
                      _insertToken(_intentController, '${item['insertText']}'),
                );
              },
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('intent_console_input'),
          controller: _intentController,
          minLines: 4,
          maxLines: 8,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: InputDecoration(
            labelText: l10nOf(context).toolConsoleAphelionIntentExpressionOrJsonCommand,
            hintText: 'GetChartAnalysis(2451545.0, 51.5, -0.1, "W")',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                key: const Key('intent_console_run_btn'),
                onPressed: _executeRawIntent,
                icon: const Icon(PIcons.play_arrow_rounded),
                label: Text(l10nOf(context).toolConsoleExecuteIntent),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => setState(() => _intentOutput = ''),
              child: Text(l10nOf(context).actionClear),
            ),
          ],
        ),
        if (_intentOutput.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: SelectableText(
              _intentOutput,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (!_diagLoading && _metrics.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            l10nOf(context).toolConsoleRuntimeMetrics,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _metrics.entries
                .map((e) => Chip(label: Text('${e.key}: ${e.value}')))
                .toList(),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              l10nOf(context).toolConsoleFlightRecorder(_flightEntries.length),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppTheme.text,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () async {
                await DaemonClient()
                    .dispatchWithFallback('ClearFlightRecord');
                _refreshDiagnostics();
              },
              child: Text(l10nOf(context).toolConsoleClearRecorder),
            ),
          ],
        ),
        for (final fr in _flightEntries)
          ListTile(
            dense: true,
            title: Text(
              '${fr['operation']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
            subtitle: Text('${fr['status']} • ${fr['duration_us']} µs',
                style: const TextStyle(fontSize: 10)),
          ),
      ],
    );
  }

  Widget _buildScriptingStudioTab() {
    final valid = _validationReport?['valid'] != false;
    final stepsEst = (_validationReport?['estimatedSteps'] as num?)?.toInt() ?? 0;
    final diags = (_validationReport?['diagnostics'] as List?)
            ?.whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList() ??
        const <Map<String, dynamic>>[];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_recipes.isNotEmpty)
          DropdownButtonFormField<String>(
            key: const Key('script_recipe_dropdown'),
            isExpanded: true,
            decoration: InputDecoration(
              labelText: l10nOf(context).toolConsoleLoadRecipeExample,
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: _recipes
                .map((r) => DropdownMenuItem<String>(
                      value: r['script'] as String?,
                      child: Text(
                        '${r['title']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: (script) {
              if (script != null && script.isNotEmpty) {
                setState(() => _scriptController.text = script);
              }
            },
          ),
        const SizedBox(height: 10),
        Text(
          l10nOf(context).toolConsoleQuickSyntaxTokensMobileFriendly,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppTheme.textMuted,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _mobileSyntaxChips.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final tok = _mobileSyntaxChips[idx];
              return ActionChip(
                label: Text(tok.trim(), style: const TextStyle(fontSize: 11)),
                onPressed: () {
                  final pos = _scriptController.selection.isValid
                      ? _scriptController.selection.baseOffset
                      : _scriptController.text.length;
                  final t = _scriptController.text;
                  _scriptController.value = TextEditingValue(
                    text: t.replaceRange(pos, pos, tok),
                    selection: TextSelection.collapsed(offset: pos + tok.length),
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        if (_scriptCompletions.isNotEmpty) ...[
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _scriptCompletions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final item = _scriptCompletions[idx];
                return ActionChip(
                  key: Key('script_autocomplete_${item['label']}'),
                  avatar: Icon(PIcons.auto_awesome,
                      size: 14, color: AppTheme.secondary),
                  label: Text('${item['label']}',
                      style: const TextStyle(fontSize: 11)),
                  onPressed: () =>
                      _insertToken(_scriptController, '${item['insertText']}'),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          key: const Key('script_studio_editor'),
          controller: _scriptController,
          minLines: 8,
          maxLines: 16,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
          decoration: const InputDecoration(
            labelText: 'PARABOLA PowerGlove (powerglove-v1)',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          key: const Key('script_validation_banner'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: (valid ? AppTheme.success : AppTheme.error)
                .withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (valid ? AppTheme.success : AppTheme.error)
                  .withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                valid
                    ? l10nOf(context).toolConsoleSyntaxValid('$stepsEst')
                    : l10nOf(context).toolConsoleDiagnostics(diags.length, '$stepsEst'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: valid ? AppTheme.success : AppTheme.error,
                ),
              ),
              for (final d in diags.take(4))
                Text(
                  'L${d['line']}:${d['column']} [${d['severity']}] ${d['message']}',
                  style: TextStyle(fontSize: 11, color: AppTheme.text),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String?>(
                key: const Key('script_target_case_dropdown'),
                isExpanded: true,
                initialValue: _cases.any((c) => c['id'] == _selectedCaseId)
                    ? _selectedCaseId
                    : null,
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolConsoleTargetCasePcalcJson,
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      l10nOf(context).toolConsoleCreateNewCaseAutomatically,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ..._cases.map(
                    (c) => DropdownMenuItem<String?>(
                      value: c['id'] as String?,
                      child: Text(
                        '${c['title']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _selectedCaseId = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _calcTitleController,
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolConsoleTitleOpt,
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('script_dry_run_btn'),
                onPressed: _runningScript ? null : _dryRunScript,
                icon: const Icon(PIcons.preview_rounded, size: 17),
                label: Text(l10nOf(context).toolConsoleDryRunPreview),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                key: const Key('script_run_and_open_case_btn'),
                onPressed: _runningScript ? null : _runAndOpenInCase,
                icon: const Icon(PIcons.play_circle_fill_rounded, size: 18),
                label: Text(_runningScript
                    ? l10nOf(context).toolConsoleCalculating
                    : l10nOf(context).toolConsoleRunOpenInCase),
              ),
            ),
          ],
        ),
        if (_scriptError != null) ...[
          const SizedBox(height: 10),
          Text(_scriptError!, style: TextStyle(color: AppTheme.error)),
        ],
        if (_dryRunResult != null) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('script_dry_run_card'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_dryRunResult!['title']} — ${_dryRunResult!['hitCount']} hits in ${_dryRunResult!['durationMs']} ms',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                      PrintButton(
                        key: const Key('script_dry_run_print_btn'),
                        job: (l) => calculationJob(l, _dryRunResult!),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_dryRunResult!['summary']}',
                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
