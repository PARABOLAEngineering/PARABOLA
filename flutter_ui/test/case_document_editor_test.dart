import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/widgets/case/case_document_editor.dart';

void main() {
  testWidgets('markdown preview renders headings, emphasis, lists and embeds', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MarkdownDocumentView(
            text: '# Family Suns\n\nThe **Sun** sits in *Cancer*.\n- Gran\n1. Mom\n> quoted\n---\n'
                '[[chart:mom]]\n[[sheet:s1]]',
            charts: const [{'id': 'mom', 'label': 'Mom'}],
            chartFacts: const {
              'mom': {'Sun sign': 'Cancer', 'Moon sign': 'Leo', 'date': '1975-07-12', 'place': ''},
            },
            sheets: const [
              {
                'id': 's1',
                'title': 'Suns',
                'columns': ['label', 'Sun sign'],
                'rows': [['Mom', 'Cancer']],
              },
            ],
          ),
        ),
      ),
    ));
    expect(find.text('Family Suns'), findsOneWidget);
    expect(find.text('•'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    final chart = find.byKey(const Key('doc_chart_embed_mom'));
    expect(chart, findsOneWidget);
    expect(find.descendant(of: chart, matching: find.textContaining('☉ Cancer')), findsOneWidget);
    expect(find.byKey(const Key('doc_sheet_embed_s1')), findsOneWidget);
  });

  testWidgets('toolbar formats the selection and counts words', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: CaseDocumentEditor(
        caseId: 'c',
        charts: const [{'id': 'mom', 'label': 'Mom'}],
        sheets: const [],
        onCaseChanged: (_) {},
      ),
    ));
    await tester.enterText(find.byKey(const Key('doc_body')), 'hello world');
    final field = tester.widget<TextField>(find.byKey(const Key('doc_body')));
    field.controller!.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.tap(find.byTooltip('Bold'));
    await tester.pump();
    expect(field.controller!.text, '**hello** world');
    expect(find.textContaining('2 words · unsaved'), findsOneWidget);

    await tester.tap(find.byKey(const Key('doc_insert_chart')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('doc_embed_chart_mom')));
    await tester.pumpAndSettle();
    expect(field.controller!.text, contains('[[chart:mom]]'));

    await tester.tap(find.byKey(const Key('doc_toggle_preview')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('doc_chart_embed_mom')), findsOneWidget);
  });
}
