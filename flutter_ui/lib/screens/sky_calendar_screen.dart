import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/export_file.dart';
import 'package:intl/intl.dart';

import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../utils/civil_time.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../widgets/case/case_sheets_view.dart' show julianDay;

/// RFC 5545 calendar of sky events: one all-UTC VEVENT per event, CRLF line ends.
/// UID and DTSTAMP come from the event itself so re-exports update rather than duplicate.
String buildSkyIcs(List<Map<String, dynamic>> events) {
  String esc(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,')
      .replaceAll('\n', '\\n');
  // shortcut: folds at 75 characters, not octets; fine for ASCII labels, upgrade if labels go non-Latin.
  String fold(String line) {
    if (line.length <= 75) return line;
    final parts = <String>[line.substring(0, 75)];
    for (var i = 75; i < line.length; i += 74) {
      parts.add(' ${line.substring(i, i + 74 > line.length ? line.length : i + 74)}');
    }
    return parts.join('\r\n');
  }

  String two(int v) => v.toString().padLeft(2, '0');
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//PARABOLA//Sky Calendar//EN',
    'CALSCALE:GREGORIAN',
  ];
  for (final e in events) {
    final jd = (e['jdUt'] as num).toDouble();
    final t = jdToUtc(jd);
    final stamp =
        '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
    final id = '${e['kind']}-${e['body']}-${jd.toStringAsFixed(5)}'.replaceAll(RegExp(r'[^A-Za-z0-9.\-]'), '_');
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:$id@parabola',
      'DTSTAMP:$stamp',
      'DTSTART:$stamp',
      fold('SUMMARY:${esc('${e['label'] ?? ''}')}'),
      'END:VEVENT',
    ]);
  }
  lines.add('END:VCALENDAR');
  return '${lines.join('\r\n')}\r\n';
}

DateTime jdToUtc(double jd) =>
    DateTime.fromMillisecondsSinceEpoch(((jd - 2440587.5) * 86400000).round(), isUtc: true);

Map<String, String> _kindNames(AppLocalizations l) => {
      'station': l.featSkyKindStations,
      'ingress': l.featSkyKindIngresses,
      'lunation': l.featSkyKindLunations,
      'moon_ingress': l.featSkyKindMoonIngress,
      'eclipse': l.featSkyKindEclipses,
      'heliacal': l.featSkyKindHeliacal,
      'occultation': l.featSkyKindOccultations,
    };

List<String> _phaseNames(AppLocalizations l) => [
      l.featSkyPhaseNew,
      l.featSkyPhaseWaxingCrescent,
      l.featSkyPhaseFirstQuarter,
      l.featSkyPhaseWaxingGibbous,
      l.featSkyPhaseFull,
      l.featSkyPhaseWaningGibbous,
      l.featSkyPhaseLastQuarter,
      l.featSkyPhaseWaningCrescent,
    ];
const _kPhaseSymbols = ['●', '◐', '◐', '◐', '○', '◑', '◑', '◑'];

/// 0..7 phase bucket at local noon of [day].
// shortcut: mean synodic month from the J2000 new Moon (±~half a day); the exact New/Full Moons come from the core.
int _phaseIndex(DateTime day) {
  final jd = julianDay(DateTime(day.year, day.month, day.day, 12).toUtc());
  final age = (jd - 2451550.1) % 29.530588853;
  return ((age / 29.530588853) * 8 + 0.5).floor() % 8;
}

class SkyCalendarScreen extends StatefulWidget {
  const SkyCalendarScreen({super.key, this.initialMonth});

  /// Any day in the month to open; defaults to today.
  final DateTime? initialMonth;

  @override
  State<SkyCalendarScreen> createState() => _SkyCalendarScreenState();
}

