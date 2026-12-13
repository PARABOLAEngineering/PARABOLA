import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/appearance_settings_screen.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  group('Apple Default Theme, Colorblind & Custom Themes, and Screen-Reader Astrology', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
    });

    testWidgets(
      'Defaults to Cupertino Midnight, switches to Daylight/Colorblind (with dash geometry), and creates a Custom Theme cleanly at 360x800 and 1280x800',
      (WidgetTester tester) async {
        expect(AppThemeController.instance.activeTheme.id, 'cupertino_dark');
        expect(AppTheme.isDark, isTrue);
        expect(AppTheme.background, const Color(0xFF0B0C0F));
        expect(AppTheme.useAspectDashPatterns, isFalse);

        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(const ParabolaApp());
        await tester.pump(const Duration(milliseconds: 250));

        // Dashboard renders cleanly with Appearance button & pill at 360x800
        expect(find.text('PARABOLA CASES'), findsOneWidget);
        final appBtn = find.byKey(const Key('dashboard_appearance_btn'));
        expect(appBtn, findsOneWidget);
        expect(find.byKey(const Key('dashboard_appearance_pill_btn')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(appBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('appearance_settings_screen')), findsOneWidget);
        expect(find.text('Cupertino Midnight'), findsWidgets);
        expect(find.text('DEFAULT'), findsOneWidget);

        // Switch to Apple Cupertino Daylight light theme
        final lightCard = find.byKey(const Key('theme_card_cupertino_light'));
        await tester.scrollUntilVisible(
          lightCard,
          200.0,
          scrollable: find.descendant(
            of: find.byKey(const Key('appearance_themes_list')),
            matching: find.byType(Scrollable),
          ).first,
        );
        await tester.ensureVisible(lightCard);
        await tester.pumpAndSettle();
        await tester.tap(lightCard);
        await tester.pumpAndSettle();
        expect(AppTheme.palette.id, 'cupertino_light');
        expect(AppTheme.isDark, isFalse);

        // Switch to Okabe-Ito Colorblind Safe theme -> enables aspect dash geometry
        final cbCard = find.byKey(const Key('theme_card_colorblind_okabe_ito'));
        await tester.scrollUntilVisible(
          cbCard,
          200.0,
          scrollable: find.descendant(
            of: find.byKey(const Key('appearance_themes_list')),
            matching: find.byType(Scrollable),
          ).first,
        );
        await tester.ensureVisible(cbCard);
        await tester.pumpAndSettle();
        await tester.tap(cbCard);
        await tester.pumpAndSettle();
        expect(AppTheme.palette.id, 'colorblind_okabe_ito');
        expect(AppTheme.palette.isColorblindSafe, isTrue);
        expect(AppTheme.useAspectDashPatterns, isTrue);

        // Navigate to Custom Theme tab & save a custom user theme
        await tester.tap(find.text('Custom Theme'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('custom_theme_name_field')),
          'Nordic Dusk',
        );
        await tester.enterText(
          find.byKey(const Key('custom_theme_id_field')),
          'nordic_dusk',
        );
        final saveBtn = find.byKey(const Key('save_custom_theme_btn'));
        await tester.scrollUntilVisible(
          saveBtn,
          200.0,
          scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(AppTheme.palette.id, 'nordic_dusk');
        expect(AppTheme.palette.name, 'Nordic Dusk');

        // Verify wide 1280x800 layout on Themes tab
        tester.view.physicalSize = const Size(1280, 800);
        await tester.tap(find.text('Themes'));
        await tester.pumpAndSettle();
        final nordicCard = find.byKey(const Key('theme_card_nordic_dusk'));
        await tester.scrollUntilVisible(
          nordicCard,
          200.0,
          scrollable: find.descendant(
            of: find.byKey(const Key('appearance_themes_list')),
            matching: find.byType(Scrollable),
          ).first,
        );
        await tester.ensureVisible(nordicCard);
        await tester.pumpAndSettle();
        expect(nordicCard, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Screen reader semantics expose natural spoken placements & clock-face orientation without raw glyphs, and opens Chart Briefing Sheet',
      (WidgetTester tester) async {
        final semHandle = tester.ensureSemantics();
        try {
          tester.view.physicalSize = const Size(800, 900);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          // 1. Test Appearance Screen Reader controls & announcement log
          await tester.pumpWidget(
            ListenableBuilder(
              key: const ValueKey('a11y_settings_app'),
              listenable: AppThemeController.instance,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.themeData,
                home: const AppearanceAndAccessibilityScreen(initialTab: 2),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.byKey(const Key('a11y_screen_reader_switch')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('a11y_screen_reader_switch')));
          await tester.pumpAndSettle();
          expect(AppThemeController.instance.accessibility.screenReaderOptimized,
              isTrue);

          final testAnnounceBtn =
              find.byKey(const Key('a11y_test_announcement_btn'));
          await tester.scrollUntilVisible(
            testAnnounceBtn,
            200.0,
            scrollable: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          );
          await tester.ensureVisible(testAnnounceBtn);
          await tester.pumpAndSettle();
          await tester.tap(testAnnounceBtn);
          await tester.pumpAndSettle();
          expect(
            AppThemeController.instance.recentAnnouncements
                .any((m) => m.contains('12 o\'clock on the wheel')),
            isTrue,
          );

          // 2. Test ChartViewScreen semantics + Spoken Chart Briefing Sheet (with FFI if present)
          await tester.pumpWidget(
            ListenableBuilder(
              key: const ValueKey('a11y_chart_app'),
              listenable: AppThemeController.instance,
              builder: (context, _) => MaterialApp(
                key: const ValueKey('a11y_chart_material_app'),
                theme: AppTheme.themeData,
                initialRoute: '/chart_view',
                onGenerateRoute: (settings) {
                  return MaterialPageRoute(
                    settings: const RouteSettings(
                      name: '/chart_view',
                      arguments: {
                        'label': 'J2000 Screen Reader Chart',
                        'location': 'Greenwich, UK',
                        'chartData': {
                          'jdUt': 2451545.0,
                          'lat': 51.4779,
                          'lon': -0.0015,
                        },
                      },
                    ),
                    builder: (_) => const ChartViewScreen(),
                  );
                },
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          if (ParabolaBridge.isAvailable) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 200)));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
          }

          if (ParabolaBridge.isAvailable) {
            // Verify spoken semantics for Sun contain spoken words & clock-face orientation, no raw glyphs
            final sunSem =
                find.bySemanticsLabel(RegExp(r'Sun.*o.clock on the wheel'));
            expect(sunSem, findsWidgets);
            final firstSunNode = tester.getSemantics(sunSem.first);
            expect(firstSunNode.label, contains('degrees'));
            expect(firstSunNode.label, isNot(contains('☉')));
            expect(firstSunNode.label, isNot(contains('°')));
          }

          final briefingBtn = find.byKey(const Key('chart_a11y_briefing_btn'));
          expect(briefingBtn, findsOneWidget);
          await tester.tap(briefingBtn);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));

          expect(find.text('SPOKEN CHART BRIEFING'), findsOneWidget);
          expect(find.text('12-Hour Clock-Face Wheel Tour'), findsOneWidget);

          final announceSummaryBtn =
              find.byKey(const Key('a11y_announce_summary_btn'));
          await tester.ensureVisible(announceSummaryBtn);
          await tester.pump();
          await tester.tap(announceSummaryBtn);
          await tester.pump();
          expect(
            AppThemeController.instance.recentAnnouncements.last,
            contains('J2000 Screen Reader Chart'),
          );
          expect(tester.takeException(), isNull);
        } finally {
          semHandle.dispose();
        }
      },
    );
  });
}
