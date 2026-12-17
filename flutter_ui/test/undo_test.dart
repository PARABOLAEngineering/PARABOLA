import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/screens/circles_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/app_feedback.dart';
import 'package:flutter_ui/widgets/body_categories.dart';
import 'package:flutter_ui/widgets/case/case_sheets_view.dart';
import 'package:flutter_ui/widgets/case/family_tree_view.dart';
import 'package:flutter_ui/widgets/numerology_card.dart';

class _Circle extends CirclesSource {
  final person = <String, dynamic>{
    'id': 'ana',
    'title': 'Ana',
    'tags': ['family', 'circle:close'],
    'primaryChart': {'jdUt': 2451545.0},
  };
  List<String> get tags => [for (final t in person['tags'] as List) '$t'];

  @override
  List<Map<String, dynamic>> listPeople() => [
        {'id': 'me', 'title': 'Me', 'tags': ['circle:me'], 'primaryChart': {'jdUt': 2451545.0}},
        person,
      ];
  @override
  bool setTags(String caseId, List<String> tags) {
    person['tags'] = tags;
    return true;
  }

  @override
  Map<String, dynamic>? compare(Map<String, dynamic> a, Map<String, dynamic> b) => null;
  @override
  Map<String, dynamic>? compareNow(Map<String, dynamic> chart) => null;
  @override
  Map<String, dynamic>? compatibility(String a, String b) => null;
}

