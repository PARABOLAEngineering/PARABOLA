import 'dart:io';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../services/case_tab_session.dart';
import '../theme.dart';

bool get _canPersistVault =>
    ParabolaBridge.isAvailable &&
    (!Platform.environment.containsKey('FLUTTER_TEST') ||
        Platform.environment.containsKey('PARABOLA_VAULT_DIR'));

/// Builds a `CaseChartInput` map compatible with Rust's `upsert_case_chart`
/// and `attach_chart_to_new_case` from any ChartView / Import arguments map.
Map<String, dynamic> buildCaseChartInputFromArgs(
  Map<String, dynamic> chartArgs, {
  String? overrideLabel,
  String? existingChartId,
}) {
  final cd = (chartArgs['chartData'] as Map?)?.cast<String, dynamic>() ?? const {};
  final jd = (cd['jdUt'] as num?)?.toDouble() ??
      (chartArgs['jd_ut'] as num?)?.toDouble() ??
      (chartArgs['jdUt'] as num?)?.toDouble() ??
      nowUtcJd();
  final dt = jdToUtcDateTime(jd);

  final label = (overrideLabel ??
          (chartArgs['label'] as String?) ??
          (chartArgs['subjectName'] as String?) ??
          'Chart ${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}')
      .trim();

  final hasLoc = (chartArgs['hasLocation'] as bool?) ??
      (chartArgs['locationKnown'] as bool?) ??
      ((cd['lat'] ?? chartArgs['lat']) != null);
  final lat = hasLoc
      ? ((cd['lat'] as num?)?.toDouble() ?? (chartArgs['lat'] as num?)?.toDouble())
      : null;
  final lon = hasLoc
      ? ((cd['lon'] as num?)?.toDouble() ?? (chartArgs['lon'] as num?)?.toDouble())
      : null;
  final locName = (chartArgs['locationName'] as String?) ??
      (chartArgs['location'] as String?) ??
      (cd['location'] as String?);
  final hsys = (chartArgs['hsys'] as String?) ?? (cd['hsys'] as String?) ?? 'W';
  final ayanamsa = (chartArgs['siderealAyanamsa'] as num?)?.toInt() ??
      (cd['siderealAyanamsa'] as num?)?.toInt();
  final sidCfg = chartArgs['siderealConfig'] ?? cd['siderealConfig'];

  final year = (chartArgs['year'] as num?)?.toInt() ?? dt.year;
  final month = (chartArgs['month'] as num?)?.toInt() ?? dt.month;
  final day = (chartArgs['day'] as num?)?.toInt() ?? dt.day;
  final tType = ((chartArgs['timeType'] as String?) ?? 'EXACT').toUpperCase();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final ss = dt.second.toString().padLeft(2, '0');

  return {
    if (existingChartId != null && existingChartId.isNotEmpty) 'id': existingChartId,
    'label': label.isEmpty ? 'Untitled Chart' : label,
    'role': (chartArgs['type'] as String?) ??
        (chartArgs['role'] as String?) ??
        'natal',
    if (chartArgs['pronouns'] != null) 'pronouns': chartArgs['pronouns'],
    'year': year,
    'month': month,
    'day': day,
    'timeType': tType,
    if (tType != 'UNKNOWN')
      'timeStr': (chartArgs['timeStr'] as String?) ?? '$hh:$mm:$ss',
    if (hasLoc && locName != null && locName.trim().isNotEmpty)
      'locationName': locName.trim(),
    'timezone': (chartArgs['timezone'] as String?) ?? 'UTC',
    if (lat != null) 'lat': lat,
    if (lon != null) 'lon': lon,
    'hsys': hsys,
    if (ayanamsa != null) 'siderealAyanamsa': ayanamsa,
    if (sidCfg is Map) 'siderealConfig': sidCfg,
    'jdUtOverride': jd,
    'utcOffsetHours': (chartArgs['utcOffsetHours'] as num?)?.toDouble() ?? 0.0,
    if (chartArgs['sourceFormat'] != null)
      'sourceFormat': chartArgs['sourceFormat'],
    if (chartArgs['derivedFromChartId'] != null)
      'derivedFromChartId': chartArgs['derivedFromChartId'],
    if (chartArgs['roddenRating'] != null)
      'roddenRating': chartArgs['roddenRating'],
    if ((chartArgs['vargaDivision'] ?? cd['vargaDivision']) is String &&
        ((chartArgs['vargaDivision'] ?? cd['vargaDivision']) as String)
                .toUpperCase() !=
            'D1')
      'vargaDivision':
          ((chartArgs['vargaDivision'] ?? cd['vargaDivision']) as String)
              .toUpperCase(),
    if ((chartArgs['vargaConventions'] ?? cd['vargaConventions']) is Map)
      'vargaConventions':
          chartArgs['vargaConventions'] ?? cd['vargaConventions'],
  };
}

