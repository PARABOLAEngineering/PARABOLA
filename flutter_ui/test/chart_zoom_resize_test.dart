import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/chart_zoom_resize_frame.dart';

void main() {
  for (final size in [const Size(360, 800), const Size(1280, 800)]) {
    testWidgets(
      'ChartZoomResizeFrame zooms, resizes, resets & supports split handle cleanly at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: ChartViewScreen(
              initialArgs: {
                'label': 'Zoom & Resize Chart',
                'type': 'natal',
                'location': 'New Delhi, India',
                'hasLocation': true,
                'hasHouses': true,
                'hsys': 'W',
                'siderealAyanamsa': 1,
                if (!ParabolaBridge.isAvailable)
                  'initialDashaTimeline': {
                    'system': 'vimshottari',
                    'systemLabel': 'Vimshottari (120y)',
                    'ayanamsaName': 'Lahiri',
                    'birthBalanceDisplay': 'Moon 4y 2m',
                    'mahadashas': const [],
                    'active': {'summaryLine': 'Moon / Mars / Rahu'},
                  },
                'chartData': const {
                  'jdUt': 2451545.0,
                  'lat': 28.6139,
                  'lon': 77.2090,
                  'hsys': 'W',
                  'siderealAyanamsa': 1,
                },
              },
            ),
          ),
        );
        await tester.pump();
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(find.byKey(const Key('chart_zoom_in_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_zoom_out_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_zoom_reset_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_size_smaller_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_size_larger_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_resize_grip')), findsOneWidget);

        // Zoom in -> 135%
        await tester.tap(find.byKey(const Key('chart_zoom_in_btn')));
        await tester.pump();
        expect(find.textContaining('135%'), findsOneWidget);

        // Size smaller -> shrinks effective px label
        final beforeText =
            tester.widget<Text>(find.descendant(of: find.byKey(const Key('chart_zoom_reset_btn')), matching: find.byType(Text))).data!;
        await tester.tap(find.byKey(const Key('chart_size_smaller_btn')));
        await tester.pump();
        final afterText =
            tester.widget<Text>(find.descendant(of: find.byKey(const Key('chart_zoom_reset_btn')), matching: find.byType(Text))).data!;
        expect(afterText, isNot(equals(beforeText)));

        // Drag resize grip
        await tester.drag(find.byKey(const Key('chart_resize_grip')), const Offset(0, -24));
        await tester.pump();

        // Reset restores 100%
        await tester.tap(find.byKey(const Key('chart_zoom_reset_btn')));
        await tester.pump();
        expect(find.textContaining('100%'), findsOneWidget);

        // Desktop split handle exists and drags cleanly on wide desktop layout
        if (size.width >= 900) {
          final splitHandle = find.byKey(const Key('chart_desktop_split_handle'));
          expect(splitHandle, findsOneWidget);
          await tester.drag(splitHandle, const Offset(60, 0));
          await tester.pump();
        }

        // Works equally on North Indian Vedic Square chart
        final northBtn = find.byKey(const Key('chart_style_vedic_north'));
        if (northBtn.evaluate().isNotEmpty) {
          await tester.tap(northBtn);
          await tester.pump();
          expect(find.byKey(const Key('chart_zoom_in_btn')), findsOneWidget);
        }

        expect(tester.takeException(), isNull);
      },
    );
  }

  /// Puts two fingers 160 px apart on the chart, moves them, and lifts.
  Future<void> twoFingers(WidgetTester tester, Offset Function(double t) arm) async {
    final c = tester.getCenter(find.byType(InteractiveViewer));
    final a = await tester.startGesture(c + arm(0), pointer: 1);
    final b = await tester.startGesture(c - arm(0), pointer: 2);
    for (var i = 1; i <= 12; i++) {
      await a.moveTo(c + arm(i / 12));
      await b.moveTo(c - arm(i / 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  }

  testWidgets('two fingers turning the chart twist it; spreading them zooms',
      (tester) async {
    var starts = 0, ends = 0;
    var turned = 0.0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ChartZoomResizeFrame(
          baseSize: 400,
          builder: (_) => const ColoredBox(color: Colors.black),
          onTwistStart: () => starts++,
          onTwistUpdate: (r) => turned = r,
          onTwistEnd: () => ends++,
        ),
      ),
    ));

    await twoFingers(
        tester, (t) => Offset(80 * math.cos(1.2 * t), 80 * math.sin(1.2 * t)));
    expect((starts, ends), (1, 1));
    expect(turned, greaterThan(0.8)); // clockwise, less the slop
    expect(find.textContaining('100%'), findsOneWidget);

    await twoFingers(tester, (t) => Offset(80 + 80 * t, 0));
    expect(starts, 1);
    expect(find.textContaining('100%'), findsNothing);
  });

  testWidgets('twisting the wheel winds the chart on a wall-sized window',
      (tester) async {
    tester.view.physicalSize = const Size(3840, 2160);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      onGenerateRoute: buildParabolaRoute,
      home: const ChartViewScreen(initialArgs: {
        'label': 'Twist',
        'type': 'natal',
        'hasLocation': true,
        'hasHouses': true,
        'hsys': 'W',
        'chartData': {'jdUt': 2451545.0, 'lat': 28.6139, 'lon': 77.2090, 'hsys': 'W'},
      }),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.getSize(find.byType(InteractiveViewer).first).width, greaterThan(1200));
    final dynamic state = tester.state(find.byType(ChartViewScreen));
    final before = state.windingForTest.currentJd as double;
    final c = tester.getCenter(find.byType(InteractiveViewer).first);
    Offset arm(double t) => Offset.fromDirection(-1.5 * t + 0.3, 60);
    final a = await tester.startGesture(c + arm(0), pointer: 1);
    final b = await tester.startGesture(c - arm(0), pointer: 2);
    for (var i = 1; i <= 12; i++) {
      await a.moveTo(c + arm(i / 12));
      await b.moveTo(c - arm(i / 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 400));
    // Anticlockwise is forward on the zodiac; about 75 degrees of Moon.
    final days = (state.windingForTest.currentJd as double) - before;
    expect(days, inInclusiveRange(3.5, 7.5));
  }, skip: !ParabolaBridge.isAvailable);
}
