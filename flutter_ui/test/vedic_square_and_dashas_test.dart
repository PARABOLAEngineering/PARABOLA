import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/dasha_view_screen.dart';
import 'package:flutter_ui/screens/notifications_screen.dart';
import 'package:flutter_ui/services/notification_bus_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/nakshatra_pictograms.dart';
import 'package:flutter_ui/widgets/vedic_square_chart.dart';

List<Map<String, dynamic>> _sampleVedicPlanets() => [
      {
        'id': 0,
        'name': 'Sun',
        'lon': 255.0,
        'signIndex': 8,
        'signName': 'Sagittarius',
        'deg': 15,
        'min': 0,
        'sec': 0,
        'isRetrograde': false,
      },
      {
        'id': 1,
        'name': 'Moon',
        'lon': 292.0,
        'signIndex': 9,
        'signName': 'Capricorn',
        'deg': 22,
        'min': 0,
        'sec': 0,
        'isRetrograde': false,
      },
      {
        'id': 4,
        'name': 'Mars',
        'lon': 315.0,
        'signIndex': 10,
        'signName': 'Aquarius',
        'deg': 15,
        'min': 0,
        'sec': 0,
        'isRetrograde': false,
      },
      {
        'id': 6,
        'name': 'Saturn',
        'lon': 18.0,
        'signIndex': 0,
        'signName': 'Aries',
        'deg': 18,
        'min': 0,
        'sec': 0,
        'isRetrograde': true,
      },
      {
        'id': 11,
        'name': 'True Node',
        'lon': 105.0,
        'signIndex': 3,
        'signName': 'Cancer',
        'deg': 15,
        'min': 0,
        'sec': 0,
        'isRetrograde': true,
      },
      {
        'id': -101,
        'name': 'South Node',
        'lon': 285.0,
        'signIndex': 9,
        'signName': 'Capricorn',
        'deg': 15,
        'min': 0,
        'sec': 0,
        'isRetrograde': true,
      },
    ];

Map<String, dynamic> _sampleTimelineFallback() => {
      'system': 'vimshottari',
      'systemLabel': 'Vimshottari Dasha (120y)',
      'yearBasis': 'tropical_365_2422',
      'daysPerYear': 365.2422,
      'seed': 'moon',
      'ayanamsaId': 1,
      'ayanamsaName': 'Lahiri',
      'ayanamsaDeg': 23.857,
      'isFallbackLahiri': false,
      'birthJdUt': 2451545.0,
      'birthUtc': '2000-01-01T12:00:00Z',
      'referenceJdUt': 2451545.0,
      'referenceUtc': '2000-01-01T12:00:00Z',
      'seedSiderealLon': 292.0,
      'nakshatraIndex': 21,
      'nakshatraName': 'Shravana',
      'nakshatraPada': 4,
      'nakshatraLord': 'Moon',
      'nakshatraElapsedDeg': 12.0,
      'nakshatraElapsedPct': 90.0,
      'birthBalanceYears': 1.0,
      'birthBalanceDays': 365.2422,
      'birthBalanceDisplay': '1y 0m 0d',
      'active': {
        'referenceJdUt': 2451545.0,
        'referenceUtc': '2000-01-01T12:00:00Z',
        'summaryLine': 'Moon MD / Mercury AD',
        'mahadasha': {'lord': 'Moon', 'level': 1},
        'antardasha': {'lord': 'Mercury', 'level': 2},
      },
      'mahadashas': [
        {
          'level': 1,
          'system': 'vimshottari',
          'lord': 'Moon',
          'lordSanskrit': 'Chandra',
          'lordGlyph': '☽',
          'path': '1:Moon',
          'lordIndex': 3,
          'startJd': 2451545.0,
          'unclippedStartJd': 2448257.82,
          'endJd': 2451910.2422,
          'startUtc': '2000-01-01T12:00:00Z',
          'endUtc': '2000-12-31T17:48:46Z',
          'durationDays': 365.2422,
          'durationYears': 1.0,
          'isBirthBalance': true,
          'isActive': true,
          'subperiods': [
            {
              'level': 2,
              'system': 'vimshottari',
              'lord': 'Mercury',
              'lordSanskrit': 'Budha',
              'lordGlyph': '☿',
              'path': '1:Moon/2:Mercury',
              'lordIndex': 8,
              'startJd': 2451545.0,
              'unclippedStartJd': 2451392.0,
              'endJd': 2451910.2422,
              'startUtc': '2000-01-01T12:00:00Z',
              'endUtc': '2000-12-31T17:48:46Z',
              'durationDays': 365.2422,
              'durationYears': 1.0,
              'isBirthBalance': true,
              'isActive': true,
              'subperiods': const [],
            },
          ],
        },
        {
          'level': 1,
          'system': 'vimshottari',
          'lord': 'Mars',
          'lordSanskrit': 'Mangala',
          'lordGlyph': '♂',
          'path': '2:Mars',
          'lordIndex': 4,
          'startJd': 2451910.2422,
          'unclippedStartJd': 2451910.2422,
          'endJd': 2454466.9376,
          'startUtc': '2000-12-31T17:48:46Z',
          'endUtc': '2008-01-01T10:30:00Z',
          'durationDays': 2556.6954,
          'durationYears': 7.0,
          'isBirthBalance': false,
          'isActive': false,
          'subperiods': const [],
        },
      ],
    };