typedef ChartAttachmentCallback = void Function({
  String? caseId,
  String? caseTitle,
  String? chartId,
  String? label,
  required bool isSaved,
});

/// Modal bottom sheet allowing a chart to be:
/// - Saved/Attached into a **New Case**,
/// - Saved/Moved/Copied into an **Existing Case**, or
/// - **Unattached** from its current Case (kept open as an unsaved tab).
Future<bool?> showSaveOrAttachChartSheet(
  BuildContext context, {
  required Map<String, dynamic> chartArgs,
  String? currentCaseId,
  String? currentCaseTitle,
  String? currentChartId,
  String? tabId,
  VoidCallback? onChanged,
  ChartAttachmentCallback? onAttachmentUpdated,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => _SaveOrAttachChartSheetBody(
      chartArgs: chartArgs,
      currentCaseId: currentCaseId,
      currentCaseTitle: currentCaseTitle,
      currentChartId: currentChartId,
      tabId: tabId,
      onChanged: onChanged,
      onAttachmentUpdated: onAttachmentUpdated,
    ),
  );
}

class _SaveOrAttachChartSheetBody extends StatefulWidget {
  final Map<String, dynamic> chartArgs;
  final String? currentCaseId;
  final String? currentCaseTitle;
  final String? currentChartId;
  final String? tabId;
  final VoidCallback? onChanged;
  final ChartAttachmentCallback? onAttachmentUpdated;

  const _SaveOrAttachChartSheetBody({
    required this.chartArgs,
    this.currentCaseId,
    this.currentCaseTitle,
    this.currentChartId,
    this.tabId,
    this.onChanged,
    this.onAttachmentUpdated,
  });

  @override
  State<_SaveOrAttachChartSheetBody> createState() =>
      _SaveOrAttachChartSheetBodyState();
}

