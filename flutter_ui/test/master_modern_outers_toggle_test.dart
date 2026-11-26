import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
  });

  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  group('Master of the Nativity modern outer planets opt-in toggle', () {
    test('defaults to false across DefaultChartSettingsConfig and all presets', () {
      const defaults = DefaultChartSettingsConfig();
      expect(defaults.allowModernMasterOfNativity, isFalse);

      for (final preset in kChartSettingsPresets) {
        expect(
          preset.settings.allowModernMasterOfNativity,
          isFalse,
          reason: 'Preset ${preset.id} must keep allowModernMasterOfNativity false by default',
        );
      }

      final modern = kChartSettingsPresets.firstWhere((p) => p.id == 'modern_psychological');
      expect(modern.settings.dignityTradition, 'both');
      expect(modern.settings.allowModernMasterOfNativity, isFalse);
    });

    test('toWire/fromWire round-trips allowModernMasterOfNativity cleanly', () {
      final omitted = DefaultChartSettingsConfig.fromWire(const <String, dynamic>{});
      expect(omitted.allowModernMasterOfNativity, isFalse);

      const enabled = DefaultChartSettingsConfig(
        dignityTradition: 'traditional',
        allowModernMasterOfNativity: true,
      );
      final wire = enabled.toWire();
      expect(wire['allowModernMasterOfNativity'], isTrue);
      expect(wire['dignityTradition'], 'traditional');

      final decoded = DefaultChartSettingsConfig.fromWire(wire);
      expect(decoded.allowModernMasterOfNativity, isTrue);
      expect(decoded.dignityTradition, 'traditional');
    });

    testWidgets('ChartDefaultsScreen renders OFF by default and toggles independently of dignityTradition', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ChartDefaultsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final swFinder = find.byKey(const Key('chart_defaults_allow_modern_master_switch'));
      await tester.scrollUntilVisible(
        swFinder,
        280,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(swFinder, findsOneWidget);
      final initialWidget = tester.widget<SwitchListTile>(swFinder);
      expect(initialWidget.value, isFalse);
      expect(AppThemeController.instance.defaultChartSettings.allowModernMasterOfNativity, isFalse);
      expect(AppThemeController.instance.defaultChartSettings.dignityTradition, 'traditional');

      await tester.ensureVisible(swFinder);
      await tester.tap(swFinder);
      await tester.pumpAndSettle();

      expect(AppThemeController.instance.defaultChartSettings.allowModernMasterOfNativity, isTrue);
      expect(AppThemeController.instance.defaultChartSettings.dignityTradition, 'traditional');
      final updatedWidget = tester.widget<SwitchListTile>(swFinder);
      expect(updatedWidget.value, isTrue);
    });
  });
}
