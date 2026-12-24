import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/advanced_analysis_hub_screen.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/zr_view_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/varga_accordion_sheet.dart';
import 'package:flutter_ui/widgets/vedic_square_chart.dart';
import 'package:flutter_ui/winding_controller.dart';

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
  });

  Widget wrapApp(Widget home) => MaterialApp(
        theme: AppTheme.themeData,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        onGenerateRoute: buildParabolaRoute,
        home: home,
      );

  group('Graphical D1-D150 Varga & WindingController', () {
    test('WindingController scales drag deltas by 1/divisor for D9 and D150',
        () async {
      const seedPlanets = [
        {'id': 0, 'name': 'Sun', 'lon': 280.0, 'speed': 1.0},
      ];
      final w = WindingController(
        currentJd: 2451545.0,
        lat: 28.6139,
        lon: 77.2090,
        hsys: 'W',
        initialVargaDivision: 'D1',
      );
      w.loadInitialChart();
      w.planets = List<Map<String, dynamic>>.from(seedPlanets);

      w.beginDrag(0);
      w.updateDragDelta(5.0);
      final jdD1 = w.resolvedDragJd ?? w.currentJd;
      await w.commitDrag();

      final wD9 = WindingController(
        currentJd: 2451545.0,
        lat: 28.6139,
        lon: 77.2090,
        hsys: 'W',
        initialVargaDivision: 'D9',
      );
      wD9.loadInitialChart();
      wD9.planets = List<Map<String, dynamic>>.from(seedPlanets);
      wD9.beginDrag(0);
      wD9.updateDragDelta(5.0);
      final jdD9 = wD9.resolvedDragJd ?? wD9.currentJd;
      await wD9.commitDrag();

      final wD150 = WindingController(
        currentJd: 2451545.0,
        lat: 28.6139,
        lon: 77.2090,
        hsys: 'W',
        initialVargaDivision: 'D150',
      );
      wD150.loadInitialChart();
      wD150.planets = List<Map<String, dynamic>>.from(seedPlanets);
      wD150.beginDrag(0);
      wD150.updateDragDelta(5.0);
      final jdD150 = wD150.resolvedDragJd ?? wD150.currentJd;
      await wD150.commitDrag();

      final deltaD1 = (jdD1 - 2451545.0).abs();
      final deltaD9 = (jdD9 - 2451545.0).abs();
      final deltaD150 = (jdD150 - 2451545.0).abs();

      expect(wD9.vargaDivisor, 9);
      expect(wD150.vargaDivisor, 150);
      expect(deltaD1, greaterThan(0));
      expect(deltaD9, closeTo(deltaD1 / 9.0, 0.01));
      expect(deltaD150, closeTo(deltaD1 / 150.0, 0.01));
      expect(wD150.effectiveChartOptions()['vargaDivision'], 'D150');

      w.dispose();
      wD9.dispose();
      wD150.dispose();
    });

    testWidgets(
        'VedicSquareChart renders D1, D9 and D150 graphically in North/South modes',
        (tester) async {
      const samplePlanets = [
        {'name': 'Sun', 'lon': 284.2, 'retrograde': false},
        {'name': 'Moon', 'lon': 67.5, 'retrograde': false},
        {'name': 'Saturn', 'lon': 32.6, 'retrograde': false},
      ];

      for (final div in ['D1', 'D9', 'D150']) {
        for (final style in ['vedic_north', 'vedic_south']) {
          await tester.pumpWidget(
            wrapApp(
              Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 320,
                    height: 320,
                    child: VedicSquareChart(
                      style: style,
                      vargaDivision: div,
                      planets: samplePlanets,
                      ascLon: 15.0,
                      hasHouses: true,
                      showAsteroids: true,
                      asteroids: const [
                        {'name': 'Ceres', 'lon': 123.4, 'mpcNumber': 1},
                        {
                          'name': 'Pallas',
                          'lon': 45.0,
                          'vargaSignIndex': 3,
                          'mpcNumber': 2,
                        },
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            find.byKey(Key(style == 'vedic_south'
                ? 'vedic_south_chart'
                : 'vedic_north_chart')),
            findsOneWidget,
          );
        }
      }
    });

    testWidgets(
        'Varga Accordion popup browses 22 divisions, filters & settles to D9',
        (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final w = WindingController(
        currentJd: 2451545.0,
        lat: 28.6139,
        lon: 77.2090,
        hsys: 'W',
      );
      addTearDown(w.dispose);
      w.loadInitialChart();

      String settledDiv = 'D1';

      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  key: const Key('open_varga_popup_test_btn'),
                  onPressed: () {
                    showVargaAccordionPopup(
                      ctx,
                      controller: w,
                      chartStyle: 'vedic_north',
                      vedicLabelStyle: 'vedic_abbr',
                      showNakshatras: false,
                      onSettleDivision: (div, _) async {
                        settledDiv = div;
                        await w.setVarga(div);
                      },
                    );
                  },
                  child: const Text('Open Vargas'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_varga_popup_test_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('varga_accordion_sheet')), findsOneWidget);

      await tester.enterText(
          find.byKey(const Key('varga_accordion_search')), 'Navamsha');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('varga_accordion_row_D9')), findsOneWidget);

      await tester.tap(find.byKey(const Key('varga_accordion_row_D9')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('varga_settle_btn_D9')), findsOneWidget);

      await tester.tap(find.byKey(const Key('varga_settle_btn_D9')));
      await tester.pumpAndSettle();
      expect(settledDiv, 'D9');
      expect(w.vargaDivision, 'D9');
    });

    testWidgets(
        'ChartViewScreen exposes D1-D150 accordion switcher and Asteroids tab',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapApp(
          const ChartViewScreen(
            initialArgs: {
              'label': 'Graphical Varga & Asteroid Test',
              'jdUt': 2451545.0,
              'lat': 28.6139,
              'lon': 77.2090,
              'hsys': 'W',
              'siderealAyanamsa': 1,
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('chart_varga_switcher_btn')), findsOneWidget);
      // The switcher sits under the wheel, so it can start below the fold.
      await tester.ensureVisible(find.byKey(const Key('chart_varga_switcher_btn')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.byKey(const Key('chart_varga_switcher_btn')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('varga_accordion_sheet')), findsOneWidget);

      await tester.tap(find.byKey(const Key('varga_accordion_close_btn')));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Asteroids'), findsOneWidget);
      await tester.tap(find.text('Asteroids'));
      await tester.pump(const Duration(milliseconds: 250));
    });
  });

  group('Zero dead-ends & Observatory modular panels', () {
    testWidgets(
        'ZRViewScreen launched without arguments resolves live fallback instead of No chart selected',
        (tester) async {
      tester.view.physicalSize = const Size(1100, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapApp(const ZRViewScreen()));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('No chart selected.'), findsNothing);
      expect(find.byKey(const Key('chart_context_selector_bar')), findsOneWidget);
      expect(find.byKey(const Key('chart_context_live_btn')), findsOneWidget);
      expect(find.byKey(const Key('chart_context_vault_btn')), findsOneWidget);
      expect(find.byKey(const Key('chart_context_custom_btn')), findsOneWidget);
    });

    testWidgets(
        'CaseWorkspaceScreen opened without caseId renders interactive Vault Case Picker',
        (tester) async {
      tester.view.physicalSize = const Size(1100, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapApp(const CaseWorkspaceScreen()));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('case_workspace_empty_picker')), findsOneWidget);
      expect(find.byKey(const Key('case_workspace_create_new_btn')), findsOneWidget);
    });

    testWidgets(
        'AdvancedAnalysisHubScreen modular Varga, ZR, Dasha & Nakshatra panels render cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      AppThemeController.instance.setExposureLevel('research', persistToRust: false);
      await tester.pumpWidget(
        wrapApp(
          const AdvancedAnalysisHubScreen(
            initialFeatureId: 'varga_explorer',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('chart_context_selector_bar')), findsOneWidget);
      expect(find.byKey(const Key('obs_varga_graphical_chart')), findsOneWidget);
      expect(find.byKey(const Key('obs_varga_open_main_btn')), findsOneWidget);
      expect(find.byKey(const Key('obs_varga_sensitivity_table')), findsOneWidget);
      expect(find.byKey(const Key('d150_unequal_toggle')), findsOneWidget);

      final sidebarScroll = find
          .descendant(
            of: find.byKey(const Key('observatory_sidebar_rail')),
            matching: find.byType(Scrollable),
          )
          .first;

      await tester.scrollUntilVisible(
        find.byKey(const Key('obs_nav_zr_explorer')),
        180,
        scrollable: sidebarScroll,
      );
      await tester.ensureVisible(find.byKey(const Key('obs_nav_zr_explorer')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('obs_nav_zr_explorer')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('obs_panel_zr_bridge')), findsOneWidget);
      expect(find.byKey(const Key('obs_open_full_zr_btn')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('obs_nav_dasha_explorer')),
        -180,
        scrollable: sidebarScroll,
      );
      await tester.ensureVisible(find.byKey(const Key('obs_nav_dasha_explorer')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('obs_nav_dasha_explorer')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('obs_panel_dasha')), findsOneWidget);
      expect(find.byKey(const Key('obs_open_full_dasha_btn')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('obs_nav_nakshatra_explorer')),
        180,
        scrollable: sidebarScroll,
      );
      await tester.ensureVisible(find.byKey(const Key('obs_nav_nakshatra_explorer')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('obs_nav_nakshatra_explorer')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('obs_panel_nakshatra')), findsOneWidget);
      expect(find.byKey(const Key('obs_partner_moon_slider')), findsOneWidget);
    });

    testWidgets('ChartDefaultsScreen renders D1-D150 Varga defaults',
        (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapApp(const ChartDefaultsScreen()));
      await tester.pump(const Duration(milliseconds: 250));

      final listScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('chart_defaults_varga_D9')),
        240,
        scrollable: listScroll,
      );
      expect(find.byKey(const Key('chart_defaults_varga_D9')), findsOneWidget);
      expect(find.byKey(const Key('chart_defaults_varga_D150')), findsOneWidget);
    });
  });
}
