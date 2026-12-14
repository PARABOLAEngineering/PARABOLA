import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/knowledgebase_screen.dart';
import 'package:flutter_ui/theme.dart';

void _cleanupNativeTestKnowledgeAndPrefs() {
  if (!ParabolaBridge.isAvailable) return;
  try {
    final bridge = ParabolaBridge();
    final articles = bridge.listKnowledgeArticles(category: 'all');
    for (final art in articles) {
      final slug = (art['slug'] as String?) ?? '';
      final title = (art['title'] as String?) ?? '';
      if (title == 'Heliacal Phase Test Note' ||
          slug.startsWith('kb://user/heliacal-phase-test-note')) {
        bridge.deleteUserKnowledgeArticle(slug);
      }
    }
    final saturn = bridge.getKnowledgeArticle('kb://bodies/saturn');
    final factoids = (saturn?['factoids'] as List?) ?? const [];
    for (final f in factoids) {
      if (f is Map && f['term'] == 'Shani Siddhanta Note') {
        final fid = (f['id'] as String?) ?? '';
        if (fid.isNotEmpty) {
          bridge.deleteKnowledgeFactoid(
            slug: 'kb://bodies/saturn',
            factoidId: fid,
          );
        }
      }
    }
    bridge.setKnowledgeLenses(
      showAllLenses: true,
      enabledLenses: kDefaultKnowledgeLenses,
    );
    bridge.setChartAppearance(const ChartAppearanceConfig().toWire());
  } catch (_) {}
}

Widget _chartViewHarness() {
  return MaterialApp(
    theme: AppTheme.themeData,
    onGenerateRoute: (settings) => MaterialPageRoute(
      settings: const RouteSettings(
        name: '/chart_view',
        arguments: {
          'id': 'ios_glass_test_case',
          'name': 'Test Natal',
          'chartType': 'natal',
          'location': 'London, UK',
          'hasLocation': true,
          'hasHouses': true,
          'hsys': 'W',
          'chartData': {
            'jdUt': 2449884.0, // 1995-06-15
            'lat': 51.5074,
            'lon': -0.1278,
            'hsys': 'W',
          },
        },
      ),
      builder: (_) => const ChartViewScreen(),
    ),
    initialRoute: '/chart_view',
  );
}