class _SkyCalendarScreenState extends State<SkyCalendarScreen> {
  late DateTime _month;
  late DateTime _selected;
  bool _agenda = false;
  // Heliacal events run a visibility model per object, so they start off.
  final Set<String> _kinds = {'station', 'ingress', 'lunation', 'eclipse'};
  List<Map<String, dynamic>> _events = const [];
  Map<DateTime, List<String>> _journal = const {};
  bool _loading = false;
  String? _error;
  int _loadSeq = 0;
  final List<FocusNode> _dayNodes = List.generate(31, (i) => FocusNode(debugLabel: 'day ${i + 1}'));

  AppLocalizations get _l => l10nOf(context);
  DetectedUserLocationConfig get _place => UserLocationService.instance.currentLocation;
  DateFormat get _dayFmt => appDateFormat(_l.featSkyDayPattern);
  DateFormat get _monthFmt => appDateFormat('yMMMM');

  @override
  void initState() {
    super.initState();
    final m = widget.initialMonth ?? DateTime.now();
    _month = DateTime(m.year, m.month);
    _selected = DateTime(m.year, m.month, m.day);
    _journal = _loadJournal();
    _load();
  }

  @override
  void dispose() {
    for (final n in _dayNodes) {
      n.dispose();
    }
    super.dispose();
  }