void main() {
  group('Vedic Square Charts, Dashas, Knowledgebase & Alerts', () {
    NotificationPreferences? savedPrefs;

    setUp(() {
      AppThemeController.instance.resetForTest();
      resetFallbackKnowledgeStoreForTest();
      NotificationBusService.instance.stop();
      NotificationBusService.instance.clearCachedState();
      if (ParabolaBridge.isAvailable) {
        try {
          savedPrefs = ParabolaBridge().getNotificationPreferences();
        } catch (_) {}
      }
    });

    tearDown(() {
      if (ParabolaBridge.isAvailable && savedPrefs != null) {
        try {
          ParabolaBridge().updateNotificationPreferences(savedPrefs!);
        } catch (_) {}
      }
      NotificationBusService.instance.stop();
      NotificationBusService.instance.clearCachedState();
      resetFallbackKnowledgeStoreForTest();
      AppThemeController.instance.resetForTest();
    });

    test('VedicSquareChartGeometry maps North, South & Chandra Lagna cleanly',
        () {
      // Leo Lagna (sign index 4 => 5 = Leo)
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(1, 4), 5);
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(4, 4), 8);
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(7, 4), 11);
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(10, 4), 2);
      expect(VedicSquareChartGeometry.northIndianHouseForSign(4, 4), 1);
      expect(VedicSquareChartGeometry.northIndianHouseForSign(3, 4), 12);
      expect(VedicSquareChartGeometry.northIndianHouseForSign(0, 4), 9);

      // Taurus Lagna (1) & Pisces Lagna (11)
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(1, 1), 2);
      expect(VedicSquareChartGeometry.northIndianHouseForSign(0, 1), 12);
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(1, 11), 12);
      expect(VedicSquareChartGeometry.northIndianRashiForHouse(2, 11), 1);

      // South Indian 4x4 fixed Rashi perimeter across all 12 signs
      final expectedSouth = <(int, int)>[
        (1, 0), // 0 Aries
        (2, 0), // 1 Taurus
        (3, 0), // 2 Gemini
        (3, 1), // 3 Cancer
        (3, 2), // 4 Leo
        (3, 3), // 5 Virgo
        (2, 3), // 6 Libra
        (1, 3), // 7 Scorpio
        (0, 3), // 8 Sagittarius
        (0, 2), // 9 Capricorn
        (0, 1), // 10 Aquarius
        (0, 0), // 11 Pisces
      ];
      for (var s = 0; s < 12; s++) {
        expect(
          VedicSquareChartGeometry.southIndianGridCellForSign(s),
          expectedSouth[s],
        );
      }

      // Houseless Chandra Lagna fallback anchors on Moon sign (Capricorn = 9)
      final chandra = VedicSquareChartGeometry.resolveAnchorSign(
        hasHouses: false,
        ascLon: 45.0,
        planets: _sampleVedicPlanets(),
      );
      expect(chandra.sign, 9);
      expect(chandra.isChandraFallback, isTrue);

      final ariesDefault = VedicSquareChartGeometry.resolveAnchorSign(
        hasHouses: false,
        ascLon: 45.0,
        planets: const [],
      );
      expect(ariesDefault.sign, 0);
      expect(ariesDefault.isChandraFallback, isTrue);

      // Short labels
      expect(VedicSquareChartGeometry.vedicPlanetShortLabel('Sun', id: 0), 'Su');
      expect(VedicSquareChartGeometry.vedicPlanetShortLabel('Moon', id: 1), 'Mo');
      expect(VedicSquareChartGeometry.vedicPlanetShortLabel('True Node', id: 11), 'Ra');
      expect(VedicSquareChartGeometry.vedicPlanetShortLabel('South Node', id: -101), 'Ke');
      expect(VedicSquareChartGeometry.vedicPlanetShortLabel('Chiron', id: 15), 'Ch');
    });

    test('Knowledgebase fallback includes Vimshottari Dasha & Vedic Square articles',
        () {
      final dashaKb = resolveKnowledgeArticle('kb://traditions/vimshottari-dasha')!;
      expect(dashaKb['title'], contains('Vimshottari'));
      expect((dashaKb['traditions'] as List), containsAll(['vedic', 'astronomy']));
      expect((dashaKb['factoids'] as List).length, greaterThanOrEqualTo(1));

      final sqKb = resolveKnowledgeArticle('kb://traditions/vedic-square-charts')!;
      expect(sqKb['title'], contains('Vedic Square'));
      expect((sqKb['traditions'] as List), containsAll(['vedic', 'astronomy']));
      expect((sqKb['factoids'] as List).length, greaterThanOrEqualTo(1));
    });

    test(
      'North Indian house planet rects & Rashi anchors lie strictly inside their house polygons across houses 1..12',
      () {
        for (int h = 1; h <= 12; h++) {
          expect(
            VedicSquareChartGeometry.isPointStrictlyInNorthHouse(
              h,
              const Offset(0.5, 0.5),
            ),
            isFalse,
            reason: 'Center point (0.5, 0.5) should not be strictly inside $h',
          );
          final anchor = VedicSquareChartGeometry.northHouseRashiAnchor(h);
          expect(
            VedicSquareChartGeometry.isPointStrictlyInNorthHouse(h, anchor),
            isTrue,
            reason: 'Rashi anchor $anchor escaped house $h polygon',
          );
          for (int other = 1; other <= 12; other++) {
            if (other == h) continue;
            expect(
              VedicSquareChartGeometry.isPointStrictlyInNorthHouse(
                other,
                anchor,
              ),
              isFalse,
              reason: 'House $h Rashi anchor $anchor fell inside house $other',
            );
          }
          for (final showNak in const [false, true]) {
            final rect = VedicSquareChartGeometry.northHousePlanetRect(
              h,
              showNakshatras: showNak,
            );
            for (final corner in [
              Offset(rect.left, rect.top),
              Offset(rect.right, rect.top),
              Offset(rect.left, rect.bottom),
              Offset(rect.right, rect.bottom),
            ]) {
              expect(
                VedicSquareChartGeometry.isPointStrictlyInNorthHouse(h, corner),
                isTrue,
                reason:
                    'Planet rect corner $corner escaped house $h (showNakshatras=$showNak)',
              );
            }
          }
        }
      },
    );

    test(
      'Nakshatra catalog & exact boundary partition match 27 sectors across all 12 signs',
      () {
        expect(kNakshatraCatalog.length, 27);
        for (int i = 0; i < 27; i++) {
          expect(kNakshatraCatalog[i].index, i);
          expect(kNakshatraCatalog[i].name.isNotEmpty, isTrue);
          expect(kNakshatraCatalog[i].shortCode.isNotEmpty, isTrue);
          expect(
            resolveNakshatraIndex(name: kNakshatraCatalog[i].name),
            i,
          );
        }

        expect(nakshatraIndexForSiderealLon(0.0), 0);
        expect(nakshatraPadaForSiderealLon(0.0), 1);
        expect(nakshatraIndexForSiderealLon(13.3333), 0);
        expect(nakshatraPadaForSiderealLon(13.3333), 4);
        expect(nakshatraIndexForSiderealLon(13.34), 1);
        expect(nakshatraPadaForSiderealLon(13.34), 1);
        expect(nakshatraIndexForSiderealLon(292.0), 21); // Shravana P4
        expect(nakshatraPadaForSiderealLon(292.0), 4);
        expect(nakshatraIndexForSiderealLon(359.99), 26); // Revati P4
        expect(nakshatraPadaForSiderealLon(359.99), 4);
        expect(
          resolveNakshatraIndex(index: 22, name: 'Shravana'),
          21,
        );

        for (int s = 0; s < 12; s++) {
          final segs = nakshatraSegmentsForSign(s);
          expect(segs, isNotEmpty);
          expect(segs.first.startFrac, closeTo(0.0, 1e-9));
          expect(segs.last.endFrac, closeTo(1.0, 1e-9));
          double spanSum = 0.0;
          for (int k = 0; k < segs.length; k++) {
            expect(segs[k].fracSpan, greaterThan(0.0));
            spanSum += segs[k].fracSpan;
            if (k + 1 < segs.length) {
              expect(segs[k + 1].startFrac, closeTo(segs[k].endFrac, 1e-9));
            }
          }
          expect(spanSum, closeTo(1.0, 1e-9));
        }
      },
    );

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'VedicSquareChart renders North & South cleanly across themes and handles tap at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final planets = _sampleVedicPlanets();
          final transits = [
            {
              'id': 5,
              'name': 'Jupiter',
              'lon': 72.0,
              'signIndex': 2,
              'deg': 12,
              'isRetrograde': false,
            }
          ];
          final timeline = _sampleTimelineFallback();

          for (final themeId in const [
            'cupertino_dark',
            'cupertino_light',
            'liquid_glass',
          ]) {
            AppThemeController.instance
                .setActiveTheme(themeId, persistToRust: false);

            for (final style in const ['vedic_north', 'vedic_south']) {
              int? selectedIdx;
              await tester.pumpWidget(
                MaterialApp(
                  theme: AppTheme.themeData,
                  home: Scaffold(
                    body: Center(
                      child: SizedBox(
                        width: 320,
                        height: 320,
                        child: VedicSquareChart(
                          style: style,
                          planets: planets,
                          outerPlanets: transits,
                          ascLon: 135.0,
                          hasHouses: true,
                          selectedPlanetIndex: selectedIdx,
                          onPlanetSelected: (i) => selectedIdx = i,
                          chartTitle: 'Rashi D-1',
                          ayanamsaLabel: 'Lahiri',
                          dashaSummary: timeline,
                          transparentBackground: themeId == 'liquid_glass',
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
              expect(
                find.byKey(Key(style == 'vedic_north'
                    ? 'vedic_north_chart'
                    : 'vedic_south_chart')),
                findsOneWidget,
              );
              final sunBadge = find.byKey(const Key('vedic_planet_badge_0'));
              expect(sunBadge, findsOneWidget);
              await tester.tap(sunBadge);
              await tester.pump();
              expect(selectedIdx, 0);
              expect(tester.takeException(), isNull);
            }
          }
        },
      );

      testWidgets(
        'ChartViewScreen bakes Dasha banner & tab, switches wheel <-> North/South squares & inspects planets at ${size.width.toInt()}x${size.height.toInt()}',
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
              onGenerateRoute: buildParabolaRoute,
              home: ChartViewScreen(
                initialArgs: {
                  'label': 'Sidereal Test Chart',
                  'type': 'natal',
                  'location': 'New Delhi, India',
                  'hasLocation': true,
                  'hasHouses': true,
                  'hsys': 'W',
                  'siderealAyanamsa': 1,
                  if (!ParabolaBridge.isAvailable)
                    'initialDashaTimeline': _sampleTimelineFallback(),
                  'chartData': {
                    'jdUt': 2451545.0,
                    'lat': 28.6139,
                    'lon': 77.2090,
                    'hsys': 'W',
                    'siderealAyanamsa': 1,
                  },
                },
              ),
            ),
          );
          await tester.pump();

          for (var i = 0; i < 40; i++) {
            final banner = find.byKey(const Key('chart_baked_dasha_banner'));
            final switchBtn = find.byKey(const Key('chart_style_vedic_north'));
            if (banner.evaluate().isNotEmpty &&
                switchBtn.evaluate().isNotEmpty) {
              break;
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }

          expect(find.byKey(const Key('chart_style_switcher')), findsOneWidget);
          expect(
            find.byKey(const Key('chart_baked_dasha_banner')),
            findsOneWidget,
          );
          expect(find.text('Dashas'), findsOneWidget);

          // Switch to North Indian Square
          final northBtn = find.byKey(const Key('chart_style_vedic_north'));
          await tester.ensureVisible(northBtn);
          await tester.tap(northBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.byKey(const Key('vedic_north_chart')), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Toggle Vedic planet symbol modes: Western glyphs, Both, and Jyotish Abbr
          final westernSymBtn =
              find.byKey(const Key('vedic_label_style_western_glyphs'));
          final bothSymBtn = find.byKey(const Key('vedic_label_style_both'));
          final abbrSymBtn =
              find.byKey(const Key('vedic_label_style_vedic_abbr'));
          expect(westernSymBtn, findsOneWidget);
          await tester.ensureVisible(westernSymBtn);
          await tester.tap(westernSymBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(tester.takeException(), isNull);

          await tester.ensureVisible(bothSymBtn);
          await tester.tap(bothSymBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(tester.takeException(), isNull);

          await tester.ensureVisible(abbrSymBtn);
          await tester.tap(abbrSymBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(tester.takeException(), isNull);

          // Toggle Nakshatra boundary bands ON across North Sq, South Sq, and Wheel
          final nakToggle =
              find.byKey(const Key('chart_nakshatras_toggle_btn'));
          expect(nakToggle, findsOneWidget);
          await tester.ensureVisible(nakToggle);
          await tester.tap(nakToggle);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);

          // Tap planet badge inside square chart
          final badge0 = find.byKey(const Key('vedic_planet_badge_0'));
          if (badge0.evaluate().isNotEmpty) {
            await tester.ensureVisible(badge0);
            await tester.tap(badge0);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 120));
          }
          expect(tester.takeException(), isNull);

          // Switch to South Indian 4x4 (with Nakshatras active)
          final southBtn = find.byKey(const Key('chart_style_vedic_south'));
          await tester.ensureVisible(southBtn);
          await tester.tap(southBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.byKey(const Key('vedic_south_chart')), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Switch back to Circular Wheel (with Nakshatra ring active)
          final wheelBtn = find.byKey(const Key('chart_style_western_wheel'));
          await tester.ensureVisible(wheelBtn);
          await tester.tap(wheelBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);

          // Open Dashas tab inside analysis panel
          final dashaTabChip = find.widgetWithText(ChoiceChip, 'Dashas');
          await tester.ensureVisible(dashaTabChip);
          await tester.tap(dashaTabChip);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.byKey(const Key('chart_dashas_tab_panel')), findsOneWidget);
          expect(
            find.byKey(const Key('chart_dasha_open_explorer_btn')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'DashaViewScreen displays Vimshottari Balance, expands subperiods, switches Yogini & Savana basis',
      (tester) async {
        tester.view.physicalSize = const Size(420, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: RouteSettings(
                arguments: {
                  'label': 'J2000 Vedic Test',
                  'jdUt': 2451545.0,
                  'lat': 28.6139,
                  'lon': 77.2090,
                  'hasLocation': true,
                  'hsys': 'W',
                  'siderealAyanamsa': 1,
                  'referenceJdUt': 2451545.0,
                  if (!ParabolaBridge.isAvailable)
                    'initialTimeline': _sampleTimelineFallback(),
                },
              ),
              builder: (_) => const DashaViewScreen(),
            ),
          ),
        );
        await tester.pump();

        for (var i = 0; i < 40; i++) {
          if (find.byKey(const Key('dasha_birth_balance_card')).evaluate().isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(find.byKey(const Key('dasha_birth_balance_card')), findsOneWidget);
        expect(find.byKey(const Key('dasha_active_banner')), findsOneWidget);

        if (ParabolaBridge.isAvailable) {
          // Tap an Antardasha to lazily expand L3 Pratyantardashas
          final firstAd = find.textContaining('Antardasha:');
          if (firstAd.evaluate().isNotEmpty) {
            await tester.ensureVisible(firstAd.first);
            await tester.pumpAndSettle();
            await tester.tap(firstAd.first);
            await tester.pump();
            for (var i = 0; i < 30; i++) {
              if (find.textContaining('Pratyantardasha:').evaluate().isNotEmpty) {
                break;
              }
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pump(const Duration(milliseconds: 50));
            }
            expect(find.textContaining('Pratyantardasha:'), findsWidgets);
          }

          // Switch to Yogini (36y)
          await tester.tap(find.byKey(const Key('dasha_system_yogini')));
          await tester.pump();
          for (var i = 0; i < 30; i++) {
            if (find.textContaining('YOGINI DASHA').evaluate().isNotEmpty &&
                find.byKey(const Key('dasha_birth_balance_card')).evaluate().isNotEmpty) {
              break;
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(find.textContaining('YOGINI DASHA'), findsOneWidget);

          // Change year basis to Savana 360d
          await tester.tap(find.byKey(const Key('dasha_year_basis_dropdown')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('360d Savana').last);
          await tester.pump();
          for (var i = 0; i < 30; i++) {
            if (find.byKey(const Key('dasha_birth_balance_card')).evaluate().isNotEmpty) {
              break;
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NotificationsScreen renders Dasha transition category switch & depth/system/basis dropdowns without overflow at 360x800',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const NotificationsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Subscriptions & Settings'));
        await tester.pumpAndSettle();

        final dashaSwitch = find.byKey(const Key('notify_cat_dashas'));
        final listScroll = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(dashaSwitch, 180, scrollable: listScroll);
        await tester.ensureVisible(dashaSwitch);
        await tester.pumpAndSettle();

        expect(dashaSwitch, findsOneWidget);
        expect(find.text('Dasha Alert System'), findsOneWidget);
        expect(find.text('Dasha Alert Depth'), findsOneWidget);
        expect(find.text('Dasha Year Basis'), findsOneWidget);

        if (ParabolaBridge.isAvailable) {
          final createdCase = ParabolaBridge().createCase(
            title: 'Dasha Alert Sub Test',
            category: 'person',
            initialChart: {
              'label': 'Arjuna',
              'role': 'natal',
              'year': 1995,
              'month': 8,
              'day': 10,
              'timeType': 'EXACT',
              'timeStr': '06:30:00',
              'locationName': 'New Delhi, India',
              'lat': 28.6139,
              'lon': 77.2090,
              'hsys': 'W',
            },
          );
          if (createdCase != null) {
            final cid = createdCase['id'] as String;
            final chId = ((createdCase['charts'] as List).first as Map)['id']
                as String;
            addTearDown(() {
              try {
                ParabolaBridge().deleteCase(cid);
                for (final tr in ParabolaBridge().listTrash()) {
                  if (tr['caseId'] == cid) {
                    final tid = tr['trashId'] as String?;
                    if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                  }
                }
              } catch (_) {}
            });

            final updated = ParabolaBridge().subscribeChartDashaAlerts(
              caseId: cid,
              chartId: chId,
              enabled: true,
              system: 'vimshottari',
              minLevel: 2,
              yearBasis: 'tropical_365_2422',
            );
            expect(updated.categories.dashaShifts, isTrue);
            expect(updated.perChartOverrides['$cid:$chId']?.enabled, isTrue);
          }
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ChartDefaultsScreen toggles North/South Square layout styles & Dasha defaults with live preview at 360x800',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const ChartDefaultsScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final northChip = find.byKey(const Key('chart_defaults_style_vedic_north'));
        final mainScroll = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;
        await tester.scrollUntilVisible(northChip, 250, scrollable: mainScroll);
        await tester.ensureVisible(northChip);
        await tester.pumpAndSettle();
        await tester.tap(northChip);
        await tester.pumpAndSettle();
        expect(AppThemeController.instance.defaultChartSettings.chartStyle,
            'vedic_north');

        final southChip = find.byKey(const Key('chart_defaults_style_vedic_south'));
        await tester.ensureVisible(southChip);
        await tester.pumpAndSettle();
        await tester.tap(southChip);
        await tester.pumpAndSettle();
        expect(AppThemeController.instance.defaultChartSettings.chartStyle,
            'vedic_south');
        expect(tester.takeException(), isNull);

        final westernVedicChip = find.byKey(
            const Key('chart_defaults_vedic_label_western_glyphs'));
        await tester.ensureVisible(westernVedicChip);
        await tester.pumpAndSettle();
        await tester.tap(westernVedicChip);
        await tester.pumpAndSettle();
        expect(
          AppThemeController
              .instance.defaultChartSettings.vedicPlanetLabelStyle,
          'western_glyphs',
        );
        expect(tester.takeException(), isNull);

        final nakSwitch =
            find.byKey(const Key('chart_defaults_nakshatras_switch'));
        await tester.scrollUntilVisible(nakSwitch, 250, scrollable: mainScroll);
        await tester.ensureVisible(nakSwitch);
        await tester.pumpAndSettle();
        await tester.tap(nakSwitch);
        await tester.pumpAndSettle();
        expect(
          AppThemeController.instance.defaultChartSettings.showNakshatrasDefault,
          isTrue,
        );
        expect(tester.takeException(), isNull);

        // Scroll back to top and confirm VedicSquareChart renders in live preview
        await tester.scrollUntilVisible(
          find.byKey(const Key('vedic_south_chart')),
          -350,
          scrollable: mainScroll,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vedic_south_chart')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
