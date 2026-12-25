import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../planetarium/actual_sky_frame.dart' show constellationRing;
import '../services/user_location_service.dart';
import '../theme.dart';
import 'chart_wheel_painter.dart';

/// Wheel modes a slot can show. Transits, progressions and solar returns
/// follow the shared timeline.
const List<String> kMultiWheelModes = ['natal', 'transits', 'progressed', 'solar_return'];

String _modeLabel(AppLocalizations l, String mode) => switch (mode) {
      'transits' => l.featMwModeTransits,
      'progressed' => l.featMwModeProgressed,
      'solar_return' => l.featMwModeSolarReturn,
      _ => l.featMwModeNatal,
    };

const List<int> kMultiWheelLayouts = [1, 2, 3, 4, 6];

Map<String, dynamic>? _analysisIsolate(Map<String, dynamic> req) =>
    ParabolaBridge().getChartAnalysis(
      jdUt: (req['jd'] as num).toDouble(),
      lat: (req['lat'] as num).toDouble(),
      lon: (req['lon'] as num).toDouble(),
      hsys: req['hsys'] as String,
      siderealAyanamsa: req['aya'] as int?,
      chartOptions: req['sky'] == true ? const {'zodiacMode': 'actual_sky'} : null,
    );

class _Source {
  final String key;
  final String label;
  final double jd;
  final double lat;
  final double lon;
  final String hsys;
  final int? aya;
  final bool hasLocation;

  /// Placed in the real constellations instead of a zodiac of signs.
  final bool sky;
  final Map<String, dynamic> viewArgs;

  const _Source({
    required this.key,
    required this.label,
    required this.jd,
    required this.lat,
    required this.lon,
    required this.hsys,
    this.aya,
    this.hasLocation = true,
    this.sky = false,
    this.viewArgs = const {},
  });
}

class _Slot {
  String sourceKey;
  String mode;
  _Slot(this.sourceKey, this.mode);
}

/// What a slot's wheel draws: the main chart plus an optional outer ring.
class _WheelData {
  final Map<String, dynamic> analysis;
  final List<Map<String, dynamic>> outer;
  final double shownJd;
  const _WheelData(this.analysis, this.outer, this.shownJd);
}

class MultiWheelWorkspaceScreen extends StatefulWidget {
  const MultiWheelWorkspaceScreen({super.key});

  @override
  State<MultiWheelWorkspaceScreen> createState() =>
      _MultiWheelWorkspaceScreenState();
}

class _MultiWheelWorkspaceScreenState extends State<MultiWheelWorkspaceScreen> {
  static const double _span = 366; // slider reach, days either side of anchor

  int _layout = 4;
  final List<_Slot> _slots = [];
  List<_Source> _sources = const [];
  final Map<int, _WheelData?> _data = {};
  final Map<int, int> _gen = {};
  final Map<String, Future<Map<String, dynamic>?>> _natal = {};
  double _jd = nowUtcJd();
  late double _anchorJd = _jd;
  bool _timeBusy = false;
  bool _timeDirty = false;

