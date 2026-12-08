import 'package:flutter/material.dart';

import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Outcome of [showImportCaseDispositionDialog].
///
/// Describes how the user wants to file a batch of previewed import charts
/// into cases:
/// - [ImportDispositionMode.onePerChart]: every chart gets its own new case.
/// - [ImportDispositionMode.dumpAll]: all charts go into a single inbox case.
/// - [ImportDispositionMode.chooseCharts]: per-chart destination chosen by the
///   user (own new case / existing case / join another chart's case / draft).
class ImportDisposition {
  /// How the charts should be filed.
  final ImportDispositionMode mode;
  /// Title for the single inbox case (only meaningful for [mode] == dumpAll).
  final String? dumpAllTitle;
  /// Per-chart destination (only meaningful for [mode] == chooseCharts).
  /// Keys are indices into the previewed entry list. Values encode the
  /// destination as a string:
  ///   - 'new'              -> create a new case just for this chart
  ///   - 'none'             -> leave unattached (open as an unsaved draft)
  ///   - 'existing:<caseId>'-> add to the given existing case
  ///   - 'join:<chartIndex>'=> add to the new case being made for another chart
  final Map<int, String> perChart;

  const ImportDisposition({
    required this.mode,
    this.dumpAllTitle,
    this.perChart = const {},
  });
}

/// How the user wants to file multiple imported charts into cases.
enum ImportDispositionMode {
  /// Every chart gets its own new case, named after the chart.
  onePerChart,
  /// User picks which charts get their own case; the rest are grouped under
  /// another chart's case, an existing case, or left as drafts.
  chooseCharts,
  /// All charts go into a single inbox case for later sorting.
  dumpAll,
}

/// Shows a modal dialog letting the user decide how a batch of previewed
/// import charts should be organized into cases.
///
/// Returns null if the user cancels.
Future<ImportDisposition?> showImportCaseDispositionDialog({
  required BuildContext context,
  required List<Map<String, dynamic>> entries,
  required List<Map<String, dynamic>> existingCases,
  ImportDispositionMode initialMode = ImportDispositionMode.chooseCharts,
}) async {
  return showModalBottomSheet<ImportDisposition>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _ImportDispositionBody(
      entries: entries,
      existingCases: existingCases,
      initialMode: initialMode,
    ),
  );
}

class _ImportDispositionBody extends StatefulWidget {
  final List<Map<String, dynamic>> entries;
  final List<Map<String, dynamic>> existingCases;
  final ImportDispositionMode initialMode;

  const _ImportDispositionBody({
    required this.entries,
    required this.existingCases,
    required this.initialMode,
  });

  @override
  State<_ImportDispositionBody> createState() => _ImportDispositionBodyState();
}

