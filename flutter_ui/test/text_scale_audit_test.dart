import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';

/// 1.6x text-scale audit for the two densest hand-written forms. Flutter
/// reports a RenderFlex overflow as a test exception, so a clean pump is the
/// assertion. This is the "worst conditions" check from the design review.
void main() {
  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  void applyScale(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  }

  testWidgets('CreateCaseScreen lays out cleanly at 1.6x text', (tester) async {
    applyScale(tester);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.themeData, home: const CreateCaseScreen()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('field_date')), findsOneWidget);
  });

  testWidgets('DashboardScreen lays out cleanly at 1.6x text', (tester) async {
    applyScale(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        home: const DashboardScreen(
          debugEmptyVault: true,
          forceFirstRunPrompt: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('dashboard_current_chart_hero')), findsOneWidget);
  });

  testWidgets('ChartViewScreen lays out cleanly at 1.6x text', (tester) async {
    applyScale(tester);

    AppThemeController.instance.updateDefaultChartSettings(
      const DefaultChartSettingsConfig(
        houseSystem: 'M',
        zodiacMode: 'sidereal',
        siderealAyanamsa: 5,
        wheelOrientation: 'south_up',
        wheelDirection: 'clockwise',
        zodiacRingStyle: 'bounds_egyptian',
        degreeLabelPrecision: 'decimal',
      ),
      persistToRust: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: const RouteSettings(
            name: '/chart_view',
            arguments: {
              'id': 'text_scale_audit_case',
              'name': 'Text Scale Audit',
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
