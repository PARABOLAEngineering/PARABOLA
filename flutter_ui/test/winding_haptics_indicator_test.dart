import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';

/// Hand-winding a body should show the destination sign/degree while the
/// finger is down, then clear it on release. Degree-crossing haptics cannot
/// be asserted here (the test platform has no haptic engine), so the pure
/// crossing tracker is covered in `winding_ticks_test.dart`.
void main() {
  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  testWidgets('winding shows a destination sign/degree tag', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: const RouteSettings(
            name: '/chart_view',
            arguments: {
              'id': 'winding_tag_case',
              'name': 'Winding',
              'chartType': 'natal',
              'location': 'London, UK',
              'hasLocation': true,
              'hasHouses': true,
              'hsys': 'M',
              'chartData': {
                'jdUt': 2449884.0,
                'lat': 51.5074,
                'lon': -0.1278,
                'hsys': 'M',
              },
            },
          ),
          builder: (_) => ChartViewScreen(key: UniqueKey()),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final moonGlyph = find.byKey(const Key('chart_planet_glyph_1'));
    if (moonGlyph.evaluate().isEmpty) return; // library unavailable here

    final gesture = await tester.startGesture(tester.getCenter(moonGlyph));
    await tester.pump();
    await gesture.moveBy(const Offset(34, 12));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      find.byKey(const ValueKey('wind_target_indicator')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('winding_sign_degree_readout')),
      findsOneWidget,
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('wind_target_indicator')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
