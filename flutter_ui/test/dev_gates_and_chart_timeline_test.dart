import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/monetization/ad_bridge.dart';
import 'package:flutter_ui/monetization/edition.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/screens/appearance_settings_screen.dart';
import 'package:flutter_ui/screens/backup_sync_screen.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';
import 'package:flutter_ui/screens/year_ephemeris_screen.dart';
import 'package:flutter_ui/services/cast_session_service.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/cast_remote_sheet.dart';

void main() {
  tearDown(() async {
    AppThemeController.instance.resetForTest();
    ParabolaFeatureGates.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
    await CastSessionService.instance.resetForTest();
  });

  group('Release Feature Gates, Dev Options & iOS Dashboard', () {
    testWidgets(
      'Release build defaults hide unready gates and Dev Console while reopening Classical Library; Developer Options unlocks Diagnostics',
      (tester) async {
        expect(ParabolaFeatureGates.castingEnabled, isTrue);
        expect(ParabolaFeatureGates.arSkyCameraEnabled, isFalse);
        expect(ParabolaFeatureGates.messagingStickersEnabled, isFalse);
        expect(ParabolaFeatureGates.directCloudOAuthEnabled, isFalse);
        expect(ParabolaFeatureGates.knowledgeLibraryEnabled, isTrue);
        expect(AppThemeController.instance.developerOptionsEnabled, isFalse);

        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            routes: {
              '/': (_) => const DashboardScreen(),
              '/appearance': (_) => const AppearanceAndAccessibilityScreen(),
            },
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('dashboard_cast_btn')), findsNothing);
        expect(find.byKey(const Key('dashboard_diagnostics_btn')), findsNothing);
        expect(find.byKey(const Key('dashboard_knowledgebase_btn')), findsOneWidget);
        expect(find.byKey(const Key('dashboard_live_sky_btn')), findsOneWidget);
        expect(find.byKey(const Key('dashboard_planetarium_btn')), findsOneWidget);
        expect(find.text('YEAR EPHEMERIS'), findsNothing);
        expect(tester.takeException(), isNull);

        // Overflow menu hides Aphelion Intent Bus unless Developer Options is enabled
        await tester.tap(find.byKey(const Key('dashboard_more_menu_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Aphelion Intent Bus'), findsNothing);
        // Steam: flutter test --dart-define=PARABOLA_EDITION=steam <this file>
        expect(find.text('Support PARABOLA'), AppEdition.isSteam ? findsNothing : findsOneWidget);
        expect(AppEdition.isSteam && AdEditionPolicy.adsAllowed, isFalse);
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Tools tab hides Aphelion System Intent Bus unless Developer Options is enabled
        await tester.tap(find.byKey(const Key('nav_tab_tools')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Aphelion System Intent Bus'), findsNothing);
        expect(tester.takeException(), isNull);

        // Settings tab renders About & Open Source rows cleanly at 360x800
        await tester.tap(find.byKey(const Key('nav_tab_settings')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_licenses_row')),
          150,
          scrollable: find.descendant(
            of: find.byKey(const Key('dashboard_settings_tab_view')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('settings_support_row')),
            AppEdition.isSteam ? findsNothing : findsOneWidget);
        expect(find.byKey(const Key('settings_licenses_row')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch back to Cases tab before opening Appearance -> Advanced
        await tester.tap(find.byKey(const Key('nav_tab_cases')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Open Settings -> Advanced and toggle Developer Options ON
        await tester.ensureVisible(
          find.byKey(const Key('dashboard_appearance_pill_btn')),
        );
        await tester.pump(); // let the scroll land before tapping
        await tester.tap(find.byKey(const Key('dashboard_appearance_pill_btn')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('settings_tab_advanced')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings_tab_advanced')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('developer_options_switch')), findsOneWidget);
        expect(find.byKey(const Key('dev_open_diagnostics_btn')), findsNothing);

        await tester.tap(find.byKey(const Key('developer_options_switch')));
        await tester.pumpAndSettle();

        expect(AppThemeController.instance.developerOptionsEnabled, isTrue);
        expect(find.byKey(const Key('dev_open_diagnostics_btn')), findsOneWidget);

        // Return to Dashboard and verify Diagnostics + Dev Tools items appear when dev mode is on
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('dashboard_diagnostics_btn')), findsOneWidget);
        expect(find.byKey(const Key('dashboard_cast_btn')), findsNothing);

        await tester.tap(find.byKey(const Key('dashboard_more_menu_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Aphelion Intent Bus'), findsOneWidget);
        // Casting is released: it lives in the More menu, not the narrow bar.
        expect(find.text('Cast / Wide TV Stage'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.tap(find.byKey(const Key('nav_tab_tools')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.scrollUntilVisible(
          find.text('Aphelion System Intent Bus'),
          150,
          scrollable: find.descendant(
            of: find.byKey(const Key('dashboard_tools_tab_view')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('Aphelion System Intent Bus'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PlanetariumScreen hides AR CAMERA and BackupAndSyncScreen hides direct OAuth by default',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final scene = PlanetariumScene.demoFallback(hasObserver: true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: PlanetariumScreen(initialScene: scene),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('planetarium_ar_mode_btn')), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const BackupAndSyncScreen(initialTab: 2),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sync Folder'), findsOneWidget);
        expect(find.byKey(const Key('gdrive_pick_folder_btn')), findsOneWidget);
        expect(find.byKey(const Key('gdrive_client_id_field')), findsNothing);
        expect(find.byKey(const Key('gdrive_oauth_connect_btn')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ParabolaCastShell & showCastConnectSheet stay dormant when casting is gated',
      (tester) async {
        ParabolaFeatureGates.debugOverrideCastingEnabled = false;
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(const ParabolaApp());
        await tester.pump(const Duration(milliseconds: 100));

        ParabolaPlatformService.instance.debugEmitExternalDisplay(
          const ExternalDisplayStatus(
            connected: true,
            routeName: 'Gated TV',
            width: 1920,
            height: 1080,
            transport: 'airplay',
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        expect(
          find.byKey(const Key('parabola_remote_control_view')),
          findsNothing,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showCastConnectSheet(ctx),
                  child: const Text('BlockedCast'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('BlockedCast'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('cast_connect_sheet')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('ChartViewScreen Context-Aware Embedded Timeline', () {
    for (final viewport in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'Natal chart opens in centered ±5Y Horizon, renders interactive KB transit tooltips, and gates 120Y Cycle Map behind calm framing dialog at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: const RouteSettings(
                  arguments: {
                    'label': 'Alice Natal',
                    'type': 'natal',
                    'caseId': 'case-alice',
                    'caseCategory': 'person',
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
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));

          // Natal charts open clean with transits OFF by default
          final transitsBtn = find.byKey(const Key('chart_transits_toggle_btn'));
          expect(transitsBtn, findsOneWidget);
          expect(find.byKey(const Key('chart_timeline_header')), findsNothing);
          expect(
            find.byKey(const Key('chart_embedded_timeline_scrubber')),
            findsNothing,
          );
          expect(find.text('ACTIVE ASPECTS & KNOWLEDGEBASE'), findsOneWidget);
          final initialPainters = tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .where((cp) => cp.painter is ChartWheelPainter)
              .map((cp) => cp.painter as ChartWheelPainter)
              .toList();
          expect(initialPainters, isNotEmpty);
          expect(initialPainters.first.outerPlanets, isEmpty);

          // Toggle transits ON and verify full biwheel transit functionality
          await tester.ensureVisible(transitsBtn);
          await tester.tap(transitsBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));

          expect(find.byKey(const Key('chart_timeline_header')), findsOneWidget);
          expect(
            find.byKey(const Key('chart_embedded_timeline_scrubber')),
            findsOneWidget,
          );
          expect(find.textContaining('BIWHEEL TRANSIT TIMELINE'), findsOneWidget);
          final biwheelPainters = tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .where((cp) => cp.painter is ChartWheelPainter)
              .map((cp) => cp.painter as ChartWheelPainter)
              .toList();
          expect(biwheelPainters, isNotEmpty);
          expect(biwheelPainters.first.outerPlanets, isNotEmpty);
          expect(find.textContaining('Transit Horizon (±5Y)'), findsOneWidget);
          expect(find.text('±5Y Horizon'), findsOneWidget);
          expect(find.text('120Y Cycle Map ▾'), findsOneWidget);
          expect(find.textContaining('Age '), findsNothing);
          expect(find.text('YEAR EPHEMERIS'), findsNothing);
          expect(
            find.byKey(const Key('timeline_chapter_chip_0')),
            findsOneWidget,
          );
          expect(find.textContaining('enters '), findsNothing);
          expect(find.textContaining('Stations '), findsNothing);

          // Verify enlarged transit tooltip panel + KB article navigation
          final transitCard = find.byKey(const Key('chart_transit_tooltip_0'));
          await tester.ensureVisible(find.byKey(const Key('chart_active_transits_panel')));
          await tester.pump();
          expect(find.byKey(const Key('chart_active_transits_panel')), findsOneWidget);
          expect(transitCard, findsOneWidget);
          await tester.ensureVisible(transitCard);
          await tester.tap(transitCard);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byKey(const Key('transit_tooltip_dialog')), findsOneWidget);
          await tester.tap(find.byKey(const Key('tooltip_open_kb_btn')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          await tester.tapAt(const Offset(10, 10));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          // Scrub across the timeline
          final scrubber = find.byKey(const Key('timeline_scrubber_track'));
          expect(scrubber, findsOneWidget);
          await tester.drag(scrubber, const Offset(-90, 0));
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);

          // Switch to Full Ephemeris
          final fullChip = find.byKey(const Key('chart_timeline_span_full'));
          await tester.ensureVisible(fullChip);
          await tester.pump();
          await tester.tap(fullChip);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.textContaining('Full DE441 Ephemeris'), findsOneWidget);

          // Opt-in to Orbital Cycle Map with calm framing dialog, choose 84Y
          final lifeChip = find.byKey(const Key('chart_timeline_span_life'));
          await tester.ensureVisible(lifeChip);
          await tester.pump();
          await tester.tap(lifeChip);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byKey(const Key('cycle_map_framing_dialog')), findsOneWidget);
          expect(
            find.textContaining('not a lifespan estimate'),
            findsOneWidget,
          );
          await tester.tap(find.text('84Y'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          await tester.tap(find.byKey(const Key('cycle_map_confirm_btn')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.textContaining('84-Year Orbital Cycle Map'), findsOneWidget);
          expect(find.textContaining('84Y Cycle Map'), findsOneWidget);

          // Switch calmly back to centered ±5Y Horizon
          final rollingChip = find.byKey(const Key('chart_timeline_span_rolling'));
          await tester.ensureVisible(rollingChip);
          await tester.pump();
          await tester.tap(rollingChip);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.textContaining('Transit Horizon (±5Y)'), findsOneWidget);

          // Toggle transits cleanly back OFF
          final hideTransitsBtn =
              find.byKey(const Key('chart_timeline_hide_transits_btn'));
          expect(hideTransitsBtn, findsOneWidget);
          await tester.tap(hideTransitsBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          expect(
            find.byKey(const Key('chart_embedded_timeline_scrubber')),
            findsNothing,
          );
          final restoredPainters = tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .where((cp) => cp.painter is ChartWheelPainter)
              .map((cp) => cp.painter as ChartWheelPainter)
              .toList();
          expect(restoredPainters.first.outerPlanets, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'Planet Inspector enlarged aspect tooltips open TransitTooltipDialog with KB links',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: const RouteSettings(
                arguments: {
                  'label': 'J2000 Reference',
                  'type': 'natal',
                  'caseCategory': 'person',
                  'location': 'Greenwich, UK',
                  'hasLocation': true,
                  'hasHouses': true,
                  'chartData': {
                    'jdUt': 2451545.0,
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
        for (var i = 0; i < 25; i++) {
          if (find.byKey(const Key('chart_planet_glyph_1')).evaluate().isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byKey(const Key('chart_planet_glyph_1')), findsOneWidget);

        await tester.tap(find.byKey(const Key('chart_planet_glyph_1')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final aspChip = find.byKey(const Key('inspector_aspect_tooltip_0'));
        expect(aspChip, findsOneWidget);
        await tester.ensureVisible(aspChip);
        await tester.tap(aspChip);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const Key('transit_tooltip_dialog')), findsOneWidget);
        expect(find.byKey(const Key('transit_kb_link_0')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Live Sky & Year-Only Minimal charts apply smart context defaults and last-resort Year Ephemeris gate',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // 1. Live Sky chart defaults to Full DE441 Ephemeris & Direct mode, no Year Ephemeris button
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: const RouteSettings(
                arguments: {
                  'label': 'Live Sky Now',
                  'type': 'sky',
                  'isLiveSky': true,
                  'hasLocation': true,
                  'hasHouses': true,
                  'chartData': {
                    'jdUt': 2460400.5,
                    'lat': 51.4779,
                    'lon': -0.0015,
                  },
                },
              ),
              builder: (_) => const ChartViewScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.textContaining('EPHEMERIS TIMELINE'), findsOneWidget);
        expect(find.textContaining('Full DE441 Ephemeris'), findsOneWidget);
        expect(find.text('Direct Wheel'), findsOneWidget);
        expect(find.text('YEAR EPHEMERIS'), findsNothing);
        expect(
          find.byKey(const Key('timeline_chapter_chip_0')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        // 2. Year-only minimal chart unlocks last-resort YEAR EPHEMERIS button
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.darkTheme,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: const RouteSettings(
                name: '/year_minimal',
                arguments: {
                  'label': 'Ancient Year Record',
                  'datePrecision': 'year_only',
                  'year': 1920,
                  'hasLocation': false,
                  'hasHouses': false,
                  'chartData': {
                    'jdUt': 2422325.0,
                    'lat': 0.0,
                    'lon': 0.0,
                  },
                },
              ),
              builder: (_) => ChartViewScreen(key: UniqueKey()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // The last-resort action lives in the single Computation Hub entry
        // point (docs/UI_DESIGN_REVIEW.md P0-3) instead of a 10 pt pill row.
        expect(
          find.byKey(const Key('chart_computation_hub_btn')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('chart_computation_hub_btn')),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byKey(const Key('chart_computation_hub_btn')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Year Ephemeris'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('CaseWorkspace Multi-Wheel Compare & Last-Resort Year Ephemeris', () {
    testWidgets(
      'CaseWorkspaceScreen compares 3 concentric charts + live scrubbed outer wheel and gates Year Ephemeris to year_only',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final mockCase = {
          'id': 'case-multi-1',
          'title': 'Solar System Cohort',
          'category': 'person',
          'charts': [
            {
              'id': 'c1',
              'label': 'Alice Natal',
              'role': 'natal',
              'dateDisplay': '1990-05-12',
              'datePrecision': 'exact_date',
              'year': 1990,
              'month': 5,
              'day': 12,
              'jdUt': 2448024.0,
              'locationKnown': true,
              'lat': 40.7128,
              'lon': -74.0060,
              'hsys': 'W',
            },
            {
              'id': 'c2',
              'label': 'Bob Natal',
              'role': 'natal',
              'dateDisplay': '1992-11-03',
              'datePrecision': 'exact_date',
              'year': 1992,
              'month': 11,
              'day': 3,
              'jdUt': 2448930.0,
              'locationKnown': true,
              'lat': 51.5074,
              'lon': -0.1278,
              'hsys': 'W',
            },
            {
              'id': 'c3',
              'label': 'First Meeting',
              'role': 'event',
              'dateDisplay': '2020-02-20',
              'datePrecision': 'exact_date',
              'year': 2020,
              'month': 2,
              'day': 20,
              'jdUt': 2458899.5,
              'locationKnown': true,
              'lat': 34.0522,
              'lon': -118.2437,
              'hsys': 'W',
            },
            {
              'id': 'c4',
              'label': 'Year-Only Ancestor',
              'role': 'natal',
              'dateDisplay': '1910 (Year Only)',
              'datePrecision': 'year_only',
              'year': 1910,
              'jdUt': 2418673.0,
              'locationKnown': false,
              'hasHouses': false,
            },
          ],
          'media': <Map<String, dynamic>>[],
          'journals': <Map<String, dynamic>>[],
          'notes': <Map<String, dynamic>>[],
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: CaseWorkspaceScreen(initialCase: mockCase),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // On Charts tab: Year Ephemeris only appears once (on the year_only card)
        await tester.tap(find.text('Charts (4)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('case_chart_year_ephem_c1')), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const Key('case_chart_year_ephem_c4')),
          250,
          scrollable: find.descendant(
            of: find.byKey(const Key('case_charts_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('case_chart_year_ephem_c4')),
          findsOneWidget,
        );

        // Switch to Compare tab and select 3rd ring
        await tester.tap(find.text('Compare'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const Key('case_compare_chart_chip_c3')), findsOneWidget);
        await tester.tap(find.byKey(const Key('case_compare_chart_chip_c3')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('case_compare_ring_legend')), findsOneWidget);
        final compareScrollable = find.descendant(
          of: find.byKey(const Key('case_compare_list')),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('case_compare_timeline_scrubber')),
          200,
          scrollable: compareScrollable,
        );
        await tester.pump();
        expect(find.byKey(const Key('case_compare_timeline_scrubber')), findsOneWidget);
        expect(find.byKey(const Key('case_compare_span_10y')), findsOneWidget);
        expect(find.textContaining('±5Y Horizon'), findsWidgets);
        expect(find.byKey(const Key('case_compare_span_life')), findsOneWidget);
        expect(find.byKey(const Key('case_compare_span_full')), findsOneWidget);
        expect(
          find.byKey(const Key('timeline_chapter_chip_0')),
          findsOneWidget,
        );

        // Verify Cycle Map framing dialog on Case Compare too
        await tester.ensureVisible(find.byKey(const Key('case_compare_span_life')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('case_compare_span_life')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('cycle_map_framing_dialog')), findsOneWidget);
        await tester.tap(find.byKey(const Key('cycle_map_confirm_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.ensureVisible(find.byKey(const Key('case_compare_span_full')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('case_compare_span_full')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'YearEphemerisScreen renders last-resort badge, embedded scrubber, and 12-month bars cleanly at 360x800',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: const RouteSettings(arguments: {'year': 2026}),
              builder: (_) => const YearEphemerisScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          find.byKey(const Key('year_ephemeris_last_resort_badge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('year_ephemeris_timeline_scrubber')),
          findsOneWidget,
        );
        expect(find.textContaining('Sun'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
