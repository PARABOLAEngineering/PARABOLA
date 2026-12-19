import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

// Every tappable thing must also say it can be tapped: a bare InkWell is read as
// plain text. Use ButtonInkWell (or Semantics(button: true)) to pass.
void main() {
  setUp(AppThemeController.instance.resetForTest);
  Future<void> settle(WidgetTester t, [int n = 14]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }
  void report(WidgetTester t, String where) {
    final out = <String>[];
    void walk(SemanticsNode n) {
      final d = n.getSemanticsData();
      final f = d.flagsCollection;
      if (d.hasAction(SemanticsAction.tap) && !f.isButton && !f.isLink && !f.isTextField && !f.isSlider &&
          '${f.isToggled}'.endsWith('none') && '${f.isChecked}'.endsWith('none') && !f.isHidden &&
          d.role != SemanticsRole.tab && d.label != 'Scrim') {
        out.add('"${d.label.replaceAll('\n', ' ').trim()}" at ${d.rect} id ${n.id}');
      }
      n.visitChildren((c) { walk(c); return true; });
    }
    walk(t.binding.pipelineOwner.semanticsOwner?.rootSemanticsNode ?? t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    expect(out, isEmpty, reason: '$where: tappable but not announced as a button');
  }
  for (final r in const ['/chart_view','/sky_calendar','/zr_view','/progressions','/multi_wheel','/circles','/planetarium','/timeline','/knowledgebase','/library','/pattern_search','/dasha_view','/lunations_view','/appearance','/chart_defaults','/observatory','/notifications','/link']) {
    testWidgets(r, (t) async {
      final h = t.ensureSemantics();
      t.view.physicalSize = const Size(440, 4000); t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(key: UniqueKey(), theme: AppTheme.themeData,
        onGenerateRoute: (s) => buildParabolaRoute(RouteSettings(name: s.name == '/' ? r : s.name, arguments: {'label': 'G', 'jdUt': 2451545.0, 'lat': 51.4, 'lon': 0.0, 'chartData': {'jdUt': 2451545.0, 'lat': 51.4779, 'lon': -0.0015, 'hsys': 'W'}}))));
      await settle(t);
      t.takeException();
      report(t, r);
      h.dispose();
    });
  }
  testWidgets('star article', (t) async {
    final h = t.ensureSemantics();
    t.view.physicalSize = const Size(440, 4000); t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showKnowledgebaseArticleSheet(c, slug: 'kb://stars/alf_leo'), child: const Text('go'))))));
    await t.tap(find.text('go')); await t.pumpAndSettle();
    report(t, 'star article'); h.dispose();
  });
  testWidgets('home', (t) async {
    final h = t.ensureSemantics();
    t.view.physicalSize = const Size(440, 4000); t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: const DashboardScreen(debugEmptyVault: true, forceFirstRunPrompt: false)));
    await settle(t);
    for (final k in ['nav_tab_cases','nav_tab_tools','nav_tab_settings']) {
      await t.tap(find.byKey(Key(k))); await settle(t, 6); report(t, 'home $k');
    }
    h.dispose();
  });
}
