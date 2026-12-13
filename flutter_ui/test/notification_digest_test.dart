import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/services/notification_digest.dart';
import 'package:flutter_ui/timeline/timeline_models.dart';

AstroAlertItem alert(String id, String person, String title, DateTime at) =>
    AstroAlertItem(
      id: id,
      category: 'major_transit',
      audience: 'client',
      severity: 'notable',
      caseId: 'case',
      chartId: person.toLowerCase(),
      chartLabel: person,
      title: title,
      body: 'body of $title',
      eventUtc: at.toIso8601String(),
      eventJd: 0,
      notifyAtUtc: at.toUtc().toIso8601String(),
      daysUntil: 1,
      deepLinkUri: 'parabola://v1/cases/case/charts/${person.toLowerCase()}',
    );

MonitoredChartSummary person(String name, {bool on = true}) =>
    MonitoredChartSummary(
      caseId: 'case',
      caseTitle: 'Case',
      chartId: name.toLowerCase(),
      chartLabel: name,
      subjectDesignation: 'person',
      isInvestigator: false,
      alertsEnabled: on,
      isLocked: false,
    );

void main() {
  final now = DateTime.utc(2026, 12, 1, 12);

  test('digest mode needs alerts on for more than one person', () {
    final prefs = NotificationPreferences.fromJson(const {});
    expect(
        digestModeFor(NotificationBusSnapshot(
            preferences: prefs, monitoredCharts: [person('Ann')])),
        isFalse);
    expect(
        digestModeFor(NotificationBusSnapshot(
            preferences: prefs,
            monitoredCharts: [person('Ann'), person('Bo', on: false)])),
        isFalse);
    expect(
        digestModeFor(NotificationBusSnapshot(
            preferences: prefs, monitoredCharts: [person('Ann'), person('Bo')])),
        isTrue);
  });

  test('single alerts always name the person', () {
    final out = planDueNow([alert('a', 'Ann', 'Saturn square Sun', now)],
        digest: true);
    expect(out.single.title, 'Ann: Saturn square Sun');
    expect(out.single.deepLinkUri, contains('/charts/ann'));
  });

  test('due alerts across people become one digest', () {
    final out = planDueNow([
      alert('a', 'Ann', 'Saturn square Sun', now),
      alert('b', 'Bo', 'New Moon in 5th', now),
      alert('c', 'Ann', 'Mars station', now),
    ], digest: true);
    expect(out, hasLength(1));
    expect(out.single.title, '3 alerts for 2 people');
    expect(out.single.body.split('\n'),
        ['Ann: Saturn square Sun', 'Bo: New Moon in 5th', 'Ann: Mars station']);
    expect(out.single.alertIds, ['a', 'b', 'c']);
    expect(out.single.deepLinkUri, kNotificationsDeepLink);
    // Without digest mode each alert posts on its own, still labelled.
    final plain = planDueNow([
      alert('a', 'Ann', 'X', now),
      alert('b', 'Ann', 'Y', now),
    ], digest: false);
    expect(plain.map((n) => n.title), ['Ann: X', 'Ann: Y']);
  });

  test('scheduled alerts group by local day at the earliest time', () {
    final day1a = now.add(const Duration(days: 1));
    final day1b = day1a.add(const Duration(hours: 1));
    final day3 = now.add(const Duration(days: 3));
    final past = now.subtract(const Duration(hours: 1));
    final out = planScheduled([
      alert('late', 'Bo', 'Venus ingress', day1b),
      alert('early', 'Ann', 'Jupiter trine Moon', day1a),
      alert('solo', 'Bo', 'Full Moon', day3),
      alert('gone', 'Ann', 'Old', past),
    ], digest: true, nowUtc: now);
    expect(out, hasLength(2));
    expect(out[0].title, '2 alerts for 2 people');
    expect(out[0].triggerAtUtc, day1a);
    expect(out[0].alertIdField.split(kAlertIdSeparator), ['early', 'late']);
    expect(out[1].title, 'Bo: Full Moon');
  });

  test('long digests stay short', () {
    final many = [for (var i = 0; i < 9; i++) alert('$i', 'Ann', 'T$i', now)];
    final n = planDueNow(many, digest: true).single;
    expect(n.title, '9 alerts for Ann');
    expect(n.body.split('\n').last, '+3 more');
    expect(n.body.split('\n').first, 'T0');
  });

  test('alert links open the transit horizon at the event moment', () {
    const natal = 2449884.0, event = 2461500.25;
    final spec = buildSmartChartTimelineSpec(
      baseJdUt: natal,
      chartType: 'natal',
      caseId: 'case',
      focusJd: event,
    );
    expect(spec.initialJd, closeTo(event, 1e-9));
  });
}
