import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/widgets/case/case_sheets_view.dart';

void main() {
  test('CSV quotes only what needs quoting', () {
    expect(sheetToCsv(['name', 'note'], [['Ana', 'a, b'], ['Bo', 'say "hi"']]),
        'name,note\nAna,"a, b"\nBo,"say ""hi"""');
  });

  test('numbers read through degree signs and thousands separators', () {
    expect(sheetNumber('12.5°'), 12.5);
    expect(sheetNumber('1,200'), 1200);
    expect(sheetNumber('Leo'), isNull);
  });

  testWidgets('editor sorts, shows column stats and graphs a numeric column', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CaseSheetEditor(
        caseId: 'c',
        sheet: const {
          'title': 'Sun degrees',
          'columns': ['label', 'Sun degree'],
          'rows': [['Mom', '120'], ['Ana', '30'], ['Gran', '300']],
        },
        onCaseChanged: (_) {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sheet_graph')), findsOneWidget);
    expect(find.textContaining('Σ 450'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sheet_col_1')));
    await tester.pumpAndSettle();
    final first = tester.widget<Text>(find.descendant(
        of: find.byKey(const Key('sheet_cell_0_0')), matching: find.byType(Text)));
    expect(first.data, 'Ana', reason: 'sorted ascending by the numeric column');
  });

  test('CSV import handles quotes, semicolons and tabs', () {
    expect(parseCsv('a,b\n"x, y","say ""hi"""\n'), [['a', 'b'], ['x, y', 'say "hi"']]);
    expect(parseCsv('Date;Close\n2024-01-02;10,5'), [['Date', 'Close'], ['2024-01-02', '10,5']]);
    expect(parseCsv('a\tb\n1\t2'), [['a', 'b'], ['1', '2']]);
  });

  test('price columns are recognised by name', () {
    final o = ohlcColumns(['Date', 'Open', 'High', 'Low', 'Close', 'Volume'])!;
    expect([o.date, o.open, o.high, o.low, o.close], [0, 1, 2, 3, 4]);
    expect(ohlcColumns(['Date', 'Close']), isNull);
    expect(formatJdDate(julianDay(DateTime.utc(2024, 4, 1))), '2024-04-01');
  });

  final prices = {
    'title': 'BTC',
    'columns': ['Date', 'Open', 'High', 'Low', 'Close'],
    'rows': [
      for (var d = 0; d < 120; d++)
        [
          '2024-${(1 + d ~/ 30).toString().padLeft(2, '0')}-${(1 + d % 28).toString().padLeft(2, '0')}',
          '${100 + d}', '${105 + d}', '${95 + d}', '${d.isEven ? 103 + d : 98 + d}',
        ],
    ],
  };

  testWidgets('price history offers candles', (tester) async {
    await tester.pumpWidget(MaterialApp(home: CaseSheetEditor(caseId: 'c', sheet: prices, onCaseChanged: (_) {})));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Candles'), 300, scrollable: find.descendant(of: find.byKey(const Key('sheet_editor_list')), matching: find.byType(Scrollable)).first);
    await tester.tap(find.text('Candles'));
    await tester.pumpAndSettle();
    final painter = tester.widget<CustomPaint>(
        find.descendant(of: find.byKey(const Key('sheet_graph')), matching: find.byType(CustomPaint))).painter as SheetGraphPainter;
    expect(painter.mode, 'candles');
    expect(painter.points.length, 120);
  });

  testWidgets('sky events overlay a dated sheet', (tester) async {
    await tester.pumpWidget(MaterialApp(home: CaseSheetEditor(caseId: 'c', sheet: prices, onCaseChanged: (_) {})));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('sheet_sky_toggle')), 300, scrollable: find.descendant(of: find.byKey(const Key('sheet_editor_list')), matching: find.byType(Scrollable)).first);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('sheet_sky_toggle')));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Sky events in this range'), 300,
        scrollable: find.descendant(of: find.byKey(const Key('sheet_editor_list')), matching: find.byType(Scrollable)).first);
    await tester.scrollUntilVisible(find.textContaining('Mercury stations retrograde'), 300,
        scrollable: find.descendant(of: find.byKey(const Key('sheet_editor_list')), matching: find.byType(Scrollable)).first);
    // Mercury stationed retrograde on 1 April 2024.
    expect(find.textContaining('Mercury stations retrograde'), findsWidgets);
    expect(find.textContaining('Full Moon'), findsWidgets);
  }, skip: !ParabolaBridge.isAvailable);

  testWidgets('a dated row casts as a chart at the chosen exchange', (tester) async {
    Object? args;
    await tester.pumpWidget(MaterialApp(
      home: CaseSheetEditor(caseId: 'c', sheet: prices, onCaseChanged: (_) {}),
      onGenerateRoute: (s) {
        args = s.arguments;
        return MaterialPageRoute(builder: (_) => const Text('chart'));
      },
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheet_cast_place')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New York (NYSE / Nasdaq)').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('sheet_cast_0')));
    await tester.tap(find.byKey(const Key('sheet_cast_0')));
    await tester.pumpAndSettle();
    final a = args as Map;
    expect(a['location'], 'New York (NYSE / Nasdaq)');
    // 2024-01-01 opening bell 14:30 UTC.
    expect((a['chartData'] as Map)['jdUt'], closeTo(2460310.5 + 14.5 / 24, 1e-6));
  });
}