Future<void> _scrollSheetAndTap(
  WidgetTester tester,
  Key sheetKey,
  Key targetKey,
) async {
  final target = find.byKey(targetKey);
  final scrollable = find
      .descendant(
        of: find.byKey(sheetKey),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(
    target,
    180.0,
    scrollable: scrollable,
  );
  await tester.pumpAndSettle();
  // Ensure button is comfortably above the bottom viewport edge inside DraggableScrollableSheet
  final center = tester.getCenter(target);
  if (center.dy > 720) {
    await tester.drag(scrollable, const Offset(0, -180));
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  group('Custom Knowledgebase Contributions, Tradition Lenses & iOS UI', () {
    setUp(() {
      _cleanupNativeTestKnowledgeAndPrefs();
      AppThemeController.instance.resetForTest();
      // Fresh vaults now default to the Modern lens suite; this group exercises
      // the all-lenses view and lens filtering, so opt in explicitly.
      AppThemeController.instance.setKnowledgeLenses(
        showAllLenses: true,
        enabledLenses: kDefaultKnowledgeLenses,
        persistToRust: false,
      );
    });

    tearDown(() {
      _cleanupNativeTestKnowledgeAndPrefs();
      AppThemeController.instance.resetForTest();
    });

    testWidgets(
      '1. Custom KB contribution CRUD (create, filter in My Notes, edit, delete)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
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
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('kb_screen_contribute_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('kb_editor_sheet')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('kb_editor_symbol_field')),
          '☉',
        );
        await tester.enterText(
          find.byKey(const Key('kb_editor_title_field')),
          'Heliacal Phase Test Note',
        );
        await tester.enterText(
          find.byKey(const Key('kb_editor_subtitle_field')),
          'Synodic arc study entry',
        );

        final hellChip = find.byKey(const Key('kb_editor_trad_hellenistic'));
        await tester.ensureVisible(hellChip);
        await tester.tap(hellChip);
        await tester.pump();

        await tester.enterText(
          find.byKey(const Key('kb_editor_tags_field')),
          'phasic, synodic',
        );
        final bodyField = find.byKey(const Key('kb_editor_body_field'));
        await tester.scrollUntilVisible(
          bodyField,
          160.0,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('kb_editor_sheet')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(bodyField);
        await tester.enterText(
          bodyField,
          'Initial heliacal visibility definition for test validation.',
        );

        await _scrollSheetAndTap(
          tester,
          const Key('kb_editor_sheet'),
          const Key('kb_editor_save_btn'),
        );
        expect(find.byKey(const Key('kb_editor_sheet')), findsNothing);

        // Filter to My Notes + search to bring entry to top
        final myNotesChip = find.byKey(const Key('kb_cat_user_notes'));
        await tester.ensureVisible(myNotesChip);
        await tester.tap(myNotesChip);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('kb_search_field')),
          'Heliacal',
        );
        await tester.pumpAndSettle();

        final tileFinder = find.text('Heliacal Phase Test Note');
        expect(tileFinder, findsAtLeastNWidgets(1));
        await tester.tap(tileFinder.first);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
        expect(
          find.textContaining('Initial heliacal visibility definition'),
          findsOneWidget,
        );

        // Edit the user article
        await tester.tap(find.byKey(const Key('kb_edit_user_article_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('kb_editor_sheet')), findsOneWidget);

        final editBodyField = find.byKey(const Key('kb_editor_body_field'));
        await tester.scrollUntilVisible(
          editBodyField,
          160.0,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('kb_editor_sheet')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(editBodyField);
        await tester.enterText(
          editBodyField,
          'Updated heliacal observation note.',
        );
        await _scrollSheetAndTap(
          tester,
          const Key('kb_editor_sheet'),
          const Key('kb_editor_save_btn'),
        );

        expect(
          find.textContaining('Updated heliacal observation note.'),
          findsOneWidget,
        );

        // Delete the user article so Vault / fallback store stays clean
        await tester.tap(find.byKey(const Key('kb_delete_user_article_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_destructive_action_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('knowledge_article_modal')), findsNothing);
        expect(find.text('Heliacal Phase Test Note'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Attach custom Vedic factoid on Saturn & filter via Tradition Lenses',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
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

        await tester.enterText(find.byKey(const Key('kb_search_field')), 'saturn');
        await tester.pumpAndSettle();

        final saturnTile = find.byKey(const Key('kb_article_tile_kb://bodies/saturn'));
        await tester.ensureVisible(saturnTile);
        await tester.tap(saturnTile);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);

        final addFactoidBtn = find.byKey(const Key('kb_add_factoid_btn'));
        await tester.scrollUntilVisible(
          addFactoidBtn,
          200.0,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('knowledge_article_modal')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(addFactoidBtn);
        await tester.pumpAndSettle();
        await tester.tap(addFactoidBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('kb_factoid_editor_dialog')), findsOneWidget);

        final vedicChip = find.byKey(const Key('kb_factoid_trad_vedic'));
        await tester.ensureVisible(vedicChip);
        await tester.tap(vedicChip);
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const Key('kb_factoid_term_field')),
        );
        await tester.enterText(
          find.byKey(const Key('kb_factoid_term_field')),
          'Shani Siddhanta Note',
        );
        await tester.ensureVisible(
          find.byKey(const Key('kb_factoid_text_field')),
        );
        await tester.enterText(
          find.byKey(const Key('kb_factoid_text_field')),
          'Classical Siddhanta texts parameterize Shani synodic manda anomaly.',
        );
        await tester.ensureVisible(find.byKey(const Key('kb_factoid_save_btn')));
        await tester.tap(find.byKey(const Key('kb_factoid_save_btn')));
        await tester.pumpAndSettle();

        final noteFinder = find.text('Shani Siddhanta Note');
        await tester.scrollUntilVisible(
          noteFinder,
          200.0,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('knowledge_article_modal')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(noteFinder);
        expect(noteFinder, findsOneWidget);

        // Close Saturn modal
        Navigator.of(tester.element(find.byKey(const Key('knowledge_article_modal'))))
            .pop();
        await tester.pumpAndSettle();

        // Disable 'All Lenses' -> defaults to astronomy + personal (hides vedic)
        await tester.tap(find.byKey(const Key('kb_screen_lenses_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tradition_lenses_sheet')), findsOneWidget);

        await tester.tap(find.byKey(const Key('lenses_show_all_switch')));
        await tester.pumpAndSettle();

        Navigator.of(tester.element(find.byKey(const Key('tradition_lenses_sheet'))))
            .pop();
        await tester.pumpAndSettle();

        // Re-open Saturn -> Vedic factoid is filtered out
        await tester.tap(saturnTile);
        await tester.pumpAndSettle();
        expect(find.text('Shani Siddhanta Note'), findsNothing);

        Navigator.of(tester.element(find.byKey(const Key('knowledge_article_modal'))))
            .pop();
        await tester.pumpAndSettle();

        // Re-enable all tradition lenses -> Vedic factoid reappears
        await tester.tap(find.byKey(const Key('kb_screen_lenses_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('lenses_enable_all_btn')));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byKey(const Key('tradition_lenses_sheet'))))
            .pop();
        await tester.pumpAndSettle();

        await tester.tap(saturnTile);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          noteFinder,
          200.0,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('knowledge_article_modal')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(noteFinder);
        await tester.pumpAndSettle();
        expect(noteFinder, findsOneWidget);

        // Clean up the test factoid so real Vault state remains spotless
        final deleteFactoidBtn = find.descendant(
          of: find
              .ancestor(
                of: noteFinder,
                matching: find.byType(Column),
              )
              .first,
          matching: find.byTooltip('Remove Contributed Factoid'),
        );
        await tester.ensureVisible(deleteFactoidBtn);
        await tester.tap(deleteFactoidBtn);
        await tester.pumpAndSettle();
        expect(find.text('Shani Siddhanta Note'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Dashboard iOS frosted bottom nav switches tabs cleanly at 360x800 and 1280x800',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const DashboardScreen(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);

        expect(find.byKey(const Key('parabola_bottom_nav_bar')), findsOneWidget);
        expect(find.byKey(const Key('dashboard_live_sky_btn')), findsOneWidget);
        expect(
          find.byKey(const Key('dashboard_knowledgebase_btn')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('dashboard_more_menu_btn')), findsOneWidget);

        // Switch to Knowledge tab
        await tester.tap(find.byKey(const Key('nav_tab_knowledge')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Knowledgebase'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('dashboard_kb_tab_view')), findsOneWidget);
        expect(find.byKey(const Key('kb_fab_contribute_btn')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Tools tab
        await tester.tap(find.byKey(const Key('nav_tab_tools')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Explore & Tools'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('dashboard_tools_tab_view')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Switch to Settings tab
        await tester.tap(find.byKey(const Key('nav_tab_settings')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Settings'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('dashboard_settings_tab_view')),
          findsOneWidget,
        );
        await tester.dragUntilVisible(
          find.byKey(const Key('settings_tab_dev_options_switch')),
          find.byKey(const Key('dashboard_settings_tab_view')),
          const Offset(0, -200),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const Key('settings_tab_dev_options_switch')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Desktop 1280x800 check
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pump();
        await tester.tap(find.byKey(const Key('nav_tab_cases')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('PARABOLA CASES'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. ChartViewScreen iOS dropdowns, Galactic Core wallpaper & Frosted Glass Wheel at 360x800',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_chartViewHarness());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(tester.takeException(), isNull);

        expect(
          find.byKey(const Key('chart_a11y_briefing_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('chart_techniques_menu_btn')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('chart_more_menu_btn')), findsOneWidget);

        // Open Techniques dropdown and verify entries
        await tester.tap(find.byKey(const Key('chart_techniques_menu_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('chart_tech_zr')), findsOneWidget);
        expect(find.byKey(const Key('chart_tech_acg')), findsOneWidget);
        expect(find.byKey(const Key('chart_tech_lunations')), findsOneWidget);
        // Hidden experiment: no Human Design entry until the lens is unlocked.
        expect(find.byKey(const Key('chart_tech_human_design')), findsNothing);

        // Dismiss Techniques dropdown
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Open More menu -> Wallpaper & Frosted Glass
        await tester.tap(find.byKey(const Key('chart_more_menu_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('chart_menu_wallpaper')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('chart_wallpaper_sheet')), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('wallpaper_preset_galactic_center')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        final frostedSwitch =
            find.byKey(const Key('wallpaper_frosted_switch'));
        await tester.scrollUntilVisible(
          frostedSwitch,
          180.0,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('chart_wallpaper_sheet')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(frostedSwitch);
        await tester.pump();
        await tester.tap(frostedSwitch);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        Navigator.of(tester.element(find.byKey(const Key('chart_wallpaper_sheet'))))
            .pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byKey(const Key('chart_wallpaper_layer')), findsOneWidget);
        final frostedFrame =
            find.byKey(const Key('chart_wheel_frosted_frame'));
        expect(frostedFrame, findsOneWidget);
        expect(
          find.descendant(
            of: frostedFrame,
            matching: find.byType(BackdropFilter),
          ),
          findsOneWidget,
        );

        final wheelPaints = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .where((cp) => cp.painter is ChartWheelPainter)
            .toList();
        expect(wheelPaints, isNotEmpty);
        final painter = wheelPaints.first.painter as ChartWheelPainter;
        expect(painter.backgroundOpacity, lessThan(1.0));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
