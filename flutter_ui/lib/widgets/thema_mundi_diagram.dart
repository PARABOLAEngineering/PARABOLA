import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../screens/chart_wheel_painter.dart' show kAspectGlyphs;
import '../theme.dart';
import '../utils/astro_symbols.dart';

/// Ruler of each sign, Aries first. Cancer to Capricorn are the planets of the
/// Thema Mundi; the other five signs are the planets' second homes.
const List<String> kThemaMundiRulers = [
  'Mars', 'Venus', 'Mercury', 'Moon', 'Sun', 'Mercury', //
  'Venus', 'Mars', 'Jupiter', 'Saturn', 'Saturn', 'Jupiter',
];

bool isThemaMundiPlacement(int sign) => sign >= 3 && sign <= 9;

/// (light's sign, planet's sign, aspect) — what gives each aspect its nature.
const List<(int, int, String)> kThemaMundiAspects = [
  (4, 6, 'Sextile'),
  (4, 7, 'Square'),
  (4, 8, 'Trine'),
  (3, 9, 'Opposition'),
];

/// The bundled symbol font has no ⚹, so the sextile uses its six-armed asterisk.
String _aspectGlyph(String aspect) =>
    aspect == 'Sextile' ? '✱' : kAspectGlyphs[aspect]!;

/// The birth chart of the world, drawn for the knowledgebase article.
class ThemaMundiDiagram extends StatelessWidget {
  const ThemaMundiDiagram({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    String name(String en) => localizeAstroName(l10n, en);
    final label = [
      '${name('Ascendant')}: ${name('Cancer')}',
      for (var s = 3; s <= 9; s++)
        '${name(kThemaMundiRulers[s])}: ${name(kSignNames[s])}',
      for (final (a, b, aspect) in kThemaMundiAspects)
        '${name(kThemaMundiRulers[a])} – ${name(kThemaMundiRulers[b])}: ${name(aspect)}',
    ].join('. ');
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(
        child: Column(children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AspectRatio(
                aspectRatio: 1,
                child: CustomPaint(
                  painter: _ThemaMundiPainter(
                    text: AppTheme.text,
                    muted: AppTheme.textMuted,
                    border: AppTheme.border,
                    surface: AppTheme.surface,
                    signs: AppTheme.zodiacColors,
                    aspects: {
                      for (final (_, _, k) in kThemaMundiAspects) k: AppTheme.aspectColor(k),
                    },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final (a, b, aspect) in kThemaMundiAspects)
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: [
                        bodyGlyph(kThemaMundiRulers[a]),
                        _aspectGlyph(aspect),
                        bodyGlyph(kThemaMundiRulers[b]),
                        '',
                      ].join(' '),
                      style: TextStyle(
                        fontFamily: 'AstroSymbols',
                        color: AppTheme.aspectColor(aspect),
                      ),
                    ),
                    TextSpan(text: name(aspect)),
                  ]),
                  style: TextStyle(color: AppTheme.text, fontSize: 12),
                ),
            ],
          ),
        ]),
      ),
    );
  }
}

class _ThemaMundiPainter extends CustomPainter {
  _ThemaMundiPainter({
    required this.text,
    required this.muted,
    required this.border,
    required this.surface,
    required this.signs,
    required this.aspects,
  });

  final Color text, muted, border, surface;
  final List<Color> signs;
  final Map<String, Color> aspects;

  /// Middle of [sign]: 15° Cancer on the left, signs running counterclockwise.
  static double _angle(int sign) => math.pi - (sign - 3) * math.pi / 6;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 * 0.87;
    Offset at(double angle, double radius) =>
        c + Offset(math.cos(angle), math.sin(angle)) * radius;
    final line = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (var s = 0; s < 12; s++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * 0.9),
        _angle(s) - math.pi / 12,
        math.pi / 6,
        false,
        Paint()
          ..color = signs[s % signs.length].withValues(alpha: 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.2,
      );
    }
    for (final radius in [r, r * 0.8, r * 0.5]) {
      canvas.drawCircle(c, radius, line);
    }
    for (var s = 0; s < 12; s++) {
      final edge = _angle(s) - math.pi / 12;
      canvas.drawLine(at(edge, r * 0.5), at(edge, r), line);
    }

    for (final (a, b, aspect) in kThemaMundiAspects) {
      final from = at(_angle(a), r * 0.5), to = at(_angle(b), r * 0.5);
      final color = aspects[aspect]!;
      canvas.drawLine(
        from,
        to,
        Paint()
          ..color = color
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
      // Named on the line, so colour is never the only cue.
      final mid = Offset.lerp(from, to, 0.5)!;
      canvas.drawCircle(mid, r * 0.06, Paint()..color = surface);
      _glyph(canvas, _aspectGlyph(aspect), mid, r * 0.09, color);
    }

    for (var s = 0; s < 12; s++) {
      final placed = isThemaMundiPlacement(s);
      _glyph(canvas, kSignGlyphs[s], at(_angle(s), r * 0.9), r * 0.13, signs[s % signs.length]);
      _glyph(canvas, bodyGlyph(kThemaMundiRulers[s]), at(_angle(s), r * 0.65),
          r * (placed ? 0.17 : 0.11), placed ? text : muted);
    }
    for (final (label, sign) in const [('AC', 3), ('IC', 6), ('DC', 9), ('MC', 0)]) {
      _glyph(canvas, label, at(_angle(sign), r * 1.08), r * 0.065, text, astro: false);
    }
  }

  void _glyph(Canvas canvas, String s, Offset center, double size, Color color,
      {bool astro = true}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: astro ? 'AstroSymbols' : null,
          fontSize: size,
          fontWeight: astro ? null : FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_ThemaMundiPainter old) =>
      old.text != text || old.border != border || old.surface != surface || old.muted != muted;
}
