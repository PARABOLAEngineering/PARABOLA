import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/knowledgebase_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

void _resetNativeLensesIfAvailable() {
  if (!ParabolaBridge.isAvailable) return;
  try {
    ParabolaBridge().setKnowledgeLenses(
      showAllLenses: true,
      enabledLenses: kDefaultKnowledgeLenses,
    );
  } catch (_) {}
}

String _resolveSabianAssetsDir() {
  if (Directory('assets/knowledge/sabian').existsSync()) {
    return 'assets/knowledge/sabian';
  }
  if (Directory('flutter_ui/assets/knowledge/sabian').existsSync()) {
    return 'flutter_ui/assets/knowledge/sabian';
  }
  throw StateError('Sabian assets directory not found in cwd');
}

void main() {
  group('Sabian Symbols Knowledgebase, Public Domain Plates & Chart Integration', () {
    setUp(() {
      _resetNativeLensesIfAvailable();
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      _resetNativeLensesIfAvailable();
      AppThemeController.instance.resetForTest();
    });

    test('All 13 bundled Public Domain plates exist on disk with valid JPEG headers', () {
      final dir = _resolveSabianAssetsDir();
      const expectedFiles = [
        'cellarius_zodiac_wheel.jpg',
        'aries.jpg',
        'taurus.jpg',
        'gemini.jpg',
        'cancer.jpg',
        'leo.jpg',
        'virgo.jpg',
        'libra.jpg',
        'scorpio.jpg',
        'sagittarius.jpg',
        'capricorn.jpg',
        'aquarius.jpg',
        'pisces.jpg',
      ];

      for (final fileName in expectedFiles) {
        final f = File('$dir/$fileName');
        expect(f.existsSync(), isTrue, reason: 'Missing $dir/$fileName');
        final bytes = f.readAsBytesSync();
        expect(bytes.length, greaterThan(10240), reason: 'Too small: $fileName');
        // JPEG SOI marker: 0xFF 0xD8
        expect(bytes[0], 0xFF, reason: 'Invalid JPEG header byte 0 for $fileName');
        expect(bytes[1], 0xD8, reason: 'Invalid JPEG header byte 1 for $fileName');
      }
      expect(File('$dir/CREDITS.md').existsSync(), isTrue);
    });

    test('Catalog, 1-based rounding, overview article & FFI bridge resolve all 360 degrees', () {
      final catalog = resolveKnowledgeCatalog(category: 'sabian_symbols');
      expect(catalog.length, 360);
      expect(catalog.first['slug'], 'kb://sabian/aries-1');
      expect(catalog.last['slug'], 'kb://sabian/pisces-30');

      final overview = resolveKnowledgeArticle('kb://traditions/sabian-symbols')!;
      expect(overview['category'], 'traditions');
      expect(overview['imageAsset'], 'assets/knowledge/sabian/cellarius_zodiac_wheel.jpg');
      expect(overview['nasaCredit'], contains('Harmonia Macrocosmica'));

      expect(sabianSlugForLongitude(0.0), 'kb://sabian/aries-1');
      expect(sabianSlugForLongitude(29.99), 'kb://sabian/aries-30');
      expect(sabianSlugForLongitude(359.99), 'kb://sabian/pisces-30');
      expect(sabianSlugForLongitude(134.5), 'kb://sabian/leo-15');

      final aries1 = resolveKnowledgeArticle('kb://sabian/aries-1')!;
      expect(aries1['title'], contains('1° Aries'));
      expect(aries1['imageAsset'], 'assets/knowledge/sabian/aries.jpg');

      final leo15 = resolveKnowledgeArticle('parabola://v1/knowledge/sabian/leo-15')!;
      expect(leo15['title'], contains('15° Leo'));
      expect(leo15['subtitle'], contains('15° Aquarius'));
      expect(leo15['nasaCredit'], contains("Urania's Mirror"));

      if (ParabolaBridge.isAvailable) {
        final sym0 = ParabolaBridge().getSabianSymbol(lonDeg: 0.0);
        expect(sym0, isNotNull);
        expect(sym0!['index'], 1);
        expect(sym0['label'], '1° Aries');

        final symEndAries = ParabolaBridge().getSabianSymbol(lonDeg: 29.99);
        expect(symEndAries!['label'], '30° Aries');

        final symEndPisces = ParabolaBridge().getSabianSymbol(lonDeg: 359.99);
        expect(symEndPisces!['label'], '30° Pisces');

        final leoList = ParabolaBridge().listSabianSymbols(sign: 'Leo');
        expect(leoList.length, 30);

        final chartSab = ParabolaBridge().getChartSabianSymbols(
          jdUt: 2451545.0,
          lat: 51.5074,
          lon: -0.1278,
          hsys: 'W',
        );
        expect(chartSab, isNotNull);
        final placements = (chartSab!['placements'] as List).cast<Map>();
        expect(placements.any((p) => p['pointName'] == 'Sun'), isTrue);
        expect(placements.any((p) => p['pointName'] == 'Ascendant'), isTrue);
      }
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'KnowledgebaseScreen browses Sabian Symbols, filters Leo, jumps 15°, navigates Next/Prev/Polarity, and opens Overview at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              home: const KnowledgebaseScreen(),
            ),
          );
          await tester.pumpAndSettle();

          final sabianCat = find.byKey(const Key('kb_cat_sabian_symbols'));
          await tester.ensureVisible(sabianCat);
          await tester.pumpAndSettle();
          await tester.tap(sabianCat);
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('kb_sabian_jump_bar')), findsOneWidget);

          final leoChip = find.byKey(const Key('kb_sabian_sign_leo'));
          await tester.ensureVisible(leoChip);
          await tester.pumpAndSettle();
          await tester.tap(leoChip);
          await tester.pumpAndSettle();

          await tester.enterText(find.byKey(const Key('kb_sabian_deg_field')), '15');
          await tester.tap(find.byKey(const Key('kb_sabian_jump_open_btn')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining('15° Leo'), findsWidgets);
          expect(find.textContaining("Urania's Mirror"), findsWidgets);

          // Step Next -> 16° Leo, Prev -> 15° Leo, Polarity -> 15° Aquarius
          final modalScrollable = find
              .descendant(
                of: find.byKey(const Key('knowledge_article_modal')),
                matching: find.byWidgetPredicate(
                  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
                ),
              )
              .first;

          final nextBtn = find.byKey(const Key('kb_sabian_next_btn'));
          await tester.scrollUntilVisible(
            nextBtn,
            160,
            scrollable: modalScrollable,
          );
          await tester.ensureVisible(nextBtn);
          await tester.pumpAndSettle();
          await tester.tap(nextBtn);
          await tester.pumpAndSettle();
          expect(find.textContaining('16° Leo'), findsWidgets);

          final prevBtn = find.byKey(const Key('kb_sabian_prev_btn'));
          await tester.scrollUntilVisible(
            prevBtn,
            160,
            scrollable: modalScrollable,
          );
          await tester.ensureVisible(prevBtn);
          await tester.pumpAndSettle();
          await tester.tap(prevBtn);
          await tester.pumpAndSettle();
          expect(find.textContaining('15° Leo'), findsWidgets);

          final polarityBtn = find.byKey(const Key('kb_sabian_polarity_btn'));
          await tester.scrollUntilVisible(
            polarityBtn,
            160,
            scrollable: modalScrollable,
          );
          await tester.ensureVisible(polarityBtn);
          await tester.pumpAndSettle();
          await tester.tap(polarityBtn);
          await tester.pumpAndSettle();
          expect(find.textContaining('15° Aquarius'), findsWidgets);

          // Close modal and open Sabian Overview
          Navigator.of(
            tester.element(find.byKey(const Key('knowledge_article_modal'))),
          ).pop();
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('kb_sabian_overview_btn')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining('Harmonia Macrocosmica'), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'ChartViewScreen Planet Inspector surfaces clickable Sabian card opening KB sheet at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: const RouteSettings(
                  arguments: {
                    'label': 'J2000 Reference',
                    'type': 'natal',
                    'location': 'London, UK',
                    'hasLocation': true,
                    'hasHouses': true,
                    'hsys': 'W',
                    'chartData': {
                      'jdUt': 2451545.0,
                      'lat': 51.5074,
                      'lon': -0.1278,
                      'hsys': 'W',
                    },
                  },
                ),
                builder: (_) => const ChartViewScreen(),
              ),
            ),
          );
          await tester.pump();
          for (var i = 0; i < 25; i++) {
            if (find.byKey(const Key('chart_planet_glyph_6')).evaluate().isNotEmpty) {
              break;
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }

          final saturnGlyph = find.byKey(const Key('chart_planet_glyph_6'));
          expect(saturnGlyph, findsOneWidget);
          await tester.ensureVisible(saturnGlyph);
          await tester.pump();
          await tester.tap(saturnGlyph);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          // Tapping a body opens its tooltip; close it to reach the inspector.
          expect(find.byKey(const Key('body_tooltip')), findsOneWidget);
          await tester.tap(find.byKey(const Key('body_tooltip_close')));
          await tester.pump();

          final sabianCard = find.byKey(const Key('planet_inspector_sabian_card'));
          expect(sabianCard, findsOneWidget);
          await tester.ensureVisible(sabianCard);
          await tester.pump();
          await tester.tap(sabianCard);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining("Urania's Mirror"), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
