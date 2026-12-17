import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/chart_avatar.dart';
import 'package:flutter_ui/widgets/zr_life_strip.dart';

void main() {
  Map<String, dynamic> period(String sign, double start, double end) => {
        'sign': sign,
        'startJd': start,
        'endJd': end,
        'start': '2000-01-01T00:00:00',
        'end': '2030-01-01T00:00:00',
      };

  testWidgets('the life strip is proportional, marks now and opens a period',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    int? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ZrLifeStrip(
          periods: [period('Aries', 0, 3000), period('Leo', 3000, 12000)],
          birthJd: 0,
          nowJd: 6000,
          onSelect: (i) => opened = i,
        ),
      ),
    ));
    expect(tester.getSize(find.byKey(const Key('zr_life_segment_0'))).width,
        closeTo(90, 0.5));
    expect(tester.getCenter(find.byKey(const Key('zr_life_now'))).dx,
        closeTo(180, 1.5));
    expect(find.bySemanticsLabel(RegExp('Leo, Age 8–32, .*ACTIVE')),
        findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Aries.*ACTIVE')), findsNothing);
    await tester.tap(find.byKey(const Key('zr_life_segment_1')));
    expect(opened, 1);
    handle.dispose();
  });

  test('initials come from the first and last name', () {
    expect(nameInitials('Ada Lovelace'), 'AL');
    expect(nameInitials('Ada King Lovelace'), 'AL');
    expect(nameInitials('  '), '?');
  });

  testWidgets('a person is a name, a face and a birthday, at double text size',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final id = ParabolaBridge().createCase(
      title: 'Ada Lovelace',
      category: 'celebrity',
      initialChart: const {
        'label': 'Ada Lovelace', 'role': 'natal', //
        'year': 1815, 'month': 12, 'day': 10,
        'timeType': 'EXACT', 'timeStr': '12:00:00',
        'locationName': 'London, England', 'lat': 51.5, 'lon': -0.1,
        'hsys': 'W', 'timezone': 'UTC', 'utcOffsetHours': 0.0,
      },
    )!['id'];
    await tester.pumpWidget(
        MaterialApp(theme: AppTheme.themeData, home: const DashboardScreen()));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.scrollUntilVisible(
        find.byKey(Key('dashboard_case_avatar_$id')), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('AL'), findsWidgets);
    expect(find.textContaining('Dec 10, 1815'), findsWidgets);
    expect(find.text('CELEBRITY'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, skip: !ParabolaBridge.isAvailable);
}