  bool _followsTime(int i) => _slots[i].mode != 'natal';

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  void _loadSources() {
    final loc = UserLocationService.instance.currentLocation;
    final defs = AppThemeController.instance.defaultChartSettings;
    final hsys = defs.houseSystem;
    final skyDefault = defs.zodiacMode == 'actual_sky';
    final sources = <_Source>[];
    if (ParabolaBridge.isAvailable) {
      final cases = ParabolaBridge().listCases()
        ..sort((a, b) => '${b['updatedUtc'] ?? ''}'
            .compareTo('${a['updatedUtc'] ?? ''}'));
      for (final c in cases) {
        final pc = (c['primaryChart'] as Map?)?.cast<String, dynamic>();
        final jd = (pc?['jdUt'] as num?)?.toDouble();
        if (pc == null || jd == null || pc['datePrecision'] == 'year_only') {
          continue;
        }
        final hasLoc = pc['locationKnown'] == true && pc['lat'] != null;
        final title = (c['title'] as String?) ?? (pc['label'] as String?) ?? 'Chart';
        final lat = (pc['lat'] as num?)?.toDouble() ?? loc.lat;
        final lon = (pc['lon'] as num?)?.toDouble() ?? loc.lon;
        final h = (pc['hsys'] as String?) ?? hsys;
        final aya = (pc['siderealAyanamsa'] as num?)?.toInt();
        final own = pc['zodiacMode'] as String?;
        final sky = own == null ? skyDefault && aya == null : own == 'actual_sky';
        sources.add(_Source(
          key: '${c['id']}/${pc['id']}',
          label: title,
          jd: jd,
          lat: lat,
          lon: lon,
          hsys: h,
          aya: aya,
          hasLocation: hasLoc,
          sky: sky,
          viewArgs: {
            'label': title,
            'caseId': c['id'],
            'caseTitle': c['title'],
            'chartId': pc['id'],
            'jd_ut': jd,
            'lat': lat,
            'lon': lon,
            'hsys': h,
            'hasLocation': hasLoc,
            'location': pc['locationName'] ?? '',
            'siderealAyanamsa': ?aya,
            'zodiacMode': ?own,
          },
        ));
      }
    }
    // Always offer the sky here and now, so the workspace works before any chart is saved.
    sources.add(_Source(
      key: 'live',
      label: 'Here & Now',
      jd: _jd,
      lat: loc.lat,
      lon: loc.lon,
      hsys: hsys,
      sky: skyDefault,
      viewArgs: {
        'label': 'Here & Now',
        'jd_ut': _jd,
        'lat': loc.lat,
        'lon': loc.lon,
        'hsys': hsys,
        'location': loc.locationName,
      },
    ));
    _sources = sources;
    const modes = ['natal', 'transits', 'progressed', 'solar_return', 'natal', 'transits'];
    for (var i = 0; i < 6; i++) {
      final src = sources[i >= 4 && sources.length > 2 ? 1 : 0];
      _slots.add(_Slot(src.key, modes[i]));
    }
    for (var i = 0; i < 6; i++) {
      _loadSlot(i);
    }
  }

  _Source _sourceFor(int i) => _sources.firstWhere(
        (s) => s.key == _slots[i].sourceKey,
        orElse: () => _sources.first,
      );

  Future<Map<String, dynamic>?> _analysis(_Source s, double jd) =>
      compute(_analysisIsolate, {
        'jd': jd,
        'lat': s.lat,
        'lon': s.lon,
        'hsys': s.hasLocation ? s.hsys : 'W',
        'aya': s.aya,
        'sky': s.sky,
      });

  static List<Map<String, dynamic>> _planets(Object? raw) =>
      ((raw as List?) ?? const [])
          .whereType<Map>()
          .map((m) {
            final p = m.cast<String, dynamic>();
            return {...p, 'glyph': p['glyph'] ?? bodyGlyph('${p['name'] ?? ''}')};
          })
          .toList();

  Future<void> _loadSlot(int i) async {
    if (!ParabolaBridge.isAvailable) return;
    final gen = (_gen[i] ?? 0) + 1;
    _gen[i] = gen;
    final s = _sourceFor(i);
    final mode = _slots[i].mode;
    final jd = _jd;
    _WheelData? data;
    try {
      final natal =
          await _natal.putIfAbsent(s.key, () => _analysis(s, s.jd));
      if (natal != null) {
        switch (mode) {
          case 'transits':
            final sky = await _analysis(s, jd);
            data = _WheelData(natal, _planets(sky?['planets']), jd);
          case 'progressed':
            final prog = await ParabolaBridge().getSecondaryProgression(
              birthJdUt: s.jd,
              targetJdUt: jd,
              lat: s.lat,
              lon: s.lon,
              hsys: s.hsys,
              siderealAyanamsa: s.aya,
            );
            final chart = (prog['chart'] as Map?)?.cast<String, dynamic>();
            data = _WheelData(natal, _planets(chart?['planets']), jd);
          case 'solar_return':
            // The latest return on or before the shared moment.
            final ret = await ParabolaBridge().getPlanetaryReturn(
              birthJdUt: s.jd,
              afterJdUt: jd - 366,
              lat: s.lat,
              lon: s.lon,
              bodyId: 0,
              hsys: s.hsys,
              // In the actual sky the Sun returns to its place among the stars, not to the
              // equinox: 18 is the J2000 frame, which only precession separates from the tropical.
              siderealAyanamsa: s.sky ? 18 : s.aya,
            );
            final report = (ret['report'] as Map?)?.cast<String, dynamic>();
            final retJd = (report?['returnJdUt'] as num?)?.toDouble();
            final sr = retJd == null ? null : await _analysis(s, retJd);
            if (sr != null) data = _WheelData(sr, const [], retJd!);
          default:
            data = _WheelData(natal, const [], s.jd);
        }
      }
    } catch (_) {
      data = null;
    }
    if (!mounted || _gen[i] != gen) return;
    setState(() => _data[i] = data);
  }

