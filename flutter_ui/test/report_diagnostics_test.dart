import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/report_diagnostics.dart';
import 'package:flutter_ui/services/report_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/report_problem_sheet.dart';

void main() {
  final diag = ReportDiagnostics.instance;
  setUp(diag.resetForTest);

  test('scrub removes emails and home-folder user names', () {
    expect(ReportDiagnostics.scrub('at /home/alice/x.dart for bob@mail.com'),
        'at /home/<user>/x.dart for <email>');
    expect(ReportDiagnostics.scrub(r'C:\Users\Ann\app'), r'C:\Users\<user>\app');
  });

  test('chart details: when and where, never names or values of fields', () {
    diag.recordIntent({
      'GetSparseChart': {
        'query': {
          'year': 1998, 'month': 7, 'day': 14, 'timeStr': '06:12:00',
          'timeType': 'EXACT', 'lat': 38.7, 'lon': -9.1, 'timezone': 'Europe/Lisbon',
          'locationName': 'Lisbon, Portugal', 'hsys': 'P',
        },
      },
    });
    diag.noteChartRecord({
      'label': 'Alice Secret', 'pronouns': 'she/her', 'locationName': 'Lisbon',
      'contactInfo': {'phone': '+351 555'}, 'timeStr': '06:12:00',
      'chartData': {'jdUt': 2451009.76, 'lat': 38.7, 'lon': -9.1},
    });
    expect(diag.hasRecentChart, isTrue);
    final withChart = diag.sections(errors: false, chart: true);
    expect(withChart, contains('"lat":38.7'));
    expect(withChart, contains('name yes'));
    expect(withChart, contains('contactInfo yes'));
    expect(withChart, contains('tags no'));
    for (final secret in ['Alice', 'she/her', 'Lisbon', '555']) {
      expect(withChart, isNot(contains(secret)), reason: secret);
    }
    expect(diag.sections(errors: false, chart: false), isEmpty);
  });

  test('chart offer expires after a few more intents', () {
    diag.recordIntent({'GetChartAnalysis': {'jd_ut': 2451545.0, 'lat': 1, 'lon': 2}});
    expect(diag.hasRecentChart, isTrue);
    for (var i = 0; i < 9; i++) {
      diag.recordIntent({'ListCases': {}});
    }
    expect(diag.hasRecentChart, isFalse);
  });

  test('errors survive a crash and come back on the next launch', () {
    final dir = Directory.systemTemp.createTempSync('diag');
    addTearDown(() => dir.deleteSync(recursive: true));
    diag.logFileOverride = File('${dir.path}/log.json');
    addTearDown(() => diag.logFileOverride = null);
    diag.recordError('dart', StateError('boom at /home/alice/a.dart'), StackTrace.current);
    final saved = jsonDecode(diag.logFileOverride!.readAsStringSync()) as List;
    expect(saved.single['error'], contains('/home/<user>/'));
    diag.resetForTest();
    final prevFlutter = FlutterError.onError;
    diag.install();
    addTearDown(() => FlutterError.onError = prevFlutter);
    expect(diag.previousSessionErrors, hasLength(1));
    expect(diag.crashPromptPending, isTrue);
    expect(diag.logFileOverride!.existsSync(), isFalse);
    diag.clearPreviousSessionPrompt();
    expect(diag.crashPromptPending, isFalse);
    expect(diag.sections(errors: true, chart: false), contains('Recent errors'));
  });

  test('diagnostics stay within the relay budget', () {
    for (var i = 0; i < 20; i++) {
      diag.recordError('dart', Exception('x' * 500), StackTrace.current);
      diag.recordIntent({'GetSomethingQuiteLongNamed$i': {}});
    }
    expect(diag.sections(errors: true, chart: true).length, lessThanOrEqualTo(3200));
  });

  testWidgets('sheet offers the chart only after one was used, and says how to email',
      (tester) async {
    String? sent;
    ReportService.instance.transportOverride = (json) async {
      sent = json;
      return (200, '{"success":true}');
    };
    addTearDown(ReportService.instance.resetForTest);
    diag.recordIntent({'GetChartAnalysis': {'jd_ut': 2451545.0, 'lat': 10.5, 'lon': 20.25}});
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Builder(builder: (ctx) => TextButton(
          onPressed: () => showReportProblemSheet(ctx), child: const Text('open'))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report_direct_email')), findsOneWidget);
    expect(find.textContaining(kReportsEmail, findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('report_chart_offer')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('report_message_field')), 'Moon looks off');
    await tester.pump();
    await tester.send();
    expect(jsonDecode(sent!)['message'], isNot(contains('Chart (anonymized)')));
    ReportService.instance.resetForTest();
    ReportService.instance.transportOverride = (json) async {
      sent = json;
      return (200, '{"success":true}');
    };
  });
}

extension on WidgetTester {
  Future<void> send() async {
    await ensureVisible(find.byKey(const Key('report_send_btn')));
    await tap(find.byKey(const Key('report_send_btn')));
    await pumpAndSettle();
  }
}
