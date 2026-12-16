import 'package:flutter/material.dart';

import '../../accessibility/astro_semantics.dart';
import '../../ffi_bridge.dart';
import '../../icons/parabola_icons.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';

/// One chart, many cases: a linked chart stays in its home case and shows in
/// others by reference (`LinkChartToCase`). These sheets add those links.

/// The case that stores [chart] (its own case unless it is linked in).
String chartHomeCaseId(Map<String, dynamic> chart, String caseId) =>
    (chart['linkedFromCaseId'] as String?) ?? caseId;

typedef _PickItem = ({String key, String title, String subtitle, Object payload});

/// Picks a chart from the whole vault to show in [caseId] too. Returns the
/// updated case, or null when nothing was added.
Future<Map<String, dynamic>?> showAddExistingChartSheet(
  BuildContext context, {
  required String caseId,
  required String caseTitle,
  required List<Map<String, dynamic>> currentCharts,
}) async {
  final l10n = l10nOf(context);
  final have = {for (final c in currentCharts) '${chartHomeCaseId(c, caseId)}/${c['id']}'};
  final items = <_PickItem>[
    for (final e in ParabolaBridge().listVaultCharts())
      if (e['caseId'] != caseId && !have.contains('${e['caseId']}/${(e['chart'] as Map?)?['id']}'))
        (
          key: 'chart_link_pick_${e['caseId']}_${(e['chart'] as Map?)?['id']}',
          title: '${(e['chart'] as Map?)?['label'] ?? ''}',
          subtitle: l10n.chartLinkPickSubtitle(
              '${e['caseTitle'] ?? ''}', '${(e['chart'] as Map?)?['dateDisplay'] ?? ''}'),
          payload: e,
        ),
  ];
  final picked = await _showPicker(
    context,
    sheetKey: const Key('chart_link_add_existing_sheet'),
    title: l10n.chartLinkAddExistingTitle,
    intro: l10n.chartLinkAddExistingIntro,
    searchLabel: l10n.chartLinkSearchLabel,
    empty: l10n.chartLinkNoCharts,
    items: items,
  );
  if (picked is! Map || !context.mounted) return null;
  final chart = (picked['chart'] as Map?) ?? const {};
  return _link(
    context,
    caseId: caseId,
    sourceCaseId: '${picked['caseId']}',
    chartId: '${chart['id']}',
    done: l10n.chartLinkAdded('${chart['label'] ?? ''}', caseTitle),
  );
}

/// Picks another case to show [chart] (from [caseId]) in too. True when added.
Future<bool> showLinkChartToOtherCaseSheet(
  BuildContext context, {
  required String caseId,
  required Map<String, dynamic> chart,
}) async {
  final l10n = l10nOf(context);
  final home = chartHomeCaseId(chart, caseId);
  final label = '${chart['label'] ?? ''}';
  final items = <_PickItem>[
    for (final c in ParabolaBridge().listCases())
      if (c['id'] != caseId && c['id'] != home && c['isLocked'] != true)
        (
          key: 'chart_link_case_${c['id']}',
          title: '${c['title'] ?? c['id']}',
          subtitle: '${c['category'] ?? ''}'.toUpperCase(),
          payload: c,
        ),
  ];
  final picked = await _showPicker(
    context,
    sheetKey: const Key('chart_link_other_case_sheet'),
    title: l10n.chartLinkAlsoAddTitle(label),
    searchLabel: l10n.chartLinkCaseSearchLabel,
    empty: l10n.chartLinkNoCases,
    items: items,
  );
  if (picked is! Map || !context.mounted) return false;
  final res = await _link(
    context,
    caseId: '${picked['id']}',
    sourceCaseId: caseId,
    chartId: '${chart['id']}',
    done: l10n.chartLinkAdded(label, '${picked['title'] ?? picked['id']}'),
  );
  return res != null;
}

Future<Map<String, dynamic>?> _link(
  BuildContext context, {
  required String caseId,
  required String sourceCaseId,
  required String chartId,
  required String done,
}) async {
  final l10n = l10nOf(context);
  String msg;
  Map<String, dynamic>? updated;
  try {
    updated = ParabolaBridge()
        .linkChartToCase(caseId: caseId, sourceCaseId: sourceCaseId, chartId: chartId);
    msg = done;
  } catch (e) {
    msg = l10n.chartLinkFailed(e is StateError ? e.message : '$e');
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    announceForAccessibility(context, msg);
  }
  return updated;
}

Future<Object?> _showPicker(
  BuildContext context, {
  required Key sheetKey,
  required String title,
  String? intro,
  required String searchLabel,
  required String empty,
  required List<_PickItem> items,
}) =>
    showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => _PickerSheet(
        key: sheetKey,
        title: title,
        intro: intro,
        searchLabel: searchLabel,
        empty: empty,
        items: items,
      ),
    );

class _PickerSheet extends StatefulWidget {
  final String title;
  final String? intro;
  final String searchLabel;
  final String empty;
  final List<_PickItem> items;

  const _PickerSheet({
    super.key,
    required this.title,
    this.intro,
    required this.searchLabel,
    required this.empty,
    required this.items,
  });

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? widget.items
        : widget.items
            .where((i) => '${i.title} ${i.subtitle}'.toLowerCase().contains(q))
            .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Semantics(
                  header: true,
                  child: Text(widget.title,
                      style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ),
              if (widget.intro != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(widget.intro!, style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                ),
              if (widget.items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: TextField(
                    key: const Key('chart_link_search_field'),
                    autofocus: true,
                    style: TextStyle(color: AppTheme.text),
                    decoration: InputDecoration(
                      labelText: widget.searchLabel,
                      prefixIcon: const Icon(PIcons.search_rounded),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      widget.items.isEmpty ? widget.empty : l10n.chartLinkNoMatch(_query.trim()),
                      style: TextStyle(color: AppTheme.textMuted),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (ctx, i) {
                      final it = shown[i];
                      return ListTile(
                        key: Key(it.key),
                        leading: Icon(PIcons.link_rounded, color: AppTheme.primary),
                        title: Text(it.title, style: TextStyle(color: AppTheme.text)),
                        subtitle: Text(it.subtitle, style: TextStyle(color: AppTheme.textMuted)),
                        onTap: () => Navigator.pop(ctx, it.payload),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
