import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/widgets/case/case_document_editor.dart';
import 'package:flutter_ui/widgets/case/course_view.dart';
import 'package:flutter_ui/widgets/case/document_presenter.dart';

const deck = '# Intro\nWelcome\nNote: smile and breathe\n---\n## Mom\n[[chart:mom]]\n---\n\n---\n# End\nNote: thank them';

void main() {
  test('splits slides on --- and drops empty ones', () {
    final s = splitSlides(deck);
    expect(s, hasLength(3));
    expect(s[1], contains('[[chart:mom]]'));
    expect(splitSlides('a\n--- \nb'), ['a', 'b']);
    expect(splitSlides('a\n----\nb'), ['a\n----\nb']);
  });

  test('extracts speaker notes and headings', () {
    final p = splitSpeakerNotes(splitSlides(deck).first);
    expect(p.body, '# Intro\nWelcome');
    expect(p.notes, ['smile and breathe']);
    expect(slideHeading(p.body), 'Intro');
    expect(slideHeading('plain **line**'), 'plain line');
  });

  test('course lessons keep their order and expand for presenting', () {
    const course = 'Intro text\n[[doc:b]]\nmiddle\n[[doc:a]]\n  [[doc:c]]  ';
    expect(courseLessonIds(course), ['b', 'a', 'c']);
    final docs = [
      {'id': 'a', 'title': 'Alpha', 'content': 'A body'},
      {'id': 'b', 'title': 'Beta', 'content': 'B body'},
    ];
    final slides = splitSlides(expandLessons(course, docs));
    expect(slides.indexOf('# Beta'), lessThan(slides.indexOf('# Alpha')));
    expect(slides, contains('[[doc:c]]')); // missing lesson stays visible
  });

  test('HTML export has every slide and no speaker notes', () {
    final html = exportDocumentHtml(
      title: 'Talk <1>',
      text: deck,
      charts: const [{'id': 'mom', 'label': 'Mom'}],
      chartFacts: const {'mom': {'Sun sign': 'Cancer'}},
    );
    expect('<section'.allMatches(html), hasLength(3));
    expect(html, contains('<h2>Intro</h2>'));
    expect(html, contains('Chart: Mom · Sun Cancer'));
    expect(html, contains('Talk &lt;1&gt;'));
    expect(html, isNot(contains('smile')));
    expect(html, isNot(contains('thank them')));
    expect(html, isNot(contains('[[chart')));
  });

  testWidgets('keyboard navigation, black screen and Esc', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => DocumentPresenter.open(context, title: 'Talk', text: deck),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    String counter() => tester.widget<Text>(find.byKey(const Key('presenter_counter'))).data!;
    expect(counter(), '1 / 3');
    expect(find.byKey(const Key('presenter_panel')), findsOneWidget);
    expect(find.text('smile and breathe'), findsOneWidget);
    expect(find.text('Next: Mom'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(counter(), '2 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(counter(), '3 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(counter(), '3 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(counter(), '1 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(counter(), '3 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(counter(), '2 / 3');
    expect(find.byKey(const Key('doc_chart_embed_mom')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.byKey(const Key('presenter_blank')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.byKey(const Key('presenter_blank')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('presenter_counter')), findsNothing);
  });

  testWidgets('narrow window hides the presenter panel and speaker notes', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: DocumentPresenter(title: 'T', slides: splitSlides(deck))));
    expect(find.byKey(const Key('presenter_panel')), findsNothing);
    expect(find.textContaining('smile'), findsNothing);
  });

  testWidgets('doc embeds render as lesson cards that open the lesson', (tester) async {
    String? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MarkdownDocumentView(
          text: '[[doc:a]]',
          docs: const [{'id': 'a', 'title': 'Alpha'}],
          onOpenDoc: (id) => opened = id,
        ),
      ),
    ));
    await tester.tap(find.text('Alpha'));
    expect(opened, 'a');
  });

  testWidgets('course view lists lessons in order and tracks progress', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CourseView(
        courseKey: 'test',
        title: 'Course',
        text: 'Welcome\n[[doc:b]]\n[[doc:a]]',
        docs: const [
          {'id': 'a', 'title': 'Alpha', 'content': 'A'},
          {'id': 'b', 'title': 'Beta', 'content': 'B'},
        ],
      ),
    ));
    expect(tester.getTopLeft(find.text('1. Beta')).dy, lessThan(tester.getTopLeft(find.text('2. Alpha')).dy));
    expect(find.text('Lessons · 0 of 2 complete'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const Key('course_lesson_a')), matching: find.byType(Checkbox)));
    await tester.pump();
    expect(find.text('Lessons · 1 of 2 complete'), findsOneWidget);
  });
}
