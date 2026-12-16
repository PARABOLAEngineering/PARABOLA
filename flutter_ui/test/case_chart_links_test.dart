import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/models/case_categories.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/theme.dart';

/// One chart, many cases (linked charts) and the family case category.
void main() {
  final hasCore = ParabolaBridge.isAvailable;

  Map<String, dynamic> chart(String label, int year) => {
        'label': label,
        'role': 'natal',
        'year': year,
        'month': 7,
        'day': 12,
        'timeType': 'NOON',
      };

  Future<void> pumpCase(WidgetTester tester, Map<String, dynamic> c) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: CaseWorkspaceScreen(initialCase: c)));
    await tester.pumpAndSettle();
  }

  test('family is a case category', () {
    expect(kCaseCategories.map((c) => c.$1), contains('family'));
  });

  testWidgets('create case offers the family type', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CreateCaseScreen()));
    await tester.pump();
    expect(find.text('Family'), findsOneWidget);
  });

  testWidgets('a family case opens on its tree; a linked chart is badged and only unlinks', (tester) async {
    final linked = {
      ...chart('Gran', 1940),
      'id': 'gran',
      'dateDisplay': '1940-07-12',
      'linkedFromCaseId': 'gran_case',
      'linkedFromCaseTitle': 'Gran’s case',
    };
    await pumpCase(tester, {
      'id': 'fam',
      'title': 'Our family',
      'category': 'family',
      'charts': [linked],
      'familyLinks': const [],
    });
    expect(find.byKey(const Key('family_tree_view')), findsOneWidget);
    expect(find.byKey(const Key('family_add_existing')), findsOneWidget);
    expect(find.byKey(const Key('family_new_person')), findsOneWidget);

    await tester.tap(find.byType(Tab).first);
    await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    final badge = find.byKey(const Key('chart_link_badge_gran'));
    expect(badge, findsOneWidget);
    expect(tester.getSemantics(badge).getSemanticsData().label, contains('Linked from case Gran’s case'));
    handle.dispose();
    expect(find.byKey(const Key('unlink_chart_gran')), findsOneWidget);
    expect(find.byKey(const Key('delete_chart_gran')), findsNothing, reason: 'removing a link never deletes the chart');
    expect(find.byKey(const Key('case_chart_link_other_gran')), findsOneWidget);
    expect(find.byKey(const Key('case_charts_add_existing_btn')), findsOneWidget);
  });

  group('through the real core', () {
    final made = <String>[];
    tearDown(() {
      for (final id in made) {
        try {
          ParabolaBridge().deleteCase(id);
        } catch (_) {}
      }
      made.clear();
    });

    test('link, list once, edit through the link, unlink', () {
      final b = ParabolaBridge();
      final home = b.createCase(title: '__links_home__', category: 'person', initialChart: chart('Gran', 1940))!;
      final fam = b.createCase(title: '__links_family__', category: 'familytree')!;
      made.addAll([home['id'] as String, fam['id'] as String]);
      expect(fam['category'], 'family');
      final granId = asMapList(home['charts']).single['id'] as String;

      final linked = b.linkChartToCase(caseId: fam['id'] as String, sourceCaseId: home['id'] as String, chartId: granId);
      final ch = asMapList(linked['charts']).single;
      expect(ch['linkedFromCaseId'], home['id']);
      expect(b.listVaultCharts().where((e) => (e['chart'] as Map)['id'] == granId && e['caseId'] == home['id']),
          hasLength(1));
      expect(b.listVaultCharts().where((e) => e['caseId'] == fam['id']), isEmpty);

      b.upsertCaseChart(caseId: fam['id'] as String, chart: {...chart('Gran B.', 1940), 'id': granId});
      expect(asMapList(b.getCase(home['id'] as String)!['charts']).single['label'], 'Gran B.');

      final after = b.unlinkChartFromCase(caseId: fam['id'] as String, chartId: granId);
      expect(asMapList(after['charts']), isEmpty);
      expect(asMapList(b.getCase(home['id'] as String)!['charts']), hasLength(1));
    });

    testWidgets('"Add existing chart" links a chart from another case', (tester) async {
      final b = ParabolaBridge();
      final home = b.createCase(title: '__links_ui_home__', category: 'person', initialChart: chart('Zebedee Q', 1938))!;
      final fam = b.createCase(title: '__links_ui_family__', category: 'family')!;
      made.addAll([home['id'] as String, fam['id'] as String]);
      final zId = asMapList(home['charts']).single['id'] as String;

      await pumpCase(tester, fam);
      await tester.tap(find.byKey(const Key('family_add_existing')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chart_link_add_existing_sheet')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('chart_link_search_field')), 'zebedee');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('chart_link_pick_${home['id']}_$zId')));
      await tester.pumpAndSettle();

      final now = b.getCase(fam['id'] as String)!;
      expect(asMapList(now['charts']).single['linkedFromCaseId'], home['id']);
      await tester.tap(find.byType(Tab).first);
      await tester.pumpAndSettle();
      expect(find.byKey(Key('chart_link_badge_$zId')), findsOneWidget);
    });
  }, skip: !hasCore);
}
