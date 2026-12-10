import 'package:flutter/material.dart';

import '../../ffi_bridge.dart' show asMapList, kSignNames;
import '../../l10n/astro_names.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../astro_primitives.dart';
import '../chart_context_selector_bar.dart';
import '../vedic_square_chart.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';

/// Full interactive Vedic Shodashavarga + Higher Harmonics (`D1`–`D150`) panel
/// for the Observatory Hub. Renders a live graphical North/South Indian
/// `VedicSquareChart`, exposes all 7 lineage convention selectors, shows
/// `±Δt` rectification sensitivity flips, and launches any Varga as a main
/// graphical chart in `/chart_view`.
class ObservatoryVargaPanel extends StatelessWidget {
  final ResolvedChartContext chartContext;
  final String selectedVarga;
  final bool isSouthStyle;
  final VargaConventionsConfig conventions;
  final Map<String, dynamic>? vargaSuiteReport;
  final Map<String, dynamic>? selectedVargaAnalysis;
  final Map<String, dynamic>? sensitivityReport;
  final String squareText;
  final ValueChanged<String> onSelectVarga;
  final ValueChanged<bool> onToggleSouth;
  final ValueChanged<VargaConventionsConfig> onConventionsChanged;

  const ObservatoryVargaPanel({
    super.key,
    required this.chartContext,
    required this.selectedVarga,
    required this.isSouthStyle,
    required this.conventions,
    required this.vargaSuiteReport,
    required this.selectedVargaAnalysis,
    required this.sensitivityReport,
    required this.squareText,
    required this.onSelectVarga,
    required this.onToggleSouth,
    required this.onConventionsChanged,
  });

  List<Map<String, dynamic>> _resolvePlanetsForSquare(
    Map<String, dynamic>? matchingSuiteChart,
  ) {
    final direct = asMapList(selectedVargaAnalysis?['planets']);
    if (direct.isNotEmpty) return direct;

    final bodies = asMapList(matchingSuiteChart?['bodies']);
    if (bodies.isNotEmpty) {
      return bodies.map((b) {
        final signIdx =
            ((b['signIndex'] as num?)?.toInt() ?? 0).clamp(0, 11);
        final degInSign =
            ((b['degInSign'] as num?)?.toDouble() ?? 15.0).clamp(0.0, 29.999);
        return <String, dynamic>{
          'name': (b['name'] as String?) ?? 'Body',
          'lon': signIdx * 30.0 + degInSign,
          'retrograde': b['retrograde'] == true || b['isRetrograde'] == true,
          'isVargottama': b['vargottama'] == true || b['isVargottama'] == true,
        };
      }).toList();
    }

    // Offline preview fallback (widget tests without FFI): showcase Lagna + classics
    final div = vargaMetaForCode(selectedVarga).divisor;
    const baseLons = [
      ('Sun', 284.2),
      ('Moon', 67.5),
      ('Mars', 312.0),
      ('Mercury', 271.8),
      ('Jupiter', 142.4),
      ('Venus', 248.1),
      ('Saturn', 32.6),
      ('Rahu', 112.0),
      ('Ketu', 292.0),
    ];
    return [
      for (final item in baseLons)
        {
          'name': item.$1,
          'lon': (item.$2 * div) % 360.0,
          'retrograde': item.$1 == 'Rahu' || item.$1 == 'Ketu',
        },
    ];
  }

