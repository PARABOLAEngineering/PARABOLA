import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/time_scrubber_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  group('Personal Timeline Peak Activity Lenses', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
    });

    for (final viewport in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets(
        'Personal ChartViewScreen shows toggleable activity lenses, updates jump chips & preview pill cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()}',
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
                      'jdUt': 2449884.0,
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

          // Natal charts default to transits OFF; toggling Transits ON reveals the activity lens timeline
          expect(
            find.byKey(const Key('timeline_activity_lens_bar')),
            findsNothing,
          );
          final transitsToggle =
              find.byKey(const Key('chart_transits_toggle_btn'));
          expect(transitsToggle, findsOneWidget);
          await tester.ensureVisible(transitsToggle);
          await tester.tap(transitsToggle);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));

          expect(
            find.byKey(const Key('timeline_activity_lens_bar')),
            findsOneWidget,
          );
          for (final chipKey in const [
            'timeline_lens_chip_all',
            'timeline_lens_chip_transits',
            'timeline_lens_chip_zr_spirit',
            'timeline_lens_chip_zr_fortune',
            'timeline_lens_chip_progressions',
            'timeline_lens_chip_solar_arc',
            'timeline_lens_chip_profections',
          ]) {
            expect(find.byKey(Key(chipKey)), findsOneWidget);
          }

          // Toggle ZR Spirit ON and Transits OFF
          final zrChip = find.byKey(const Key('timeline_lens_chip_zr_spirit'));
          await tester.ensureVisible(zrChip);
          await tester.pump();
          await tester.tap(zrChip);
          await tester.pump();

          final transitsChip =
              find.byKey(const Key('timeline_lens_chip_transits'));
          await tester.ensureVisible(transitsChip);
          await tester.pump();
          await tester.tap(transitsChip);
          await tester.pump();

          expect(
            AppThemeController.instance.timelineActivityLenses,
            contains('zr_spirit'),
          );
          expect(
            AppThemeController.instance.timelineActivityLenses,
            isNot(contains('transits')),
          );
          expect(find.textContaining('ZR Spirit'), findsWidgets);

          // Toggle Progressions ON and then tap All
          final progChip =
              find.byKey(const Key('timeline_lens_chip_progressions'));
          await tester.ensureVisible(progChip);
          await tester.pump();
          await tester.tap(progChip);
          await tester.pump();

          expect(
            AppThemeController.instance.timelineActivityLenses,
            contains('progressions'),
          );

          final allChip = find.byKey(const Key('timeline_lens_chip_all'));
          await tester.ensureVisible(allChip);
          await tester.pump();
          await tester.tap(allChip);
          await tester.pump();

          expect(AppThemeController.instance.allTimelineLensesActive, isTrue);

          // Scrub interactively and assert live preview pill displays lens readouts
          final track = find.byKey(const Key('timeline_scrubber_track'));
          await tester.ensureVisible(track);
          await tester.pump();
          final gesture = await tester.startGesture(tester.getCenter(track));
          await gesture.moveBy(const Offset(55, 0));
          await tester.pump(const Duration(milliseconds: 80));

          final pill = find.byKey(const Key('timeline_scrub_preview_pill'));
          expect(pill, findsOneWidget);
          expect(
            find.descendant(
              of: pill,
              matching: find.textContaining('ZR Spirit'),
            ),
            findsOneWidget,
          );

          await gesture.up();
          await tester.pump(const Duration(milliseconds: 80));
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'Mundane TimeScrubberScreen keeps timeline clean without personal activity lens bar',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const TimeScrubberScreen(
              initialArgs: {
                'title': 'Mundane Sky',
                'hasLocation': false,
                'activityMode': 'mundane',
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(
          find.byKey(const Key('chart_timeline_scrubber_bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('timeline_activity_lens_bar')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
