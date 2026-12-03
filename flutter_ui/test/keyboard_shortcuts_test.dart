import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/screens/keyboard_shortcuts_screen.dart';
import 'package:flutter_ui/services/keymap.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    KeymapController.instance.resetAll();
  });

  test('bindings parse, describe and refuse nonsense', () {
    final b = KeyBinding.parse('ctrl+shift+arrowright')!;
    expect([b.ctrl, b.shift, b.alt, b.meta], [true, true, false, false]);
    expect(b.key, LogicalKeyboardKey.arrowRight);
    expect(KeyBinding.parse('?')!.character, '?');
    expect(KeyBinding.parse('hyper+x'), isNull);
    expect(KeyBinding.parse(''), isNull);
    expect(KeyBinding.describe('ctrl+shift+s'), 'Ctrl+Shift+S');
  });

  test('defaults have no clashes within a scope', () {
    final seen = <String, String>{};
    for (final a in kKeyActions) {
      for (final k in a.defaults) {
        final slot = '${a.scope.name}:$k';
        expect(seen[slot], isNull, reason: '$k is bound to both ${seen[slot]} and ${a.id}');
        seen[slot] = a.id;
      }
    }
  });

  test('rebinding, export and import round-trip through the vault', () {
    final km = KeymapController.instance;
    expect(km.setBindings('chart.wind_forward', ['ctrl+k']), isNull);
    expect(km.bindingsFor('chart.wind_forward'), ['ctrl+k']);
    final doc = km.exportJson();
    km.resetAll();
    expect(km.bindingsFor('chart.wind_forward'), contains('arrowright'));
    expect(km.importJson(doc), isNull);
    expect(km.bindingsFor('chart.wind_forward'), ['ctrl+k']);
    expect(km.importJson('{"nope":1}'), isNotNull);
    expect(km.conflicts('chart.wind_back', 'ctrl+k').map((a) => a.id), ['chart.wind_forward']);
  });

  testWidgets('arrow keys select and wind bodies on the wheel', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute(
          settings: const RouteSettings(arguments: {
            'label': 'Greenwich',
            'chartData': {'jdUt': 2451545.0, 'lat': 51.4779, 'lon': -0.0015, 'hsys': 'P'},
          }),
          builder: (_) => const ChartViewScreen(),
        ),
      ),
    ));
    for (var i = 0; i < 40 && find.byKey(const Key('chart_planet_glyph_1')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    ChartWheelPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<ChartWheelPainter>()
        .first;
    double moon() => (painter().planets[1]['lon'] as num).toDouble();

    await tester.sendKeyEvent(LogicalKeyboardKey.digit2); // select the Moon
    await tester.pump();
    final before = moon();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // +10°
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    final moved = ((moon() - before) % 360 + 360) % 360;
    expect(moved, closeTo(10, 0.5));
  });

  testWidgets('the editor lists every action', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: const KeyboardShortcutsScreen()));
    expect(find.byKey(const Key('keyboard_shortcuts_screen')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Wind selected body forward 1°'), 300);
    expect(find.text('Wind selected body forward 1°'), findsOneWidget);
  });
}
