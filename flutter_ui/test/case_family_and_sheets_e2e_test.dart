import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';

/// Family trees and spreadsheets inside a case, through the real core.
void main() {
  final skip = !ParabolaBridge.isAvailable;
  String? caseId;

  Map<String, dynamic> chart(String id, String label, int year) => {
        'id': id,
        'label': label,
        'role': 'natal',
        'year': year,
        'month': 7,
        'day': 12, // Sun in Cancer every year
        'timeType': 'NOON',
      };

  setUpAll(() {
    if (skip) return;
    final b = ParabolaBridge();
    final c = b.createCase(
      title: '__family_tree_e2e__',
      category: 'person',
      initialChart: chart('gran', 'Gran', 1950),
    )!;
    caseId = c['id'] as String;
    b.upsertCaseChart(caseId: caseId!, chart: chart('mom', 'Mom', 1975));
    b.upsertCaseChart(caseId: caseId!, chart: chart('ana', 'Ana', 2000));
  });

  tearDownAll(() {
    if (caseId != null) ParabolaBridge().deleteCase(caseId!);
  });

  test('family links validate, persist and reveal repeating placements', () async {
    final b = ParabolaBridge();
    expect(
      () => b.setCaseFamilyLinks(caseId: caseId!, links: [
        {'fromChartId': 'mom', 'toChartId': 'mom', 'kind': 'parent'},
      ]),
      throwsStateError,
      reason: 'self-links are refused',
    );
    final c = b.setCaseFamilyLinks(caseId: caseId!, links: [
      {'fromChartId': 'gran', 'toChartId': 'mom', 'kind': 'parent'},
      {'fromChartId': 'mom', 'toChartId': 'ana', 'kind': 'parent'},
    ]);
    expect(asMapList(c['familyLinks']), hasLength(2));
    expect(
      () => b.setCaseFamilyLinks(caseId: caseId!, links: [
        {'fromChartId': 'gran', 'toChartId': 'mom', 'kind': 'parent'},
        {'fromChartId': 'mom', 'toChartId': 'gran', 'kind': 'parent'},
      ]),
      throwsStateError,
      reason: 'cycles are refused',
    );

    final r = await b.getCaseFamilyPatterns(caseId!);
    final gens = {for (final g in r['generations'] as List) '${g[0]}': g[1]};
    expect(gens, {'gran': 0, 'mom': 1, 'ana': 2});
    final sun = asMapList(r['patterns']).where((p) => p['body'] == 'Sun' && p['sign'] == 'Cancer');
    expect(sun, hasLength(1));
    expect((sun.first['chartIds'] as List).length, 3);
  }, skip: skip);

  test('a sheet built from the charts saves into the case', () async {
    final b = ParabolaBridge();
    final built = await b.buildCaseChartSheet(caseId: caseId!, fields: ['label', 'Sun sign', 'Sun degree']);
    final rows = [for (final r in built['rows'] as List) [for (final c in r as List) '$c']];
    expect(rows, hasLength(3));
    expect(rows.every((r) => r[1] == 'Cancer'), isTrue);
    final c = b.upsertCaseSheet(
      caseId: caseId!,
      title: 'Family Suns',
      columns: [for (final c in built['columns'] as List) '$c'],
      rows: rows,
    );
    final sheet = asMapList(c['sheets']).single;
    expect(sheet['title'], 'Family Suns');
    final after = b.deleteCaseSheet(caseId: caseId!, sheetId: sheet['id'] as String)!;
    expect(asMapList(after['sheets']), isEmpty);
  }, skip: skip);
}
