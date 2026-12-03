import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/knowledgebase_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/astro_info_tooltip.dart';

void main() {
  tearDown(() {
    ParabolaFeatureGates.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  group('NASA Knowledgebase, Phenomena & Public-Domain Library', () {
    test('Rust FFI phenomena & public-domain EPUB/PDF/HTML library work when native lib loaded', () {
      if (!ParabolaBridge.isAvailable) return;

      final items = ParabolaBridge().getPlanetaryPhenomena(jdUt: 2461213.0);
      // The ten major bodies need no external data. Chiron (id 15) is a
      // centaur resolved from the mounted ephemeris pack, so a checkout
      // without the pack legitimately returns ten items; the engine reports
      // the missing data instead of fabricating a position.
      expect(items.length, greaterThanOrEqualTo(10));
      for (final name in const [
        'Sun',
        'Moon',
        'Mercury',
        'Venus',
        'Mars',
        'Jupiter',
        'Saturn',
        'Uranus',
        'Neptune',
        'Pluto',
      ]) {
        expect(items.any((e) => e['name'] == name), isTrue,
            reason: 'Missing phenomena for $name');
      }
      final chiron = items.where((e) => e['name'] == 'Chiron');
      // Chiron is a centaur resolved from the mounted ephemeris pack. A
      // checkout without the pack legitimately returns only the ten major
      // bodies; a pack with centaurs must add Chiron.
      if (items.length > 10) {
        expect(chiron.isNotEmpty, isTrue,
            reason: 'Chiron resolves but is missing from the sky phenomena');
      }

      final sun = items.firstWhere((e) => e['name'] == 'Sun');
      expect(sun['northSeason'], 'Earth N. Summer');
      expect((sun['solarLongitudeLsDeg'] as num).toDouble(), closeTo(90.0, 1.0));

      final saturn = items.firstWhere((e) => e['name'] == 'Saturn');
      expect(saturn['hasDistinctSeasons'], isTrue);
      expect((saturn['illuminatedFraction'] as num).toDouble(), greaterThan(0.95));

      final books = ParabolaBridge().listLibraryBooks();
      expect(books.length, greaterThanOrEqualTo(13));
      for (final expectedId in const [
        'ptolemy_tetrabiblos',
        'lilly_christian_astrology',
        'surya_siddhanta_1860',
        'varahamihira_brihat_jataka_1885',
        'varahamihira_brihat_samhita_1884',
        'brennand_hindu_astronomy_1896',
        'allen_star_names_1899',
        'newcomb_spherical_astronomy_1906',
        'bphs_parashara_ref',
      ]) {
        expect(books.any((b) => b['id'] == expectedId), isTrue,
            reason: 'Missing library book $expectedId');
      }

      final surya = ParabolaBridge().readLibraryBook(
        bookId: 'surya_siddhanta_1860',
        offsetChars: 0,
        maxChars: 800,
        search: 'Jupiter',
      );
      expect(surya, isNotNull);
      expect(surya!['available'], isTrue);
      expect((surya['totalChars'] as num).toInt(), greaterThan(900000));

      final tmpDir = Directory.systemTemp.createTempSync('parabola_ffibook_');
      try {
        final epubExp = ParabolaBridge().exportLibraryBook(
          bookId: 'ptolemy_tetrabiblos',
          format: 'epub',
          outPath: '${tmpDir.path}/ptolemy.epub',
        );
        expect(epubExp?['mimeType'], 'application/epub+zip');
        expect(File('${tmpDir.path}/ptolemy.epub').readAsBytesSync().take(4).toList(),
            [0x50, 0x4b, 0x03, 0x04]);

        final htmlExp = ParabolaBridge().exportLibraryBook(
          bookId: 'surya_siddhanta_1860',
          format: 'html',
          outPath: '${tmpDir.path}/surya.html',
        );
        expect(htmlExp?['mimeType'], 'text/html');
        expect(File('${tmpDir.path}/surya.html').readAsStringSync(),
            contains('<!DOCTYPE html>'));

        final pdfExp = ParabolaBridge().exportLibraryBook(
          bookId: 'galileo_sidereus_nuncius',
          format: 'pdf',
          outPath: '${tmpDir.path}/galileo.pdf',
        );
        expect(pdfExp?['mimeType'], 'application/pdf');
        final pdfStr =
            String.fromCharCodes(File('${tmpDir.path}/galileo.pdf').readAsBytesSync().take(8));
        expect(pdfStr, startsWith('%PDF-1.4'));
      } finally {
        tmpDir.deleteSync(recursive: true);
      }
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'KnowledgebaseScreen renders NASA articles, Jyotish library filter, and opens system viewer at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          final openedCalls = <(String path, String? mime)>[];
          ParabolaPlatformService.instance.hasConfiguredEpubReaderOverride =
              () async => true;
          ParabolaPlatformService.instance.openFileOverride =
              (path, {mimeType}) async {
            openedCalls.add((path, mimeType));
            return File(path).existsSync();
          };

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: const KnowledgebaseScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('knowledgebase_screen')), findsOneWidget);

          // Filter astronomy concepts (Galactic Center, Syzygy, Perigee)
          final astroCat = find.byKey(const Key('kb_cat_astronomy'));
          await tester.ensureVisible(astroCat);
          await tester.pumpAndSettle();
          await tester.tap(astroCat);
          await tester.pumpAndSettle();

          final gcTile = find.byKey(const Key('kb_article_tile_kb://astronomy/galactic-center'));
          expect(gcTile, findsOneWidget);
          await tester.tap(gcTile);
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining('PIA12348'), findsWidgets);
          expect(find.textContaining('Sagittarius A*'), findsWidgets);

          // Dismiss modal
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();

          // Reopened Classical Library tab is visible in release defaults
          expect(find.byKey(const Key('kb_tab_library')), findsOneWidget);
          await tester.tap(find.byKey(const Key('kb_tab_library')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('public_domain_library_list')), findsOneWidget);

          // Filter by Jyotish & Sidereal and launch Surya-Siddhanta in configured viewer
          final jyotishChip = find.byKey(const Key('lib_filter_jyotish_sidereal'));
          await tester.ensureVisible(jyotishChip);
          await tester.tap(jyotishChip);
          await tester.pumpAndSettle();

          final suryaBtn = find.byKey(const Key('open_book_surya_siddhanta_1860'));
          await tester.scrollUntilVisible(
            suryaBtn,
            180.0,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('public_domain_library_list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.ensureVisible(suryaBtn);
          await tester.pumpAndSettle();
          await tester.tap(suryaBtn);
          await tester.pumpAndSettle();

          // Opens external viewer rather than deprecated raw-text modal
          expect(find.byKey(const Key('ebook_reader_modal')), findsNothing);
          expect(openedCalls, isNotEmpty);
          expect(openedCalls.last.$2, 'application/epub+zip');
          expect(File(openedCalls.last.$1).readAsBytesSync().take(4).toList(),
              [0x50, 0x4b, 0x03, 0x04]);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'Library viewer cascades EPUB -> Browser HTML -> PDF (Google Drive) and supports Browser HTML selection',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final attempted = <(String path, String? mime, bool accepted)>[];
        ParabolaPlatformService.instance.hasConfiguredEpubReaderOverride =
            () async => true;
        ParabolaPlatformService.instance.openFileOverride =
            (path, {mimeType}) async {
          final accept = mimeType == 'application/pdf';
          attempted.add((path, mimeType, accept));
          return accept;
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const KnowledgebaseScreen(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('kb_tab_library')));
        await tester.pumpAndSettle();

        final libScrollable = find
            .descendant(
              of: find.byKey(const Key('public_domain_library_list')),
              matching: find.byType(Scrollable),
            )
            .first;

        final ptolemyBtn = find.byKey(const Key('open_book_ptolemy_tetrabiblos'));
        await tester.scrollUntilVisible(
          ptolemyBtn,
          160.0,
          scrollable: libScrollable,
        );
        await tester.ensureVisible(ptolemyBtn);
        await tester.pumpAndSettle();
        if (tester.getCenter(ptolemyBtn).dy > 740) {
          await tester.drag(libScrollable, const Offset(0, -160));
          await tester.pumpAndSettle();
        }
        await tester.tap(ptolemyBtn);
        await tester.pumpAndSettle();

        // Cascade tried EPUB (rejected), HTML (rejected), PDF (accepted!)
        expect(attempted.map((e) => e.$2).toList(), [
          'application/epub+zip',
          'text/html',
          'application/pdf',
        ]);
        final pdfBytes = File(attempted.last.$1).readAsBytesSync();
        expect(String.fromCharCodes(pdfBytes.take(8)), '%PDF-1.4');

        // Verify explicit Browser HTML viewer option
        attempted.clear();
        ParabolaPlatformService.instance.openFileOverride =
            (path, {mimeType}) async {
          attempted.add((path, mimeType, true));
          return true;
        };

        final htmlChip = find.byKey(const Key('lib_fmt_html'));
        await tester.scrollUntilVisible(
          htmlChip,
          -180.0,
          scrollable: libScrollable,
        );
        await tester.ensureVisible(htmlChip);
        await tester.pumpAndSettle();
        await tester.tap(htmlChip);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          ptolemyBtn,
          160.0,
          scrollable: libScrollable,
        );
        await tester.ensureVisible(ptolemyBtn);
        await tester.pumpAndSettle();
        if (tester.getCenter(ptolemyBtn).dy > 740) {
          await tester.drag(libScrollable, const Offset(0, -160));
          await tester.pumpAndSettle();
        }
        await tester.tap(ptolemyBtn);
        await tester.pumpAndSettle();

        expect(attempted.length, 1);
        expect(attempted.first.$2, 'text/html');
        expect(
          File(attempted.first.$1).readAsStringSync(),
          contains('<!DOCTYPE html>'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('AstroInfoTooltipBadge popover hyperlinking opens Knowledgebase modal', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(
              child: AstroInfoTooltipBadge(
                label: 'Syzygy',
                summary: 'Straight-line gravitational alignment (New/Full Moon).',
                kbSlug: 'kb://astronomy/syzygy',
                bulletFacts: ['Tidal Spring Tides', 'Saros Eclipse Cycles'],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Syzygy'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('astro_tooltip_popover')), findsOneWidget);
      expect(find.text('Tidal Spring Tides'), findsNothing);
      expect(find.textContaining('Tidal Spring Tides'), findsOneWidget);

      await tester.tap(find.byKey(const Key('tooltip_open_kb_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
      expect(find.textContaining('AFRC2017-0233-009'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Dashboard exposes NASA Knowledgebase button & science tooltip chips', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          routes: {
            '/': (_) => const DashboardScreen(),
            '/knowledgebase': (_) => const KnowledgebaseScreen(),
          },
        ),
      );
      await tester.pump();
      if (ParabolaBridge.isAvailable) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('dashboard_knowledgebase_btn')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_tip_galactic_center')), findsNothing);
      expect(find.byKey(const Key('dashboard_tip_syzygy')), findsNothing);
      expect(find.byKey(const Key('dashboard_tip_perigee')), findsNothing);
      expect(find.byKey(const Key('dashboard_tip_seasons')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('dashboard_knowledgebase_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dashboard_knowledgebase_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('knowledgebase_screen')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ChartViewScreen PlanetInspector renders NASA link & opens Knowledgebase', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          onGenerateRoute: (settings) => MaterialPageRoute(
            settings: RouteSettings(
              arguments: {
                'label': 'Solstice Check',
                'location': 'Greenwich, UK',
                'hasLocation': true,
                'hsys': 'W',
                'chartData': {
                  'jdUt': 2461213.0,
                  'lat': 51.4779,
                  'lon': -0.0015,
                  'hsys': 'W',
                },
              },
            ),
            builder: (_) => const ChartViewScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (ParabolaBridge.isAvailable) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 350)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }

      // Tap Saturn glyph on chart to inspect it
      final saturnGlyph = find.byKey(const Key('chart_planet_glyph_6'));
      if (saturnGlyph.evaluate().isNotEmpty) {
        await tester.tap(saturnGlyph);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final kbBadge = find.byKey(const Key('planet_inspector_kb_link'));
        expect(kbBadge, findsOneWidget);
        await tester.ensureVisible(kbBadge);
        await tester.pump();
        await tester.tap(kbBadge);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('astro_tooltip_popover')), findsOneWidget);
        await tester.tap(find.byKey(const Key('tooltip_open_kb_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