  /// Dated journal notes ("Journal · YYYY-MM-DD …") across every case.
  Map<DateTime, List<String>> _loadJournal() {
    if (!ParabolaBridge.isAvailable) return const {};
    final out = <DateTime, List<String>>{};
    final re = RegExp(r'^Journal · (\d{4})-(\d{2})-(\d{2})');
    try {
      final bridge = ParabolaBridge();
      // shortcut: one getCase per case on open; move to a core-side query if vaults reach hundreds of cases.
      for (final c in bridge.listCases()) {
        final id = c['id'];
        if (id is! String) continue;
        final full = bridge.getCase(id);
        for (final n in asMapList(full?['notes'])) {
          final title = '${n['title'] ?? ''}';
          final m = re.firstMatch(title);
          if (m == null) continue;
          final day = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
          out.putIfAbsent(day, () => []).add('${c['label'] ?? full?['label'] ?? _l.featSkyCaseFallback}: $title');
        }
      }
    } catch (_) {
      // The personal layer is optional; the sky still shows.
    }
    return out;
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    if (_kinds.isEmpty) {
      setState(() => _events = const []);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ev = await ParabolaBridge().getSkyEvents(
        jdStart: julianDay(_month.toUtc()),
        jdEnd: julianDay(DateTime(_month.year, _month.month + 1).toUtc()),
        kinds: _kinds.toList(),
        lat: _place.lat,
        lon: _place.lon,
      );
      ev.sort((a, b) => (a['jdUt'] as num).compareTo(b['jdUt'] as num));
      if (!mounted || seq != _loadSeq) return;
      setState(() => _events = ev);
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _events = const [];
        _error = '$e'.replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted && seq == _loadSeq) setState(() => _loading = false);
    }
  }

  DateTime _localOf(Map<String, dynamic> e) => jdToUtc((e['jdUt'] as num).toDouble()).toLocal();

  Map<DateTime, List<Map<String, dynamic>>> get _byDay {
    final out = <DateTime, List<Map<String, dynamic>>>{};
    for (final e in _events) {
      final t = _localOf(e);
      out.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(e);
    }
    return out;
  }

  void _goToMonth(DateTime m, {DateTime? select}) {
    setState(() {
      _month = DateTime(m.year, m.month);
      _selected = select ?? _month;
    });
    _load();
  }

  void _select(DateTime day, {bool focus = false}) {
    if (day.year != _month.year || day.month != _month.month) {
      _goToMonth(day, select: day);
    } else {
      setState(() => _selected = day);
    }
    if (focus && !_agenda) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _dayNodes[day.day - 1].requestFocus();
      });
    }
  }

  KeyEventResult _onGridKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final delta = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowUp => -7,
      LogicalKeyboardKey.arrowDown => 7,
      _ => 0,
    };
    if (delta == 0) return KeyEventResult.ignored;
    _select(DateTime(_selected.year, _selected.month, _selected.day + delta), focus: true);
    return KeyEventResult.handled;
  }

  String _time(BuildContext context, Map<String, dynamic> e) =>
      TimeOfDay.fromDateTime(_localOf(e)).format(context);

  String _dayLabel(DateTime day, List<Map<String, dynamic>> ev) {
    final l = _l;
    final parts = [
      ...ev.map((e) => [_text(e), ..._extra(e)].join('. ')),
      ...?_journal[day]?.map(l.featSkyJournalEntry),
    ];
    final phase = _phaseNames(l)[_phaseIndex(day)];
    return l.featSkyDayLabel(_dayFmt.format(day), parts.isEmpty ? l.featSkyNoEventsShort : parts.join(', '), phase);
  }

  /// The event as one localized sentence. Eclipses, heliacal events and occultations are built
  /// here from the core's structured fields; the older kinds translate the core's label.
  String _text(Map<String, dynamic> e) {
    final l = _l;
    final body = localizeAstroName(l, '${e['body']}');
    final type = '${e['subType'] ?? ''}';
    switch (e['kind']) {
      case 'eclipse':
        final typeName = switch (type) {
          'total' => l.featSkyEclipseTotal,
          'annular' => l.featSkyEclipseAnnular,
          'hybrid' => l.featSkyEclipseHybrid,
          'partial' => l.featSkyEclipsePartial,
          _ => l.featSkyEclipsePenumbral,
        };
        final mag = ((e['magnitude'] as num?) ?? 0).toStringAsFixed(2);
        return e['body'] == 'Sun' ? l.featSkyEclipseSolar(typeName, mag) : l.featSkyEclipseLunar(typeName, mag);
      case 'heliacal':
        return switch (type) {
          'setting' => l.featSkyHeliacalSetting(body),
          'evening_first' => l.featSkyHeliacalEveningFirst(body),
          'morning_last' => l.featSkyHeliacalMorningLast(body),
          _ => l.featSkyHeliacalRising(body),
        };
      case 'occultation':
        return l.featSkyOccults(localizeAstroName(l, type));
      default:
        return localizeAstroPhrase(l, '${e['label']}');
    }
  }

  /// Second line of an eclipse: its Saros series and what the observer sees.
  List<String> _extra(Map<String, dynamic> e) {
    if (e['kind'] != 'eclipse') return const [];
    final l = _l;
    final saros = e['saros'], member = e['sarosMember'];
    return [
      if (saros != null && member != null) l.featSkyEclipseSaros('$saros', '$member'),
      if (e['visible'] == true && e['localMaxJd'] != null)
        l.featSkyEclipseSeen(
          TimeOfDay.fromDateTime(jdToUtc((e['localMaxJd'] as num).toDouble()).toLocal()).format(context),
          ((e['localMagnitude'] as num?) ?? 0).toStringAsFixed(2),
        )
      else if (e['visible'] == false)
        l.featSkyEclipseUnseen,
    ];
  }

  String _symbol(Map<String, dynamic> e) {
    final label = '${e['label']}';
    return switch (e['kind']) {
      'station' => label.contains('retrograde') ? '℞' : 'D',
      'eclipse' => e['body'] == 'Sun' ? '☉' : '☽',
      'heliacal' => '✧',
      'occultation' => '◍',
      'lunation' => label.startsWith('New') ? '●' : (label.startsWith('Full') ? '○' : '◎'),
      _ => e['body'] == 'Moon' ? '☽→' : '→',
    };
  }

  Future<void> _exportIcs() async {
    final ics = buildSkyIcs(_events);
    await Clipboard.setData(ClipboardData(text: ics));
    final path = await saveExportFile('PARABOLA sky ${_monthFmt.format(_month)}.ics', ics).catchError((_) => null);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(_l.featSkyExportedSnack(_events.length, _monthFmt.format(_month)) +
          (path == null ? '' : _l.featSkyExportedSavedSuffix(path))),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Text(l.featSkyTitle, style: TextStyle(color: AppTheme.text)),
        actions: [
          IconButton(
            tooltip: _agenda ? l.featSkyShowGrid : l.featSkyShowAgenda,
            icon: Icon(_agenda ? PIcons.calendar_month_rounded : PIcons.checklist_rounded),
            onPressed: () => setState(() => _agenda = !_agenda),
          ),
          if (_events.isNotEmpty)
            PrintButton(
              key: const Key('sky_calendar_print'),
              size: 22,
              color: IconTheme.of(context).color,
              job: (l) => eventsJob(
                l,
                title: [l.featSkyTitle, _monthFmt.format(_month)].join(' — '),
                columns: [l.printDate, l.printTime, l.caseCreateRoleEvent],
                rows: [
                  for (final e in _events)
                    [formatCivilDate(_localOf(e)), _time(context, e), _text(e)],
                ],
              ),
            ),
          IconButton(
            key: const Key('sky_calendar_export'),
            tooltip: l.featSkyExportTooltip,
            icon: const Icon(PIcons.ios_share_rounded),
            onPressed: _events.isEmpty ? null : _exportIcs,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Capped and scrollable, so large text or long translations leave
          // room for the calendar below; in English it sits well under the cap.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(),
                  _chips(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(_l.featSkyPlaceNote(_place.locationName),
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
          if (_loading) LinearProgressIndicator(color: AppTheme.primary, semanticsLabel: l.featSkyLoading),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(_error!, style: TextStyle(color: AppTheme.error)),
            ),
          Expanded(child: _agenda ? _agendaList() : _gridAndDetails()),
        ],
      ),
    );
  }

  Widget _header() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Row(children: [
          IconButton(
            tooltip: _l.featPreviousMonth,
            icon: Icon(PIcons.chevron_left_rounded, color: AppTheme.text),
            onPressed: () => _goToMonth(DateTime(_month.year, _month.month - 1)),
          ),
          Expanded(
            child: Semantics(
              header: true,
              liveRegion: true,
              child: Text(_monthFmt.format(_month),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.text, fontSize: 18, fontWeight: FontWeight.w600)),
            ),
          ),
          IconButton(
            tooltip: _l.featNextMonth,
            icon: Icon(PIcons.chevron_right_rounded, color: AppTheme.text),
            onPressed: () => _goToMonth(DateTime(_month.year, _month.month + 1)),
          ),
          TextButton(
            onPressed: () {
              final n = DateTime.now();
              _select(DateTime(n.year, n.month, n.day), focus: true);
            },
            child: Text(_l.featToday, style: TextStyle(color: AppTheme.primary)),
          ),
        ]),
      );

  Widget _chips() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Wrap(spacing: 8, runSpacing: 4, children: [
          for (final k in _kindNames(_l).entries)
            FilterChip(
              label: Text(k.value),
              selected: _kinds.contains(k.key),
              selectedColor: AppTheme.surfaceHighlight,
              checkmarkColor: AppTheme.primary,
              onSelected: (on) {
                setState(() => on ? _kinds.add(k.key) : _kinds.remove(k.key));
                _load();
              },
            ),
        ]),
      );

  Widget _gridAndDetails() {
    final byDay = _byDay;
    final leading = _month.weekday - 1; // Monday-first grid.
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final rows = ((leading + days) / 7).ceil();
    final wdFmt = appDateFormat('E');
    // 2024-01-01 was a Monday.
    final weekdays = [for (var i = 1; i <= 7; i++) wdFmt.format(DateTime(2024, 1, i))];
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        ExcludeSemantics(
          child: Row(children: [
            for (final w in weekdays)
              Expanded(
                child: Text(w,
                    textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        Focus(
          onKeyEvent: _onGridKey,
          skipTraversal: true,
          child: Column(children: [
            for (var r = 0; r < rows; r++)
              Row(children: [
                for (var c = 0; c < 7; c++)
                  Expanded(
                    child: () {
                      final d = r * 7 + c - leading + 1;
                      if (d < 1 || d > days) return const SizedBox(height: 68);
                      final day = DateTime(_month.year, _month.month, d);
                      return _cell(day, byDay[day] ?? const []);
                    }(),
                  ),
              ]),
          ]),
        ),
        const SizedBox(height: 12),
        _details(_selected, byDay[_selected] ?? const []),
      ],
    );
  }

  Widget _cell(DateTime day, List<Map<String, dynamic>> ev) {
    final selected = day == _selected;
    final now = DateTime.now();
    final today = day == DateTime(now.year, now.month, now.day);
    final journal = _journal[day] != null;
    return Semantics(
      label: _dayLabel(day, ev),
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected ? AppTheme.surfaceHighlight : AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: today ? AppTheme.primary : AppTheme.border, width: today ? 2 : 1),
          ),
          child: InkWell(
            key: Key('sky_day_${day.day}'),
            focusNode: _dayNodes[day.day - 1],
            borderRadius: BorderRadius.circular(6),
            onTap: () => _select(day),
            onFocusChange: (f) {
              if (f && _selected != day) setState(() => _selected = day);
            },
            child: SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Seven cells to a row cannot grow: very large text scales the
                  // day and Moon phase down (the cell's label speaks both).
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Flexible(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('${day.day}', style: TextStyle(color: AppTheme.text, fontSize: 12)))),
                    Flexible(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(_kPhaseSymbols[_phaseIndex(day)],
                                style: TextStyle(color: AppTheme.textMuted, fontSize: 10)))),
                  ]),
                  const SizedBox(height: 2),
                  Expanded(
                    child: Wrap(spacing: 2, children: [
                      for (final e in ev)
                        Text(_symbol(e),
                            style: TextStyle(
                                color: e['kind'] == 'station' ? AppTheme.warning : (e['kind'] == 'eclipse' ? AppTheme.gold : AppTheme.secondary), fontSize: 11)),
                      if (journal) Text('✎', style: TextStyle(color: AppTheme.gold, fontSize: 11)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _eventRow(Map<String, dynamic> e) {
    final extra = _extra(e);
    final line = '${_time(context, e)}  ${_text(e)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        container: true,
        label: [line, ...extra].join('. '),
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(line, style: TextStyle(color: AppTheme.text)),
          for (final x in extra) Text(x, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _details(DateTime day, List<Map<String, dynamic>> ev) => SelectionArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            header: true,
            child: Text(_dayFmt.format(day),
                style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          Text(_phaseNames(_l)[_phaseIndex(day)], style: TextStyle(color: AppTheme.textMuted)),
          const SizedBox(height: 6),
          if (ev.isEmpty && _journal[day] == null)
            Text(_l.featSkyNoEventsDay, style: TextStyle(color: AppTheme.textMuted)),
          for (final e in ev) _eventRow(e),
          for (final j in _journal[day] ?? const <String>[]) Text('✎ $j', style: TextStyle(color: AppTheme.gold)),
        ]),
      );

  Widget _agendaList() {
    final byDay = _byDay;
    final days = {
      ...byDay.keys,
      ..._journal.keys.where((d) => d.year == _month.year && d.month == _month.month),
    }.toList()
      ..sort();
    if (days.isEmpty) {
      return Center(child: Text(_l.featSkyNoEventsMonth, style: TextStyle(color: AppTheme.textMuted)));
    }
    return SelectionArea(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final d in days) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Semantics(
                header: true,
                child: Text(_dayFmt.format(d),
                    style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w600)),
              ),
            ),
            for (final e in byDay[d] ?? const <Map<String, dynamic>>[])
              _eventRow(e),
            for (final j in _journal[d] ?? const <String>[]) Text('✎ $j', style: TextStyle(color: AppTheme.gold)),
          ],
        ],
      ),
    );
  }
}
