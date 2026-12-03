import 'package:flutter/material.dart';

import '../ffi_bridge.dart' show kSignNames;
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../winding_controller.dart';
import 'vedic_square_chart.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

/// Opens the scrollable Varga D1–D150 accordion popup allowing the user to
/// browse all 22 Vedic divisions, expand inline live previews and lineage
/// conventions, inspect Vargottama / Pushkara highlights, and settle on or
/// save a divisional chart directly from the main chart screen.
Future<void> showVargaAccordionPopup(
  BuildContext context, {
  required WindingController controller,
  required String chartStyle, // 'vedic_north' | 'vedic_south' | 'western_wheel'
  required String vedicLabelStyle,
  required bool showNakshatras,
  required Future<void> Function(String division, VargaConventionsConfig conv)
      onSettleDivision,
  Future<void> Function(String division, VargaConventionsConfig conv)?
      onSaveDivisionAsChart,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _VargaAccordionSheet(
      controller: controller,
      chartStyle: chartStyle,
      vedicLabelStyle: vedicLabelStyle,
      showNakshatras: showNakshatras,
      onSettleDivision: onSettleDivision,
      onSaveDivisionAsChart: onSaveDivisionAsChart,
    ),
  );
}

class _VargaAccordionSheet extends StatefulWidget {
  final WindingController controller;
  final String chartStyle;
  final String vedicLabelStyle;
  final bool showNakshatras;
  final Future<void> Function(String division, VargaConventionsConfig conv)
      onSettleDivision;
  final Future<void> Function(String division, VargaConventionsConfig conv)?
      onSaveDivisionAsChart;

  const _VargaAccordionSheet({
    required this.controller,
    required this.chartStyle,
    required this.vedicLabelStyle,
    required this.showNakshatras,
    required this.onSettleDivision,
    this.onSaveDivisionAsChart,
  });

  @override
  State<_VargaAccordionSheet> createState() => _VargaAccordionSheetState();
}

class _VargaAccordionSheetState extends State<_VargaAccordionSheet> {
  String _filterGroup = 'all'; // 'all' | 'shodashavarga' | 'research'
  String _query = '';
  late String _expandedCode;
  late VargaConventionsConfig _conventions;
  bool _previewSouth = false;

  @override
  void initState() {
    super.initState();
    _expandedCode = normalizeVargaCode(widget.controller.vargaDivision);
    _conventions = VargaConventionsConfig.fromWire(
      widget.controller.vargaConventions,
    );
    _previewSouth = widget.chartStyle == 'vedic_south';
    widget.controller.ensureVargaSuiteCached(overrideConventions: _conventions.toWire());
  }

