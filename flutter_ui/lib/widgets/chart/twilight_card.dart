import 'package:flutter/material.dart';

import '../../ffi_bridge.dart';
import '../../l10n/astro_names.dart';
import '../../l10n/locale_format.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';

/// Shown for charts cast in twilight, when the Sun is close enough to the horizon
/// that day and night sect are both defensible: the facts, and the lots both ways.
class TwilightCard extends StatelessWidget {
  final Map<String, dynamic> report;
  const TwilightCard({super.key, required this.report});

  /// The report for a chart, or null when the chart is plainly day or night.
  static Map<String, dynamic>? reportFor(double jdUt, double lat, double lon) {
    if (!ParabolaBridge.isAvailable) return null;
    final r = ParabolaBridge().getTwilightReport(jdUt: jdUt, lat: lat, lon: lon);
    if (r == null) return null;
    final twilight = r['sectAmbiguous'] == true || ['civil', 'nautical', 'astronomical'].contains(r['phase']);
    return twilight ? r : null;
  }

  static String _utc(Object? jd) {
    if (jd is! num) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(((jd - 2440587.5) * 86400000).round(), isUtc: true);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)} UTC';
  }

  static String _deg(num lon) {
    const signs = ['Ari', 'Tau', 'Gem', 'Can', 'Leo', 'Vir', 'Lib', 'Sco', 'Sag', 'Cap', 'Aqu', 'Pis'];
    final l = lon % 360;
    return '${(l % 30).floor()}° ${signs[l ~/ 30]} ${((l % 1) * 60).floor().toString().padLeft(2, '0')}′';
  }

  /// "Twilight chart: the Sun is 2.3° below the horizon, 14 minutes after sunset …"
  static String summary(Map<String, dynamic> r, [AppLocalizations? l]) {
    l ??= lookupAppLocalizations(const Locale('en'));
    final alt = (r['sunAltitudeDeg'] as num).toDouble();
    final min = (r['minutesToHorizon'] as num).toDouble();
    final rising = r['rising'] == true;
    final n = min.abs().round();
    final when = min.abs() < 1
        ? (rising ? l.chartTwilightAtSunrise : l.chartTwilightAtSunset)
        : switch ((rising, min < 0)) {
            (true, true) => l.chartTwilightBeforeSunrise(n),
            (true, false) => l.chartTwilightAfterSunrise(n),
            (false, true) => l.chartTwilightBeforeSunset(n),
            (false, false) => l.chartTwilightAfterSunset(n),
          };
    final phase = switch (r['phase']) {
      'civil' => l.chartTwilightPhaseCivil,
      'nautical' => l.chartTwilightPhaseNautical,
      'astronomical' => l.chartTwilightPhaseAstronomical,
      final p => '$p',
    };
    final deg = formatDecimal(alt.abs(), 1);
    final sun = alt >= 0
        ? l.chartTwilightSunAbove(deg, when, phase)
        : l.chartTwilightSunBelow(deg, when, phase);
    final sect = r['sectByAltitude'] == 'night' ? l.chartTwilightByAltitudeNight : l.chartTwilightByAltitudeDay;
    return '$sun $sect${r['sectAmbiguous'] == true ? l.chartTwilightAmbiguousTail : '.'}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final day = {for (final l in (report['dayLots'] as List? ?? const [])) '${l[0]}': (l[1] as num)};
    final night = {for (final l in (report['nightLots'] as List? ?? const [])) '${l[0]}': (l[1] as num)};
    final names = [for (final n in day.keys) if (night.containsKey(n)) n];
    final style = TextStyle(color: AppTheme.text, fontSize: 12.5);
    final muted = TextStyle(color: AppTheme.textMuted, fontSize: 11.5);
    return Container(
      key: const Key('twilight_card'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(l10n.chartTwilightTitle,
                style: TextStyle(color: AppTheme.primaryText, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          ),
          const SizedBox(height: 6),
          SelectableText(summary(report, l10n), style: style),
          const SizedBox(height: 6),
          SelectableText(
            [
              l10n.chartTwilightSunriseSunset(_utc(report['sunriseJd']), _utc(report['sunsetJd'])),
              for (final (label, key) in [(l10n.chartTwilightDawn, 'dawn'), (l10n.chartTwilightDusk, 'dusk')])
                '$label: ${[for (final e in (report[key] as List? ?? const [])) '${e[0]} ${_utc(e[1])}'].join(' · ')}',
            ].join('\n'),
            style: muted,
          ),
          if (names.isNotEmpty) ...[
            const SizedBox(height: 8),
            Table(
              columnWidths: const {0: FlexColumnWidth(1.4), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
              children: [
                TableRow(children: [
                  Text(l10n.chartTwilightLot, style: muted),
                  Text(l10n.chartTwilightAsDayChart, style: muted),
                  Text(l10n.chartTwilightAsNightChart, style: muted),
                ]),
                for (final n in names)
                  TableRow(children: [
                    SelectableText(localizeAstroName(l10n, n), style: style),
                    SelectableText(_deg(day[n]!), style: style),
                    SelectableText(_deg(night[n]!), style: style),
                  ]),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
