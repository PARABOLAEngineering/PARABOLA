import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/assistant_extract_service.dart';
import '../services/case_tab_session.dart';
import '../services/platform_service.dart';
import '../services/report_service.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/import_case_disposition_dialog.dart';
import '../widgets/report_problem_sheet.dart';

/// Universal Rival Chart Mass Importer & AI/Webpage Birth Data Extractor.
/// Supports:
/// - Files & databases (Janus `.chd`, AstroDataBank `.xml`/`.json`, Quick*Chart `.qck`,
///   AAF `.aaf`, Astrolog `.as`, ZET `.zbs`, Solar Fire / Astro Gold, CSV / TSV / JSON)
/// - Pasted URLs / raw chart text / `parabola://v1/cast` deep links
/// - Gemini BYOK multimodal webpage/screenshot extraction + copyable Assistant prompt
///   and OS share/assistant intents.
///
/// Smart Routing Rule:
/// - **1 chart** extracted (with `smart` mode): opens directly in a chart tab as
///   an **unsaved** chart with a clear Save button (unless a target Case is chosen).
/// - **2+ charts** extracted: batch-saves into an `"Import Inbox — ..."` Case (or
///   selected target Case / One Case per Chart) so the user can sort them post-hoc.
class MassImportScreen extends StatefulWidget {
  const MassImportScreen({super.key});

  @override
  State<MassImportScreen> createState() => _MassImportScreenState();
}