  List<VargaDivisionMeta> get _filteredDivisions {
    final q = _query.trim().toLowerCase();
    return kVargaDivisions22.where((m) {
      if (_filterGroup == 'shodashavarga' && m.group != 'shodashavarga') {
        return false;
      }
      if (_filterGroup == 'research' &&
          m.group != 'research' &&
          m.group != 'sub_varga') {
        return false;
      }
      if (q.isEmpty) return true;
      return m.code.toLowerCase().contains(q) ||
          m.sanskrit.toLowerCase().contains(q) ||
          m.english.toLowerCase().contains(q) ||
          m.domain.toLowerCase().contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _bodiesForPreview(
    VargaDivisionMeta meta,
    Map<String, dynamic>? report,
  ) {
    final raw = (report?['bodies'] as List?) ?? const [];
    if (raw.isEmpty) {
      // Quick proportional projection if suite is still streaming
      return widget.controller.planets.map((p) {
        final rawLon = (p['lon'] as num?)?.toDouble() ?? 0.0;
        final proj = (((rawLon * meta.divisor) % 360.0) + 360.0) % 360.0;
        final si = (proj ~/ 30) % 12;
        return <String, dynamic>{
          ...p,
          'lon': proj,
          'signIndex': si,
          'signName': kSignNames[si],
          'deg': (proj % 30.0).floor(),
        };
      }).toList();
    }
    return raw.whereType<Map>().map((item) {
      final b = item.cast<String, dynamic>();
      final sIdx = ((b['signIndex'] as num?)?.toInt() ?? 0).clamp(0, 11);
      final degInSign = (b['degInSign'] as num?)?.toDouble() ?? 0.0;
      return <String, dynamic>{
        'id': b['id'] ?? 0,
        'name': b['name'] ?? '',
        'lon': sIdx * 30.0 + degInSign,
        'signIndex': sIdx,
        'signName': b['signName'] ?? kSignNames[sIdx],
        'deg': degInSign.floor(),
        'isVargottama': false,
      };
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      builder: (context, scrollCtrl) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final suite = widget.controller.vargaSuiteByCode;
          final summary = widget.controller.vargaSuiteSummary;
          final vargottama =
              ((summary?['vargottamaBodies'] as List?) ?? const [])
                  .map((e) => e.toString())
                  .toList();
          final pushkara =
              ((summary?['pushkaraNavamsaBodies'] as List?) ?? const [])
                  .map((e) => e.toString())
                  .toList();
          final divs = _filteredDivisions;
          final activeDiv = normalizeVargaCode(widget.controller.vargaDivision);

          return Column(
            key: const Key('varga_accordion_sheet'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
                child: Row(
                  children: [
                    Icon(PIcons.grid_view_rounded, color: AppTheme.gold, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.vargaAccordionTitle,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            l10n.vargaAccordionSubtitle,
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('varga_accordion_close_btn'),
                      tooltip: 'Close',
                      icon: Icon(PIcons.close_rounded, color: AppTheme.textMuted),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('varga_accordion_search'),
                        onChanged: (v) => setState(() => _query = v),
                        style: TextStyle(color: AppTheme.text, fontSize: 12.5),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: l10n.vargaSearchHint,
                          prefixIcon: Icon(PIcons.search_rounded,
                              size: 16, color: AppTheme.textMuted),
                          filled: true,
                          fillColor: AppTheme.surfaceHighlight,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: AppTheme.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(_previewSouth ? 'South Sq' : 'North Sq',
                          style: const TextStyle(fontSize: 11)),
                      selected: true,
                      onSelected: (_) =>
                          setState(() => _previewSouth = !_previewSouth),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    for (final g in [
                      ('all', '${l10n.vargaFilterAll} (22)'),
                      ('shodashavarga', '${l10n.vargaFilterShodasha} (16)'),
                      ('research', '${l10n.vargaFilterHigher} (6)'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('varga_filter_${g.$1}'),
                          label: Text(g.$2, style: const TextStyle(fontSize: 11)),
                          selected: _filterGroup == g.$1,
                          selectedColor: AppTheme.primary,
                          onSelected: (_) => setState(() => _filterGroup = g.$1),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                  itemCount: divs.length,
                  itemBuilder: (context, idx) {
                    final m = divs[idx];
                    final isExpanded = _expandedCode == m.code;
                    final isActive = activeDiv == m.code;
                    final rep = suite[m.code];
                    final ascSignIdx =
                        (rep?['ascSignIndex'] as num?)?.toInt() ??
                            (((widget.controller.asc * m.divisor) ~/ 30) % 12);
                    final ascDegInSign =
                        (rep?['ascDegInSign'] as num?)?.toDouble() ??
                            ((widget.controller.asc * m.divisor) % 30.0);
                    final ascSignName =
                        (rep?['ascSignName'] as String?) ??
                            kSignNames[ascSignIdx.clamp(0, 11)];

                    return AnimatedContainer(
                      key: Key('varga_accordion_row_${m.code}'),
                      duration: AppMotion.base,
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppTheme.primary.withValues(alpha: 0.12)
                            : AppTheme.surfaceHighlight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isActive
                              ? AppTheme.primary
                              : (isExpanded
                                  ? AppTheme.secondary.withValues(alpha: 0.7)
                                  : AppTheme.border),
                          width: isActive ? 1.4 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              setState(() {
                                _expandedCode =
                                    isExpanded ? '' : m.code;
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 48,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 4),
                                    decoration: BoxDecoration(
                                      color: isActive
                                          ? AppTheme.primary
                                          : AppTheme.surface,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isActive
                                            ? AppTheme.primary
                                            : AppTheme.border,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      m.code,
                                      style: TextStyle(
                                        color: isActive
                                            ? Colors.white
                                            : AppTheme.gold,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${m.sanskrit} • ${m.english}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: AppTheme.text,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '${m.domain} • Lagna $ascSignName ${ascDegInSign.toStringAsFixed(1)}°',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isActive)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(
                                        PIcons.check_circle_rounded,
                                        size: 16,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                  Icon(
                                    isExpanded
                                        ? PIcons.expand_less_rounded
                                        : PIcons.expand_more_rounded,
                                    color: AppTheme.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          AnimatedSize(
                            duration: AppMotion.base,
                            curve: Curves.easeOutCubic,
                            child: isExpanded
                                ? _buildExpandedContent(
                                    context,
                                    l10n,
                                    m,
                                    rep,
                                    ascSignIdx,
                                    ascDegInSign,
                                    vargottama,
                                    pushkara,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildExpandedContent(
    BuildContext context,
    dynamic l10n,
    VargaDivisionMeta m,
    Map<String, dynamic>? rep,
    int ascSignIdx,
    double ascDegInSign,
    List<String> vargottama,
    List<String> pushkara,
  ) {
    final previewBodies = _bodiesForPreview(m, rep);
    final previewAscLon = ascSignIdx * 30.0 + ascDegInSign;
    final convOpts = VargaConventionsConfig.kOptionsByDivision[m.code];
    final currentConv = _conventions.valueForDivision(m.code);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 12),
          LayoutBuilder(
            builder: (ctx, c) {
              final side = c.maxWidth < 320 ? 150.0 : 176.0;
              final previewSq = SizedBox(
                width: side,
                height: side,
                child: VedicSquareChart(
                  style: _previewSouth ? 'vedic_south' : 'vedic_north',
                  planetLabelStyle: widget.vedicLabelStyle,
                  showNakshatras: widget.showNakshatras,
                  planets: previewBodies,
                  ascLon: previewAscLon,
                  hasHouses: widget.controller.hasHouses,
                  interactive: false,
                  chartTitle: '${m.code} ${m.sanskrit.toUpperCase()}',
                  ayanamsaLabel: m.domain,
                ),
              );
              final detailsCol = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.english,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Divisor 1/${m.divisor} (${(30.0 / m.divisor).toStringAsFixed(m.divisor >= 30 ? 3 : 2)}°/cell)',
                    style: TextStyle(color: AppTheme.secondary, fontSize: 11),
                  ),
                  if (vargottama.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Vargottama: ${vargottama.join(', ')}',
                      style: TextStyle(color: AppTheme.gold, fontSize: 11),
                    ),
                  ],
                  if (pushkara.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Pushkara: ${pushkara.join(', ')}',
                      style: TextStyle(color: AppTheme.success, fontSize: 11),
                    ),
                  ],
                ],
              );
              if (c.maxWidth >= 340) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    previewSq,
                    const SizedBox(width: 12),
                    Expanded(child: detailsCol),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: previewSq),
                  const SizedBox(height: 8),
                  detailsCol,
                ],
              );
            },
          ),
          if (convOpts != null && convOpts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Convention Scheme (${m.code})',
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: convOpts.map((opt) {
                final selected = currentConv == opt.$1;
                return ChoiceChip(
                  key: Key('varga_conv_${m.code}_${opt.$1}'),
                  label: Text(opt.$2, style: const TextStyle(fontSize: 10.5)),
                  selected: selected,
                  visualDensity: AppDensity.compact,
                  onSelected: (_) {
                    final updated =
                        _conventions.withDivisionValue(m.code, opt.$1);
                    setState(() => _conventions = updated);
                    widget.controller.ensureVargaSuiteCached(
                      overrideConventions: updated.toWire(),
                      force: true,
                    );
                  },
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                key: Key('varga_settle_btn_${m.code}'),
                onPressed: () async {
                  Navigator.pop(context);
                  await widget.onSettleDivision(m.code, _conventions);
                },
                icon: const Icon(PIcons.check_rounded, size: 16),
                label: Text(l10n.vargaSettleAction(m.code)),
              ),
              if (widget.onSaveDivisionAsChart != null)
                OutlinedButton.icon(
                  key: Key('varga_save_btn_${m.code}'),
                  onPressed: () async {
                    Navigator.pop(context);
                    await widget.onSaveDivisionAsChart!(m.code, _conventions);
                  },
                  icon: const Icon(PIcons.bookmark_add_outlined, size: 16),
                  label: Text(l10n.vargaSaveChartAction),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
