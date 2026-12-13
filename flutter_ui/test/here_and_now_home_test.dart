import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(AppThemeController.instance.resetForTest);

  // Regression: with Here & Now as the home page the app opened to a grey
  // screen (a build error), on every launch since the setting is saved.
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('Here & Now home renders at ${size.width}', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final c = AppThemeController.instance;
      c.updateWorkspacePreferences(c.workspacePreferences.copyWith(homePage: 'here_and_now'));
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.themeData,
        home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false),
      ));
      for (var i = 0; i < 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(t.takeException(), isNull);
      expect(find.byType(ChartViewScreen), findsOneWidget);
      // Cases is its own tab; tapping Here & Now recasts and offers (never forces) a save.
      expect(find.byKey(const Key('nav_tab_cases')), findsOneWidget);
      await t.tap(find.byKey(const Key('nav_tab_here_and_now')));
      await t.pump();
      expect(find.byKey(const Key('moment_save_bar')), findsOneWidget);
      // Regression: arriving here used to save the moment after 6 s.
      final before = find.byKey(const Key('moment_save_bar'));
      await t.pump(const Duration(seconds: 7));
      await t.pump();
      expect(before, findsNothing);
      expect(find.textContaining('Saved'), findsNothing);
    });
  }
}
