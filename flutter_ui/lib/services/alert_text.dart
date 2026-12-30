import 'dart:convert';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../screens/stargazing_screen.dart' show stargazingEventText;

/// The alert's title and body in [l]'s language, from the core's message keys and
/// raw arguments. A key this app does not know keeps the core's English text.
(String, String) alertText(AppLocalizations l, AstroAlertItem a) => (
      (a.titleKey.isEmpty ? null : _render(l, a.titleKey, a)) ?? a.title,
      (a.bodyKey.isEmpty ? null : _render(l, a.bodyKey, a)) ?? a.body,
    );

/// [a] with its title, body, chart label and sign in [l]'s language.
AstroAlertItem localizeAlert(AppLocalizations l, AstroAlertItem a) {
  final (title, body) = alertText(l, a);
  return a.withText(
    title: title,
    body: body,
    chartLabel: switch (a.category) {
      'almanac' => l.almTitle,
      'custom_watch' when a.caseId.isEmpty => l.alertSkyTransit,
      _ => a.chartLabel,
    },
    signName: a.signName == null ? null : localizeAstroName(l, a.signName!),
  );
}

NotificationBusSnapshot localizeSnapshot(AppLocalizations l, NotificationBusSnapshot s) {
  List<AstroAlertItem> each(List<AstroAlertItem> xs) => [for (final a in xs) localizeAlert(l, a)];
  return NotificationBusSnapshot(
    preferences: s.preferences,
    monitoredCharts: s.monitoredCharts,
    alerts: each(s.alerts),
    dueNow: each(s.dueNow),
    upcomingSchedule: each(s.upcomingSchedule),
    evaluatedUtc: s.evaluatedUtc,
  );
}

