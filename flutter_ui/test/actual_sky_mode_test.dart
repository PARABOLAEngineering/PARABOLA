import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/planetarium/actual_sky_band.dart';
import 'package:flutter_ui/planetarium/actual_sky_frame.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

ActualSkyFrame _fixture() {
  final raw = jsonDecode(File('test/fixtures/actual_sky_frame.json').readAsStringSync())
      as Map<String, dynamic>;
  // Generated from the core for 2025-12-05 (Sun in Ophiuchus), band 20°.
  return ActualSkyFrame.fromWire(raw);
}

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 600, height: 300, child: child)),
      ),
    );

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  group('ActualSkyFrame', () {
    test('parses the fixture', () {
      final f = _fixture();
      expect(f.bodies.map((b) => b.name), contains('Mars'));
      final mars = f.bodies.firstWhere((b) => b.name == 'Mars');
      expect(mars.constellation.name, 'Ophiuchus');
      expect(mars.nearBoundary, isFalse);
      expect(mars.spokenSummary, 'Mars in Ophiuchus, 4.4 degrees from the Sagittarius boundary');
      expect(f.bandDeg, 20.0);
      expect(f.boundaries, isNotEmpty);
      expect(f.boundaries.every((b) => b.points.length >= 2), isTrue);
      expect(f.figures.first.segments, isNotEmpty);
      final close = ActualSkyBody.fromWire({
        'name': 'Moon',
        'constellation': {'abbr': 'Sco', 'name': 'Scorpius'},
        'boundaryDistDeg': 0.2,
        'nearestNeighbour': {'abbr': 'Oph', 'name': 'Ophiuchus'},
      });
      expect(close.nearBoundary, isTrue);
    });
  });

  group('ActualSkyBand', () {
    testWidgets('renders and labels every body for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(ActualSkyBand(frame: _fixture())));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Painter nodes have no widget of their own, so search the semantics tree.
      expect(find.semantics.byLabel(RegExp(r'^Actual sky, from \d+ to \d+ degrees along the ecliptic')), findsOne);
      expect(find.semantics.byLabel('Sun in Ophiuchus, 2.5 degrees from the Scorpius boundary'),
          findsOne);
      // Jupiter is half the sky away from the Sun: still reachable, marked off-screen.
      expect(find.semantics.byLabel(RegExp(r'^Jupiter in Gemini.*off to the (left|right)$')),
          findsOne);
      expect(find.semantics.byLabel('Ophiuchus, constellation, holds Sun and Mars'), findsOne);
      handle.dispose();
    });

    testWidgets('tapping a body shows its tooltip', (tester) async {
      await tester.pumpWidget(_host(ActualSkyBand(frame: _fixture())));
      // Centred on the Sun at lon 252.1, lat 0.
      await tester.tapAt(tester.getCenter(find.byType(ActualSkyBand)));
      await tester.pump();
      expect(find.text('Sun in Ophiuchus'), findsOneWidget);
      expect(find.text('2.5° from the Scorpius boundary'), findsOneWidget);
      expect(find.textContaining('RA 16h 47m'), findsOneWidget);
    });

    testWidgets('Tab steps between bodies; Escape closes the tooltip', (tester) async {
      await tester.pumpWidget(_host(ActualSkyBand(frame: _fixture())));
      await tester.tapAt(tester.getTopLeft(find.byType(ActualSkyBand)) + const Offset(8, 8)); // focus, empty sky
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(find.text('Mars in Ophiuchus'), findsOneWidget);
      expect(find.text('4.4° from the Sagittarius boundary'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Mars in Ophiuchus'), findsNothing);
      // Pan and zoom keys keep working.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('fixed stars on the strip', () {
    ActualSkyFrame wholeSky() => ActualSkyFrame.fromWire(ParabolaBridge()
        .getActualSkyFrame(jdUt: 2461014.5, lat: 51.5, lon: 0, topocentric: true, bandDeg: 90)!);

    testWidgets('a named star is read out, opens its article and reaches past the ecliptic',
        (tester) async {
      final handle = tester.ensureSemantics();
      final f = wholeSky();
      expect(f.topocentric, isTrue);
      // Sirius, Vega and Canopus are far from the ecliptic and still on the map.
      for (final id in ['alf_cma', 'alf_lyr', 'alf_car']) {
        expect(f.stars.where((s) => s.key == id && s.catalogue), hasLength(1), reason: id);
      }
      String? opened;
      await tester.pumpWidget(_host(ActualSkyBand(frame: f, onOpenStar: (id) => opened = id)));
      // Antares stands beside the Sun in early December.
      final antares = find.semantics.byLabel(RegExp(r'^Antares, fixed star in Scorpius, magnitude'));
      expect(antares, findsOne);
      tester.semantics.tap(antares);
      await tester.pumpAndSettle();
      expect(find.text('Antares in Scorpius'), findsOneWidget);
      await tester.tap(find.text('Read about Antares'));
      expect(opened, 'alf_sco');
      // Looking north brings stars into view that the ecliptic strip never held.
      final vega = find.semantics.byLabel(RegExp(r'^Vega,'));
      expect(vega, findsNothing);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const Key('sky_look_north')));
        await tester.pump();
      }
      await tester.tapAt(tester.getTopLeft(find.byType(ActualSkyBand)) + const Offset(4, 4));
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
      }
      expect(vega, findsOne);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    test('a bodies-only frame keeps the stars it is given', () {
      final f = wholeSky();
      final next = ActualSkyFrame.fromWire(
          ParabolaBridge().getActualSkyFrame(jdUt: 2461015.5, bandDeg: 90, bodiesOnly: true)!,
          backdrop: f);
      expect(next.stars, same(f.stars));
      expect(next.bodies.first.lon, isNot(f.bodies.first.lon));
    });
  });

  group('Experiment unlock card', () {
    testWidgets('Human Design article gets its own lens switch; others get nothing',
        (tester) async {
      await tester.pumpWidget(_host(const Column(children: [
        ExperimentUnlockCard(slug: 'kb://traditions/human-design'),
        ExperimentUnlockCard(slug: 'kb://planets/mars'),
      ])));
      expect(find.byType(FilledButton), findsOneWidget);
      await tester.tap(find.text('Turn on the Human Design lens'));
      await tester.pump();
      expect(AppThemeController.instance.isExperimentUnlocked('human_design'), isTrue);
      expect(find.text('Turn off the Human Design lens'), findsOneWidget);
    });
  });

  Future<void> openChart(WidgetTester tester, Map<String, dynamic> extra) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      onGenerateRoute: buildParabolaRoute,
      home: ChartViewScreen(initialArgs: {
        'label': 'Sky Test',
        'type': 'natal',
        'hasLocation': true,
        'hasHouses': true,
        'hsys': 'P',
        'chartData': {'jdUt': 2451545.0, 'lat': 51.5, 'lon': -0.12, 'hsys': 'P'},
        ...extra,
      }),
    ));
    for (var i = 0; i < 40; i++) {
      if (find.byKey(const Key('chart_style_switcher')).evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('chart_style_switcher')), findsOneWidget);
  }

  testWidgets('any chart can show the sky, with nothing to unlock first', (tester) async {
    await openChart(tester, const {});
    final sky = find.byKey(const Key('chart_style_actual_sky'));
    await tester.ensureVisible(sky);
    await tester.tap(sky);
    await tester.pump();
    expect(find.byKey(const Key('chart_actual_sky_view')), findsOneWidget);
    final band = tester.widget<ActualSkyBand>(find.byType(ActualSkyBand));
    expect(band.frame.topocentric, isTrue, reason: 'seen from the birthplace');
    expect(band.frame.stars.where((s) => s.catalogue), isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chart saved in the actual sky opens in it, and a chart without a time does too',
      (tester) async {
    await openChart(tester, const {'zodiacMode': 'actual_sky'});
    expect(find.byType(ActualSkyBand), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await openChart(tester, const {
      'zodiacMode': 'actual_sky',
      'timeType': 'UNKNOWN',
      'year': 2000,
      'month': 1,
      'day': 1,
    });
    expect(find.byType(ActualSkyBand), findsOneWidget);
    // The untimed chart's own analysis is in constellations too, not only its picture.
    final bodies = ParabolaBridge().getSparseChart(const {
      'year': 2000, 'month': 1, 'day': 1, 'timeType': 'UNKNOWN', 'zodiacMode': 'actual_sky',
    });
    expect(bodies!['framework'], 'actual_sky');
    expect(((bodies['planets'] as List).first as Map)['constellation']['name'], 'Sagittarius');
    expect(tester.takeException(), isNull);
  });

  ChartWheelPainter? wheel(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((c) => c.painter)
      .whereType<ChartWheelPainter>()
      .firstOrNull;

  testWidgets('a chart of the actual sky can be a wheel, ringed with the constellations', (tester) async {
    await openChart(tester, const {'zodiacMode': 'actual_sky'});
    expect(wheel(tester), isNull, reason: 'the strip is still the first view');
    // Squares are made of twelve equal signs.
    expect(find.byKey(const Key('chart_style_vedic_north')), findsNothing);
    final pill = find.byKey(const Key('chart_style_western_wheel'));
    await tester.ensureVisible(pill);
    await tester.tap(pill);
    await tester.pump();
    for (var i = 0; i < 60 && wheel(tester)!.cusps.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    final w = wheel(tester)!;
    expect(w.constellations, hasLength(13));
    expect(w.constellations!.map((c) => c.abbr), contains('Oph'));
    expect(w.zodiacRingStyle, 'standard');
    expect(w.showNakshatras, isFalse);
    expect(w.cusps, hasLength(13), reason: 'houses are places in the sky and stay');
    expect(w.aspects, isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second chart around it opens as a wheel', (tester) async {
    await openChart(tester, const {
      'zodiacMode': 'actual_sky',
      'biwheelOuterChart': {
        'label': 'Transits',
        'chartData': {'jdUt': 2460000.5, 'lat': 51.5, 'lon': -0.12, 'hsys': 'P'},
      },
    });
    expect(wheel(tester)?.constellations, hasLength(13));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a harmonic of the sky has no wheel: its degrees are not places', (tester) async {
    final c = AppThemeController.instance;
    c.updateDefaultChartSettings(c.defaultChartSettings.copyWith(zodiacMode: 'actual_sky', harmonicNumber: 5), persistToRust: false);
    await openChart(tester, const {});
    expect(find.byKey(const Key('chart_style_western_wheel')), findsNothing);
    expect(find.byType(ActualSkyBand), findsOneWidget);
  });

  test('ring taps name the constellation, and degrees run 0-360', () {
    final ring = constellationRing(2451545.0)!;
    expect(ring.fold(0.0, (s, c) => s + c.width), closeTo(360, 1e-6));
    expect(ring.singleWhere((c) => c.holds(250)).name, 'Ophiuchus');
    expect(ring.singleWhere((c) => c.holds(0)).name, 'Pisces');
    expect(formatChartDegreeLabel(252.1, absolute: true, precision: 'deg_sign_min'), "252°06'");
    expect(formatChartDegreeLabel(359.9999, absolute: true), "0°00'");
    // 0 Aries at nine o'clock, running anticlockwise: 250 degrees is up and to the right.
    ChartWheelRingHit? at(double lon) {
      final g = ChartWheelGeometry.compute(200, cuspsCount: 13, hasOuter: false, showNakshatras: false);
      final r = (g.innerZodiac + g.outerZodiac) / 2;
      final a = wheelLonToRad(lon, anchorLon: 0, baseScreenDeg: 180, clockwise: false);
      return hitTestChartWheelRing(
        localPos: Offset(200 + r * math.cos(a), 200 + r * math.sin(a)),
        wheelSize: 400, cuspsCount: 13, hasOuter: false, anchorLon: 0, baseScreenDeg: 180,
        clockwise: false, zodiacRingStyle: 'standard', showNakshatras: false, constellations: ring,
      );
    }
    expect(at(250)?.constellation?.name, 'Ophiuchus');
    expect(at(243)?.constellation?.name, 'Scorpius');
  });
}
