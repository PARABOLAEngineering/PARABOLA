import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accessibility/astro_semantics.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../media/studio/studio_subjects.dart';
import '../media/studio/studio_templates.dart';
import '../services/zodiac_palette.dart';
import '../theme.dart';
import '../utils/astro_symbols.dart';
import '../widgets/color_pick_row.dart';

/// A palette drawn from a birth chart, chart colours of your own, and an app
/// theme made from the palette.
class ChartColorsScreen extends StatefulWidget {
  const ChartColorsScreen({super.key});

  @override
  State<ChartColorsScreen> createState() => _ChartColorsScreenState();
}

class _ChartColorsScreenState extends State<ChartColorsScreen> {
  late final List<StudioCandidate> _charts = listStudioCandidates();
  int _picked = 0;
  StudioSubject? _subject;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _subject = _charts.isEmpty ? null : loadStudioSubject(_charts[_picked]);

  AppThemeController get _ctrl => AppThemeController.instance;

  void _setChartColors(Map<String, String> colors) => _ctrl.updateChartAppearance(
      _ctrl.chartAppearance.copyWith(chartColors: Map.unmodifiable(colors)));

  void _say(String text) {
    announceForAccessibility(context, text);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _role(AppLocalizations l, PaletteSwatch s) {
    final sign = localizedSignName(s.sign);
    return switch (s.role) {
      'rising' => l.palRoleRising(sign),
      'sun' => l.palRoleSun(sign),
      'moon' => l.palRoleMoon(sign),
      'venus' => l.palRoleVenus(sign),
      _ => l.palRoleMars(sign),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    return ListenableBuilder(
      listenable: _ctrl,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(l.palTitle)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _paletteCard(l),
            const SizedBox(height: 16),
            _chartColorsCard(l),
          ],
        ),
      ),
    );
  }

  Widget _paletteCard(AppLocalizations l) {
    final s = _subject;
    if (s == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l.palNoChart, style: TextStyle(color: AppTheme.textMuted)),
        ),
      );
    }
    final z = zodiacPaletteFor(s.planetLon, s.ascendant);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.palYourPalette,
                style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            if (_charts.length > 1)
              DropdownButton<int>(
                key: const Key('palette_chart_picker'),
                value: _picked,
                isExpanded: true,
                items: [
                  for (var i = 0; i < _charts.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(l.palFromChart(_charts[i].name), overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (i) => setState(() {
                  _picked = i ?? 0;
                  _load();
                }),
              )
            else
              Text(l.palFromChart(s.name), style: TextStyle(color: AppTheme.textMuted)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [for (final w in z.swatches) _swatch(l, w)],
            ),
            const SizedBox(height: 12),
            Text(l.palKingScale, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('palette_make_theme'),
                  icon: const Icon(Icons.palette_outlined, size: 18),
                  label: Text(l.palMakeTheme),
                  onPressed: () {
                    final t = zodiacTheme(
                      z,
                      dark: AppTheme.isDark,
                      id: 'zodiac_${s.chartId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')}',
                      name: l.palThemeName(s.name),
                      subtitle: l.palThemeSubtitle(s.name),
                    );
                    _ctrl.saveCustomTheme(t, activate: true);
                    _say(l.palThemeMade(t.name));
                  },
                ),
                OutlinedButton(
                  key: const Key('palette_use_on_charts'),
                  onPressed: () {
                    _setChartColors({
                      ..._ctrl.chartAppearance.chartColors,
                      for (final e in z.elementColors.entries)
                        e.key: ParabolaThemePalette.formatHex(e.value),
                    });
                    _say(l.palUsedOnCharts);
                  },
                  child: Text(l.palUseOnCharts),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _swatch(AppLocalizations l, PaletteSwatch w) {
    final hex = ParabolaThemePalette.formatHex(w.color);
    final label = _role(l, w);
    return Semantics(
      button: true,
      label: '$label, $hex',
      hint: l.palCopyHint,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: hex));
          if (mounted) _say(l.palCopied(hex));
        },
        child: SizedBox(
          width: 96,
          child: Column(
            children: [
              Container(
                height: 56,
                decoration: BoxDecoration(
                  color: w.color,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.border),
                ),
              ),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.text, fontSize: 12, fontWeight: FontWeight.w600)),
              Text(hex,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11, fontFamily: 'monospace')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chartColorsCard(AppLocalizations l) {
    final app = _ctrl.chartAppearance;
    final p = AppTheme.palette;
    String name(String key) => switch (key) {
          'fire' => l.palFire,
          'earth' => l.palEarth,
          'air' => l.palAir,
          'water' => l.palWater,
          _ => localizeAstroName(l, key),
        };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.palChartColours,
                style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(l.palChartColoursNote, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            for (final key in kChartColorKeys)
              ColorPickRow(
                key: Key('chart_color_$key'),
                label: name(key),
                current: p.chartColor(key),
                onPick: (c) => _setChartColors(
                    {...app.chartColors, key: ParabolaThemePalette.formatHex(c)}),
              ),
            const SizedBox(height: 8),
            Text(l.palLineWeight(app.aspectLineScale.toStringAsFixed(2)),
                style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
            Slider.adaptive(
              key: const Key('aspect_line_scale'),
              value: app.aspectLineScale,
              min: 0.5,
              max: 2.5,
              divisions: 8,
              label: '×${app.aspectLineScale.toStringAsFixed(2)}',
              onChanged: (v) =>
                  _ctrl.updateChartAppearance(app.copyWith(aspectLineScale: v)),
            ),
            if (app.chartColors.isNotEmpty || app.aspectLineScale != 1.0)
              TextButton(
                key: const Key('chart_colors_reset'),
                onPressed: () {
                  _ctrl.updateChartAppearance(
                      app.copyWith(chartColors: const {}, aspectLineScale: 1.0));
                  _say(l.palResetDone);
                },
                child: Text(l.palReset),
              ),
          ],
        ),
      ),
    );
  }
}