class _ImportDispositionBodyState extends State<_ImportDispositionBody> {
  ImportDispositionMode _mode = ImportDispositionMode.chooseCharts;
  String _dumpAllTitle = 'Import Inbox';
  late final TextEditingController _dumpAllCtrl;
  // Indices of charts the user wants to give their own new case.
  final Set<int> _ownCase = <int>{};
  // For charts NOT getting their own case: index -> destination string.
  final Map<int, String> _dest = <int, String>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _dumpAllCtrl = TextEditingController(text: _dumpAllTitle);
  }

  @override
  void dispose() {
    _dumpAllCtrl.dispose();
    super.dispose();
  }

  String _labelOf(int i) {
    final e = widget.entries[i];
    return (e['label'] as String?) ??
        (e['subjectName'] as String?) ??
        'Chart ${i + 1}';
  }

  String _subtitleOf(int i) {
    final e = widget.entries[i];
    final y = e['year'];
    final m = e['month'];
    final d = e['day'];
    final ts = e['timeStr'] ?? e['timeType'] ?? '';
    final loc = e['locationName'] ?? 'Location Unknown';
    return '$y-${m?.toString().padLeft(2, '0') ?? '??'}-${d?.toString().padLeft(2, '0') ?? '??'} $ts • $loc';
  }

  /// Destinations offered to a chart that is NOT getting its own case.
  List<DropdownMenuItem<String>> _optionsFor(int i) {
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem<String>(
        value: 'none',
        child: Text('Draft (no case)'),
      ),
    ];
    // Join the new case being made for any *other* chart that is getting one.
    for (final j in _ownCase) {
      if (j == i) continue;
      items.add(
        DropdownMenuItem<String>(
          value: 'join:$j',
          child: Text('Case of: ${_labelOf(j)}',
              overflow: TextOverflow.ellipsis),
        ),
      );
    }
    // Or an existing case.
    for (final c in widget.existingCases) {
      final cid = (c['id'] as String?) ?? '';
      if (cid.isEmpty) continue;
      items.add(
        DropdownMenuItem<String>(
          value: 'existing:$cid',
          child: Text('Existing: ${(c['title'] as String?) ?? 'Case'}',
              overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return items;
  }

  /// After ownership changes, drop any "join" destination that pointed at a
  /// chart which is no longer getting its own case.
  void _recomputeInvalidJoins() {
    final invalid = <int>[];
    for (final e in _dest.entries) {
      final v = e.value;
      if (v.startsWith('join:')) {
        final other = int.tryParse(v.substring('join:'.length)) ?? -1;
        if (!_ownCase.contains(other)) invalid.add(e.key);
      }
    }
    if (invalid.isNotEmpty) {
      setState(() {
        for (final i in invalid) _dest[i] = 'none';
      });
    }
  }

  void _toggleOwnCase(int i, bool? v) {
    setState(() {
      if (v == true) {
        _ownCase.add(i);
        _dest.remove(i);
      } else {
        _ownCase.remove(i);
        _dest.putIfAbsent(i, () => 'none');
      }
      _recomputeInvalidJoins();
    });
  }

  void _submit() {
    if (_busy) return;
    switch (_mode) {
      case ImportDispositionMode.dumpAll:
        Navigator.pop(context, ImportDisposition(
          mode: ImportDispositionMode.dumpAll,
          dumpAllTitle: _dumpAllCtrl.text.trim().isNotEmpty
              ? _dumpAllCtrl.text.trim()
              : 'Import Inbox',
        ));
      case ImportDispositionMode.onePerChart:
        Navigator.pop(context, const ImportDisposition(
          mode: ImportDispositionMode.onePerChart,
        ));
      case ImportDispositionMode.chooseCharts:
        final perChart = <int, String>{};
        for (var i = 0; i < widget.entries.length; i++) {
          if (_ownCase.contains(i)) {
            perChart[i] = 'new';
          } else {
            perChart[i] = _dest[i] ?? 'none';
          }
        }
        Navigator.pop(context, ImportDisposition(
          mode: ImportDispositionMode.chooseCharts,
          perChart: perChart,
        ));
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
            maxHeight: MediaQuery.of(context).size.height * 0.9,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(PIcons.folder_shared_rounded,
                        color: AppTheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Organize Imported Charts into Cases',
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
                      icon: const Icon(PIcons.close_rounded, size: 20),
                      visualDensity: AppDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${widget.entries.length} chart(s) detected — choose how to file them.',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 14),

                // ── Mode selection ─────────────────────────────────────────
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
                      _modeTile(
                        ImportDispositionMode.onePerChart,
                        PIcons.create_new_folder_rounded,
                        'Create a case for each chart',
                        'Every chart gets its own new case, named after the chart.',
                      ),
                      const SizedBox(height: 8),
                      _modeTile(
                        ImportDispositionMode.chooseCharts,
                        PIcons.filter_alt_rounded,
                        'Choose which charts get a case',
                        'Pick charts to case; group others under another chart\'s case, an existing case, or leave as drafts.',
                      ),
                      const SizedBox(height: 8),
                      _modeTile(
                        ImportDispositionMode.dumpAll,
                        PIcons.archive_rounded,
                        'Dump all into one case',
                        'All charts go into a single inbox case to sort later.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ── Dump-all title ─────────────────────────────────────────
                if (_mode == ImportDispositionMode.dumpAll) ...[
                  TextField(
                    key: const Key('import_disposition_inbox_title'),
                    controller: _dumpAllCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Inbox Case Title',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => _dumpAllTitle = v,
                  ),
                  const SizedBox(height: 14),
                ],

                // ── Choose-charts per-chart list ─────────────────────────
                if (_mode == ImportDispositionMode.chooseCharts) ...[
                  Text(
                    'CREATE A CASE FOR THESE CHARTS',
                    style: TextStyle(
                      color: AppTheme.primaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...List.generate(widget.entries.length, (i) {
                    final owns = _ownCase.contains(i);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: owns
                              ? AppTheme.primary.withValues(alpha: 0.45)
                              : AppTheme.border,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            contentPadding: const EdgeInsets.all(12),
                            dense: true,
                            leading: Checkbox(
                              value: owns,
                              onChanged: _busy ? null : (v) => _toggleOwnCase(i, v),
                              activeColor: AppTheme.primary,
                            ),
                            title: Text(
                              _labelOf(i),
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              _subtitleOf(i),
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 11,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: owns
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Own new case',
                                      style: TextStyle(
                                        color: AppTheme.primary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          if (!owns)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              child: DropdownButtonFormField<String>(
                                isDense: true,
                                isExpanded: true,
                                value: _dest[i],
                                decoration: const InputDecoration(
                                  labelText: 'File unchecked chart with:',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                items: _optionsFor(i),
                                onChanged: _busy
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setState(() => _dest[i] = v);
                                        }
                                      },
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  Text(
                    'Charts marked “Own new case” each get a case. '
                    'Unchecked charts can be drafted or added to another chart’s new case.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
                  const SizedBox(height: 14),
                ],

                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(PIcons.close_rounded, size: 17),
                      label: const Text('Cancel'),
                    ),
                    const Spacer(),
                    ElevatedButton.icon(
                      key: const Key('import_disposition_confirm_btn'),
                      onPressed: _busy ? null : _submit,
                      icon: const Icon(PIcons.save_alt_rounded, size: 17),
                      label: Text(_busy
                          ? 'Organizing…'
                          : 'Apply & Import ${widget.entries.length}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeTile(
    ImportDispositionMode value,
    IconData icon,
    String title,
    String subtitle,
  ) {
    final selected = _mode == value;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: _busy ? null : () => setState(() => _mode = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primary.withValues(alpha: 0.12)
              : AppTheme.background.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? AppTheme.primary.withValues(alpha: 0.6)
                : AppTheme.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: selected ? AppTheme.primary : AppTheme.surface,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: selected ? AppTheme.primary : AppTheme.border,
                ),
              ),
              child: Center(
                child: Icon(
                  selected ? PIcons.check_circle : PIcons.circle_outlined,
                  size: 12,
                  color: selected ? AppTheme.onPrimary : AppTheme.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
