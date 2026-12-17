import 'package:flutter/material.dart';

import '../../ffi_bridge.dart';
import '../../l10n/astro_names.dart';
import '../../icons/parabola_icons.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../chart_avatar.dart';
import '../app_feedback.dart';

/// A case's charts arranged as a family tree, with the placements that repeat
/// down the generations. Links live in the core (`SetCaseFamilyLinks`); the
/// generations and patterns come from `GetCaseFamilyPatterns`.
class FamilyTreeView extends StatefulWidget {
  final String caseId;
  final List<Map<String, dynamic>> charts;
  final List<Map<String, dynamic>> links;

  /// Called with the updated case after links change.
  final ValueChanged<Map<String, dynamic>> onCaseChanged;
  final ValueChanged<Map<String, dynamic>>? onOpenChart;
  final VoidCallback? onPrint;

  /// Adds a chart from another case (linked, not copied) / a brand-new chart.
  final VoidCallback? onAddExisting;
  final VoidCallback? onNewChart;

  const FamilyTreeView({
    super.key,
    required this.caseId,
    required this.charts,
    required this.links,
    required this.onCaseChanged,
    this.onOpenChart,
    this.onPrint,
    this.onAddExisting,
    this.onNewChart,
  });

  @override
  State<FamilyTreeView> createState() => _FamilyTreeViewState();
}

const _kinds = ['parent', 'child', 'partner', 'sibling'];

String _kindLabel(AppLocalizations l10n, Object? kind) => switch (kind) {
      'child' => l10n.caseFamilyKindChild,
      'partner' => l10n.caseFamilyKindPartner,
      'sibling' => l10n.caseFamilyKindSibling,
      _ => l10n.caseFamilyKindParent,
    };

class _FamilyTreeViewState extends State<FamilyTreeView> {
  Map<String, int> _gen = const {};
  List<Map<String, dynamic>> _patterns = const [];
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(FamilyTreeView old) {
    super.didUpdateWidget(old);
    if (old.links.length != widget.links.length || old.caseId != widget.caseId) _refresh();
  }

