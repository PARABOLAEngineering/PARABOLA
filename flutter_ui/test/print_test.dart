import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/print/pdf_writer.dart';
import 'package:flutter_ui/print/print_document.dart';
import 'package:flutter_ui/print/print_jobs.dart';
import 'package:flutter_ui/print/print_sheet.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/app_shortcuts.dart';

final l = lookupAppLocalizations(const Locale('en'));

PrintLayout layoutOf(PrintJob job, {PrintPaper paper = PrintPaper.a4, Set<int>? sections, TextDirection dir = TextDirection.ltr}) =>
    PrintLayout(job: job, paper: paper, landscape: job.landscape, sections: sections, direction: dir, footer: (p, n) => '$p/$n');

PrintJob job(List<PrintBlock> blocks) => PrintJob(title: 'T', sections: [PrintSection('S', blocks)]);

String allText(PrintLayout p) => [for (var i = 0; i < p.pageCount; i++) p.spokenPage(i)].join('\n');

void main() {
  group('PDF writer', () {
    test('every cross-reference points at its object and the title survives Unicode', () {
      final px = Uint8List.fromList([for (var i = 0; i < 6; i++) ...[10 * i, 200, 30, 255]]);
      final bytes = writePdf(
        pages: [PdfPageImage.fromRgba(px, 3, 2), PdfPageImage.fromRgba(px, 3, 2, gray: true)],
        widthPt: 595.28,
        heightPt: 841.89,
        title: 'Ñandú ☉ 😀',
        language: 'es',
      );
      final s = latin1.decode(bytes);
      expect(s, startsWith('%PDF-1.4'));
      expect(s, endsWith('%%EOF\n'));
      expect(RegExp(r'/Type /Page /Parent').allMatches(s), hasLength(2));
      final xref = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(s)![1]!);
      expect(s.substring(xref, xref + 4), 'xref');
      final offsets = RegExp(r'^(\d{10}) 00000 n ', multiLine: true).allMatches(s.substring(xref)).toList();
      for (final (i, m) in offsets.indexed) {
        expect(s.substring(int.parse(m[1]!)), startsWith('${i + 1} 0 obj'));
      }
      final hex = RegExp(r'/Title <FEFF([0-9A-F]+)>').firstMatch(s)![1]!;
      expect(String.fromCharCodes([for (var i = 0; i < hex.length; i += 4) int.parse(hex.substring(i, i + 4), radix: 16)]), 'Ñandú ☉ 😀');
    });

    test('pixels round-trip; transparency becomes white paper', () {
      final px = Uint8List.fromList([255, 0, 0, 255, 0, 0, 0, 0, 1, 2, 3, 255, 9, 9, 9, 255]);
      final raw = ZLibDecoder().convert(PdfPageImage.fromRgba(px, 2, 2).data);
      expect(raw.sublist(0, 7), [2, 255, 0, 0, 255, 255, 255]);
      expect(raw.sublist(8), [for (final (a, b) in const [(1, 255), (2, 0), (3, 0), (9, 255), (9, 255), (9, 255)]) (a - b) % 256]);
      final gray = ZLibDecoder().convert(PdfPageImage.fromRgba(px, 2, 2, gray: true).data);
      expect(gray.sublist(0, 3), [2, 76, 255]);
    });
  });

  group('layout', () {
    test('a long table keeps every row and repeats its header on each page', () {
      final p = layoutOf(job([PrintTable(const ['N', 'Text'], [for (var i = 0; i < 300; i++) ['row$i', 'x']])]));
      expect(p.pageCount, greaterThan(3));
      final text = allText(p);
      for (final i in [0, 150, 299]) {
        expect(text, contains('row$i, x'));
      }
    });

    test('a paragraph longer than a page is split without losing words', () {
      final words = [for (var i = 0; i < 4000; i++) 'w$i'];
      final p = layoutOf(job([PrintText(words.join(' '))]));
      expect(p.pageCount, greaterThan(1));
      expect(p.wordsForTest, words);
    });

    test('wide tables split into bands that all keep the first column', () {
      final p = layoutOf(job([PrintTable([for (var c = 0; c < 30; c++) 'c$c'], [[for (var c = 0; c < 30; c++) 'v$c']])]));
      final text = allText(p);
      for (var c = 0; c < 30; c++) {
        expect(text, contains('v$c'));
      }
      expect('v0, '.allMatches(text).length, greaterThan(1));
    });

    test('switched-off sections stay out; nothing selected still gives one page', () {
      const j = PrintJob(title: 'T', sections: [
        PrintSection('A', [PrintText('alpha')]),
        PrintSection('B', [PrintText('beta')], included: false),
      ]);
      expect(allText(layoutOf(j)), allOf(contains('alpha'), isNot(contains('beta'))));
      expect(allText(layoutOf(j, sections: {1})), allOf(contains('beta'), isNot(contains('alpha'))));
      expect(layoutOf(j, sections: {}).pageCount, 1);
    });

    test('right-to-left lays out and paints', () {
      final p = layoutOf(job([const PrintText('مرحبا'), const PrintFacts([('a', 'b')]), const PrintTable(['a', 'b'], [['1', '2']])]), dir: TextDirection.rtl);
      expect(p.pageCount, 1);
    });

    test('paper follows the country', () {
      expect(PrintPaper.forCountry('US'), PrintPaper.letter);
      expect(PrintPaper.forCountry('ES'), PrintPaper.a4);
      expect(PrintPaper.forCountry(null), PrintPaper.a4);
    });
  });

  test('painting in paper colours leaves the theme on screen alone', () {
    final before = AppTheme.palette.id;
    AppThemeController.instance.withPaintPalette(kPaperPalette, () => expect(AppTheme.palette.id, 'paper'));
    expect(() => AppThemeController.instance.withPaintPalette(kPaperPalette, () => throw StateError('x')), throwsStateError);
    expect(AppTheme.palette.id, before);
  });

  group('documents', () {
    test('a PowerGlove calculation prints when each hit happens, and its script', () {
      final j = calculationJob(l, {
        'title': 'Scan',
        'scriptSource': 'SCAN 1',
        'sections': [
          {
            'heading': 'Windows',
            'columns': ['sign(Saturn)'],
            'rows': [
              {'peakUtc': '2020-01-12 16:59:30 UTC', 'startUtc': '2020-01-01T00:00:00Z', 'endUtc': '2020-02-01T00:00:00Z', 'cells': {'sign(Saturn)': 'Capricorn'}},
            ],
          },
        ],
      });
      final t = j.sections.first.blocks.whereType<PrintTable>().single;
      expect(t.rows.single, ['2020-01-12 16:59', '2020-01-01 00:00', '2020-02-01 00:00', 'Capricorn']);
      expect((j.sections.last.blocks.last as PrintText).text, 'SCAN 1');
    });

    test('locked records say so and give nothing away', () async {
      final secret = {'id': 'x', 'label': 'P', 'isLocked': true, 'year': 1990, 'month': 1, 'day': 2, 'locationName': 'Secretville'};
      final j = await caseJob(l, {
        'title': 'C',
        'charts': [secret],
        'notes': [{'title': 'N', 'isLocked': true, 'content': 'hush'}],
      }, 'c');
      final text = allText(layoutOf(j));
      expect(text, contains(l.printLocked));
      expect(text, isNot(anyOf(contains('Secretville'), contains('hush'), contains('1990'))));
    });

    test('engine results become facts and tables', () {
      final b = dataBlocks(l, {'op': 'x', 'sunLonDeg': 45.5, 'hits': [{'ageYears': 1.5, 'aspect': 'Trine'}], 'nested': {'ok': 'yes'}});
      expect((b.first as PrintFacts).facts.single, ('Sun lon deg', '15°30\'00" Taurus'));
      expect(b.whereType<PrintTable>().single.columns, ['Age years', 'Aspect']);
    });
  });

  group('with the core', () {
    final skip = !ParabolaBridge.isAvailable;

    test('family tree prints photos, birth data and unlinked people', () async {
      final b = ParabolaBridge();
      Map<String, dynamic> person(String id, String name, int y) =>
          {'id': id, 'label': name, 'role': 'natal', 'year': y, 'month': 7, 'day': 12, 'timeType': 'EXACT', 'timeStr': '06:30', 'timezone': 'UTC', 'locationName': 'Porto', 'locationKnown': true, 'lat': 41.15, 'lon': -8.61};
      final id = b.createCase(title: 'Fam', category: 'person', initialChart: person('a', 'Ada', 1950))!['id'] as String;
      final tmp = Directory.systemTemp.createTempSync('print_photo_');
      addTearDown(() {
        b.deleteCase(id);
        tmp.deleteSync(recursive: true);
      });
      b.upsertCaseChart(caseId: id, chart: person('b', 'Bea', 1980));
      b.upsertCaseChart(caseId: id, chart: person('c', 'Cleo', 1990));
      b.setCaseFamilyLinks(caseId: id, links: [{'fromChartId': 'a', 'toChartId': 'b', 'kind': 'parent'}]);
      final png = File('${tmp.path}/face.png')
        ..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=='));
      b.importChartPhoto(caseId: id, chartId: 'a', sourcePath: png.path, altText: '');
      final j = await familyTreeJob(l, b.getCase(id)!, id);
      expect(j.sections.first.blocks.whereType<PrintFigure>().single.label, l.printFamilyLabel(2));
      final people = j.sections[1].blocks.whereType<PrintTable>().single.rows;
      expect(people.map((r) => r.first), containsAll(['Ada', 'Bea', 'Cleo']));
      final ada = people.firstWhere((r) => r.first == 'Ada');
      expect(ada.join(' '), allOf(contains('06:30'), contains('Porto'), contains('Cancer'), contains('Bea')));
      final pdf = await layoutOf(j).toPdf();
      expect(latin1.decode(pdf!.sublist(0, 8)), '%PDF-1.4');
    }, skip: skip);
  });

  group('preview', () {
    tearDown(() => ParabolaPlatformService.instance.printPdfOverride = null);

    Widget app(Widget home, {GlobalKey<NavigatorState>? nav}) => MaterialApp(
          navigatorKey: nav,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: nav == null ? null : (_, child) => AppShortcuts(navigatorKey: nav, child: child!),
          home: home,
        );

    const twoParts = PrintJob(title: 'Doc / one', sections: [
      PrintSection('A', [PrintText('alpha')]),
      PrintSection('B', [PrintText('beta')], included: false),
    ]);

    testWidgets('choosing parts changes the pages; Print hands over a real PDF', (tester) async {
      (String, String)? sent;
      ParabolaPlatformService.instance.printPdfOverride = (path, title) async {
        expect(File(path).readAsBytesSync().take(5), latin1.encode('%PDF-'));
        sent = (path, title);
        return PrintOutcome.viewer;
      };
      await tester.pumpWidget(app(const PrintPreviewScreen(job: twoParts)));
      expect(find.bySemanticsLabel(RegExp('alpha')), findsOneWidget);
      await tester.tap(find.byKey(const Key('print_section_1')));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('alpha.*beta', dotAll: true)), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('print_now_btn')));
        for (var i = 0; i < 200 && sent == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pump();
      expect(sent?.$2, 'Doc / one');
      expect(sent!.$1, endsWith('Doc one.pdf'));
      expect(find.text(l.printOpenedInViewer), findsOneWidget);
    });

    testWidgets('fits a small phone at large text', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.6, child: app(const PrintPreviewScreen(job: twoParts))));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Cmd/Ctrl+P prints the page on top', (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(app(
        Scaffold(body: PrintScope(job: (_) => const PrintJob(title: 'Under', sections: [PrintSection('A', [PrintText('x')])]), child: const Text('home'))),
        nav: nav,
      ));
      nav.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: PrintScope(job: (_) => twoParts, child: const Focus(autofocus: true, child: Text('top'))))));
      await tester.pumpAndSettle();
      const mod = LogicalKeyboardKey.controlLeft; // tests run as Android
      await tester.sendKeyDownEvent(mod);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(mod);
      await tester.pumpAndSettle();
      expect(tester.widget<PrintPreviewScreen>(find.byType(PrintPreviewScreen)).job.title, 'Doc / one');
    });
  });
}
