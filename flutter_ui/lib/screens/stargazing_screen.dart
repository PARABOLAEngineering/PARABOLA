import 'dart:async';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../services/notification_bus_service.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../utils/civil_time.dart';
import '../widgets/globe_location_picker.dart';

/// Where the screen gets its sky; tests pass a fake.
class StargazingSource {
  const StargazingSource();

  Future<Map<String, dynamic>> night(double jd, double lat, double lon) =>
      ParabolaBridge().getNightSky(jdUt: jd, lat: lat, lon: lon);

  Future<List<Map<String, dynamic>>> outlook(double jd0, double jd1, double lat, double lon) =>
      ParabolaBridge().getStargazingOutlook(jdStart: jd0, jdEnd: jd1, lat: lat, lon: lon);

  Future<Set<String>> alertIds() async => {
        for (final a in await ParabolaBridge().listElectionAlerts())
          if ('${a['category']}'.startsWith('stargazing') && a['dismissed'] != true) '${a['id']}',
      };

  Future<void> setAlert(Map<String, dynamic> alert) async {
    await ParabolaBridge().setElectionAlert(alert);
    unawaited(NotificationBusService.instance.evaluateNow());
  }

  /// Saves the place in the core too, so automatic alerts use it.
  void savePlace(DetectedUserLocationConfig p) {
    if (!ParabolaBridge.isAvailable) return;
    try {
      ParabolaBridge().setUserLocation(
          lat: p.lat, lon: p.lon, locationName: p.locationName, timezone: p.timezone, source: p.source);
    } catch (_) {
      // The screen still works from the in-memory place.
    }
  }

  Future<void> removeAlert(String id) async {
    await ParabolaBridge().deleteElectionAlert(id);
    unawaited(NotificationBusService.instance.evaluateNow());
  }
}

// The night palette: colour here means how dark the sky is (W2), not decoration.
const _ink = Color(0xFF070B1A);
const _panel = Color(0xFF10172F);
const _line = Color(0xFF27315C);
const _starlight = Color(0xFFEDF0FF);
const _dim = Color(0xFFADB6DB);
const _moonSilver = Color(0xFFD5D9E8);
const _coreGold = Color(0xFFF2C46D);
const _accent = Color(0xFF9DB2FF);

/// Sky colour for a Sun altitude: day, civil, nautical, astronomical twilight, night.
Color skyColorFor(double sunAlt) {
  if (sunAlt > -0.833) return const Color(0xFF4A7CC7);
  if (sunAlt > -6) return const Color(0xFF2E4C8E);
  if (sunAlt > -12) return const Color(0xFF1C2A5C);
  if (sunAlt > -18) return const Color(0xFF111A3B);
  return const Color(0xFF03050C);
}

DateTime _local(double jd) =>
    DateTime.fromMillisecondsSinceEpoch(((jd - 2440587.5) * 86400000).round(), isUtc: true).toLocal();

double? _num(dynamic v) => v is num ? v.toDouble() : null;

const _phaseGlyphs = ['●', '◐', '◐', '◐', '○', '◑', '◑', '◑'];

