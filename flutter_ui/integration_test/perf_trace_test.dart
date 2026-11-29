// One traced chart wind with per-widget build events, for finding hot widgets:
//   flutter drive --profile -d linux --driver=test_driver/perf_driver.dart \
//     --target=integration_test/perf_trace_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/main.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('traced wind', (t) async {
    await t.pumpWidget(const ParabolaApp());
    for (var i = 0; i < 180; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    final list = find.byType(Scrollable).first;
    await t.fling(list, const Offset(0, -900), 2500);
    for (var i = 0; i < 45; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.fling(list, const Offset(0, 900), 2500);
    for (var i = 0; i < 45; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.tap(find.text('LIVE SKY CHART').first);
    for (var i = 0; i < 180; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    final glyph = find.byKey(const Key('chart_planet_glyph_3'));
    debugProfileBuildsEnabled = true;
    debugProfilePaintsEnabled = true;
    await binding.traceAction(() async {
      final g = await t.startGesture(t.getCenter(glyph));
      for (var k = 0; k < 120; k++) {
        await g.moveBy(Offset(k < 60 ? 3 : -3, k.isEven ? 2 : -2));
        await t.pump(const Duration(milliseconds: 8));
      }
      await g.up();
    }, reportKey: 'wind_trace');
    debugProfileBuildsEnabled = false;
    debugProfilePaintsEnabled = false;
  });
}
