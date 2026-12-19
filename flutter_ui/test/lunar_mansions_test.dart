import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/data/zodiac_kb_catalog.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  test('both systems place a longitude, in the chart\'s own zodiac', () {
    const jd = 2451545.0;
    final equal = mansionStarts('equal', jdUt: jd)!;
    expect(mansionIndexFor(0, equal), 0);
    expect(mansionIndexFor(359.9, equal), 27);
    // The stars' mansions begin at Sheratan (34° in 2000), so 20° Aries is still the 28th or 27th.
    final stars = mansionStarts('stars', jdUt: jd)!;
    expect(mansionIndexFor(stars[0] + 0.01, stars), 0);
    expect(mansionIndexFor(stars[27] + 0.01, stars), 27);
    expect(mansionIndexFor(stars[0] - 0.01, stars), 27);
    // A sidereal chart shifts the starts with its ayanamsa, never the mansion of a star.
    final sid = mansionStarts('stars', jdUt: jd, ayanamsaDeg: 24)!;
    expect(mansionIndexFor(stars[10] + 1 - 24, sid), 10);
    expect(mansionStarts('off', jdUt: jd), isNull);
  });

  test('a tap on the ring finds its mansion and leaves the nakshatra ring alone', () {
    const wheel = 600.0, radius = 300.0;
    final starts = mansionStarts('equal', jdUt: 2451545.0)!;
    final geom = ChartWheelGeometry.compute(
      radius,
      cuspsCount: 13,
      hasOuter: false,
      zodiacRingStyle: 'decans',
      showNakshatras: true,
      showMansions: true,
    );
    ChartWheelRingHit? at(double lon, double r) {
      final rad = wheelLonToRad(lon,
          anchorLon: 0.0, baseScreenDeg: 180.0, clockwise: false);
      return hitTestChartWheelRing(
        localPos: Offset(radius + r * math.cos(rad), radius + r * math.sin(rad)),
        wheelSize: wheel,
        cuspsCount: 13,
        hasOuter: false,
        anchorLon: 0.0,
        baseScreenDeg: 180.0,
        clockwise: false,
        zodiacRingStyle: 'decans',
        showNakshatras: true,
        mansionStarts: starts,
      );
    }

    final hit = at(100, (geom.innerMansion + geom.innerNakshatra) / 2);
    expect(hit?.kind, ChartWheelRingHitKind.mansion);
    expect(hit?.mansionIndex, 7);
    expect(at(100, (geom.innerNakshatra + geom.outerNakshatra) / 2)?.kind,
        ChartWheelRingHitKind.nakshatra);
  });

  testWidgets('the pill adds the ring and the Moon\'s mansion, which opens its article',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      onGenerateRoute: buildParabolaRoute,
      home: const ChartViewScreen(initialArgs: {
        'label': 'Mansion Test',
        'type': 'natal',
        'hasLocation': true,
        'hasHouses': true,
        'hsys': 'P',
        'chartData': {'jdUt': 2451545.0, 'lat': 51.5, 'lon': -0.12, 'hsys': 'P'},
      }),
    ));
    final pill = find.byKey(const Key('chart_mansions_toggle_btn'));
    for (var i = 0; i < 60 && find.textContaining('Scorpio').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    final banner = find.byKey(const Key('chart_moon_mansion_banner'));
    expect(banner, findsNothing, reason: 'off until asked for');
    await tester.ensureVisible(pill);
    await tester.tap(pill);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('chart_mansions_stars')), findsOneWidget);
    expect(banner, findsOneWidget);
    // The Moon of 1 January 2000 is at 223.3° tropical: the 18th equal mansion.
    expect(find.descendant(of: banner, matching: find.textContaining('18')), findsWidgets);
    await tester.ensureVisible(banner);
    await tester.tap(banner);
    await tester.pumpAndSettle();
    expect(find.textContaining(kMansionKbCatalog[17].name), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mansion article has its birth reading, choosing times and talisman',
      (tester) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () => showKnowledgebaseArticleSheet(c, slug: 'kb://mansions/8'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining(kMansionKbCatalog[7].name), findsWidgets);
    expect(find.textContaining('alisman'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
