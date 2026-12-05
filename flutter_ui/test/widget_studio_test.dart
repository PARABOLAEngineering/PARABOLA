import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/widget_studio_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/astro_widget_card.dart';

void main() {
  setUp(() {
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  tearDown(() {
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  for (final size in [const Size(360, 800), const Size(1280, 800)]) {
    testWidgets(
      'WidgetStudioScreen renders presets, custom modular slots, PowerGlove & pin/share cleanly at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String? pinnedSize;
        var syncCalls = 0;
        ParabolaPlatformService.instance.widgetCapabilitiesOverrideForTest = () async =>
            const WidgetPlatformCapabilities(
              supported: true,
              canPinWidgets: true,
              platformKind: 'android',
              setupSummary: 'Test Android Widget Host',
            );
        ParabolaPlatformService.instance.syncWidgetTimelineOverrideForTest =
            (payload) async {
          syncCalls += 1;
          return payload.isNotEmpty;
        };
        ParabolaPlatformService.instance.requestPinAndroidWidgetOverrideForTest = ({
          required String sizeFamily,
          required String widgetId,
        }) async {
          pinnedSize = sizeFamily;
          return true;
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: const WidgetStudioScreen(),
          ),
        );
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }

        // Tab 1: Presets & filter chips + lock/home screen preview sizes
        expect(find.byType(AstroWidgetCard), findsWidgets);
        await tester.tap(find.byKey(const Key('widget_filter_vedic')));
        await tester.pump();
        final lockCirc =
            find.byKey(const Key('widget_size_preview_lock_circular'));
        await tester.ensureVisible(lockCirc);
        await tester.tap(lockCirc);
        await tester.pump();
        final medChip = find.byKey(const Key('widget_size_preview_medium'));
        await tester.ensureVisible(medChip);
        await tester.tap(medChip);
        await tester.pump();

        // Trigger OS Sync button and dismiss SnackBar cleanly
        await tester.tap(find.byKey(const Key('widget_studio_sync_all_btn')));
        await tester.pump();
        expect(syncCalls, greaterThanOrEqualTo(1));
        ScaffoldMessenger.of(
          tester.element(find.byKey(const Key('widget_studio_sync_all_btn'))),
        ).removeCurrentSnackBar();
        await tester.pumpAndSettle();

        // Tab 3: Custom Builder (No-Code Modular Slots & Custom PowerGlove)
        final customTab = find.text('Custom Builder');
        await tester.ensureVisible(customTab);
        await tester.tap(customTab);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('custom_mode_slots_chip')), findsOneWidget);
        expect(find.byKey(const Key('custom_mode_script_chip')), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('slot_chip_rahu_kaal')));
        await tester.tap(find.byKey(const Key('slot_chip_rahu_kaal')));
        await tester.pump();
        final saveBtn = find.byKey(const Key('custom_save_widget_btn'));
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(tester.element(customTab)).removeCurrentSnackBar();
        await tester.pumpAndSettle();

        // Tab 2: Verify custom widget persisted into My Widgets
        final myTab = find.text('My Widgets');
        await tester.ensureVisible(myTab);
        await tester.tap(myTab);
        await tester.pumpAndSettle();
        expect(find.text('My Astro Observatory'), findsWidgets);

        // Return to Custom Builder & switch to PowerGlove mode
        await tester.ensureVisible(customTab);
        await tester.tap(customTab);
        await tester.pumpAndSettle();

        // Switch to PowerGlove mode & evaluate
        final scriptChip = find.byKey(const Key('custom_mode_script_chip'));
        await tester.ensureVisible(scriptChip);
        await tester.tap(scriptChip);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('custom_eval_script_btn')));
        await tester.tap(find.byKey(const Key('custom_eval_script_btn')));
        await tester.pump();

        // Tab 4: Share & Install (PNG Card + Android Pin)
        final shareTab = find.text('Share & Install');
        await tester.ensureVisible(shareTab);
        await tester.tap(shareTab);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('share_render_png_btn')));
        await tester.tap(find.byKey(const Key('share_render_png_btn')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('android_pin_medium')));
        await tester.tap(find.byKey(const Key('android_pin_medium')));
        await tester.pump();
        expect(pinnedSize, 'medium');

        expect(tester.takeException(), isNull);
      },
    );
  }
}