  /// Recasts every time-following slot; drags that arrive mid-cast are
  /// coalesced into one more pass instead of queuing a cast per frame.
  Future<void> _refreshTimeSlots() async {
    if (_timeBusy) {
      _timeDirty = true;
      return;
    }
    _timeBusy = true;
    try {
      do {
        _timeDirty = false;
        await Future.wait([
          for (var i = 0; i < _layout; i++)
            if (_followsTime(i)) _loadSlot(i),
        ]);
      } while (_timeDirty && mounted);
    } finally {
      _timeBusy = false;
    }
  }

  void _setJd(double jd, {bool announce = false}) {
    setState(() {
      _jd = jd;
      if ((_jd - _anchorJd).abs() > _span) _anchorJd = _jd;
    });
    if (announce) announceForAccessibility(context, _dateText(jd));
    _refreshTimeSlots();
  }

  void _step(String unit, int dir) {
    final dt = jdToUtcDateTime(_jd);
    DateTime next;
    switch (unit) {
      case 'hour':
        next = dt.add(Duration(hours: dir));
      case 'day':
        next = dt.add(Duration(days: dir));
      case 'month':
        next = DateTime.utc(dt.year, dt.month + dir, dt.day, dt.hour, dt.minute);
      default:
        next = DateTime.utc(dt.year + dir, dt.month, dt.day, dt.hour, dt.minute);
    }
    _setJd(utcDateTimeToJd(next), announce: true);
  }

  void _resetNow() {
    final now = nowUtcJd();
    setState(() => _anchorJd = now);
    _setJd(now, announce: true);
  }

  /// The moment a slot shows: birth for natal, the found return for solar
  /// returns, otherwise the shared moment (shown at once, before the recast lands).
  double _slotJd(int i) => switch (_slots[i].mode) {
        'natal' => _sourceFor(i).jd,
        'solar_return' => _data[i]?.shownJd ?? _jd,
        _ => _jd,
      };

  String _dateText(double jd) => formatJdUtc(jd, includeSeconds: false);

  AppLocalizations get _l => l10nOf(context);

  /// The live source's label follows the app language; chart titles are user data.
  String _labelOf(_Source s) => s.key == 'live' ? _l.featMwHereNow : s.label;

  String _summary(int i) {
    final l = _l;
    final s = _sourceFor(i);
    final mode = _modeLabel(l, _slots[i].mode);
    final d = _data[i];
    if (d == null) return l.featMwNotCast(_labelOf(s), mode, _dateText(_jd));
    final planets = _planets(d.analysis['planets']);
    String pos(String name) {
      final p = planets.where((p) => p['name'] == name).firstOrNull;
      final lon = (p?['lon'] as num?)?.toDouble();
      if (p?['constellation'] case final Map c) return l.skyBodyIn(localizeAstroName(l, name), '${c['name']}');
      return lon == null ? '' : localizeAstroPhrase(l, '$name ${formatSignDms(lon, includeSeconds: false)}');
    }

    final asc = (d.analysis['asc'] as num?)?.toDouble();
    final cusps = (d.analysis['cusps'] as List?) ?? const [];
    final parts = [
      pos('Sun'),
      pos('Moon'),
      if (asc != null && cusps.length > 1)
        localizeAstroPhrase(l,
            'Ascendant ${s.sky ? formatChartDegreeLabel(asc, absolute: true) : formatSignDms(asc, includeSeconds: false)}'),
    ].where((p) => p.isNotEmpty).join(', ');
    return l.featMwSummary(_labelOf(s), mode, _dateText(_slotJd(i)), parts);
  }

