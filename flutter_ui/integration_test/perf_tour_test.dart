// Frame-timing tour for jank hunting. Run (profile mode, real engine):
//   flutter drive --profile -d linux --driver=test_driver/perf_driver.dart \
//     --target=integration_test/perf_tour_test.dart
// Results land in build/perf_tour.json (build/raster percentiles per theme).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/theme.dart';
import 'package:integration_test/integration_test.dart';

const themes = [
  'cupertino_dark',
  'liquid_glass',
  'frosted_glass',
  'kawaii_blossom',
  'high_contrast_aaa',
];

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 16; i++) {
    await t.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('perf tour', (t) async {
    await t.pumpWidget(const ParabolaApp());
    await settle(t, 3000);
    for (final theme in themes) {
      AppThemeController.instance.setActiveTheme(theme, persistToRust: false);
      await settle(t);

      final list = find.byType(Scrollable).first;
      await binding.watchPerformance(() async {
        for (var i = 0; i < 3; i++) {
          await t.fling(list, const Offset(0, -900), 2500);
          await settle(t, 700);
          await t.fling(list, const Offset(0, 900), 2500);
          await settle(t, 700);
        }
      }, reportKey: '$theme/dashboard_scroll');

      final search = find.byKey(const Key('dashboard_universal_search_btn'));
      if (search.evaluate().isNotEmpty) {
        await binding.watchPerformance(() async {
          for (var i = 0; i < 2; i++) {
            await t.tap(search);
            await settle(t, 900);
            await t.tapAt(const Offset(8, 8));
            await settle(t, 900);
          }
        }, reportKey: '$theme/search_sheet');
      }

      final live = find.text('LIVE SKY CHART');
      if (live.evaluate().isNotEmpty) {
        await t.tap(live.first);
        await settle(t, 3000);
        final glyph = find.byKey(const Key('chart_planet_glyph_3'));
        if (glyph.evaluate().isNotEmpty) {
          await binding.watchPerformance(() async {
            final c = t.getCenter(glyph);
            final g = await t.startGesture(c);
            for (var k = 0; k < 120; k++) {
              await g.moveBy(Offset(k < 60 ? 3 : -3, k.isEven ? 2 : -2));
              await t.pump(const Duration(milliseconds: 8));
            }
            await g.up();
            await settle(t, 800);
          }, reportKey: '$theme/chart_wind');
        }
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        nav.pop();
        await settle(t, 1500);
      }
    }
  });
}
