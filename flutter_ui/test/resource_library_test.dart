import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/resource_library_screen.dart';
import 'package:flutter_ui/services/resource_library.dart';

const _gutenberg = '''
The Project Gutenberg eBook of Test Book
This eBook is for the use of anyone anywhere.

*** START OF THE PROJECT GUTENBERG EBOOK TEST BOOK ***

TEST BOOK

A short preface about the stars.

CHAPTER I

OF THE PLANETS

Saturn is cold and dry,
and slow in motion.

Jupiter is temperate.

CHAPTER II

Of the houses. The ascendant signifies life.

Book II. RUNNING HEAD
Book II. RUNNING HEAD 12

More text on the houses.

*** END OF THE PROJECT GUTENBERG EBOOK TEST BOOK ***

Section 1. General Terms of Use...
''';

void main() {
  test('stripGutenberg drops header and footer, keeps body', () {
    final s = stripGutenberg(_gutenberg.replaceAll('\n', '\r\n'));
    expect(s.startsWith('TEST BOOK'), isTrue);
    expect(s.endsWith('More text on the houses.'), isTrue);
    expect(s.contains('Project Gutenberg'), isFalse);
    expect(stripGutenberg('  plain text  '), 'plain text');
  });

  test('splitSections finds headings, joins wrapped lines, skips running heads', () {
    final secs = splitSections(stripGutenberg(_gutenberg));
    expect(secs.map((s) => s.title).toList(),
        ['Front matter', 'CHAPTER I — OF THE PLANETS', 'CHAPTER II', 'Book II. RUNNING HEAD']);
    expect(secs[1].paragraphs, ['Saturn is cold and dry, and slow in motion.', 'Jupiter is temperate.']);
    expect(secs[3].paragraphs, ['More text on the houses.']);
  });

  test('splitSections cuts heading-less texts into parts', () {
    final text = List.generate(450, (i) => 'Paragraph $i.').join('\n\n');
    final secs = splitSections(text);
    expect(secs.map((s) => s.title), ['Part 1', 'Part 2', 'Part 3']);
    expect(secs.last.paragraphs.length, 50);
  });

  test('citation names author, translator, year and section', () {
    final e = libraryCatalog.firstWhere((e) => e.id == 'ptolemy_tetrabiblos');
    expect(e.citation('CHAPTER I'), startsWith('Claudius Ptolemy, Tetrabiblos, or Quadripartite, trans. J. M. Ashmand (1822), CHAPTER I.'));
  });

  testWidgets('search finds a hit and opens the reader at its section', (tester) async {
    final dir = Directory.systemTemp.createTempSync('library_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LibraryStore(dir);
    final entry = libraryCatalog.first;
    File('${dir.path}/${entry.id}.txt').writeAsStringSync(stripGutenberg(_gutenberg));

    await tester.pumpWidget(MaterialApp(home: ResourceLibraryScreen(store: store)));
    expect(find.byKey(Key('library_open_${entry.id}')), findsOneWidget);
    expect(find.byKey(Key('library_download_${libraryCatalog[1].id}')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('library_search_field')), 'ascendant');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('1 result for "ascendant"'), findsOneWidget);

    await tester.tap(find.byKey(const Key('library_hit_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library_reader')), findsOneWidget);
    expect(find.text('CHAPTER II'), findsOneWidget);
    expect(tester.getSemantics(find.byKey(const Key('library_section_title'))).flagsCollection.isHeader, isTrue);

    await tester.tap(find.byKey(const Key('library_bookmark_btn')));
    await tester.pump();
    expect(store.bookmarks(entry), [2]);

    await tester.tap(find.byKey(const Key('library_contents_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Bookmarks'), findsOneWidget);
    await tester.tap(find.text('CHAPTER I — OF THE PLANETS'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library_section_title')), findsOneWidget);
    expect(find.textContaining('Saturn is cold', findRichText: true), findsOneWidget);
  });
}
