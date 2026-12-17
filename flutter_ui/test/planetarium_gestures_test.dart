import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';

Widget _app({bool disableAnimations = false}) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: const RouteSettings(name: '/planetarium', arguments: {}),
        builder: (_) => PlanetariumScreen(
          initialScene: PlanetariumScene.demoFallback(jdUt: 2451545.0),
        ),
      ),
    );

String _telemetry(WidgetTester tester) {
  final finder = find.textContaining(RegExp(r'^Az '));
  expect(finder, findsOneWidget);
  return tester.widget<Text>(finder).data!;
}

String _azimuth(String telemetry) =>
    RegExp(r'Az (-?\d+)°').firstMatch(telemetry)!.group(1)!;

String _lst(String telemetry) =>
    RegExp(r'LST (-?[\d.]+)°').firstMatch(telemetry)!.group(1)!;

Future<void> _fling(WidgetTester tester, Offset start) async {
  final g = await tester.startGesture(start);
  var t = Duration.zero;
  for (var i = 0; i < 4; i++) {
    t += const Duration(milliseconds: 16);
    await g.moveBy(const Offset(40, 0), timeStamp: t);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up(timeStamp: t + const Duration(milliseconds: 8));
  await tester.pump();
}

void main() {
  testWidgets('a one-finger fling coasts after release, then settles',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pump();

    final center = tester.getCenter(find.byType(PlanetariumScreen));
    await _fling(tester, center);

    final released = _telemetry(tester);
    var movedAfterRelease = false;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (_telemetry(tester) != released) movedAfterRelease = true;
    }
    expect(movedAfterRelease, isTrue,
        reason: 'momentum should keep panning after the finger lifts');

    // Friction runs down: the view must come to rest and stay there.
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final settled = _telemetry(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(_telemetry(tester), settled);
  });

  testWidgets('with animations disabled a fling stops on release',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(disableAnimations: true));
    await tester.pump();

    final center = tester.getCenter(find.byType(PlanetariumScreen));
    await _fling(tester, center);

    final released = _telemetry(tester);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_telemetry(tester), released);
  });

  testWidgets('a two-finger twist winds the moment and leaves azimuth alone',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pump();

    final before = _telemetry(tester);
    final center = tester.getCenter(find.byType(PlanetariumScreen));
    const r = 70.0;
    final g1 = await tester.startGesture(center + const Offset(0, r), pointer: 1);
    final g2 = await tester.startGesture(center + const Offset(0, -r), pointer: 2);
    await tester.pump();

    var t = Duration.zero;
    const steps = 12;
    const totalRad = 1.1;
    for (var i = 1; i <= steps; i++) {
      final a = totalRad * i / steps;
      t += const Duration(milliseconds: 16);
      final arm = Offset(-r * math.sin(a), r * math.cos(a));
      await g1.moveTo(center + arm, timeStamp: t);
      await g2.moveTo(center - arm, timeStamp: t);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up(timeStamp: t + const Duration(milliseconds: 8));
    await g2.up(timeStamp: t + const Duration(milliseconds: 8));
    await tester.pump();

    final after = _telemetry(tester);
    expect(_azimuth(after), _azimuth(before));
    expect(_lst(after), isNot(_lst(before)));
  });

  testWidgets('a two-finger pinch still zooms and does not move time',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(disableAnimations: true));
    await tester.pump();

    final center = tester.getCenter(find.byType(PlanetariumScreen));
    Future<int> degreesPerDrag() async {
      final from = int.parse(_azimuth(_telemetry(tester)));
      await tester.timedDragFrom(
          center, const Offset(-100, 0), const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      return (int.parse(_azimuth(_telemetry(tester))) - from) % 360;
    }

    final wide = await degreesPerDrag();
    final before = _telemetry(tester);
    final g1 = await tester.startGesture(center + const Offset(50, 0), pointer: 1);
    final g2 = await tester.startGesture(center - const Offset(50, 0), pointer: 2);
    for (var i = 1; i <= 6; i++) {
      await g1.moveBy(const Offset(12, 0));
      await g2.moveBy(const Offset(-12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up();
    await g2.up();
    await tester.pump();

    expect(_lst(_telemetry(tester)), _lst(before));
    // Zoomed in, the same drag covers less sky.
    expect(await degreesPerDrag(), lessThan(wide * 0.7));
  });

  testWidgets('Vision Pro hands the sky to PARABOLA Sky; other devices do not',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final platform = ParabolaPlatformService.instance;
    addTearDown(platform.resetTestOverrides);
    final button = find.byTooltip('Stand inside this sky');

    await tester.pumpWidget(_app());
    await tester.pump();
    expect(button, findsNothing);

    String? opened;
    platform
      ..platformCapabilitiesOverrideForTest =
          (() async => const PlatformCapabilities(isVisionPro: true))
      ..openExternalUrlOverride = (url) async {
        opened = url;
        return false;
      };
    await platform.refreshPlatformCapabilities();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    expect(opened, startsWith('parabola-sky://v1/sky?jd=2451545.0'));
    expect(find.text('PARABOLA Sky is not installed on this device.'),
        findsOneWidget);
  });
}
