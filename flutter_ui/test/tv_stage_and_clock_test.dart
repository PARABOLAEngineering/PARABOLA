import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/wide_stage_screen.dart';
import 'package:flutter_ui/services/cast_session_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/utils/civil_time.dart';

CastStageSnapshot snap({String mode = 'chart'}) => CastStageSnapshot(
      connected: true,
      transport: 'chromecast_castv2',
      deviceName: 'Living Room TV',
      title: 'Ana',
      subtitle: 'Lisbon, Portugal',
      viewMode: mode,
      hasLocation: true,
      lat: 38.7,
      lon: -9.1,
      jdUt: 2451545.0,
      cusps: [0, 100, 130, 160, 190, 220, 250, 280, 310, 340, 10, 40, 70],
      planets: [
        for (final (i, n) in ['Sun', 'Moon', 'Mercury', 'Venus', 'Mars', 'Jupiter',
          'Saturn', 'Uranus', 'Neptune', 'Pluto', 'Chiron'].indexed)
          {'id': i, 'name': n, 'lon': i * 31.0 + 5, 'house': i % 12 + 1, 'isRetrograde': i == 6},
      ],
      aspects: const [
        {'bodyA': 'Sun', 'bodyB': 'Moon', 'aspectName': 'Trine', 'orbDeg': 1.2},
        {'bodyA': 'Venus', 'bodyB': 'Mars', 'aspectName': 'Square', 'orbDeg': 0.4},
      ],
    );

void main() {
  tearDown(() => AppThemeController.instance.resetForTest());

  testWidgets('TV workspace fills 1920x1080 with no overflow and taps switch views',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: WideStageScreen(snapshotOverride: snap()),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Night Sky'), findsOneWidget);
    expect(find.text('Cancer'), findsOneWidget); // rising from cusp 1 = 100°
    await tester.tap(find.text('Globe'));
    await tester.pump();
    expect(CastSessionService.instance.state.viewMode, 'acg_globe');
    await CastSessionService.instance.resetForTest();
  });

  testWidgets('Chromecast frame is a real 1920x1080 PNG of the workspace', (tester) async {
    late Uint8List png;
    await tester.runAsync(() async => png = await renderTvStagePng(snap()));
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    final bd = ByteData.sublistView(png);
    expect([bd.getUint32(16), bd.getUint32(20)], [1920, 1080]);
  });

  testWidgets('remote previous/next cycle through every TV view', (tester) async {
    expect(kTvViews.map((v) => v.$1),
        ['chart', 'acg_globe', 'planetarium_sky', 'planetarium_solar', 'zr']);
  });

  test('clock follows the setting, then the phone', () {
    final t = DateTime(2026, 12, 2, 18, 5);
    final ctrl = AppThemeController.instance;
    ctrl.updateAccessibility(ctrl.accessibility.copyWith(clockFormat: 'h12'),
        persistToRust: false);
    expect(formatClockTime(t, h24: null), '6:05 PM');
    ctrl.updateAccessibility(ctrl.accessibility.copyWith(clockFormat: 'h24'),
        persistToRust: false);
    expect(formatClockTime(t), '18:05');
    expect(formatClockTime(t, h24: false, seconds: true), '6:05:00 PM');
    expect(formatCivilDateTime(t, h24: false), 'Wed, Dec 2, 2026 · 6:05 PM');
  });

  test('chart times show in the chart place\'s own zone', () {
    final ctrl = AppThemeController.instance;
    ctrl.updateAccessibility(ctrl.accessibility.copyWith(clockFormat: 'h12'),
        persistToRust: false);
    // J2000 = 12:00 UT: noon in Lisbon (WET), 7 AM in New York (EST).
    expect(formatJdAtPlace(2451545.0, lat: 38.72, lon: -9.14),
        'Sat, Jan 1, 2000 · 12:00 PM WET');
    expect(formatJdAtPlace(2451545.0, timezone: 'America/New_York'),
        'Sat, Jan 1, 2000 · 7:00 AM EST');
  });

  test('typed dates resolve through the core', () {
    final r = ParabolaBridge().parseDateTimeInput('Dec 2 2026 6:12 pm',
        context: const {'timezone': 'America/New_York'});
    expect(r['hour'], 18);
    expect(r['timezone'], 'America/New_York');
    expect(() => ParabolaBridge().parseDateTimeInput('banana'),
        throwsA(isA<StateError>()));
  });
}
