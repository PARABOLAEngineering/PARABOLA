import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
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

void main() {
  group('Every Year of Life (0..=120) in PARABOLA Knowledgebase', () {
    setUp(() {
      _resetNativeLensesIfAvailable();
      AppThemeController.instance.resetForTest();
      // Fresh vaults now default to the Modern lens suite; this test asserts
      // the all-lenses counts before filtering, so opt in explicitly.
      AppThemeController.instance.setKnowledgeLenses(
        showAllLenses: true,
        enabledLenses: kDefaultKnowledgeLenses,
        persistToRust: false,
      );
    });

    tearDown(() {
      _resetNativeLensesIfAvailable();
      AppThemeController.instance.resetForTest();
    });

    test('Catalog & FFI/Fallback resolve all 121 ages with exact Profection, Day/Night Firdaria & major transits', () {
      final catalog = resolveKnowledgeCatalog(category: 'years_of_life');
      expect(catalog.length, kMaxYearOfLifeAge + 1);
      expect(catalog.first['slug'], 'kb://years/age-0');
      expect(catalog.last['slug'], 'kb://years/age-120');

      final age0 = resolveKnowledgeArticle('kb://years/age-0')!;
      expect(age0['title'], contains('1st House Profection'));
      expect(age0['subtitle'], contains('Day: Sun–Sun'));
      expect(age0['subtitle'], contains('Night: Moon–Moon'));

      final age12 = resolveKnowledgeArticle('kb://age/12')!;
      expect(age12['slug'], 'kb://years/age-12');
      expect(age12['title'], contains('1st House Profection'));
      expect(age12['subtitle'], contains('Jupiter Return'));

      final age19 = resolveKnowledgeArticle('kb://profection/19')!;
      expect(age19['slug'], 'kb://years/age-19');
      expect(age19['subtitle'], contains('Metonic 19y'));
      expect(age19['subtitle'], contains('Nodal Return'));

      final age29 = resolveKnowledgeArticle('kb://years/29')!;
      expect(age29['slug'], 'kb://years/age-29');
      expect(age29['title'], contains('6th House Profection'));
      expect(age29['subtitle'], contains('Day: Mercury–Sun -> Mercury–Venus'));
      expect(age29['subtitle'], contains('Night: Jupiter–Moon'));
      expect(age29['subtitle'], contains('Saturn Return'));

      final age42 = resolveKnowledgeArticle('kb://years/age-42')!;
      expect(age42['title'], contains('7th House Profection'));
      expect(age42['subtitle'], contains('Uranus Opp.'));
      expect(age42['subtitle'], contains('Neptune Square'));

      final age50 = resolveKnowledgeArticle('kb://years/age-50')!;
      expect(age50['subtitle'], contains('Chiron Return'));

      final age59 = resolveKnowledgeArticle('kb://years/age-59')!;
      expect(age59['subtitle'], contains('Saturn Return'));

      final age70 = resolveKnowledgeArticle('kb://years/age-70')!;
      expect(age70['subtitle'], contains('Day: North Node'));
      expect(age70['subtitle'], contains('Night: North Node'));

      final age75 = resolveKnowledgeArticle('kb://years/age-75')!;
      expect(age75['astrology'], contains('Cycle #2'));
      expect(age75['subtitle'], contains('Day: Sun–Sun'));
      expect(age75['subtitle'], contains('Night: Moon–Moon'));

      final age84 = resolveKnowledgeArticle('kb://years/age-84')!;
      expect(age84['subtitle'], contains('Uranus Return'));

      if (ParabolaBridge.isAvailable) {
        final ffi29 = ParabolaBridge().getYearOfLife(29);
        expect(ffi29, isNotNull);
        expect(ffi29!['slug'], 'kb://years/age-29');
        expect(ffi29['subtitle'], contains('Saturn Return'));
        expect((ffi29['factoids'] as List).length, 5);
      }
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'KnowledgebaseScreen browses Years of Life, jumps to Age 29, steps Prev/Next, filters Tradition Lenses, and searches Age 42 at ${size.width.toInt()}x${size.height.toInt()}',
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

          // Switch to Years of Life (0-120) category
          final yearsChip = find.byKey(const Key('kb_cat_years_of_life'));
          await tester.ensureVisible(yearsChip);
          await tester.pumpAndSettle();
          await tester.tap(yearsChip);
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('kb_year_jump_bar')), findsOneWidget);
          expect(find.byKey(const Key('kb_article_tile_kb://years/age-0')), findsOneWidget);

          // Jump directly to Age 29
          await tester.enterText(find.byKey(const Key('kb_year_jump_field')), '29');
          await tester.tap(find.byKey(const Key('kb_year_jump_open_btn')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining('6th House Profection'), findsWidgets);
          expect(find.textContaining('Mercury'), findsWidgets);
          expect(find.textContaining('Jupiter'), findsWidgets);
          expect(find.textContaining('Saturn Return'), findsWidgets);

          // Step forward in-place to Age 30 (7th House Profection) and back to Age 29
          await tester.tap(find.byKey(const Key('kb_year_next_btn')));
          await tester.pumpAndSettle();
          expect(find.textContaining('Age 30'), findsWidgets);
          expect(find.textContaining('7th House Profection'), findsWidgets);

          await tester.tap(find.byKey(const Key('kb_year_prev_btn')));
          await tester.pumpAndSettle();
          expect(find.textContaining('Age 29'), findsWidgets);
          expect(find.textContaining('6th House Profection'), findsWidgets);

          // Scroll down inside the modal sheet to verify Tradition Factoids & Lens filtering
          final modalScrollable = find
              .descendant(
                of: find.byKey(const Key('knowledge_article_modal')),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                ),
              )
              .first;
          await tester.scrollUntilVisible(
            find.textContaining('TRADITION FACTOIDS & TERMS (5/5)'),
            220,
            scrollable: modalScrollable,
          );
          expect(find.textContaining('TRADITION FACTOIDS & TERMS (5/5)'), findsOneWidget);

          // Filter tradition lenses -> disables non-astronomy/personal lenses
          AppThemeController.instance.setKnowledgeLenses(
            showAllLenses: false,
            enabledLenses: const ['hellenistic', 'astronomy'],
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('TRADITION FACTOIDS & TERMS (2/5)'), findsOneWidget);

          AppThemeController.instance.enableAllKnowledgeLenses();
          await tester.pumpAndSettle();
          expect(find.textContaining('TRADITION FACTOIDS & TERMS (5/5)'), findsOneWidget);

          // Close modal, switch back to All, and search "Age 42"
          Navigator.of(tester.element(find.byKey(const Key('knowledge_article_modal'))))
              .pop();
          await tester.pumpAndSettle();

          final allChip = find.byKey(const Key('kb_cat_all'));
          await tester.ensureVisible(allChip);
          await tester.tap(allChip);
          await tester.pumpAndSettle();

          await tester.enterText(find.byKey(const Key('kb_search_field')), 'Age 42');
          await tester.pumpAndSettle();

          final age42Tile = find.byKey(const Key('kb_article_tile_kb://years/age-42'));
          expect(age42Tile, findsOneWidget);
          await tester.ensureVisible(age42Tile);
          await tester.pump();
          await tester.tap(age42Tile);
          await tester.pumpAndSettle();

          expect(find.textContaining('Uranus Opp.'), findsWidgets);
          expect(find.textContaining('Neptune Square'), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
