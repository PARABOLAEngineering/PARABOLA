import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../services/notification_bus_service.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../widgets/knowledgebase_sheet.dart';

/// The almanac's jobs, in the core's order (`almanac::JOBS`).
const kAlmanacJobs = [
  'plant_above', 'plant_root', 'transplant', 'graft', 'flowers', 'weed', 'harvest', 'can', 'kraut',
  'cut_timber', 'set_posts', 'hair', 'wean', 'castrate', 'butcher', 'set_eggs',
];

const _kBestWindowDays = 60;
const _kKbTradition = 'kb://traditions/planting-by-the-signs';
const _kKbManOfSigns = 'kb://traditions/man-of-signs';
const _kKbLore = 'kb://traditions/appalachian-almanac-lore';

/// Where the almanac gets its pages and keeps its settings; tests pass a fake.
class AlmanacSource {
  const AlmanacSource();

  Future<List<Map<String, dynamic>>> days(String start, int days, String tz, int? ayanamsa) =>
      ParabolaBridge().getAlmanac(start: start, days: days, tz: tz, siderealAyanamsa: ayanamsa);

  Future<List<Map<String, dynamic>>> bestDays(String job, String start, int days, String tz, int? ayanamsa) =>
      ParabolaBridge().findAlmanacBestDays(job: job, start: start, days: days, tz: tz, siderealAyanamsa: ayanamsa);

  NotificationPreferences loadPrefs() =>
      ParabolaBridge.isAvailable ? ParabolaBridge().getNotificationPreferences() : const NotificationPreferences();

  NotificationPreferences savePrefs(NotificationPreferences p) {
    final saved = ParabolaBridge().updateNotificationPreferences(p);
    NotificationBusService.instance.evaluateNow();
    return saved;
  }
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Planting by the signs: a month of Moon signs, the Man of Signs and the farm jobs each day favours.
class AlmanacScreen extends StatefulWidget {
  const AlmanacScreen({super.key, this.initialDate, this.initialJob, this.source = const AlmanacSource()});

  final DateTime? initialDate;
  final String? initialJob;
  final AlmanacSource source;

  @override
  State<AlmanacScreen> createState() => _AlmanacScreenState();
}

class _AlmanacScreenState extends State<AlmanacScreen> {
  late DateTime _month;
  late DateTime _selected;
  late String _job;
  late NotificationPreferences _prefs;
  List<Map<String, dynamic>> _days = const [];
  List<Map<String, dynamic>> _best = const [];
  bool _loading = false;
  String? _error;
  int _seq = 0;
  final List<FocusNode> _dayNodes = List.generate(31, (i) => FocusNode(debugLabel: 'almanac day ${i + 1}'));

  AppLocalizations get _l => l10nOf(context);
  DetectedUserLocationConfig get _place => UserLocationService.instance.currentLocation;
  String get _tz => _place.timezone.trim().isEmpty ? 'UTC' : _place.timezone;
  int? get _ayanamsa => _prefs.almanacSiderealAyanamsa;
  DateFormat get _dayFmt => appDateFormat(_l.featSkyDayPattern);

  @override
  void initState() {
    super.initState();
    final d = widget.initialDate ?? DateTime.now();
    _month = DateTime(d.year, d.month);
    _selected = DateTime(d.year, d.month, d.day);
    _job = kAlmanacJobs.contains(widget.initialJob) ? widget.initialJob! : 'plant_above';
    try {
      _prefs = widget.source.loadPrefs();
    } catch (_) {
      _prefs = const NotificationPreferences();
    }
    _load();
    _loadBest();
  }

  @override
  void dispose() {
    for (final n in _dayNodes) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final n = DateTime(_month.year, _month.month + 1, 0).day;
      final days = await widget.source.days(_ymd(_month), n, _tz, _ayanamsa);
      if (!mounted || seq != _seq) return;
      setState(() => _days = days);
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _days = const [];
        _error = '$e'.replaceFirst('Bad state: ', '');
      });
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  Future<void> _loadBest() async {
    final job = _job;
    try {
      final best = await widget.source.bestDays(job, _ymd(DateTime.now()), _kBestWindowDays, _tz, _ayanamsa);
      if (mounted && job == _job) setState(() => _best = best);
    } catch (_) {
      if (mounted && job == _job) setState(() => _best = const []);
    }
  }

