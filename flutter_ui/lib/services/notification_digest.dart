import '../ffi_bridge.dart';

/// Separates alert ids inside one OS notification's alertId (ids contain ':').
const String kAlertIdSeparator = '\u001f';

const String kNotificationsDeepLink = 'parabola://v1/notifications';

/// One OS notification to post now ([triggerAtUtc] null) or schedule.
class PlannedOsNotification {
  final String key; // stable per notification, hashed into the OS id
  final List<String> alertIds;
  final String title;
  final String body;
  final String deepLinkUri;
  final DateTime? triggerAtUtc;

  const PlannedOsNotification({
    required this.key,
    required this.alertIds,
    required this.title,
    required this.body,
    required this.deepLinkUri,
    this.triggerAtUtc,
  });

  String get alertIdField => alertIds.join(kAlertIdSeparator);
}

String _person(AstroAlertItem a) =>
    a.chartLabel.trim().isEmpty ? appL10n().alertChartFallback : a.chartLabel.trim();

String _personKey(AstroAlertItem a) => '${a.caseId}/${a.chartId}';

/// Digests kick in once alerts are on for more than one person.
bool digestModeFor(NotificationBusSnapshot snap) =>
    snap.monitoredCharts
        .where((m) => m.alertsEnabled)
        .map((m) => '${m.caseId}/${m.chartId}')
        .toSet()
        .length >
    1;

PlannedOsNotification _single(AstroAlertItem a, {DateTime? at}) =>
    PlannedOsNotification(
      key: a.id,
      alertIds: [a.id],
      // Always say whose chart it is.
      title: '${_person(a)}: ${a.title}',
      body: a.body,
      deepLinkUri: a.deepLinkUri,
      triggerAtUtc: at,
    );

PlannedOsNotification _digest(String key, List<AstroAlertItem> items,
    {DateTime? at}) {
  final people = <String, String>{};
  for (final a in items) {
    people.putIfAbsent(_personKey(a), () => _person(a));
  }
  final n = items.length;
  final l = appL10n();
  final title = people.length == 1
      ? l.alertDigestTitleOne(n, people.values.first)
      : l.alertDigestTitleMany(n, people.length);
  const maxLines = 6;
  final lines = [
    for (final a in items.take(maxLines))
      people.length == 1 ? a.title : '${_person(a)}: ${a.title}',
    if (n > maxLines) l.alertDigestMore(n - maxLines),
  ];
  return PlannedOsNotification(
    key: key,
    alertIds: [for (final a in items) a.id],
    title: title,
    body: lines.join('\n'),
    deepLinkUri: kNotificationsDeepLink,
    triggerAtUtc: at,
  );
}

/// Alerts due now: one notification each, or one digest in digest mode.
List<PlannedOsNotification> planDueNow(
  List<AstroAlertItem> due, {
  required bool digest,
}) {
  if (due.isEmpty) return const [];
  if (!digest || due.length == 1) return [for (final a in due) _single(a)];
  return [_digest('digest:now', due)];
}

/// Upcoming alerts: in digest mode, alerts that fire on the same local day
/// become one notification at that day's earliest trigger time.
List<PlannedOsNotification> planScheduled(
  List<AstroAlertItem> upcoming, {
  required bool digest,
  required DateTime nowUtc,
  int maxNotifications = 20,
}) {
  final timed = <(AstroAlertItem, DateTime)>[];
  for (final a in upcoming) {
    final t = DateTime.tryParse(a.notifyAtUtc)?.toUtc();
    if (t == null || !t.isAfter(nowUtc.add(const Duration(seconds: 5)))) {
      continue;
    }
    timed.add((a, t));
  }
  timed.sort((x, y) => x.$2.compareTo(y.$2));

  final out = <PlannedOsNotification>[];
  if (!digest) {
    for (final (a, t) in timed) {
      if (out.length >= maxNotifications) break;
      out.add(_single(a, at: t));
    }
    return out;
  }
  final byDay = <String, List<(AstroAlertItem, DateTime)>>{};
  for (final e in timed) {
    final d = e.$2.toLocal();
    byDay.putIfAbsent('${d.year}-${d.month}-${d.day}', () => []).add(e);
  }
  for (final entry in byDay.entries) {
    if (out.length >= maxNotifications) break;
    final group = entry.value;
    final at = group.first.$2;
    out.add(group.length == 1
        ? _single(group.first.$1, at: at)
        : _digest('digest:${entry.key}', [for (final e in group) e.$1],
            at: at));
  }
  return out;
}