String _durationText(AppLocalizations l, double hours) {
  final m = (hours * 60).round();
  return l.stargazeDuration('${m ~/ 60}', (m % 60).toString().padLeft(2, '0'));
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

// The calendar's phase names are mid-sentence ("waning crescent Moon"); these start a line.
String _phaseNameText(AppLocalizations l, int i) => _cap([
      l.featSkyPhaseNew, l.featSkyPhaseWaxingCrescent, l.featSkyPhaseFirstQuarter,
      l.featSkyPhaseWaxingGibbous, l.featSkyPhaseFull, l.featSkyPhaseWaningGibbous,
      l.featSkyPhaseLastQuarter, l.featSkyPhaseWaningCrescent,
    ][i % 8]);

String _showerName(AppLocalizations l, String code) => switch (code) {
      'QUA' => l.stargazeShowerQUA,
      'LYR' => l.stargazeShowerLYR,
      'ETA' => l.stargazeShowerETA,
      'SDA' => l.stargazeShowerSDA,
      'PER' => l.stargazeShowerPER,
      'STA' => l.stargazeShowerSTA,
      'ORI' => l.stargazeShowerORI,
      'NTA' => l.stargazeShowerNTA,
      'LEO' => l.stargazeShowerLEO,
      'GEM' => l.stargazeShowerGEM,
      'URS' => l.stargazeShowerURS,
      _ => code,
    };

/// Localized title and detail line for an outlook event (the core's JSON), built from
/// its fields; the screen and stargazing alerts share it.
(String, String) stargazingEventText(AppLocalizations l, Map<String, dynamic> e) {
  final value = _num(e['value']);
  final bodies = [for (final b in (e['bodies'] as List? ?? const [])) localizeAstroName(l, '$b')];
  switch (e['kind']) {
    case 'planet_parade':
      final n = (e['count'] as num?)?.toInt() ?? bodies.length;
      final title = e['subType'] == 'morning' ? l.stargazeEvParadeMorning(n) : l.stargazeEvParadeEvening(n);
      return (title, bodies.join(', '));
    case 'meteor_shower':
      final moon = switch (e['subType']) {
        'strong' => l.stargazeMoonStrong,
        'some' => l.stargazeMoonSome,
        _ => l.stargazeMoonNone,
      };
      return (l.stargazeEvShower(_showerName(l, '${e['code']}')), l.stargazeEvShowerSub('${e['count'] ?? 0}', moon));
    case 'milky_way':
      return (l.stargazeEvMilkyWay, l.stargazeEvMilkyWaySub(_durationText(l, value ?? 0)));
    case 'dark_weekend':
      return (l.stargazeEvDarkWeekend, l.stargazeEvDarkWeekendSub(_durationText(l, value ?? 0)));
    case 'eclipse':
      final sub = '${e['subType']}';
      final type = switch (sub.split('_').last) {
        'total' => l.stargazeEclTotal,
        'annular' => l.stargazeEclAnnular,
        'hybrid' => l.stargazeEclHybrid,
        'penumbral' => l.stargazeEclPenumbral,
        _ => l.stargazeEclPartial,
      };
      return (
        sub.startsWith('solar') ? l.stargazeEvSolarEclipse : l.stargazeEvLunarEclipse,
        l.stargazeEvEclipseSub(type, (value ?? 0).toStringAsFixed(2)),
      );
    case 'occultation':
      return (l.stargazeEvOccultation(bodies.isEmpty ? '' : bodies.first), '');
    case 'new_moon':
      return (_phaseNameText(l, 0), '');
    case 'full_moon':
      return (_phaseNameText(l, 4), '');
  }
  return ('${e['title'] ?? ''}', '');
}

/// Stargazing for the saved place: tonight's dark window, Moon, Milky Way core and planets,
/// then the coming year's sky events, each with a one-tap alert.
class StargazingScreen extends StatefulWidget {
  const StargazingScreen({super.key, this.source = const StargazingSource(), this.nowJd});

  final StargazingSource source;

  /// The moment treated as "now"; tests pin it.
  final double? nowJd;

  @override
  State<StargazingScreen> createState() => _StargazingScreenState();
}

class _StargazingScreenState extends State<StargazingScreen> {
  Map<String, dynamic>? _night;
  List<Map<String, dynamic>>? _events;
  Set<String> _alerts = {};
  String? _error;
  int _seq = 0;

  AppLocalizations get _l => l10nOf(context);
  DetectedUserLocationConfig get _place => UserLocationService.instance.currentLocation;
  double get _now => widget.nowJd ?? nowUtcJd();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_place.isFallback) return;
    final seq = ++_seq;
    final p = _place;
    setState(() {
      _night = null;
      _events = null;
      _error = null;
    });
    try {
      final night = await widget.source.night(_now, p.lat, p.lon);
      if (!mounted || seq != _seq) return;
      setState(() => _night = night);
      final alerts = await widget.source.alertIds().catchError((_) => <String>{});
      final events = await widget.source.outlook(_now, _now + 365, p.lat, p.lon);
      if (!mounted || seq != _seq) return;
      setState(() {
        _alerts = alerts;
        _events = events;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _error = '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _choosePlace() async {
    final p = await showGlobeLocationPicker(context,
        initialLat: _place.isFallback ? null : _place.lat, initialLon: _place.isFallback ? null : _place.lon);
    if (p == null || !mounted) return;
    final place = DetectedUserLocationConfig(
      lat: p.lat,
      lon: p.lon,
      locationName: p.label,
      timezone: p.timezone,
      source: 'manual',
      detectedAtUtc: DateTime.now().toUtc().toIso8601String(),
      autoDetectEnabled: false,
    );
    UserLocationService.instance.setManualLocation(place);
    widget.source.savePlace(place);
    await _load();
  }

  // ----- words -----

  String _time(double? jd) => jd == null ? '—' : formatClockTime(_local(jd), context: context);

  String _duration(double hours) => _durationText(_l, hours);

  String _dir(double az) => [
        _l.stargazeDirN, _l.stargazeDirNE, _l.stargazeDirE, _l.stargazeDirSE,
        _l.stargazeDirS, _l.stargazeDirSW, _l.stargazeDirW, _l.stargazeDirNW,
      ][((az % 360) / 45 + 0.5).floor() % 8];

  String _phaseName(int i) => _phaseNameText(_l, i);

  /// Localized title and detail line for an outlook event, built from its fields.
  (String, String) eventText(Map<String, dynamic> e) => stargazingEventText(_l, e);

  String _alertId(Map<String, dynamic> e) {
    final jd = (e['jdUt'] as num).toDouble();
    return 'stargazing:${e['kind']}:${e['code'] ?? ''}:${(jd + _place.lon / 360).floor()}';
  }

  Future<void> _toggleAlert(Map<String, dynamic> e) async {
    final id = _alertId(e);
    final messenger = ScaffoldMessenger.of(context);
    final on = _alerts.contains(id);
    final (title, detail) = eventText(e);
    try {
      if (on) {
        await widget.source.removeAlert(id);
      } else {
        final jd = (e['jdUt'] as num).toDouble();
        final utc = DateTime.fromMillisecondsSinceEpoch(((jd - 2440587.5) * 86400000).round(), isUtc: true);
        await widget.source.setAlert({
          'id': id,
          'title': title,
          'category': 'stargazing:${e['kind']}',
          'targetJdUt': jd,
          'targetUtc': utc.toIso8601String(),
          'leadMinutes': 360,
          'createdUtc': DateTime.now().toUtc().toIso8601String(),
          'note': detail,
        });
      }
      if (!mounted) return;
      setState(() => on ? _alerts.remove(id) : _alerts.add(id));
      messenger.showSnackBar(SnackBar(content: Text(on ? _l.stargazeAlertRemoved : _l.stargazeAlertSaved)));
    } catch (err) {
      messenger.showSnackBar(SnackBar(content: Text(_l.stargazeAlertFailed('$err'))));
    }
  }

  // ----- layout -----

  @override
  Widget build(BuildContext context) {
    final l = _l;
    return Theme(
      data: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: _ink,
        colorScheme: const ColorScheme.dark(primary: _accent, surface: _panel, onSurface: _starlight),
      ),
      child: Scaffold(
        key: const Key('stargazing_screen'),
        appBar: AppBar(
          backgroundColor: _ink,
          foregroundColor: _starlight,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.stargazeTitle),
              if (!_place.isFallback)
                Text(_place.locationName, style: const TextStyle(fontSize: 12, color: _dim)),
            ],
          ),
          actions: [
            IconButton(
              key: const Key('stargazing_change_place'),
              tooltip: l.stargazeChangePlace,
              icon: const Icon(PIcons.edit_location_alt_rounded),
              onPressed: _choosePlace,
            ),
            IconButton(
              tooltip: l.stargazeAlertSettings,
              icon: const Icon(PIcons.notifications_active_outlined),
              onPressed: () => Navigator.pushNamed(context, '/notifications'),
            ),
          ],
        ),
        body: _place.isFallback ? _needPlace() : _body(),
      ),
    );
  }

  Widget _needPlace() => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExcludeSemantics(child: Text('✦', style: TextStyle(fontSize: 40, color: _coreGold))),
              const SizedBox(height: 16),
              Text(_l.stargazeNeedPlaceTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: _starlight)),
              const SizedBox(height: 10),
              Text(_l.stargazeNeedPlaceBody,
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: _dim, height: 1.4)),
              const SizedBox(height: 22),
              FilledButton.icon(
                key: const Key('stargazing_choose_place'),
                onPressed: _choosePlace,
                icon: const Icon(PIcons.location_on_rounded),
                label: Text(_l.stargazeChoosePlace),
              ),
            ],
          ),
        ),
      );

  Widget _body() {
    final l = _l;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(l.stargazeError(_error!), textAlign: TextAlign.center, style: const TextStyle(color: _starlight)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _load, child: Text(l.stargazeRetry)),
          ]),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _night == null ? _quiet(l.stargazeLoading) : _tonight(_night!),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(l.stargazeUpcomingTitle,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _starlight)),
        ),
        const SizedBox(height: 8),
        if (_events == null)
          _quiet(l.stargazeUpcomingLoading)
        else if (_events!.isEmpty)
          Text(l.stargazeUpcomingEmpty, style: const TextStyle(color: _dim))
        else
          for (final e in _events!) _eventTile(e),
      ],
    );
  }

  Widget _quiet(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _accent)),
          const SizedBox(width: 14),
          Expanded(child: Text(text, style: const TextStyle(color: _dim, fontSize: 15))),
        ]),
      );

  Widget _card({required List<Widget> children, Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Semantics(
          header: true,
          child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _starlight)),
        ),
      );

  Widget _tonight(Map<String, dynamic> n) {
    final l = _l;
    final dark = [for (final w in (n['darkWindows'] as List? ?? const [])) (w as Map).cast<String, dynamic>()];
    final darkHours = _num(n['darkHours']) ?? 0;
    final darkFrom = dark.isEmpty ? null : _num(dark.first['startJd']);
    final darkUntil = dark.isEmpty ? null : _num(dark.last['endJd']);
    final illum = ((_num(n['moonIllumination']) ?? 0) * 100).round();
    final phase = (n['moonPhaseIndex'] as num?)?.toInt() ?? 0;
    final moonLine = l.stargazeMoonLine(_phaseName(phase), '$illum');
    final rise = _num(n['moonriseJd']);
    final set = _num(n['moonsetJd']);
    final moonTimes = [
      if (rise != null) (rise, l.stargazeMoonrise(_time(rise))),
      if (set != null) (set, l.stargazeMoonset(_time(set))),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final moonTimesText = moonTimes.isEmpty ? l.stargazeMoonNoRiseSet : moonTimes.map((m) => m.$2).join(' · ');
    final sunset = _num(n['sunsetJd']);
    final sunrise = _num(n['sunriseJd']);
    final timelineLabel = l.stargazeTimelineSemantics(
      sunset == null ? l.stargazeNoSunset : l.stargazeSunsetAt(_time(sunset)),
      darkFrom == null ? l.stargazeNoDarkness : '${l.stargazeDarkSpan(_time(darkFrom), _time(darkUntil))}, ${l.stargazeDarkHours(_duration(darkHours))}',
      '$moonLine. $moonTimesText',
      sunrise == null ? l.stargazeNoSunrise : l.stargazeSunriseAt(_time(sunrise)),
    );
    return _card(
      key: const Key('stargazing_tonight_card'),
      children: [
        Semantics(
          header: true,
          child: Text(l.stargazeTonightFrom(_place.locationName),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _starlight)),
        ),
        const SizedBox(height: 4),
        Text(
          darkFrom == null ? l.stargazeNoDarkness : l.stargazeDarkHours(_duration(darkHours)),
          style: TextStyle(fontSize: 15, color: darkFrom == null ? _dim : _coreGold),
        ),
        const SizedBox(height: 14),
        Semantics(
          container: true,
          label: timelineLabel,
          child: ExcludeSemantics(child: NightTimeline(night: n, nowJd: _now)),
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: Wrap(spacing: 14, runSpacing: 4, children: [
            _legend(const Color(0xFF03050C), l.stargazeLegendDark, border: true),
            _legend(_moonSilver, l.stargazeLegendMoon),
            _legend(_coreGold, l.stargazeLegendCore),
          ]),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          _timeTile(l.stargazeSunset, sunset),
          _timeTile(l.stargazeDarkFrom, darkFrom),
          _timeTile(l.stargazeDarkUntil, darkUntil),
          _timeTile(l.stargazeSunrise, sunrise),
        ]),
        const SizedBox(height: 16),
        MergeSemantics(
          child: Row(children: [
            ExcludeSemantics(
              child: Text(_phaseGlyphs[phase % 8], style: const TextStyle(fontSize: 30, color: _moonSilver)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(moonLine, style: const TextStyle(fontSize: 15, color: _starlight)),
                Text(moonTimesText, style: const TextStyle(fontSize: 13, color: _dim)),
              ]),
            ),
          ]),
        ),
        _sectionTitle(l.stargazeMilkyWayTitle),
        Text(_milkyWayText((n['milkyWay'] as Map?)?.cast<String, dynamic>() ?? const {}),
            key: const Key('stargazing_milky_way'), style: const TextStyle(fontSize: 14, color: _starlight, height: 1.35)),
        _sectionTitle(l.stargazePlanetsTitle),
        ..._planets(n),
      ],
    );
  }

  String _milkyWayText(Map<String, dynamic> mw) {
    final l = _l;
    final highest = (_num(mw['highestPossibleAltDeg']) ?? 0).round();
    switch (mw['visibility']) {
      case 'never':
        return l.stargazeCoreNever;
      case 'low':
        return l.stargazeCoreLow('$highest');
    }
    final windows = (mw['windows'] as List? ?? const []).cast<Map>();
    if (windows.isEmpty) return l.stargazeCoreNotTonight;
    return l.stargazeCoreWindow(
      _time(_num(windows.first['startJd'])),
      _time(_num(windows.last['endJd'])),
      _time(_num(mw['bestJd'])),
      '${(_num(mw['bestAltDeg']) ?? 0).round()}',
      _dir(_num(mw['bestAzDeg']) ?? 0),
    );
  }

  List<Widget> _planets(Map<String, dynamic> n) {
    final l = _l;
    final seen = [
      for (final p in (n['planets'] as List? ?? const []))
        if ((p as Map)['bestJd'] != null) p.cast<String, dynamic>(),
    ];
    if (seen.isEmpty) return [Text(l.stargazeNoPlanets, style: const TextStyle(color: _dim))];
    return [
      for (final p in seen)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: MergeSemantics(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 92,
                child: Text(localizeAstroName(l, '${p['name']}'),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _starlight)),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    l.stargazePlanetLine(
                      switch (p['partOfNight']) {
                        'morning' => l.stargazeMorning,
                        'all_night' => l.stargazeAllNight,
                        _ => l.stargazeEvening,
                      },
                      _time(_num(p['bestJd'])),
                      '${(_num(p['bestAltDeg']) ?? 0).round()}',
                      _dir(_num(p['bestAzDeg']) ?? 0),
                      (_num(p['magnitude']) ?? 0).toStringAsFixed(1),
                    ),
                    style: const TextStyle(fontSize: 13.5, color: _dim, height: 1.3),
                  ),
                  if (p['optics'] == 'binoculars' || p['optics'] == 'telescope')
                    Text(p['optics'] == 'binoculars' ? l.stargazeBinoculars : l.stargazeTelescope,
                        style: const TextStyle(fontSize: 12.5, color: _accent)),
                ]),
              ),
            ]),
          ),
        ),
    ];
  }

  Widget _legend(Color c, String text, {bool border = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(3),
            border: border ? Border.all(color: _dim) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12, color: _dim)),
      ]);

  Widget _timeTile(String label, double? jd) => MergeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 120),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 12, color: _dim)),
            Text(_time(jd), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: _starlight)),
          ]),
        ),
      );

  IconData _icon(String kind) => switch (kind) {
        'planet_parade' => PIcons.linear_scale_rounded,
        'meteor_shower' => PIcons.auto_awesome_rounded,
        'milky_way' => PIcons.blur_on_rounded,
        'dark_weekend' => PIcons.nights_stay_rounded,
        'eclipse' => PIcons.brightness_3_rounded,
        'occultation' => PIcons.brightness_2_rounded,
        'full_moon' => PIcons.circle_outlined,
        _ => PIcons.nightlight_round,
      };

  Widget _eventTile(Map<String, dynamic> e) {
    final l = _l;
    final jd = (e['jdUt'] as num).toDouble();
    final when = '${formatCivilDate(_local(jd), context: context)} · ${_time(jd)}';
    final (title, detail) = eventText(e);
    final on = _alerts.contains(_alertId(e));
    final kind = '${e['kind']}';
    final highlight = kind == 'eclipse' || kind == 'planet_parade' || kind == 'meteor_shower';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: highlight ? _coreGold.withValues(alpha: 0.45) : _line),
        ),
        child: Row(children: [
          ExcludeSemantics(child: Icon(_icon(kind), color: highlight ? _coreGold : _accent, size: 24)),
          const SizedBox(width: 12),
          Expanded(
            child: MergeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _starlight)),
                Text(when, style: const TextStyle(fontSize: 13, color: _dim)),
                if (detail.isNotEmpty) Text(detail, style: const TextStyle(fontSize: 13, color: _dim, height: 1.3)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            container: true,
            button: true,
            toggled: on,
            label: on ? l.stargazeAlertSetFor('$title, $when') : l.stargazeAlertMeFor('$title, $when'),
            excludeSemantics: true,
            child: TextButton.icon(
              key: Key('stargazing_alert_${_alertId(e)}'),
              style: TextButton.styleFrom(
                foregroundColor: on ? _coreGold : _accent,
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => _toggleAlert(e),
              icon: Icon(on ? PIcons.check_circle_rounded : PIcons.notifications_none_rounded, size: 18),
              label: Text(on ? l.stargazeAlertSet : l.stargazeAlertMe),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The night from local noon to local noon: sky colour by the Sun's depth, with the Moon and
/// the Milky Way core marked beneath it and a line at "now".
class NightTimeline extends StatelessWidget {
  const NightTimeline({super.key, required this.night, required this.nowJd});

  final Map<String, dynamic> night;
  final double nowJd;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        width: double.infinity,
        child: CustomPaint(painter: _TimelinePainter(night, nowJd)),
      );
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter(this.night, this.nowJd);

  final Map<String, dynamic> night;
  final double nowJd;

  @override
  void paint(Canvas canvas, Size size) {
    final samples = [for (final s in (night['samples'] as List? ?? const [])) (s as Map).cast<String, dynamic>()];
    if (samples.length < 2) return;
    final t0 = (samples.first['jdUt'] as num).toDouble();
    final t1 = (samples.last['jdUt'] as num).toDouble();
    double x(double jd) => (jd - t0) / (t1 - t0) * size.width;
    const barH = 30.0;
    final bar = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, barH), const Radius.circular(8));
    canvas.save();
    canvas.clipRRect(bar);
    for (var i = 0; i < samples.length - 1; i++) {
      final a = x((samples[i]['jdUt'] as num).toDouble());
      final b = x((samples[i + 1]['jdUt'] as num).toDouble());
      canvas.drawRect(Rect.fromLTRB(a, 0, b + 0.5, barH),
          Paint()..color = skyColorFor((samples[i]['sunAlt'] as num).toDouble()));
    }
    canvas.restore();
    canvas.drawRRect(bar, Paint()
      ..style = PaintingStyle.stroke
      ..color = _line);

    void band(double top, Color color, bool Function(Map<String, dynamic>) on) {
      for (var i = 0; i < samples.length - 1; i++) {
        if (!on(samples[i])) continue;
        final a = x((samples[i]['jdUt'] as num).toDouble());
        final b = x((samples[i + 1]['jdUt'] as num).toDouble());
        canvas.drawRect(Rect.fromLTRB(a, top, b + 0.5, top + 6), Paint()..color = color);
      }
    }

    band(barH + 4, _moonSilver.withValues(alpha: 0.85), (s) => (s['moonAlt'] as num) > 0.125);
    final core = [for (final w in ((night['milkyWay'] as Map?)?['windows'] as List? ?? const [])) (w as Map)];
    for (final w in core) {
      final a = x((w['startJd'] as num).toDouble());
      final b = x((w['endJd'] as num).toDouble());
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(a, barH + 12, b, barH + 18), const Radius.circular(3)),
          Paint()..color = _coreGold);
    }
    if (nowJd > t0 && nowJd < t1) {
      final nx = x(nowJd);
      canvas.drawLine(Offset(nx, -2), Offset(nx, barH + 2), Paint()
        ..color = _starlight
        ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter old) => old.night != night || old.nowJd != nowJd;
}
