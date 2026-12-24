import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/chart_colors_screen.dart';
import 'package:flutter_ui/services/zodiac_palette.dart';
import 'package:flutter_ui/theme.dart';

double _hue(Color c) => HSLColor.fromColor(c).hue;

void main() {
  // Sun 15° Leo, Moon 2° Pisces, Venus Cancer, Mars Aries, Mercury Leo,
  // Jupiter Sagittarius, Saturn Virgo; Ascendant 20° Scorpio.
  const lon = {
    'Sun': 135.0, 'Moon': 332.0, 'Venus': 100.0, 'Mars': 10.0,
    'Mercury': 140.0, 'Jupiter': 250.0, 'Saturn': 160.0,
  };

  test('swatches follow the King Scale, Rising first', () {
    final z = zodiacPaletteFor(lon, 230.0);
    expect(z.swatches.map((s) => s.role), ['rising', 'sun', 'moon', 'venus', 'mars']);
    expect(z.swatches.map((s) => s.sign), [7, 4, 11, 3, 0]);
    expect(_hue(z.lead.color), closeTo(kKingScaleSignHues[7], 1));
    expect(_hue(z.of('moon')!.color), closeTo(kKingScaleSignHues[11], 1));
    // fire: Sun, Mercury, Mars, Jupiter; earth: Saturn; water: Moon, Venus, Asc.
    expect(z.elementCounts, [4, 1, 0, 3]);
    expect(z.dominantElement, 0);
  });

  test('without a birth time the Sun leads', () {
    final z = zodiacPaletteFor(lon, null);
    expect(z.lead.role, 'sun');
    expect(z.elementCounts, [4, 1, 0, 2]);
  });

  test('two bodies in one sign still give two colours', () {
    final z = zodiacPaletteFor({'Sun': 10.0, 'Mars': 20.0}, null);
    expect(z.of('sun')!.color, isNot(z.of('mars')!.color));
  });

  for (final dark in [true, false]) {
    test('generated ${dark ? 'dark' : 'light'} theme keeps AA contrast', () {
      final t = zodiacTheme(zodiacPaletteFor(lon, 230.0),
          dark: dark, id: 'zodiac_x', name: 'X', subtitle: 'x');
      double cr(Color a, Color b) => ThemeContrastSummary.contrastRatio(a, b);
      expect(t.isDark, dark);
      expect(t.isBuiltin, isFalse);
      for (final bg in [t.background, t.surface]) {
        expect(cr(t.text, bg), greaterThanOrEqualTo(7.0));
        expect(cr(t.textMuted, bg), greaterThanOrEqualTo(4.5));
        for (final c in [t.primary, t.secondary, t.gold, t.fireElement, t.earthElement, t.airElement, t.waterElement]) {
          expect(cr(c, bg), greaterThanOrEqualTo(3.0));
        }
      }
      // The surfaces carry the Rising sign's hue.
      expect(_hue(t.background), closeTo(kKingScaleSignHues[7], 8)); // near white, 8-bit colour blurs the hue
      // The saved form reads back the same.
      expect(ParabolaThemePalette.fromWire(t.toWire()).primary, t.primary);
    });
  }

  test('chart colours sit over the theme and survive the wire', () {
    final base = kCupertinoMidnightPalette;
    final p = base.withChartColors({'fire': '#123456', 'trine': '#ABCDEF'});
    expect(p.fireElement, const Color(0xFF123456));
    expect(p.aspectColor('Trine'), const Color(0xFFABCDEF));
    expect(p.waterElement, base.waterElement);
    final a = const ChartAppearanceConfig(
        chartColors: {'fire': '#123456', 'halo': '#000000'}, aspectLineScale: 1.5);
    final back = ChartAppearanceConfig.fromWire(a.toWire());
    expect(back.chartColors, {'fire': '#123456'});
    expect(back.aspectLineScale, 1.5);
    expect(ChartAppearanceConfig.fromWire(const {}).aspectLineScale, 1.0);
  });

  testWidgets('screen without charts: wheel colours, line weight and reset', (tester) async {
    final ctrl = AppThemeController.instance;
    addTearDown(() => ctrl.updateChartAppearance(const ChartAppearanceConfig(), persistToRust: false));
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ChartColorsScreen(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Add a birth chart and its colours appear here.'), findsOneWidget);
    expect(find.byKey(const Key('chart_color_fire')), findsOneWidget);
    expect(find.byKey(const Key('chart_colors_reset')), findsNothing);

    ctrl.updateChartAppearance(
        ctrl.chartAppearance.copyWith(chartColors: {'water': '#00FF00'}, aspectLineScale: 2.0),
        persistToRust: false);
    await tester.pumpAndSettle();
    expect(AppTheme.palette.waterElement, const Color(0xFF00FF00));
    expect(find.text('Aspect line weight: ×2.00'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('chart_colors_reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chart_colors_reset')));
    await tester.pumpAndSettle();
    expect(ctrl.chartAppearance.chartColors, isEmpty);
    expect(AppTheme.palette.waterElement, ctrl.activeTheme.waterElement);
  });
}
