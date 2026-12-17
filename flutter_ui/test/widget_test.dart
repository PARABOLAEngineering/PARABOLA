import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/widgets/case/case_document_editor.dart';

import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/services/cast_session_service.dart';
import 'package:flutter_ui/services/mdns_cast_discovery.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/services/support_service.dart';
import 'package:flutter_ui/screens/wide_stage_screen.dart';
import 'package:flutter_ui/widgets/cast_remote_sheet.dart';
import 'package:flutter_ui/widgets/support_parabola_sheet.dart';
import 'package:flutter_ui/widgets/qr_share_sheet.dart';
import 'package:flutter_ui/widgets/qr_import_sheet.dart';
import 'package:flutter_ui/data/acg_knowledge.dart';
import 'package:flutter_ui/screens/acg_globe_painter.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/acg_view_screen.dart';
import 'package:flutter_ui/screens/zr_view_screen.dart';
import 'package:flutter_ui/screens/lunations_view_screen.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/year_ephemeris_screen.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';
import 'package:flutter_ui/planetarium/planetarium_renderer.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/planetarium/vector_planetarium_renderer.dart';
import 'package:flutter_ui/icons/parabola_icons.dart';

void main() {
  group('Pure-Dart astro & date helpers', () {
    test('jdToUtcDateTime is proleptic Gregorian, like the core, before 1582', () {
      for (final d in [DateTime.utc(1500, 1, 1, 12), DateTime.utc(1066, 10, 14, 9), DateTime.utc(1582, 10, 4)]) {
        final jd = d.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
        expect(jdToUtcDateTime(jd), d, reason: '$d');
      }
    });

    test('jdToUtcDateTime and utcDateTimeToJd round-trip J2000', () {
      final dt = jdToUtcDateTime(2451545.0);
      expect(dt.year, 2000);
      expect(dt.month, 1);
      expect(dt.day, 1);
      expect(dt.hour, 12);
      expect(dt.minute, 0);
      expect(utcDateTimeToJd(dt), closeTo(2451545.0, 1e-6));
      expect(formatJdUtc(2451545.0), '2000-01-01 12:00:00 UTC');
      expect(formatLongDate(DateTime.utc(1998, 5, 12)), 'May 12, 1998');
      expect(formatClock12h(DateTime.utc(1998, 5, 12, 17, 9)), '5:09 pm');

      final parsed = parseLegacyVaultDateTimeUtc('May 12, 1998', '5:09 pm');
      expect(parsed, DateTime.utc(1998, 5, 12, 17, 9, 0));
      final parsedUnknown = parseLegacyVaultDateTimeUtc('December 1, 1979');
      expect(parsedUnknown, DateTime.utc(1979, 12, 1, 12, 0, 0));

      final parsedToml = parseSimpleVaultToml('''
name = "Aileen"
type = "natal"

[birth]
date = "May 12, 1998"
time = "5:00 am"
location_resolved = true
lat = 32.79624
lon = -85.18383
''');
      expect(parsedToml['name'], 'Aileen');
      expect((parsedToml['birth'] as Map)['date'], 'May 12, 1998');
      expect((parsedToml['birth'] as Map)['location_resolved'], isTrue);
      expect((parsedToml['birth'] as Map)['lat'], closeTo(32.79624, 1e-5));
    });

    test('lonToZodiacDms and formatSignDms handle sign wraparound', () {
      final aries = lonToZodiacDms(15.5);
      expect(aries.signName, 'Aries');
      expect(aries.deg, 15);
      expect(aries.min, 30);
      expect(formatSignDms(15.5, includeSeconds: false), "15°30' Aries");

      // 359.999999° rounds up to 00°00'00" Aries
      final wrap = lonToZodiacDms(359.99999);
      expect(wrap.signName, 'Aries');
      expect(wrap.deg, 0);
      expect(wrap.min, 0);
      expect(wrap.sec, 0);
    });

    test('formatRaHms and formatDecDms format equatorial coordinates', () {
      expect(formatRaHms(90.0), '06h 00m 00s');
      expect(formatDecDms(-23.5), "-23°30'");
    });

    test('computeSpreadLongitudes separates tightly conjunct planets', () {
      final spread = computeSpreadLongitudes([10.0, 10.5, 11.0], minGapDeg: 9.0);
      expect(spread.length, 3);
      var d01 = (spread[1] - spread[0]).abs() % 360.0;
      if (d01 > 180.0) d01 = 360.0 - d01;
      var d12 = (spread[2] - spread[1]).abs() % 360.0;
      if (d12 > 180.0) d12 = 360.0 - d12;
      expect(d01, greaterThan(5.0));
      expect(d12, greaterThan(5.0));
    });

    test('formatZrTimestamp formats granularity by level', () {
      const iso = '2026-04-12T08:15:30';
      expect(formatZrTimestamp(iso, 1), '2026-04-12');
      expect(formatZrTimestamp(iso, 3), '2026-04-12 08:15');
      expect(formatZrTimestamp(iso, 6), '2026-04-12 08:15:30');
    });

    test('GlobeProjection project/unproject round-trips across poles & dateline', () {
      const size = Size(600, 600);
      final cases = <(double lon, double lat)>[
        (0.0, 0.0),
        (12.5, 45.0),
        (-122.4, 88.0),
        (150.0, -88.0),
        (179.9, -15.0),
        (-179.9, 66.0),
      ];
      for (final (lon, lat) in cases) {
        final proj = GlobeProjection.forSize(
          size: size,
          centerLonDeg: lon,
          centerLatDeg: lat,
          zoom: 1.5,
        );
        final gp = proj.projectLonLat(lon, lat);
        expect(gp.visible, isTrue);
        expect(gp.nz, closeTo(1.0, 1e-6));
        final back = proj.unprojectToLonLat(gp.screen);
        expect(back, isNotNull);
        expect(back!.lat, closeTo(lat, 1e-4));
        var dLon = ((back.lon - lon + 540.0) % 360.0) - 180.0;
        expect(dLon.abs(), lessThan(1e-4));

        final anti = proj.projectLonLat(
          ((lon + 180.0 + 180.0) % 360.0) - 180.0,
          -lat,
        );
        expect(anti.visible, isFalse);
      }
    });

    test('clipXYZRingToGlobePath preserves land vs ocean without inversion', () {
      const size = Size(600, 600);
      final mesh = WorldVectorMesh.instance;

      bool anyLandContainsCenter(double lon, double lat) {
        final proj = GlobeProjection.forSize(
          size: size,
          centerLonDeg: lon,
          centerLatDeg: lat,
          zoom: 1.2,
        );
        for (final ring in mesh.landXYZ) {
          final path = clipXYZRingToGlobePath(ring, proj);
          if (path != null && path.contains(proj.centerPx)) {
            return true;
          }
        }
        return false;
      }

      // Interior continental land centers must be filled
      for (final (name, lon, lat) in const [
        ('Kansas', -98.0, 39.0),
        ('Paris', 2.35, 48.85),
        ('Congo', 22.0, 0.0),
        ('Central China', 105.0, 35.0),
        ('Alice Springs', 134.0, -24.0),
        ('Greenland', -42.0, 72.0),
        ('South Pole', 0.0, -89.5),
      ]) {
        expect(anyLandContainsCenter(lon, lat), isTrue, reason: '$name missing fill');
      }

      // Open ocean centers must NOT be filled (no limb inversion)
      for (final (name, lon, lat) in const [
        ('Central Pacific', -150.0, 0.0),
        ('Mid-Atlantic', -35.0, 25.0),
        ('Indian Ocean', 80.0, -20.0),
        ('Arctic Ocean', 0.0, 89.5),
        ('Southern Ocean', 140.0, -60.0),
        ('Antimeridian Ocean', 180.0, 0.0),
      ]) {
        expect(anyLandContainsCenter(lon, lat), isFalse, reason: '$name inverted fill');
      }
    });

    test('AcgKnowledge explainers provide astronomy, astrology & KB stubs', () {
      final line = AcgKnowledge.explainLine('Venus', 'MC');
      expect(line.kbSlug, 'kb://acg/lines/venus-mc');
      expect(line.astronomy, isNotEmpty);
      expect(line.astrology, isNotEmpty);

      final paran = AcgKnowledge.explainParan(
        'Sun',
        'ASC',
        'Jupiter',
        'MC',
        40.71,
        nearestCity: 'New York',
        country: 'US',
        majorCities: const ['New York (US)', 'Madrid (ES)'],
      );
      expect(paran.kbSlug, 'kb://acg/concepts/parans');
      expect(paran.astrology, contains('New York'));

      final zenith = AcgKnowledge.explainZenith('Moon', -18.5, 45.0);
      expect(zenith.kbSlug, 'kb://acg/concepts/zenith');
    });
  });

  group('Widget smoke tests', () {
    testWidgets('ParabolaApp renders Dashboard with Current Sky banner',
        (WidgetTester tester) async {
      await tester.pumpWidget(const ParabolaApp());
      await tester.pump();

      expect(find.text('PARABOLA CASES'), findsOneWidget);
      expect(find.text('CURRENT SKY'), findsOneWidget);
      expect(find.text('LIVE SKY CHART'), findsOneWidget);
      // An empty vault also shows the chart bar's own "+", so find the FAB itself.
      expect(find.byKey(const Key('dashboard_new_case_fab')), findsOneWidget);
      expect(find.byIcon(PIcons.terminal_rounded), findsNothing);
    });

    testWidgets('CreateCaseScreen shows case type, precision, and pickers',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
      await tester.pump();

      expect(find.text('NATAL CHART'), findsOneWidget);
      expect(find.text('EVENT CHART'), findsOneWidget);
      expect(find.text('Exact Time'), findsOneWidget);
      expect(find.text('Sunrise'), findsOneWidget);
      expect(find.byIcon(PIcons.calendar_today_rounded), findsOneWidget);
      expect(find.byIcon(PIcons.access_time_rounded), findsOneWidget);
    });

    testWidgets(
        'CreateCaseScreen handles mouse drag, Shift selection, type toggle, and city autocomplete without assertions',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
      await tester.pump();

      final nameField = find.descendant(
        of: find.byKey(const ValueKey('group_name')),
        matching: find.byType(TextField),
      );
      final pronounsField = find.descendant(
        of: find.byKey(const ValueKey('group_pronouns')),
        matching: find.byType(TextField),
      );
      final dateField = find.byKey(const ValueKey('field_date'));
      final locationField = find.byKey(const ValueKey('field_location'));

      // 1. Focus name field, hold Shift, enter text, extend selection via Shift+ArrowLeft
      await tester.tap(nameField);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.enterText(nameField, 'Aileen');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 2. Mouse drag across text fields and scroll container
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final nameStart = tester.getCenter(nameField);
      await mouse.down(nameStart);
      await mouse.moveTo(nameStart + const Offset(40, 2));
      await mouse.up();
      await tester.pump();

      await tester.ensureVisible(dateField);
      await tester.pump();
      final dateStart = tester.getCenter(dateField);
      await mouse.down(dateStart);
      await mouse.moveTo(dateStart + const Offset(-35, 30));
      await mouse.up();
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 3. Focus & select in PRONOUNS, then toggle to EVENT CHART mid-selection
      await tester.ensureVisible(pronounsField);
      await tester.pump();
      await tester.tap(pronounsField);
      await tester.enterText(pronounsField, 'she/her');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      await tester.ensureVisible(find.text('EVENT CHART'));
      await tester.pump();
      await tester.tap(find.text('EVENT CHART'));
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(nameField) + const Offset(25, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 4. Location autocomplete with FFI (if available) + mouse drag over dropdown
      await tester.ensureVisible(locationField);
      await tester.pump();
      await tester.tap(locationField);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.enterText(locationField, 'Fairfax');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(tester.takeException(), isNull);

      if (ParabolaBridge.isAvailable) {
        final fairfaxTile = find.text('Fairfax, VA, US').first;
        expect(fairfaxTile, findsOneWidget);
        await tester.ensureVisible(fairfaxTile);
        await tester.pump();
        final tileCenter = tester.getCenter(fairfaxTile);
        await mouse.moveTo(tileCenter);
        await mouse.down(tileCenter);
        await mouse.moveTo(tileCenter + const Offset(10, 4));
        await mouse.up();
        await tester.pump();
        await tester.tap(fairfaxTile);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('ZRViewScreen shows 7-lot chips and smart fallback on missing args',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: ZRViewScreen()));
      await tester.pump();

      for (final lot in kLotNames) {
        expect(find.text(lot), findsOneWidget);
      }
      expect(find.text('No chart selected.'), findsNothing);
      expect(find.byKey(const Key('chart_context_selector_bar')), findsOneWidget);
    });

    testWidgets('ACGViewScreen and LunationsViewScreen resolve smart fallback on missing args',
        (WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: ACGViewScreen()));
      await tester.pump();
      expect(find.text('No chart selected.'), findsNothing);
      expect(find.byKey(const Key('chart_context_selector_bar')), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(home: LunationsViewScreen()));
      await tester.pump();
      expect(find.text('No chart selected.'), findsNothing);
      expect(find.byKey(const Key('chart_context_selector_bar')), findsOneWidget);
    });

    testWidgets('ChartWheelPainter & AcgWorldMapPainter render without errors',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  width: 240,
                  height: 240,
                  child: CustomPaint(
                    painter: ChartWheelPainter(
                      const [
                        {'name': 'Sun', 'lon': 51.0},
                        {'name': 'Moon', 'lon': 260.0},
                      ],
                      List<double>.generate(13, (i) => ((i - 1) * 30.0) % 360),
                    ),
                  ),
                ),
                SizedBox(
                  width: 300,
                  height: 140,
                  child: CustomPaint(
                    painter: const AcgWorldMapPainter(
                      curves: [],
                      cities: [],
                      birthLat: 38.84,
                      birthLon: -77.30,
                    ),
                  ),
                ),
                SizedBox(
                  width: 240,
                  height: 180,
                  child: CustomPaint(
                    painter: const AcgGlobePainter(
                      curves: [
                        {
                          'planet': 'Venus',
                          'zenithLat': 15.0,
                          'zenithLon': -40.0,
                          'mc': [
                            [
                              {'lat': -89.5, 'lon': -40.0},
                              {'lat': 89.5, 'lon': -40.0},
                            ]
                          ],
                          'ic': [],
                          'asc': [],
                          'dsc': [],
                        }
                      ],
                      cities: [
                        {
                          'planet': 'Venus',
                          'angle': 'MC',
                          'city': 'TestCity',
                          'admin1': '',
                          'country': 'US',
                          'lat': 38.84,
                          'lon': -40.0,
                          'orbDeg': 0.2,
                          'distanceKm': 20.0,
                          'population': 100000,
                        }
                      ],
                      parans: [
                        {
                          'planetA': 'Venus',
                          'angleA': 'MC',
                          'planetB': 'Sun',
                          'angleB': 'ASC',
                          'lat': 20.0,
                          'lon': -40.0,
                          'nearestCity': 'TestCity',
                          'nearestCountry': 'US',
                          'distanceKm': 120.0,
                          'majorCities': ['TestCity (US)'],
                        }
                      ],
                      centerLonDeg: -40.0,
                      centerLatDeg: 20.0,
                      zoom: 1.2,
                      birthLat: 38.84,
                      birthLon: -77.30,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    });

    testWidgets('ACGViewScreen 3D Globe, 2D Map toggle, tabs & hover tooltip at 800x600',
        (WidgetTester tester) async {
      if (!ParabolaBridge.isAvailable) {
        return;
      }
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(
                      arguments: {
                        'jdUt': 2450945.875,
                        'lat': 38.84622,
                        'lon': -77.30637,
                      },
                    ),
                    builder: (_) => const ACGViewScreen(),
                  ),
                );
              },
              child: const Text('OpenACG'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenACG'));
      await tester.pumpAndSettle();

      expect(find.text('3D GLOBE'), findsOneWidget);
      expect(find.text('2D MAP'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Hover at globe center (Natal Birth Location sits at camera center)
      final globePaint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AcgGlobePainter,
      );
      expect(globePaint, findsOneWidget);
      final center = tester.getCenter(globePaint);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: center);
      await tester.pump();
      await mouse.moveTo(center + const Offset(1, 1));
      await tester.pump();

      expect(find.textContaining('kb://acg/'), findsWidgets);
      expect(find.text('Click to pin'), findsOneWidget);

      // Click center to pin inspector card
      await tester.tapAt(center);
      await tester.pump();
      expect(find.text('Center Globe'), findsOneWidget);

      // Switch to Parans & Lines tabs
      await tester.tap(find.textContaining('Parans ('));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Lines ('));
      await tester.pumpAndSettle();

      // Switch to 2D MAP and back to 3D GLOBE
      await tester.tap(find.text('2D MAP'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is CustomPaint && w.painter is AcgWorldMapPainter),
        findsOneWidget,
      );
      await tester.tap(find.text('3D GLOBE'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('FFI Intent Bus integration (when libparabola is built)', () {
    test('Round-trip intents via ParabolaBridge when library is available', () {
      if (!ParabolaBridge.isAvailable) {
        return;
      }
      final bridge = ParabolaBridge();
      expect(bridge.dispatchIntent('Ping'), 'Pong');

      final ephe = bridge.getEphemerisStatus();
      // The full CZ-01 ephemeris pack is mounted at release-build time. A
      // source-only checkout or dev build has Moshier only, so the
      // pack-dependent assertions below cannot run; skip rather than fail for
      // the wrong reason.
      if (ephe == null || ephe['loaded'] != true) {
        // ignore: avoid_print
        print('ACCEPTED: FFI intent round-trip skipped — '
            'no ephemeris pack embedded');
        return;
      }
      expect(ephe['loaded'], isTrue);
      expect(ephe['codec'], 'PARABOLA-CZ-01');
      expect(ephe['entryCount'], 10);
      expect(ephe['startYear'], -13000);
      expect(ephe['endYear'], 17000);
      expect(
        (ephe['sizeBytes'] as num).toInt(),
        inInclusiveRange(100 * 1024 * 1024, 220 * 1024 * 1024),
      );

      final catalog = bridge.getSystemCatalog();
      expect(catalog, isNotNull);
      expect((catalog!['houseSystems'] as List).length, greaterThanOrEqualTo(12));
      expect((catalog['ayanamsas'] as List).length, greaterThanOrEqualTo(47));

      final cities = bridge.searchCities('Fairfax, VA', limit: 5);
      expect(cities, isNotEmpty);
      expect(cities.first['name'], 'Fairfax');
      expect(cities.first['admin1'], 'VA');

      const jd = 2450945.7083333335;
      final analysis = bridge.getChartAnalysis(
        jdUt: jd,
        lat: 38.84622,
        lon: -77.30637,
        hsys: 'W',
      );
      expect(analysis, isNotNull);
      expect((analysis!['planets'] as List).length, 11);
      expect((analysis['lots'] as List).length, 7);

      final zrEros = bridge.getZrPeriods(
        jdUt: jd,
        lat: 38.84622,
        lon: -77.30637,
        lotIndex: 2,
      );
      expect(zrEros, isNotNull);
      expect((zrEros!['l1'] as List), isNotEmpty);

      final acgMap = bridge.getAcgMapData(jdUt: jd, maxOrbDeg: 5.0);
      expect(acgMap, isNotNull);
      expect((acgMap!['curves'] as List).length, 11);
      expect((acgMap['curves'] as List).first['zenithLat'], isA<num>());
      expect((acgMap['parans'] as List), isNotEmpty);

      final parans = bridge.getAcgParans(jdUt: jd);
      expect(parans, isNotEmpty);
      expect(parans.first['kbSlug'], 'kb://acg/concepts/parans');

      final explain = bridge.explainAcgFeature(
        topic: 'line',
        planetA: 'Venus',
        angleA: 'MC',
      );
      expect(explain, isNotNull);
      expect(explain!['kbSlug'], 'kb://acg/lines/venus-mc');

      final lunCtx = bridge.getLunationContext(jdEvent: jd);
      expect(lunCtx, isNotNull);
      expect((lunCtx!['events'] as List), isNotEmpty);

      // New investigative case vault, sparse ephemeris, year breakdown, comparison, & planetarium checks
      final sparseHouseless = bridge.getSparseChart({
        'year': 1995,
        'timeType': 'UNKNOWN',
        'hsys': 'W',
        'bodyIds': [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15],
      });
      expect(sparseHouseless, isNotNull);
      expect(sparseHouseless!['hasHouses'], isFalse);
      final sparsePlanets = (sparseHouseless['planets'] as List).cast<Map>();
      final moon = sparsePlanets.firstWhere((p) => p['name'] == 'Moon');
      expect((moon['uncertaintySpanDeg'] as num).toDouble(), greaterThan(100.0));

      final yearEph = bridge.getYearEphemeris(year: 2026);
      expect(yearEph, isNotNull);
      expect((yearEph!['months'] as List).length, 12);
      expect((yearEph['annualBodies'] as List).length, greaterThanOrEqualTo(5));

      final cmp = bridge.compareCharts(
        queryA: {
          'year': 1998,
          'month': 5,
          'day': 11,
          'timeType': 'EXACT',
          'timeStr': '05:00:00',
          'lat': 38.84622,
          'lon': -77.30637,
          'timezone': 'America/New_York',
          'hsys': 'W',
          'bodyIds': [0, 1, 2, 3, 4, 5, 6],
        },
        queryB: {
          'year': 2026,
          'month': 5,
          'day': 11,
          'timeType': 'UNKNOWN',
          'hsys': 'W',
          'bodyIds': [0, 1, 2, 3, 4, 5, 6],
        },
      );
      expect(cmp, isNotNull);
      expect(cmp!['crossAspects'], isA<List>());

      final skyFrame = bridge.getPlanetariumFrame(
        jdUt: jd,
        lat: 38.84622,
        lon: -77.30637,
      );
      expect(skyFrame, isNotNull);
      expect((skyFrame!['stars'] as List).length, greaterThanOrEqualTo(100));
      expect((skyFrame['constellations'] as List).length,
          greaterThanOrEqualTo(30));
      final skyBodies = (skyFrame['bodies'] as List).cast<Map>();
      expect(
        skyBodies.any((b) => b['name'] == 'Earth' && b['hasHelioOrbit'] == true),
        isTrue,
      );

      // Case CRUD smoke test + cleanup
      final created = bridge.createCase(
        title: '__flutter_test_case__',
        category: 'investigation',
        summary: 'Automated FFI test case',
        tags: const ['test', 'synastry'],
        initialChart: {
          'label': 'Subject A',
          'role': 'natal',
          'year': 1995,
          'month': 7,
          'day': 14,
          'timeType': 'UNKNOWN',
          'hsys': 'W',
        },
      );
      expect(created, isNotNull);
      final cid = created!['id'] as String;
      try {
        final noted = bridge.upsertCaseNote(
          caseId: cid,
          title: 'Key Finding',
          content: 'Saturn return window check',
          pinned: true,
        );
        expect(noted, isNotNull);
        expect((noted!['notes'] as List).length, 1);

        final listed = bridge.listCases();
        expect(listed.any((c) => c['id'] == cid), isTrue);
      } finally {
        expect(bridge.deleteCase(cid), isTrue);
        for (final entry in bridge.listTrash()) {
          if (entry['caseId'] == cid) {
            final tid = entry['trashId'] as String?;
            if (tid != null) bridge.purgeTrashItem(tid);
          }
        }
      }
    });
  });

  group('Case Workspace, Year Ephemeris, Houseless Wheel & Planetarium UI', () {
    test('CelestialDomeProjection chiral sky-dome orientation', () {
      const size = Size(800, 500);
      // Facing South (az = 180°): East (az = 90°) must be LEFT of center, West (270°) RIGHT
      final facingSouth = CelestialDomeProjection(
        size: size,
        azimuthDeg: 180.0,
        altitudeDeg: 25.0,
        fovScale: 1.0,
      );
      final eastFromSouth = facingSouth.projectAzAlt(90.0, 15.0)!;
      final westFromSouth = facingSouth.projectAzAlt(270.0, 15.0)!;
      expect(eastFromSouth.offset.dx, lessThan(facingSouth.center.dx));
      expect(westFromSouth.offset.dx, greaterThan(facingSouth.center.dx));

      // Facing North (az = 0°): East (90°) is RIGHT, West (270°) is LEFT
      final facingNorth = CelestialDomeProjection(
        size: size,
        azimuthDeg: 0.0,
        altitudeDeg: 25.0,
        fovScale: 1.0,
      );
      final eastFromNorth = facingNorth.projectAzAlt(90.0, 15.0)!;
      final westFromNorth = facingNorth.projectAzAlt(270.0, 15.0)!;
      expect(eastFromNorth.offset.dx, greaterThan(facingNorth.center.dx));
      expect(westFromNorth.offset.dx, lessThan(facingNorth.center.dx));
    });

    testWidgets('ChartWheelPainter handles houseless & uncertainty bi-wheel mode',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 300,
                child: CustomPaint(
                  painter: ChartWheelPainter(
                    const [
                      {
                        'name': 'Moon',
                        'lon': 220.0,
                        'uncertaintySpanDeg': 14.0,
                        'arcStartLon': 213.0,
                        'arcEndLon': 227.0,
                      },
                      {'name': 'Sun', 'lon': 40.0, 'uncertaintySpanDeg': 1.0},
                    ],
                    const [],
                    outerPlanets: const [
                      {'name': 'Jupiter', 'lon': 100.0},
                    ],
                    crossAspects: const [
                      {
                        'bodyA': 'Moon',
                        'bodyB': 'Jupiter',
                        'aspectName': 'Trine',
                      }
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('YearEphemerisScreen renders residencies, filters & months at 800x600',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockYear = {
        'year': 2026,
        'zodiacMode': 'Tropical',
        'locationNotes': 'Observer horizon filter active',
        'annualBodies': [
          {
            'id': 6,
            'name': 'Saturn',
            'minLon': 355.0,
            'maxLon': 12.0,
            'signResidencies': [
              {'signIndex': 11, 'signName': 'Pisces', 'sharePct': 20.0},
              {'signIndex': 0, 'signName': 'Aries', 'sharePct': 80.0},
            ],
            'retrogradeWindows': [
              {
                'startUtc': '2026-07-26',
                'endUtc': '2026-12-10',
                'startSign': 'Aries',
                'endSign': 'Aries',
              }
            ],
          }
        ],
        'months': [
          {
            'month': 1,
            'monthName': 'January',
            'fastBodySigns': ['Sun: Capricorn/Aquarius'],
            'events': [
              {
                'month': 1,
                'utcDate': '2026-01-20',
                'jdUt': 2461060.5,
                'category': 'ingress',
                'title': 'Sun enters Aquarius',
                'detail': 'Solar ingress at 00°00\' Aquarius',
                'body': 'Sun',
                'signName': 'Aquarius',
              }
            ],
          }
        ],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: YearEphemerisScreen(initialData: mockYear),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2026 EPHEMERIS'), findsOneWidget);
      expect(find.text('Saturn'), findsOneWidget);
      expect(find.text('JANUARY'), findsOneWidget);
      expect(find.text('Sun enters Aquarius'), findsOneWidget);

      await tester.ensureVisible(find.text('Ingresses'));
      await tester.tap(find.text('Ingresses'));
      await tester.pump();
      expect(find.text('Sun enters Aquarius'), findsOneWidget);
      await tester.ensureVisible(find.text('Stations'));
      await tester.tap(find.text('Stations'));
      await tester.pump();
      expect(find.text('Sun enters Aquarius'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CaseWorkspaceScreen navigates 5 tabs including Bi-Wheel Compare at 800x600',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockCase = {
        'id': 'case_alpha',
        'title': 'Synastry Case',
        'category': 'relationship',
        'summary': 'Joint timeline analysis',
        'tags': ['synastry', 'research'],
        'primaryChartId': 'c1',
        'charts': [
          {
            'id': 'c1',
            'label': 'Person A Natal',
            'role': 'natal',
            'datePrecision': 'exact_date',
            'year': 1992,
            'month': 4,
            'day': 10,
            'dateDisplay': '1992-04-10',
            'timeType': 'EXACT',
            'timeStr': '09:30:00',
            'locationKnown': true,
            'locationName': 'Boston, MA',
            'lat': 42.36,
            'lon': -71.06,
            'jdUt': 2448723.0,
            'hasHouses': true,
          },
          {
            'id': 'c2',
            'label': 'Person B Sparse',
            'role': 'partner',
            'datePrecision': 'year_month',
            'year': 1994,
            'month': 11,
            'dateDisplay': '1994-11',
            'timeType': 'UNKNOWN',
            'locationKnown': false,
            'jdUt': 2449671.5,
            'hasHouses': false,
          }
        ],
        'notes': [
          {
            'id': 'n1',
            'title': 'Composite Theme',
            'content': 'Shared angular Jupiter focus',
            'pinned': true,
            'createdUtc': '2026-01-01',
            'updatedUtc': '2026-01-01',
          }
        ],
        'zrPages': [
          {
            'id': 'z1',
            'title': 'Lot of Eros Chapter',
            'chartId': 'c1',
            'lotIndex': 2,
            'lotName': 'Eros',
            'spanYears': 100.0,
            'expandedKeys': ['L1_0'],
            'notes': '',
            'createdUtc': '2026-01-01',
          }
        ],
        'media': [
          {
            'id': 'm1',
            'filename': 'birth_record.pdf',
            'relPath': 'media/birth_record.pdf',
            'absPath': '',
            'mediaKind': 'document',
            'caption': 'Archival scan',
            'sizeBytes': 4096,
            'addedUtc': '2026-01-01',
          }
        ],
      };

      final mockComparison = {
        'chartA': {
          'hasHouses': true,
          'cusps': List<double>.generate(13, (i) => i == 0 ? 0.0 : ((i - 1) * 30.0)),
          'planets': [
            {'name': 'Sun', 'lon': 20.5},
            {'name': 'Moon', 'lon': 115.0},
          ],
        },
        'chartB': {
          'hasHouses': false,
          'cusps': <double>[],
          'planets': [
            {'name': 'Venus', 'lon': 22.0},
          ],
        },
        'crossAspects': [
          {
            'bodyA': 'Sun',
            'bodyB': 'Venus',
            'aspectName': 'Conjunction',
            'exactAngle': 0.0,
            'orbDeg': 1.5,
            'certain': true,
          }
        ],
        'bInAHouses': [
          {'owner': 'A', 'bodyName': 'Venus', 'house': 1, 'signName': 'Aries'},
        ],
        'aInBHouses': [],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: CaseWorkspaceScreen(
            initialCase: mockCase,
            initialComparison: mockComparison,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Person A Natal'), findsOneWidget);
      // The second card sits below the fold at this size.
      await tester.drag(find.text('Person A Natal'), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('HOUSELESS'), findsOneWidget);

      await tester.tap(find.text('Compare'));
      await tester.pumpAndSettle();
      final compareScrollable = find.descendant(
        of: find.byKey(const Key('case_compare_list')),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.text('CROSS-ASPECTS (1)'),
        250,
        scrollable: compareScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('CROSS-ASPECTS (1)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Venus → House 1'),
        250,
        scrollable: compareScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Venus → House 1'), findsOneWidget);

      await tester.tap(find.text('Notes & Docs (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Composite Theme'), findsOneWidget);

      await tester.tap(find.text('ZR Pages (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Lot of Eros Chapter'), findsOneWidget);

      await tester.tap(find.text('Media (1)'));
      await tester.pumpAndSettle();
      expect(find.text('birth_record.pdf'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Notes & Docs (1)'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('case_journal_entry')));
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();
      expect(find.byType(CaseDocumentEditor), findsOneWidget);
      expect(find.textContaining('Journal ·'), findsWidgets);
    });

    testWidgets('PlanetariumScreen Night Sky, Solar System, hover tooltip & pluggable renderer at 800x600',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        PlanetariumRendererRegistry.instance.unregister('mock_planetarium');
      });

      final mockStrategy = _TestMockPlanetariumStrategy();
      PlanetariumRendererRegistry.instance.register(mockStrategy);

      final scene = PlanetariumScene.demoFallback();
      await tester.pumpWidget(
        MaterialApp(
          home: PlanetariumScreen(initialScene: scene),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('NIGHT SKY'), findsOneWidget);
      expect(find.text('SOLAR SYSTEM'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Compute Moon exact screen pos at default camera inside the rendered Stack
      final customPaintFinder = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size == Size.infinite,
      );
      expect(customPaintFinder, findsOneWidget);
      final paintBox = tester.renderObject<RenderBox>(customPaintFinder);
      final moon = scene.bodies.firstWhere((b) => b.name == 'Moon');
      final proj = CelestialDomeProjection(
        size: paintBox.size,
        azimuthDeg: 180.0,
        altitudeDeg: PlanetariumCameraState.defaultAltitudeDeg,
        fovScale: 1.0,
      );
      final moonLocal = proj.projectAzAlt(moon.azimuthDeg, moon.altitudeDeg)!.offset;
      final moonGlobal = paintBox.localToGlobal(moonLocal);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: moonGlobal);
      await tester.pump();
      await mouse.moveTo(moonGlobal + const Offset(1, 1));
      await tester.pump();
      expect(find.text('Click to inspect'), findsOneWidget);

      await tester.tapAt(moonGlobal);
      await tester.pump();
      expect(find.text('kb://planetarium/bodies/moon'), findsOneWidget);

      // Switch to Solar System mode & toggle distance scale
      await tester.tap(find.text('SOLAR SYSTEM'));
      await tester.pumpAndSettle();
      expect(find.text('Zodiac Sightline'), findsOneWidget);
      expect(find.text('Log AU'), findsOneWidget);
      await tester.tap(find.text('Log AU'));
      await tester.pump();
      expect(find.text('Linear AU'), findsOneWidget);

      // Verify renderer pluggability dropdown switches to custom mock strategy
      await tester.tap(find.text('Vector Sky Canvas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mock Shader Strategy').last);
      await tester.pumpAndSettle();
      expect(find.text('MOCK STRATEGY ACTIVE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Polish: chart titles, logo asset & 360x800 narrow phone layout', () {
    test('resolveChartTitle prefers label/name/chartTitle/caseTitle and ignores dashes', () {
      expect(resolveChartTitle({'label': 'Ada Lovelace'}), 'Ada Lovelace');
      expect(resolveChartTitle({'name': 'Lisa Pfohl — Natal'}), 'Lisa Pfohl — Natal');
      expect(resolveChartTitle({'chartTitle': 'Solar Return 2026'}), 'Solar Return 2026');
      expect(resolveChartTitle({'caseTitle': 'Synastry Study'}), 'Synastry Study');
      expect(resolveChartTitle({'label': '—', 'name': 'Fallback Chart'}), 'Fallback Chart');
      expect(
        resolveChartTitle({'label': ' - ', 'title': ''}, fallback: 'Natal Chart'),
        'Natal Chart',
      );
      expect(resolveChartTitle(null), 'Chart');
    });

    testWidgets(
        'ParabolaApp renders brand logo & Current Sky banner pills without overflow at 360x800',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const ParabolaApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('PARABOLA CASES'), findsOneWidget);
      expect(find.text('CURRENT SKY'), findsOneWidget);
      expect(find.text('LIVE SKY CHART'), findsOneWidget);
      expect(find.text('PLANETARIUM'), findsOneWidget);
      expect(find.text('YEAR EPHEMERIS'), findsNothing);
      expect(find.byKey(const Key('dashboard_knowledgebase_btn')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_cast_btn')), findsNothing);
      expect(find.byKey(const Key('dashboard_diagnostics_btn')), findsNothing);
      expect(find.byType(Image), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ChartViewScreen displays chart title instead of dash and fits NOW/NATAL at 360x800',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(
                      arguments: {
                        'name': 'Lisa Pfohl — Natal',
                        'date': '1998-05-11',
                        'time': '05:00:00',
                        'location': 'Fairfax, VA',
                        'chartData': {
                          'jdUt': 2450944.875,
                          'lat': 38.84622,
                          'lon': -77.30637,
                        },
                      },
                    ),
                    builder: (_) => const ChartViewScreen(),
                  ),
                );
              },
              child: const Text('OpenChart'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenChart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (ParabolaBridge.isAvailable) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
      }

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Lisa Pfohl — Natal'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('—'),
        ),
        findsNothing,
      );
      expect(find.text('NOW'), findsOneWidget);
      expect(find.text('NATAL'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'CaseWorkspaceScreen, YearEphemerisScreen & PlanetariumScreen fit 360x800 portrait without overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final mockYear = {
        'year': 2026,
        'zodiacMode': 'Tropical',
        'locationNotes': 'Observer horizon filter active',
        'annualBodies': [
          {
            'id': 6,
            'name': 'Saturn',
            'minLon': 355.0,
            'maxLon': 12.0,
            'signSpan': 'Pisces -> Aries',
            'stationCount': 2,
          }
        ],
        'months': [
          {
            'month': 1,
            'label': 'JANUARY',
            'events': [
              {
                'month': 1,
                'utcDate': '2026-01-20',
                'jdUt': 2461060.5,
                'category': 'ingress',
                'title': 'Sun enters Aquarius',
                'detail': 'Solar ingress',
                'body': 'Sun',
                'signName': 'Aquarius',
              }
            ],
          }
        ],
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: YearEphemerisScreen(initialData: mockYear),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2026 EPHEMERIS'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final mockCase = {
        'id': 'case_360',
        'title': 'Narrow Phone Case',
        'category': 'person',
        'summary': 'Layout fit check',
        'tags': ['phone'],
        'primaryChartId': 'c1',
        'charts': [
          {
            'id': 'c1',
            'label': 'Natal Wheel',
            'role': 'natal',
            'datePrecision': 'exact_date',
            'year': 1998,
            'month': 5,
            'day': 11,
            'dateDisplay': '1998-05-11',
            'timeType': 'EXACT',
            'timeStr': '05:00:00',
            'locationKnown': true,
            'locationName': 'Fairfax, VA',
            'lat': 38.84622,
            'lon': -77.30637,
            'jdUt': 2450944.875,
            'hasHouses': true,
          }
        ],
        'notes': [],
        'zrPages': [],
        'media': [],
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: CaseWorkspaceScreen(initialCase: mockCase),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Narrow Phone Case'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: PlanetariumScreen(
            initialScene: PlanetariumScene.demoFallback(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('NIGHT SKY'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Android integrations & QR sharing system', () {
    testWidgets(
        'FFI QR encode -> PNG card render -> Rust rqrr decode -> BLAKE3 inspect & Vault import',
        (WidgetTester tester) async {
      if (!ParabolaBridge.isAvailable) {
        return;
      }

      final bridge = ParabolaBridge();
      final encoded = bridge.encodeChartShareQrDetailed(
        chart: {
          'label': '__qr_test_ada__',
          'role': 'natal',
          'year': 1815,
          'month': 12,
          'day': 10,
          'timeType': 'EXACT',
          'timeStr': '13:00:00',
          'locationName': 'London, UK',
          'timezone': 'Europe/London',
          'lat': 51.5074,
          'lon': -0.1278,
          'hsys': 'W',
        },
      );
      expect(encoded.error, isNull);
      final bundle = encoded.bundle!;
      expect(bundle['isMultipart'], isFalse);
      expect((bundle['primaryUri'] as String), startsWith('parabola://v1/s/'));
      expect((bundle['frames'] as List).length, 1);

      final pngPath = await tester.runAsync(() => renderQrSharePngCard(bundle));
      expect(pngPath, isNotNull);
      try {
        final decoded = bridge.decodeQrImageDetailed(pngPath!);
        expect(decoded.error, isNull);
        expect(decoded.payloads, contains(bundle['primaryUri']));

        final inspected = bridge.inspectSharePayloadDetailed(decoded.payloads);
        expect(inspected.error, isNull);
        expect(inspected.inspection!['status'], 'ready');
        expect(inspected.inspection!['title'], '__qr_test_ada__');

        final imported =
            bridge.importSharePayloadDetailed(payloads: decoded.payloads);
        expect(imported.error, isNull);
        final cid = imported.caseData!['id'] as String;
        try {
          expect(imported.caseData!['title'], '__qr_test_ada__');
          final reCase = bridge.encodeCaseShareQrDetailed(caseId: cid);
          expect(reCase.error, isNull);
          expect(reCase.bundle!['kind'], 'case');
        } finally {
          expect(bridge.deleteCase(cid), isTrue);
          for (final entry in bridge.listTrash()) {
            if (entry['caseId'] == cid) {
              final tid = entry['trashId'] as String?;
              if (tid != null) bridge.purgeTrashItem(tid);
            }
          }
        }
      } finally {
        final f = File(pngPath!);
        if (f.existsSync()) f.deleteSync();
      }
    });

    testWidgets(
        'QrShareSheet & QrImportSheet fit 360x800 portrait with animated multipart QR & camera override',
        (WidgetTester tester) async {
      if (!ParabolaBridge.isAvailable) {
        return;
      }
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        ParabolaPlatformService.instance.resetTestOverrides();
      });

      final bridge = ParabolaBridge();
      final mockBundle = {
        'kind': 'case',
        'title': 'Multipart Astronomy Case',
        'subtitle': '2 charts • 10 notes',
        'hash8': 'a1b2c3d4',
        'compressedBytes': 1420,
        'isMultipart': true,
        'omittedMediaCount': 1,
        'primaryUri': 'parabola://v1/p/1/2/a1b2c3d4/abc',
        'allUrisText':
            'parabola://v1/p/1/2/a1b2c3d4/abc\nparabola://v1/p/2/2/a1b2c3d4/def',
        'frames': [
          {
            'index': 1,
            'total': 2,
            'uri': 'parabola://v1/p/1/2/a1b2c3d4/abc',
            'size': 21,
            'rows': List.generate(
              21,
              (r) => List.generate(21, (c) => (r + c).isEven ? '1' : '0').join(),
            ),
          },
          {
            'index': 2,
            'total': 2,
            'uri': 'parabola://v1/p/2/2/a1b2c3d4/def',
            'size': 21,
            'rows': List.generate(
              21,
              (r) => List.generate(21, (c) => (r + c).isOdd ? '1' : '0').join(),
            ),
          },
        ],
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showQrShareSheet(
                    ctx,
                    initialBundle: mockBundle,
                  ),
                  child: const Text('OpenShare'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenShare'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        find.text('Animated Multipart QR • Frame 1 / 2'),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(PIcons.chevron_right_rounded));
      await tester.pump();
      expect(
        find.text('Animated Multipart QR • Frame 2 / 2'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(PIcons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Prepare real chart share URI and test QrImportSheet camera override at 360x800
      final chartBundle = bridge.encodeChartShareQr(
        chart: {
          'label': '__qr_ui_import__',
          'role': 'natal',
          'year': 1998,
          'month': 5,
          'day': 11,
          'timeType': 'EXACT',
          'timeStr': '05:00:00',
          'locationName': 'Fairfax, VA',
          'timezone': 'America/New_York',
          'lat': 38.84622,
          'lon': -77.30637,
          'hsys': 'W',
        },
      )!;
      final realUri = chartBundle['primaryUri'] as String;

      ParabolaPlatformService.instance.scanQrOverride = () async =>
          QrScanCaptureResult(payloads: [realUri]);

      Map<String, dynamic>? importedCase;
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('import_app'),
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    importedCase = await showQrImportSheet(ctx);
                  },
                  child: const Text('OpenImport'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenImport'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan Camera QR'));
      await tester.pumpAndSettle();

      expect(find.textContaining('BLAKE3 VERIFIED'), findsOneWidget);
      expect(find.text('__qr_ui_import__'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('IMPORT TO CASE VAULT'));
      await tester.pumpAndSettle();
      expect(importedCase, isNotNull);
      final createdId = importedCase!['id'] as String;
      expect(bridge.deleteCase(createdId), isTrue);
      for (final entry in bridge.listTrash()) {
        if (entry['caseId'] == createdId) {
          final tid = entry['trashId'] as String?;
          if (tid != null) bridge.purgeTrashItem(tid);
        }
      }
    });

    testWidgets(
        'CaseWorkspaceScreen Media tab invokes native file picker override & attaches file at 360x800',
        (WidgetTester tester) async {
      if (!ParabolaBridge.isAvailable) {
        return;
      }
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      final tmpDir = Directory.systemTemp
          .createTempSync('parabola_media_picker_test_');
      final fakePicked = File('${tmpDir.path}/picked_tmp_blob.bin')
        ..writeAsBytesSync(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

      final bridge = ParabolaBridge();
      final created = bridge.createCase(
        title: '__flutter_media_picker_case__',
        category: 'investigation',
        summary: 'Android picker integration test',
      )!;
      final cid = created['id'] as String;

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        ParabolaPlatformService.instance.resetTestOverrides();
        bridge.deleteCase(cid);
        for (final entry in bridge.listTrash()) {
          if (entry['caseId'] == cid) {
            final tid = entry['trashId'] as String?;
            if (tid != null) bridge.purgeTrashItem(tid);
          }
        }
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });

      ParabolaPlatformService.instance.pickFilesOverride =
          ({bool allowMultiple = true, List<String>? mimeTypes}) async => [
                PickedMediaFile(
                  path: fakePicked.path,
                  name: 'birth_cert_scan.png',
                  sizeBytes: 8,
                  mimeType: 'image/png',
                  isTemporary: false,
                ),
              ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: CaseWorkspaceScreen(initialCase: created),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Media (0)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Media (0)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Attach File'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose Files from Device'));
      await tester.pumpAndSettle();
      expect(find.text('birth_cert_scan.png'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Attach'));
      await tester.pumpAndSettle();

      expect(find.text('Media (1)'), findsOneWidget);
      expect(find.text('birth_cert_scan.png'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'PlatformService MethodChannel wire protocol handles pick, share, open, incoming intents & QR rqrr fallback',
        (WidgetTester tester) async {
      const channel = MethodChannel('science.deptoftheunseen.parabola/platform');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final recordedCalls = <MethodCall>[];
      final tmpDir =
          Directory.systemTemp.createTempSync('parabola_wire_protocol_test_');
      String scanMode = 'direct';
      late File qrTempPng;

      ParabolaPlatformService.instance.mobileNativeOverrideForTest = true;
      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        recordedCalls.add(call);
        switch (call.method) {
          case 'pickFiles':
            return [
              {
                'path': '/tmp/staged_chart.pdf',
                'name': 'staged_chart.pdf',
                'sizeBytes': 1234,
                'mimeType': 'application/pdf',
              },
            ];
          case 'shareText':
          case 'shareFile':
          case 'openFile':
            return true;
          case 'consumeInitialIncomingIntent':
            return {
              'type': 'share_payload',
              'shareText': 'parabola://v1/s/cold',
            };
          case 'scanQrCode':
            if (scanMode == 'fallback') {
              return {'fallbackImagePath': qrTempPng.path};
            }
            return {
              'payloads': ['parabola://v1/s/direct'],
            };
          default:
            return null;
        }
      });

      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        ParabolaPlatformService.instance.resetTestOverrides();
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });

      final service = ParabolaPlatformService.instance;

      // 1. pickMediaFiles wire call & PickedMediaFile parsing
      final picked = await service.pickMediaFiles(
        allowMultiple: true,
        mimeTypes: const ['image/*', 'application/pdf'],
      );
      expect(picked, hasLength(1));
      expect(picked.first.path, '/tmp/staged_chart.pdf');
      expect(picked.first.name, 'staged_chart.pdf');
      expect(picked.first.sizeBytes, 1234);
      expect(picked.first.mimeType, 'application/pdf');
      expect(picked.first.isTemporary, isTrue);
      expect(recordedCalls.last.method, 'pickFiles');
      expect(recordedCalls.last.arguments, {
        'allowMultiple': true,
        'mimeTypes': ['image/*', 'application/pdf'],
      });

      // 2. shareText / shareFile / openFile wire calls
      expect(
        await service.shareText('parabola://v1/s/demo', subject: 'Test'),
        isTrue,
      );
      expect(recordedCalls.last.method, 'shareText');
      expect(recordedCalls.last.arguments, {
        'text': 'parabola://v1/s/demo',
        'subject': 'Test',
      });

      expect(
        await service.shareFile(
          '/tmp/card.png',
          mimeType: 'image/png',
          title: 'Card',
          text: 'URI',
        ),
        isTrue,
      );
      expect(recordedCalls.last.method, 'shareFile');
      expect(recordedCalls.last.arguments, {
        'path': '/tmp/card.png',
        'mimeType': 'image/png',
        'title': 'Card',
        'text': 'URI',
      });

      expect(
        await service.openFile('/tmp/doc.pdf', mimeType: 'application/pdf'),
        isTrue,
      );
      expect(recordedCalls.last.method, 'openFile');
      expect(recordedCalls.last.arguments, {
        'path': '/tmp/doc.pdf',
        'mimeType': 'application/pdf',
      });

      // 3. consumeInitialIncoming cold launch URI payload
      final initial = await service.consumeInitialIncoming();
      expect(recordedCalls.last.method, 'consumeInitialIncomingIntent');
      expect(initial, isNotNull);
      expect(initial!.type, 'share_payload');
      expect(initial.shareText, 'parabola://v1/s/cold');

      // 4. Native -> Dart onIncomingIntent push event on channel
      final received = <IncomingPlatformPayload>[];
      final sub = service.incomingStream.listen(received.add);
      addTearDown(sub.cancel);
      final encodedIncoming = const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onIncomingIntent', {
          'type': 'media_file',
          'file': {
            'path': '/tmp/in.pdf',
            'name': 'in.pdf',
            'sizeBytes': 42,
            'mimeType': 'application/pdf',
          },
        }),
      );
      await messenger.handlePlatformMessage(
        channel.name,
        encodedIncoming,
        (_) {},
      );
      await tester.pump();
      expect(received, hasLength(1));
      expect(received.first.type, 'media_file');
      expect(received.first.mediaFile?.path, '/tmp/in.pdf');
      expect(received.first.mediaFile?.name, 'in.pdf');
      expect(received.first.mediaFile?.sizeBytes, 42);
      expect(received.first.mediaFile?.mimeType, 'application/pdf');

      // 5. scanQrCode direct payloads & fallbackImagePath -> Rust rqrr cleanup
      final directQr = await service.scanQrCode();
      expect(directQr, isNotNull);
      expect(directQr!.payloads, ['parabola://v1/s/direct']);

      if (ParabolaBridge.isAvailable) {
        final bridge = ParabolaBridge();
        final bundle = bridge.encodeChartShareQr(
          chart: {
            'label': '__wire_qr_chart__',
            'role': 'natal',
            'year': 2001,
            'month': 6,
            'day': 15,
            'timeType': 'EXACT',
            'timeStr': '12:00:00',
            'locationName': 'London',
            'timezone': 'Europe/London',
            'lat': 51.5085,
            'lon': -0.1257,
            'hsys': 'W',
          },
        )!;
        final primaryUri = bundle['primaryUri'] as String;
        final frames = bundle['frames'] as List<dynamic>;
        final rows = (frames.first['rows'] as List<dynamic>).cast<String>();
        qrTempPng = File('${tmpDir.path}/fallback_qr.png')
          ..writeAsBytesSync(_encodeQrRowsToGrayscalePng(rows));
        expect(qrTempPng.existsSync(), isTrue);

        scanMode = 'fallback';
        final decodedQr = await tester.runAsync(() => service.scanQrCode());
        expect(decodedQr, isNotNull);
        expect(decodedQr!.payloads, contains(primaryUri));
        expect(qrTempPng.existsSync(), isFalse);
      }
    });

    testWidgets(
        'All 6 QR themes render & decode via Rust rqrr and switch smoothly in QrShareSheet at 360x800',
        (WidgetTester tester) async {
      if (!ParabolaBridge.isAvailable) {
        return;
      }
      resetQrShareThemeSelection();
      addTearDown(resetQrShareThemeSelection);

      final bridge = ParabolaBridge();
      final coreThemes = bridge.getQrThemes();
      expect(coreThemes, hasLength(6));
      expect(QrVisualTheme.all, hasLength(6));

      final encoded = bridge.encodeChartShareQrDetailed(
        chart: {
          'label': '__themed_qr_ada__',
          'role': 'natal',
          'year': 1815,
          'month': 12,
          'day': 10,
          'timeType': 'EXACT',
          'timeStr': '13:00:00',
          'locationName': 'London, UK',
          'timezone': 'Europe/London',
          'lat': 51.5074,
          'lon': -0.1278,
          'hsys': 'W',
        },
      );
      expect(encoded.error, isNull);
      final bundle = encoded.bundle!;
      final expectedUri = bundle['primaryUri'] as String;

      for (final theme in QrVisualTheme.all) {
        final pngPath = await tester.runAsync(
          () => renderQrSharePngCard(bundle, theme: theme),
        );
        expect(pngPath, isNotNull, reason: 'Failed rendering theme ${theme.id}');
        final f = File(pngPath!);
        try {
          final decoded = bridge.decodeQrImageDetailed(pngPath);
          expect(
            decoded.error,
            isNull,
            reason: 'Theme ${theme.id} failed decode: ${decoded.error}',
          );
          expect(
            decoded.payloads,
            contains(expectedUri),
            reason: 'Theme ${theme.id} decoded unexpected URI',
          );
        } finally {
          if (f.existsSync()) f.deleteSync();
        }
      }

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showQrShareSheet(ctx, initialBundle: bundle),
                  child: const Text('OpenThemedShare'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenThemedShare'));
      await tester.pumpAndSettle();

      for (final theme in QrVisualTheme.all) {
        final label = '${theme.glyph} ${theme.name}';
        final finder = find.text(label);
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
        expect(find.text(theme.tagline), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'Quick Share / AirDrop .parabola bundle export & inspect/import round-trip',
        (WidgetTester tester) async {
      final bridge = ParabolaBridge();
      String? sharedPath;
      String? sharedMime;
      String? importedCaseId;

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      ParabolaPlatformService.instance.nearbyShareLabelOverrideForTest =
          'AirDrop';
      ParabolaPlatformService.instance.shareNearbyOverride = (
        path, {
        mimeType,
        title,
        text,
      }) async {
        sharedPath = path;
        sharedMime = mimeType;
        return true;
      };

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        ParabolaPlatformService.instance.resetTestOverrides();
        if (sharedPath != null && File(sharedPath!).existsSync()) {
          File(sharedPath!).deleteSync();
        }
        final cid = importedCaseId;
        if (cid != null) {
          bridge.deleteCase(cid);
          for (final entry in bridge.listTrash()) {
            if (entry['caseId'] == cid) {
              final tid = entry['trashId'] as String?;
              if (tid != null) bridge.purgeTrashItem(tid);
            }
          }
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showQrShareSheet(
                    ctx,
                    fallbackTitle: '__nearby_bundle_test__',
                    chartInput: const {
                      'label': '__nearby_bundle_test__',
                      'role': 'natal',
                      'year': 1995,
                      'month': 4,
                      'day': 21,
                      'timeType': 'EXACT',
                      'timeStr': '09:30:00',
                      'locationName': 'Tokyo, Japan',
                      'timezone': 'Asia/Tokyo',
                      'lat': 35.6762,
                      'lon': 139.6503,
                      'hsys': 'W',
                    },
                  ),
                  child: const Text('OpenBundleShare'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenBundleShare'));
      await tester.pumpAndSettle();

      final nearbyBtn = find.byKey(const Key('nearby_share_bundle_btn'));
      expect(nearbyBtn, findsOneWidget);
      expect(find.text('AirDrop'), findsOneWidget);
      await tester.ensureVisible(nearbyBtn);
      await tester.pumpAndSettle();
      await tester.tap(nearbyBtn);
      await tester.pumpAndSettle();

      expect(sharedPath, isNotNull);
      expect(sharedPath, endsWith('.parabola'));
      expect(sharedMime, 'application/vnd.parabola+json');
      expect(File(sharedPath!).existsSync(), isTrue);

      final inspected = bridge.inspectShareBundleFileDetailed(sharedPath!);
      expect(inspected.error, isNull);
      expect(inspected.inspection?['status'], 'ready');
      expect(inspected.inspection?['title'], '__nearby_bundle_test__');

      final imported =
          bridge.importShareBundleFileDetailed(path: sharedPath!);
      expect(imported.error, isNull);
      importedCaseId = imported.caseData?['id'] as String?;
      expect(importedCaseId, isNotNull);
      expect(imported.caseData?['title'], '__nearby_bundle_test__');
    });

    testWidgets(
        'ChartViewScreen renders 2-column desktop stage at 1280x800 and vertical mobile layout at 360x800',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        ParabolaPlatformService.instance.resetTestOverrides();
        await tester.runAsync(() => CastSessionService.instance.resetForTest());
      });

      final routeArgs = {
        'name': 'Desktop Stage Test',
        'date': '1998-05-11',
        'time': '05:00:00',
        'location': 'Fairfax, VA',
        'chartData': {
          'jdUt': 2450944.875,
          'lat': 38.84622,
          'lon': -77.30637,
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (ctx) => Navigator(
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: RouteSettings(arguments: routeArgs),
                builder: (_) => const ChartViewScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (ParabolaBridge.isAvailable) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
      }

      expect(
        find.byKey(const Key('chart_desktop_wide_layout')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chart_cast_btn')), findsOneWidget);
      expect(find.byKey(const Key('chart_embedded_timeline_scrubber')),
          findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(360, 800);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('chart_desktop_wide_layout')), findsNothing);
      expect(find.byKey(const Key('chart_cast_btn')), findsNothing); // in the techniques menu on phones
      expect(find.byKey(const Key('chart_embedded_timeline_scrubber')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'External Display Cast turns 360x800 phone into remote, renders WideStageScreen at 1920x1080, and serves LAN HTTP stage',
        (WidgetTester tester) async {
      ParabolaFeatureGates.debugOverrideCastingEnabled = true;
      addTearDown(ParabolaFeatureGates.resetForTest);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;

      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        ParabolaPlatformService.instance.resetTestOverrides();
        await tester.runAsync(() => CastSessionService.instance.resetForTest());
      });

      // 1) Simulate external display attachment on a phone screen
      await tester.pumpWidget(const ParabolaApp());
      await tester.pump(const Duration(milliseconds: 50));

      ParabolaPlatformService.instance.debugEmitExternalDisplay(
        const ExternalDisplayStatus(
          connected: true,
          routeName: 'Living Room Apple TV',
          width: 1920,
          height: 1080,
          transport: 'airplay',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const Key('parabola_remote_control_view')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cast_remote_trackpad')), findsOneWidget);
      expect(find.text('Living Room Apple TV'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('cast_mode_globe')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(CastSessionService.instance.state.viewMode, 'acg_globe');

      await tester.tap(find.byKey(const Key('cast_peek_phone_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.byKey(const Key('parabola_remote_control_view')),
        findsNothing,
      );
      expect(find.byKey(const Key('cast_active_banner')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2) Render WideStageScreen at 1920x1080 across Chart, Globe & Night Sky modes
      tester.view.physicalSize = const Size(1920, 1080);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const WideStageScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      for (final mode in ['chart', 'acg_globe', 'planetarium_sky']) {
        CastSessionService.instance.setMode(mode);
        await tester.pump();
        expect(find.byKey(const Key('wide_stage_screen')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // 3) Verify Pure-Dart LAN HTTP Stage Server GET / and GET /state over real loopback TCP
      await tester.runAsync(() async {
        Future<({int statusCode, String body})> rawHttpGet(Uri uri) async {
          final sock = await Socket.connect(uri.host, uri.port);
          try {
            sock.write(
              'GET ${uri.path.isEmpty ? '/' : uri.path} HTTP/1.0\r\n'
              'Host: ${uri.host}:${uri.port}\r\n'
              'Connection: close\r\n\r\n',
            );
            await sock.flush();
            final raw = await utf8.decodeStream(sock);
            final sep = raw.indexOf('\r\n\r\n');
            final head = sep >= 0 ? raw.substring(0, sep) : raw;
            final body = sep >= 0 ? raw.substring(sep + 4) : '';
            final code = int.tryParse(head.split('\r\n').first.split(' ')[1]) ?? 0;
            return (statusCode: code, body: body);
          } finally {
            await sock.close();
          }
        }

        final urlStr = await CastSessionService.instance.startLanStageServer(
          bindAddress: InternetAddress.loopbackIPv4,
        );
        expect(urlStr, isNotNull);
        final baseUri = Uri.parse(urlStr!);
        try {
          final htmlRes = await rawHttpGet(baseUri);
          expect(htmlRes.statusCode, HttpStatus.ok);
          expect(htmlRes.body, contains('PARABOLA WIDE STAGE'));

          final stateRes = await rawHttpGet(baseUri.resolve('state'));
          expect(stateRes.statusCode, HttpStatus.ok);
          // Without the session token the server reveals nothing.
          final noToken = await rawHttpGet(baseUri.resolve('/state'));
          expect(noToken.statusCode, HttpStatus.notFound);
          final decoded = jsonDecode(stateRes.body) as Map<String, dynamic>;
          expect(decoded['viewMode'], isNotNull);
        } finally {
          await CastSessionService.instance.stopLanStageServer();
        }
      });
    });
  });

  group('Cash App sponsorship, Wide Stage fixes & mDNS Chromecast discovery', () {
    testWidgets(
        'Cash App \$horrorpunkwizard renders in SupportParabolaSheet and opens cash.app',
        (WidgetTester tester) async {
      ParabolaPlatformService.instance.resetTestOverrides();
      addTearDown(() {
        ParabolaPlatformService.instance.resetTestOverrides();
      });

      String? launchedUrl;
      ParabolaPlatformService.instance.openExternalUrlOverride = (url) async {
        launchedUrl = url;
        return true;
      };

      expect(
        SupportService.defaultSupportLinks.any(
          (l) =>
              l.id == 'cashapp' &&
              l.handle == r'$horrorpunkwizard' &&
              l.url == r'https://cash.app/$horrorpunkwizard',
        ),
        isTrue,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showSupportParabolaSheet(ctx),
                  child: const Text('Open Support'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Support'));
      await tester.pumpAndSettle();

      final cashAppBtn = find.byKey(const Key('sponsor_cashapp_btn'));
      expect(cashAppBtn, findsOneWidget);
      expect(find.text(r'$horrorpunkwizard'), findsOneWidget);

      await tester.ensureVisible(cashAppBtn);
      await tester.tap(cashAppBtn);
      await tester.pumpAndSettle();

      expect(launchedUrl, r'https://cash.app/$horrorpunkwizard');
      expect(tester.takeException(), isNull);
    });

    test('MdnsCastScanner parses RFC 1035/6763 Chromecast PTR+SRV+TXT+A response',
        () {
      List<int> encodeName(String fqdn) {
        final b = <int>[];
        for (final label in fqdn.split('.')) {
          final bytes = utf8.encode(label);
          b.add(bytes.length);
          b.addAll(bytes);
        }
        b.add(0);
        return b;
      }

      List<int> rr(String name, int type, List<int> rdata) {
        final b = <int>[...encodeName(name)];
        b.addAll([(type >> 8) & 0xFF, type & 0xFF]); // TYPE
        b.addAll([0x00, 0x01]); // CLASS IN
        b.addAll([0x00, 0x00, 0x00, 0x78]); // TTL 120
        b.addAll([(rdata.length >> 8) & 0xFF, rdata.length & 0xFF]);
        b.addAll(rdata);
        return b;
      }

      final svcType = '_googlecast._tcp.local';
      final instance = 'Chromecast-HD-cc123._googlecast._tcp.local';
      final targetHost = 'chromecast-hd.local';

      final pkt = <int>[
        0x00, 0x00, 0x84, 0x00, // Response flags
        0x00, 0x00, // QDCOUNT=0
        0x00, 0x04, // ANCOUNT=4
        0x00, 0x00, 0x00, 0x00, // NSCOUNT=0, ARCOUNT=0
        // 1. PTR
        ...rr(svcType, 12, encodeName(instance)),
        // 2. SRV (port 8009 -> 0x1F49)
        ...rr(instance, 33, [0, 0, 0, 0, 0x1F, 0x49, ...encodeName(targetHost)]),
        // 3. TXT
        ...rr(
          instance,
          16,
          [
            for (final s in ['id=cc123', 'fn=Living Room TV', 'md=Chromecast HD'])
              ...([s.length, ...utf8.encode(s)]),
          ],
        ),
        // 4. A record (192.168.1.77)
        ...rr(targetHost, 1, [192, 168, 1, 77]),
      ];

      final parsed = MdnsCastScanner.parsePacket(Uint8List.fromList(pkt));
      final devices = parsed.buildDevices();
      expect(devices, hasLength(1));
      expect(devices.first.name, 'Living Room TV');
      expect(devices.first.model, 'Chromecast HD');
      expect(devices.first.host, '192.168.1.77');
      expect(devices.first.port, 8009);
      expect(devices.first.protocol, 'chromecast');
      expect(devices.first.id, 'cc123');
    });

    testWidgets(
        'WideStageScreen renders positioned planet glyphs, lon degrees & bodyA/bodyB aspects; CastConnectSheet shows discovered Chromecast',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        ParabolaPlatformService.instance.resetTestOverrides();
        await CastSessionService.instance.resetForTest();
      });

      final snap = CastStageSnapshot(
        connected: true,
        transport: 'simulated_tv',
        deviceName: 'Living Room TV',
        title: 'Stage Wheel Repair Check',
        subtitle: 'London, UK',
        jdUt: 2451545.0,
        cusps: [
          0.0, 15.0, 45.0, 75.0, 105.0, 135.0, 165.0,
          195.0, 225.0, 255.0, 285.0, 315.0, 345.0,
        ],
        planets: [
          {
            'id': 0,
            'name': 'Sun',
            'lon': 280.5,
            'house': 10,
            'isRetrograde': false,
          },
          {
            'id': 1,
            'name': 'Moon',
            'lon': 160.25,
            'house': 5,
            'isRetrograde': false,
          },
        ],
        aspects: [
          {
            'bodyA': 'Sun',
            'bodyB': 'Moon',
            'aspectName': 'Trine',
            'orbDeg': 1.2,
          },
        ],
        lots: [
          {'name': 'Fortune', 'lon': 255.0},
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: WideStageScreen(snapshotOverride: snap),
        ),
      );
      await tester.pumpAndSettle();

      // Planet glyphs on the wheel + longitude in sidebar (NOT 0°00' Aries)
      expect(find.byKey(const Key('stage_wheel_glyph_0')), findsOneWidget);
      expect(find.byKey(const Key('stage_wheel_glyph_1')), findsOneWidget);
      expect(find.textContaining("10°30'"), findsOneWidget);
      expect(find.textContaining('Sun trine Moon'), findsOneWidget);
      expect(find.text('1.2°'), findsOneWidget);
      expect(find.textContaining('Fortune:'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // CastConnectSheet lists discovered Chromecast devices from platform + mDNS
      ParabolaPlatformService.instance.mobileNativeOverrideForTest = true;
      ParabolaFeatureGates.debugOverrideCastingEnabled = true;
      addTearDown(() {
        ParabolaFeatureGates.resetForTest();
        ParabolaPlatformService.instance.resetTestOverrides();
      });

      ParabolaPlatformService.instance.discoverCastDevicesOverride =
          ({int timeoutMs = 2200}) async => const [
                DiscoveredCastDevice(
                  id: 'studio-cast-1',
                  name: 'Studio Chromecast',
                  model: 'Chromecast Ultra',
                  host: '192.168.1.99',
                  port: 8009,
                  protocol: 'chromecast',
                ),
              ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showCastConnectSheet(ctx),
                  child: const Text('Open Cast'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Cast'));
      await tester.pumpAndSettle();

      expect(find.text('Studio Chromecast'), findsOneWidget);
      expect(find.textContaining('Chromecast Ultra • 192.168.1.99:8009'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'LAN HTTP receiver serves repaired p.lon SVG wheel HTML & populated /state',
        (WidgetTester tester) async {
      await tester.runAsync(() async {
        Future<({int statusCode, String body})> rawHttpGet(Uri uri) async {
          final sock = await Socket.connect(uri.host, uri.port);
          try {
            sock.write(
              'GET ${uri.path.isEmpty ? '/' : uri.path} HTTP/1.0\r\n'
              'Host: ${uri.host}:${uri.port}\r\n'
              'Connection: close\r\n\r\n',
            );
            await sock.flush();
            final raw = await utf8.decodeStream(sock);
            final sep = raw.indexOf('\r\n\r\n');
            final head = sep >= 0 ? raw.substring(0, sep) : raw;
            final body = sep >= 0 ? raw.substring(sep + 4) : '';
            final code = int.tryParse(head.split('\r\n').first.split(' ')[1]) ?? 0;
            return (statusCode: code, body: body);
          } finally {
            await sock.close();
          }
        }

        await CastSessionService.instance.resetForTest();
        final url = await CastSessionService.instance.startLanStageServer(
          bindAddress: InternetAddress.loopbackIPv4,
        );
        expect(url, isNotNull);
        final baseUri = Uri.parse(url!);
        try {
          final htmlRes = await rawHttpGet(baseUri);
          expect(htmlRes.statusCode, HttpStatus.ok);
          expect(htmlRes.body, contains('computeSpreadLongitudes'));
          expect(htmlRes.body, contains('obj.lon'));
          expect(htmlRes.body, contains('renderZrTable'));

          final stateRes = await rawHttpGet(baseUri.resolve('state'));
          expect(stateRes.statusCode, HttpStatus.ok);
          final stateJson = jsonDecode(stateRes.body) as Map<String, dynamic>;
          if (ParabolaBridge.isAvailable) {
            expect((stateJson['planets'] as List), isNotEmpty);
            expect(
                (stateJson['cusps'] as List).length, greaterThanOrEqualTo(13));
          }
        } finally {
          await CastSessionService.instance.stopLanStageServer();
        }
      });
    });
  });
}

Uint8List _encodeQrRowsToGrayscalePng(List<String> rows) {
  final n = rows.length;
  const margin = 4;
  const scale = 8;
  final size = (n + margin * 2) * scale;
  final raw = BytesBuilder(copy: false);
  for (var py = 0; py < size; py++) {
    raw.addByte(0x00); // filter: None
    final modY = (py ~/ scale) - margin;
    final rowStr = (modY >= 0 && modY < n) ? rows[modY] : null;
    for (var px = 0; px < size; px++) {
      final modX = (px ~/ scale) - margin;
      final isDark = rowStr != null &&
          modX >= 0 &&
          modX < rowStr.length &&
          rowStr[modX] == '1';
      raw.addByte(isDark ? 0x00 : 0xFF);
    }
  }
  final idatData = Uint8List.fromList(zlib.encode(raw.toBytes()));
  final ihdrData = ByteData(13)
    ..setUint32(0, size)
    ..setUint32(4, size)
    ..setUint8(8, 8) // 8-bit grayscale
    ..setUint8(9, 0) // color type: grayscale
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);

  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(_pngChunk('IHDR', ihdrData.buffer.asUint8List()))
    ..add(_pngChunk('IDAT', idatData))
    ..add(_pngChunk('IEND', Uint8List(0)));
  return out.toBytes();
}

Uint8List _pngChunk(String type, Uint8List data) {
  final typeBytes = type.codeUnits;
  final crcInput = BytesBuilder(copy: false)
    ..add(typeBytes)
    ..add(data);
  final crc = _crc32(crcInput.toBytes());
  final header = ByteData(4)..setUint32(0, data.length);
  final footer = ByteData(4)..setUint32(0, crc);
  return (BytesBuilder(copy: false)
        ..add(header.buffer.asUint8List())
        ..add(typeBytes)
        ..add(data)
        ..add(footer.buffer.asUint8List()))
      .toBytes();
}

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? ((crc >>> 1) ^ 0xEDB88320) : (crc >>> 1);
    }
  }
  return crc ^ 0xFFFFFFFF;
}

class _TestMockPlanetariumStrategy implements PlanetariumRenderStrategy {
  @override
  String get id => 'mock_planetarium';

  @override
  String get displayName => 'Mock Shader Strategy';

  @override
  String get description => 'Pluggable strategy verification mock';

  @override
  Widget buildViewport({
    required PlanetariumScene scene,
    required PlanetariumMode mode,
    required PlanetariumCameraState camera,
    required PlanetariumDisplayOptions options,
    required String? selectedTargetId,
    required String? hoveredTargetId,
    void Function(PlanetariumHit? hit, Offset localPos)? onHover,
    void Function(PlanetariumHit? hit)? onTap,
  }) {
    return const ColoredBox(
      color: Color(0xFF060916),
      child: Center(child: Text('MOCK STRATEGY ACTIVE')),
    );
  }

  @override
  PlanetariumHit? hitTest({
    required Size size,
    required Offset localPosition,
    required PlanetariumScene scene,
    required PlanetariumMode mode,
    required PlanetariumCameraState camera,
    required PlanetariumDisplayOptions options,
  }) =>
      null;
}
