import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';
import 'package:flutter_ui/screens/welcome_flow_screen.dart';
import 'package:flutter_ui/services/gamepad/gamepad_service.dart';
import 'package:flutter_ui/services/gamepad/pad_reader.dart';
import 'package:flutter_ui/services/gamepad/pad_state.dart';
import 'package:flutter_ui/services/keymap.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/app_shortcuts.dart';

final _pads = GamepadService.instance;

Future<void> _press(WidgetTester tester, PadState s) async {
  _pads.update(s, 0.016);
  _pads.update(const PadState(), 0.016);
  await tester.pumpAndSettle();
}

Widget _app(Widget home) {
  final nav = GlobalKey<NavigatorState>();
  return MaterialApp(
    navigatorKey: nav,
    theme: AppTheme.darkTheme,
    builder: (_, child) => AppShortcuts(navigatorKey: nav, child: child!),
    home: home,
  );
}

/// What a joystick device would send: (type, number, value) triples.
ByteData _events(List<(int, int, int)> list) {
  final d = ByteData(list.length * 8);
  for (final (i, (type, number, value)) in list.indexed) {
    d
      ..setInt16(i * 8 + 4, value, Endian.host)
      ..setUint8(i * 8 + 6, type)
      ..setUint8(i * 8 + 7, number);
  }
  return d;
}