Widget _app(Widget home) => MaterialApp(
      theme: AppTheme.themeData,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

Map<String, dynamic> _chart(String id, int year) => {
      'id': id,
      'label': id,
      'role': 'natal',
      'year': year,
      'month': 7,
      'day': 12,
      'timeType': 'NOON',
    };

void main() {
  final skip = !ParabolaBridge.isAvailable;
  final undo = find.text('UNDO');

  testWidgets('messages with several values put each in its place', (tester) async {
    late AppLocalizations l;
    await tester.pumpWidget(_app(Builder(builder: (c) {
      l = l10nOf(c);
      return const SizedBox();
    })));
    expect(l.toolKbEnterRange(1, 30), 'Enter 1–30');
    expect(l.toolMediaSlideSemantics(2, 5, 'A wheel'), 'Slide 2 of 5: A wheel');
    expect(l.toolMotionPositionOf('1s', '9s'), '1s of 9s');
    expect(l.toolDashaNakLine('Ashwini', 3, 'Ketu'), 'Ashwini (Pada 3) • Lord: Ketu');
    expect(l.toolLibOpenedIn('Anthology', 'Valens', 'Okular'),
        'Opened "Anthology" (Valens) in Okular.');
    expect(l.toolLibNoViewer('Anthology', '/tmp/a.pdf'), contains('"Anthology" (staged at /tmp/a.pdf)'));
    expect(l.toolKbNasaPhotoSemantics('Mars', 'PIA1'), contains('Mars (PIA1)'));
    expect(l.toolKbIllustrationSemantics('Mars', 'PIA1'), contains('Mars (PIA1)'));
    expect(l.toolObsDecumbitureSubtitle('high', 'Sun', 'Moon', 'Mars'),
        'Severity: high • 6th lord Sun • 8th lord Moon • 12th lord Mars');
    expect(l.toolZrDrillHint('SPIRIT', 4), 'LOT OF SPIRIT • TAP TO DRILL DOWN TO L4');
  });

  testWidgets('the undo offer runs once, reports a failure and leaves by itself', (tester) async {
    var ran = 0;
    Future<void> offer(void Function() onUndo) async {
      await tester.pumpWidget(_app(Builder(
        builder: (c) => TextButton(
            onPressed: () => showUndoToast(c, 'Ana removed', onUndo), child: const Text('go')),
      )));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('Ana removed'), findsOneWidget);
    }

    await offer(() => ran++);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(ran, 1);
    expect(undo, findsNothing);

    await offer(() => throw StateError('The case is locked'));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(find.text('The case is locked'), findsOneWidget);

    await offer(() => ran++);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(undo, findsNothing);
    expect(ran, 1);
  });

  testWidgets('with a screen reader the undo offer stays until answered', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_app(Builder(
      builder: (c) => TextButton(
          onPressed: () => showUndoToast(c, 'Ana removed', () {}), child: const Text('go')),
    )));
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(minutes: 1));
    expect(undo, findsOneWidget);
    await tester.tap(undo);
    await tester.pumpAndSettle();
  });

  testWidgets('someone removed from a circle goes back to the same ring', (tester) async {
    final source = _Circle();
    await tester.pumpWidget(_app(CirclesScreen(source: source)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('circles_menu_ana')));
    await tester.tap(find.byKey(const Key('circles_menu_ana')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circles_remove')));
    await tester.pumpAndSettle();
    expect(source.tags, ['family']);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(source.tags, ['family', 'circle:close']);
  });

  testWidgets('resetting the chart defaults can be undone', (tester) async {
    final ctrl = AppThemeController.instance;
    final original = ctrl.defaultChartSettings;
    addTearDown(() => ctrl.updateDefaultChartSettings(original));
    final mine = original.copyWith(bodyPreset: 'custom', defaultBodyIds: [0, 1]);
    ctrl.updateDefaultChartSettings(mine);
    await tester.pumpWidget(_app(const ChartDefaultsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(ctrl.defaultChartSettings.bodyPreset, isNot('custom'));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(ctrl.defaultChartSettings.defaultBodyIds, [0, 1]);
  });

  group('with the core', () {
    late String caseId;
    final b = ParabolaBridge();
    setUp(() {
      caseId = b.createCase(
          title: '__undo__', category: 'person', initialChart: _chart('gran', 1950))!['id'] as String;
      b.upsertCaseChart(caseId: caseId, chart: _chart('mom', 1975));
    });
    tearDown(() => b.deleteCase(caseId));

    testWidgets('a deleted sheet comes back after its screen closed', (tester) async {
      var c = b.upsertCaseSheet(caseId: caseId, title: 'Prices', columns: ['a'], rows: [
        ['1'],
        ['2'],
      ]);
      final sheet = asMapList(c['sheets']).single;
      await tester.pumpWidget(_app(Builder(
        builder: (ctx) => TextButton(
          onPressed: () => Navigator.push(
              ctx,
              MaterialPageRoute<void>(
                  builder: (_) =>
                      CaseSheetEditor(caseId: caseId, sheet: sheet, onCaseChanged: (n) => c = n))),
          child: const Text('go'),
        ),
      )));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sheet_delete')));
      await tester.pumpAndSettle();
      expect(asMapList(c['sheets']), isEmpty);
      expect(find.byType(CaseSheetEditor), findsNothing);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      final back = asMapList(c['sheets']).single;
      expect(back['id'], sheet['id']);
      expect(back['rows'], sheet['rows']);
    });

    testWidgets('a removed family link comes back', (tester) async {
      var c = b.setCaseFamilyLinks(caseId: caseId, links: [
        {'fromChartId': 'gran', 'toChartId': 'mom', 'kind': 'parent'},
      ]);
      await tester.pumpWidget(_app(StatefulBuilder(
        builder: (ctx, set) => Scaffold(
          body: FamilyTreeView(
            caseId: caseId,
            charts: asMapList(c['charts']),
            links: asMapList(c['familyLinks']),
            onCaseChanged: (n) => set(() => c = n),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('mom').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.link_off));
      await tester.pumpAndSettle();
      expect(asMapList(c['familyLinks']), isEmpty);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(asMapList(c['familyLinks']).single['fromChartId'], 'gran');
    });

    testWidgets('a removed numerology profile comes back', (tester) async {
      b.setExperimentUnlocked('numerology', true);
      addTearDown(() => b.setExperimentUnlocked('numerology', false));
      await tester.pumpWidget(_app(Scaffold(
        body: SingleChildScrollView(
          child: NumerologyCard(caseId: caseId, chartId: 'gran', year: 1950, month: 7, day: 12),
        ),
      )));
      Map? stored() => asMapList(b.getCase(caseId)!['charts'])
          .firstWhere((x) => x['id'] == 'gran')['numerology'] as Map?;
      await tester.tap(find.byKey(const Key('numerology_compute')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('numerology_save')));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      final saved = stored();
      expect(saved, isNotNull);
      await tester.tap(find.byKey(const Key('numerology_remove')));
      await tester.pumpAndSettle();
      expect(stored(), isNull);
      await tester.tap(undo);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(stored()!['lifePath'], saved!['lifePath']);
    });

    // The other undos save the deleted item again: the core must take it back
    // under the same id.
    test('saved items can be saved back after deletion', () async {
      final watch = b.savePatternWatch({
        'id': 'undo_watch',
        'title': 'Saturn',
        'createdUtc': '',
        'query': {
          'clauses': [
            {'bodyA': 6, 'target': {'kind': 'fixedLongitude', 'lonDeg': 10.0, 'label': '10 Aries'}, 'angleDeg': 0.0, 'orbDeg': 1.0},
          ],
        },
      }).firstWhere((w) => w['id'] == 'undo_watch');
      b.deletePatternWatch('undo_watch');
      expect(b.savePatternWatch(watch), contains(equals(watch)));

      final widget = b.saveWidgetConfig(
          {
        'id': 'undo_widget',
        'presetId': 'custom',
        'title': 'Mine',
        'tradition': 'hybrid',
        'size': 'medium',
        'mode': 'modular_slots',
        'slots': <String>[],
        'privacyMode': 'sky_only_when_locked',
        'sunriseConvention': 'upper_limb_apparent',
        'refreshMinutes': 15,
      })!;
      b.deleteWidgetConfig('undo_widget');
      b.saveWidgetConfig(widget);
      expect(b.listWidgetConfigs().map((w) => w['id']), contains('undo_widget'));

      final desk = b.saveDesktopChartWidget({'title': 'Sky'})!;
      b.deleteDesktopChartWidget(desk['id'] as String);
      b.saveDesktopChartWidget(desk);
      expect(b.listDesktopChartWidgets().map((w) => w['id']), contains(desk['id']));

      final alert = (await b.setElectionAlert({
        'id': 'undo_alert',
        'title': 'Sign the lease',
        'targetJdUt': 2462000.5,
        'targetUtc': '2028-08-23T00:00:00Z',
        'category': 'general',
        'leadMinutes': 60,
        'createdUtc': '2026-12-17T00:00:00Z',
      }))
          .firstWhere((a) => a['id'] == 'undo_alert');
      await b.deleteElectionAlert('undo_alert');
      expect(await b.setElectionAlert(alert), contains(equals(alert)));

      expect(saveBodyCategory(name: 'Undo group', bodyIds: [0, 4]), isNull);
      BodyCategory group() => loadBodyCategories(const []).firstWhere((c) => c.name == 'Undo group');
      final g = group();
      expect(deleteBodyCategory(g.id), isNull);
      expect(saveBodyCategory(name: g.name, bodyIds: g.bodyIds), isNull);
      expect(group().id, g.id);
      expect(group().bodyIds, [0, 4]);

      Object? link(String action, Map<String, dynamic> args) =>
          b.dispatchIntent({'Link': {'action': action, 'args': args}});
      List rules() => ((link('status', {}) as Map)['LinkResult'] as Map)['data']['rules'] as List;
      link('saveRule', {
        'rule': {
          'id': '',
          'name': 'BTC high',
          'series': 'btc',
          'condition': {'kind': 'above', 'value': 100000.0},
        },
      });
      final rule = rules().single as Map;
      link('deleteRule', {'id': rule['id']});
      expect(rules(), isEmpty);
      link('saveRule', {'rule': rule});
      expect(rules().single, rule);
    });
  }, skip: skip);
}