class _MassImportScreenState extends State<MassImportScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _filePathCtrl = TextEditingController();
  final TextEditingController _pasteCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _geminiKeyCtrl = TextEditingController();
  final TextEditingController _inboxTitleCtrl = TextEditingController();

  bool _routeInitialized = false;
  bool _busy = false;
  String? _errorText;
  String _selectedFormatHint = 'auto';
  String _commitMode = 'smart'; // 'smart' | 'inbox' | 'existing_case' | 'one_case_per_chart'
  String? _targetCaseId;
  String _geminiModel = 'gemini-2.5-flash';
  bool _persistGeminiKey = true;

  List<Map<String, dynamic>> _formats = const [];
  List<Map<String, dynamic>> _existingCases = const [];
  List<PickedMediaFile> _pickedFiles = const [];
  PickedMediaFile? _pickedScreenshot;

  // Preview state
  bool _showingPreview = false;
  String? _previewFormatDetected;
  String? _previewSourceLabel;
  List<Map<String, dynamic>> _previewEntries = const [];
  List<String> _previewWarnings = const [];

  // Raw payload retained for CommitChartImport
  String? _lastFilePath;
  List<String> _batchFilePaths = const [];
  String? _lastRawText;
  String? _lastFormatHint;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging && _showingPreview) {
        setState(() => _showingPreview = false);
      }
    });
    _loadMetadata();
  }

  Future<void> _loadMetadata() async {
    if (ParabolaBridge.isAvailable) {
      try {
        _formats = ParabolaBridge().listImportFormats();
        _existingCases = ParabolaBridge().listCases();
        if (_existingCases.isNotEmpty) {
          _targetCaseId ??= _existingCases.first['id'] as String?;
        }
      } catch (_) {}
    }
    final savedKey = await AssistantExtractService.instance.loadApiKey();
    if (!mounted) return;
    setState(() {
      if (savedKey != null && savedKey.isNotEmpty) {
        _geminiKeyCtrl.text = savedKey;
      }
      _geminiModel = AssistantExtractService.instance.selectedModel;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeInitialized) return;
    _routeInitialized = true;

    final raw = ModalRoute.of(context)?.settings.arguments;
    if (raw is! Map) return;
    final args = raw.cast<String, dynamic>();

    final targetId = (args['targetCaseId'] as String?)?.trim();
    if (targetId != null && targetId.isNotEmpty) {
      _targetCaseId = targetId;
      _commitMode = 'existing_case';
    }

    final initialTab = (args['initialTabIndex'] as num?)?.toInt();
    if (initialTab != null && initialTab >= 0 && initialTab < 3) {
      _tabController.index = initialTab;
    }

    final initialText = (args['initialText'] as String?)?.trim();
    final initialFiles = args['initialFiles'];
    if (initialText != null && initialText.isNotEmpty) {
      _pasteCtrl.text = initialText;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _previewText(initialText, sourceLabel: 'Shared / Assistant Input');
      });
    } else if (initialFiles is List && initialFiles.isNotEmpty) {
      final parsed = initialFiles
          .whereType<PickedMediaFile>()
          .toList();
      if (parsed.isNotEmpty) {
        _pickedFiles = parsed;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _previewPickedFiles(parsed);
        });
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _filePathCtrl.dispose();
    _pasteCtrl.dispose();
    _urlCtrl.dispose();
    _geminiKeyCtrl.dispose();
    _inboxTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    final files = await ParabolaPlatformService.instance
        .pickChartFiles(allowMultiple: true);
    if (!mounted || files.isEmpty) return;
    setState(() {
      _pickedFiles = files;
      if (files.length == 1) {
        _filePathCtrl.text = files.first.path;
      }
    });
    await _previewPickedFiles(files);
  }

  Future<void> _previewPickedFiles(List<PickedMediaFile> files) async {
    if (files.isEmpty) return;
    if (!ParabolaBridge.isAvailable) {
      setState(() {
        _errorText = l10nOf(context).caseImportNativeMissing;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final aggregatedEntries = <Map<String, dynamic>>[];
      final aggregatedWarnings = <String>[];
      final detectedFormats = <String>{};
      final paths = <String>[];

      for (final f in files) {
        paths.add(f.path);
        final batch = ParabolaBridge().previewChartImport(
          filePath: f.path,
          fileName: f.name,
          formatHint: _selectedFormatHint == 'auto' ? null : _selectedFormatHint,
        );
        if (batch != null) {
          final fmt = (batch['formatDetected'] as String?) ?? '';
          if (fmt.isNotEmpty) detectedFormats.add(fmt);
          final entries = (batch['entries'] as List?)
                  ?.whereType<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList() ??
              const [];
          aggregatedEntries.addAll(entries);
          final warns = (batch['warnings'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [];
          aggregatedWarnings.addAll(warns);
        }
      }

      if (!mounted) return;
      setState(() {
        _batchFilePaths = paths;
        _lastFilePath = paths.length == 1 ? paths.first : null;
        _lastRawText = null;
        _lastFormatHint =
            _selectedFormatHint == 'auto' ? null : _selectedFormatHint;
        _previewEntries = aggregatedEntries;
        _previewWarnings = aggregatedWarnings;
        _previewFormatDetected = detectedFormats.join(', ');
        _previewSourceLabel = paths.length == 1
            ? files.first.name
            : l10nOf(context).caseImportSelectedFiles(files.length);
        _showingPreview = true;
        if (aggregatedEntries.isEmpty) {
          _errorText = l10nOf(context).caseImportNoChartsInFiles;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _errorText = l10nOf(context).caseImportPreviewFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewSinglePath() async {
    final p = _filePathCtrl.text.trim();
    if (p.isEmpty) {
      setState(() => _errorText = l10nOf(context).caseImportEnterPath);
      return;
    }
    final f = File(p);
    await _previewPickedFiles([
      PickedMediaFile(
        path: p,
        name: p.split(Platform.pathSeparator).last,
        sizeBytes: f.existsSync() ? f.lengthSync() : 0,
        mimeType: inferMimeTypeFromPath(p),
      ),
    ]);
  }

  Future<void> _previewText(
    String rawText, {
    String sourceLabel = 'Pasted Chart Data',
    bool useExtract = false,
  }) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = l10nOf(context).caseImportPasteFirst);
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      Map<String, dynamic>? batch;
      if (ParabolaBridge.isAvailable) {
        batch = useExtract
            ? ParabolaBridge().extractChartsFromText(
                text: trimmed,
                sourceHint: sourceLabel,
              )
            : ParabolaBridge().previewChartImport(
                rawText: trimmed,
                formatHint:
                    _selectedFormatHint == 'auto' ? null : _selectedFormatHint,
              );
      } else {
        batch = _offlineDartPreviewFallback(trimmed);
      }

      if (!mounted) return;
      final entries = (batch?['entries'] as List?)
              ?.whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList() ??
          const <Map<String, dynamic>>[];
      final warns = (batch?['warnings'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      setState(() {
        _batchFilePaths = const [];
        _lastFilePath = null;
        _lastRawText = trimmed;
        _lastFormatHint =
            _selectedFormatHint == 'auto' ? null : _selectedFormatHint;
        _previewEntries = entries;
        _previewWarnings = warns;
        _previewFormatDetected =
            (batch?['formatDetected'] as String?) ?? 'smart_text';
        _previewSourceLabel = sourceLabel;
        _showingPreview = true;
        if (entries.isEmpty) {
          _errorText = l10nOf(context).caseImportNoDateRows;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _errorText = l10nOf(context).caseImportParseFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic>? _offlineDartPreviewFallback(String text) {
    // Graceful minimal fallback only when FFI shared library isn't built in test env.
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map && decoded['charts'] is List) {
        final entries = (decoded['charts'] as List)
            .whereType<Map>()
            .map((c) => c.cast<String, dynamic>())
            .map((c) => {
                  'label': '${c['name'] ?? 'Chart'} — Natal',
                  'subjectName': c['name'] ?? 'Chart',
                  'role': c['role'] ?? 'natal',
                  'category': c['category'] ?? 'person',
                  'year': c['year'] ?? 2000,
                  'month': c['month'] ?? 1,
                  'day': c['day'] ?? 1,
                  'timeType': c['timeType'] ?? 'EXACT',
                  'timeStr': c['timeStr'],
                  'locationName': c['locationName'],
                  'lat': c['lat'],
                  'lon': c['lon'],
                  'hsys': c['hsys'] ?? 'W',
                  'sourceFormat': 'parabola_extract_v1',
                })
            .toList();
        return {
          'formatDetected': 'parabola_extract_v1',
          'entries': entries,
          'warnings': const <String>[],
        };
      }
    } catch (_) {}
    return null;
  }

  Future<void> _fetchUrlAndExtract({bool useGemini = false}) async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _errorText = l10nOf(context).caseImportEnterUrl);
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final htmlOrText =
          await AssistantExtractService.instance.fetchWebpageText(url);
      if (!mounted) return;
      if (useGemini) {
        final out = await AssistantExtractService.instance.extractWithGemini(
          apiKey: _geminiKeyCtrl.text.trim(),
          model: _geminiModel,
          text: htmlOrText,
          pageUrl: url,
        );
        _pasteCtrl.text = out.rawJsonText;
        await _previewText(
          out.rawJsonText,
          sourceLabel: '${out.providerLabel} • $url',
        );
      } else {
        await _previewText(
          htmlOrText,
          sourceLabel: url,
          useExtract: true,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorText = l10nOf(context).caseImportUrlFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickScreenshotForGemini() async {
    final files = await ParabolaPlatformService.instance.pickMediaFiles(
      allowMultiple: false,
      mimeTypes: const ['image/*'],
    );
    if (!mounted || files.isEmpty) return;
    setState(() => _pickedScreenshot = files.first);
  }

  Future<void> _runGeminiExtraction() async {
    final key = _geminiKeyCtrl.text.trim();
    await AssistantExtractService.instance
        .saveApiKey(key, persist: _persistGeminiKey);
    AssistantExtractService.instance.selectedModel = _geminiModel;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      Uint8List? imageBytes;
      if (_pickedScreenshot != null) {
        final f = File(_pickedScreenshot!.path);
        if (f.existsSync()) {
          imageBytes = await f.readAsBytes();
        }
      }
      final out = await AssistantExtractService.instance.extractWithGemini(
        apiKey: key,
        model: _geminiModel,
        text: _pasteCtrl.text.trim().isNotEmpty ? _pasteCtrl.text.trim() : null,
        imageBytes: imageBytes,
        imageMimeType: _pickedScreenshot?.mimeType,
        pageUrl: _urlCtrl.text.trim().isNotEmpty ? _urlCtrl.text.trim() : null,
      );
      _pasteCtrl.text = out.rawJsonText;
      await _previewText(
        out.rawJsonText,
        sourceLabel: out.providerLabel,
      );
    } catch (e) {
      if (mounted) setState(() => _errorText = l10nOf(context).caseImportGeminiFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyAssistantPrompt() async {
    final prompt = AssistantExtractService.instance.buildAssistantTaskPrompt(
      sourceHint: _urlCtrl.text.trim().isNotEmpty ? _urlCtrl.text.trim() : null,
    );
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10nOf(context).caseImportPromptCopied)),
    );
  }

  /// Opens the report-a-problem sheet pre-filled with import context so the
  /// maintainer can tell which program the chart came from and, if the user
  /// is comfortable, receive the source file. Import details are copied to the
  /// clipboard so they can be pasted into the report message.
  Future<void> _reportImportIssue() async {
    final entries = _previewEntries;
    final sourceLabel = _previewSourceLabel ?? 'Import';
    final formats = <String>{};
    for (final e in entries) {
      final f = e['sourceFormat'] as String?;
      if (f != null && f.isNotEmpty) formats.add(f);
    }
    final firstPath =
        _batchFilePaths.isNotEmpty ? _batchFilePaths.first : _lastFilePath;

    final details = StringBuffer(
      'Chart import issue\n'
      'Source: $sourceLabel\n'
      'Format(s): ${formats.isNotEmpty ? formats.join(", ") : "unknown"}\n'
      'Charts: ${entries.length}\n'
      '${firstPath != null ? 'File: $firstPath\n' : ''}',
    );
    await Clipboard.setData(ClipboardData(text: details.toString()));

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10nOf(context).caseImportDetailsCopied),
        duration: const Duration(seconds: 3),
      ),
    );
    await showReportProblemSheet(
      context,
      initialKind: ReportKind.problem,
      includeErrors: true,
    );
  }

  Future<void> _commitImport() async {
    if (_previewEntries.isEmpty) return;

    // Smart Single-Chart Open (unsaved chart tab with Save button)
    if (_previewEntries.length == 1 &&
        _commitMode == 'smart' &&
        (_targetCaseId == null || _commitMode != 'existing_case')) {
      _openSingleDraftUnsaved(_previewEntries.first);
      return;
    }

    // Multi-chart imports: ask how the user wants to file the charts into cases.
    ImportDisposition? disposition;
    if (_previewEntries.length > 1 && _commitMode != 'existing_case') {
      disposition = await showImportCaseDispositionDialog(
        context: context,
        entries: _previewEntries,
        existingCases: _existingCases,
        initialMode: _commitMode == 'one_case_per_chart'
            ? ImportDispositionMode.onePerChart
            : (_commitMode == 'inbox'
                ? ImportDispositionMode.dumpAll
                : ImportDispositionMode.chooseCharts),
      );
      if (disposition == null) {
        // User cancelled the disposition dialog — stay on the preview panel.
        return;
      }
    }

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      if (!ParabolaBridge.isAvailable) {
        if (_previewEntries.length == 1) {
          _openSingleDraftUnsaved(_previewEntries.first);
          return;
        }
        throw StateError('Native library not available for batch commit.');
      }

      String? firstInboxCaseId;
      int totalImported = 0;

      bool applyReport(Map<String, dynamic>? report) {
        if (report == null) return false;
        if (report['openedDirectly'] == true && report['primaryDraft'] is Map) {
          _openSingleDraftUnsaved(
            (report['primaryDraft'] as Map).cast<String, dynamic>(),
          );
          return true;
        }
        firstInboxCaseId ??= report['inboxCaseId'] as String?;
        totalImported += (report['importedCount'] as num?)?.toInt() ?? 0;
        return false;
      }

      final effDisposition = disposition ??
          (_commitMode == 'one_case_per_chart'
              ? const ImportDisposition(
                  mode: ImportDispositionMode.onePerChart,
                )
              : (_commitMode == 'inbox'
                  ? ImportDisposition(
                      mode: ImportDispositionMode.dumpAll,
                      dumpAllTitle: _inboxTitleCtrl.text.trim().isNotEmpty
                          ? _inboxTitleCtrl.text.trim()
                          : 'Import Inbox',
                    )
                  : null));

      if (effDisposition != null) {
        switch (effDisposition.mode) {
          case ImportDispositionMode.onePerChart:
            // Every chart gets its own new case.
            if (_batchFilePaths.isNotEmpty) {
              for (final path in _batchFilePaths) {
                final report = ParabolaBridge().commitChartImport(
                  filePath: path,
                  formatHint: _lastFormatHint,
                  mode: 'one_case_per_chart',
                  inboxTitle: null,
                );
                if (applyReport(report)) return;
              }
            } else {
              final report = ParabolaBridge().commitChartImport(
                filePath: _lastFilePath,
                rawText: _lastRawText,
                formatHint: _lastFormatHint,
                mode: 'one_case_per_chart',
              );
              if (applyReport(report)) return;
            }
            break;

          case ImportDispositionMode.dumpAll:
            // All charts into one inbox case.
            if (_batchFilePaths.isNotEmpty) {
              for (final path in _batchFilePaths) {
                final report = ParabolaBridge().commitChartImport(
                  filePath: path,
                  formatHint: _lastFormatHint,
                  mode: 'inbox',
                  targetCaseId: firstInboxCaseId,
                  inboxTitle: effDisposition.dumpAllTitle,
                );
                if (applyReport(report)) return;
              }
            } else {
              final report = ParabolaBridge().commitChartImport(
                filePath: _lastFilePath,
                rawText: _lastRawText,
                formatHint: _lastFormatHint,
                mode: 'inbox',
                targetCaseId: firstInboxCaseId,
                inboxTitle: effDisposition.dumpAllTitle,
              );
              if (applyReport(report)) return;
            }
            break;

          case ImportDispositionMode.chooseCharts:
            await _commitChooseCharts(effDisposition.perChart);
            break;
        }
      } else {
        // existing_case mode (no disposition dialog shown): add all to target.
        if (_batchFilePaths.isNotEmpty) {
          for (final path in _batchFilePaths) {
            final report = ParabolaBridge().commitChartImport(
              filePath: path,
              formatHint: _lastFormatHint,
              mode: 'existing_case',
              targetCaseId: _targetCaseId,
              inboxTitle: _inboxTitleCtrl.text.trim().isNotEmpty
                  ? _inboxTitleCtrl.text.trim()
                  : null,
            );
            if (applyReport(report)) return;
          }
        } else {
          final report = ParabolaBridge().commitChartImport(
            filePath: _lastFilePath,
            rawText: _lastRawText,
            formatHint: _lastFormatHint,
            mode: 'existing_case',
            targetCaseId: _targetCaseId,
            inboxTitle: _inboxTitleCtrl.text.trim().isNotEmpty
                ? _inboxTitleCtrl.text.trim()
                : null,
          );
          if (applyReport(report)) return;
        }
      }

      if (!mounted) return;
      final inboxId = firstInboxCaseId;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            inboxId != null
                ? l10nOf(context).caseImportImportedInbox(totalImported)
                : l10nOf(context).caseImportImported(totalImported),
          ),
        ),
      );

      // Navigate to the most relevant destination.
      if (inboxId != null && inboxId.isNotEmpty) {
        Navigator.pushReplacementNamed(
          context,
          '/case_workspace',
          arguments: {'caseId': inboxId},
        );
      } else if (_targetCaseId != null &&
          _commitMode == 'existing_case') {
        Navigator.pushReplacementNamed(
          context,
          '/case_workspace',
          arguments: {'caseId': _targetCaseId},
        );
      } else {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => _errorText = l10nOf(context).caseImportFailed('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Per-chart destination commit for the "Choose which charts get a case"
  /// disposition. Creates a case for each chart marked 'new', adds joined
  /// charts to another chart's new case, adds charts to existing cases, and
  /// opens unchecked charts as unsaved drafts.
  Future<void> _commitChooseCharts(Map<int, String> perChart) async {
    // Map chart index -> case id for charts that got their own new case.
    final Map<int, String> newCaseByIndex = <int, String>{};
    final List<String> draftTabIds = <String>[];
    String? lastCaseId;

    // Pass 1: create a case for every chart marked 'new'.
    for (var i = 0; i < _previewEntries.length; i++) {
      if (!mounted) return;
      final dest = perChart[i];
      if (dest != 'new') continue;
      final entry = _previewEntries[i];
      final chartInput = _buildChartInputFromEntry(entry);
      final label = (entry['label'] as String?) ??
          (entry['subjectName'] as String?) ??
          'Chart';
      final created = ParabolaBridge().createCase(
        title: label,
        category: (entry['category'] as String?) ?? 'person',
        initialChart: chartInput,
      );
      final caseId = (created?['id'] as String?) ??
          'local_case_${DateTime.now().millisecondsSinceEpoch}';
      final charts = (created?['charts'] as List?) ?? const [];
      final chartId = charts.isNotEmpty
          ? (charts.last as Map)['id'] as String?
          : null;
      newCaseByIndex[i] = caseId;
      lastCaseId = caseId;
      if (chartId != null) {
        draftTabIds.add(_openDraftTab(entry, caseId: caseId, chartId: chartId, label: label));
      }
    }

    // Pass 2: handle charts that join another chart's new case.
    for (var i = 0; i < _previewEntries.length; i++) {
      if (!mounted) return;
      final dest = perChart[i];
      if (dest == null || !dest.startsWith('join:')) continue;
      final other = int.tryParse(dest.substring('join:'.length)) ?? -1;
      final targetCaseId = newCaseByIndex[other];
      if (targetCaseId == null) continue;
      final entry = _previewEntries[i];
      final chartInput = _buildChartInputFromEntry(entry);
      ParabolaBridge().upsertCaseChart(
        caseId: targetCaseId,
        chart: chartInput,
      );
      lastCaseId = targetCaseId;
    }

    // Pass 3: add charts to existing cases.
    for (var i = 0; i < _previewEntries.length; i++) {
      if (!mounted) return;
      final dest = perChart[i];
      if (dest == null || !dest.startsWith('existing:')) continue;
      final targetCaseId = dest.substring('existing:'.length);
      final entry = _previewEntries[i];
      final chartInput = _buildChartInputFromEntry(entry);
      ParabolaBridge().upsertCaseChart(
        caseId: targetCaseId,
        chart: chartInput,
      );
      lastCaseId = targetCaseId;
    }

    // Pass 4: open unchecked/draft charts as unsaved tabs.
    for (var i = 0; i < _previewEntries.length; i++) {
      if (!mounted) return;
      final dest = perChart[i];
      if (dest != 'none') continue;
      final entry = _previewEntries[i];
      draftTabIds.add(_openDraftTab(entry, caseId: null, chartId: null, label: null));
    }

    if (!mounted) return;

    // Navigate: to the last case workspace if we created any case, otherwise
    // to the tabbed charts workspace for drafts.
    if (lastCaseId != null) {
      Navigator.pushReplacementNamed(
        context,
        '/case_workspace',
        arguments: {'caseId': lastCaseId},
      );
    } else if (draftTabIds.isNotEmpty) {
      Navigator.pushReplacementNamed(
        context,
        '/tabbed_charts',
        arguments: {'focusTabId': draftTabIds.last},
      );
    } else {
      Navigator.pop(context, true);
    }
  }

  /// Build a case chart input map from a previewed import entry.
  Map<String, dynamic> _buildChartInputFromEntry(Map<String, dynamic> e) {
    final y = (e['year'] as num?)?.toInt() ?? 2000;
    final m = (e['month'] as num?)?.toInt() ?? 1;
    final d = (e['day'] as num?)?.toInt() ?? 1;
    final timeStr = e['timeStr'] as String?;
    final off = (e['utcOffsetHours'] as num?)?.toDouble() ?? 0.0;
    double jd;
    if (timeStr != null && timeStr.isNotEmpty) {
      final parts = timeStr.split(':');
      final hh = int.tryParse(parts[0]) ?? 12;
      final mm = int.tryParse(parts[1]) ?? 0;
      final ss = parts.length >= 3 ? (int.tryParse(parts[2]) ?? 0) : 0;
      jd = utcDateTimeToJd(
          DateTime.utc(y, m, d, hh, mm, ss)
              .subtract(Duration(seconds: (off * 3600).round())));
    } else {
      jd = utcDateTimeToJd(DateTime.utc(y, m, d, 12, 0, 0));
    }
    return {
      'label': (e['label'] as String?) ??
          (e['subjectName'] as String?) ??
          'Chart',
      'role': (e['role'] as String?) ?? 'natal',
      'year': y,
      'month': m,
      'day': d,
      'timeType': (e['timeType'] as String?) ?? 'EXACT',
      if (timeStr != null && timeStr.isNotEmpty) 'timeStr': timeStr,
      if ((e['locationName'] as String?) != null &&
          (e['locationName'] as String).trim().isNotEmpty)
        'locationName': (e['locationName'] as String).trim(),
      'timezone': (e['timezone'] as String?) ?? 'UTC',
      if (e['lat'] is num) 'lat': (e['lat'] as num).toDouble(),
      if (e['lon'] is num) 'lon': (e['lon'] as num).toDouble(),
      'hsys': (e['hsys'] as String?) ?? 'W',
      'jdUtOverride': jd,
      if (e['utcOffsetHours'] != null)
        'utcOffsetHours': (e['utcOffsetHours'] as num).toDouble(),
      if (e['roddenRating'] != null) 'roddenRating': e['roddenRating'],
      if (e['sourceFormat'] != null) 'sourceFormat': e['sourceFormat'],
    };
  }

  /// Open a chart entry as an unsaved draft tab without navigating.
  /// Returns the tab id of the opened tab.
  String _openDraftTab(Map<String, dynamic> ch, {
    String? caseId,
    String? chartId,
    String? label,
  }) {
    final lab = label ??
        (ch['label'] as String?) ??
        (ch['subjectName'] as String?) ??
        'Imported Chart';
    final year = (ch['year'] as num?)?.toInt() ?? 2000;
    final month = (ch['month'] as num?)?.toInt();
    final day = (ch['day'] as num?)?.toInt();
    final timeStr = ch['timeStr'] as String?;
    final lat = (ch['lat'] as num?)?.toDouble();
    final lon = (ch['lon'] as num?)?.toDouble();
    final hasLoc = lat != null && lon != null;

    double jd = (ch['jdUtOverride'] as num?)?.toDouble() ??
        utcDateTimeToJd(
          DateTime.utc(year, month ?? 6, day ?? 15, 12, 0, 0),
        );
    if (ch['jdUtOverride'] == null && timeStr != null) {
      final parts = timeStr.split(':');
      if (parts.length >= 2) {
        final hh = int.tryParse(parts[0]) ?? 12;
        final mm = int.tryParse(parts[1]) ?? 0;
        final ss = parts.length >= 3 ? (int.tryParse(parts[2]) ?? 0) : 0;
        final off = (ch['utcOffsetHours'] as num?)?.toDouble() ?? 0.0;
        jd = utcDateTimeToJd(
          DateTime.utc(year, month ?? 6, day ?? 15, hh, mm, ss)
              .subtract(Duration(seconds: (off * 3600).round())),
        );
      }
    }

    final chartArgs = <String, dynamic>{
      'label': lab,
      'subjectName': ch['subjectName'],
      'type': ch['role'] ?? 'natal',
      'year': year,
      'month': ?month,
      'day': ?day,
      'timeType': ch['timeType'] ?? 'EXACT',
      'timeStr': ?timeStr,
      if (ch['locationName'] != null) 'location': ch['locationName'],
      'hasLocation': hasLoc,
      'hsys': ch['hsys'] ?? 'W',
      if (ch['timezone'] != null) 'timezone': ch['timezone'],
      if (ch['utcOffsetHours'] != null)
        'utcOffsetHours': ch['utcOffsetHours'],
      if (ch['roddenRating'] != null) 'roddenRating': ch['roddenRating'],
      if (ch['sourceFormat'] != null) 'sourceFormat': ch['sourceFormat'],
      'chartData': {
        'jdUt': jd,
        if (hasLoc) 'lat': lat,
        if (hasLoc) 'lon': lon,
        'hsys': ch['hsys'] ?? 'W',
        if (ch['locationName'] != null) 'location': ch['locationName'],
      },
    };

    final entry = CaseTabSessionManager.instance.openOrFocusTab(
      caseId: caseId,
      chartArgs: chartArgs,
      label: lab,
      chartId: chartId,
      isSaved: caseId != null && chartId != null,
      forceNewTab: true,
    );
    return entry.tabId;
  }

  void _openSingleDraftUnsaved(Map<String, dynamic> draft) {
    final label = (draft['label'] as String?) ??
        (draft['subjectName'] as String?) ??
        'Imported Chart';
    final year = (draft['year'] as num?)?.toInt() ?? 2000;
    final month = (draft['month'] as num?)?.toInt();
    final day = (draft['day'] as num?)?.toInt();
    final timeStr = draft['timeStr'] as String?;
    final lat = (draft['lat'] as num?)?.toDouble();
    final lon = (draft['lon'] as num?)?.toDouble();
    final hasLoc = lat != null && lon != null;

    double jd = (draft['jdUtOverride'] as num?)?.toDouble() ??
        utcDateTimeToJd(
          DateTime.utc(year, month ?? 6, day ?? 15, 12, 0, 0),
        );
    if (draft['jdUtOverride'] == null && timeStr != null) {
      final parts = timeStr.split(':');
      if (parts.length >= 2) {
        final hh = int.tryParse(parts[0]) ?? 12;
        final mm = int.tryParse(parts[1]) ?? 0;
        final ss = parts.length >= 3 ? (int.tryParse(parts[2]) ?? 0) : 0;
        final off = (draft['utcOffsetHours'] as num?)?.toDouble() ?? 0.0;
        jd = utcDateTimeToJd(
          DateTime.utc(year, month ?? 6, day ?? 15, hh, mm, ss)
              .subtract(Duration(seconds: (off * 3600).round())),
        );
      }
    }

    final chartArgs = <String, dynamic>{
      'label': label,
      'subjectName': draft['subjectName'],
      'type': draft['role'] ?? 'natal',
      'year': year,
      'month': ?month,
      'day': ?day,
      'timeType': draft['timeType'] ?? 'EXACT',
      'timeStr': ?timeStr,
      if (draft['locationName'] != null) 'location': draft['locationName'],
      'hasLocation': hasLoc,
      'hsys': draft['hsys'] ?? 'W',
      if (draft['timezone'] != null) 'timezone': draft['timezone'],
      if (draft['utcOffsetHours'] != null)
        'utcOffsetHours': draft['utcOffsetHours'],
      if (draft['roddenRating'] != null) 'roddenRating': draft['roddenRating'],
      if (draft['sourceFormat'] != null) 'sourceFormat': draft['sourceFormat'],
      'chartData': {
        'jdUt': jd,
        if (hasLoc) 'lat': lat,
        if (hasLoc) 'lon': lon,
        'hsys': draft['hsys'] ?? 'W',
        if (draft['locationName'] != null) 'location': draft['locationName'],
      },
    };

    final tab = CaseTabSessionManager.instance.openOrFocusTab(
      caseId: null,
      chartArgs: chartArgs,
      label: label,
      isSaved: false,
      forceNewTab: true,
    );

    Navigator.pushReplacementNamed(
      context,
      '/tabbed_charts',
      arguments: {
        'focusTabId': tab.tabId,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('mass_import_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        title: Text(
          l10nOf(context).caseImportTitle,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          overflow: TextOverflow.ellipsis,
        ),
        actions: const [LanguageQuickToggleButton()],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              key: const Key('mass_import_tab_files'),
              text: l10nOf(context).caseImportTabFiles,
            ),
            Tab(
              key: const Key('mass_import_tab_paste'),
              text: l10nOf(context).caseImportTabPaste,
            ),
            Tab(
              key: const Key('mass_import_tab_assistant'),
              text: l10nOf(context).caseImportTabAi,
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_errorText != null)
            Container(
              width: double.infinity,
              color: AppTheme.error.withValues(alpha: 0.14),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(PIcons.error_outline_rounded,
                      size: 16, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorText!,
                      style: TextStyle(color: AppTheme.error, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _showingPreview
                ? _buildPreviewPanel()
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildFilesTab(),
                      _buildPasteTab(),
                      _buildAssistantTab(),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10nOf(context).caseImportFilesHeading,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10nOf(context).caseImportFilesIntro,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                key: const Key('mass_import_pick_files_btn'),
                onPressed: _busy ? null : _pickFiles,
                icon: const Icon(PIcons.upload_file_rounded, size: 18),
                label: Text(l10nOf(context).caseImportPickFiles),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('mass_import_path_field'),
                      controller: _filePathCtrl,
                      decoration: InputDecoration(
                        labelText: l10nOf(context).caseImportPathLabel,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('mass_import_preview_path_btn'),
                    onPressed: _busy ? null : _previewSinglePath,
                    child: Text(l10nOf(context).caseImportPreview),
                  ),
                ],
              ),
              if (_pickedFiles.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  l10nOf(context).caseImportSelected(_pickedFiles.map((f) => f.name).join(', ')),
                  style: TextStyle(color: AppTheme.primaryText, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        if (_formats.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10nOf(context).caseImportFormatsHeading(_formats.length),
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          ..._formats.map((f) {
            final apps = ((f['rivalApps'] as List?) ?? const [])
                .map((e) => e.toString())
                .join(', ');
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (f['name'] as String?) ?? (f['id'] as String? ?? ''),
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (apps.isNotEmpty)
                    Text(
                      apps,
                      style: TextStyle(color: AppTheme.primaryText, fontSize: 11),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    (f['description'] as String?) ?? '',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  static const List<(String value, String label)> _kFormatHints = [
    ('auto', 'Auto-detect any format'),
    ('adb_xml', 'AstroDataBank XML'),
    ('adb_json', 'AstroDataBank JSON'),
    ('qck', 'Quick*Chart (.qck)'),
    ('aaf', 'AAF (.aaf)'),
    ('astrolog_as', 'Astrolog (.as)'),
    ('zet_zbs', 'ZET (.zbs)'),
    ('solarfire_astrogold', 'Solar Fire / Astro Gold'),
    ('astro_urls', 'Astro-Seek / Astrodienst URLs'),
    ('csv_tsv_json', 'CSV / TSV / JSON'),
    ('parabola_extract_v1', 'PARABOLA Extract JSON / Deep Link'),
    ('smart_text', 'Smart Webpage HTML / Natural Text'),
  ];

  static Widget _sectionCard({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
        ),
        child: child,
      );

  static Widget _buildDropdown<T>({
    Key? key,
    required T? value,
    required String label,
    required List<(T value, String label)> options,
    required ValueChanged<T?> onChanged,
  }) =>
      DropdownButtonFormField<T>(
        key: key,
        value: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final o in options)
            DropdownMenuItem<T>(
              value: o.$1,
              child: Text(o.$2, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      );

  Widget _buildPasteTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildDropdown<String>(
          key: const Key('mass_import_format_hint_dropdown'),
          value: _selectedFormatHint,
          label: l10nOf(context).caseImportFormatHintLabel,
          options: [
            for (final h in _kFormatHints)
              (
                h.$1,
                switch (h.$1) {
                  'auto' => l10nOf(context).caseImportFormatAuto,
                  'smart_text' => l10nOf(context).caseImportFormatSmartText,
                  _ => h.$2,
                },
              ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _selectedFormatHint = v);
          },
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('mass_import_paste_field'),
          controller: _pasteCtrl,
          minLines: 7,
          maxLines: 14,
          decoration: InputDecoration(
            labelText: l10nOf(context).caseImportPasteLabel,
            alignLabelWithHint: true,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          key: const Key('mass_import_parse_paste_btn'),
          onPressed: _busy ? null : () => _previewText(_pasteCtrl.text),
          icon: const Icon(PIcons.manage_search_rounded, size: 18),
          label: Text(l10nOf(context).caseImportParsePreview),
        ),
      ],
    );
  }

  Widget _buildAssistantTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10nOf(context).caseImportUrlHeading,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10nOf(context).caseImportUrlIntro,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('assistant_url_field'),
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'https://...',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('assistant_fetch_url_btn'),
                onPressed: _busy ? null : () => _fetchUrlAndExtract(),
                icon: const Icon(PIcons.travel_explore_rounded, size: 17),
                label: Text(l10nOf(context).caseImportFetchUrl),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10nOf(context).caseImportAssistantHeading,
                style: TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10nOf(context).caseImportAssistantIntro,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                key: const Key('assistant_copy_prompt_btn'),
                onPressed: _copyAssistantPrompt,
                icon: const Icon(PIcons.copy_all_rounded, size: 17),
                label: Text(l10nOf(context).caseImportCopyPrompt),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10nOf(context).caseImportGeminiHeading,
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('assistant_gemini_key_field'),
                controller: _geminiKeyCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10nOf(context).caseImportGeminiKey,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(
                    child: Text('Remember key locally',
                        style: TextStyle(fontSize: 12)),
                  ),
                  Switch.adaptive(
                    value: _persistGeminiKey,
                    onChanged: (v) => setState(() => _persistGeminiKey = v),
                  ),
                ],
              ),
              _buildDropdown<String>(
                value: _geminiModel,
                label: l10nOf(context).caseImportGeminiModel,
                options: [
                  ('gemini-2.5-flash', l10nOf(context).caseImportGeminiFast),
                  ('gemini-2.5-pro', l10nOf(context).caseImportGeminiPro),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _geminiModel = v);
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('assistant_pick_screenshot_btn'),
                    onPressed: _busy ? null : _pickScreenshotForGemini,
                    icon: const Icon(PIcons.image_search_rounded, size: 17),
                    label: Text(
                      _pickedScreenshot != null
                          ? _pickedScreenshot!.name
                          : l10nOf(context).caseImportPickScreenshot,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ElevatedButton.icon(
                    key: const Key('assistant_gemini_extract_btn'),
                    onPressed: _busy ? null : _runGeminiExtraction,
                    icon: const Icon(PIcons.auto_awesome_rounded, size: 17),
                    label: Text(l10nOf(context).caseImportExtractGemini),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewPanel() {
    final isSingle = _previewEntries.length == 1;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            OutlinedButton.icon(
              key: const Key('mass_import_back_to_input_btn'),
              onPressed: () => setState(() => _showingPreview = false),
              icon: const Icon(PIcons.arrow_back_rounded, size: 16),
              label: Text(l10nOf(context).caseImportEditSource),
              style: OutlinedButton.styleFrom(
                visualDensity: AppDensity.compact,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l10nOf(context).caseImportPreviewCount(
                    _previewEntries.length, _previewFormatDetected ?? l10nOf(context).caseImportDetected),
                style: TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        if (_previewSourceLabel != null) ...[
          const SizedBox(height: 4),
          Text(
            _previewSourceLabel!,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
            overflow: TextOverflow.ellipsis,
          ),
        ],
        if (_previewWarnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.warning.withValues(alpha: 0.4)),
            ),
            child: Text(
              _previewWarnings.take(4).join('\n'),
              style: TextStyle(color: AppTheme.warning, fontSize: 11),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _buildDropdown<String>(
          key: const Key('mass_import_commit_mode_dropdown'),
          value: _commitMode,
          label: l10nOf(context).caseImportDestinationMode,
          options: [
            ('smart', l10nOf(context).caseImportModeSmart),
            ('inbox', l10nOf(context).caseImportModeInbox),
            ('existing_case', l10nOf(context).caseImportModeExisting),
            ('one_case_per_chart', l10nOf(context).caseImportModeSeparate),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _commitMode = v);
          },
        ),
        if (_commitMode == 'existing_case' && _existingCases.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildDropdown<String>(
            key: const Key('mass_import_target_case_dropdown'),
            value: _targetCaseId,
            label: l10nOf(context).caseImportTargetCase,
            options: [
              for (final c in _existingCases)
                (c['id'] as String, (c['title'] as String?) ?? l10nOf(context).caseImportCaseFallback),
            ],
            onChanged: (v) => setState(() => _targetCaseId = v),
          ),
        ] else if (!isSingle && (_commitMode == 'smart' || _commitMode == 'inbox')) ...[
          const SizedBox(height: 8),
          TextField(
            key: const Key('mass_import_inbox_title_field'),
            controller: _inboxTitleCtrl,
            decoration: InputDecoration(
              labelText: l10nOf(context).caseImportInboxTitle,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 12),
        ElevatedButton.icon(
          key: const Key('mass_import_commit_btn'),
          onPressed: (_busy || _previewEntries.isEmpty) ? null : _commitImport,
          icon: Icon(
            (isSingle && _commitMode == 'smart')
                ? PIcons.open_in_new_rounded
                : PIcons.save_alt_rounded,
            size: 18,
          ),
          label: Text(
            (isSingle && _commitMode == 'smart')
                ? l10nOf(context).caseImportOpenNow
                : l10nOf(context).caseImportCommit(_previewEntries.length),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('mass_import_report_issue_btn'),
          onPressed: _busy ? null : _reportImportIssue,
          icon: const Icon(PIcons.bug_report_outlined, size: 17),
          label: Text(
            l10nOf(context).caseImportReportIssue,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 14),
        ..._previewEntries.take(80).map((e) {
          final label = (e['label'] as String?) ??
              (e['subjectName'] as String?) ??
              l10nOf(context).caseImportChartFallback;
          final y = e['year'];
          final m = e['month'];
          final d = e['day'];
          final ts = e['timeStr'] ?? e['timeType'] ?? '';
          final loc = e['locationName'] ?? l10nOf(context).caseImportLocationUnknown;
          final rodden = e['roddenRating'];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (rodden != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Rodden $rodden',
                          style: TextStyle(
                            color: AppTheme.primaryText,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$y-${m?.toString().padLeft(2, '0') ?? '??'}-${d?.toString().padLeft(2, '0') ?? '??'} $ts • $loc',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          );
        }),
        if (_previewEntries.length > 80)
          Text(
            l10nOf(context).caseImportMoreCharts(_previewEntries.length - 80),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
      ],
    );
  }
}
