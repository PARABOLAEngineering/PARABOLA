import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  for (final size in [const Size(360, 800), const Size(1280, 800)]) {
    testWidgets(
      'Imported chart opens in Received defaults and toggles non-destructively at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        final prevDefaults = AppThemeController.instance.defaultChartSettings;
        AppThemeController.instance.updateDefaultChartSettings(
          const DefaultChartSettingsConfig(
            houseSystem: 'P',
            zodiacMode: 'tropical',
            chartStyle: 'western_wheel',
            showNakshatrasDefault: false,
          ),
          persistToRust: false,
        );

        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          AppThemeController.instance.updateDefaultChartSettings(
            prevDefaults,
            persistToRust: false,
          );
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final receivedWire = const DefaultChartSettingsConfig(
          houseSystem: 'W',
          zodiacMode: 'sidereal',
          siderealAyanamsa: 1,
          chartStyle: 'vedic_north',
          showNakshatrasDefault: true,
        ).toWire();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: ChartViewScreen(
              initialArgs: {
                'label': 'JHora Import Chart',
                'type': 'natal',
                'location': 'New Delhi, India',
                'hasLocation': true,
                'hasHouses': true,
                'hsys': 'W',
                'siderealAyanamsa': 1,
                'receivedSettings': receivedWire,
                'settingsSourceLabel': 'Imported (.jhd / JHora)',
                'preferUserDefaults': false,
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
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Starts in Received mode (Whole Sign + North Square)
        final toggleFinder =
            find.byKey(const Key('chart_settings_source_toggle'));
        expect(toggleFinder, findsOneWidget);
        expect(
          find.descendant(of: toggleFinder, matching: find.text('Received')),
          findsOneWidget,
        );
        expect(find.text('Whole Sign'), findsOneWidget);

        // Toggle -> My Defaults (Tropical Placidus)
        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(
          find.descendant(
              of: toggleFinder, matching: find.text('My Defaults')),
          findsOneWidget,
        );
        expect(find.text('Placidus'), findsOneWidget);

        // Toggle back -> Received restored non-destructively (Whole Sign)
        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(
          find.descendant(of: toggleFinder, matching: find.text('Received')),
          findsOneWidget,
        );
        expect(find.text('Whole Sign'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Local chart without receivedSettings omits settings toggle',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        onGenerateRoute: buildParabolaRoute,
        home: const ChartViewScreen(
          initialArgs: {
            'label': 'Local Natal Chart',
            'type': 'natal',
            'location': 'London, UK',
            'hasLocation': true,
            'hasHouses': true,
            'hsys': 'P',
            'chartData': {
              'jdUt': 2451545.0,
              'lat': 51.5074,
              'lon': -0.1278,
              'hsys': 'P',
            },
          },
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(
        find.byKey(const Key('chart_settings_source_toggle')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
