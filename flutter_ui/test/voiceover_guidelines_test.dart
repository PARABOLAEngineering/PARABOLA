// Every tappable thing on the main screens must say what it is to VoiceOver,
// TalkBack and NVDA. A regression here fails CI instead of a blind user.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/keyboard_shortcuts_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(AppThemeController.instance.resetForTest);
  tearDown(AppThemeController.instance.resetForTest);

  Future<void> settle(WidgetTester tester, [int rounds = 10]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> expectLabelled(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  for (final tab in const [
    ('cases', 'nav_tab_cases'),
    ('knowledge', 'nav_tab_knowledge'),
    ('tools', 'nav_tab_tools'),
    ('settings', 'nav_tab_settings'),
  ]) {
    testWidgets('dashboard ${tab.$1} tab: every control is labelled', (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.themeData,
        home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false),
      ));
      await settle(tester);
      final navTab = find.byKey(Key(tab.$2));
      if (navTab.evaluate().isNotEmpty) {
        await tester.tap(navTab.first);
        await settle(tester);
      }
      await expectLabelled(tester);
      handle.dispose();
    });
  }

  testWidgets('tabs say their name once; tool tiles are buttons', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false),
    ));
    await settle(tester);
    expect(tester.getSemantics(find.byKey(const Key('nav_tab_tools'))).label, 'Tools');
    final tile = find.byKey(const Key('dashboard_knowledgebase_btn'));
    await tester.scrollUntilVisible(tile, 300, scrollable: find.byType(Scrollable).first);
    expect(tester.getSemantics(tile).flagsCollection.isButton, isTrue);
    await tester.tap(find.byKey(const Key('nav_tab_tools')));
    await settle(tester);
    expect(tester.getSemantics(find.byKey(const Key('tools_sky_calendar_row'))).flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('chart: every control and body is labelled', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: const RouteSettings(arguments: {
            'label': 'Greenwich',
            'chartData': {'jdUt': 2451545.0, 'lat': 51.4779, 'lon': -0.0015, 'hsys': 'P'},
          }),
          builder: (_) => const ChartViewScreen(),
        ),
      ),
    ));
    await settle(tester, 30);
    expect(find.byKey(const Key('chart_planet_glyph_1')), findsOneWidget);
    await expectLabelled(tester);

    // The Moon is adjustable: VoiceOver swipes wind it.
    final moon = tester.getSemantics(find.byKey(const Key('chart_planet_glyph_1')));
    final data = moon.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    expect(data.customSemanticsActionIds, isNotEmpty);
    handle.dispose();
  });

  testWidgets('keyboard shortcut editor is labelled', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: const KeyboardShortcutsScreen()));
    await tester.pump();
    await expectLabelled(tester);
    handle.dispose();
  });
}
