import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';

Widget _app(Map<String, dynamic> args) => MaterialApp(
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: RouteSettings(name: '/planetarium', arguments: args),
        builder: (_) => PlanetariumScreen(
          initialScene: PlanetariumScene.demoFallback(jdUt: 2451545.0),
        ),
      ),
    );

void main() {
  const charts = [
    // Out of order on purpose: the planetarium sorts them chronologically.
    {'id': 'c3', 'label': 'Wedding', 'jdUt': 2460000.5, 'lat': 40.7, 'lon': -74.0, 'locationKnown': true},
    {'id': 'c1', 'label': 'Birth', 'jdUt': 2451545.0, 'lat': 38.85, 'lon': -77.31, 'locationKnown': true},
    {'id': 'c2', 'label': 'Graduation', 'jdUt': 2457000.5, 'lat': 51.5, 'lon': -0.12, 'locationKnown': true},
    // A locked chart item arrives without its moment and must be skipped.
    {'id': 'locked', 'label': 'Locked', 'locationKnown': false},
  ];

  testWidgets('winds from one case chart to the next and back', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app({
      'caseCharts': charts,
      'chartId': 'c1',
      'caseTitle': 'My Life',
      'label': 'My Life — Birth',
    }));
    await tester.pump();

    expect(find.textContaining('My Life — Birth'), findsOneWidget);
    expect(find.byKey(const Key('planetarium_chart_overlay_chip')), findsOneWidget);
    final prev =
        tester.widget<IconButton>(find.byKey(const Key('planetarium_prev_chart_btn')));
    expect(prev.onPressed, isNull, reason: 'Birth is the earliest chart');

    await tester.tap(find.byKey(const Key('planetarium_next_chart_btn')));
    await tester.pump();
    expect(find.textContaining('Winding to Graduation'), findsOneWidget);
    // A passage lasts at most nine seconds.
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('My Life — Graduation'), findsOneWidget);
    expect(find.textContaining('Winding to'), findsNothing);

    await tester.tap(find.byKey(const Key('planetarium_prev_chart_btn')));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('My Life — Birth'), findsOneWidget);
  });

  testWidgets('winding stops at the edge of its one-day window', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app({'label': 'Solo'}));
    await tester.pump();

    await tester.tap(find.byKey(const Key('planetarium_wind_fwd_btn')));
    await tester.pump();
    expect(find.text('Pause'), findsOneWidget);
    // At 1 sky-hour per second the +12 h edge is reached after 12 s.
    for (var i = 0; i < 140; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Wind'), findsOneWidget);
    final slider = tester.widget<Slider>(find.byKey(const Key('planetarium_wind_scrubber')));
    expect(slider.value, closeTo(slider.max, 1e-9));
  });
}
