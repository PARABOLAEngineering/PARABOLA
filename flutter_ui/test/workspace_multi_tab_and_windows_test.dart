import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/appearance_settings_screen.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/services/user_location_service.dart';
import 'package:flutter_ui/services/workspace_tab_manager.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/investigator_profile_sheet.dart';
import 'package:flutter_ui/widgets/ios_chrome.dart';

List<Map<String, dynamic>> _samplePlanets([double offsetDeg = 0.0]) => [
      {
        'name': 'Sun',
        'glyph': '☉',
        'lon': (15.0 + offsetDeg) % 360.0,
        'isRetrograde': false,
        'isOob': false,
      },
      {
        'name': 'Moon',
        'glyph': '☽',
        'lon': (135.0 + offsetDeg) % 360.0,
        'isRetrograde': false,
        'isOob': true,
      },
      {
        'name': 'Mercury',
        'glyph': '☿',
        'lon': (22.5 + offsetDeg) % 360.0,
        'isRetrograde': true,
        'isOob': false,
      },
      {
        'name': 'Venus',
        'glyph': '♀',
        'lon': (72.0 + offsetDeg) % 360.0,
        'isRetrograde': false,
        'isOob': false,
      },
      {
        'name': 'Mars',
        'glyph': '♂',
        'lon': (255.0 + offsetDeg) % 360.0,
        'isRetrograde': false,
        'isOob': false,
      },
      {
        'name': 'Jupiter',
        'glyph': '♃',
        'lon': (315.0 + offsetDeg) % 360.0,
        'isRetrograde': true,
        'isOob': false,
      },
    ];