class _SaveOrAttachChartSheetBodyState
    extends State<_SaveOrAttachChartSheetBody> {
  late final TextEditingController _chartLabelCtrl;
  late final TextEditingController _newCaseTitleCtrl;
  String _category = 'person';
  bool _removeFromSource = true;
  bool _busy = false;
  List<Map<String, dynamic>> _existingCases = const [];
  String? _selectedTargetCaseId;

  bool get _hasSourceCase =>
      widget.currentCaseId != null &&
      widget.currentCaseId!.trim().isNotEmpty &&
      widget.currentChartId != null &&
      widget.currentChartId!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final initialLabel = ((widget.chartArgs['label'] as String?) ??
            (widget.chartArgs['subjectName'] as String?) ??
            'Untitled Chart')
        .trim();
    _chartLabelCtrl = TextEditingController(text: initialLabel);
    _newCaseTitleCtrl = TextEditingController(
      text: initialLabel.replaceAll(' — Natal', '').trim(),
    );
    _loadCases();
  }

  void _loadCases() {
    if (!_canPersistVault) return;
    try {
      final seen = <String>{};
      final list = [
        for (final c in ParabolaBridge().listCases())
          if (c['id'] is String &&
              (c['id'] as String).trim().isNotEmpty &&
              c['id'] != widget.currentCaseId &&
              seen.add(c['id'] as String))
            c,
      ];
      _existingCases = list;
      _selectedTargetCaseId =
          list.isNotEmpty ? list.first['id'] as String : null;
    } catch (_) {}
  }

  @override
  void dispose() {
    _chartLabelCtrl.dispose();
    _newCaseTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _attachToNewCase() async {
    final caseTitle = _newCaseTitleCtrl.text.trim();
    if (caseTitle.isEmpty) return;
    setState(() => _busy = true);
    try {
      final chartLabel = _chartLabelCtrl.text.trim().isEmpty
          ? caseTitle
          : _chartLabelCtrl.text.trim();
      final chartInput = buildCaseChartInputFromArgs(
        widget.chartArgs,
        overrideLabel: chartLabel,
        existingChartId: _hasSourceCase ? widget.currentChartId : null,
      );

      String newCaseId = 'local_case_${DateTime.now().millisecondsSinceEpoch}';
      String newChartId =
          widget.currentChartId ?? 'local_chart_${DateTime.now().millisecondsSinceEpoch}';

      if (_canPersistVault) {
        final res = ParabolaBridge().attachChartToNewCase(
          fromCaseId: _hasSourceCase ? widget.currentCaseId : null,
          chartId: _hasSourceCase ? widget.currentChartId : null,
          chart: chartInput,
          newCaseTitle: caseTitle,
          category: _category,
          removeFromSource: _removeFromSource,
        );
        if (res != null) {
          final tc = res['targetCase'] as Map<String, dynamic>?;
          final ch = res['chart'] as Map<String, dynamic>?;
          newCaseId = (tc?['id'] as String?) ?? newCaseId;
          newChartId = (ch?['id'] as String?) ?? newChartId;
        }
      }

      if (widget.tabId != null) {
        CaseTabSessionManager.instance.reassignTabCase(
          oldCaseId: widget.currentCaseId,
          tabId: widget.tabId!,
          newCaseId: newCaseId,
          newCaseTitle: caseTitle,
          newChartId: newChartId,
          newLabel: chartLabel,
          isSaved: true,
        );
      }
      widget.onAttachmentUpdated?.call(
        caseId: newCaseId,
        caseTitle: caseTitle,
        chartId: newChartId,
        label: chartLabel,
        isSaved: true,
      );
      widget.onChanged?.call();
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Attached "$chartLabel" to new case "$caseTitle"',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Attach failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveToExistingCase() async {
    final targetId = _selectedTargetCaseId;
    if (targetId == null || targetId.isEmpty) return;
    setState(() => _busy = true);
    try {
      final targetMeta = _existingCases.firstWhere(
        (c) => c['id'] == targetId,
        orElse: () => const {'title': 'Case'},
      );
      final targetTitle = (targetMeta['title'] as String?) ?? 'Case';
      final chartLabel = _chartLabelCtrl.text.trim().isEmpty
          ? 'Untitled Chart'
          : _chartLabelCtrl.text.trim();
      String resultingChartId =
          widget.currentChartId ?? 'local_chart_${DateTime.now().millisecondsSinceEpoch}';

      if (_canPersistVault) {
        if (_hasSourceCase) {
          final res = ParabolaBridge().moveCaseChart(
            fromCaseId: widget.currentCaseId!,
            chartId: widget.currentChartId!,
            toCaseId: targetId,
            copy: !_removeFromSource,
          );
          final movedChart = res?['chart'] as Map<String, dynamic>?;
          resultingChartId = (movedChart?['id'] as String?) ?? resultingChartId;
        } else {
          final chartInput = buildCaseChartInputFromArgs(
            widget.chartArgs,
            overrideLabel: chartLabel,
          );
          final updatedCase = ParabolaBridge().upsertCaseChart(
            caseId: targetId,
            chart: chartInput,
          );
          final charts = (updatedCase?['charts'] as List?)
                  ?.whereType<Map>()
                  .map((e) => e.cast<String, dynamic>())
                  .toList() ??
              const [];
          if (charts.isNotEmpty) {
            resultingChartId = (charts.last['id'] as String?) ?? resultingChartId;
          }
        }
      }

      if (widget.tabId != null) {
        CaseTabSessionManager.instance.reassignTabCase(
          oldCaseId: widget.currentCaseId,
          tabId: widget.tabId!,
          newCaseId: targetId,
          newCaseTitle: targetTitle,
          newChartId: resultingChartId,
          newLabel: chartLabel,
          isSaved: true,
        );
      }
      widget.onAttachmentUpdated?.call(
        caseId: targetId,
        caseTitle: targetTitle,
        chartId: resultingChartId,
        label: chartLabel,
        isSaved: true,
      );
      widget.onChanged?.call();
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved "$chartLabel" to "$targetTitle"',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unattachFromCase() async {
    setState(() => _busy = true);
    try {
      if (_canPersistVault && _hasSourceCase) {
        ParabolaBridge().deleteCaseChart(
          caseId: widget.currentCaseId!,
          chartId: widget.currentChartId!,
        );
      }
      if (widget.tabId != null) {
        CaseTabSessionManager.instance.reassignTabCase(
          oldCaseId: widget.currentCaseId,
          tabId: widget.tabId!,
          newCaseId: null,
          newCaseTitle: null,
          newChartId: null,
          newLabel: _chartLabelCtrl.text.trim(),
          isSaved: false,
        );
      }
      widget.onAttachmentUpdated?.call(
        caseId: null,
        caseTitle: null,
        chartId: null,
        label: _chartLabelCtrl.text.trim(),
        isSaved: false,
      );
      widget.onChanged?.call();
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unattached chart from case (kept open unsaved; copy backed up in Recovery Bin)',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unattach failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      _hasSourceCase
                          ? Icons.folder_shared_rounded
                          : Icons.bookmark_add_rounded,
                      color: AppTheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _hasSourceCase
                            ? 'Manage Chart Case Attachment'
                            : 'Save or Attach Chart to Case',
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('attach_chart_label_field'),
                  controller: _chartLabelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Chart Label',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_hasSourceCase) ...[
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    key: const Key('attach_move_toggle'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: _removeFromSource,
                    onChanged:
                        _busy ? null : (v) => setState(() => _removeFromSource = v),
                    title: Text(
                      'Move out of "${widget.currentCaseTitle ?? widget.currentCaseId}"',
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      _removeFromSource
                          ? 'Replaces source attachment (ideal when sorting imports)'
                          : 'Keeps a copy in the source case as well',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.background.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'CREATE & ATTACH TO NEW CASE',
                        style: TextStyle(
                          color: AppTheme.primaryText,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('attach_new_case_title_field'),
                        controller: _newCaseTitleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'New Case Title',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: const Key('attach_new_case_category_dropdown'),
                        value: _category,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Case Category',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'person', child: Text('Person / Natal')),
                          DropdownMenuItem(value: 'event', child: Text('Event / Mundane')),
                          DropdownMenuItem(value: 'historical', child: Text('Historical')),
                          DropdownMenuItem(value: 'composite', child: Text('Composite / Synastry')),
                          DropdownMenuItem(value: 'election', child: Text('Electional')),
                        ],
                        onChanged: _busy
                            ? null
                            : (v) {
                                if (v != null) setState(() => _category = v);
                              },
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        key: const Key('confirm_attach_new_case_btn'),
                        onPressed: _busy ? null : _attachToNewCase,
                        icon: const Icon(Icons.create_new_folder_rounded, size: 17),
                        label: Text(
                          _hasSourceCase
                              ? (_removeFromSource
                                  ? 'Move to New Case'
                                  : 'Copy to New Case')
                              : 'Save to New Case',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_existingCases.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.background.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'ATTACH TO EXISTING CASE',
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          key: const Key('attach_existing_case_dropdown'),
                          initialValue: (_selectedTargetCaseId != null &&
                                  _existingCases.any(
                                      (c) => c['id'] == _selectedTargetCaseId))
                              ? _selectedTargetCaseId
                              : _existingCases.first['id'] as String,
                          isExpanded: true,
                          menuMaxHeight: 360,
                          decoration: const InputDecoration(
                            labelText: 'Target Case',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: _existingCases
                              .map((c) => DropdownMenuItem<String>(
                                    value: c['id'] as String,
                                    child: Text(
                                      (c['title'] as String?) ?? 'Case',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ))
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _selectedTargetCaseId = v),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          key: const Key('confirm_attach_existing_case_btn'),
                          onPressed: _busy ? null : _saveToExistingCase,
                          icon: const Icon(Icons.drive_file_move_rounded, size: 17),
                          label: Text(
                            _hasSourceCase
                                ? (_removeFromSource
                                    ? 'Move to Selected Case'
                                    : 'Copy to Selected Case')
                                : 'Save to Selected Case',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_hasSourceCase) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('unattach_chart_btn'),
                    onPressed: _busy ? null : _unattachFromCase,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.warning,
                      side: BorderSide(color: AppTheme.warning.withValues(alpha: 0.55)),
                    ),
                    icon: const Icon(Icons.link_off_rounded, size: 17),
                    label: const Text(
                      'Unattach from Case (Keep Open Unsaved)',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bulk move/sort selected charts from a Case (such as an Import Inbox)
/// into another Case or a brand-new Case per batch.
Future<bool?> showBulkSortChartsSheet(
  BuildContext context, {
  required String fromCaseId,
  required List<Map<String, dynamic>> selectedCharts,
  VoidCallback? onCompleted,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => _BulkSortChartsSheetBody(
      fromCaseId: fromCaseId,
      selectedCharts: selectedCharts,
      onCompleted: onCompleted,
    ),
  );
}

class _BulkSortChartsSheetBody extends StatefulWidget {
  final String fromCaseId;
  final List<Map<String, dynamic>> selectedCharts;
  final VoidCallback? onCompleted;

  const _BulkSortChartsSheetBody({
    required this.fromCaseId,
    required this.selectedCharts,
    this.onCompleted,
  });

  @override
  State<_BulkSortChartsSheetBody> createState() =>
      _BulkSortChartsSheetBodyState();
}

class _BulkSortChartsSheetBodyState extends State<_BulkSortChartsSheetBody> {
  final TextEditingController _newCaseCtrl = TextEditingController();
  List<Map<String, dynamic>> _targets = const [];
  String? _selectedTargetId;
  bool _copyInstead = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _newCaseCtrl.text = widget.selectedCharts.isNotEmpty
        ? ((widget.selectedCharts.first['label'] as String?) ?? 'Sorted Case')
            .replaceAll(' — Natal', '')
        : 'Sorted Case';
    if (_canPersistVault) {
      try {
        final seen = <String>{};
        _targets = [
          for (final c in ParabolaBridge().listCases())
            if (c['id'] is String &&
                (c['id'] as String).trim().isNotEmpty &&
                c['id'] != widget.fromCaseId &&
                seen.add(c['id'] as String))
              c,
        ];
        _selectedTargetId =
            _targets.isNotEmpty ? _targets.first['id'] as String : null;
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _newCaseCtrl.dispose();
    super.dispose();
  }

  Future<void> _moveToExisting() async {
    final targetId = _selectedTargetId;
    if (targetId == null || targetId.isEmpty) return;
    setState(() => _busy = true);
    try {
      int moved = 0;
      if (_canPersistVault) {
        for (final ch in widget.selectedCharts) {
          final cid = ch['id'] as String?;
          if (cid == null || cid.isEmpty) continue;
          ParabolaBridge().moveCaseChart(
            fromCaseId: widget.fromCaseId,
            chartId: cid,
            toCaseId: targetId,
            copy: _copyInstead,
          );
          moved++;
        }
      } else {
        moved = widget.selectedCharts.length;
      }
      widget.onCompleted?.call();
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sorted $moved chart(s) to target case')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bulk sort failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _moveToNewCase() async {
    final title = _newCaseCtrl.text.trim();
    if (title.isEmpty || widget.selectedCharts.isEmpty) return;
    setState(() => _busy = true);
    try {
      if (_canPersistVault) {
        final first = widget.selectedCharts.first;
        final res = ParabolaBridge().attachChartToNewCase(
          fromCaseId: widget.fromCaseId,
          chartId: first['id'] as String?,
          chart: buildCaseChartInputFromArgs(
            first,
            existingChartId: first['id'] as String?,
          ),
          newCaseTitle: title,
          removeFromSource: !_copyInstead,
        );
        final newCaseId = (res?['targetCase'] as Map?)?['id'] as String?;
        if (newCaseId != null && newCaseId.isNotEmpty) {
          for (final ch in widget.selectedCharts.skip(1)) {
            final cid = ch['id'] as String?;
            if (cid == null || cid.isEmpty) continue;
            ParabolaBridge().moveCaseChart(
              fromCaseId: widget.fromCaseId,
              chartId: cid,
              toCaseId: newCaseId,
              copy: _copyInstead,
            );
          }
        }
      }
      widget.onCompleted?.call();
      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Moved ${widget.selectedCharts.length} chart(s) to new case "$title"',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bulk move failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.drive_file_move_rounded, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sort ${widget.selectedCharts.length} Selected Chart(s)',
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _copyInstead,
                onChanged: _busy ? null : (v) => setState(() => _copyInstead = v),
                title: const Text('Copy instead of moving',
                    style: TextStyle(fontSize: 13)),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('bulk_sort_new_case_field'),
                controller: _newCaseCtrl,
                decoration: const InputDecoration(
                  labelText: 'New Case Title',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                key: const Key('bulk_sort_create_new_case_btn'),
                onPressed: _busy ? null : _moveToNewCase,
                icon: const Icon(Icons.create_new_folder_rounded, size: 17),
                label: Text(
                  _copyInstead
                      ? 'Copy All to New Case'
                      : 'Move All to New Case',
                ),
              ),
              if (_targets.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('bulk_sort_existing_case_dropdown'),
                  initialValue: (_selectedTargetId != null &&
                          _targets.any((c) => c['id'] == _selectedTargetId))
                      ? _selectedTargetId
                      : _targets.first['id'] as String,
                  isExpanded: true,
                  menuMaxHeight: 360,
                  decoration: const InputDecoration(
                    labelText: 'Existing Destination Case',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: _targets
                      .map((c) => DropdownMenuItem<String>(
                            value: c['id'] as String,
                            child: Text(
                              (c['title'] as String?) ?? 'Case',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged:
                      _busy ? null : (v) => setState(() => _selectedTargetId = v),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('bulk_sort_move_existing_btn'),
                  onPressed: _busy ? null : _moveToExisting,
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: Text(
                    _copyInstead
                        ? 'Copy All to Selected Case'
                        : 'Move All to Selected Case',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
