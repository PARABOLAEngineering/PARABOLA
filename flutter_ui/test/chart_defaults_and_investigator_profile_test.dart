import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/investigator_profile_sheet.dart';

double _angularDiffDeg(double a, double b) {
  final raw = ((a - b) % 360.0 + 360.0) % 360.0;
  return raw > 180.0 ? 360.0 - raw : raw;
}

Finder _verticalScrollable({bool inModal = false}) {
  final all = find.byWidgetPredicate(
    (w) =>
        w is Scrollable &&
        w.axisDirection == AxisDirection.down &&
        w.restorationId != 'editable',
  );
  return inModal ? all.last : all.first;
}

Future<void> _scrollToAndTap(
  WidgetTester tester,
  Finder target, {
  bool inModal = false,
  double delta = 260,
}) async {
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: _verticalScrollable(inModal: inModal),
  );
  await tester.pump();
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 180));
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 6}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
  });

  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  group('DefaultChartSettingsConfig & wheel math unit tests', () {
    test('wire round-trip preserves standard and odd customization fields', () {
      const original = DefaultChartSettingsConfig(
        houseSystem: 'M',
        zodiacMode: 'draconic',
        siderealAyanamsa: 5,
        siderealPreset: 'star_locked_spica',
        customZodiacOffsetDeg: 11.25,
        coordinateCenter: 'heliocentric',
        observerElevationM: 1200.0,
        positionMode: 'true_geometric',
        planeMode: 'equatorial',
        nutationEnabled: false,
        harmonicNumber: 9,
        parallaxMoonCorrection: true,
        bodyPreset: 'uranian_tnp',
        includeSouthNode: true,
        lilithType: 'true_osculating',
        includeMajorAsteroids: true,
        includePholus: true,
        includeWhiteMoonSelena: true,
        includeUranianTnps: true,
        aspectSet: 'uranian_hard',
        orbProfile: 'uranian_1_5deg',
        orbScale: 0.75,
        applyingOnlyAspects: true,
        includeDeclinationAspects: true,
        declinationOrbDeg: 1.5,
        lotPolarityMode: 'day_only',
        sectDayBoundary: 'civil_twilight',
        dignityTradition: 'both',
        firdariaNightRule: 'al_biruni',
        wheelOrientation: 'south_up',
        wheelRotationOffsetDeg: 33.0,
        wheelDirection: 'clockwise',
        degreeLabelPrecision: 'decimal',
        zodiacRingStyle: 'bounds_egyptian',
        planetGlyphSpreadDeg: 12.0,
        showRetrogradeBadge: false,
        showOobBadge: false,
      );

      final roundTripped = DefaultChartSettingsConfig.fromWire(
        original.toWire(),
      );

      expect(roundTripped.houseSystem, 'M');
      expect(roundTripped.zodiacMode, 'draconic');
      expect(roundTripped.siderealAyanamsa, 5);
      expect(roundTripped.siderealPreset, 'star_locked_spica');
      expect(roundTripped.customZodiacOffsetDeg, closeTo(11.25, 1e-6));
      expect(roundTripped.coordinateCenter, 'heliocentric');
      expect(roundTripped.observerElevationM, closeTo(1200.0, 1e-6));
      expect(roundTripped.positionMode, 'true_geometric');
      expect(roundTripped.planeMode, 'equatorial');
      expect(roundTripped.nutationEnabled, isFalse);
      expect(roundTripped.harmonicNumber, 9);
      expect(roundTripped.parallaxMoonCorrection, isTrue);
      expect(roundTripped.bodyPreset, 'uranian_tnp');
      expect(roundTripped.includeSouthNode, isTrue);
      expect(roundTripped.lilithType, 'true_osculating');
      expect(roundTripped.includeMajorAsteroids, isTrue);
      expect(roundTripped.includePholus, isTrue);
      expect(roundTripped.includeWhiteMoonSelena, isTrue);
      expect(roundTripped.includeUranianTnps, isTrue);
      expect(roundTripped.aspectSet, 'uranian_hard');
      expect(roundTripped.orbProfile, 'uranian_1_5deg');
      expect(roundTripped.orbScale, closeTo(0.75, 1e-6));
      expect(roundTripped.applyingOnlyAspects, isTrue);
      expect(roundTripped.includeDeclinationAspects, isTrue);
      expect(roundTripped.declinationOrbDeg, closeTo(1.5, 1e-6));
      expect(roundTripped.lotPolarityMode, 'day_only');
      expect(roundTripped.sectDayBoundary, 'civil_twilight');
      expect(roundTripped.dignityTradition, 'both');
      expect(roundTripped.firdariaNightRule, 'al_biruni');
      expect(roundTripped.wheelOrientation, 'south_up');
      expect(roundTripped.wheelRotationOffsetDeg, closeTo(33.0, 1e-6));
      expect(roundTripped.wheelDirection, 'clockwise');
      expect(roundTripped.degreeLabelPrecision, 'decimal');
      expect(roundTripped.zodiacRingStyle, 'bounds_egyptian');
      expect(roundTripped.planetGlyphSpreadDeg, closeTo(12.0, 1e-6));
      expect(roundTripped.showRetrogradeBadge, isFalse);
      expect(roundTripped.showOobBadge, isFalse);
    });

    test('all 7 presets apply cleanly and effectiveBodyIds includes extras', () {
      final ctrl = AppThemeController.instance;
      expect(kChartSettingsPresets.length, 7);
      for (final preset in kChartSettingsPresets) {
        ctrl.applyChartSettingsPreset(preset.id, persistToRust: false);
        expect(ctrl.defaultChartSettings.houseSystem, preset.settings.houseSystem);
        expect(ctrl.defaultChartSettings.zodiacMode, preset.settings.zodiacMode);
      }

      const classical = DefaultChartSettingsConfig(bodyPreset: 'classical_7');
      expect(classical.effectiveBodyIds(), equals([0, 1, 2, 3, 4, 5, 6]));

      const uranianPlus = DefaultChartSettingsConfig(
        bodyPreset: 'uranian_tnp',
        includeSouthNode: true,
        includeWhiteMoonSelena: true,
      );
      final ids = uranianPlus.effectiveBodyIds();
      expect(ids, containsAll([40, 41, 42, 43, 44, 45, 46, 47, -101, 56]));
    });

    test('wheelLonToRad and wheelScreenPosToLon are exact inverses across all orientations and directions', () {
      const orientations = [
        'asc_left',
        'aries_left',
        'mc_top',
        'asc_top',
        'south_up',
        'custom',
      ];
      const asc = 247.35;
      const mc = 163.8;
      const customOffset = 42.5;

      for (final orientation in orientations) {
        final anchor = resolveWheelAnchorLon(
          orientation: orientation,
          ascLon: asc,
          mcLon: mc,
          hasHouses: true,
        );
        final baseScreenDeg = resolveWheelBaseScreenDeg(
          orientation,
          customOffset,
        );
        for (final clockwise in const [false, true]) {
          for (var testLon = 0.0; testLon < 360.0; testLon += 23.75) {
            final rad = wheelLonToRad(
              testLon,
              anchorLon: anchor,
              baseScreenDeg: baseScreenDeg,
              clockwise: clockwise,
            );
            final pt = Offset(
              100.0 + 100.0 * math.cos(rad),
              100.0 + 100.0 * math.sin(rad),
            );
            final recovered = wheelScreenPosToLon(
              pt,
              100.0,
              anchorLon: anchor,
              baseScreenDeg: baseScreenDeg,
              clockwise: clockwise,
            );
            expect(
              _angularDiffDeg(testLon, recovered),
              lessThan(1e-6),
              reason:
                  'Mismatch for orientation=$orientation cw=$clockwise lon=$testLon -> $recovered',
            );
          }
        }
      }
    });

    test('formatChartDegreeLabel formats deg_min, deg_only, deg_sign_min, and decimal', () {
      // 45.50° => Taurus (sign 1, glyph ♉) 15°30'
      expect(
        formatChartDegreeLabel(45.5, precision: 'deg_min'),
        "15°30'",
      );
      expect(
        formatChartDegreeLabel(45.5, precision: 'deg_only'),
        '15°',
      );
      expect(
        formatChartDegreeLabel(45.5, precision: 'deg_sign_min'),
        "15°♉30'",
      );
      expect(
        formatChartDegreeLabel(45.5, precision: 'decimal'),
        '15.50°',
      );
    });
  });

  group('ChartDefaultsScreen responsive UI tests', () {
    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'presets, pickers, switches, search filter & reset at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: const ChartDefaultsScreen(),
            ),
          );
          await _pumpFrames(tester);

          expect(find.byKey(const Key('chart_defaults_screen')), findsOneWidget);

          // 1. Apply Hellenistic Purist preset
          final hellenisticChip = find.byKey(
            const Key('chart_defaults_preset_hellenistic_purist'),
          );
          await tester.ensureVisible(hellenisticChip);
          await tester.tap(hellenisticChip);
          await _pumpFrames(tester, count: 3);

          var defs = AppThemeController.instance.defaultChartSettings;
          expect(defs.houseSystem, 'W');
          expect(defs.bodyPreset, 'classical_7');
          expect(defs.aspectSet, 'whole_sign');

          // 2. Apply Astronomer Odd Lab preset
          final astronomerChip = find.byKey(
            const Key('chart_defaults_preset_astronomer_odd_lab'),
          );
          await tester.ensureVisible(astronomerChip);
          await tester.tap(astronomerChip);
          await _pumpFrames(tester, count: 3);

          defs = AppThemeController.instance.defaultChartSettings;
          expect(defs.houseSystem, 'M');
          expect(defs.coordinateCenter, 'topocentric');
          expect(defs.positionMode, 'true_geometric');
          expect(defs.wheelOrientation, 'mc_top');
          expect(defs.degreeLabelPrecision, 'decimal');

          // 3. Open House System picker and pick Morinus ('M') explicitly
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_hsys_row')),
          );
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_hsys_opt_M')),
            inModal: true,
          );
          expect(AppThemeController.instance.defaultChartSettings.houseSystem, 'M');

          // 4. Select Draconic zodiac
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_zodiac_draconic')),
          );
          expect(
            AppThemeController.instance.defaultChartSettings.zodiacMode,
            'draconic',
          );

          // 5. Select 9th Harmonic
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_harmonic_9')),
          );
          expect(
            AppThemeController.instance.defaultChartSettings.harmonicNumber,
            9,
          );

          // 6. Toggle Uranian TNPs
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_uranian_switch')),
          );
          expect(
            AppThemeController.instance.defaultChartSettings.includeUranianTnps,
            isTrue,
          );

          // 7. Toggle Declination Parallels (turned on by Astronomer preset -> tap turns off, tap again turns on)
          final decFinder = find.byKey(
            const Key('chart_defaults_declinations_switch'),
          );
          final beforeDec = AppThemeController
              .instance.defaultChartSettings.includeDeclinationAspects;
          await _scrollToAndTap(tester, decFinder);
          expect(
            AppThemeController
                .instance.defaultChartSettings.includeDeclinationAspects,
            !beforeDec,
          );
          await tester.tap(decFinder);
          await tester.pump();
          expect(
            AppThemeController
                .instance.defaultChartSettings.includeDeclinationAspects,
            beforeDec,
          );

          // 8. Toggle Clockwise wheel, Egyptian Bounds ring, Decimal degree format
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_clockwise_switch')),
          );
          expect(
            AppThemeController.instance.defaultChartSettings.wheelDirection,
            'clockwise',
          );

          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_ring_bounds_egyptian')),
          );
          expect(
            AppThemeController.instance.defaultChartSettings.zodiacRingStyle,
            'bounds_egyptian',
          );

          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_degfmt_decimal')),
          );
          expect(
            AppThemeController.instance.defaultChartSettings.degreeLabelPrecision,
            'decimal',
          );

          // 9. Reset defaults at bottom of screen
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('chart_defaults_reset_btn')),
          );
          defs = AppThemeController.instance.defaultChartSettings;
          expect(defs.houseSystem, 'W');
          expect(defs.zodiacMode, 'tropical');
          expect(defs.harmonicNumber, 1);

          // 10. Scroll back up to search bar and verify search filters to Uranian
          await tester.scrollUntilVisible(
            find.byKey(const Key('chart_defaults_search_field')),
            -400,
            scrollable: _verticalScrollable(),
          );
          await tester.pump();
          await tester.enterText(
            find.byKey(const Key('chart_defaults_search_field')),
            'Uranian',
          );
          await _pumpFrames(tester, count: 3);
          expect(
            find.byKey(const Key('chart_defaults_uranian_switch')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Investigator Profile & Dashboard integration tests', () {
    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'first-open prompt, skip, and create investigator profile at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              routes: {
                '/chart_defaults': (_) => const ChartDefaultsScreen(),
              },
              home: const DashboardScreen(
                debugEmptyVault: true,
                forceFirstRunPrompt: true,
              ),
            ),
          );
          await _pumpFrames(tester, count: 8);

          // First-run prompt auto-opens
          expect(find.byKey(const Key('investigator_profile_sheet')),
              findsOneWidget);

          // Skip prompt
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('investigator_skip_btn')),
            inModal: true,
          );
          await _pumpFrames(tester, count: 5);
          expect(find.byKey(const Key('investigator_profile_sheet')),
              findsNothing);
          expect(
            AppThemeController.instance.investigatorProfile.promptCompleted,
            isTrue,
          );

          // Re-open from Empty Vault card button
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('empty_vault_investigator_btn')),
          );
          await _pumpFrames(tester, count: 5);
          expect(find.byKey(const Key('investigator_profile_sheet')),
              findsOneWidget);

          // Fill profile & birth details
          await tester.enterText(
            find.byKey(const Key('investigator_name_field')),
            'Ada Lovelace',
          );
          await tester.pump();
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('investigator_tradition_astronomy')),
            inModal: true,
          );
          await tester.scrollUntilVisible(
            find.byKey(const Key('investigator_birth_date_field')),
            220,
            scrollable: _verticalScrollable(inModal: true),
          );
          await tester.enterText(
            find.byKey(const Key('investigator_birth_date_field')),
            '1815-12-10',
          );
          await tester.enterText(
            find.byKey(const Key('investigator_birth_location_field')),
            'London, UK',
          );
          await tester.pump(const Duration(milliseconds: 220));

          // Save & Create Case
          await _scrollToAndTap(
            tester,
            find.byKey(const Key('investigator_create_save_btn')),
            inModal: true,
          );
          await _pumpFrames(tester, count: 6);

          final prof = AppThemeController.instance.investigatorProfile;
          expect(prof.displayName, 'Ada Lovelace');
          expect(prof.focusTradition, 'astronomy');
          expect(prof.caseId, isNotNull);

          // Pinned Investigator Card visible on Dashboard Cases tab
          await tester.scrollUntilVisible(
            find.byKey(const Key('dashboard_investigator_card')),
            -350,
            scrollable: _verticalScrollable(),
          );
          expect(find.byKey(const Key('dashboard_investigator_card')),
              findsOneWidget);
          expect(find.text('Ada Lovelace'), findsWidgets);

          // Switch to Settings tab and verify rows
          await tester.tap(find.byKey(const Key('nav_tab_settings')));
          await _pumpFrames(tester, count: 4);
          await tester.scrollUntilVisible(
            find.byKey(const Key('settings_chart_defaults_row')),
            260,
            scrollable: find.descendant(
              of: find.byKey(const Key('dashboard_settings_tab_view')),
              matching: find.byType(Scrollable),
            ),
          );
          expect(find.byKey(const Key('settings_investigator_profile_row')),
              findsOneWidget);
          expect(find.byKey(const Key('settings_chart_defaults_row')),
              findsOneWidget);

          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'link existing case recovers safely when stored caseId is missing and cases contain duplicates/nulls at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          AppThemeController.instance.updateInvestigatorProfile(
            const InvestigatorProfileConfig(
              displayName: 'Self',
              caseId: 'Self Test Chart',
              chartId: 'self',
              promptCompleted: true,
            ),
            persistToRust: false,
          );

          final casesWithEdgeEntries = <Map<String, dynamic>>[
            {'id': null, 'label': 'Corrupt Empty Id'},
            {'id': '', 'label': 'Blank Id'},
            {
              'id': 'case_alice',
              'label': 'Alice West',
              'primaryChart': {'id': 'alice_natal_1'},
            },
            {
              'id': 'case_alice',
              'label': 'Alice West Duplicate',
              'primaryChart': {'id': 'alice_natal_2'},
            },
            {
              'id': 'case_locked',
              'label': 'Locked Private Case',
              'isLocked': true,
              'primaryChart': {'id': 'locked_chart_1'},
            },
          ];

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      key: const Key('open_inv_sheet_btn'),
                      onPressed: () => showInvestigatorProfileSheet(
                        ctx,
                        existingCases: casesWithEdgeEntries,
                      ),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await _pumpFrames(tester, count: 4);

          await tester.tap(find.byKey(const Key('open_inv_sheet_btn')));
          await _pumpFrames(tester, count: 6);
          expect(find.byKey(const Key('investigator_profile_sheet')),
              findsOneWidget);

          await _scrollToAndTap(
            tester,
            find.byKey(const Key('investigator_link_existing_chip')),
            inModal: true,
          );
          await _pumpFrames(tester, count: 4);

          expect(find.byKey(const Key('investigator_link_case_dropdown')),
              findsOneWidget);
          expect(tester.takeException(), isNull);

          await _scrollToAndTap(
            tester,
            find.byKey(const Key('investigator_create_save_btn')),
            inModal: true,
          );
          await _pumpFrames(tester, count: 5);

          final updated = AppThemeController.instance.investigatorProfile;
          expect(updated.caseId, 'case_alice');
          expect(updated.chartId, 'alice_natal_1');
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('CreateCaseScreen inheritance & ChartViewScreen rendering', () {
    testWidgets('CreateCaseScreen inherits Morinus and Sidereal defaults', (
      tester,
    ) async {
      AppThemeController.instance.updateDefaultChartSettings(
        const DefaultChartSettingsConfig(
          houseSystem: 'M',
          zodiacMode: 'sidereal',
          siderealAyanamsa: 5,
        ),
        persistToRust: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const CreateCaseScreen(),
        ),
      );
      await _pumpFrames(tester, count: 5);

      final hsysDropdown = find.byKey(const Key('create_case_hsys_dropdown'));
      await tester.scrollUntilVisible(
        hsysDropdown,
        250,
        scrollable: _verticalScrollable(),
      );
      expect(hsysDropdown, findsOneWidget);
      expect(
        find.descendant(
          of: hsysDropdown,
          matching: find.textContaining('Morinus'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'ChartViewScreen renders with odd defaults cleanly at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          AppThemeController.instance.updateDefaultChartSettings(
            const DefaultChartSettingsConfig(
              houseSystem: 'M',
              zodiacMode: 'sidereal',
              siderealAyanamsa: 5,
              wheelOrientation: 'south_up',
              wheelDirection: 'clockwise',
              zodiacRingStyle: 'bounds_egyptian',
              degreeLabelPrecision: 'decimal',
            ),
            persistToRust: false,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: const RouteSettings(
                  name: '/chart_view',
                  arguments: {
                    'id': 'odd_defaults_test_case',
                    'name': 'Odd Defaults Test Chart',
                    'chartType': 'natal',
                    'location': 'London, UK',
                    'hasLocation': true,
                    'hasHouses': true,
                    'hsys': 'M',
                    'chartData': {
                      'jdUt': 2449884.0,
                      'lat': 51.5074,
                      'lon': -0.1278,
                      'hsys': 'M',
                    },
                  },
                ),
                builder: (_) => ChartViewScreen(key: UniqueKey()),
              ),
            ),
          );
          await _pumpFrames(tester, count: 6);

          expect(find.byType(CustomPaint), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
