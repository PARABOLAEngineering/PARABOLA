import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/keyboard_shortcuts_screen.dart';
import 'package:flutter_ui/screens/link_settings_screen.dart';
import 'package:flutter_ui/theme.dart';

/// Award-level floor on phones and tablets: Android 48 dp and Apple 44 pt tap
/// targets, WCAG text contrast, on both touch platforms.
final touch = TargetPlatformVariant(const {TargetPlatform.android, TargetPlatform.iOS});

void main() {
  setUp(AppThemeController.instance.resetForTest);
  Future<void> settle(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> check(WidgetTester t, String name) async {
    for (final g in [androidTapTargetGuideline, iOSTapTargetGuideline, textContrastGuideline]) {
      await expectLater(t, meetsGuideline(g), reason: '$name: ${g.description}');
    }
  }

  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
  }

  for (final tab in const ['nav_tab_cases', 'nav_tab_knowledge', 'nav_tab_tools', 'nav_tab_settings']) {
    testWidgets('touch a11y $tab', (t) async {
      final h = t.ensureSemantics();
      await phone(t);
      await t.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false)));
      await settle(t);
      final f = find.byKey(Key(tab));
      if (f.evaluate().isNotEmpty) {
        await t.tap(f.first);
        await settle(t);
      }
      await check(t, tab);
      h.dispose();
    }, variant: touch);
  }
  testWidgets('touch a11y chart', (t) async {
    final h = t.ensureSemantics();
    await phone(t);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Navigator(onGenerateRoute: (_) => MaterialPageRoute(
        settings: const RouteSettings(arguments: {'label': 'Greenwich', 'chartData': {'jdUt': 2451545.0, 'lat': 51.4779, 'lon': -0.0015, 'hsys': 'P'}}),
        builder: (_) => const ChartViewScreen())),
    ));
    await settle(t, 30);
    await check(t, 'chart');
    h.dispose();
  }, variant: touch);
  for (final s in [('keys', const KeyboardShortcutsScreen()), ('link', const LinkSettingsScreen())]) {
    testWidgets('touch a11y ${s.$1}', (t) async {
      final h = t.ensureSemantics();
      await phone(t);
      await t.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: s.$2));
      await settle(t, 3);
      await check(t, s.$1);
      h.dispose();
    }, variant: touch);
  }
}
