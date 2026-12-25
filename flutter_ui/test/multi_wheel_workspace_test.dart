import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/multi_wheel_workspace_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  testWidgets('multi-wheel: 6 wheels at 1400x900, layout 2, shared scrubber',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(
      onGenerateRoute: buildParabolaRoute,
      home: MultiWheelWorkspaceScreen(),
    ));
    await tester.pump();

    await tester.tap(find.byKey(const Key('multi_wheel_layout_6')));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(Key('multi_wheel_slot_$i')), findsOneWidget);
    }
    expect(tester.takeException(), isNull);

    if (ParabolaBridge.isAvailable) {
      // Let the isolate casts finish, then confirm every slot drew a wheel.
      for (var t = 0; t < 60; t++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
        if (List.generate(6, (i) => find.byKey(Key('multi_wheel_paint_$i')))
                .every((f) => f.evaluate().isNotEmpty)) {
          break;
        }
      }
      // Natal, transits, progressed, solar return, natal, transits.
      for (var i = 0; i < 6; i++) {
        expect(find.byKey(Key('multi_wheel_paint_$i')), findsOneWidget);
      }
      final label = tester
          .getSemantics(find.byKey(const Key('multi_wheel_tap_0')))
          .label;
      expect(label, contains('Natal'));
      expect(label, contains('Sun'));
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.byKey(const Key('multi_wheel_layout_2')));
    await tester.pump();
    expect(find.byKey(const Key('multi_wheel_slot_1')), findsOneWidget);
    expect(find.byKey(const Key('multi_wheel_slot_2')), findsNothing);

    // Slot 1 defaults to transits and follows the shared moment.
    String transitDate() => tester
        .widget<Text>(find.byKey(const Key('multi_wheel_slot_date_1')))
        .data!;
    final before = transitDate();
    await tester.drag(find.byKey(const Key('multi_wheel_scrubber')), const Offset(300, 0));
    await tester.pump();
    expect(transitDate(), isNot(before));

    final afterDrag = transitDate();
    await tester.tap(find.byKey(const Key('multi_wheel_forward_year')));
    await tester.pump();
    expect(transitDate(), isNot(afterDrag));
    expect(tester.takeException(), isNull);

    // Let in-flight casts settle so no isolate outlives the test.
    if (ParabolaBridge.isAvailable) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
      await tester.pump();
    }
  });

  testWidgets('natal, transits, progressed and solar return all work in the actual sky', (tester) async {
    if (!ParabolaBridge.isAvailable) return;
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = AppThemeController.instance;
    c.updateDefaultChartSettings(c.defaultChartSettings.copyWith(zodiacMode: 'actual_sky'), persistToRust: false);
    await tester.pumpWidget(const MaterialApp(
        onGenerateRoute: buildParabolaRoute, home: MultiWheelWorkspaceScreen()));
    await tester.pump();
    final paints = [for (var i = 0; i < 4; i++) find.byKey(Key('multi_wheel_paint_$i'))];
    for (var t = 0; t < 60 && !paints.every((f) => f.evaluate().isNotEmpty); t++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    for (final f in paints) {
      final w = tester.widget<CustomPaint>(f).painter! as ChartWheelPainter;
      expect(w.constellations, hasLength(13));
    }
    expect(tester.takeException(), isNull);
  });

  test('a solar return of the actual sky brings the Sun back to its place among the stars', () async {
    if (!ParabolaBridge.isAvailable) return;
    Future<double> returnJd(int? aya) async {
      final r = await ParabolaBridge().getPlanetaryReturn(
          birthJdUt: 2433282.5, afterJdUt: 2433282.5 + 50 * 365.25 - 30, lat: 0, lon: 0, bodyId: 0, siderealAyanamsa: aya);
      return ((r['report'] as Map)['returnJdUt'] as num).toDouble();
    }

    // Fifty years of precession is about 0.70 degrees, or 0.71 days of the Sun's motion.
    expect(await returnJd(18) - await returnJd(null), closeTo(0.7, 0.05));
  });
}
