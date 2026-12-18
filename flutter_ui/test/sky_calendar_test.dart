import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/sky_calendar_screen.dart';

void main() {
  // The app gets date symbols from GlobalMaterialLocalizations; a bare MaterialApp does not.
  setUpAll(() => initializeDateFormatting('en'));

  test('buildSkyIcs writes one UTC VEVENT per event with stable UIDs', () {
    final events = [
      // 2024-04-01 22:14:00 UTC
      {'jdUt': 2460402.42639, 'kind': 'station', 'body': 'Mercury', 'label': 'Mercury stations retrograde'},
      {'jdUt': 2460410.5, 'kind': 'lunation', 'body': 'Moon', 'label': 'New Moon in Aries, solar eclipse; total'},
    ];
    final ics = buildSkyIcs(events);
    expect(ics, startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
    expect(ics, endsWith('END:VCALENDAR\r\n'));
    expect(RegExp('BEGIN:VEVENT').allMatches(ics).length, 2);
    expect(ics, contains('DTSTART:20240401T221400Z\r\n'));
    expect(ics, contains('DTSTART:20240410T000000Z\r\n'));
    expect(ics, contains('SUMMARY:Mercury stations retrograde\r\n'));
    expect(ics, contains('SUMMARY:New Moon in Aries\\, solar eclipse\\; total\r\n'));
    expect(ics, contains('UID:station-Mercury-2460402.42639@parabola\r\n'));
    expect(buildSkyIcs(events), ics);
    expect(ics.replaceAll('\r\n', '').contains('\n'), isFalse);
  });

  test('buildSkyIcs folds long lines at 75 characters', () {
    final ics = buildSkyIcs([
      {'jdUt': 2460402.5, 'kind': 'ingress', 'body': 'Sun', 'label': 'x' * 200},
    ]);
    for (final line in ics.split('\r\n')) {
      expect(line.length, lessThanOrEqualTo(75));
    }
    expect(ics.replaceAll('\r\n ', ''), contains('SUMMARY:${'x' * 200}\r\n'));
  });

  testWidgets('April 2024 shows Mercury stationing retrograde', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: SkyCalendarScreen(initialMonth: DateTime(2024, 4, 1))));
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.textContaining('Mercury stations retrograde').evaluate().isNotEmpty) break;
      }
    });
    await tester.pump();
    // Mercury stationed retrograde on 1 April 2024 (22:14 UTC; the local day may differ).
    final day = find.bySemanticsLabel(RegExp('April 2024: .*Mercury stations retrograde'));
    expect(day, findsOneWidget);
    await tester.tap(day);
    await tester.pump();
    expect(find.textContaining('Mercury stations retrograde'), findsWidgets);
    await tester.tap(find.byTooltip('Show agenda list'));
    await tester.pump();
    expect(find.textContaining('Mercury stations retrograde'), findsOneWidget);
  }, skip: !ParabolaBridge.isAvailable);

  testWidgets('April 2024 shows the total solar eclipse with its Saros series', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final label = RegExp(r'April 2024: .*Solar eclipse \(total\).*Saros series 139');
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: SkyCalendarScreen(initialMonth: DateTime(2024, 4, 1))));
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.bySemanticsLabel(label).evaluate().isNotEmpty) break;
      }
    });
    await tester.pump();
    final day = find.bySemanticsLabel(label);
    expect(day, findsOneWidget);
    await tester.tap(day);
    await tester.pump();
    // The detail row reads as one sentence for a screen reader and keeps the place's visibility.
    expect(find.bySemanticsLabel(RegExp(r'^\d+:\d\d .*Solar eclipse \(total\), magnitude 1\.\d+\. Saros series 139.*place')), findsOneWidget);
  }, skip: !ParabolaBridge.isAvailable);
}
