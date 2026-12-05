import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/data/zodiac_kb_catalog.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/knowledgebase_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/nakshatra_pictograms.dart';

void main() {
  group('Signs, Decans & Nakshatras Knowledgebase and Interactive Tooltips', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
    });

    test('resolveKnowledgeCatalog exposes 12 Signs, 36 Decans & 27 Nakshatras + aliases',
        () {
      final signs = resolveKnowledgeCatalog(category: 'signs');
      expect(signs.length, 12);
      expect(signs.first['slug'], 'kb://signs/aries');
      expect(signs.last['slug'], 'kb://signs/pisces');

      final decans = resolveKnowledgeCatalog(category: 'decans');
      expect(decans.length, 36);
      expect(decans.first['slug'], 'kb://decans/aries-1');
      expect(decans.last['slug'], 'kb://decans/pisces-3');

      final naks = resolveKnowledgeCatalog(category: 'nakshatras');
      expect(naks.length, 27);
      expect(naks.first['slug'], 'kb://nakshatras/ashwini');
      expect(naks.last['slug'], 'kb://nakshatras/revati');

      final leo = resolveKnowledgeArticle('kb://rashi/leo')!;
      expect(leo['slug'], 'kb://signs/leo');
      expect(leo['subtitle'], contains('Sun'));

      final scorpio = resolveKnowledgeArticle('parabola://v1/knowledge/signs/scorpio')!;
      expect(scorpio['slug'], 'kb://signs/scorpio');

      final aries1 = resolveKnowledgeArticle('kb://decan/aries-1')!;
      expect(aries1['slug'], 'kb://decans/aries-1');
      expect(aries1['subtitle'], contains('Mars'));
      expect(resolveKnowledgeArticle('kb://decans/1')!['slug'], 'kb://decans/aries-1');

      // Decans start at 0°: 0°–9°, 10°–19°, 20°–29° (not 0°–10°…).
      expect(decanInfoFor(0, 1).startDeg, 0);
      expect(decanInfoFor(0, 1).endDeg, 9);
      expect(decanInfoFor(0, 2).startDeg, 10);
      expect(decanInfoFor(0, 2).endDeg, 19);
      expect(decanInfoFor(0, 3).startDeg, 20);
      expect(decanInfoFor(0, 3).endDeg, 29);
      expect(decanInfoFor(11, 3).absStartDeg, 350);
      expect(decanInfoFor(11, 3).absEndDeg, 359);

      final pushya = resolveKnowledgeArticle('kb://naks/pushya')!;
      expect(pushya['slug'], 'kb://nakshatras/pushya');
      expect(pushya['subtitle'], contains('Saturn'));
      expect(resolveKnowledgeArticle('kb://nakshatras/27')!['slug'], 'kb://nakshatras/revati');
    });

    test('hitTestChartWheelRing maps Sign, Decan, and Nakshatra rings cleanly', () {
      const wheelSize = 400.0;
      const radius = wheelSize / 2.0;
      final geom = ChartWheelGeometry.compute(
        radius,
        cuspsCount: 13,
        hasOuter: false,
        zodiacRingStyle: 'decans',
        showNakshatras: true,
      );

      Offset pointAt(double lon, double r, {bool clockwise = false}) {
        final rad = wheelLonToRad(
          lon,
          anchorLon: 0.0,
          baseScreenDeg: 180.0,
          clockwise: clockwise,
        );
        return Offset(radius + r * math.cos(rad), radius + r * math.sin(rad));
      }

      // Sign outer half (15 deg Taurus = 45 deg abs lon)
      final signR = geom.innerZodiac + (geom.outerZodiac - geom.innerZodiac) * 0.78;
      final signHit = hitTestChartWheelRing(
        localPos: pointAt(45.0, signR),
        wheelSize: wheelSize,
        cuspsCount: 13,
        hasOuter: false,
        anchorLon: 0.0,
        baseScreenDeg: 180.0,
        clockwise: false,
        zodiacRingStyle: 'decans',
        showNakshatras: true,
      );
      expect(signHit?.kind, ChartWheelRingHitKind.sign);
      expect(signHit?.signIndex, 1);

      // Decan inner half (135 deg abs = Leo Decan 2, 10-20 Leo)
      final decanR = geom.innerZodiac + (geom.outerZodiac - geom.innerZodiac) * 0.24;
      final decanHit = hitTestChartWheelRing(
        localPos: pointAt(135.0, decanR),
        wheelSize: wheelSize,
        cuspsCount: 13,
        hasOuter: false,
        anchorLon: 0.0,
        baseScreenDeg: 180.0,
        clockwise: false,
        zodiacRingStyle: 'decans',
        showNakshatras: true,
      );
      expect(decanHit?.kind, ChartWheelRingHitKind.decan);
      expect(decanHit?.signIndex, 4);
      expect(decanHit?.decan1to3, 2);

      // Nakshatra ring (sidereal: 95 deg = Pushya P1; tropical with 23.85 deg offset: 123.85 -> 100.0 = Pushya P3)
      final nakR = (geom.innerNakshatra + geom.outerNakshatra) * 0.5;
      final nakSid = hitTestChartWheelRing(
        localPos: pointAt(95.0, nakR),
        wheelSize: wheelSize,
        cuspsCount: 13,
        hasOuter: false,
        anchorLon: 0.0,
        baseScreenDeg: 180.0,
        clockwise: false,
        zodiacRingStyle: 'decans',
        showNakshatras: true,
        nakshatraOffsetDeg: 0.0,
      );
      expect(nakSid?.kind, ChartWheelRingHitKind.nakshatra);
      expect(nakSid?.nakshatraIndex, 7); // Pushya
      expect(nakSid?.pada1to4, 1);

      final nakTropCw = hitTestChartWheelRing(
        localPos: pointAt(123.85, nakR, clockwise: true),
        wheelSize: wheelSize,
        cuspsCount: 13,
        hasOuter: false,
        anchorLon: 0.0,
        baseScreenDeg: 180.0,
        clockwise: true,
        zodiacRingStyle: 'decans',
        showNakshatras: true,
        nakshatraOffsetDeg: 23.85,
      );
      expect(nakTropCw?.kind, ChartWheelRingHitKind.nakshatra);
      expect(nakTropCw?.nakshatraIndex, 7); // Pushya
      expect(nakTropCw?.pada1to4, 3);

      // Center core returns null
      expect(
        hitTestChartWheelRing(
          localPos: const Offset(radius + 8.0, radius),
          wheelSize: wheelSize,
          cuspsCount: 13,
          hasOuter: false,
          anchorLon: 0.0,
          baseScreenDeg: 180.0,
          clockwise: false,
          zodiacRingStyle: 'decans',
          showNakshatras: true,
        ),
        isNull,
      );
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'ChartViewScreen opens Sign, Decan & Nakshatra tooltips -> KB sheets across Wheel, Inspector & Vedic Squares at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          AppThemeController.instance.updateDefaultChartSettings(
            AppThemeController.instance.defaultChartSettings.copyWith(
              wheelOrientation: 'aries_left',
              wheelDirection: 'counterclockwise',
              zodiacRingStyle: 'decans',
              showNakshatrasDefault: true,
            ),
            persistToRust: false,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              onGenerateRoute: buildParabolaRoute,
              home: const ChartViewScreen(
                initialArgs: {
                  'label': 'Tooltips Verification',
                  'type': 'natal',
                  'location': 'New Delhi, India',
                  'hasLocation': true,
                  'hasHouses': true,
                  'hsys': 'W',
                  'siderealAyanamsa': 1,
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
            if (find.byKey(const Key('chart_wheel_ring_hit_area')).evaluate().isNotEmpty &&
                find.byKey(const Key('chart_style_vedic_north')).evaluate().isNotEmpty) {
              break;
            }
            if (ParabolaBridge.isAvailable) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
            }
            await tester.pump(const Duration(milliseconds: 50));
          }

          Future<void> pumpUi() async {
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 220));
            await tester.pump(const Duration(milliseconds: 220));
          }

          Future<void> verifyOpenKbFromPopover({
            Key? nextBtnKey,
          }) async {
            expect(find.byKey(const Key('astro_tooltip_popover')), findsOneWidget);
            await tester.tap(find.byKey(const Key('tooltip_open_kb_btn')));
            await pumpUi();
            expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
            if (nextBtnKey != null) {
              final nextFinder = find.byKey(nextBtnKey);
              expect(nextFinder, findsOneWidget);
              await tester.ensureVisible(nextFinder);
              await tester.tap(nextFinder);
              await pumpUi();
            }
            Navigator.of(
              tester.element(find.byKey(const Key('knowledge_article_modal'))),
            ).pop();
            await pumpUi();
          }

          // 1. Tap Sign, Decan & Nakshatra directly on the Circular Wheel rings
          final hitFinder = find.byKey(const Key('chart_wheel_ring_hit_area'));
          await tester.ensureVisible(hitFinder);
          await pumpUi();
          final box = tester.renderObject<RenderBox>(hitFinder);
          final wheelSize = box.size.width;
          final radius = wheelSize / 2.0;
          final geom = ChartWheelGeometry.compute(
            radius,
            cuspsCount: 13,
            hasOuter: false,
            zodiacRingStyle: 'decans',
            showNakshatras: true,
          );
          final topLeft = box.localToGlobal(Offset.zero);

          Offset globalAt(double lon, double r) {
            final rad = wheelLonToRad(
              lon,
              anchorLon: 0.0,
              baseScreenDeg: 180.0,
              clockwise: false,
            );
            return topLeft +
                Offset(radius + r * math.cos(rad), radius + r * math.sin(rad));
          }

          // Sign (Taurus at 45 deg, outer half)
          await tester.tapAt(
            globalAt(
              45.0,
              geom.innerZodiac + (geom.outerZodiac - geom.innerZodiac) * 0.78,
            ),
          );
          await pumpUi();
          expect(find.textContaining('Taurus'), findsWidgets);
          await verifyOpenKbFromPopover(nextBtnKey: const Key('kb_sign_next_btn'));

          // Decan (Taurus Decan II at 45 deg, inner half)
          await tester.tapAt(
            globalAt(
              45.0,
              geom.innerZodiac + (geom.outerZodiac - geom.innerZodiac) * 0.24,
            ),
          );
          await pumpUi();
          expect(find.textContaining('Decan II'), findsWidgets);
          await verifyOpenKbFromPopover(nextBtnKey: const Key('kb_decan_next_btn'));

          // Nakshatra (Pushya at 95 deg)
          await tester.tapAt(
            globalAt(
              95.0,
              (geom.innerNakshatra + geom.outerNakshatra) * 0.5,
            ),
          );
          await pumpUi();
          expect(find.textContaining('Pushya'), findsWidgets);
          await verifyOpenKbFromPopover(nextBtnKey: const Key('kb_nak_next_btn'));
          expect(tester.takeException(), isNull);

          // 2. Tap a Planet Glyph to open _PlanetInspectorCard & test its Sign / Decan / Nakshatra pills
          final planetGlyph0 = find.byKey(const Key('chart_planet_glyph_0'));
          if (planetGlyph0.evaluate().isNotEmpty) {
            await tester.ensureVisible(planetGlyph0);
            await tester.tap(planetGlyph0);
            await pumpUi();

            for (final pillKey in const [
              Key('inspector_sign_tooltip_pill'),
              Key('inspector_decan_tooltip_pill'),
              Key('inspector_nakshatra_tooltip_pill'),
              Key('inspector_house_tooltip_pill'),
            ]) {
              final f = find.byKey(pillKey);
              expect(f, findsOneWidget);
              await tester.ensureVisible(f);
              await tester.tap(f);
              await pumpUi();
              await verifyOpenKbFromPopover();
            }
          }
          expect(tester.takeException(), isNull);

          // 3. Switch to North Indian Square & tap Sign + Nakshatra hit targets
          final northBtn = find.byKey(const Key('chart_style_vedic_north'));
          await tester.ensureVisible(northBtn);
          await tester.tap(northBtn);
          await pumpUi();
          expect(find.byKey(const Key('vedic_north_chart')), findsOneWidget);

          final northSign1 = find.byKey(const Key('vedic_north_sign_hit_1'));
          await tester.ensureVisible(northSign1);
          await tester.tap(northSign1);
          await pumpUi();
          await verifyOpenKbFromPopover();

          final northNakHit = find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('vedic_north_nak_hit_2_'),
          ).first;
          await tester.ensureVisible(northNakHit);
          await tester.tap(northNakHit);
          await pumpUi();
          await verifyOpenKbFromPopover();
          expect(tester.takeException(), isNull);

          // 4. Switch to South Indian 4x4 & tap Sign + Nakshatra hit targets
          final southBtn = find.byKey(const Key('chart_style_vedic_south'));
          await tester.ensureVisible(southBtn);
          await tester.tap(southBtn);
          await pumpUi();
          expect(find.byKey(const Key('vedic_south_chart')), findsOneWidget);

          final southSign0 = find.byKey(const Key('vedic_south_sign_hit_0'));
          await tester.ensureVisible(southSign0);
          await tester.tap(southSign0);
          await pumpUi();
          await verifyOpenKbFromPopover();

          final southNakHit = find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('vedic_south_nak_hit_0_'),
          ).first;
          await tester.ensureVisible(southNakHit);
          await tester.tap(southNakHit);
          await pumpUi();
          await verifyOpenKbFromPopover();
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'KnowledgebaseScreen browses Zodiac Signs (12), Decans / Faces (36) & Nakshatras (27) cleanly at 360x800',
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
            home: const KnowledgebaseScreen(),
          ),
        );
        await tester.pumpAndSettle();

        for (final entry in const [
          ('Zodiac Signs (12)', 'Aries'),
          ('Decans / Faces (36)', 'Aries Decan I'),
          ('Nakshatras (27)', 'Ashwini'),
        ]) {
          final catChip = find.text(entry.$1);
          await tester.ensureVisible(catChip);
          await tester.tap(catChip);
          await tester.pumpAndSettle();

          final item = find.textContaining(entry.$2).first;
          await tester.ensureVisible(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          Navigator.of(
            tester.element(find.byKey(const Key('knowledge_article_modal'))),
          ).pop();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        // Direct smoke check that Nakshatra catalog is strictly 27
        expect(kNakshatraCatalog.length, 27);
      },
    );

    test('resolveKnowledgeCatalog exposes 12 Houses / Bhavas + aliases & 5 tradition lenses',
        () {
      final houses = resolveKnowledgeCatalog(category: 'houses');
      expect(houses.length, 12);
      expect(houses.first['slug'], 'kb://houses/1');
      expect(houses.last['slug'], 'kb://houses/12');

      for (var n = 1; n <= 12; n++) {
        final art = resolveKnowledgeArticle('kb://houses/$n')!;
        expect(art['slug'], 'kb://houses/$n');
        expect(art['category'], 'houses');
        final traditions = (art['traditions'] as List).cast<String>();
        expect(
          traditions,
          containsAll(['astronomy', 'hellenistic', 'medieval', 'vedic', 'modern']),
        );
        final factoids = (art['factoids'] as List).cast<Map>();
        expect(factoids.length, 5);
      }

      expect(parseHouseSlugIndex('kb://houses/1'), 0);
      expect(parseHouseSlugIndex('kb://bhavas/tanu'), 0);
      expect(parseHouseSlugIndex('kb://house/karma'), 9);
      expect(parseHouseSlugIndex('kb://houses/horoskopos'), 0);
      expect(parseHouseSlugIndex('parabola://v1/knowledge/houses/12th'), 11);

      expect(resolveKnowledgeArticle('kb://houses/1')!['slug'], 'kb://houses/1');
      expect(resolveKnowledgeArticle('kb://bhavas/tanu')!['slug'], 'kb://houses/1');
      expect(resolveKnowledgeArticle('kb://house/karma')!['slug'], 'kb://houses/10');
      expect(
        resolveKnowledgeArticle('kb://houses/horoskopos')!['slug'],
        'kb://houses/1',
      );
      expect(
        resolveKnowledgeArticle('parabola://v1/knowledge/houses/12th')!['slug'],
        'kb://houses/12',
      );
      expect(
        resolveKnowledgeArticle('kb://nakshatras/dhanishtha')!['slug'],
        'kb://nakshatras/dhanishta',
      );
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'KnowledgebaseScreen browses Houses / Bhavas (12) and steps opposite/next without overflow at ${size.width.toInt()}x${size.height.toInt()}',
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

          final catChip = find.text('Houses / Bhavas (12)');
          await tester.ensureVisible(catChip);
          await tester.tap(catChip);
          await tester.pumpAndSettle();

          final firstHouseTile =
              find.byKey(const Key('kb_article_tile_kb://houses/1'));
          expect(firstHouseTile, findsOneWidget);
          await tester.ensureVisible(firstHouseTile);
          await tester.tap(firstHouseTile);
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
          expect(find.textContaining('Tanu Bhāva'), findsWidgets);

          final modalScrollable = find.descendant(
            of: find.byKey(const Key('knowledge_article_modal')),
            matching: find.byType(Scrollable),
          ).first;

          final oppBtn = find.byKey(const Key('kb_house_opposite_btn'));
          await tester.scrollUntilVisible(
            oppBtn,
            150,
            scrollable: modalScrollable,
          );
          expect(oppBtn, findsOneWidget);
          await Scrollable.ensureVisible(tester.element(oppBtn), alignment: 0.5);
          await tester.pumpAndSettle();
          await tester.tap(oppBtn);
          await tester.pumpAndSettle();
          expect(find.textContaining('Kalatra'), findsWidgets);

          final nextBtn = find.byKey(const Key('kb_house_next_btn'));
          await tester.scrollUntilVisible(
            nextBtn,
            150,
            scrollable: modalScrollable,
          );
          expect(nextBtn, findsOneWidget);
          await Scrollable.ensureVisible(tester.element(nextBtn), alignment: 0.5);
          await tester.pumpAndSettle();
          await tester.tap(nextBtn);
          await tester.pumpAndSettle();
          expect(find.textContaining('Randhra'), findsWidgets);

          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
