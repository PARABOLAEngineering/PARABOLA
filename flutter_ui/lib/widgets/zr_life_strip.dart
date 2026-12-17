import 'package:flutter/material.dart';

import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../utils/astro_symbols.dart';

/// Whole years lived at [jd].
int ageAt(double jd, double birthJd) =>
    ((jd - birthJd) / 365.2425).floor().clamp(0, 999);

/// A whole life in one bar: every period at its true length, with now marked.
class ZrLifeStrip extends StatelessWidget {
  final List<Map<String, dynamic>> periods;
  final double birthJd;
  final double nowJd;
  final ValueChanged<int> onSelect;

  const ZrLifeStrip({
    super.key,
    required this.periods,
    required this.birthJd,
    required this.nowJd,
    required this.onSelect,
  });

  static double _jd(Map<String, dynamic> p, String key) =>
      (p[key] as num).toDouble();

  static String _year(Object? iso) =>
      '${DateTime.tryParse('$iso')?.year ?? ''}';

  @override
  Widget build(BuildContext context) {
    if (periods.isEmpty) return const SizedBox.shrink();
    final first = _jd(periods.first, 'startJd');
    final last = _jd(periods.last, 'endJd');
    final now = (nowJd - first) / (last - first);
    final yearStyle = TextStyle(color: AppTheme.textMuted, fontSize: 11);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 56,
            child: Material(
              color: AppTheme.surface,
              child: Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < periods.length; i++)
                        _segment(context, i),
                    ],
                  ),
                  if (now >= 0 && now < 1)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: AlignmentDirectional(now * 2 - 1, 0),
                          child: Container(
                            key: const Key('zr_life_now'),
                            width: 2,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_year(periods.first['start']), style: yearStyle),
              Text(_year(periods.last['end']), style: yearStyle),
            ],
          ),
        ),
      ],
    );
  }

  Widget _segment(BuildContext context, int i) {
    final l10n = l10nOf(context);
    final p = periods[i];
    final start = _jd(p, 'startJd'), end = _jd(p, 'endJd');
    final sign = p['sign'] as String? ?? '';
    final signIndex = kSignNames.indexOf(sign).clamp(0, 11);
    final active = nowJd >= start && nowJd < end;
    void select() => onSelect(i);
    return Expanded(
      flex: (end - start).round().clamp(1, 1 << 30),
      child: Semantics(
        button: true,
        excludeSemantics: true,
        onTap: select,
        label: [
          localizeAstroName(l10n, sign),
          l10n.toolZrAge(ageAt(start, birthJd), ageAt(end, birthJd)),
          '${_year(p['start'])}–${_year(p['end'])}',
          if (active) l10n.toolZrActive,
        ].join(', '),
        child: InkWell(
          key: Key('zr_life_segment_$i'),
          onTap: select,
          child: Ink(
            decoration: BoxDecoration(
              color: AppTheme.zodiacColors[signIndex % AppTheme.zodiacColors.length]
                  .withValues(alpha: active ? 0.5 : 0.22),
              border: active
                  ? Border.all(color: AppTheme.text, width: 2)
                  : BorderDirectional(
                      end: BorderSide(color: AppTheme.background)),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  kSignGlyphs[signIndex],
                  style: TextStyle(
                    fontFamily: 'AstroSymbols',
                    fontSize: 18,
                    color: AppTheme.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
