import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../services/feature_route_dispatcher.dart';
import '../theme.dart';
import '../utils/civil_time.dart';
import '../widgets/chart_context_selector_bar.dart' show ChartContextSelectorBar, ResolvedChartContext, resolveSmartChartFallback;

enum ProgressionTechnique {
  secondary,
  solarArc,
  tertiary,
  minor;

  String shortName(AppLocalizations l) => switch (this) {
        secondary => l.progSecondary,
        solarArc => l.progSolarArc,
        tertiary => l.progTertiary,
        minor => l.progMinor,
      };

  String fullName(AppLocalizations l) => switch (this) {
        secondary => l.progSecondaryFull,
        solarArc => l.progSolarArcFull,
        tertiary => l.progTertiaryFull,
        minor => l.progMinorFull,
      };

  String help(AppLocalizations l) => switch (this) {
        secondary => l.progSecondaryHelp,
        solarArc => l.progSolarArcHelp,
        tertiary => l.progTertiaryHelp,
        minor => l.progMinorHelp,
      };

  /// Days of ephemeris motion per year of life; solar arc has none (it moves
  /// every point by one arc).
  double? get daysPerYear => switch (this) {
        secondary => 1,
        solarArc => null,
        tertiary || minor => kTropicalYear / 27.321661,
      };
}

const double kTropicalYear = 365.2422;

/// Contacts are listed within this orb, the usual one for progressions.
const double kProgressionOrb = 1.0;

const List<(String, double)> _aspects = [
  ('Conjunction', 0),
  ('Sextile', 60),
  ('Square', 90),
  ('Trine', 120),
  ('Opposition', 180),
];

/// Aspects from progressed or directed points to natal ones. Points that have
/// moved less than the orb are left out: their "contacts" are only the natal
/// aspects, still there.
List<JsonMap> progressedContacts(
  JsonMap natal,
  JsonMap progressed, {
  required ProgressionTechnique technique,
  bool hasHouses = true,
}) {
  double? lon(Object? v) => (v as num?)?.toDouble();
  double turn(double d) => (d + 540) % 360 - 180;
  final rate = technique.daysPerYear;
  Map<String, (double, double?)> points(JsonMap c) => {
        if (hasHouses) ...{
          'Ascendant': (lon(c['asc']) ?? 0, null),
          'Midheaven': (lon(c['mc']) ?? 0, null),
        },
        for (final p in asMapList(c['planets'])) '${p['name']}': (lon(p['lon']) ?? 0, lon(p['speedLon'])),
      };
  final fixed = points(natal), moving = points(progressed);
  final out = <JsonMap>[];
  moving.forEach((a, m) {
    final from = fixed[a];
    if (from == null || turn(m.$1 - from.$1).abs() < kProgressionOrb) return;
    // Degrees per year of life: about one for anything moved by the arc.
    final perYear = rate == null ? 1.0 : (m.$2 ?? 1.0) * rate;
    fixed.forEach((b, n) {
      final sep = turn(m.$1 - n.$1);
      for (final (name, angle) in _aspects) {
        // Signed distance still to go, on whichever side the aspect falls.
        final off = [sep - angle, sep + angle].map(turn).reduce((x, y) => x.abs() <= y.abs() ? x : y);
        if (off.abs() > kProgressionOrb) continue;
        out.add({
          'bodyA': a,
          'bodyB': b,
          'aspectName': name,
          'orbDeg': off.abs(),
          'isApplying': off * perYear < 0,
          // Straight-line estimate; only offered where motion is quick enough for it to mean something.
          if (perYear.abs() > 0.2) 'yearsToExact': -off / perYear,
        });
        break;
      }
    });
  });
  return out..sort((x, y) => (x['orbDeg'] as double).compareTo(y['orbDeg'] as double));
}

/// Secondary progressions, solar arc, tertiary and minor progressions in one
/// place: natal chart inside, moved chart outside, for any date of the life.
class ProgressionsScreen extends StatefulWidget {
  const ProgressionsScreen({super.key});

  @override
  State<ProgressionsScreen> createState() => _ProgressionsScreenState();
}

