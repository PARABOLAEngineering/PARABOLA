import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/services/calendar_event_service.dart';
import 'package:flutter_ui/widgets/transit_calendar_sheet.dart';

/// Adding a chosen election or transit to the device calendar.
void main() {
  final skip = !ParabolaBridge.isAvailable;
  String? caseId;

  setUpAll(() {
    if (skip) return;
    caseId = ParabolaBridge().createCase(
      title: '__calendar_event_test__',
      category: 'person',
      initialChart: {
        'id': 'ada', 'label': 'Ada', 'role': 'natal', 'year': 1990, 'month': 1, 'day': 2,
        'timeType': 'EXACT', 'timeStr': '12:00', 'timezone': 'UTC',
      },
    )!['id'] as String;
  });

  tearDownAll(() {
    if (caseId != null) ParabolaBridge().deleteCase(caseId!);
    CalendarEventService.addOverride = null;
  });

  test('calendar file: one event, link, picture, folded at 75 octets', () {
    final ics = buildEventIcs(
      CalendarEventRequest(
        title: 'Elección: matrimonio — Júpiter trígono Venus natal, con una descripción larguísima',
        startUtc: DateTime.utc(2027, 3, 4, 5, 6, 7),
        description: 'Line one\nLine two; with, punctuation',
        deepLink: chartMomentLink('case 1', 'ada', 2461468.71),
        chartPng: Uint8List.fromList(List<int>.generate(300, (i) => i % 256)),
      ),
      now: DateTime.utc(2026, 12, 10),
    );
    final lines = ics.split('\r\n');
    expect(ics.endsWith('\r\n'), isTrue);
    expect('BEGIN:VEVENT'.allMatches(ics).length, 1);
    expect(ics, contains('DTSTART:20270304T050607Z'));
    expect(ics, contains('DTEND:20270304T060607Z'));
    for (final l in lines) {
      expect(utf8.encode(l).length, lessThanOrEqualTo(75), reason: l);
    }
    final unfolded = ics.replaceAll('\r\n ', '');
    expect(unfolded, contains('SUMMARY:Elección: matrimonio — Júpiter trígono Venus natal\\, con una'));
    expect(unfolded, contains('Line one\\nLine two\\; with\\, punctuation'));
    expect(unfolded, contains('URL:parabola://v1/cases/case%201/charts/ada?jd=2461468.71000'));
    expect(unfolded, contains('FMTTYPE=image/png'));
    expect(chartMomentLink(null, 'ada', 1), isNull);
  });

  testWidgets('transits to a chart: choose one, the calendar gets title, time, link and picture',
      (tester) async {
    CalendarEventRequest? sent;
    CalendarEventService.addOverride = (e) async {
      sent = e;
      return true;
    };
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: TransitCalendarSheet(
          caseId: caseId!,
          chartId: 'ada',
          chartName: 'Ada',
          natalJd: 2447894.0,
          lat: 51.5,
          lon: -0.1,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Transits to Ada'), findsOneWidget);
    final row = find.byKey(const ValueKey('transit_calendar_row_0'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('natal')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.descendant(of: row, matching: find.byTooltip('Add to calendar')));
      for (var i = 0; i < 50 && sent == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(sent, isNotNull);
    expect(sent!.title, endsWith('· Ada'));
    expect(sent!.deepLink, startsWith('parabola://v1/cases/'));
    expect(sent!.deepLink, contains('/charts/ada?jd='));
    expect(sent!.startUtc.isAfter(DateTime.now().toUtc().subtract(const Duration(days: 1))), isTrue);
    expect(sent!.chartPng, isNotNull, reason: 'natal wheel with the transits around it');
    expect(find.text('Opened in your calendar. Save it there to keep it.'), findsOneWidget);
  }, skip: skip);
}
