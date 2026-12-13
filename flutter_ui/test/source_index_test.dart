import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/resource_library.dart';
import 'package:flutter_ui/services/source_index.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/kb/source_reading.dart';

const _saturn = 'kb://bodies/saturn';

Future<List<LibrarySection>> _sections(SourceBook b) async {
  final d = await rootBundle.load('assets/ebooks/${b.file}');
  return epubSections(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("Saturn's top Tetrabiblos hit is Ptolemy's Saturn paragraph in Book I ch. IV", () async {
    final idx = await SourceIndex.load();
    final books = idx.hitsFor(_saturn);
    expect(books.length, greaterThanOrEqualTo(8));
    final (book, hits) = books.firstWhere((b) => b.$1.id == 'ptolemy_tetrabiblos');
    expect(hits.length, inInclusiveRange(2, 10));
    final top = hits.first;
    expect(top.heading, contains('CHAPTER IV THE INFLUENCES OF THE PLANETARY ORBS'));
    final secs = await _sections(book);
    expect(secs[top.section].paragraphs[top.paragraph], startsWith('Saturn produces cold and dryness'));
    expect(idx.hitsFor('kb://traditions/tarot'), isEmpty);
  });

  test('every indexed paragraph contains its term (Dart and Python parse alike)', () async {
    final idx = await SourceIndex.load();
    final checked = <String>{};
    for (final b in idx.books) {
      final secs = await _sections(b);
      for (final slug in const [_saturn, 'kb://bodies/moon', 'kb://signs/leo', 'kb://houses/10',
          'kb://lunations/eclipses', 'kb://nakshatras/rohini', 'kb://aspects/trine']) {
        for (final (book, hits) in idx.hitsFor(slug)) {
          if (book.id != b.id) continue;
          for (final h in hits) {
            final p = secs[h.section].paragraphs[h.paragraph];
            expect(p.toLowerCase(), contains(h.term.toLowerCase()), reason: '${b.id} $slug ${h.section}.${h.paragraph}');
            checked.add(b.id);
          }
        }
      }
    }
    expect(checked.length, idx.books.length);
  });

  testWidgets('button → book picker → reader at the passage, announced, with next/previous', (tester) async {
    final dir = Directory.systemTemp.createTempSync('source_reading_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LibraryStore(dir);
    // Futures from the real event loop must not be awaited in the fake-async test body.
    final idx = (await tester.runAsync(() => SourceIndex.load()))!;
    final total = idx.hitsFor(_saturn).firstWhere((b) => b.$1.id == 'ptolemy_tetrabiblos').$2.length;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          SourceReadingButton(slug: _saturn, topic: 'Saturn', store: store),
          const SourceReadingButton(slug: 'kb://traditions/tarot', topic: 'Tarot', key: Key('tarot')),
        ]),
      ),
    ));
    // The index future completed in the real zone; let its listeners run there.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kb_read_sources_btn')), findsOneWidget, reason: 'hidden for a topic with no hits');
    expect(find.bySemanticsLabel(RegExp(r'^Read traditional sources about Saturn: \d+ passages in \d+ bundled books$')),
        findsOneWidget);

    await tester.tap(find.byKey(const Key('kb_read_sources_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Read about Saturn in'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Tetrabiblos.*: \d+ passages about Saturn$')), findsOneWidget);

    await tester.tap(find.byKey(const Key('source_book_ptolemy_tetrabiblos')));
    // The EPUB asset loads on the real event loop; alternate until the reader is up.
    for (var i = 0; i < 20 && find.byKey(const Key('library_reader')).evaluate().isEmpty; i++) {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library_reader')), findsOneWidget);
    expect(find.text('Passage 1 of $total about Saturn'), findsWidgets);
    expect(find.textContaining('Saturn produces cold', findRichText: true), findsOneWidget);
    expect(
        AppThemeController.instance.recentAnnouncements.last,
        allOf(startsWith('Passage 1 of $total about Saturn, Tetrabiblos'),
            contains('CHAPTER IV THE INFLUENCES OF THE PLANETARY ORBS')));
    expect(tester.getSemantics(find.byKey(const Key('source_passage_banner'))).flagsCollection.isHeader, isTrue);

    await tester.tap(find.byKey(const Key('source_next_hit')));
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.recentAnnouncements.last, startsWith('Passage 2 of $total about Saturn'));
    expect(find.text('Passage 2 of $total about Saturn'), findsWidgets);

    await tester.tap(find.byKey(const Key('source_hits_btn')));
    await tester.pumpAndSettle();
    expect(find.text('More about Saturn in this book'), findsOneWidget);
    await tester.tap(find.byKey(const Key('source_hit_0')));
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.recentAnnouncements.last, startsWith('Passage 1 of $total about Saturn'));
  });
}
