import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/advanced_analysis_hub_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/vedic_square_chart.dart';

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
  });

  Future<void> pumpAtSize(
    WidgetTester tester,
    Widget child,
    Size size, {
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        onGenerateRoute: buildParabolaRoute,
        home: child,
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  testWidgets('Observatory Hub exposure gating & zero overflow at 360x800',
      (tester) async {
    addTearDown(() async {
      try {
        await ParabolaBridge().deleteTemporalQuery('prof_h1');
      } catch (_) {}
    });
    await pumpAtSize(
      tester,
      const AdvancedAnalysisHubScreen(
        jdUt: 2451545.0,
        lat: 51.4779,
        lon: -0.0015,
      ),
      const Size(360, 800),
    );

    expect(find.byKey(const Key('observatory_mobile_section_strip')), findsOneWidget);
    // Research-gated sections are hidden under 'standard' exposure
    expect(find.byKey(const Key('obs_nav_varga_d150')), findsNothing);
    expect(find.byKey(const Key('obs_nav_temporal_research_lab')), findsNothing);

    // Switch to Research -> D150 & Temporal Query Lab appear cleanly
    await tester.tap(find.byKey(const Key('exposure_btn_research')));
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.exposureLevel, 'research');

    // Verify Temporal Research Query Lab runs and saves queries
    await tester.ensureVisible(find.byKey(const Key('obs_nav_temporal_research_lab')));
    await tester.tap(find.byKey(const Key('obs_nav_temporal_research_lab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('observatory_section_temporal_research_lab')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('temporal_run_query_btn')));
    await tester.tap(find.byKey(const Key('temporal_run_query_btn')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('temporal_save_query_btn')));
    await tester.tap(find.byKey(const Key('temporal_save_query_btn')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Observatory Hub renders 2-pane rail at 1280x800 and navigates Varga/Master',
      (tester) async {
    AppThemeController.instance.setExposureLevel('research', persistToRust: false);
    await pumpAtSize(
      tester,
      const AdvancedAnalysisHubScreen(
        jdUt: 2451545.0,
        lat: 28.6139,
        lon: 77.2090,
      ),
      const Size(1280, 800),
    );

    expect(find.byKey(const Key('observatory_sidebar_rail')), findsOneWidget);
    final sidebarScroll = find.descendant(
      of: find.byKey(const Key('observatory_sidebar_rail')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('obs_nav_master_of_nativity')),
      180,
      scrollable: sidebarScroll,
    );
    await tester.tap(find.byKey(const Key('obs_nav_master_of_nativity')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('observatory_section_master_of_nativity')), findsOneWidget);
    expect(find.textContaining('Almuten Figuris Winner'), findsOneWidget);

    // Pin active Master of Nativity section
    await tester.tap(find.byKey(const Key('observatory_pin_active_btn')));
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.isFeaturePinned('master_of_nativity'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Universal Search pins Nadiamsa onto Dashboard PinnedFeaturesStrip',
      (tester) async {
    AppThemeController.instance.updateInvestigatorProfile(
      const InvestigatorProfileConfig(
        displayName: 'Test Researcher',
        focusTradition: 'hellenistic',
        promptCompleted: true,
      ),
      persistToRust: false,
    );
    await pumpAtSize(
      tester,
      const DashboardScreen(
        debugEmptyVault: true,
        forceFirstRunPrompt: false,
      ),
      const Size(360, 800),
      settle: false,
    );

    expect(find.byKey(const Key('pinned_features_strip_empty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('dashboard_universal_search_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.enterText(find.byKey(const Key('universal_search_field')), 'nadiamsa');
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const Key('search_hit_varga_d150')), findsOneWidget);

    await tester.tap(find.byKey(const Key('pin_toggle_varga_d150')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(AppThemeController.instance.isFeaturePinned('varga_d150'), isTrue);

    // Dismiss search modal cleanly
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('pinned_features_strip')), findsOneWidget);
    expect(find.byKey(const Key('pinned_feature_card_varga_d150')), findsOneWidget);

    // Unpin removes strip back to compact state
    await tester.tap(find.byKey(const Key('unpin_feature_varga_d150')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(AppThemeController.instance.isFeaturePinned('varga_d150'), isFalse);
    expect(find.byKey(const Key('pinned_features_strip_empty')), findsOneWidget);
    await tester.tap(find.text('UNDO'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(AppThemeController.instance.isFeaturePinned('varga_d150'), isTrue);
  });

  testWidgets('Chart overlays render cleanly and KB article opens Observatory jump',
      (tester) async {
    AppThemeController.instance.updateChartOverlays(
      const ChartOverlayPreferencesConfig(
        antisciaMirrors: true,
        contraAntisciaMirrors: true,
        boundsTermsRing: true,
        specialLagnas: true,
        arudhaPadas: true,
        almutenHighlight: true,
      ),
      persistToRust: false,
    );

    final samplePlanets = [
      {'name': 'Sun', 'lon': 42.5, 'signIndex': 1, 'isRetrograde': false},
      {'name': 'Moon', 'lon': 125.0, 'signIndex': 4, 'isRetrograde': false},
    ];
    final cusps = List<double>.generate(13, (i) => i == 0 ? 0.0 : ((i - 1) * 30.0));

    await pumpAtSize(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(
                  width: 300,
                  height: 300,
                  child: CustomPaint(
                    painter: ChartWheelPainter(samplePlanets, cusps),
                  ),
                ),
                VedicSquareChart(
                  style: 'vedic_north',
                  planets: samplePlanets,
                  ascLon: 30.0,
                ),
                ElevatedButton(
                  key: const Key('open_d150_kb_btn'),
                  onPressed: () => showKnowledgebaseArticleSheet(
                    context,
                    slug: 'kb://traditions/d150-nadiamsa',
                  ),
                  child: const Text('Open D150 KB'),
                ),
              ],
            ),
          ),
        ),
      ),
      const Size(360, 800),
    );
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byKey(const Key('open_d150_kb_btn')));
    await tester.tap(find.byKey(const Key('open_d150_kb_btn')));
    await tester.pumpAndSettle();

    final kbScroll = find
        .descendant(
          of: find.byKey(const Key('knowledge_article_modal')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('kb_open_observatory_btn')),
      220,
      scrollable: kbScroll,
    );
    await tester.ensureVisible(find.byKey(const Key('kb_open_observatory_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kb_open_observatory_btn')), findsOneWidget);
    expect(find.byKey(const Key('kb_pin_observatory_btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('kb_open_observatory_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('observatory_section_varga_d150')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