List<double> _sampleCusps() => List<double>.generate(13, (i) => i == 0 ? 0.0 : (i - 1) * 30.0);

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    WorkspaceTabManager.instance.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
    UserLocationService.instance.resetForTest();
  });

  tearDown(() {
    AppThemeController.instance.resetForTest();
    WorkspaceTabManager.instance.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
    UserLocationService.instance.resetForTest();
  });

  group('1. Cleaned-up ChartWheelPainter', () {
    testWidgets(
      'paints cleanly across dark/light/glass/hacker themes, biwheel, extraRings, aspectName/type, and thumbnail modes',
      (tester) async {
        final themesToCheck = [
          'cupertino_dark',
          'cupertino_light',
          'liquid_glass',
          'frosted_glass',
          'neon_hacker',
        ];
        final planets = _samplePlanets();
        final outer = _samplePlanets(110.0);
        final cusps = _sampleCusps();
        final aspects = [
          {'i': 0, 'j': 1, 'aspectName': 'Trine', 'orbDeg': 0.25},
          {'i': 0, 'j': 4, 'type': 'Square', 'orb': 1.8},
        ];
        final crossAspects = [
          {'lonA': 15.0, 'lonB': 195.0, 'aspectName': 'Opposition', 'orbDeg': 0.4},
          {'lonA': 135.0, 'lonB': 245.0, 'type': 'Trine', 'orb': 2.1},
        ];

        for (final themeId in themesToCheck) {
          AppThemeController.instance.setActiveTheme(themeId, persistToRust: false);

          for (final mode in ['single', 'biwheel', 'compound', 'thumbnail']) {
            final size = mode == 'thumbnail' ? 96.0 : 340.0;
            final extraRings = mode == 'compound'
                ? [
                    ChartWheelRing(
                      label: 'Progressed',
                      planets: _samplePlanets(42.0),
                      color: AppTheme.secondary,
                    ),
                  ]
                : const <ChartWheelRing>[];

            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.themeData,
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: size,
                      height: size,
                      child: CustomPaint(
                        painter: ChartWheelPainter(
                          planets,
                          cusps,
                          outerPlanets: (mode == 'biwheel' || mode == 'compound') ? outer : const [],
                          extraRings: extraRings,
                          aspects: aspects,
                          crossAspects: (mode == 'biwheel' || mode == 'compound')
                              ? crossAspects
                              : const [],
                          selectedPlanetIndex: mode == 'single' ? 0 : null,
                          drawInnerPlanetGlyphs: true,
                          showAspects: true,
                          showDegreeIndicators: mode != 'thumbnail',
                          backgroundOpacity: AppTheme.isGlassTheme ? 0.6 : 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    test('ChartWheelGeometry.compute preserves strict radial monotonicity', () {
      for (final r in [52.0, 140.0, 210.0]) {
        for (final hasOuter in [false, true]) {
          for (final extra in [0, 1, 2]) {
            final g = ChartWheelGeometry.compute(
              r,
              cuspsCount: 13,
              hasOuter: hasOuter,
              extraRingCount: extra,
            );
            expect(g.aspectR, lessThanOrEqualTo(g.degreeLabelR));
            expect(g.degreeLabelR, lessThanOrEqualTo(g.glyphR));
            expect(g.glyphR, lessThanOrEqualTo(g.innerCore));
            expect(g.innerCore, lessThanOrEqualTo(g.innerHouse));
            expect(g.innerHouse, lessThanOrEqualTo(g.outerHouse));
            expect(g.outerHouse, lessThanOrEqualTo(g.innerZodiac));
            expect(g.innerZodiac, lessThanOrEqualTo(g.outerZodiac));
          }
        }
      }
    });
  });

  group('2. Natal Chart Transits Toggle (Default OFF, Full Functionality When ON)', () {
    testWidgets(
      'Natal chart defaults to no transits, toggles transits on/off cleanly without mutating natal epoch, and respects ChartDefaults',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final natalArgs = {
          'label': 'Ada Natal',
          'type': 'natal',
          'caseId': 'case-ada',
          'caseCategory': 'person',
          'location': 'London, UK',
          'hasLocation': true,
          'hasHouses': true,
          'hsys': 'W',
          'chartData': {
            'jdUt': 2449884.0,
            'lat': 51.5074,
            'lon': -0.1278,
            'hsys': 'W',
          },
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: RouteSettings(arguments: natalArgs),
              builder: (_) => const ChartViewScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Transits OFF by default: no outer ring, no embedded transit dock, clear primary aspects
        final toggleBtn = find.byKey(const Key('chart_transits_toggle_btn'));
        expect(toggleBtn, findsOneWidget);
        expect(find.byKey(const Key('chart_embedded_timeline_scrubber')), findsNothing);
        expect(find.byKey(const Key('chart_panel_enable_transits_btn')), findsOneWidget);

        ChartWheelPainter getPainter() => tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .where((cp) => cp.painter is ChartWheelPainter)
            .map((cp) => cp.painter as ChartWheelPainter)
            .first;

        expect(getPainter().outerPlanets, isEmpty);

        // Toggle Transits ON
        await tester.tap(toggleBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(find.byKey(const Key('chart_embedded_timeline_scrubber')), findsOneWidget);
        expect(find.textContaining('BIWHEEL TRANSIT TIMELINE'), findsOneWidget);
        expect(getPainter().outerPlanets, isNotEmpty);

        // Toggle Transits OFF again: clean primary wheel restored & scrubber hidden
        await tester.tap(find.byKey(const Key('chart_timeline_hide_transits_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('chart_embedded_timeline_scrubber')), findsNothing);
        expect(getPainter().outerPlanets, isEmpty);
        expect(tester.takeException(), isNull);

        // Verify ChartDefaultsScreen switch controls default behavior
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('chart_defaults_test_app'),
            theme: AppTheme.themeData,
            home: const ChartDefaultsScreen(),
          ),
        );
        await tester.pump();
        final defSwitch = find.byKey(const Key('chart_defaults_show_transits_switch'));
        await tester.scrollUntilVisible(
          defSwitch,
          300.0,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.ensureVisible(defSwitch);
        await tester.pump();
        expect(tester.widget<SwitchListTile>(defSwitch).value, isFalse);
        await tester.tap(defSwitch);
        await tester.pump();
        expect(AppThemeController.instance.defaultChartSettings.showTransitsDefault, isTrue);
      },
    );
  });

  group('3. Liquid Glass, Frosted Glass & Neon Terminal Themes', () {
    test('All builtin themes pass WCAG AA contrast audit', () {
      expect(kBuiltinThemes.length, 16);
      for (final t in kBuiltinThemes) {
        final summary = ThemeContrastSummary.computeLocal(t);
        expect(
          summary.wcagAaNormal,
          isTrue,
          reason: 'Theme ${t.id} failed WCAG AA: ${summary.warnings}',
        );
      }
      expect(kLiquidGlassPalette.surfaceStyle, 'liquid_glass');
      expect(kFrostedGlassPalette.surfaceStyle, 'heavy_frosted');
      expect(kNeonHackerPalette.surfaceStyle, 'hacker_terminal');
      expect(kNeonHackerPalette.cornerRadius, 6.0);
      expect(kNeonHackerPalette.primary, const Color(0xFF00FF66));
      expect(kKawaiiBlossomPalette.isDark, isFalse);
      expect(kKawaiiBlossomPalette.cornerRadius, 24.0);
      expect(kKawaiiBlossomPalette.primary, const Color(0xFFD81B60));
    });

    testWidgets(
      'Selecting Liquid Glass & Frosted Glass activates BackdropFilter on wheel & grouped cards; Neon Terminal applies sharp neon styling',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const AppearanceAndAccessibilityScreen(),
          ),
        );
        await tester.pump();

        // Scroll to and tap Liquid Glass
        final lgCard = find.byKey(const Key('theme_card_liquid_glass'));
        await tester.scrollUntilVisible(
          lgCard,
          250.0,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.ensureVisible(lgCard);
        await tester.pump();
        await tester.tap(lgCard);
        await tester.pump();

        expect(AppTheme.isLiquidGlass, isTrue);
        expect(find.text('LIQUID GLASS'), findsOneWidget);

        // Render ChartViewScreen with Liquid Glass -> wheel uses FrostedWheelFrame BackdropFilter + translucent painter
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const ChartViewScreen(
              initialArgs: {
                'label': 'Glass Test',
                'type': 'natal',
                'chartData': {'jdUt': 2451545.0, 'lat': 51.4779, 'lon': -0.0015},
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final wheelFrame = find.byKey(const Key('chart_wheel_frosted_frame'));
        expect(wheelFrame, findsOneWidget);
        expect(
          find.descendant(of: wheelFrame, matching: find.byType(BackdropFilter)),
          findsOneWidget,
        );
        final lgPainter = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .where((cp) => cp.painter is ChartWheelPainter)
            .map((cp) => cp.painter as ChartWheelPainter)
            .first;
        expect(lgPainter.backgroundOpacity, lessThan(1.0));

        // Switch to Frosted Glass -> IosGroupedCard uses BackdropFilter
        AppThemeController.instance.setActiveTheme('frosted_glass', persistToRust: false);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const Scaffold(
              body: IosGroupedCard(
                header: 'FROSTED PANEL',
                children: [ListTile(title: Text('Item 1'))],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(AppTheme.isHeavyFrosted, isTrue);
        expect(find.byType(BackdropFilter), findsOneWidget);

        // Switch to Neon Terminal -> hacker_terminal styling & 6px corners
        AppThemeController.instance.setActiveTheme('neon_hacker', persistToRust: false);
        await tester.pump();
        expect(AppTheme.isHackerTheme, isTrue);
        expect(AppTheme.cornerRadius, 6.0);
        expect(AppTheme.primary, const Color(0xFF00FF66));
      },
    );
  });

  group('4. Multi-Tab Toggle & Browser Tab Operations', () {
    testWidgets(
      'Toggling settings_multi_tab_switch ON/OFF mounts and unmounts ParabolaWorkspaceShell, and browser tab ops work',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(const ParabolaApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('workspace_tab_bar')), findsNothing);

        // Go to Settings tab and toggle Multi-Tab ON
        await tester.tap(find.byKey(const Key('nav_tab_settings')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final multiTabSwitch = find.byKey(const Key('settings_multi_tab_switch'));
        await tester.scrollUntilVisible(
          multiTabSwitch,
          300.0,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.ensureVisible(multiTabSwitch);
        await tester.pump();
        await tester.tap(multiTabSwitch);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const Key('workspace_tab_bar')), findsOneWidget);
        expect(AppThemeController.instance.multiTabEnabled, isTrue);

        // Tap New Tab button -> WorkspaceNewTabScreen opens
        await tester.tap(find.byKey(const Key('workspace_new_tab_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('workspace_new_tab_screen')), findsOneWidget);

        // Open extra tabs, pin, duplicate, group, close & reopen closed
        final mgr = WorkspaceTabManager.instance;
        final chartTab = mgr.openTab(
          route: '/chart_view',
          kind: 'chart',
          title: 'Chart Alpha',
          args: {
            'label': 'Chart Alpha',
            'chartData': {'jdUt': 2451545.0, 'lat': 40.71, 'lon': -74.01},
          },
        );
        final dupTab = mgr.duplicateTab(chartTab.id)!;
        expect(dupTab.title, 'Chart Alpha');
        mgr.togglePinTab(chartTab.id);
        expect(mgr.tabs.firstWhere((t) => t.id == chartTab.id).pinned, isTrue);

        mgr.setTabGroup(
          dupTab.id,
          groupLabel: 'Natal Research',
          groupColorHex: '#30D158',
        );
        expect(
          mgr.tabs.firstWhere((t) => t.id == dupTab.id).groupLabel,
          'Natal Research',
        );

        await tester.pump();
        final closeBtn = find.byKey(Key('workspace_close_tab_${dupTab.id}'));
        expect(closeBtn, findsOneWidget);
        await tester.tap(closeBtn);
        await tester.pump();

        expect(mgr.tabs.any((t) => t.id == dupTab.id), isFalse);
        expect(mgr.recentlyClosed.length, 1);

        final reopened = mgr.reopenLastClosedTab();
        expect(reopened, isNotNull);
        expect(mgr.tabs.any((t) => t.id == reopened!.id), isTrue);

        // Toggle Multi-Tab OFF from Settings tab -> exits ParabolaWorkspaceShell cleanly
        mgr.setActiveIndex(0);
        await tester.pump();
        await tester.tap(find.byKey(const Key('nav_tab_settings')));
        await tester.pump();
        final multiTabSwitchOff = find.byKey(const Key('settings_multi_tab_switch'));
        await tester.scrollUntilVisible(
          multiTabSwitchOff,
          300.0,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.ensureVisible(multiTabSwitchOff);
        await tester.pump();
        await tester.tap(multiTabSwitchOff);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byKey(const Key('workspace_tab_bar')), findsNothing);
        expect(AppThemeController.instance.multiTabEnabled, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('5. Astrology Superpowers (Split View, Time Sync & 1-Tap Biwheel)', () {
    testWidgets(
      'Split View sash renders, swaps panes, broadcasts epoch across linked tabs, and opens biwheel comparison with swap/clear',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        AppThemeController.instance.setMultiTabEnabled(true, persistToRust: false);
        final mgr = WorkspaceTabManager.instance;
        final tabA = mgr.openTab(
          route: '/chart_view',
          kind: 'chart',
          title: 'Inner Natal',
          linkedTime: true,
          args: {
            'label': 'Inner Natal',
            'type': 'natal',
            'chartData': {'jdUt': 2449884.0, 'lat': 40.71, 'lon': -74.01},
          },
        );
        final tabB = mgr.openTab(
          route: '/chart_view',
          kind: 'chart',
          title: 'Outer Chart',
          linkedTime: true,
          args: {
            'label': 'Outer Chart',
            'type': 'natal',
            'chartData': {'jdUt': 2451545.0, 'lat': 34.05, 'lon': -118.24},
          },
        );

        await tester.pumpWidget(const ParabolaApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Toggle Split View ON
        await tester.tap(find.byKey(const Key('workspace_split_view_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('workspace_split_banner')), findsOneWidget);
        expect(find.byKey(const Key('workspace_split_sash')), findsOneWidget);

        final prevPrimary = mgr.activeTab?.id;
        await tester.tap(find.byKey(const Key('workspace_split_swap_btn')));
        await tester.pump();
        expect(mgr.activeTab?.id, isNot(equals(prevPrimary)));

        // Time-Linked Epoch Sync signal
        mgr.toggleTabLinkedTime(tabA.id); // ensure toggled cleanly back on if needed
        if (!tabA.linkedTime) mgr.toggleTabLinkedTime(tabA.id);
        mgr.broadcastEpoch(2460000.5, sourceTabId: tabA.id);
        expect(mgr.epochBus.value?.jdUt, closeTo(2460000.5, 1e-6));
        expect(mgr.epochBus.value?.sourceTabId, tabA.id);

        // Compare two tabs in 1-tap Biwheel
        final biwheelTab = mgr.compareTabsInBiwheel(tabA.id, tabB.id);
        expect(biwheelTab, isNotNull);
        expect(biwheelTab!.kind, 'biwheel');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byKey(const Key('chart_biwheel_comparison_banner')), findsOneWidget);
        expect(find.byKey(const Key('chart_biwheel_swap_btn')), findsOneWidget);
        expect(find.byKey(const Key('chart_biwheel_clear_btn')), findsOneWidget);

        await tester.tap(find.byKey(const Key('chart_biwheel_swap_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('chart_biwheel_comparison_banner')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('6. Desktop Multi-Window & CLI Startup Routing', () {
    testWidgets(
      'Toggles multi-window setting, captures pop-out window launches, and boots CLI --new-window to direct route',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final platform = ParabolaPlatformService.instance;
        platform.supportsMultiWindowOverrideForTest = true;

        String? capturedRoute;
        String? capturedTitle;
        Map<String, dynamic>? capturedArgs;
        platform.openNewWindowOverride = ({
          String? route,
          String? title,
          Map<String, dynamic>? args,
          String? caseId,
          String? chartId,
          String? deepLink,
        }) async {
          capturedRoute = route;
          capturedTitle = title;
          capturedArgs = args;
          return true;
        };

        AppThemeController.instance.setMultiWindowEnabled(false, persistToRust: false);
        await tester.pumpWidget(const ParabolaApp());
        await tester.pump();

        // Enable Multi-Window from Settings
        await tester.tap(find.byKey(const Key('nav_tab_settings')));
        await tester.pump();
        final mwSwitch = find.byKey(const Key('settings_multi_window_switch'));
        await tester.scrollUntilVisible(
          mwSwitch,
          300.0,
          scrollable: find.byType(Scrollable).first,
        );
        // The Settings tab gained a Connections & Sharing card and the
        // Backup/Recovery Bin card, so the multi-window switch now sits at the
        // very bottom edge; scrollUntilVisible stops as soon as it exists and a
        // tap there lands on the shell chrome instead of the switch.
        await tester.ensureVisible(mwSwitch);
        await tester.pumpAndSettle();
        await tester.tap(mwSwitch);
        await tester.pump();
        expect(AppThemeController.instance.multiWindowEnabled, isTrue);

        // Pop out a tab via WorkspaceTabManager
        final mgr = WorkspaceTabManager.instance;
        final skyTab = mgr.openTab(
          route: '/planetarium',
          kind: 'planetarium',
          title: 'Live Sky Window',
          args: {'jdUt': 2451545.0, 'lat': 35.68, 'lon': 139.65},
        );
        final launched = await mgr.popOutTabToNewWindow(skyTab.id);
        expect(launched, isTrue);
        expect(capturedRoute, '/planetarium');
        expect(capturedTitle, 'Live Sky Window');
        expect(capturedArgs?['lat'], 35.68);

        // Verify --new-window CLI startup flags boot ParabolaApp directly to /planetarium
        platform.ingestStartupCliArgs([
          '--new-window',
          '--window-route=/planetarium',
          '--window-title=Live Sky',
        ]);
        await tester.pumpWidget(const ParabolaApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(PlanetariumScreen), findsOneWidget);
        final appWidget = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(appWidget.title, contains('Live Sky'));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('7. Device Location Detection & Presumptive Location Defaults', () {
    testWidgets(
      'Here & Now updates Dashboard banner and prefills First-Run Profile & New Case, while Adding Chart Inside Case defaults to most recent chart location in that case',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final locSvc = UserLocationService.instance;
        ParabolaPlatformService.instance.detectCurrentLocationOverrideForTest = ({
          bool promptPermission = true,
        }) async =>
            {
              'lat': 35.6762,
              'lon': 139.6503,
              'locationName': 'Tokyo, 13, JP',
              'timezone': 'Asia/Tokyo',
              'source': 'corelocation',
            };

        // 1. Dashboard detects location and updates Current Sky banner
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const DashboardScreen(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(locSvc.hasDetectedLocation, isTrue);
        expect(locSvc.currentLocation.locationName, 'Tokyo, 13, JP');
        expect(find.byKey(const Key('dashboard_current_sky_location')), findsOneWidget);
        expect(find.textContaining('Tokyo, 13, JP'), findsOneWidget);

        // 2. First-run Investigator Profile prefills detected user location
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  key: const Key('open_profile_btn'),
                  onPressed: () => showInvestigatorProfileSheet(
                    ctx,
                    isFirstRun: true,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open_profile_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final profLocField = tester.widget<TextField>(
          find.byKey(const Key('investigator_birth_location_field')),
        );
        expect(profLocField.controller?.text, 'Tokyo, 13, JP');

        // 3. New Case screen (not inside a case) prefills detected user location
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const CreateCaseScreen(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final newCaseLocField = tester.widget<TextField>(
          find.byKey(const ValueKey('field_location')),
        );
        expect(newCaseLocField.controller?.text, 'Tokyo, 13, JP');

        // 4. Adding a chart WITHIN a Case defaults to most recent chart's location in that case (Paris, NOT Tokyo)
        final caseCharts = [
          {
            'id': 'c1',
            'label': 'Birth',
            'locationKnown': true,
            'locationName': 'London, ENG, GB',
            'lat': 51.5074,
            'lon': -0.1278,
            'timezone': 'Europe/London',
            'createdUtc': '2024-01-01T00:00:00Z',
          },
          {
            'id': 'c2',
            'label': 'Relocation',
            'locationKnown': true,
            'locationName': 'Paris, IDF, FR',
            'lat': 48.8566,
            'lon': 2.3522,
            'timezone': 'Europe/Paris',
            'createdUtc': '2026-06-01T00:00:00Z',
          },
        ];
        final mostRecent = UserLocationService.mostRecentChartLocationInCase(caseCharts);
        expect(mostRecent?['name'], 'Paris, IDF, FR');

        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('in_case_create_app'),
            theme: AppTheme.themeData,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: RouteSettings(
                arguments: {
                  'caseId': 'case_eu',
                  'caseTitle': 'European Research',
                  'caseRecentLocation': mostRecent,
                },
              ),
              builder: (_) => const CreateCaseScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final inCaseLocField = tester.widget<TextField>(
          find.byKey(const ValueKey('field_location')),
        );
        expect(inCaseLocField.controller?.text, 'Paris, IDF, FR');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
