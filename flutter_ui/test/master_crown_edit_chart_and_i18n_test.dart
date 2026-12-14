import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/knowledgebase_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/investigator_profile_sheet.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/vedic_square_chart.dart';
import 'package:flutter_ui/icons/parabola_icons.dart';

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    KbLocalizer.clearCacheForTest();
    // The Master-of-Nativity crown only appears under the Traditional lens.
    // Fresh vaults now default to the Modern suite, so these tests opt in.
    AppThemeController.instance.setKnowledgeLenses(
      showAllLenses: false,
      enabledLenses: const ['astronomy', 'hellenistic', 'medieval', 'personal'],
      persistToRust: false,
    );
  });

  Widget wrapLocalizedApp(Widget home, {GlobalKey<NavigatorState>? navKey}) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        return MaterialApp(
          navigatorKey: navKey,
          theme: AppTheme.themeData,
          locale: ctrl.activeLocale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          onGenerateRoute: buildParabolaRoute,
          home: home,
        );
      },
    );
  }

  Future<void> pumpChartFrames(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> pumpChartReady(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      if (find.byKey(const Key('chart_planet_glyph_1')).evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await pumpChartFrames(tester);
  }

  Future<void> pumpLocalizedAt(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(1280, 900),
    GlobalKey<NavigatorState>? navKey,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrapLocalizedApp(home, navKey: navKey));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await pumpChartFrames(tester);
    }
  }

  final personNatalArgs = <String, dynamic>{
    'label': 'Elena Natal',
    'date': 'April 12, 1992',
    'location': 'London, UK',
    'hasLocation': true,
    'type': 'natal',
    'role': 'natal',
    'subjectDesignation': 'personal',
    'timeType': 'EXACT',
    'year': 1992,
    'month': 4,
    'day': 12,
    'chartData': <String, dynamic>{
      'jdUt': 2448725.0,
      'lat': 51.5072,
      'lon': -0.1276,
      'timezone': 'Europe/London',
      'hasHouses': true,
    },
  };

  group('1. Master of the Nativity Crown & Traditional Lens Gating', () {
    test('isPersonNatalChartData separates timed person charts from Live Sky & Events', () {
      expect(
        isPersonNatalChartData(personNatalArgs, hasLocation: true, hasHouses: true),
        isTrue,
      );
      expect(
        isPersonNatalChartData(
          {...personNatalArgs, 'isLiveSky': true},
          hasLocation: true,
          hasHouses: true,
        ),
        isFalse,
      );
      expect(
        isPersonNatalChartData(
          {...personNatalArgs, 'type': 'event'},
          hasLocation: true,
          hasHouses: true,
        ),
        isFalse,
      );
      expect(
        isPersonNatalChartData(
          {...personNatalArgs, 'timeType': 'UNKNOWN'},
          hasLocation: true,
          hasHouses: false,
        ),
        isFalse,
      );
    });

    testWidgets(
      'Crown appears on person natal chart only with Traditional lens & opens KB entry',
      (tester) async {
        // Ensure traditional lens is ON initially
        expect(AppThemeController.instance.isTraditionalLensActive, isTrue);

        await pumpLocalizedAt(
          tester,
          ChartViewScreen(initialArgs: personNatalArgs),
          size: const Size(1280, 900),
          settle: false,
        );
        // Allow async isolate chart load & Master-of-Nativity preview resolution
        await pumpChartReady(tester);

        expect(
          find.byKey(const Key('chart_planet_glyph_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master_of_nativity_crown_badge')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('chart_planet_glyph_0')),
            matching: find.byKey(const Key('master_of_nativity_crown_badge')),
          ),
          findsNothing,
          reason: 'Sun (glyph index 0) can never be Master of the Nativity',
        );

        // Select whichever planet holds the Master of the Nativity crown -> shows Master inspector banner -> opens KB
        final crownedGlyph = find
            .ancestor(
              of: find.byKey(const Key('master_of_nativity_crown_badge')),
              matching: find.byType(RawGestureDetector),
            )
            .first;
        await tester.tap(crownedGlyph);
        await pumpChartFrames(tester);

        expect(
          find.byKey(const Key('inspector_master_nativity_banner')),
          findsOneWidget,
        );
        final kbBtn = find.byKey(const Key('inspector_master_kb_btn'));
        await tester.ensureVisible(kbBtn);
        await tester.tap(kbBtn);
        await pumpChartFrames(tester);

        expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
        expect(find.textContaining('Master of the Nativity'), findsWidgets);

        // Close KB modal
        Navigator.of(tester.element(find.byKey(const Key('knowledge_article_modal'))))
            .pop();
        await pumpChartFrames(tester);

        // Turn OFF Traditional lenses (hellenistic + medieval) -> crown & banner disappear immediately
        AppThemeController.instance.setKnowledgeLenses(
          showAllLenses: false,
          enabledLenses: const ['astronomy', 'modern', 'vedic'],
          persistToRust: false,
        );
        await pumpChartFrames(tester);

        expect(
          find.byKey(const Key('master_of_nativity_crown_badge')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('inspector_master_nativity_banner')),
          findsNothing,
        );
      },
    );

    testWidgets('Live Sky and Event charts never show Master of Nativity crown', (tester) async {
      expect(AppThemeController.instance.isTraditionalLensActive, isTrue);
      await pumpLocalizedAt(
        tester,
        ChartViewScreen(
          initialArgs: {
            ...personNatalArgs,
            'label': 'HERE & NOW — London',
            'type': 'event',
            'isLiveSky': true,
          },
        ),
        size: const Size(1280, 900),
        settle: false,
      );
      await pumpChartReady(tester);
      expect(
        find.byKey(const Key('chart_planet_glyph_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('master_of_nativity_crown_badge')),
        findsNothing,
      );
    });

    testWidgets(
      'Day chart with Sun in Leo at MC never places crown on Sun under Medieval or Hellenistic lens',
      (tester) async {
        expect(AppThemeController.instance.isTraditionalLensActive, isTrue);
        // 1992-08-07 12:00 UTC in London (JD 2448842.0): Day chart with Sun ~15° Leo at MC.
        final leoSunDayArgs = <String, dynamic>{
          ...personNatalArgs,
          'label': 'Leo MC Solar Test',
          'date': 'August 7, 1992',
          'year': 1992,
          'month': 8,
          'day': 7,
          'chartData': <String, dynamic>{
            'jdUt': 2448842.0,
            'lat': 51.5072,
            'lon': -0.1276,
            'timezone': 'Europe/London',
            'hasHouses': true,
          },
        };

        await pumpLocalizedAt(
          tester,
          ChartViewScreen(initialArgs: leoSunDayArgs),
          size: const Size(1280, 900),
          settle: false,
        );
        await pumpChartReady(tester);

        expect(
          find.byKey(const Key('master_of_nativity_crown_badge')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('chart_planet_glyph_0')),
            matching: find.byKey(const Key('master_of_nativity_crown_badge')),
          ),
          findsNothing,
          reason: 'Even with Sun in Leo at MC in a Day chart, Sun must never wear the crown',
        );
      },
    );
  });

  group('2. Wound Revert Controls & Reinforced Vector Wheel Proportions', () {
    test('ChartWheelGeometry preserves strict proportional ring hierarchy up to 450px radius', () {
      for (final r in const [120.0, 160.0, 300.0, 450.0]) {
        final g = ChartWheelGeometry.compute(
          r,
          cuspsCount: 13,
          hasOuter: false,
          zodiacRingStyle: 'decans',
          showNakshatras: true,
        );
        expect(g.outerZodiac, lessThan(r));
        expect(g.innerZodiac, lessThan(g.outerZodiac));
        expect(g.innerCore, greaterThan(g.glyphR));
        expect(g.glyphR, greaterThan(g.degreeLabelR));
        expect(g.degreeLabelR, greaterThan(g.aspectR));
        expect(g.aspectR, lessThanOrEqualTo(g.innerCore * 0.68 + 0.01));
      }
    });

    testWidgets('Wound chart shows Revert buttons in status bar and AppBar and snaps back to natalJd', (tester) async {
      await pumpLocalizedAt(
        tester,
        ChartViewScreen(initialArgs: personNatalArgs),
        size: const Size(1280, 900),
        settle: false,
      );
      await pumpChartReady(tester);

      // Initially not wound -> revert buttons hidden
      expect(find.byKey(const Key('chart_revert_start_time_btn')), findsNothing);
      expect(find.byKey(const Key('chart_appbar_revert_start_btn')), findsNothing);

      // Step forward by 1 step -> chart becomes wound
      final stepFwd = find.byIcon(PIcons.fast_forward_rounded);
      await tester.ensureVisible(stepFwd);
      await tester.tap(stepFwd);
      await pumpChartFrames(tester);

      expect(find.byKey(const Key('chart_revert_start_time_btn')), findsOneWidget);
      expect(find.byKey(const Key('chart_appbar_revert_start_btn')), findsOneWidget);

      // Expand & zoom ChartZoomResizeFrame cleanly without layout errors
      await tester.tap(find.byKey(const Key('chart_size_larger_btn')));
      await tester.tap(find.byKey(const Key('chart_zoom_in_btn')));
      await pumpChartFrames(tester);

      // Tap Revert to Start -> returns to NATAL state and hides revert controls
      await tester.tap(find.byKey(const Key('chart_revert_start_time_btn')));
      await pumpChartFrames(tester);

      expect(find.byKey(const Key('chart_revert_start_time_btn')), findsNothing);
      expect(find.byKey(const Key('chart_appbar_revert_start_btn')), findsNothing);
    });
  });

  group('3. Edit Chart After the Fact & Preserved Settings', () {
    test('buildEditChartRouteArgs pre-fills record and retains receivedSettings', () {
      final args = buildEditChartRouteArgs(
        caseId: 'case-42',
        caseTitle: 'Historical Case',
        chartRecord: {
          'id': 'chart-1',
          'label': 'Birth Record',
          'role': 'natal',
          'year': 1988,
          'month': 7,
          'day': 4,
          'timeType': 'EXACT',
          'timeStr': '09:30',
          'locationName': 'Varanasi, India',
          'lat': 25.3176,
          'lon': 82.9739,
          'timezone': 'Asia/Kolkata',
          'hsys': 'W',
          'siderealAyanamsa': 1,
          'receivedSettings': {'houseSystem': 'P', 'zodiacMode': 'tropical'},
          'preferUserDefaults': false,
          'settingsSourceLabel': 'Solar Fire QDT',
          'sourceFormat': 'qdt',
        },
      );
      expect(args['caseId'], 'case-42');
      expect(args['chartId'], 'chart-1');
      expect(args['editDateStr'], '1988-07-04 09:30');
      expect(args['location'], 'Varanasi, India');
      expect(args['siderealAyanamsa'], 1);
      expect(args['receivedSettings'], isA<Map>());
      expect(args['preferUserDefaults'], isFalse);
      expect(args['settingsSourceLabel'], 'Solar Fire QDT');
    });

    testWidgets('ChartViewScreen Edit button opens CreateCaseScreen pre-filled and updates label live', (tester) async {
      await pumpLocalizedAt(
        tester,
        ChartViewScreen(initialArgs: personNatalArgs),
        size: const Size(1280, 900),
        settle: false,
      );
      await pumpChartReady(tester);

      await tester.tap(find.byKey(const Key('chart_edit_btn')));
      await pumpChartFrames(tester);

      // CreateCaseScreen opened pre-filled
      expect(
        find.descendant(
          of: find.byKey(const Key('group_name')),
          matching: find.text('Elena Natal'),
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('group_name')),
          matching: find.byType(TextField),
        ),
        'Elena Edited',
      );
      await tester.pump();

      final saveBtn = find.text('SAVE CHART CHANGES');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await pumpChartFrames(tester);
      await tester.pump(const Duration(milliseconds: 450));

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Elena Edited'),
        ),
        findsOneWidget,
      );
    });
  });

  group('4. 15-Language Localization, Investigator Profile Dual Toggle & Arabic RTL/LTR Wheel', () {
    test('All 15 language codes & KB packs load cleanly and preserve distinct Marathi / Chinese variants', () {
      expect(kParabolaLanguages.length, 15);
      final enTitle = resolveKnowledgeArticle('kb://traditions/master-of-the-nativity')!['title'];
      for (final opt in kParabolaLanguages) {
        AppThemeController.instance.updateInvestigatorProfile(
          AppThemeController.instance.investigatorProfile.copyWith(
            primaryLanguage: opt.code,
            activeLanguage: opt.code,
          ),
          persistToRust: false,
        );
        final art = resolveKnowledgeArticle('kb://traditions/master-of-the-nativity')!;
        expect((art['title'] as String).trim(), isNotEmpty);
        if (opt.code != 'en') {
          expect(art['title'], isNot(enTitle), reason: 'Expected translated title for ${opt.code}');
        }
      }

      final hiBody = KbLocalizer.localizeArticle(
        {'slug': 'kb://traditions/master-of-the-nativity'},
        'hi',
      )['astronomy'];
      final mrBody = KbLocalizer.localizeArticle(
        {'slug': 'kb://traditions/master-of-the-nativity'},
        'mr',
      )['astronomy'];
      expect(mrBody, isNot(hiBody));

      final hansBody = KbLocalizer.localizeArticle(
        {'slug': 'kb://traditions/master-of-the-nativity'},
        'zh_Hans',
      )['astrology'];
      final hantBody = KbLocalizer.localizeArticle(
        {'slug': 'kb://traditions/master-of-the-nativity'},
        'zh_Hant',
      )['astrology'];
      expect(hantBody, isNot(hansBody));
    });

    testWidgets(
      'Investigator Profile sets primary/secondary languages and Quick Toggle switches live UI & KB',
      (tester) async {
        final navKey = GlobalKey<NavigatorState>();
        await pumpLocalizedAt(
          tester,
          Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open_profile_btn'),
                onPressed: () => showInvestigatorProfileSheet(
                  navKey.currentContext!,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
          navKey: navKey,
        );

        await tester.tap(find.byKey(const Key('open_profile_btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('investigator_primary_lang_dropdown')), findsOneWidget);
        expect(find.byKey(const Key('investigator_secondary_lang_dropdown')), findsOneWidget);

        // Configure primary=es and secondary=ja via controller and re-open Knowledgebase
        AppThemeController.instance.updateInvestigatorProfile(
          AppThemeController.instance.investigatorProfile.copyWith(
            displayName: 'Sofia',
            primaryLanguage: 'es',
            secondaryLanguage: 'ja',
            activeLanguage: 'es',
            promptCompleted: true,
          ),
          persistToRust: false,
        );
        Navigator.of(navKey.currentContext!).pop();
        await tester.pumpAndSettle();

        await pumpLocalizedAt(tester, const KnowledgebaseScreen());

        // Dual language toggle button appears in AppBar showing ES active
        expect(find.byKey(const Key('dual_language_toggle_btn')), findsOneWidget);
        expect(find.text('ES'), findsOneWidget);

        // Flip to Japanese via quick toggle -> flips badge to JA and updates UI+KB headings
        await tester.tap(find.byKey(const Key('dual_language_toggle_btn')));
        await tester.pumpAndSettle();
        expect(find.text('JA'), findsOneWidget);

        // Test Arabic RTL preserves LTR geometry on VedicSquareChart & Circular wheel stack
        AppThemeController.instance.updateInvestigatorProfile(
          AppThemeController.instance.investigatorProfile.copyWith(
            primaryLanguage: 'ar',
            clearSecondaryLanguage: true,
            activeLanguage: 'ar',
          ),
          persistToRust: false,
        );
        await tester.pumpAndSettle();
        expect(AppThemeController.instance.isRtlLanguage, isTrue);

        await pumpLocalizedAt(
          tester,
          Scaffold(
            body: VedicSquareChart(
              style: 'vedic_south',
              ascLon: 15.0,
              planets: const [
                {'name': 'Sun', 'glyph': '☉', 'lon': 22.0, 'isRetrograde': false},
              ],
            ),
          ),
        );
        final dir = tester.widget<Directionality>(
          find.ancestor(
            of: find.byKey(const Key('vedic_south_chart')),
            matching: find.byType(Directionality),
          ).first,
        );
        expect(dir.textDirection, TextDirection.ltr);
      },
    );
  });
}
