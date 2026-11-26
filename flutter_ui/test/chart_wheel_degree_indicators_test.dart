import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  group('Chart Wheel Degree Indicators & Inner Degree Scale', () {
    test('decomposeZodiacLon decomposes angles and handles arcminute rollover cleanly', () {
      final aries0 = decomposeZodiacLon(0.0);
      expect(aries0.signIndex, 0);
      expect(aries0.deg, 0);
      expect(aries0.min, 0);

      final taurusMid = decomposeZodiacLon(45.5);
      expect(taurusMid.signIndex, 1);
      expect(taurusMid.deg, 15);
      expect(taurusMid.min, 30);

      final scorpioEarly = decomposeZodiacLon(210.25);
      expect(scorpioEarly.signIndex, 7);
      expect(scorpioEarly.deg, 0);
      expect(scorpioEarly.min, 15);

      // 29°59.94' rounds cleanly to 0°00' of the next sign (never 29°60')
      final rolloverTaurus = decomposeZodiacLon(29.999);
      expect(rolloverTaurus.signIndex, 1);
      expect(rolloverTaurus.deg, 0);
      expect(rolloverTaurus.min, 0);

      final rolloverAries = decomposeZodiacLon(359.999);
      expect(rolloverAries.signIndex, 0);
      expect(rolloverAries.deg, 0);
      expect(rolloverAries.min, 0);

      // Negative & multi-turn normalization
      final neg = decomposeZodiacLon(-0.5);
      expect(neg.signIndex, 11);
      expect(neg.deg, 29);
      expect(neg.min, 30);

      final wrapped = decomposeZodiacLon(720.5);
      expect(wrapped.signIndex, 0);
      expect(wrapped.deg, 0);
      expect(wrapped.min, 30);
    });

    test('formatChartDegreeLabel formats minute and sign-glyph modes cleanly', () {
      expect(formatChartDegreeLabel(45.5), "15°30'");
      expect(formatChartDegreeLabel(45.0834), "15°05'");
      expect(formatChartDegreeLabel(45.5, includeMinutes: false), '15°');
      expect(
        formatChartDegreeLabel(30.0, includeMinutes: true, includeSignGlyph: true),
        "0°♉00'",
      );
      expect(
        formatChartDegreeLabel(29.999, includeMinutes: true, includeSignGlyph: true),
        "0°♉00'",
      );
      expect(
        formatChartDegreeLabel(0.0, includeMinutes: false, includeSignGlyph: true),
        '0°♈',
      );
    });

    test('ChartWheelGeometry.compute maintains radial monotonicity across wheel configs and sizes', () {
      for (final radius in const [60.0, 140.0, 220.0, 320.0]) {
        for (final cuspsCount in const [1, 13]) {
          for (final hasOuter in const [false, true]) {
            for (final extraRingCount in const [0, 2]) {
              for (final style in const ['standard', 'decans', 'bounds_egyptian']) {
                final g = ChartWheelGeometry.compute(
                  radius,
                  cuspsCount: cuspsCount,
                  hasOuter: hasOuter,
                  extraRingCount: extraRingCount,
                  zodiacRingStyle: style,
                );
                expect(g.aspectR, lessThanOrEqualTo(g.degreeLabelR));
                expect(g.degreeLabelR, lessThanOrEqualTo(g.glyphR));
                expect(g.glyphR, lessThanOrEqualTo(g.innerCore));
                expect(g.innerCore, lessThanOrEqualTo(g.innerHouse));
                expect(g.innerHouse, lessThanOrEqualTo(g.outerHouse));
                expect(g.outerHouse, lessThanOrEqualTo(g.innerZodiac));
                expect(g.innerZodiac, lessThan(g.outerZodiac));
                if (hasOuter) {
                  expect(g.outerZodiac, lessThan(g.outerPlanetR));
                }
                expect(g.extraRingRadii.length, extraRingCount);
                for (final r in g.extraRingRadii) {
                  expect(r, greaterThan(g.outerZodiac));
                }
              }
            }
          }
        }
      }
    });

    test('Decans and Bounds ring styles widen the zodiac band and scale ruler glyphs for readability', () {
      for (final radius in const [160.0, 260.0]) {
        for (final hasOuter in const [false, true]) {
          final stdG = ChartWheelGeometry.compute(
            radius,
            cuspsCount: 13,
            hasOuter: hasOuter,
            zodiacRingStyle: 'standard',
          );
          final decanG = ChartWheelGeometry.compute(
            radius,
            cuspsCount: 13,
            hasOuter: hasOuter,
            zodiacRingStyle: 'decans',
          );
          final boundsG = ChartWheelGeometry.compute(
            radius,
            cuspsCount: 13,
            hasOuter: hasOuter,
            zodiacRingStyle: 'bounds_egyptian',
          );

          final stdBand = stdG.outerZodiac - stdG.innerZodiac;
          final decanBand = decanG.outerZodiac - decanG.innerZodiac;
          final boundsBand = boundsG.outerZodiac - boundsG.innerZodiac;

          expect(decanBand, greaterThan(stdBand));
          expect(boundsBand, greaterThan(stdBand));

          final decanFont = ChartWheelPainter.decanRulerFontSizeForBand(decanBand);
          expect(decanFont, inInclusiveRange(8.5, 13.0));
          if (radius >= 260.0) {
            expect(decanFont, greaterThanOrEqualTo(10.5));
          }
        }
      }
    });

    List<Map<String, dynamic>> samplePlanets() => const [
          {'id': 0, 'name': 'Sun', 'lon': 12.45, 'speedLon': 0.98},
          {'id': 1, 'name': 'Moon', 'lon': 14.20, 'speedLon': 13.1},
          {'id': 2, 'name': 'Mercury', 'lon': 15.85, 'speedLon': 1.4},
          {'id': 3, 'name': 'Venus', 'lon': 17.10, 'speedLon': 1.1},
          {'id': 4, 'name': 'Mars', 'lon': 18.60, 'speedLon': 0.65},
          {'id': 5, 'name': 'Jupiter', 'lon': 124.30, 'speedLon': -0.08},
          {'id': 6, 'name': 'Saturn', 'lon': 332.90, 'speedLon': 0.04},
        ];

    List<double> sampleCusps() => const [
          0.0,
          15.25,
          45.25,
          75.25,
          105.25,
          135.25,
          165.25,
          195.25,
          225.25,
          255.25,
          285.25,
          315.25,
          345.25,
        ];

    testWidgets('ChartWheelPainter paints single, biwheel, compound, houseless, and thumbnail wheels cleanly', (tester) async {
      final planets = samplePlanets();
      final cusps = sampleCusps();

      final configs = <Widget>[
        // Located single-wheel with inner glyph labels & crowded stellium
        SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              lots: const [
                {'name': 'Lot of Fortune', 'glyph': '⊗', 'lon': 77.5},
              ],
              aspects: const [
                {'bodyA': 'Sun', 'bodyB': 'Saturn', 'type': 'Square', 'orb': 0.45},
              ],
              drawInnerPlanetGlyphs: true,
              showDegreeIndicators: true,
              selectedPlanetIndex: 0,
            ),
          ),
        ),
        // Located single-wheel without inner planet glyphs (ChartViewScreen default)
        SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              drawInnerPlanetGlyphs: false,
              showDegreeIndicators: true,
            ),
          ),
        ),
        // Biwheel with outer planets & degree indicators ON/OFF
        SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              outerPlanets: const [
                {'id': 0, 'name': 'Sun', 'lon': 210.75, 'speedLon': 1.0},
                {'id': 6, 'name': 'Saturn', 'lon': 12.10, 'speedLon': -0.02},
              ],
              crossAspects: const [
                {'bodyA': 'Saturn', 'bodyB': 'Sun', 'type': 'Conjunction', 'orb': 0.35},
              ],
              showDegreeIndicators: true,
            ),
          ),
        ),
        SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              outerPlanets: const [
                {'id': 0, 'name': 'Sun', 'lon': 210.75, 'speedLon': 1.0},
              ],
              showDegreeIndicators: false,
            ),
          ),
        ),
        // Compound multi-ring wheel
        SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              extraRings: const [
                ChartWheelRing(
                  label: 'Transit',
                  color: Colors.amber,
                  planets: [
                    {'id': 5, 'name': 'Jupiter', 'lon': 88.4, 'speedLon': 0.12},
                  ],
                ),
              ],
              showDegreeIndicators: true,
            ),
          ),
        ),
        // Houseless chart
        SizedBox(
          width: 280,
          height: 280,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              const [0.0],
              showDegreeIndicators: true,
            ),
          ),
        ),
        // Compact 92x92 thumbnail (triggers 5° inner degree ruler cadence)
        SizedBox(
          width: 92,
          height: 92,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              drawInnerPlanetGlyphs: true,
              showDegreeIndicators: true,
            ),
          ),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: configs),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'ChartViewScreen renders wheel with on-chart degree indicators cleanly at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: const RouteSettings(
                  name: '/chart_view',
                  arguments: {
                    'id': 'degree_indicator_test_case',
                    'name': 'Degree Ruler Natal',
                    'chartType': 'natal',
                    'location': 'London, UK',
                    'hasLocation': true,
                    'hasHouses': true,
                    'hsys': 'W',
                    'chartData': {
                      'jdUt': 2449884.0,
                      'lat': 51.5074,
                      'lon': -0.1278,
                      'hsys': 'W',
                    },
                  },
                ),
                builder: (_) => ChartViewScreen(key: UniqueKey()),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          expect(find.byType(CustomPaint), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