  Map<String, dynamic>? _dayData(DateTime d) {
    final key = _ymd(d);
    for (final x in _days) {
      if (x['date'] == key) return x;
    }
    return null;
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
    if (focus) {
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

  void _setZodiac(bool sidereal) {
    final aya = sidereal ? (AppThemeController.instance.defaultChartSettings.siderealAyanamsa ?? 1) : null;
    _savePrefs(_prefs.copyWith(almanacSiderealAyanamsa: aya));
    _load();
    _loadBest();
  }

  void _savePrefs(NotificationPreferences next) {
    setState(() => _prefs = next);
    try {
      final saved = widget.source.savePrefs(next);
      setState(() => _prefs = saved);
    } catch (_) {}
  }

  void _toggleAlert(bool on) {
    final jobs = {..._prefs.almanacJobs};
    on ? jobs.add(_job) : jobs.remove(_job);
    _savePrefs(_prefs.copyWith(
      almanacJobs: kAlmanacJobs.where(jobs.contains).toList(),
      categories: on ? _prefs.categories.copyWith(almanac: true) : null,
    ));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(on ? _l.almAlertOn(_l.almJob(_job)) : _l.almAlertOff(_l.almJob(_job))),
    ));
  }

  // ── Words ────────────────────────────────────────────────────────────────

  String _sign(Map<String, dynamic> d) => localizeAstroName(_l, '${d['signName']}');
  String _signIdx(int i) => localizeAstroName(_l, kSignNames[i % 12]);
  String _lightDark(Map<String, dynamic> d) => d['waxing'] == true ? _l.almLight : _l.almDark;

  Map<String, dynamic>? _jobOf(Map<String, dynamic> d, String job) {
    for (final j in asMapList(d['jobs'])) {
      if (j['job'] == job) return j;
    }
    return null;
  }

  String _ruleText(Map<String, dynamic> r) {
    final t = _l.almRule('${r['rule']}');
    return t.isEmpty ? '${r['text'] ?? ''}' : t;
  }

  List<String> _events(Map<String, dynamic> d) => [
        for (final c in asMapList(d['signChanges']))
          _l.almSignChange(_signIdx((c['toSign'] as num).toInt()), '${c['localTime']}'),
        for (final e in asMapList(d['phaseEvents'])) _l.almPhaseEvent('${e['kind']}', '${e['localTime']}'),
      ];

  String _cellLabel(DateTime day, Map<String, dynamic>? d) {
    final date = _dayFmt.format(day);
    if (d == null) return date;
    final job = _jobOf(d, _job);
    return [
      date,
      _l.almMoonIn(_sign(d)),
      _l.almSignsIn(_l.almBodyPart('${d['bodyPart']}')),
      _l.almFertility('${d['fertility']}'),
      _lightDark(d),
      ..._events(d),
      if (job != null && job['verdict'] != 'neutral') _l.almCellJob(_l.almVerdict('${job['verdict']}'), _l.almJob(_job)),
    ].join('. ');
  }

  Color _fertilityColor(String f) => switch (f) {
        'fruitful' => AppTheme.success,
        'semi_fruitful' => AppTheme.gold,
        _ => AppTheme.textMuted,
      };