PadState _read(JoystickDecoder d, List<(int, int, int)> events) {
  final data = _events(events);
  for (var at = 0; at < data.lengthInBytes; at += 8) {
    d.add(data, at);
  }
  return d.state;
}

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    KeymapController.instance.resetAll();
  });
  tearDown(() => _pads.update(const PadState(), 0));

  test('an Xbox-style pad decodes, and worn sticks rest at zero', () {
    final d = JoystickDecoder(
        [0x130, 0x131, 0x133, 0x134, 0x136, 0x137, 0x13a, 0x13b, 0x13c, 0x13d, 0x13e],
        [0, 1, 2, 3, 4, 5, 0x10, 0x11]);
    expect(d.isGamepad, isTrue);
    final s = _read(d, [
      (0x81, 0, 1), (1, 2, 1), // A from the opening state, then X
      (2, 0, 2000), (2, 1, 32767), // drift, and the stick fully down
      (2, 2, -32767), (2, 5, 32767), // LT at rest, RT fully pulled
      (2, 7, -32767), // D-pad up
    ]);
    expect(s.buttons, PadState.a | PadState.x | PadState.up);
    expect([s.lx, s.ly, s.lt, s.rt], [0, 1, 0, 1]);
    expect(_read(d, [(1, 2, 0), (2, 7, 0)]).buttons, PadState.a);
  });

  test('PlayStation names X and Y by position; other layouts keep the right stick', () {
    final ps = JoystickDecoder([0x130, 0x131, 0x133, 0x134], [0, 1, 2, 3, 4, 5], positional: true);
    expect(_read(ps, [(1, 2, 1)]).buttons, PadState.y); // triangle, on top
    final bluetooth = JoystickDecoder([0x130], [0, 1, 2, 5, 9, 10]);
    final s = _read(bluetooth, [(2, 2, 32767), (2, 4, 32767)]);
    expect([s.rx, s.rt, s.lt], [1, 1, 0]);
  });

  test('a mouse that shows up as a joystick is not a controller', () {
    expect(JoystickDecoder([0x110, 0x111], [0, 1]).isGamepad, isFalse);
  });

  test('XInput decodes with down positive', () {
    final d = ByteData(16)
      ..setUint16(4, PadState.b | PadState.lb, Endian.little)
      ..setUint8(7, 255)
      ..setInt16(10, 32767, Endian.little);
    final s = PadState.xinput(d);
    expect([s.buttons, s.ly, s.rt, s.lt], [PadState.b | PadState.lb, -1, 1, 0]);
  });

  testWidgets('stick moves, A activates, B goes back, holding repeats', (tester) async {
    final pressed = <String>[];
    late BuildContext page;
    await tester.pumpWidget(_app(Builder(builder: (context) {
      page = context;
      return Column(children: [
        for (final n in ['one', 'two', 'three'])
          TextButton(onPressed: () => pressed.add(n), child: Text(n)),
      ]);
    })));
    await _press(tester, const PadState(ly: 1));
    await _press(tester, const PadState(ly: 1));
    await _press(tester, const PadState(buttons: PadState.a));
    expect(pressed, ['two']);
    expect(_pads.cursor.value!.center, tester.getCenter(find.text('two')));
    expect(_pads.active.value, isTrue);

    // Held for a second, the stick keeps walking and comes round again.
    final before = FocusManager.instance.primaryFocus;
    for (var i = 0; i < 25; i++) {
      _pads.update(const PadState(ly: 1), 0.02);
      await tester.pump();
    }
    _pads.update(const PadState(), 0.02);
    expect(FocusManager.instance.primaryFocus, isNot(before));

    showDialog<void>(context: page, builder: (_) => const AlertDialog(title: Text('Sure?')));
    await tester.pumpAndSettle();
    await _press(tester, const PadState(buttons: PadState.b));
    expect(find.text('Sure?'), findsNothing);
    expect(find.text('one'), findsOneWidget);
  });

  testWidgets('the welcome screen can be walked and left with a controller', (tester) async {
    await tester.pumpWidget(_app(const WelcomeFlowScreen()));
    await tester.pump(const Duration(milliseconds: 500));
    final places = <Rect?>{};
    for (var i = 0; i < 3; i++) {
      _pads.update(const PadState(ly: 1), 0.016);
      _pads.update(const PadState(), 0.016);
      await tester.pump(const Duration(milliseconds: 100));
      _pads.update(const PadState(), 0.016);
      places.add(_pads.cursor.value);
    }
    expect(places.any((r) => r!.contains(tester.getCenter(find.text('Continue'))) && r.height < 100), isTrue,
        reason: '$places');
    expect(places.every((r) => r!.height < 100), isTrue, reason: 'never the whole page: $places');
  });

  testWidgets('B leaves a text field without leaving the screen', (tester) async {
    await tester.pumpWidget(_app(const Scaffold(body: TextField(autofocus: true))));
    await tester.pump();
    expect(KeymapController.isTyping, isTrue);
    await _press(tester, const PadState(buttons: PadState.b));
    expect(KeymapController.isTyping, isFalse);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('right stick scrolls the list on screen', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_app(Scaffold(
      body: ListView(
          controller: scroll, children: [for (var i = 0; i < 100; i++) SizedBox(height: 40, child: Text('$i'))]),
    )));
    await tester.pump();
    _pads.update(const PadState(ry: 1), 0.1);
    await tester.pump();
    expect(scroll.offset, closeTo(140, 1));
  });

  testWidgets('View opens help for the controller, not the keyboard', (tester) async {
    await tester.pumpWidget(_app(const Scaffold(body: SizedBox())));
    await tester.pump();
    await _press(tester, const PadState(buttons: PadState.select));
    expect(find.text('Controller'), findsOneWidget);
    expect(find.text('Keyboard shortcuts'), findsNothing);
    expect(find.text('Left stick'), findsOneWidget);
    expect(find.text('Menu button'), findsOneWidget);
    expect(find.textContaining('Ctrl'), findsNothing);
  });

  testWidgets('a chart: shoulders pick a body, the D-pad winds it', (tester) async {
    // The core works on real time, outside the test's clock.
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> press(int button) async {
      _pads.update(PadState(buttons: button), 0.016);
      _pads.update(const PadState(), 0.016);
      await settle();
    }

    await tester.pumpWidget(_app(const ChartViewScreen()));
    await settle();
    final state = tester.state(find.byType(ChartViewScreen)) as dynamic;
    await press(PadState.rb);
    final jd = state.windingForTest.currentJd as double;
    await press(PadState.right);
    expect(state.windingForTest.currentJd as double, greaterThan(jd));
  });

  testWidgets('the sky: right stick looks, triggers zoom, the D-pad steps a day', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(PlanetariumScreen(
      initialScene: PlanetariumScene.demoFallback(jdUt: 2451545.0),
    )));
    await tester.pump();
    double read(String what) => double.parse(RegExp('$what (-?[\\d.]+)°')
        .firstMatch(tester.widget<Text>(find.textContaining(RegExp(r'^Az '))).data!)!
        .group(1)!);
    Future<double> look() async {
      final from = read('Az');
      for (var i = 0; i < 5; i++) {
        _pads.update(const PadState(rx: 1), 0.1);
      }
      await tester.pump();
      return (read('Az') - from) % 360;
    }

    final wide = await look();
    expect(wide, greaterThan(20));
    for (var i = 0; i < 8; i++) {
      _pads.update(const PadState(rt: 1), 0.1);
    }
    await tester.pump();
    expect(await look(), lessThan(wide * 0.6), reason: 'zoomed in, the same push turns less');

    final lst = read('LST');
    _pads.update(const PadState(buttons: PadState.up), 0.016);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect((read('LST') - lst) % 360, closeTo(1, 0.2), reason: 'a day later the stars are 1° on');

    await tester.pumpWidget(const SizedBox());
    expect(_pads.analogHandlers, isEmpty);
  });

  // With `scripts/virtual_gamepad.py "wait:12 a b down rb"` running: the real kernel driver path.
  test('a real Linux device', () async {
    final r = LinuxPadReader();
    expect(r.connect(), isTrue);
    final seen = <int>{};
    final end = DateTime.now().add(const Duration(seconds: 25));
    PadState? s;
    while (DateTime.now().isBefore(end) && (s = r.read()) != null) {
      seen.add(s!.buttons);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(seen, containsAll([PadState.a, PadState.b, PadState.down, PadState.rb]));
    expect(s, isNull, reason: 'unplugging is noticed');
  }, skip: Platform.environment['PARABOLA_TEST_GAMEPAD'] == null ? 'needs a virtual pad' : false,
      timeout: const Timeout(Duration(minutes: 1)));
}
