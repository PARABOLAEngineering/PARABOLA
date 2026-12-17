import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/services/case_tab_session.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/winding_controller.dart';
import 'package:flutter_ui/icons/parabola_icons.dart';

void main() {
  group('Smooth Watch-Hand Planet Winding & House Normalization', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
    });

    ChartWheelPainter findWheelPainter(WidgetTester tester) {
      for (final cp in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
        if (cp.painter is ChartWheelPainter) {
          return cp.painter! as ChartWheelPainter;
        }
      }
      throw StateError('ChartWheelPainter not mounted');
    }

    Rect findWheelRect(WidgetTester tester) {
      return tester.getRect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ChartWheelPainter,
        ),
      );
    }

    Future<void> pumpChartReady(WidgetTester tester) async {
      await tester.pump();
      for (var i = 0; i < 25; i++) {
        if (find.byKey(const Key('chart_planet_glyph_1')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('chart_planet_glyph_1')), findsOneWidget);
    }

    Offset pointOnOrbit(Offset center, double theta0Rad, double r, double ccwDeg) {
      // Wheel canvas decreases atan2 angle when moving CCW in ecliptic longitude.
      final theta = theta0Rad - ccwDeg * math.pi / 180.0;
      return Offset(
        center.dx + r * math.cos(theta),
        center.dy + r * math.sin(theta),
      );
    }

    double readOverlayJd(WidgetTester tester) {
      final overlay = find.byKey(const ValueKey('winding_overlay'));
      expect(overlay, findsOneWidget);
      final texts = tester.widgetList<Text>(
        find.descendant(of: overlay, matching: find.byType(Text)),
      );
      final rx = RegExp(r'\(JD ([0-9.-]+)\)');
      for (final t in texts) {
        final m = rx.firstMatch(t.data ?? '');
        if (m != null) {
          return double.parse(m.group(1)!);
        }
      }
      throw StateError('JD readout not found in _WindingOverlay');
    }

    Widget buildHarness() {
      return MaterialApp(
        theme: AppTheme.themeData,
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute(
            settings: const RouteSettings(
              arguments: {
                'label': 'Greenwich Reference',
                'location': 'Greenwich, UK',
                'chartData': {
                  'jdUt': 2451545.0, // 2000-01-01 12:00 UTC
                  'lat': 51.4779,
                  'lon': -0.0015,
                  'hsys': 'P',
                },
              },
            ),
            builder: (_) => const ChartViewScreen(),
          ),
        ),
      );
    }

    testWidgets(
      '1. Dragging Moon holds zodiac orientation stationary, fades houses, and lets angles float like watch hands',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildHarness());
        await pumpChartReady(tester);

        final p0 = findWheelPainter(tester);
        expect(p0.houseOpacity, 1.0);
        expect(p0.watchHandOpacity, 0.0);
        expect(p0.spreadFactor, 1.0);
        final initialAnchor = p0.wheelAnchorLon ?? p0.ascOverride!;
        final initialMoonLon = (p0.planets[1]['lon'] as num).toDouble();

        final wheelCenter = findWheelRect(tester).center;
        final moonStart = tester.getCenter(
          find.byKey(const Key('chart_planet_glyph_1')),
        );
        final vec0 = moonStart - wheelCenter;
        final theta0 = math.atan2(vec0.dy, vec0.dx);
        final orbitR = vec0.distance;

        final gesture = await tester.startGesture(moonStart);
        await tester.pump(const Duration(milliseconds: 16));

        // Sweep +73 deg CCW (~5.54 days -> ASC rotates >150 deg) in 14 smooth frames
        const steps = 14;
        const totalDeg = 73.0;
        for (var s = 1; s <= steps; s++) {
          final deg = totalDeg * s / steps;
          await gesture.moveTo(pointOnOrbit(wheelCenter, theta0, orbitR, deg));
          await tester.pump(const Duration(milliseconds: 16));

          final mid = findWheelPainter(tester);
          // Wheel orientation stays strictly locked to initialAnchor during entire drag
          expect(
            mid.wheelAnchorLon,
            closeTo(initialAnchor, 1e-6),
          );
        }

        final pEndDrag = findWheelPainter(tester);
        expect(pEndDrag.draggingPlanetIndex, 1);
        expect(pEndDrag.houseOpacity, lessThan(0.05));
        expect(pEndDrag.watchHandOpacity, greaterThan(0.95));
        expect(pEndDrag.spreadFactor, lessThan(0.05));

        final movedAscDiff =
            signedAngleDiffDeg(initialAnchor, pEndDrag.ascOverride!).abs();
        expect(movedAscDiff, greaterThan(25.0));

        final finalMoonLon = (pEndDrag.planets[1]['lon'] as num).toDouble();
        expect(
          signedAngleDiffDeg(initialMoonLon, finalMoonLon),
          greaterThan(55.0),
        );

        await gesture.up();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Reversing direction across signs winds linearly and reversibly without orbit/ingress jumps',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildHarness());
        await pumpChartReady(tester);

        final p0 = findWheelPainter(tester);
        expect(p0.planets[4]['name'], 'Mars');

        final wheelCenter = findWheelRect(tester).center;
        final marsStart = tester.getCenter(
          find.byKey(const Key('chart_planet_glyph_4')),
        );
        final vec0 = marsStart - wheelCenter;
        final theta0 = math.atan2(vec0.dy, vec0.dx);
        final orbitR = vec0.distance;

        final gesture = await tester.startGesture(marsStart);
        await tester.pump(const Duration(milliseconds: 16));

        // Cross touch slop cleanly (10 deg along orbit ~> 27px), wait for AnimatedSwitcher
        await gesture.moveTo(pointOnOrbit(wheelCenter, theta0, orbitR, 10.0));
        await tester.pump(const Duration(milliseconds: 200));

        final forwardJds = <double>[readOverlayJd(tester)];
        const steps = 9;
        for (var s = 2; s <= steps + 1; s++) {
          await gesture.moveTo(
            pointOnOrbit(wheelCenter, theta0, orbitR, s * 10.0),
          );
          await tester.pump(const Duration(milliseconds: 16));
          forwardJds.add(readOverlayJd(tester));
        }

        // Verify strictly monotonic linear forward progression with no wild jumps
        final forwardStepDeltas = <double>[];
        for (var i = 1; i < forwardJds.length; i++) {
          final dt = forwardJds[i] - forwardJds[i - 1];
          expect(dt, greaterThan(10.0), reason: 'Forward step $i stalled');
          forwardStepDeltas.add(dt);
        }
        // Step sizes across equal circular arcs remain uniform
        final meanFwd =
            forwardStepDeltas.reduce((a, b) => a + b) / forwardStepDeltas.length;
        for (final dt in forwardStepDeltas) {
          expect(
            (dt - meanFwd).abs(),
            lessThan(meanFwd * 0.15),
            reason: 'Detected discontinuous jump in forward Mars drag',
          );
        }

        // Reverse smoothly CW back to the exact pan-engagement angle (10.0 deg)
        final reverseJds = <double>[forwardJds.last];
        for (var s = steps; s >= 1; s--) {
          await gesture.moveTo(
            pointOnOrbit(wheelCenter, theta0, orbitR, s * 10.0),
          );
          await tester.pump(const Duration(milliseconds: 16));
          reverseJds.add(readOverlayJd(tester));
        }

        for (var i = 1; i < reverseJds.length; i++) {
          final dt = reverseJds[i] - reverseJds[i - 1];
          expect(dt, lessThan(-10.0), reason: 'Reverse step $i failed');
        }
        expect(
          (reverseJds.last - forwardJds.first).abs(),
          lessThan(0.05),
          reason: 'Returning cursor along identical arc must invert JD linearly',
        );

        await gesture.up();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Release smoothly normalizes wheel anchor & fades houses back around planets without whiplash',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildHarness());
        await pumpChartReady(tester);

        final p0 = findWheelPainter(tester);
        final initialAnchor = p0.wheelAnchorLon ?? p0.ascOverride!;

        final wheelCenter = findWheelRect(tester).center;
        final moonStart = tester.getCenter(
          find.byKey(const Key('chart_planet_glyph_1')),
        );
        final vec0 = moonStart - wheelCenter;
        final theta0 = math.atan2(vec0.dy, vec0.dx);
        final orbitR = vec0.distance;

        final gesture = await tester.startGesture(moonStart);
        await tester.pump(const Duration(milliseconds: 16));
        for (var s = 1; s <= 14; s++) {
          await gesture.moveTo(
            pointOnOrbit(wheelCenter, theta0, orbitR, 73.0 * s / 14),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }

        final preRelease = findWheelPainter(tester);
        final targetAsc = preRelease.ascOverride!;
        final totalArc = signedAngleDiffDeg(initialAnchor, targetAsc).abs();
        expect(totalArc, greaterThan(25.0));

        // Release finger -> must start normalizing from initialAnchor without 1-frame snap
        await gesture.up();
        await tester.pump();
        final atRelease = findWheelPainter(tester);
        expect(atRelease.draggingPlanetIndex, isNull);
        expect(
          signedAngleDiffDeg(atRelease.wheelAnchorLon!, initialAnchor).abs(),
          lessThan(2.0),
          reason: 'Wheel must not snap in 1 frame on release',
        );

        // Mid-animation (~210ms of 420ms reverse): houses fading in & anchor smoothly rotating
        await tester.pump(const Duration(milliseconds: 210));
        final midRelease = findWheelPainter(tester);
        expect(midRelease.houseOpacity, inInclusiveRange(0.15, 0.85));
        expect(midRelease.spreadFactor, inInclusiveRange(0.15, 0.85));
        final distFromStart =
            signedAngleDiffDeg(initialAnchor, midRelease.wheelAnchorLon!).abs();
        final distToEnd =
            signedAngleDiffDeg(midRelease.wheelAnchorLon!, targetAsc).abs();
        expect(distFromStart, greaterThan(3.0));
        expect(distToEnd, greaterThan(3.0));

        // Settled (>420ms): houses normalized cleanly at 1.0 around planets
        await tester.pump(const Duration(milliseconds: 300));
        final settled = findWheelPainter(tester);
        expect(settled.houseOpacity, 1.0);
        expect(settled.spreadFactor, 1.0);
        expect(settled.watchHandOpacity, 0.0);
        expect(
          signedAngleDiffDeg(settled.wheelAnchorLon!, targetAsc).abs(),
          lessThan(1e-4),
        );
        expect(tester.takeException(), isNull);
      },
    );

    test(
      '4. WindingController.cancelDrag while not dragging never reverts to JD 0.0 (4700s BCE)',
      () async {
        const natalJd = 2448027.0; // 1990-05-15 12:00 UTC
        final ctrl = WindingController(
          currentJd: natalJd,
          lat: 40.7128,
          lon: -74.0060,
          hsys: 'W',
          hasLocation: true,
        );
        expect(ctrl.dragStartJd, natalJd);
        expect(ctrl.currentJd, natalJd);

        // Simulated tap-cancel before drag ever began must be a no-op.
        await ctrl.cancelDrag();
        expect(ctrl.currentJd, natalJd);
        expect(ctrl.dragStartJd, natalJd);

        // After commitDrag, a stray cancelDrag must preserve the committed wound JD.
        await ctrl.loadInitialChart();
        ctrl.beginDrag(1);
        ctrl.updateDragDelta(35.0);
        final woundJd = ctrl.currentJd;
        expect(woundJd, greaterThan(2448027.5));
        await ctrl.commitDrag();
        expect(ctrl.dragStartJd, woundJd);
        await ctrl.cancelDrag();
        expect(ctrl.currentJd, woundJd);
        ctrl.dispose();
      },
    );

    testWidgets(
      '5. Tapping and winding a natal birth chart keeps 1990 epoch instead of reverting to 4700s BCE',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const natalJd = 2448027.0; // 1990-05-15 12:00 UTC
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: const RouteSettings(
                  arguments: {
                    'label': 'Birth Chart 1990',
                    'type': 'natal',
                    'caseCategory': 'person',
                    'date': 'May 15, 1990',
                    'year': 1990,
                    'month': 5,
                    'day': 15,
                    'location': 'New York, NY',
                    'hasLocation': true,
                    'lat': 40.7128,
                    'lon': -74.0060,
                    'jd_ut': natalJd,
                    'hsys': 'W',
                    'sparseQuery': {
                      'year': 1990,
                      'month': 5,
                      'day': 15,
                      'timeType': 'EXACT',
                      'timeStr': '12:00:00',
                      'lat': 40.7128,
                      'lon': -74.0060,
                      'timezone': 'UTC',
                      'hsys': 'W',
                    },
                  },
                ),
                builder: (_) => const ChartViewScreen(),
              ),
            ),
          ),
        );
        await pumpChartReady(tester);

        // Tap Sun glyph (~24° Taurus on May 15, 1990 — unobstructed).
        // Even if tap wins over pan recognizer and fires onCancel, JD stays 1990.
        await tester.tap(find.byKey(const Key('chart_planet_glyph_0')));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.textContaining('1990'), findsWidgets);
        expect(find.textContaining('4713'), findsNothing);
        expect(find.textContaining('4712'), findsNothing);
        expect(find.textContaining('4714'), findsNothing);

        // Short sub-threshold pointer down+up (another gesture-cancel path).
        final sunCenter = tester.getCenter(
          find.byKey(const Key('chart_planet_glyph_0')),
        );
        final shortTouch = await tester.startGesture(sunCenter);
        await tester.pump(const Duration(milliseconds: 16));
        await shortTouch.moveBy(const Offset(2, 2));
        await tester.pump(const Duration(milliseconds: 16));
        await shortTouch.up();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.textContaining('4713'), findsNothing);
        expect(find.textContaining('4714'), findsNothing);

        // Now wind Sun forward across the wheel and verify JD stays around 1990.
        final wheelCenter = findWheelRect(tester).center;
        final vec0 = sunCenter - wheelCenter;
        final theta0 = math.atan2(vec0.dy, vec0.dx);
        final orbitR = vec0.distance;

        final gesture = await tester.startGesture(sunCenter);
        await tester.pump(const Duration(milliseconds: 16));
        for (var s = 1; s <= 6; s++) {
          await gesture.moveTo(
            pointOnOrbit(wheelCenter, theta0, orbitR, 42.0 * s / 6),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        final woundJd = readOverlayJd(tester);
        expect(woundJd, greaterThan(natalJd));
        expect(woundJd, lessThan(natalJd + 65.0));
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.textContaining('4713'), findsNothing);
        expect(find.textContaining('4712'), findsNothing);
        expect(find.textContaining('4714'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Wound Chart -> Outer Transit Ring & Save at Will', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
      CaseTabSessionManager.instance.resetForTest();
    });

    tearDown(() {
      CaseTabSessionManager.instance.resetForTest();
      AppThemeController.instance.resetForTest();
    });

    ChartWheelPainter findWheelPainter(WidgetTester tester) {
      for (final cp in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
        if (cp.painter is ChartWheelPainter) {
          return cp.painter! as ChartWheelPainter;
        }
      }
      throw StateError('ChartWheelPainter not mounted');
    }

    Future<void> pumpWindingIdle(WidgetTester tester) async {
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
    }

    Future<void> pumpChartReady(WidgetTester tester) async {
      await tester.pump();
      for (var i = 0; i < 25; i++) {
        if (find.byKey(const Key('chart_planet_glyph_1')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('chart_planet_glyph_1')), findsOneWidget);
    }

    for (final viewport in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'winding birth chart with transits allows pinning wound chart as outer ring and saving at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (WidgetTester tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          const natalJd = 2449884.0; // 1995-06-15 12:00 UTC
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute(
                  settings: const RouteSettings(
                    arguments: {
                      'label': 'Alice Natal',
                      'type': 'natal',
                      'caseId': 'case-wound-ring',
                      'caseTitle': 'Alice Case',
                      'chartId': 'chart-alice-natal',
                      'caseCategory': 'person',
                      'location': 'New York, NY',
                      'hasLocation': true,
                      'hasHouses': true,
                      'hsys': 'W',
                      'chartData': {
                        'jdUt': natalJd,
                        'lat': 40.7128,
                        'lon': -74.0060,
                        'hsys': 'W',
                      },
                    },
                  ),
                  builder: (_) => const ChartViewScreen(),
                ),
              ),
            ),
          );
          await pumpChartReady(tester);

          // Record natal Sun longitude
          final natalSunLon =
              (findWheelPainter(tester).planets[0]['lon'] as num).toDouble();

          // Toggle Transits ON
          final transitsBtn = find.byKey(const Key('chart_transits_toggle_btn'));
          await tester.ensureVisible(transitsBtn);
          await tester.tap(transitsBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byKey(const Key('chart_timeline_header')), findsOneWidget);

          // Wind forward by 1Y (~365.25 days)
          final step1Y = find.text('1Y');
          await tester.ensureVisible(step1Y);
          await tester.tap(step1Y);
          await tester.pump();
          final stepFwd = find.byIcon(PIcons.fast_forward_rounded);
          await tester.ensureVisible(stepFwd);
          await tester.tap(stepFwd);
          await pumpWindingIdle(tester);

          // Verify WOUND badge, + OUTER RING button, and existing derive/save button
          expect(find.text('WOUND'), findsOneWidget);
          final addOuterBtn =
              find.byKey(const Key('chart_add_wound_outer_ring_btn'));
          await tester.ensureVisible(addOuterBtn);
          expect(addOuterBtn, findsOneWidget);
          expect(find.byKey(const Key('chart_derive_wound_btn')), findsOneWidget);

          // Add wound chart as outer transit ring on original chart
          await tester.tap(addOuterBtn);
          await pumpWindingIdle(tester);

          // Inner wheel restored to original natal birth chart (Jun 15, 1995 + NATAL badge)
          expect(find.text('NATAL'), findsWidgets);
          expect(find.textContaining('Jun 15, 1995'), findsWidgets);
          expect(find.byKey(const Key('chart_pinned_transit_rings_banner')),
              findsOneWidget);

          // Wheel painter now has pinned wound chart in outerPlanets AND live transits in extraRings
          final layeredPainter = findWheelPainter(tester);
          expect(layeredPainter.outerPlanets, isNotEmpty);
          expect(layeredPainter.extraRings, isNotEmpty);
          final restoredInnerSunLon =
              (layeredPainter.planets[0]['lon'] as num).toDouble();
          expect(
            signedAngleDiffDeg(natalSunLon, restoredInnerSunLon).abs(),
            lessThan(0.5),
          );

          // Toggle Live Transits OFF -> pinned outer ring remains cleanly as 2-ring biwheel
          await tester.ensureVisible(transitsBtn);
          await tester.tap(transitsBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          final cleanBiwheelPainter = findWheelPainter(tester);
          expect(cleanBiwheelPainter.outerPlanets, isNotEmpty);
          expect(cleanBiwheelPainter.extraRings, isEmpty);

          // Save the pinned outer transit ring without touching PARABOLA_VAULT/
          String? persistedRole;
          String? persistedFormat;
          double? persistedJd;
          CaseTabSessionManager.instance.onPersistDerivedChartOverride = ({
            required String? caseId,
            required String? caseTitle,
            required String label,
            required Map<String, dynamic> chartInput,
            required Map<String, dynamic> chartArgs,
            String? derivedFromChartId,
            String? sourceFormat,
          }) async {
            persistedRole = chartInput['role'] as String?;
            persistedFormat = sourceFormat;
            persistedJd = (chartInput['jdUtOverride'] as num?)?.toDouble();
            return ChartTabEntry(
              tabId: 'mock_tab_1',
              label: label,
              caseId: caseId,
              caseTitle: caseTitle,
              chartId: 'saved_ring_chart_1',
              role: persistedRole ?? 'transit',
              isSaved: true,
              derivedFromChartId: derivedFromChartId,
              sourceFormat: sourceFormat,
              chartArgs: chartArgs,
            );
          };

          final saveRingBtn =
              find.byKey(const Key('chart_pinned_ring_save_btn_0'));
          await tester.ensureVisible(saveRingBtn);
          await tester.tap(saveRingBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          expect(persistedRole, 'transit');
          expect(persistedFormat, 'parabola_wound_transit_ring');
          expect(persistedJd, isNotNull);
          expect(persistedJd!, greaterThan(natalJd + 300.0));
          expect(
            find.descendant(
              of: find.byKey(const Key('chart_pinned_ring_save_btn_0')),
              matching: find.text('Saved'),
            ),
            findsOneWidget,
          );

          // Dismiss pinned outer ring cleanly
          final removeBtn =
              find.byKey(const Key('chart_pinned_ring_remove_btn_0'));
          await tester.ensureVisible(removeBtn);
          await tester.tap(removeBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          expect(find.byKey(const Key('chart_pinned_transit_rings_banner')),
              findsNothing);
          expect(findWheelPainter(tester).outerPlanets, isEmpty);
          await tester.tap(find.text('UNDO'));
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.byKey(const Key('chart_pinned_transit_rings_banner')),
              findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