  double _resolveAscLon(Map<String, dynamic>? matchingSuiteChart) {
    final asc = (selectedVargaAnalysis?['asc'] as num?)?.toDouble();
    if (asc != null && asc.isFinite) return asc;
    final signIdx = (matchingSuiteChart?['ascSignIndex'] as num?)?.toInt();
    final deg = (matchingSuiteChart?['ascDegInSign'] as num?)?.toDouble();
    if (signIdx != null) {
      return ((signIdx % 12) * 30.0) + (deg ?? 15.0);
    }
    final div = vargaMetaForCode(selectedVarga).divisor;
    return (15.0 * div) % 360.0;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final norm = normalizeVargaCode(selectedVarga);
    final meta = vargaMetaForCode(norm);
    final suiteCharts = asMapList(vargaSuiteReport?['charts']);
    Map<String, dynamic>? matchingChart;
    for (final c in suiteCharts) {
      if (normalizeVargaCode(c['varga'] as String?) == norm) {
        matchingChart = c;
        break;
      }
    }

    final planets = _resolvePlanetsForSquare(matchingChart);
    final ascLon = _resolveAscLon(matchingChart);
    final flips = asMapList(sensitivityReport?['flips']);
    final sensitiveVargas = ((sensitivityReport?['sensitiveVargas'] as List?) ??
            const [])
        .map((e) => e.toString())
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AstroSectionCard(
          title: l10n.vargaAll22CardTitle,
          subtitle: '${meta.displayLabel} — ${meta.domain}',
          icon: PIcons.grid_view_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    key: const Key('obs_varga_open_main_btn'),
                    onPressed: () {
                      final args = chartContext.toChartArgs();
                      args['vargaDivision'] = norm;
                      args['vargaConventions'] = conventions.toWire();
                      Navigator.pushNamed(context, '/chart_view',
                          arguments: args);
                    },
                    icon: const Icon(PIcons.open_in_new_rounded, size: 15),
                    label: Text(
                      l10n.vargaOpenMainChartBtn,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kVargaDivisions22.map((v) {
                  final selected = v.code == norm;
                  return ChoiceChip(
                    key: Key('obs_varga_chip_${v.code}'),
                    label: Text(
                      '${v.code} ${v.sanskrit}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? Colors.white : AppTheme.text,
                      ),
                    ),
                    selected: selected,
                    selectedColor: AppTheme.primary,
                    backgroundColor: AppTheme.surfaceHighlight,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onSelectVarga(v.code),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.toolObsChartStyle,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                  ),
                  ChoiceChip(
                    key: const Key('obs_varga_north_btn'),
                    label: Text(l10n.toolObsNorthSq, style: TextStyle(fontSize: 11)),
                    selected: !isSouthStyle,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onToggleSouth(false),
                  ),
                  ChoiceChip(
                    key: const Key('obs_varga_south_btn'),
                    label: Text(l10n.toolObsSouthSq, style: TextStyle(fontSize: 11)),
                    selected: isSouthStyle,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onToggleSouth(true),
                  ),
                  if (matchingChart != null)
                    Text(
                      'Lagna: ${localizeAstroName(l10n, '${matchingChart['ascSignName'] ?? kSignNames[((ascLon / 30).floor()) % 12]}')}',
                      style: TextStyle(
                        color: AppTheme.gold,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340, maxHeight: 340),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: VedicSquareChart(
                      key: const Key('obs_varga_graphical_chart'),
                      style: isSouthStyle ? 'vedic_south' : 'vedic_north',
                      planetLabelStyle: 'vedic_abbr',
                      showNakshatras: true,
                      planets: planets,
                      ascLon: ascLon,
                      hasHouses: true,
                      chartTitle: '$norm ${meta.sanskrit}',
                      ayanamsaLabel: chartContext.siderealAyanamsa != null
                          ? '${l10n.chartSiderealLabel} #${chartContext.siderealAyanamsa}'
                          : 'Lahiri',
                      vargaDivision: norm,
                      interactive: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AstroSectionCard(
          title: l10n.vargaConventionsTitle,
          subtitle: l10n.vargaConventionsSubtitle,
          icon: PIcons.tune_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                key: const Key('d150_unequal_toggle'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  l10n.vargaUnequalD150Label,
                  style: const TextStyle(fontSize: 12.5),
                ),
                value: conventions.d150 == 'unequal_shodashavarga150',
                onChanged: (v) => onConventionsChanged(
                  conventions.copyWith(
                    d150: v ? 'unequal_shodashavarga150' : 'equal150',
                  ),
                ),
              ),
              const Divider(height: 16),
              for (final entry
                  in VargaConventionsConfig.kOptionsByDivision.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${entry.key} (${vargaMetaForCode(entry.key).sanskrit})',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: entry.value.map((opt) {
                          final active =
                              conventions.valueForDivision(entry.key) == opt.$1;
                          return ChoiceChip(
                            key: Key('obs_conv_${entry.key}_${opt.$1}'),
                            label: Text(opt.$2,
                                style: const TextStyle(fontSize: 10.5)),
                            selected: active,
                            visualDensity: AppDensity.compact,
                            onSelected: (_) => onConventionsChanged(
                              conventions.withDivisionValue(
                                  entry.key, opt.$1),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AstroSectionCard(
          key: const Key('obs_varga_sensitivity_table'),
          title: l10n.vargaSensitivityHeading,
          subtitle: flips.isEmpty
              ? l10n.toolObsDetectsSignBoundaryFlipsInFastVargasD60D150
              : l10n.toolObsVargaFlips(flips.length, sensitiveVargas.join(", ")),
          icon: PIcons.timer_outlined,
          child: flips.isEmpty
              ? Text(
                  l10n.toolObsNoTSensitivityFlipsDetectedYetForTheActiveOf,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                )
              : AstroScrollableDataTable(
                  columns: ['Varga', l10n.toolObsBody, l10n.toolObsTSec, 'Natal', l10n.toolObsShifted],
                  rows: flips.take(18).map((f) {
                    final dt = (f['deltaSeconds'] as num?)?.toInt() ?? 0;
                    return [
                      '${f['varga'] ?? ''}',
                      localizeAstroName(l10n, '${f['bodyName'] ?? ''}'),
                      '${dt >= 0 ? '+$dt' : '$dt'}s',
                      localizeAstroName(l10n, '${f['natalSign'] ?? ''}'),
                      localizeAstroName(l10n, '${f['shiftedSign'] ?? ''}'),
                    ];
                  }).toList(),
                ),
        ),
        if (suiteCharts.isNotEmpty) ...[
          const SizedBox(height: 10),
          AstroSectionCard(
            title: l10n.toolObsVargaMatrix(suiteCharts.length),
            icon: PIcons.table_rows_rounded,
            child: AstroScrollableDataTable(
              columns: ['Varga', l10n.toolObsSanskritDomain, l10n.toolObsLagnaSign, l10n.toolObsDegInSign],
              rows: suiteCharts.map((c) {
                final v = (c['varga'] as String?) ?? '';
                final m = vargaMetaForCode(v);
                return [
                  v,
                  '${m.sanskrit} • ${m.domain}',
                  localizeAstroName(l10n, '${c['ascSignName'] ?? ''}'),
                  '${((c['ascDegInSign'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}°',
                ];
              }).toList(),
            ),
          ),
        ],
        if (squareText.isNotEmpty) ...[
          const SizedBox(height: 10),
          AstroCollapsiblePanel(
            title: l10n.toolObsCliSquareGrid(norm),
            initiallyExpanded: false,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                squareText,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: AppTheme.text,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