  // ── Layout ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final sidereal = _ayanamsa != null;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.appBarSurface,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.almTitle, style: TextStyle(color: AppTheme.text)),
          Text(l.almSubtitle, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        ]),
        actions: [
          PopupMenuButton<bool>(
            key: const Key('almanac_zodiac_menu'),
            tooltip: l.almZodiacMenu,
            icon: const Icon(PIcons.tune_rounded),
            onSelected: _setZodiac,
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: false, checked: !sidereal, child: Text(l.almZodiacTropical)),
              CheckedPopupMenuItem(value: true, checked: sidereal, child: Text(l.almZodiacSidereal)),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          _heritageCard(),
          const SizedBox(height: 8),
          _header(),
          Text(l.almPlaceNote(_tz, _place.locationName),
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          if (_loading) LinearProgressIndicator(color: AppTheme.primary, semanticsLabel: l.almLoading),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(l.almLoadFailed(_error!), style: TextStyle(color: AppTheme.error)),
            ),
          const SizedBox(height: 6),
          _grid(),
          const SizedBox(height: 8),
          _legend(),
          const SizedBox(height: 16),
          _details(_selected, _dayData(_selected)),
          const SizedBox(height: 20),
          _bestDays(),
        ],
      ),
    );
  }

  Widget _heritageCard() => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.gold.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.gold.withValues(alpha: 0.35)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_l.almHeritageNote, style: TextStyle(color: AppTheme.text, fontSize: 13, height: 1.35)),
          const SizedBox(height: 4),
          Wrap(spacing: 4, children: [
            for (final (slug, label) in [
              (_kKbTradition, _l.almReadTradition),
              (_kKbManOfSigns, _l.almReadManOfSigns),
              (_kKbLore, _l.almReadLore),
            ])
              TextButton.icon(
                onPressed: () => showKnowledgebaseArticleSheet(context, slug: slug),
                icon: const Icon(PIcons.menu_book_rounded, size: 16),
                label: Text(label),
              ),
          ]),
        ]),
      );

  Widget _header() => Row(children: [
        IconButton(
          tooltip: _l.featPreviousMonth,
          icon: Icon(PIcons.chevron_left_rounded, color: AppTheme.text),
          onPressed: () => _goToMonth(DateTime(_month.year, _month.month - 1)),
        ),
        Expanded(
          child: Semantics(
            header: true,
            liveRegion: true,
            child: Text(appDateFormat('yMMMM').format(_month),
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
      ]);

  Widget _grid() {
    final leading = _month.weekday - 1; // Monday first.
    final n = DateTime(_month.year, _month.month + 1, 0).day;
    final rows = ((leading + n) / 7).ceil();
    final wd = appDateFormat('E');
    return Column(children: [
      ExcludeSemantics(
        child: Row(children: [
          for (var i = 1; i <= 7; i++)
            Expanded(
              child: Text(wd.format(DateTime(2024, 1, i)),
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
            IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: () {
                  final d = r * 7 + c - leading + 1;
                  if (d < 1 || d > n) return const SizedBox(height: 80);
                  final day = DateTime(_month.year, _month.month, d);
                  return _cell(day, _dayData(day));
                }()),
            ])),
        ]),
      ),
    ]);
  }

  Widget _cell(DateTime day, Map<String, dynamic>? d) {
    final selected = day == _selected;
    final now = DateTime.now();
    final today = day == DateTime(now.year, now.month, now.day);
    final tint = d == null ? AppTheme.surface : _fertilityColor('${d['fertility']}');
    final verdict = d == null ? null : _jobOf(d, _job)?['verdict'];
    return Semantics(
      label: _cellLabel(day, d),
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected ? AppTheme.surfaceHighlight : Color.alphaBlend(tint.withValues(alpha: 0.12), AppTheme.surface),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: today ? AppTheme.primary : AppTheme.border, width: today ? 2 : 1),
          ),
          child: InkWell(
            key: Key('almanac_day_${day.day}'),
            focusNode: _dayNodes[day.day - 1],
            borderRadius: BorderRadius.circular(6),
            onTap: () => _select(day),
            onFocusChange: (f) {
              if (f && _selected != day) setState(() => _selected = day);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 76), // grows with long names and large text
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text('${day.day}', style: TextStyle(color: AppTheme.text, fontSize: 12)),
                    const Spacer(),
                    if (verdict == 'best' || verdict == 'good')
                      Text(verdict == 'best' ? '★ ' : '• ', style: TextStyle(color: AppTheme.primary, fontSize: 11)),
                    if (d != null)
                      Text(_phaseSymbol((d['phaseDeg'] as num).toDouble()),
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 10)),
                  ]),
                  if (d != null) ...[
                    Text(kSignGlyphs[(d['sign'] as num).toInt() % 12],
                        style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 17, height: 1.2, color: tint)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(_l.almBodyPart('${d['bodyPart']}'),
                          maxLines: 1, style: TextStyle(color: AppTheme.textMuted, fontSize: 10)),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _phaseSymbol(double deg) => const ['●', '◐', '◐', '◐', '○', '◑', '◑', '◑'][((deg / 45) + 0.5).floor() % 8];

  Widget _legend() => Wrap(spacing: 14, runSpacing: 4, children: [
        for (final f in ['fruitful', 'semi_fruitful', 'barren'])
          Row(mainAxisSize: MainAxisSize.min, children: [
            ExcludeSemantics(
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: _fertilityColor(f).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(_l.almFertility(f), style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          ]),
        Text('★ ${_l.almCellJob(_l.almVerdict('best'), _l.almJob(_job))}',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
      ]);

  Widget _details(DateTime day, Map<String, dynamic>? d) {
    final l = _l;
    final muted = TextStyle(color: AppTheme.textMuted);
    if (d == null) return const SizedBox.shrink();
    final jobs = asMapList(d['jobs']);
    final good = [for (final j in jobs) if (j['verdict'] == 'best' || j['verdict'] == 'good') j]
      ..sort((a, b) => (b['score'] as num).compareTo(a['score'] as num));
    final avoid = [for (final j in jobs) if (j['verdict'] == 'avoid') j];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        header: true,
        child: Text(_dayFmt.format(day),
            style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.w600)),
      ),
      const SizedBox(height: 4),
      Row(children: [
        ExcludeSemantics(
          child: Text(kSignGlyphs[(d['sign'] as num).toInt() % 12],
              style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 28, color: _fertilityColor('${d['fertility']}'))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.almMoonIn(_sign(d)), style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
            Text(l.almSignsIn(l.almBodyPart('${d['bodyPart']}')), style: muted),
            Text('${l.almFertility('${d['fertility']}')} · ${l.almElement('${d['element']}')}', style: muted),
          ]),
        ),
      ]),
      const SizedBox(height: 6),
      Text('${_lightDark(d)} · ${l.almQuarter('${d['quarter']}')}', style: TextStyle(color: AppTheme.text)),
      for (final e in _events(d)) Text(e, style: TextStyle(color: AppTheme.secondary)),
      const SizedBox(height: 10),
      if (good.isEmpty && avoid.isEmpty) Text(l.almNothingToday, style: muted),
      if (good.isNotEmpty) _jobGroup(l.almGoodFor, good),
      if (avoid.isNotEmpty) _jobGroup(l.almAvoid, avoid),
      const SizedBox(height: 6),
      Text(l.almLightDarkNote, style: muted.copyWith(fontSize: 12)),
    ]);
  }

  Widget _jobGroup(String title, List<Map<String, dynamic>> jobs) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              header: true,
              child: Text(title, style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w600)),
            ),
          ),
          for (final j in jobs)
            ExpansionTile(
              key: Key('almanac_job_${j['job']}'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(left: 8, bottom: 8),
              title: Text(_l.almJob('${j['job']}'), style: TextStyle(color: AppTheme.text)),
              subtitle: Text(_l.almVerdict('${j['verdict']}'), style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
              children: [for (final r in asMapList(j['reasons'])) _reason(r)],
            ),
        ],
      );

  Widget _reason(Map<String, dynamic> r) {
    final stance = '${r['stance']}';
    final (icon, color) = switch (stance) {
      'favour' => (PIcons.check_circle_rounded, AppTheme.success),
      'avoid' => (PIcons.close_rounded, AppTheme.error),
      _ => (PIcons.compare_arrows_rounded, AppTheme.gold),
    };
    final text = _ruleText(r);
    return Semantics(
      container: true,
      label: '${_l.almStance(stance)}: $text',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: TextStyle(color: AppTheme.text, fontSize: 13))),
        ]),
      ),
    );
  }

  Widget _bestDays() {
    final l = _l;
    final alertOn = _prefs.categories.almanac && _prefs.almanacJobs.contains(_job);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        header: true,
        child: Text(l.almBestDaysTitle, style: TextStyle(color: AppTheme.text, fontSize: 17, fontWeight: FontWeight.w600)),
      ),
      const SizedBox(height: 4),
      DropdownButton<String>(
        key: const Key('almanac_job_picker'),
        isExpanded: true,
        value: _job,
        items: [for (final j in kAlmanacJobs) DropdownMenuItem(value: j, child: Text(l.almJob(j)))],
        onChanged: (j) {
          if (j == null || j == _job) return;
          setState(() {
            _job = j;
            _best = const [];
          });
          _loadBest();
        },
      ),
      SwitchListTile(
        key: const Key('almanac_alert_switch'),
        contentPadding: EdgeInsets.zero,
        title: Text(l.almAlertMe, style: TextStyle(color: AppTheme.text)),
        subtitle: Text(l.almJob(_job), style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        value: alertOn,
        onChanged: _toggleAlert,
      ),
      Text(l.almBestDaysHint('$_kBestWindowDays'), style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
      if (_best.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(l.almBestDaysNone('$_kBestWindowDays'), style: TextStyle(color: AppTheme.textMuted)),
        ),
      for (final b in _best) _bestRow(b),
    ]);
  }

  Widget _bestRow(Map<String, dynamic> b) {
    final date = DateTime.tryParse('${b['date']}');
    if (date == null) return const SizedBox.shrink();
    final verdict = _l.almVerdict('${b['verdict']}');
    final sign = localizeAstroName(_l, '${b['signName']}');
    final quarter = _l.almQuarter('${b['quarter']}');
    return Semantics(
      button: true,
      label: _l.almBestDayLabel(_dayFmt.format(date), verdict, sign, quarter),
      excludeSemantics: true,
      child: ListTile(
        key: Key('almanac_best_${b['date']}'),
        contentPadding: EdgeInsets.zero,
        leading: Text(kSignGlyphs[(b['sign'] as num).toInt() % 12],
            style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 22, color: AppTheme.secondary)),
        title: Text(_dayFmt.format(date), style: TextStyle(color: AppTheme.text)),
        subtitle: Text('${_l.almMoonIn(sign)} · $quarter', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        trailing: Text(verdict, style: TextStyle(color: b['verdict'] == 'best' ? AppTheme.primary : AppTheme.textMuted)),
        onTap: () => _select(date),
      ),
    );
  }
}