  Future<void> _refresh() async {
    if (widget.links.isEmpty) {
      setState(() {
        _gen = const {};
        _patterns = const [];
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final r = await ParabolaBridge().getCaseFamilyPatterns(widget.caseId);
      if (!mounted) return;
      setState(() {
        _gen = {
          for (final g in (r['generations'] as List? ?? const []))
            if (g is List && g.length == 2) '${g[0]}': (g[1] as num).toInt(),
        };
        _patterns = asMapList(r['patterns']);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _label(String id) =>
      (widget.charts.firstWhere((c) => c['id'] == id, orElse: () => const {})['label'] as String?) ?? id;

  Future<void> _save(List<Map<String, dynamic>> links) async {
    final onCaseChanged = widget.onCaseChanged;
    try {
      final c = ParabolaBridge().setCaseFamilyLinks(caseId: widget.caseId, links: links);
      onCaseChanged(c);
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _addRelationship({String? fromId}) async {
    if (widget.charts.length < 2) return;
    var a = fromId ?? widget.charts.first['id'] as String;
    var kind = 'parent';
    var b = (widget.charts.firstWhere((c) => c['id'] != a)['id']) as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          DropdownButton<String> person(String v, ValueChanged<String> on, Key key) => DropdownButton<String>(
                key: key,
                isExpanded: true,
                value: v,
                items: [
                  for (final c in widget.charts)
                    DropdownMenuItem(value: c['id'] as String, child: Text('${c['label']}')),
                ],
                onChanged: (x) => set(() => on(x!)),
              );
          final l10n = l10nOf(ctx);
          return AlertDialog(
            title: Text(l10n.caseFamilyAddRelationship),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                person(a, (x) => a = x, const Key('family_rel_a')),
                DropdownButton<String>(
                  key: const Key('family_rel_kind'),
                  isExpanded: true,
                  value: kind,
                  items: [for (final k in _kinds) DropdownMenuItem(value: k, child: Text(_kindLabel(l10n, k)))],
                  onChanged: (x) => set(() => kind = x!),
                ),
                person(b, (x) => b = x, const Key('family_rel_b')),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.actionCancel)),
              FilledButton(
                key: const Key('family_rel_save'),
                onPressed: a == b ? null : () => Navigator.pop(ctx, true),
                child: Text(l10n.caseFamilyAdd),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final link = kind == 'child'
        ? {'fromChartId': b, 'toChartId': a, 'kind': 'parent'}
        : {'fromChartId': a, 'toChartId': b, 'kind': kind};
    await _save([...widget.links, link]);
  }

  Future<void> _personActions(String id) async {
    final mine = widget.links.where((l) => l['fromChartId'] == id || l['toChartId'] == id).toList();
    final l10n = l10nOf(context);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(_label(id), style: const TextStyle(fontWeight: FontWeight.w700))),
            if (widget.onOpenChart != null)
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(l10n.caseFamilyOpenChart),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenChart!(widget.charts.firstWhere((c) => c['id'] == id));
                },
              ),
            ListTile(
              leading: const Icon(Icons.add_link),
              title: Text(l10n.caseFamilyAddRelationship),
              onTap: () {
                Navigator.pop(ctx);
                _addRelationship(fromId: id);
              },
            ),
            for (final l in mine)
              ListTile(
                leading: const Icon(Icons.link_off),
                title: Text(l10n.caseFamilyRemoveLink(_describe(l10n, l))),
                onTap: () {
                  Navigator.pop(ctx);
                  _save(widget.links.where((x) => !identical(x, l)).toList());
                  showUndoToast(context, l10n.shellRemovedNamed(_describe(l10n, l)),
                      () => _save([...widget.links, l]));
                },
              ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic>? _chart(String id) => widget.charts.where((c) => c['id'] == id).firstOrNull;

  String _describe(AppLocalizations l10n, Map<String, dynamic> l) {
    final k = _kindLabel(l10n, l['kind']);
    return '${_label('${l['fromChartId']}')} $k ${_label('${l['toChartId']}')}';
  }

  String _semantics(AppLocalizations l10n, String id) {
    String names(Iterable<String> ids) => ids.map(_label).reduce(l10n.caseFamilyNamesJoin);
    final parents = widget.links.where((l) => l['kind'] == 'parent' && l['toChartId'] == id).map((l) => '${l['fromChartId']}');
    final kids = widget.links.where((l) => l['kind'] == 'parent' && l['fromChartId'] == id).map((l) => '${l['toChartId']}');
    final partners = widget.links
        .where((l) => l['kind'] == 'partner' && (l['fromChartId'] == id || l['toChartId'] == id))
        .map((l) => l['fromChartId'] == id ? '${l['toChartId']}' : '${l['fromChartId']}');
    return [
      _label(id),
      l10n.caseFamilyGeneration((_gen[id] ?? 0) + 1),
      if (parents.isNotEmpty) l10n.caseFamilyChildOf(names(parents)),
      if (partners.isNotEmpty) l10n.caseFamilyPartnerOf(names(partners)),
      if (kids.isNotEmpty) l10n.caseFamilyParentOf(names(kids)),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final rows = <int, List<String>>{};
    for (final e in _gen.entries) {
      (rows[e.value] ??= []).add(e.key);
    }
    final gens = rows.keys.toList()..sort();
    final l10n = l10nOf(context);
    const cardW = 150.0, gapX = 24.0, rowH = 120.0, cardH = 56.0;
    final widest = gens.fold<int>(0, (m, g) => rows[g]!.length > m ? rows[g]!.length : m);
    final canvasW = (widest * (cardW + gapX)).clamp(320.0, double.infinity);
    final pos = <String, Offset>{};
    for (final g in gens) {
      final ids = rows[g]!;
      final rowW = ids.length * (cardW + gapX) - gapX;
      final x0 = (canvasW - rowW) / 2;
      for (var i = 0; i < ids.length; i++) {
        pos[ids[i]] = Offset(x0 + i * (cardW + gapX), gens.indexOf(g) * rowH);
      }
    }

    return ListView(
      key: const Key('family_tree_view'),
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.onAddExisting != null || widget.onNewChart != null) ...[
          Text(l10n.familyMemberHint, style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.onAddExisting != null)
                FilledButton.tonalIcon(
                  key: const Key('family_add_existing'),
                  onPressed: widget.onAddExisting,
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(l10n.familyAddMember),
                ),
              if (widget.onNewChart != null)
                OutlinedButton.icon(
                  key: const Key('family_new_person'),
                  onPressed: widget.onNewChart,
                  icon: const Icon(Icons.person_add_alt, size: 18),
                  label: Text(l10n.familyNewPerson),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                widget.links.isEmpty
                    ? l10n.caseFamilyEmptyHint
                    : l10n.caseFamilyTapHint,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
              ),
            ),
            if (widget.links.isNotEmpty && widget.onPrint != null)
              IconButton(
                key: const Key('family_print_btn'),
                tooltip: l10n.printAction,
                icon: Icon(PIcons.print_rounded, color: AppTheme.secondary),
                onPressed: widget.onPrint,
              ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const Key('family_add_relationship'),
              onPressed: widget.charts.length < 2 ? null : () => _addRelationship(),
              icon: const Icon(Icons.add_link, size: 18),
              label: Text(l10n.caseFamilyAddRelationship),
            ),
          ],
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
        if (_error != null) Text(_error!, style: TextStyle(color: AppTheme.error)),
        if (pos.isNotEmpty) ...[
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: canvasW,
              height: gens.length * rowH,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _LinksPainter(widget.links, pos, cardW, cardH, AppTheme.textMuted),
                    ),
                  ),
                  for (final e in pos.entries)
                    Positioned(
                      left: e.value.dx,
                      top: e.value.dy,
                      width: cardW,
                      height: cardH,
                      child: Semantics(
                        button: true,
                        label: _semantics(l10n, e.key),
                        excludeSemantics: true,
                        child: Material(
                          key: Key('family_person_${e.key}'),
                          color: AppTheme.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: AppTheme.border),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _personActions(e.key),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (ChartPhotoRef.of(_chart(e.key)) != null) ...[
                                    ChartAvatar(
                                      key: Key('family_avatar_${e.key}'),
                                      caseId: widget.caseId,
                                      chart: _chart(e.key),
                                      size: 32,
                                      excludeSemantics: true,
                                      fallback: const SizedBox.shrink(),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Flexible(
                                    child: Text(
                                      _label(e.key),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (_patterns.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(l10n.caseFamilyPatternsHeading,
              style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final p in _patterns)
            ListTile(
              key: Key('family_pattern_${p['body']}_${p['sign']}'),
              dense: true,
              leading: const Icon(Icons.account_tree_outlined),
              title: Text('${p['description'] ?? l10n.caseFamilyPatternFallback(localizeAstroName(l10n, '${p['body']}'), localizeAstroName(l10n, '${p['sign']}'))}'),
            ),
        ],
      ],
    );
  }
}

class _LinksPainter extends CustomPainter {
  final List<Map<String, dynamic>> links;
  final Map<String, Offset> pos;
  final double w, h;
  final Color color;
  _LinksPainter(this.links, this.pos, this.w, this.h, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final l in links) {
      final a = pos['${l['fromChartId']}'], b = pos['${l['toChartId']}'];
      if (a == null || b == null) continue;
      if (l['kind'] == 'parent') {
        final from = a + Offset(w / 2, h), to = b + Offset(w / 2, 0);
        final midY = (from.dy + to.dy) / 2;
        canvas.drawPath(
          Path()
            ..moveTo(from.dx, from.dy)
            ..lineTo(from.dx, midY)
            ..lineTo(to.dx, midY)
            ..lineTo(to.dx, to.dy),
          pen,
        );
      } else {
        // Partners: double line; siblings: single line, between the cards' sides.
        final left = a.dx < b.dx ? a : b, right = a.dx < b.dx ? b : a;
        final y = left.dy + h / 2;
        final p1 = Offset(left.dx + w, y), p2 = Offset(right.dx, right.dy + h / 2);
        canvas.drawLine(p1, p2, pen);
        if (l['kind'] == 'partner') canvas.drawLine(p1 + const Offset(0, 4), p2 + const Offset(0, 4), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_LinksPainter old) => old.links != links || old.pos != pos;
}
