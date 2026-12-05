import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(() => AppThemeController.instance.resetForTest());
  tearDown(() => AppThemeController.instance.resetForTest());

  testWidgets(
    'Chart header keeps date, time and place together; notes and beta are reachable',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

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

      expect(find.byKey(const Key('chart_moment_header')), findsOneWidget);
      final dateText = tester.widget<Text>(
        find.byKey(const Key('chart_moment_date')),
      );
      expect(dateText.data, contains('1995'));
      expect(
        tester
            .widget<Text>(find.byKey(const Key('chart_moment_time')))
            .data,
        isNotEmpty,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('chart_moment_location')))
            .data,
        'London, UK',
      );

      // Technical detail stays folded away until asked for.
      final detailsBtn = find.byKey(const Key('chart_moment_details_btn'));
      await tester.ensureVisible(detailsBtn);
      await tester.pump();
      await tester.tap(detailsBtn);
      await tester.pump();
      expect(find.textContaining('JD '), findsOneWidget);

      // Wheel notes can be switched off from the chart surface.
      final notesChip = find.byKey(const Key('chart_tooltips_toggle_btn'));
      await tester.ensureVisible(notesChip);
      await tester.pump();
      await tester.tap(notesChip);
      await tester.pump();
      expect(
        AppThemeController.instance.accessibility.chartHoverTooltips,
        isFalse,
      );

      // The beta pill is a real button, not a hover-only tooltip.
      final beta = find.byKey(const Key('beta_notice_badge'));
      await tester.ensureVisible(beta);
      await tester.pump();
      await tester.tap(beta);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('beta_info_sheet')), findsOneWidget);
      expect(find.byKey(const Key('beta_share_idea_btn')), findsOneWidget);
      expect(find.byKey(const Key('beta_report_problem_btn')), findsOneWidget);

      // Closing the sheet leaves the pill; its own close button hides it.
      await tester.tap(find.byKey(const Key('beta_dismiss_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('beta_info_sheet')), findsNothing);

      await tester.tap(find.byKey(const Key('beta_notice_dismiss_btn')));
      await tester.pump();
      expect(find.byKey(const Key('beta_notice_badge')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Turning wheel notes off suppresses the hover tooltip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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

    final ring = find.byKey(const Key('chart_wheel_ring_hit_area'));
    expect(ring, findsOneWidget);
    final rect = tester.getRect(ring);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rect.center);
    await tester.pump();

    // Walk a couple of radii: the zodiac band sits near the rim, and its
    // exact width depends on the wheel geometry.
    var hovered = false;
    for (final fraction in [0.42, 0.45, 0.39, 0.47]) {
      final point = Offset(
        rect.center.dx + rect.width * fraction,
        rect.center.dy,
      );
      await mouse.moveTo(point);
      await tester.pump();
      if (find.byKey(const Key('wheel_ring_hover_tooltip')).evaluate().isNotEmpty) {
        hovered = true;
        break;
      }
    }
    expect(hovered, isTrue);

    // Switch the notes off from the chart surface, then hover again.
    final notesChip = find.byKey(const Key('chart_tooltips_toggle_btn'));
    await tester.ensureVisible(notesChip);
    await tester.pump();
    await tester.tap(notesChip);
    await tester.pump();
    expect(
      AppThemeController.instance.accessibility.chartHoverTooltips,
      isFalse,
    );

    final movedRect = tester.getRect(ring);
    final movedHit = Offset(
      movedRect.center.dx + movedRect.width * 0.40,
      movedRect.center.dy,
    );
    await mouse.moveTo(movedRect.center);
    await tester.pump();
    await mouse.moveTo(movedHit);
    await tester.pump();
    expect(find.byKey(const Key('wheel_ring_hover_tooltip')), findsNothing);
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  });
}
