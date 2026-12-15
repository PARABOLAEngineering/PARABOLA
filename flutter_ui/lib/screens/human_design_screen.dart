import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../utils/civil_time.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../widgets/human_design/bodygraph.dart';
import '../widgets/knowledgebase_sheet.dart';

const String kHumanDesignEntranceSlug = 'kb://traditions/human-design';

/// Human Design view for one chart moment (hidden `human_design` experiment).
class HumanDesignScreen extends StatefulWidget {
  const HumanDesignScreen({
    super.key,
    required this.jdUt,
    required this.name,
    this.chart,
  });

  final double jdUt;
  final String name;

  /// Precomputed chart; when null it is fetched from the core.
  final Map<String, dynamic>? chart;

  @override
  State<HumanDesignScreen> createState() => _HumanDesignScreenState();
}

class _HumanDesignScreenState extends State<HumanDesignScreen> {
  Map<String, dynamic>? _chart;
  String? _error;
  bool _noChart = false; // message localized in build (no inherited lookups in initState)

  @override
  void initState() {
    super.initState();
    _chart = widget.chart;
    if (_chart == null) {
      try {
        _chart = ParabolaBridge().getHumanDesignChart(widget.jdUt);
        if (_chart == null) _noChart = true;
      } catch (e) {
        _error = '$e';
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final chart = _chart;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(l10nOf(context).toolHdTitle(widget.name)),
        actions: [
          if (chart != null)
            PrintButton(
              key: const Key('hd_print_btn'),
              size: 20,
              job: (l) async => PrintJob(
                title: l.toolHdTitle(widget.name),
                subtitle: formatJdLocal(widget.jdUt, weekday: false),
                sections: [
                  PrintSection(l.printSecChart, [
                    await widgetFigure(
                      Padding(padding: const EdgeInsets.all(8), child: Bodygraph(chart: chart)),
                      label: l.toolHdTitle(widget.name),
                      size: const Size(420, 620),
                      maxHeight: 0.6,
                    ),
                  ]),
                  PrintSection(l.printColDetails, dataBlocks(l, chart)),
                ],
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _SynthesisNote(),
            const SizedBox(height: 12),
            if (chart == null)
              Text(_error ?? (_noChart ? l10nOf(context).toolHdNoChart : ''), style: TextStyle(color: AppTheme.error))
            else ...[
              _Header(chart: chart),
              const SizedBox(height: 16),
              LayoutBuilder(builder: (context, box) {
                final graph = Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Bodygraph(chart: chart),
                  ),
                );
                final personality = _ActivationList(
                  title: l10nOf(context).toolHdPersonalityBirth,
                  color: AppTheme.text,
                  rows: chart['personality'] as List? ?? const [],
                );
                final design = _ActivationList(
                  title: l10nOf(context).toolHdDesignSun88Earlier,
                  color: AppTheme.primaryText,
                  rows: chart['design'] as List? ?? const [],
                );
                if (box.maxWidth >= 720) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: design),
                      Expanded(flex: 2, child: graph),
                      Expanded(child: personality),
                    ],
                  );
                }
                return Column(children: [
                  graph,
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: design),
                      const SizedBox(width: 12),
                      Expanded(child: personality),
                    ],
                  ),
                ]);
              }),
            ],
          ],
        ),
      ),
    );
  }
}

class _SynthesisNote extends StatelessWidget {
  const _SynthesisNote();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          l10nOf(context).toolHdHumanDesignIsAModernSynthesisNotATraditional,
          style: TextStyle(color: AppTheme.textMuted),
        ),
        TextButton(
          key: const Key('hd_about_link'),
          onPressed: () => showKnowledgebaseArticleSheet(
            context,
            slug: kHumanDesignEntranceSlug,
          ),
          child: Text(l10nOf(context).toolHdAboutHumanDesign),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.chart});
  final Map<String, dynamic> chart;

  @override
  Widget build(BuildContext context) {
    final cross = (chart['incarnationCross'] as Map?) ?? const {};
    final l10n = l10nOf(context);
    final rows = <(String, String)>[
      (l10n.toolHdType, '${chart['hdType'] ?? '—'}'),
      (l10n.toolHdAuthority, '${chart['authority'] ?? '—'}'),
      (l10n.toolHdProfile, '${chart['profile'] ?? '—'}'),
      (l10n.toolHdDefinition, '${chart['definition'] ?? '—'}'),
      (
        l10n.toolHdIncarnationCross,
        '${cross['angle'] ?? '—'}, ${l10n.toolHdGates} ${cross['personalitySun']}/'
            '${cross['personalityEarth']} | ${cross['designSun']}/${cross['designEarth']}',
      ),
    ];
    return MergeSemantics(
      child: Wrap(
        spacing: 20,
        runSpacing: 8,
        children: [
          for (final (label, value) in rows)
            Text.rich(TextSpan(children: [
              TextSpan(
                text: '$label: ',
                style: TextStyle(color: AppTheme.textMuted),
              ),
              TextSpan(
                text: value,
                style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ])),
        ],
      ),
    );
  }
}

class _ActivationList extends StatelessWidget {
  const _ActivationList({
    required this.title,
    required this.color,
    required this.rows,
  });

  final String title;
  final Color color;
  final List rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 6),
        for (final r in rows.whereType<Map>())
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                SizedBox(
                  width: 24,
                  child: ExcludeSemantics(
                    child: Text(
                      bodyGlyph(r['body'] == 'North Node'
                          ? 'True Node'
                          : '${r['body']}'),
                      style: TextStyle(color: color),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    localizeAstroName(l10nOf(context), '${r['body']}'),
                    style: TextStyle(color: AppTheme.text),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${r['gate']}.${r['line']}',
                  semanticsLabel: l10nOf(context).toolHdGateLineSemantics('${r['gate']}', '${r['line']}'),
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}