String? _render(AppLocalizations l, String key, AstroAlertItem item) {
  final a = item.args;
  String arg(String k) => a[k] ?? '';
  final english = l.localeName.startsWith('en');
  // Planet, sign and point names; English keeps the core's own spelling ("MC").
  String name(String k) {
    final v = arg(k);
    if (english) return v;
    final one = localizeAstroName(l, v);
    return one != v ? one : localizeAstroPhrase(l, v);
  }

  final d = item.daysUntil;
  final timing = d < 0 ? l.alertTimingAgo(-d) : l.alertTimingIn(d);
  final house = a['house'];
  final houseName = house == null ? l.alertNatalChart : l.alertHouse(house);
  final sign = name('sign');
  final who = arg('name');
  final lunation = l.alertLunationName(arg('kind'));
  final eclipse = arg('kind').contains('eclipse') ? ' ${l.alertEclipseNote}' : '';
  final ret = l.alertReturnName(arg('kind'));
  final aspect = l.alertAspectWord(arg('aspect'));
  final lot = switch (arg('lot')) {
    'Fortune' => l.setNotifLotFortune,
    'Spirit' => l.setNotifLotSpirit,
    'Eros' => l.setNotifLotEros,
    'Necessity' => l.setNotifLotNecessity,
    'Courage' => l.setNotifLotCourage,
    'Victory' => l.setNotifLotVictory,
    'Nemesis' => l.setNotifLotNemesis,
    final other => other,
  };
  final lb = arg('lb') == '1' ? ' ${l.alertLoosingBond}' : '';
  final level = l.alertDashaLevel(arg('level'));
  final dashaLine = l.alertDashaLine(arg('lord').toLowerCase());

  return switch (key) {
    'alertLunationTitle' => l.alertLunationTitle(lunation, sign),
    'alertLunationBodyHouse' =>
      l.alertLunationBodyHouse(lunation, timing, houseName, sign, l.alertHouseGuidance(house ?? '')) + eclipse,
    'alertLunationBody' => l.alertLunationBody(lunation, timing, sign) + eclipse,
    'alertClientLunationTitle' => l.alertClientLunationTitle(who, lunation, sign),
    'alertClientLunationBodyHouse' => l.alertClientLunationBodyHouse(who, lunation, houseName, sign, timing),
    'alertClientLunationBody' => l.alertClientLunationBody(who, lunation, sign, timing),
    'alertStationTitle' => l.alertStationTitle(name('body'), arg('direction'), sign),
    'alertStationBodyHouse' => l.alertStationBodyHouse(name('body'), arg('direction'), timing, houseName, sign),
    'alertStationBody' => l.alertStationBody(name('body'), arg('direction'), timing, sign),
    'alertClientStationTitle' => l.alertClientStationTitle(who, name('body'), arg('direction')),
    'alertClientStationBodyHouse' =>
      l.alertClientStationBodyHouse(who, name('body'), arg('direction'), houseName, sign, timing),
    'alertClientStationBody' => l.alertClientStationBody(who, name('body'), arg('direction'), sign, timing),
    'alertReturnTitle' => l.alertReturnTitle(ret, sign),
    'alertReturnBody' => l.alertReturnBody(ret, timing, houseName, sign, l.alertReturnLine(arg('kind'))),
    'alertClientReturnTitle' => l.alertClientReturnTitle(who, ret),
    'alertClientReturnSoonBody' => l.alertClientReturnSoonBody(who, ret),
    'alertClientReturnBody' => l.alertClientReturnBody(who, ret, timing),
    'alertTransitTitle' => l.alertTransitTitle(name('body'), aspect, name('point')),
    'alertTransitBody' =>
      l.alertTransitBody(name('body'), aspect, name('point'), sign, timing, l.alertTransitLine(arg('line'))),
    'alertClientTransitTitle' => l.alertClientTransitTitle(who, name('body'), aspect, name('point')),
    'alertClientTransitBody' => l.alertClientTransitBody(who, name('body'), aspect, name('point'), timing),
    'alertZrTitle' => l.alertZrTitle(lot, arg('level'), sign, lb),
    'alertZrBody' => l.alertZrBody(
        lot, arg('level'), sign, house == null ? '' : ' ${l.alertActivatingHouse(houseName)}', lb, timing),
    'alertClientZrTitle' => l.alertClientZrTitle(who, lot, arg('level'), sign),
    'alertClientZrBody' => l.alertClientZrBody(who, lot, arg('level'), sign, lb, timing),
    'alertDashaTitle' => l.alertDashaTitle(arg('system'), level, name('path')),
    'alertDashaBody' => l.alertDashaBody(arg('system'), level, name('lordDisplay'), name('path'), timing) +
        (dashaLine.isEmpty ? '' : ' $dashaLine'),
    'alertClientDashaTitle' => l.alertClientDashaTitle(who, arg('system'), level, name('path')),
    'alertClientDashaBody' =>
      l.alertClientDashaBody(who, arg('system'), level, name('lordDisplay'), name('path'), timing),
    'alertWatchTitle' => l.alertWatchTitle(arg('title')),
    'alertWatchBody' => l.alertWatchBody(arg('title'), arg('start'), arg('end'), arg('peak'), arg('symbol'),
        _phase(l, int.tryParse(arg('phase')) ?? 0)),
    'alertClientWatchBody' => l.alertClientWatchBody(who, timing),
    'alertElectionBody' => [
        if (arg('score').isNotEmpty) l.alertElectionScore(arg('score')),
        if (arg('note').isNotEmpty) arg('note'),
      ].join(' ').ifEmpty(l.alertElectionDefault),
    'alertStargazingNoteBody' => arg('note').ifEmpty(l.alertClearSkies),
    'stargazingEvent' => _stargazingTitle(l, arg('event')),
    'alertFromPlace' => l.alertFromPlace(arg('place')),
    'alertAlmanacTitle' => l.alertAlmanacTitle(arg('verdict'), l.alertAlmanacJob(arg('job'))),
    'alertAlmanacBody' => [
        l.alertAlmanacBody(sign, l.almBodyPart(arg('part')), arg('light')),
        if (arg('rule').isNotEmpty) l.almRule(arg('rule')),
      ].where((s) => s.isNotEmpty).join(' '),
    'alertVargaIngressTitle' =>
      l.alertVargaIngressTitle(name('body'), arg('varga'), l.alertHouse(arg('house'))),
    'alertVargaIngressBody' => l.alertVargaIngressBody(
        name('body'), l.alertHouse(arg('house')), arg('varga'), sign, timing),
    _ => null,
  };
}

String _phase(AppLocalizations l, int i) => [
      l.featSkyPhaseNew, l.featSkyPhaseWaxingCrescent, l.featSkyPhaseFirstQuarter,
      l.featSkyPhaseWaxingGibbous, l.featSkyPhaseFull, l.featSkyPhaseWaningGibbous,
      l.featSkyPhaseLastQuarter, l.featSkyPhaseWaningCrescent,
    ][i % 8];

String? _stargazingTitle(AppLocalizations l, String event) {
  try {
    final title = stargazingEventText(l, (jsonDecode(event) as Map).cast<String, dynamic>()).$1;
    return title.isEmpty ? null : title;
  } catch (_) {
    return null;
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