class _ProgressionsScreenState extends State<ProgressionsScreen> {
  ResolvedChartContext? _ctx;
  bool _hasHouses = true;
  ProgressionTechnique _technique = ProgressionTechnique.secondary;
  double _jd = nowUtcJd();

  JsonMap? _natal;
  JsonMap? _moved;
  List<JsonMap> _contacts = const [];
  List<JsonMap> _lunations = const [];
  String? _error;
  bool _busy = false, _dirty = false;

  AppLocalizations get _l => l10nOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctx != null) return;
    final raw = ModalRoute.of(context)?.settings.arguments;
    if (raw is Map) {
      _technique = ProgressionTechnique.values.asNameMap()[raw['technique']] ?? _technique;
      _jd = (raw['targetJdUt'] as num?)?.toDouble() ?? _jd;
    }
    _setChart(resolveSmartChartFallback(routeArgs: raw));
  }

  void _setChart(ResolvedChartContext ctx) {
    _ctx = ctx;
    _hasHouses = ctx.hasLocation && !_timeUnknown(ctx);
    _natal = _moved = null;
    _lunations = const [];
    _load();
  }

  /// A saved chart cast for noon because its time is unknown has no real angles.
  bool _timeUnknown(ResolvedChartContext c) {
    if (c.caseId == null || c.chartId == null || !ParabolaBridge.isAvailable) return false;
    try {
      final ch = asMapList(ParabolaBridge().getCase(c.caseId!)?['charts']).where((x) => x['id'] == c.chartId).firstOrNull;
      return ch != null && (ch['timeType'] ?? 'EXACT') != 'EXACT';
    } catch (_) {
      return false;
    }
  }

  double get _age => (_jd - _ctx!.jdUt) / kTropicalYear;

  /// Recalculates. Steps that arrive while one runs are folded into a single
  /// further pass, so dragging the slider never queues up work.
  Future<void> _load() async {
    if (!ParabolaBridge.isAvailable) return;
    if (_busy) {
      _dirty = true;
      return;
    }
    _busy = true;
    try {
      do {
        _dirty = false;
        final c = _ctx!, jd = _jd, technique = _technique;
        try {
          final bridge = ParabolaBridge();
          final natal = _natal ??
              bridge.getChartAnalysis(
                jdUt: c.jdUt,
                lat: c.lat,
                lon: c.lon,
                hsys: c.hsys,
                siderealAyanamsa: c.siderealAyanamsa,
              );
          final res = technique == ProgressionTechnique.solarArc
              ? await bridge.getSolarArcDirections(
                  birthJdUt: c.jdUt, targetJdUt: jd, lat: c.lat, lon: c.lon, hsys: c.hsys, siderealAyanamsa: c.siderealAyanamsa)
              : await bridge.getSecondaryProgression(
                  birthJdUt: c.jdUt,
                  targetJdUt: jd,
                  lat: c.lat,
                  lon: c.lon,
                  hsys: c.hsys,
                  siderealAyanamsa: c.siderealAyanamsa,
                  rate: technique.name,
                  angles: 'solar_arc',
                );
          final moved = (res['chart'] as Map?)?.cast<String, dynamic>();
          if (natal == null || moved == null) throw StateError('${res['error'] ?? ''}');
          final lunations = _lunations.isNotEmpty
              ? _lunations
              : asMapList((await bridge.getProgressedLunations(birthJdUt: c.jdUt, spanYears: 100))['events']);
          // The core gives tropical longitudes; they would be wrong beside a sidereal chart.
          if (c.siderealAyanamsa != null) {
            for (final e in lunations) {
              e.remove('moonLonDeg');
            }
          }
          if (!mounted) return;
          if (!identical(c, _ctx)) {
            _dirty = true; // another chart was chosen meanwhile
            continue;
          }
          setState(() {
            _natal = natal;
            _moved = moved;
            _lunations = lunations;
            _contacts = progressedContacts(natal, moved, technique: technique, hasHouses: _hasHouses);
            _error = null;
          });
        } catch (e) {
          if (!mounted) return;
          setState(() => _error = _l.progFailed(e is StateError ? e.message : '$e'));
        }
      } while (_dirty && mounted);
    } finally {
      _busy = false;
    }
  }

  void _goTo(double jd, {bool announce = true}) {
    setState(() => _jd = jd);
    if (announce) announceForAccessibility(context, '${_date(jd)}. ${_l.progAgeValue(_age.toStringAsFixed(1))}');
    _load();
  }

  void _step({int years = 0, int months = 0}) {
    final d = jdToUtcDateTime(_jd);
    _goTo(utcDateTimeToJd(DateTime.utc(d.year + years, d.month + months, d.day, d.hour, d.minute)));
  }

  Future<void> _pickDate() async {
    final first = DateTime(1), now = jdToUtcDateTime(_jd);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year, now.month, now.day),
      firstDate: first,
      lastDate: DateTime(math.max(2200, now.year + 1)),
    );
    if (picked != null && mounted) {
      _goTo(utcDateTimeToJd(DateTime.utc(picked.year, picked.month, picked.day, 12)));
    }
  }

  String _date(double jd) => formatJdDay(jd);

  List<(String, String)> _facts(AppLocalizations l) {
    final c = _ctx!, rate = _technique.daysPerYear;
    final natalSun = _sun(_natal), movedSun = _sun(_moved);
    return [
      (l.featMwModeNatal, formatChartMoment(c.jdUt, lat: c.lat, lon: c.lon, hasLocation: c.hasLocation, weekday: false)),
      (l.progDate, _date(_jd)),
      (l.toolObsAge, _age.toStringAsFixed(2)),
      if (rate != null)
        (l.progProgressedDay, formatJdUtc(c.jdUt + _age * rate, includeSeconds: false))
      else if (natalSun != null && movedSun != null)
        (l.progArc, '${((movedSun - natalSun) % 360).toStringAsFixed(2)}°'),
    ];
  }

  double? _sun(JsonMap? chart) =>
      (asMapList(chart?['planets']).where((p) => p['name'] == 'Sun').firstOrNull?['lon'] as num?)?.toDouble();

  void _openInChart() {
    Navigator.pushNamed(context, '/chart_view', arguments: {
      ..._ctx!.toChartArgs(),
      'jd_ut': _ctx!.jdUt,
      'biwheelOuterChart': {
        'label': '${_technique.fullName(_l)} · ${_date(_jd)}',
        'planets': [
          for (final p in asMapList(_moved?['planets'])) {...p, 'glyph': bodyGlyph('${p['name']}')},
        ],
      },
    });
  }

  void _openFeature(String id) {
    final c = _ctx!;
    FeatureRouteDispatcher.dispatch(context, id,
        jdUt: c.jdUt, lat: c.lat, lon: c.lon, hsys: c.hsys, ayanamsa: c.siderealAyanamsa, chartName: c.displayTitle);
  }

  @override
  Widget build(BuildContext context) {
    final l = _l, ready = _natal != null && _moved != null;
    return Scaffold(
      key: const Key('progressions_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Text(l.progTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (ready) ...[
            IconButton(
              key: const Key('progressions_open_chart_btn'),
              tooltip: l.progOpenInChart,
              icon: Icon(PIcons.donut_large_rounded, size: 20, color: AppTheme.secondary),
              onPressed: _openInChart,
            ),
            PrintButton(
              key: const Key('progressions_print_btn'),
              size: 20,
              job: (l) => progressionJob(
                l,
                title: [_ctx!.displayTitle, _technique.fullName(l)].join(' — '),
                subtitle: _technique.help(l),
                facts: _facts(l),
                natal: _natal!,
                progressed: _moved!,
                progressedLabel: _technique.shortName(l),
                outerLabel: _technique.fullName(l),
                contacts: _contacts,
                lunations: _lunations,
                date: _date,
                lunationJd: (age) => _ctx!.jdUt + age * kTropicalYear,
                hasHouses: _hasHouses,
                directed: _technique == ProgressionTechnique.solarArc,
              ),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            ChartContextSelectorBar(current: _ctx!, onContextChanged: (c) => setState(() => _setChart(c))),
            Expanded(
              child: LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 900;
                final wheel = _wheel(l, wide ? math.min(box.maxWidth * 0.5, box.maxHeight - 24) : math.min(box.maxWidth - 24, 560));
                final details = _details(l);
                if (wide) {
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.all(12), child: wheel),
                    Expanded(
                      child: ListView(padding: const EdgeInsets.fromLTRB(4, 12, 16, 32), children: [_controls(l), ...details]),
                    ),
                  ]);
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                  children: [_controls(l), const SizedBox(height: 12), Center(child: wheel), ...details],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls(AppLocalizations l) {
    Widget step(String key, String tip, IconData icon, VoidCallback go) => IconButton(
          key: Key(key),
          tooltip: tip,
          icon: Icon(icon, color: AppTheme.text),
          onPressed: go,
        );
    final limit = math.max(100.0, _age.ceilToDouble());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<ProgressionTechnique>(
            key: const Key('progressions_technique'),
            showSelectedIcon: false,
            segments: [
              for (final t in ProgressionTechnique.values)
                ButtonSegment(value: t, label: Text(t.shortName(l), key: Key('progressions_${t.name}')), tooltip: t.fullName(l)),
            ],
            selected: {_technique},
            onSelectionChanged: (v) {
              setState(() => _technique = v.first);
              _load();
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(_technique.help(l), style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
        Row(
          children: [
            step('progressions_year_back', l.progAYearBack, PIcons.keyboard_double_arrow_left_rounded, () => _step(years: -1)),
            step('progressions_month_back', l.progAMonthBack, PIcons.chevron_left_rounded, () => _step(months: -1)),
            Expanded(
              child: TextButton(
                key: const Key('progressions_date_btn'),
                onPressed: _pickDate,
                child: Text(
                  [_date(_jd), l.progAgeValue(_age.toStringAsFixed(1))].join(' · '),
                  textAlign: TextAlign.center,
                  semanticsLabel: [l.progPickDate, _date(_jd), l.progAgeValue(_age.toStringAsFixed(1))].join('. '),
                  style: TextStyle(color: AppTheme.primaryText, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            step('progressions_month_on', l.progAMonthOn, PIcons.chevron_right_rounded, () => _step(months: 1)),
            step('progressions_year_on', l.progAYearOn, PIcons.keyboard_double_arrow_right_rounded, () => _step(years: 1)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Slider.adaptive(
                key: const Key('progressions_age_slider'),
                value: _age.clamp(0.0, limit),
                max: limit,
                semanticFormatterCallback: (v) => l.progAgeValue(v.toStringAsFixed(1)),
                onChanged: (v) => _goTo(_ctx!.jdUt + v * kTropicalYear, announce: false),
              ),
            ),
            TextButton(
              key: const Key('progressions_today_btn'),
              onPressed: () => _goTo(nowUtcJd()),
              child: Text(l.progToday),
            ),
          ],
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: AppTheme.error)),
        if (!_hasHouses) Text(l.progNoHouses, style: TextStyle(color: AppTheme.warning, fontSize: 12.5)),
      ],
    );
  }

  Widget _wheel(AppLocalizations l, double size) {
    if (_natal == null || _moved == null) {
      return SizedBox.square(
        dimension: math.max(0, size),
        child: Center(child: _error == null ? const CircularProgressIndicator.adaptive() : const SizedBox.shrink()),
      );
    }
    return Semantics(
      image: true,
      label: [l.printWheelLabel, l.printBiwheelCaption(_technique.fullName(l))].join('. '),
      child: CustomPaint(
        key: const Key('progressions_wheel'),
        size: Size.square(math.max(0, size)),
        painter: analysisWheelPainter(_natal!, outer: _moved, crossAspects: _contacts, hasHouses: _hasHouses),
      ),
    );
  }

  List<Widget> _details(AppLocalizations l) {
    if (_natal == null || _moved == null) return const [];
    final upcoming = _lunations
        .where((e) => ((e['ageYears'] as num?)?.toDouble() ?? -1) >= _age - 15)
        .take(3)
        .toList();
    return [
      _heading(l.progContacts),
      if (_contacts.isEmpty) Text(l.progNoContacts, style: TextStyle(color: AppTheme.textMuted)),
      for (final (i, c) in _contacts.indexed) _contactRow(l, i, c),
      _heading(l.printSecPositions),
      _positions(l),
      if (upcoming.isNotEmpty) ...[
        _heading(l.progLunations),
        for (final e in upcoming)
          _line(
            progressedLunationName(l, '${e['kind']}'),
            [
              _date(_ctx!.jdUt + (e['ageYears'] as num) * kTropicalYear),
              if (e['moonLonDeg'] case final num lon) formatSignDms(lon.toDouble(), includeSeconds: false),
            ].join(' · '),
          ),
      ],
      _heading(l.progRelated),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _link('profections', l.progProfections, () => _openFeature('profections_firdaria')),
          _link('primary', l.progPrimary, () => _openFeature('primary_directions')),
          _link('returns', l.progReturns, () => Navigator.pushNamed(context, '/observatory',
              arguments: _ctx!.toObservatoryArgs(featureId: 'progressions_solar_arc'))),
          _link('zr', l.progZr, () => Navigator.pushNamed(context, '/zr_view', arguments: _ctx!.toChartArgs())),
          _link('transits', l.progTransits, () => Navigator.pushNamed(context, '/timeline', arguments: {..._ctx!.toChartArgs(), 'jdUt': _jd})),
        ],
      ),
    ];
  }

  Widget _heading(String s) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Semantics(
          header: true,
          child: Text(s, style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _line(String a, String b, {Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: MergeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(a, style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600))),
              const SizedBox(width: 10),
              Expanded(child: Text(b, textAlign: TextAlign.end, style: TextStyle(color: AppTheme.textMuted))),
            ],
          ),
        ),
      );

  Widget _contactRow(AppLocalizations l, int i, JsonMap c) {
    String n(Object? v) => localizeAstroName(l, '$v');
    final years = c['yearsToExact'] as double?;
    return _line(
      '${n(c['bodyA'])} ${n(c['aspectName'])} ${n(c['bodyB'])}',
      [
        formatOrb(c['orbDeg'] as double),
        c['isApplying'] == true ? l.chartApplying : l.chartSeparating,
        if (years != null) l.progExactAround(formatMonthYear(jdToUtcDateTime(_jd + years * kTropicalYear))),
      ].join(' · '),
      key: Key('progressions_contact_$i'),
    );
  }

  Widget _positions(AppLocalizations l) {
    final head = TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700);
    final cell = TextStyle(color: AppTheme.text, fontSize: 13);
    Widget pad(Widget w) => Padding(padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3), child: w);
    return Table(
      key: const Key('progressions_positions'),
      columnWidths: {0: const FlexColumnWidth(1.1), if (_hasHouses) 3: const FlexColumnWidth(0.6)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(horizontalInside: BorderSide(color: AppTheme.border.withValues(alpha: 0.5))),
      children: [
        TableRow(children: [
          for (final h in [l.toolObsBody, l.featMwModeNatal, _technique.shortName(l), if (_hasHouses) l.progNatalHouse])
            pad(Text(h, style: head)),
        ]),
        for (final r in progressedRows(_natal!, _moved!, hasHouses: _hasHouses, directed: _technique == ProgressionTechnique.solarArc))
          TableRow(children: [
            pad(Text(localizeAstroName(l, r.name), style: cell.copyWith(fontWeight: FontWeight.w600))),
            pad(Text(signDegree(r.natal, rx: r.natalRx), style: cell)),
            pad(Text(signDegree(r.moved, rx: r.movedRx), style: cell)),
            if (_hasHouses) pad(Text(r.house?.toString() ?? '', style: cell)),
          ]),
      ],
    );
  }

  Widget _link(String id, String label, VoidCallback go) =>
      OutlinedButton(key: Key('progressions_link_$id'), onPressed: go, child: Text(label));
}
