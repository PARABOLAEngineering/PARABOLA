import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/time_scrubber_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/timeline/chart_timeline_scrubber.dart';
import 'package:flutter_ui/timeline/timeline_controller.dart';
import 'package:flutter_ui/timeline/timeline_models.dart';

void main() {
  group('YouTube-style Chart Timeline Scrubber & Time-Span Engine', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
    });

    testWidgets(
      '1. Dashboard pill navigates to TimeScrubberScreen cleanly at 360x800 phone and 1280x800 desktop without overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(const ParabolaApp());
        await tester.pump(const Duration(milliseconds: 250));

        final pill = find.byKey(const Key('dashboard_timeline_pill_btn'));
        await tester.ensureVisible(pill);
        await tester.pump(const Duration(milliseconds: 100));
        expect(pill, findsOneWidget);

        await tester.tap(pill);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('time_scrubber_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('chart_timeline_scrubber_bar')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Resize dynamically to desktop wide 1280x800 -> dual-column wheel + telemetry
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();

        expect(find.text('BODIES'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Horizontal YouTube drag scrubbing, General Sky vs Location toggle, and Custom Span (500 BCE .. 2026-01-01)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: TimeScrubberScreen(
              initialArgs: {
                'jdUt': 2461041.5, // 2026-01-01 00:00 UTC
                'hasLocation': false,
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('HOUSELESS SKY'), findsOneWidget);

        // Drag across YouTube track and assert preview pill appears mid-drag
        final trackFinder = find.byKey(const Key('timeline_scrubber_track'));
        expect(trackFinder, findsOneWidget);
        final trackBox = tester.getRect(trackFinder);
        final gesture = await tester.startGesture(
          Offset(trackBox.left + trackBox.width * 0.20, trackBox.center.dy),
        );
        await gesture.moveBy(Offset(trackBox.width * 0.25, 0));
        await tester.pump();
        expect(
          find.byKey(const Key('timeline_scrub_preview_pill')),
          findsOneWidget,
        );
        await gesture.moveBy(Offset(trackBox.width * 0.35, 0));
        await tester.pump();
        expect(
          find.byKey(const Key('timeline_scrub_preview_pill')),
          findsOneWidget,
        );
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Toggle from General Sky (houseless) -> Location Chart (houses & ASC/MC)
        await tester.tap(find.byKey(const Key('timeline_mode_location_chip')));
        await tester.pumpAndSettle();
        expect(find.text('LOCATED DIAL'), findsOneWidget);
        expect(find.textContaining('ASC '), findsWidgets);

        // Toggle back to General Sky
        await tester.tap(find.byKey(const Key('timeline_mode_general_chip')));
        await tester.pumpAndSettle();
        expect(find.text('HOUSELESS SKY'), findsOneWidget);

        // Open Custom Span dialog and apply 500 BCE .. 2026-01-01
        await tester.tap(find.byKey(const Key('timeline_custom_span_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('timeline_custom_span_dialog')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('timeline_custom_start_field')),
          '500 BCE',
        );
        await tester.enterText(
          find.byKey(const Key('timeline_custom_end_field')),
          '2026-01-01',
        );
        await tester.tap(find.byKey(const Key('timeline_custom_apply_btn')));
        await tester.pumpAndSettle();

        expect(find.textContaining('BCE'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Zoom stack, chapters, Auto presets, and standalone ChartTimelineScrubberBar reusability',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: TimeScrubberScreen(
              initialArgs: {
                'jdUt': 2461041.5,
                'hasLocation': false,
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger Auto preset sheet -> Lunation Window (mundane sky: zero personal transit jump buttons)
        await tester.tap(find.byKey(const Key('timeline_auto_preset_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('timeline_auto_preset_sheet')), findsOneWidget);

        await tester.tap(find.byKey(const Key('timeline_auto_lunation_window')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('timeline_chapter_chip_0')), findsNothing);

        // Next/step button, zoom in, then zoom back out still work cleanly
        await tester.tap(find.byKey(const Key('timeline_next_chapter_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('timeline_zoom_in_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('timeline_zoom_out_btn')));
        await tester.pumpAndSettle();

        // Trigger personal Saturn Return preset -> personal transit jump buttons appear cleanly
        await tester.tap(find.byKey(const Key('timeline_auto_preset_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('timeline_auto_saturn_return')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('timeline_chapter_chip_0')), findsOneWidget);
        await tester.tap(find.byKey(const Key('timeline_chapter_chip_0')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Standalone reusable ChartTimelineScrubberBar decoupled from TimeScrubberScreen
        double? callbackJd;
        final standaloneCtrl = TimelineController(
          initialSpec: const TimelineSpecModel(
            title: 'Reusable Embedded Timeline',
            jdStartUt: 2460676.5, // 2025-01-01
            jdEndUt: 2461041.5, // 2026-01-01
            hasLocation: false,
          ),
          initialJd: 2460676.5,
          onJdChanged: (jd) => callbackJd = jd,
        );
        standaloneCtrl.loadSpec(standaloneCtrl.spec, initialJd: 2460676.5);
        addTearDown(standaloneCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  const Expanded(child: SizedBox()),
                  ChartTimelineScrubberBar(controller: standaloneCtrl),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final trackFinder = find.byKey(const Key('timeline_scrubber_track'));
        await tester.drag(trackFinder, const Offset(240, 0));
        await tester.pumpAndSettle();

        expect(callbackJd, isNotNull);
        expect(callbackJd!, greaterThan(2460676.5));
        expect(standaloneCtrl.currentJd, closeTo(callbackJd!, 1e-6));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. ChartViewScreen -> TIMELINE SCRUB winds chart and applies JD back cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            routes: {
              '/timeline': (_) => const TimeScrubberScreen(),
            },
            home: const ChartViewScreen(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        // The scrubber lives in the Computation Hub since the UI craft pass.
        final hubBtn = find.byKey(const Key('chart_computation_hub_btn'));
        await tester.ensureVisible(hubBtn);
        await tester.pump(const Duration(milliseconds: 100));
        expect(hubBtn, findsOneWidget);
        await tester.tap(hubBtn);
        // The chart's native-loading spinner keeps a frame callback alive on
        // a source-only checkout, so `pumpAndSettle` would never settle.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final scrubBtn = find.text('Timeline Scrubber');
        expect(scrubBtn, findsOneWidget);
        await tester.tap(scrubBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.byKey(const Key('time_scrubber_screen')), findsOneWidget);
        final applyBtn = find.byKey(const Key('timeline_apply_to_chart_btn'));
        expect(applyBtn, findsOneWidget);

        // Select 10Y preset, scrub to right half, and apply back to ChartViewScreen
        await tester.tap(find.byKey(const Key('timeline_span_10y')));
        await tester.pumpAndSettle();

        await tester.drag(
          find.byKey(const Key('timeline_scrubber_track')),
          const Offset(180, 0),
        );
        await tester.pumpAndSettle();

        await tester.tap(applyBtn);
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(ChartViewScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
