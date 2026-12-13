import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/report_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/report_problem_sheet.dart';

void main() {
  tearDown(ReportService.instance.resetForTest);

  test('payload is anonymous unless an email is given', () {
    const r = ProblemReport(kind: ReportKind.bug, message: 'Wheel froze');
    final j = r.toRelayJson();
    expect(j.containsKey('email'), isFalse);
    expect(j['kind'], 'bug');
    expect(j['version'], isNotEmpty);
    expect(j['message'], 'Wheel froze');
    expect(j['website'], '');
    expect(kReportEndpoint, 'https://reports.puzzlebox.dev/report');
    const withReply = ProblemReport(
        kind: ReportKind.idea, message: 'More lots', replyTo: ' a@b.c ');
    expect(withReply.toRelayJson()['email'], 'a@b.c');
  });

  test('sends once, then waits out the cooldown; failures say why', () async {
    final svc = ReportService.instance;
    final sent = <Map>[];
    svc.transportOverride = (json) async {
      sent.add(jsonDecode(json) as Map);
      return (200, '{"success":true}');
    };
    const r = ProblemReport(kind: ReportKind.problem, message: 'Labels overlap');
    expect(await svc.send(r), isA<ReportSent>());
    expect(await svc.send(r), isA<ReportFailed>());
    expect(sent, hasLength(1));

    svc.resetForTest();
    svc.transportOverride = (_) async => (403, '{"success":false}');
    final f = await svc.send(r);
    expect(f, isA<ReportFailed>());
    expect((f as ReportFailed).reason, contains('403'));

    svc.resetForTest();
    svc.transportOverride = (_) async => throw Exception('offline');
    expect(await svc.send(r), isA<ReportFailed>());
    svc.resetForTest();
    svc.transportOverride = (_) async => (429, '{"success":false}');
    expect(((await svc.send(r)) as ReportFailed).reason, contains('Too many'));
    expect(await svc.send(const ProblemReport(kind: ReportKind.bug, message: ' ')),
        isA<ReportFailed>());
  });

  testWidgets('sheet previews and sends exactly what it shows', (tester) async {
    String? sentJson;
    ReportService.instance.transportOverride = (json) async {
      sentJson = json;
      return (200, '{"success":true}');
    };
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => showReportProblemSheet(ctx),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('report_send_btn'))).onPressed,
        isNull); // nothing to send yet
    await tester.tap(find.byKey(const Key('report_kind_bug')));
    await tester.enterText(
        find.byKey(const Key('report_message_field')), 'The ZR list overflows');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('report_send_btn')));
    await tester.tap(find.byKey(const Key('report_send_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('report_sent')), findsOneWidget);
    final j = jsonDecode(sentJson!) as Map;
    expect(j['kind'], 'bug');
    expect(j['message'], startsWith('The ZR list overflows\n\n---\nApp: PARABOLA'));
    expect(j.containsKey('email'), isFalse);
  });
}
