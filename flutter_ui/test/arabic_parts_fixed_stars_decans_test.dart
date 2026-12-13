import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_defaults_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

Finder _verticalScrollable({bool inModal = false}) {
  final all = find.byWidgetPredicate(
    (w) =>
        w is Scrollable &&
        w.axisDirection == AxisDirection.down &&
        w.restorationId != 'editable',
  );
  return inModal ? all.last : all.first;
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 160));
}

Future<void> _scrollToAndTap(
  WidgetTester tester,
  Finder target, {
  double delta = 280.0,
}) async {
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: _verticalScrollable(),
  );
  await tester.pump();
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 180));
}

ChartWheelPainter _getWheelPainter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .where((cp) => cp.painter is ChartWheelPainter)
    .map((cp) => cp.painter as ChartWheelPainter)
    .first;

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  tearDown(() {
    AppThemeController.instance.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  group('1. Decans & Faces Knowledgebase & Chaldean Wheel Style', () {
    test('resolveKnowledgeArticle and resolveKnowledgeCatalog expose Decans explainer', () {
      final art = resolveKnowledgeArticle('kb://traditions/decans-faces');
      expect(art, isNotNull);
      expect(art!['category'], 'traditions');
      expect(art['title'], contains('Decans'));
      expect(art['astrology'], contains('Chaldean'));
      expect(art['astrology'], contains('Drekkana'));
      final factoids = (art['factoids'] as List).cast<Map>();
      expect(factoids.length, greaterThanOrEqualTo(3));

      final searchHits = resolveKnowledgeCatalog(search: 'decan');
      expect(
        searchHits.any((a) => a['slug'] == 'kb://traditions/decans-faces'),
        isTrue,
      );
    });

    testWidgets('Decans zodiacRingStyle renders Chaldean glyphs without error',
        (tester) async {
      AppThemeController.instance.updateDefaultChartSettings(
        AppThemeController.instance.defaultChartSettings
            .copyWith(zodiacRingStyle: 'decans'),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData,
          home: Scaffold(
            body: Center(
              child: CustomPaint(
                size: const Size(320, 320),
                painter: ChartWheelPainter(
                  const [
                    {'name': 'Sun', 'glyph': '☉', 'lon': 285.0},
                    {'name': 'Moon', 'glyph': '☽', 'lon': 48.0},
                  ],
                  const [0, 0, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330],
                  zodiacRingStyle: 'decans',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_getWheelPainter(tester).zodiacRingStyle, 'decans');
      expect(tester.takeException(), isNull);
    });

    for (final themeId in const ['liquid_glass', 'frosted_glass']) {
      testWidgets(
        'Fullscreen desktop 1920x1080 renders $themeId with decans and biwheel transits ON cleanly',
        (tester) async {
          tester.view.physicalSize = const Size(1920, 1080);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          AppThemeController.instance.setActiveTheme(
            themeId,
            persistToRust: false,
          );
          AppThemeController.instance.updateDefaultChartSettings(
            AppThemeController.instance.defaultChartSettings.copyWith(
              zodiacRingStyle: 'decans',
            ),
            persistToRust: false,
          );

          final chartArgs = {
            'label': 'J2000 Reference',
            'type': 'natal',
            'location': 'New York, NY',
            'hasLocation': true,
            'hasHouses': true,
            'hsys': 'W',
            'showTransits': true,
            'chartData': {
              'jdUt': 2451545.0,
              'lat': 40.7128,
              'lon': -74.0060,
              'hsys': 'W',
            },
          };

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: RouteSettings(arguments: chartArgs),
                builder: (_) => const ChartViewScreen(),
              ),
            ),
          );
          await tester.pump();
          for (var i = 0; i < 30; i++) {
            if (_getWheelPainter(tester).outerPlanets.isNotEmpty) break;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }

          final painter = _getWheelPainter(tester);
          expect(painter.zodiacRingStyle, 'decans');
          expect(painter.outerPlanets, isNotEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('2. Arabic Parts Catalog & Pin-to-Wheel (Responsive)', () {
    for (final viewport in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'Default OFF -> enable catalog -> search & pin part on wheel cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          final chartArgs = {
            'label': 'J2000 Reference',
            'type': 'natal',
            'location': 'New York, NY',
            'hasLocation': true,
            'hasHouses': true,
            'hsys': 'W',
            'chartData': {
              'jdUt': 2451545.0,
              'lat': 40.7128,
              'lon': -74.0060,
              'hsys': 'W',
            },
          };

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: RouteSettings(arguments: chartArgs),
                builder: (_) => const ChartViewScreen(),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          // Arabic Parts and Fixed Stars must both start OFF on the wheel.
          expect(_getWheelPainter(tester).showArabicPartsOnWheel, isFalse);
          expect(_getWheelPainter(tester).arabicParts, isEmpty);
          expect(_getWheelPainter(tester).showFixedStarsOnWheel, isFalse);
          expect(_getWheelPainter(tester).fixedStars, isEmpty);

          // Open Lots tab: Arabic Parts Catalog toggle is present and OFF.
          final lotsChip = find.textContaining('Lots (').first;
          await _tapVisible(tester, lotsChip);

          final enableSwitch =
              find.byKey(const Key('chart_arabic_parts_enable_switch'));
          expect(enableSwitch, findsOneWidget);
          expect(tester.widget<SwitchListTile>(enableSwitch).value, isFalse);
          expect(
            find.byKey(const Key('chart_arabic_parts_search')),
            findsNothing,
          );

          // Opt in to the catalog.
          await _tapVisible(tester, enableSwitch);
          expect(tester.widget<SwitchListTile>(enableSwitch).value, isTrue);
          expect(
            find.byKey(const Key('chart_arabic_parts_search')),
            findsOneWidget,
          );

          // Filter by 'Marriage' and pin Marriage to the chart wheel.
          await tester.enterText(
            find.byKey(const Key('chart_arabic_parts_search')),
            'Marriage',
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));

          final marriagePin =
              find.byKey(const Key('arabic_part_pin_marriage'));
          expect(marriagePin, findsOneWidget);
          await _tapVisible(tester, marriagePin);

          final painter = _getWheelPainter(tester);
          expect(painter.showArabicPartsOnWheel, isTrue);
          expect(
            painter.arabicParts.any((p) => p['id'] == 'marriage'),
            isTrue,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('3. Fixed Stars Presets, Orbs & Pin-to-Wheel (Responsive)', () {
    for (final viewport in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'Default OFF -> switch catalog presets, disable conjunction filter & pin star at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          final chartArgs = {
            'label': 'J2000 Reference',
            'type': 'natal',
            'location': 'New York, NY',
            'hasLocation': true,
            'hasHouses': true,
            'hsys': 'W',
            'chartData': {
              'jdUt': 2451545.0,
              'lat': 40.7128,
              'lon': -74.0060,
              'hsys': 'W',
            },
          };

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              onGenerateRoute: (_) => MaterialPageRoute(
                settings: RouteSettings(arguments: chartArgs),
                builder: (_) => const ChartViewScreen(),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          final starsTab = find.byKey(const Key('chart_tab_fixed_stars'));
          await _tapVisible(tester, starsTab);

          final starWheelSwitch =
              find.byKey(const Key('chart_fixed_stars_wheel_switch'));
          expect(starWheelSwitch, findsOneWidget);
          expect(tester.widget<SwitchListTile>(starWheelSwitch).value, isFalse);

          // Show all stars in Royal 4 preset (not only conjunctions).
          final conjSwitch =
              find.byKey(const Key('chart_star_conj_only_switch'));
          await _tapVisible(tester, conjSwitch);
          expect(tester.widget<SwitchListTile>(conjSwitch).value, isFalse);

          final royalChip = find.byKey(const Key('chart_star_catalog_royal_4'));
          await _tapVisible(tester, royalChip);
          expect(find.textContaining('Regulus'), findsWidgets);
          expect(find.textContaining('Aldebaran'), findsWidgets);
          expect(find.textContaining('Antares'), findsWidgets);
          expect(find.textContaining('Fomalhaut'), findsWidgets);

          // Pin Regulus (also enables Fixed Stars on the wheel).
          final regulusPin = find.byKey(const Key('fixed_star_pin_alf_leo'));
          await _tapVisible(tester, regulusPin);

          final painter = _getWheelPainter(tester);
          expect(painter.showFixedStarsOnWheel, isTrue);
          expect(
            painter.fixedStars.any((s) => s['id'] == 'alf_leo'),
            isTrue,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('4. ChartDefaultsScreen Controls & Decans Explainer Sheet', () {
    for (final viewport in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'Defaults stay OFF initially, update on toggle, and open Decans KB sheet at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              home: const ChartDefaultsScreen(),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          final decansBtn =
              find.byKey(const Key('chart_defaults_decan_kb_btn'));
          await _scrollToAndTap(tester, decansBtn);
          await tester.pump(const Duration(milliseconds: 250));

          // Bottom sheet displays Decans & Faces KB article.
          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining('Chaldean'), findsWidgets);
          final drekkanaFinder = find.textContaining('Drekkana');
          await tester.scrollUntilVisible(
            drekkanaFinder,
            240.0,
            scrollable: _verticalScrollable(inModal: true),
          );
          expect(drekkanaFinder, findsWidgets);

          // Close the modal sheet before toggling default switches.
          Navigator.of(tester.element(find.textContaining('Chaldean').last)).pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          final partsDefSwitch =
              find.byKey(const Key('chart_defaults_arabic_parts_switch'));
          await tester.scrollUntilVisible(
            partsDefSwitch,
            260.0,
            scrollable: _verticalScrollable(),
          );
          await tester.pump();
          expect(tester.widget<SwitchListTile>(partsDefSwitch).value, isFalse);
          await _tapVisible(tester, partsDefSwitch);
          expect(
            AppThemeController.instance.defaultChartSettings.showArabicPartsDefault,
            isTrue,
          );

          final starsDefSwitch =
              find.byKey(const Key('chart_defaults_fixed_stars_switch'));
          await tester.scrollUntilVisible(
            starsDefSwitch,
            200.0,
            scrollable: _verticalScrollable(),
          );
          await tester.pump();
          expect(tester.widget<SwitchListTile>(starsDefSwitch).value, isFalse);
          await _tapVisible(tester, starsDefSwitch);
          expect(
            AppThemeController.instance.defaultChartSettings.showFixedStarsDefault,
            isTrue,
          );

          final royalDefChip =
              find.byKey(const Key('chart_defaults_star_catalog_royal_4'));
          await _scrollToAndTap(tester, royalDefChip);
          expect(
            AppThemeController.instance.defaultChartSettings.fixedStarCatalog,
            'royal_4',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