  void _open(int i) {
    final s = _sourceFor(i);
    final d = _data[i];
    final mode = _slots[i].mode;
    final args = Map<String, dynamic>.from(s.viewArgs)..['label'] = _labelOf(s);
    if (mode == 'transits') {
      args['biwheelOuterChart'] = {
        'label': _l.featMwModeTransits,
        'chartData': {'jdUt': _jd, 'lat': s.lat, 'lon': s.lon, 'hsys': s.hsys},
      };
    } else if (mode == 'progressed' && d != null) {
      args['biwheelOuterChart'] = {'label': _l.featMwModeProgressed, 'planets': d.outer};
    } else if (mode == 'solar_return' && d != null) {
      args
        ..remove('chartId')
        ..['jd_ut'] = d.shownJd
        ..['label'] = _l.featMwSolarReturnTitle(_labelOf(s));
    }
    Navigator.pushNamed(context, '/chart_view', arguments: args);
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 420;
    final picker = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SegmentedButton<int>(
        key: const Key('multi_wheel_layout_picker'),
        showSelectedIcon: false,
        segments: [
          for (final n in kMultiWheelLayouts)
            ButtonSegment(
              value: n,
              label: Text('$n', key: Key('multi_wheel_layout_$n')),
              tooltip: _l.featMwWheels(n),
            ),
        ],
        selected: {_layout},
        onSelectionChanged: (v) {
          final prev = _layout;
          setState(() => _layout = v.first);
          for (var i = prev; i < _layout; i++) {
            _loadSlot(i);
          }
        },
      ),
    );
    return Scaffold(
      key: const Key('multi_wheel_workspace_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(_l.featMwTitle),
        actions: [
          PrintButton(
            key: const Key('multi_wheel_print_btn'),
            size: 20,
            job: (l) => PrintJob(title: l.featMwTitle, subtitle: _dateText(_jd), sections: [
              for (var i = 0; i < _layout; i++)
                if (_data[i] case final d?)
                  PrintSection('${_labelOf(_sourceFor(i))} · ${_modeLabel(l, _slots[i].mode)}', [
                    PrintHeading('${_labelOf(_sourceFor(i))} · ${_modeLabel(l, _slots[i].mode)}'),
                    analysisWheel(
                      l,
                      d.analysis,
                      outer: d.outer.isEmpty ? null : {'planets': d.outer},
                      hasHouses: _sourceFor(i).hasLocation,
                      caption: _dateText(_slotJd(i)),
                      // Two wheels to a page.
                      maxHeight: _layout == 1 ? 0.72 : 0.46,
                    ),
                  ]),
            ]),
          ),
          if (!narrow) picker,
        ],
        // Beside Print it would not fit a phone's bar.
        bottom: narrow ? PreferredSize(preferredSize: const Size.fromHeight(52), child: picker) : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildScrubber(),
            Expanded(child: _buildGrid()),
          ],
        ),
      ),
    );
  }

  Widget _buildScrubber() {
    final date = _dateText(_jd);
    final l = _l;
    final unitNames = {'hour': l.featMwUnitHour, 'day': l.featMwUnitDay, 'month': l.featMwUnitMonth, 'year': l.featMwUnitYear};
    Widget step(String unit, String short) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('multi_wheel_back_$unit'),
              tooltip: l.featMwBackOne(unitNames[unit]!),
              icon: Icon(PIcons.chevron_left_rounded, color: AppTheme.text),
              onPressed: () => _step(unit, -1),
            ),
            Text(short, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            IconButton(
              key: Key('multi_wheel_forward_$unit'),
              tooltip: l.featMwForwardOne(unitNames[unit]!),
              icon: Icon(PIcons.chevron_right_rounded, color: AppTheme.text),
              onPressed: () => _step(unit, 1),
            ),
          ],
        );
    return Material(
      color: AppTheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    label: l.featMwSharedMoment(date),
                    excludeSemantics: true,
                    child: Text(
                      date,
                      key: const Key('multi_wheel_date_label'),
                      style: TextStyle(
                          color: AppTheme.text, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('multi_wheel_now'),
                  onPressed: _resetNow,
                  child: Text(l.featNow),
                ),
              ],
            ),
            Slider(
              key: const Key('multi_wheel_scrubber'),
              min: -_span,
              max: _span,
              value: (_jd - _anchorJd).clamp(-_span, _span),
              label: date,
              activeColor: AppTheme.primary,
              inactiveColor: AppTheme.border,
              semanticFormatterCallback: (v) => _dateText(_anchorJd + v),
              onChanged: (v) => _setJd(_anchorJd + v),
              onChangeEnd: (v) =>
                  announceForAccessibility(context, _dateText(_anchorJd + v)),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              children: [
                step('hour', l.featMwHour),
                step('day', l.featMwDay),
                step('month', l.featMwMonth),
                step('year', l.featMwYear),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGrid() {
    return LayoutBuilder(builder: (context, c) {
      final n = _layout;
      final cols = c.maxWidth < 600
          ? 1
          : c.maxWidth < 900
              ? math.min(2, n)
              : (n == 4 ? 2 : math.min(3, n));
      final rows = (n / cols).ceil();
      final cellW = (c.maxWidth - 8) / cols;
      // Fit the grid to the screen when wheels stay readable; otherwise scroll.
      final cellH = cols == 1
          ? cellW + 56
          : math.max((c.maxHeight - 8) / rows, 260.0);
      return SingleChildScrollView(
        key: const Key('multi_wheel_grid'),
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            for (var r = 0; r < rows; r++)
              SizedBox(
                height: cellH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var col = 0; col < cols; col++)
                      SizedBox(
                        width: cellW,
                        child: r * cols + col < n
                            ? _buildSlot(r * cols + col)
                            : null,
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    });
  }

  Widget _buildSlot(int i) {
    final slot = _slots[i];
    final d = _data[i];
    final dateJd = _slotJd(i);
    return Card(
      key: Key('multi_wheel_slot_$i'),
      color: AppTheme.surface,
      margin: const EdgeInsets.all(4),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    key: Key('multi_wheel_chart_$i'),
                    isExpanded: true,
                    isDense: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: AppTheme.surface,
                    value: _sourceFor(i).key,
                    style: TextStyle(color: AppTheme.text, fontSize: 13),
                    items: [
                      for (final s in _sources)
                        DropdownMenuItem(
                          value: s.key,
                          child: Text(_labelOf(s), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => slot.sourceKey = v);
                      _loadSlot(i);
                    },
                  ),
                ),
                const SizedBox(width: 6),
                // A tight grid cell: very large text scales the mode picker down to fit.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DropdownButton<String>(
                      key: Key('multi_wheel_mode_$i'),
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      dropdownColor: AppTheme.surface,
                      value: slot.mode,
                      style: TextStyle(color: AppTheme.primary, fontSize: 13),
                      items: [
                        for (final m in kMultiWheelModes)
                          DropdownMenuItem(value: m, child: Text(_modeLabel(_l, m))),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => slot.mode = v);
                        _loadSlot(i);
                      },
                    ),
                  ),
                ),
              ],
            ),
            Text(
              _dateText(dateJd),
              key: Key('multi_wheel_slot_date_$i'),
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
            const SizedBox(height: 4),
            Expanded(child: _buildWheel(i, d)),
          ],
        ),
      ),
    );
  }

  Widget _buildWheel(int i, _WheelData? d) {
    final defs = AppThemeController.instance.defaultChartSettings;
    return LayoutBuilder(builder: (context, c) {
      final dim = math.max(0.0, math.min(c.maxWidth, c.maxHeight));
      Widget child;
      if (d == null) {
        child = Center(
          child: Text(
            ParabolaBridge.isAvailable ? _l.featCasting : _l.featEngineUnavailable,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
        );
      } else {
        final a = d.analysis;
        final cusps = ((a['cusps'] as List?) ?? const [])
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList();
        final aspects = ((a['aspects'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
        child = CustomPaint(
          key: Key('multi_wheel_paint_$i'),
          size: Size(dim, dim),
          painter: ChartWheelPainter(
            _planets(a['planets']),
            cusps,
            aspects: aspects,
            outerPlanets: d.outer,
            ascOverride:
                cusps.length > 1 ? (a['asc'] as num?)?.toDouble() ?? 0.0 : 0.0,
            mcOverride:
                cusps.length > 1 ? (a['mc'] as num?)?.toDouble() ?? 270.0 : 270.0,
            drawInnerPlanetGlyphs: true,
            showLots: false,
            showDegreeIndicators: false,
            wheelOrientation: defs.wheelOrientation,
            wheelRotationOffsetDeg: defs.wheelRotationOffsetDeg,
            clockwise: defs.wheelDirection == 'clockwise',
            zodiacRingStyle: defs.zodiacRingStyle,
            constellations: a['framework'] == 'actual_sky' ? constellationRing((a['jdUt'] as num).toDouble()) : null,
          ),
        );
      }
      return Semantics(
        button: true,
        label: _summary(i),
        excludeSemantics: true,
        child: InkWell(
          key: Key('multi_wheel_tap_$i'),
          onTap: () => _open(i),
          customBorder: const CircleBorder(),
          child: Center(child: SizedBox.square(dimension: dim, child: child)),
        ),
      );
    });
  }
}
