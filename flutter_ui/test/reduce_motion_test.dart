import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/design_tokens.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';

/// The wheel pulse and drag-settle read `MediaQuery.disableAnimations`. This
/// keeps the contract: tokens collapse to zero, and the chart still lays out
/// when the platform asks for no animation (a zero-duration controller must
/// not throw or leave the painter in a transient state).
void main() {
  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  test('AppMotion.respect collapses every token to zero', () {
    expect(AppMotion.respect(true, AppMotion.fast), Duration.zero);
    expect(AppMotion.respect(true, AppMotion.base), Duration.zero);
    expect(AppMotion.respect(true, AppMotion.enter), Duration.zero);
    expect(AppMotion.respect(false, AppMotion.base), AppMotion.base);
  });

  testWidgets('ChartViewScreen renders with animations disabled',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: const RouteSettings(
            name: '/chart_view',
            arguments: {
              'id': 'reduce_motion_case',
              'name': 'Reduce Motion',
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
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(tester.takeException(), isNull);
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
