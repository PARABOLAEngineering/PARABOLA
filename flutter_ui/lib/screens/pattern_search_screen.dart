import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../services/case_tab_session.dart';
import '../services/platform_service.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../utils/midpoints.dart';
import '../widgets/midpoint_picker.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/app_feedback.dart';

Map<String, dynamic>? _runPatternSearchIsolate(Map<String, dynamic> query) {
  return ParabolaBridge().findCelestialPatterns(query);
}

Map<String, dynamic>? _runExtractPatternIsolate(Map<String, dynamic> req) {
  return ParabolaBridge().extractChartPattern(
    jdUt: (req['jdUt'] as num).toDouble(),
    mode: (req['mode'] as String?) ?? 'mundane_sky',
    maxClauses: (req['maxClauses'] as int?) ?? 2,
    orbDeg: (req['orbDeg'] as num?)?.toDouble() ?? 3.0,
    includeMoon: req['includeMoon'] == true,
    siderealAyanamsa: req['siderealAyanamsa'] as int?,
    siderealConfig: req['siderealConfig'] as Map<String, dynamic>?,
  );
}

Map<String, dynamic>? _runAlertsEvalIsolate(Map<String, dynamic> req) {
  return ParabolaBridge().evaluatePatternAlerts(
    lookaheadDays: (req['lookaheadDays'] as num?)?.toDouble() ?? 365.0,
    caseId: req['caseId'] as String?,
    includeNatalReturns: req['includeNatalReturns'] != false,
    referenceJdUt: (req['referenceJdUt'] as num?)?.toDouble(),
  );
}

/// Bodies offered in aspect clauses; names come from the core's catalog.
const List<int> _kBodyIds = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 10, 12, 15, 16, 17, 18, 19, 20];

const List<(double, String, String)> _kAspectOptions = [
  (0.0, 'Conjunction (0°)', '☌'),
  (30.0, 'Semisextile (30°)', '⚺'),
  (45.0, 'Semisquare (45°)', '∠'),
  (60.0, 'Sextile (60°)', '⚹'),
  (72.0, 'Quintile (72°)', 'Q'),
  (90.0, 'Square (90°)', '□'),
  (120.0, 'Trine (120°)', '△'),
  (135.0, 'Sesquiquadrate (135°)', '⚼'),
  (144.0, 'Biquintile (144°)', 'bQ'),
  (150.0, 'Quincunx (150°)', '⚻'),
  (180.0, 'Opposition (180°)', '☍'),
];

const List<(String, String, String)> _kMoonPhaseDefs = [
  ('newMoon', 'New Moon', '🌑'),
  ('waxingCrescent', 'Waxing Crescent', '🌒'),
  ('firstQuarter', 'First Quarter', '🌓'),
  ('waxingGibbous', 'Waxing Gibbous', '🌔'),
  ('fullMoon', 'Full Moon', '🌕'),
  ('waningGibbous', 'Waning Gibbous', '🌖'),
  ('lastQuarter', 'Last Quarter', '🌗'),
  ('waningCrescent', 'Waning Crescent', '🌘'),
];

/// Moon phase names, by English label (the core reports the same labels).
String _phaseName(AppLocalizations l, String english) => switch (english) {
      'New Moon' => l.featPsPhaseNewMoon,
      'Waxing Crescent' => l.featPsPhaseWaxingCrescent,
      'First Quarter' => l.featPsPhaseFirstQuarter,
      'Waxing Gibbous' => l.featPsPhaseWaxingGibbous,
      'Full Moon' => l.featPsPhaseFullMoon,
      'Waning Gibbous' => l.featPsPhaseWaningGibbous,
      'Last Quarter' => l.featPsPhaseLastQuarter,
      'Waning Crescent' => l.featPsPhaseWaningCrescent,
      _ => english,
    };

class _EditableClause {
  int bodyA;
  bool isFixedDegree;
  int bodyB;
  double fixedDeg;
  String fixedLabel;
  int? natalBodyId;
  double angleDeg;
  double orbDeg;
  bool applyingOnly;
  int? signA;
  bool? rxOnly;

  _EditableClause({
    required this.bodyA,
    this.isFixedDegree = false,
    this.bodyB = 6,
    this.fixedDeg = 0.0,
    this.fixedLabel = '0° Aries',
    this.natalBodyId,
    this.angleDeg = 0.0,
    this.orbDeg = 3.0,
    this.applyingOnly = false,
    this.signA,
    this.rxOnly,
  });

  factory _EditableClause.fromWire(Map<String, dynamic> m) {
    final t = (m['target'] as Map?)?.cast<String, dynamic>() ?? const {};
    final kind = t['kind'] as String? ?? 'skyBody';
    return _EditableClause(
      bodyA: (m['bodyA'] as num?)?.toInt() ?? 5,
      isFixedDegree: kind == 'fixedLongitude',
      bodyB: (t['bodyB'] as num?)?.toInt() ?? 6,
      fixedDeg: (t['lonDeg'] as num?)?.toDouble() ?? 0.0,
      fixedLabel: (t['label'] as String?) ?? 'Fixed Degree',
      natalBodyId: (t['natalBodyId'] as num?)?.toInt(),
      angleDeg: (m['angleDeg'] as num?)?.toDouble() ?? 0.0,
      orbDeg: (m['orbDeg'] as num?)?.toDouble() ?? 3.0,
      applyingOnly: m['applyingOnly'] == true,
      signA: (m['bodyASign'] as num?)?.toInt(),
      rxOnly: m['bodyARetrograde'] as bool?,
    );
  }

  Map<String, dynamic> toWire() => {
        'bodyA': bodyA,
        'target': isFixedDegree
            ? {
                'kind': 'fixedLongitude',
                'lonDeg': fixedDeg,
                'label': fixedLabel,
                if (natalBodyId != null) 'natalBodyId': natalBodyId,
              }
            : {
                'kind': 'skyBody',
                'bodyB': bodyB,
              },
        'angleDeg': angleDeg,
        'orbDeg': orbDeg,
        'applyingOnly': applyingOnly,
        if (signA != null) 'bodyASign': signA,
        if (rxOnly != null) 'bodyARetrograde': rxOnly,
      };
}

class PatternSearchScreen extends StatefulWidget {
  final int initialTab;
  final String? initialPresetKey;
  final String? caseId;
  final String? chartId;
  final String? caseTitle;
  final double? sourceJdUt;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;

  const PatternSearchScreen({
    super.key,
    this.initialTab = 0,
    this.initialPresetKey,
    this.caseId,
    this.chartId,
    this.caseTitle,
    this.sourceJdUt,
    this.siderealAyanamsa,
    this.siderealConfig,
  });

  @override
  State<PatternSearchScreen> createState() => _PatternSearchScreenState();
}

class _PatternSearchScreenState extends State<PatternSearchScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  AppLocalizations get _l => l10nOf(context);
  bool _argsParsed = false;

  String? _caseId;
  String? _chartId;
  String? _caseTitle;
  double? _sourceJdUt;
  int? _siderealAyanamsa;
  Map<String, dynamic>? _siderealConfig;

  List<Map<String, dynamic>> _vaultCases = const [];

  // Search controls
  String? _presetKbSlug = 'kb://cycles/great-conjunction';
  String _matchMode = 'all'; // all | any
  final List<_EditableClause> _clauses = [
    _EditableClause(bodyA: 5, bodyB: 6, angleDeg: 0.0, orbDeg: 3.0),
  ];
  bool _separateByMoonPhase = false;
  final Set<String> _selectedMoonPhases = {};
  bool _eclipseOnly = false;
  String _spanPreset = 'all_time'; // all_time | pm500 | modern | custom
  final TextEditingController _startYearCtrl = TextEditingController(text: '1900');
  final TextEditingController _endYearCtrl = TextEditingController(text: '2100');
  String _scanDirection = 'nearest'; // nearest | forward | backward
  int _maxResults = 48;

  bool _searching = false;
  String? _searchError;
  Map<String, dynamic>? _searchResult;

  // Alerts & watches
  bool _loadingAlerts = false;
  double _alertLookaheadDays = 365.0;
  Map<String, dynamic>? _alertsData;
  List<Map<String, dynamic>> _watches = const [];
  String? _lastAlertStatusMsg;

  static bool get _isFlutterTest =>
      Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _startYearCtrl.dispose();
    _endYearCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsParsed) return;
    _argsParsed = true;

    _caseId = widget.caseId;
    _chartId = widget.chartId;
    _caseTitle = widget.caseTitle;
    _sourceJdUt = widget.sourceJdUt;
    _siderealAyanamsa = widget.siderealAyanamsa;
    _siderealConfig = widget.siderealConfig;
    var presetKey = widget.initialPresetKey;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _caseId = (args['caseId'] as String?) ?? _caseId;
      _chartId = (args['chartId'] as String?) ?? _chartId;
      _caseTitle = (args['caseTitle'] as String?) ?? _caseTitle;
      _sourceJdUt = (args['jdUt'] as num?)?.toDouble() ?? _sourceJdUt;
      _siderealAyanamsa =
          (args['siderealAyanamsa'] as num?)?.toInt() ?? _siderealAyanamsa;
      if (args['siderealConfig'] is Map) {
        _siderealConfig =
            (args['siderealConfig'] as Map).cast<String, dynamic>();
      }
      presetKey = (args['presetKey'] as String?) ?? presetKey;
      final tab = (args['initialTab'] as num?)?.toInt();
      if (tab != null && tab >= 0 && tab < 3) {
        _tabController.index = tab;
      }
      if (args['separateByMoonPhase'] == true) {
        _separateByMoonPhase = true;
      }
    }

    _bootstrap(presetKey);
  }

  Future<void> _bootstrap(String? presetKey) async {
    if (ParabolaBridge.isAvailable) {
      _vaultCases = ParabolaBridge().listCases();
      _watches = ParabolaBridge().listPatternWatches();
    }
    if (presetKey != null && presetKey.isNotEmpty) {
      await _applyPreset(presetKey, runSearchAfter: true);
    } else if (_sourceJdUt != null) {
      await _matchSourceChartPattern(runSearchAfter: true);
    }
    await _evaluateAlerts();
  }

  double _gregorianYearToJd(int year, int month, int day) {
    final dt = DateTime.utc(year, month, day);
    return utcDateTimeToJd(dt);
  }

  Map<String, dynamic> _buildQueryMap() {
    double? jdStart;
    double? jdEnd;
    final nowYear = DateTime.now().toUtc().year;
    if (_spanPreset == 'pm500') {
      jdStart = _gregorianYearToJd(nowYear - 500, 1, 1);
      jdEnd = _gregorianYearToJd(nowYear + 500, 12, 31);
    } else if (_spanPreset == 'modern') {
      jdStart = _gregorianYearToJd(1900, 1, 1);
      jdEnd = _gregorianYearToJd(2100, 12, 31);
    } else if (_spanPreset == 'custom') {
      final sy = int.tryParse(_startYearCtrl.text.trim()) ?? 1900;
      final ey = int.tryParse(_endYearCtrl.text.trim()) ?? 2100;
      final lo = sy < ey ? sy : ey;
      final hi = sy < ey ? ey : sy;
      jdStart = _gregorianYearToJd(lo, 1, 1);
      jdEnd = _gregorianYearToJd(hi, 12, 31);
    }

    final dirMap = switch (_scanDirection) {
      'forward' => {'kind': 'forward'},
      'backward' => {'kind': 'backward'},
      _ => _sourceJdUt != null
          ? {'kind': 'nearestTo', 'anchorJd': _sourceJdUt}
          : {'kind': 'nearestToCurrent'},
    };

    return {
      'clauses': _clauses.map((c) => c.toWire()).toList(),
      'matchMode': _matchMode,
      'moonPhases': _selectedMoonPhases.toList(),
      'separateByMoonPhase': _separateByMoonPhase,
      'eclipseOnly': _eclipseOnly,
      'jdStart': ?jdStart,
      'jdEnd': ?jdEnd,
      'scanDirection': dirMap,
      'maxResults': _maxResults,
      'siderealAyanamsa': ?_siderealAyanamsa,
      'siderealConfig': ?_siderealConfig,
      'presetKbSlug': ?_presetKbSlug,
    };
  }

  void _applyQueryToState(Map<String, dynamic> q) {
    final rawClauses = asMapList(q['clauses']);
    if (rawClauses.isNotEmpty) {
      _clauses
        ..clear()
        ..addAll(rawClauses.map(_EditableClause.fromWire));
    }
    _matchMode = (q['matchMode'] as String?) ?? 'all';
    if (q['separateByMoonPhase'] == true) {
      _separateByMoonPhase = true;
    }
    _eclipseOnly = q['eclipseOnly'] == true;
    _selectedMoonPhases
      ..clear()
      ..addAll(((q['moonPhases'] as List?) ?? const []).map((e) => e.toString()));
    _presetKbSlug = q['presetKbSlug'] as String?;
    _spanPreset = (q['jdStart'] != null && q['jdEnd'] != null) ? 'pm500' : 'all_time';
    if (q['jdStart'] != null && q['jdEnd'] != null) {
      final sDt = jdToUtcDateTime((q['jdStart'] as num).toDouble());
      final eDt = jdToUtcDateTime((q['jdEnd'] as num).toDouble());
      _spanPreset = 'custom';
      _startYearCtrl.text = '${sDt.year}';
      _endYearCtrl.text = '${eDt.year}';
    } else {
      _spanPreset = 'all_time';
    }
  }

  Future<void> _applyPreset(
    String presetKey, {
    bool runSearchAfter = false,
  }) async {
    if (!ParabolaBridge.isAvailable) return;
    try {
      final q = ParabolaBridge().buildPresetPatternQuery(
        presetKey: presetKey,
        caseId: _caseId,
        chartId: _chartId,
        referenceJdUt: _sourceJdUt,
        siderealAyanamsa: _siderealAyanamsa,
        siderealConfig: _siderealConfig,
      );
      if (q == null || !mounted) return;
      setState(() => _applyQueryToState(q));
      if (runSearchAfter) {
        await _runSearch();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _searchError = e.toString());
    }
  }

  Future<void> _matchSourceChartPattern({bool runSearchAfter = false}) async {
    if (!ParabolaBridge.isAvailable) return;
    final targetJd = _sourceJdUt ?? nowUtcJd();
    try {
      final req = {
        'jdUt': targetJd,
        'mode': 'mundane_sky',
        'maxClauses': 2,
        'orbDeg': 3.0,
        'includeMoon': false,
        if (_siderealAyanamsa != null) 'siderealAyanamsa': _siderealAyanamsa,
        if (_siderealConfig != null) 'siderealConfig': _siderealConfig,
      };
      final q = _isFlutterTest
          ? _runExtractPatternIsolate(req)
          : await compute(_runExtractPatternIsolate, req);
      if (q == null || !mounted) return;
      setState(() {
        _applyQueryToState(q);
        _spanPreset = 'all_time';
        _scanDirection = 'nearest';
      });
      if (runSearchAfter) {
        await _runSearch();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _searchError = e.toString());
    }
  }

  Future<void> _runSearch() async {
    if (!ParabolaBridge.isAvailable) {
      setState(() {
        _searchError = _l.featPsEngineUnavailable;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final q = _buildQueryMap();
      final res = _isFlutterTest
          ? _runPatternSearchIsolate(q)
          : await compute(_runPatternSearchIsolate, q);
      if (!mounted) return;
      setState(() {
        _searchResult = res;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchError = e.toString();
        _searching = false;
      });
    }
  }

  Future<void> _saveCurrentAsWatch() async {
    if (!ParabolaBridge.isAvailable) return;
    final ctrl = TextEditingController(
      text: _caseTitle != null ? _l.featPsWatchDefaultCase(_caseTitle!) : _l.featPsWatchDefault,
    );
    String title = '';
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(_l.featPsSaveWatchTitle),
          content: TextField(
            controller: ctrl,
            decoration: InputDecoration(labelText: _l.featPsWatchLabel),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(_l.actionCancel)),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(_l.actionSave)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      title = ctrl.text.trim();
    } finally {
      ctrl.dispose();
    }
    try {
      final watches = ParabolaBridge().savePatternWatch({
        'id': '',
        'title': title.isEmpty ? _l.featPsWatchFallback : title,
        'enabled': true,
        if (_caseId != null) 'caseId': _caseId,
        if (_chartId != null) 'chartId': _chartId,
        'lookaheadDays': _alertLookaheadDays,
        'query': _buildQueryMap(),
        'knowledgeSlugs': _presetKbSlug != null ? [_presetKbSlug!] : <String>[],
        'createdUtc': DateTime.now().toUtc().toIso8601String(),
      });
      setState(() => _watches = watches);
      await _evaluateAlerts();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_l.featPsWatchSaved)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_l.featPsWatchSaveFailed('$e'))));
    }
  }

  Future<void> _evaluateAlerts() async {
    if (!ParabolaBridge.isAvailable) return;
    setState(() => _loadingAlerts = true);
    try {
      final req = {
        'lookaheadDays': _alertLookaheadDays,
        if (_caseId != null) 'caseId': _caseId,
        'includeNatalReturns': true,
      };
      final ev = _isFlutterTest
          ? _runAlertsEvalIsolate(req)
          : await compute(_runAlertsEvalIsolate, req);
      final w = ParabolaBridge().listPatternWatches();
      if (!mounted) return;
      setState(() {
        _alertsData = ev;
        _watches = w;
        _loadingAlerts = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingAlerts = false);
    }
  }

  Future<void> _dispatchAlertNotification(Map<String, dynamic> alert) async {
    final title = (alert['title'] as String?) ?? 'PARABOLA Return Alert';
    final body = (alert['body'] as String?) ?? '';
    final deepLink = (alert['deepLinkUri'] as String?) ??
        'parabola://v1/knowledge/transits/saturn-return';
    final ok = await ParabolaPlatformService.instance.dispatchLocalNotification(
      title: title,
      body: body,
      deepLinkUri: deepLink,
    );
    if (!mounted) return;
    setState(() {
      _lastAlertStatusMsg = ok
          ? _l.featPsDispatched(title, deepLink)
          : _l.featPsQueued;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? _l.featPsPushSent(title)
              : _l.featPsPreview,
        ),
      ),
    );
  }

  void _openKb(String slugOrUri) {
    showKnowledgebaseArticleSheet(
      context,
      slug: slugOrUri,
      onLoadPreset: (presetKey) {
        _tabController.animateTo(0);
        _applyPreset(presetKey, runSearchAfter: true);
      },
    );
  }

  void _openMatchInChart(Map<String, dynamic> m) {
    final jd = (m['peakJd'] as num?)?.toDouble();
    if (jd == null) return;
    final loc = UserLocationService.instance.currentLocation;
    CaseTabSessionManager.instance.deriveChartAndOpenTab(
      context: context,
      caseId: _caseId,
      caseTitle: _caseTitle,
      sourceChartId: _chartId,
      label: 'Pattern Match • ${m['peakDateUtc'] ?? ''}',
      jdUt: jd,
      lat: loc.lat,
      lon: loc.lon,
      hasLocation: true,
      locationName: loc.locationName,
      siderealAyanamsa: _siderealAyanamsa,
      siderealConfig: _siderealConfig,
      role: 'event',
      sourceFormat: 'parabola_derived_pattern',
      extraChartArgs: {
        'date': (m['peakDateUtc'] as String?) ?? '',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _l.featPsTitle,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          const LanguageQuickToggleButton(),
          if (asMapList(_searchResult?['matches']).isNotEmpty)
            PrintButton(
              key: const Key('pattern_search_print_btn'),
              job: (l) => dataJob(l, title: l.featPsTitle, data: _searchResult!, landscape: true),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: _l.featPsTabAspect),
            Tab(text: _l.featPsTabReturns),
            Tab(text: _l.featPsTabKb),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildSearchTab(),
          _buildAlertsTab(),
          KnowledgebaseBrowserView(
            onLoadPreset: (presetKey) {
              _tabController.animateTo(0);
              _applyPreset(presetKey, runSearchAfter: true);
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _choiceStrip<T>(
    List<(T, String)> options,
    T current,
    ValueChanged<T> onSelect,
  ) =>
      [
        for (final (val, label) in options)
          ChoiceChip(
            label: Text(label, style: const TextStyle(fontSize: 11)),
            selected: current == val,
            onSelected: (_) => setState(() => onSelect(val)),
          ),
      ];

  List<Widget> _kbActionChips(
    List<Map<String, dynamic>> links, {
    int? limit,
    bool showSlug = false,
    bool bookIcon = true,
  }) =>
      (limit == null ? links : links.take(limit))
          .map(
            (kl) => ActionChip(
              avatar: bookIcon
                  ? Icon(PIcons.menu_book_rounded,
                      size: showSlug ? 14 : 13, color: AppTheme.secondary)
                  : Text((kl['symbol'] as String?) ?? '◈',
                      style: const TextStyle(fontSize: 12)),
              label: Text(
                showSlug
                    ? '${kl['title']} (${kl['slug']})'
                    : ((kl['title'] as String?) ??
                        (kl['slug'] as String? ?? '')),
                style: TextStyle(fontSize: showSlug || !bookIcon ? 11 : 10),
              ),
              onPressed: () => _openKb((kl['slug'] as String?) ?? ''),
            ),
          )
          .toList();

  Widget _buildSearchTab() {
    final hasChartContext = _caseId != null || _sourceJdUt != null;
    final res = _searchResult;
    final matches = asMapList(res?['matches']);
    final phaseGroups = asMapList(res?['moonPhaseGroups']);

    return ListView(
      key: const Key('pattern_search_list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        if (_vaultCases.isNotEmpty || _caseTitle != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _l.featPsContext,
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_vaultCases.isNotEmpty)
                        SizedBox(
                          width: double.infinity,
                          child: DropdownButton<String?>(
                            isExpanded: true,
                            value: _vaultCases.any((c) => c['id'] == _caseId)
                                ? _caseId
                                : null,
                            hint: Text(
                              _l.featPsSelectCase,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: const TextStyle(fontSize: 12),
                            ),
                            dropdownColor: AppTheme.surfaceHighlight,
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(
                                  _l.featPsNoCase,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              ..._vaultCases.map(
                                (c) => DropdownMenuItem<String?>(
                                  value: c['id'] as String?,
                                  child: Text(
                                    (c['title'] as String?) ?? 'Case',
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                          onChanged: (cid) {
                            final matched = _vaultCases
                                .where((c) => c['id'] == cid)
                                .firstOrNull;
                            final pc = matched?['primaryChart'] as Map?;
                              setState(() {
                                _caseId = cid;
                                _caseTitle = matched?['title'] as String?;
                                _chartId = pc?['id'] as String?;
                                _sourceJdUt = (pc?['jdUt'] as num?)?.toDouble();
                              });
                            },
                          ),
                        ),
                      if (hasChartContext)
                        ActionChip(
                          avatar: Icon(PIcons.auto_graph_rounded,
                              size: 16, color: AppTheme.secondary),
                          label: Text(_l.featPsMatchChart,
                              style: const TextStyle(fontSize: 11)),
                          onPressed: () =>
                              _matchSourceChartPattern(runSearchAfter: true),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        // Presets strip
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _presetChip(_l.featPsPresetGreatConj, 'great_conjunction'),
            _presetChip(_l.featPsPresetSaturnPluto, 'saturn_pluto_conjunction'),
            _presetChip(_l.featPsPresetUranusPluto, 'uranus_pluto_square'),
            _presetChip(_l.featPsPresetOuterTriple, 'outer_triple_conjunction'),
            _presetChip(_l.featPsPresetFullMoonT, 'full_moon_t_square'),
            if (hasChartContext) ...[
              _presetChip(_l.featPsPresetSaturnReturn, 'saturn_return_approaching'),
              _presetChip(_l.featPsPresetJupiterReturn, 'jupiter_return'),
              _presetChip(_l.featPsPresetUranusOpp, 'uranus_opposition'),
              _presetChip(_l.featPsPresetNodalReturn, 'nodal_return'),
            ],
          ],
        ),
        const SizedBox(height: 10),
        // Clause builder card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _l.featPsCombination,
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    ..._choiceStrip<String>(
                      [('all', _l.featPsAll), ('any', _l.featPsAny)],
                      _matchMode,
                      (v) => _matchMode = v,
                    ),
                    TextButton.icon(
                      key: const Key('add_aspect_clause_btn'),
                      onPressed: () {
                        setState(() {
                          _clauses.add(_EditableClause(
                              bodyA: 4, bodyB: 6, angleDeg: 90.0, orbDeg: 3.0));
                        });
                      },
                      icon: const Icon(PIcons.add_circle_outline, size: 16),
                      label: Text(_l.featPsAddClause),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ..._clauses.asMap().entries.map((entry) =>
                    _buildClauseRow(entry.key, entry.value)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Moon Phase Separation Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  key: const Key('separate_by_moon_phase_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _l.featPsSeparatePhases,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    _l.featPsSeparatePhasesSub,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
                  value: _separateByMoonPhase,
                  onChanged: (v) => setState(() => _separateByMoonPhase = v),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ..._kMoonPhaseDefs.map((p) {
                      final selected = _selectedMoonPhases.contains(p.$1);
                      return FilterChip(
                        label: Semantics(
                          label: _l.featPsPhaseFilter(_phaseName(_l, p.$2)),
                          excludeSemantics: true,
                          child: Text('${p.$3} ${_phaseName(_l, p.$2)}',
                              style: const TextStyle(fontSize: 11)),
                        ),
                        selected: selected,
                        onSelected: (v) {
                          setState(() {
                            if (v) {
                              _selectedMoonPhases.add(p.$1);
                            } else {
                              _selectedMoonPhases.remove(p.$1);
                            }
                          });
                        },
                      );
                    }),
                    FilterChip(
                      label: Text(_l.featPsEclipseOnly,
                          style: const TextStyle(fontSize: 11)),
                      selected: _eclipseOnly,
                      onSelected: (v) => setState(() => _eclipseOnly = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Span & Scan Controls
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _l.featPsHorizon,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _choiceStrip<String>(
                    [
                      ('all_time', _l.featPsAllTime),
                      ('pm500', _l.featPsPm500),
                      ('modern', '1900 – 2100'),
                      ('custom', _l.featPsCustomYears),
                    ],
                    _spanPreset,
                    (v) => _spanPreset = v,
                  ),
                ),
                if (_spanPreset == 'custom') ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _startYearCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                              labelText: _l.featPsStartYear),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _endYearCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              InputDecoration(labelText: _l.featPsEndYear),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ..._choiceStrip<String>(
                      [
                        ('nearest', _l.featPsNearest),
                        ('forward', _l.featPsChronological),
                        ('backward', _l.featPsReverse),
                      ],
                      _scanDirection,
                      (v) => _scanDirection = v,
                    ),
                    DropdownButton<int>(
                      value: _maxResults,
                      dropdownColor: AppTheme.surfaceHighlight,
                      items: const [16, 32, 48, 96, 200]
                          .map((n) => DropdownMenuItem(
                              value: n,
                              child: Text(_l.featPsMax(n), style: const TextStyle(fontSize: 12))))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _maxResults = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      key: const Key('run_pattern_search_btn'),
                      onPressed: _searching ? null : _runSearch,
                      icon: _searching
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                            )
                          : const Icon(PIcons.saved_search_rounded, size: 18),
                      label: Text(_searching
                          ? _l.featPsScanning
                          : _l.featPsSearchTime),
                    ),
                    OutlinedButton.icon(
                      key: const Key('save_pattern_watch_btn'),
                      onPressed: _saveCurrentAsWatch,
                      icon: const Icon(PIcons.notifications_active_outlined,
                          size: 16),
                      label: Text(_l.featPsSaveWatch),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_searchError != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.error.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.error.withValues(alpha: 0.4)),
            ),
            child: Text(
              _searchError!,
              style: TextStyle(color: AppTheme.error, fontSize: 12),
            ),
          ),
        ],
        if (res != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceHighlight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _l.featPsMatchesBanner('${res['totalMatches']}', ((res['elapsedMs'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1), '${res['coarseEvaluations']}'),
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Span: ${res['scannedStartUtc']} → ${res['scannedEndUtc']}',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                if (asMapList(res['knowledgeLinks']).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _kbActionChips(
                      asMapList(res['knowledgeLinks']),
                      bookIcon: false,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (_separateByMoonPhase && phaseGroups.isNotEmpty)
            ...phaseGroups.map((grp) {
              final gMatches = asMapList(grp['matches']);
              final kl = (grp['knowledgeLink'] as Map?)?.cast<String, dynamic>();
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ExpansionTile(
                  initiallyExpanded: gMatches.isNotEmpty && gMatches.length <= 8,
                  title: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        label: _l.featPsGroupLabel(_phaseName(_l, '${grp['label']}'), '${grp['matchCount']}'),
                        excludeSemantics: true,
                        child: Text(
                          '${grp['symbol']} ${_phaseName(_l, '${grp['label']}')}',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text('${grp['matchCount']}',
                            style: const TextStyle(fontSize: 11)),
                        visualDensity: AppDensity.compact,
                      ),
                    ],
                  ),
                  trailing: kl != null
                      ? IconButton(
                          tooltip: _l.featPsReadGuide(_phaseName(_l, '${grp['label']}')),
                          icon: Icon(PIcons.menu_book_rounded,
                              color: AppTheme.secondary, size: 18),
                          onPressed: () => _openKb((kl['slug'] as String?) ?? ''),
                        )
                      : null,
                  children: gMatches.isEmpty
                      ? [
                          Padding(
                            padding: EdgeInsets.all(12),
                            child: Text(_l.featPsNoPhaseMatches,
                                style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                          ),
                        ]
                      : gMatches.map(_buildMatchCard).toList(),
                ),
              );
            })
          else
            ...matches.map(_buildMatchCard),
        ],
      ],
    );
  }

  Widget _presetChip(String label, String key) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      onPressed: () => _applyPreset(key, runSearchAfter: true),
    );
  }

  static const int _kPickMidpoint = -999;

  Widget _bodyDropdown(int value, ValueChanged<int> onChanged) {
    final names = {
      for (final b in systemCatalog()?['bodies'] as List? ?? const [])
        (b[0] as num).toInt(): b[1] as String,
    };
    final known = _kBodyIds.contains(value);
    final safeValue = known || isMidpointId(value) ? value : _kBodyIds.first;
    Text label(String glyph, String name) => Text('$glyph $name',
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: const TextStyle(fontFamily: 'AstroSymbols', fontSize: 12));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 165),
      child: DropdownButton<int>(
        isExpanded: true,
        value: safeValue,
        dropdownColor: AppTheme.surfaceHighlight,
        items: [
          for (final id in _kBodyIds)
            DropdownMenuItem(
                value: id, child: label(bodyGlyph(names[id] ?? ''), localizeAstroName(_l, names[id] ?? '$id'))),
          if (isMidpointId(safeValue))
            DropdownMenuItem(
              value: safeValue,
              child: label(
                  bodyGlyph(midpointLabel(safeValue)), midpointLabel(safeValue)),
            ),
          DropdownMenuItem(
            value: _kPickMidpoint,
            child: label('+', _l.featPsMidpoint),
          ),
        ],
        onChanged: (v) async {
          if (v == _kPickMidpoint) {
            final id = await showMidpointPicker(context);
            if (id != null) onChanged(id);
          } else if (v != null) {
            onChanged(v);
          }
        },
      ),
    );
  }

  Widget _buildClauseRow(int idx, _EditableClause c) {
    final cid = identityHashCode(c);
    return Container(
      key: ObjectKey(c),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.background.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _bodyDropdown(c.bodyA, (v) => setState(() => c.bodyA = v)),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: DropdownButton<double>(
                  isExpanded: true,
                  value: _kAspectOptions.any((a) => (a.$1 - c.angleDeg).abs() < 0.01)
                      ? _kAspectOptions
                          .firstWhere((a) => (a.$1 - c.angleDeg).abs() < 0.01)
                          .$1
                      : 0.0,
                  dropdownColor: AppTheme.surfaceHighlight,
                  items: _kAspectOptions
                      .map((a) => DropdownMenuItem(
                          value: a.$1,
                          child: Text('${a.$3} ${localizeAstroPhrase(_l, a.$2)}',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: const TextStyle(fontSize: 12))))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => c.angleDeg = v);
                  },
                ),
              ),
              ChoiceChip(
                label: Text(c.isFixedDegree ? _l.featPsNatalFixed : _l.featPsSkyBody,
                    style: const TextStyle(fontSize: 11)),
                selected: c.isFixedDegree,
                onSelected: (v) => setState(() => c.isFixedDegree = v),
              ),
              if (!c.isFixedDegree)
                _bodyDropdown(c.bodyB, (v) => setState(() => c.bodyB = v))
              else
                SizedBox(
                  width: 96,
                  child: TextFormField(
                    key: ValueKey('clause_lon_$cid'),
                    initialValue: c.fixedDeg.toStringAsFixed(2),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _l.featPsLon,
                      isDense: true,
                    ),
                    onChanged: (v) {
                      final d = double.tryParse(v);
                      if (d != null) {
                        c.fixedDeg = d % 360.0;
                        c.fixedLabel = 'Fixed ${c.fixedDeg.toStringAsFixed(2)}°';
                      }
                    },
                  ),
                ),
              SizedBox(
                width: 72,
                child: TextFormField(
                  key: ValueKey('clause_orb_$cid'),
                  initialValue: c.orbDeg.toStringAsFixed(1),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: _l.featPsOrb,
                    isDense: true,
                  ),
                  onChanged: (v) {
                    final o = double.tryParse(v);
                    if (o != null && o > 0 && o <= 30) c.orbDeg = o;
                  },
                ),
              ),
              FilterChip(
                label: Text(_l.featPsApplyingOnly, style: const TextStyle(fontSize: 10)),
                selected: c.applyingOnly,
                onSelected: (v) => setState(() => c.applyingOnly = v),
              ),
              if (_clauses.length > 1)
                IconButton(
                  tooltip: _l.featPsRemoveClause,
                  icon: Icon(PIcons.close, size: 16, color: AppTheme.error),
                  onPressed: () => setState(() => _clauses.removeAt(idx)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMatchCard(Map<String, dynamic> m) {
    final snaps = asMapList(m['clauseSnapshots']);
    final passes = asMapList(m['exactPasses']);
    final kLinks = asMapList(m['knowledgeLinks']);

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${m['moonPhaseSymbol'] ?? '◈'} ${m['peakDateUtc']}',
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_phaseName(_l, '${m['moonPhaseLabel']}')} (${((m['moonIlluminationPct'] as num?) ?? 0).toStringAsFixed(0)}%)',
                  style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700),
                ),
              ),
              if (m['isEclipse'] == true)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.gold.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _l.featPsEclipse('${m['eclipseKind'] ?? ''}'),
                    style: TextStyle(
                        color: AppTheme.gold,
                        fontSize: 10,
                        fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _l.featPsWindow('${m['startDateUtc']}', '${m['endDateUtc']}', ((m['durationDays'] as num?) ?? 0).toStringAsFixed(1), ((m['peakMaxOrbDeg'] as num?) ?? 0).toStringAsFixed(2)),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
          if (snaps.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...snaps.map((s) {
              final rx = s['bodyARetrograde'] == true ? ' ℞' : '';
              return Text(
                '• ${localizeAstroName(_l, '${s['bodyAName']}')}$rx ${localizeAstroPhrase(_l, '${s['aspectName']} ${s['targetLabel']}')} • ${localizeAstroName(_l, '${s['bodyASignName']}')} (${((s['orbErrorDeg'] as num?) ?? 0).toStringAsFixed(2)}° ${s['isApplying'] == true ? _l.featPsApplying : _l.featPsSeparating})',
                style: TextStyle(color: AppTheme.text, fontSize: 12),
              );
            }),
          ],
          if (passes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: passes
                  .map(
                    (p) => Chip(
                      visualDensity: AppDensity.compact,
                      label: Text(
                        '${_l.featPsPass('${p['passNumber']}', '${p['dateUtc']}')}${p['bodyARetrograde'] == true ? ' ℞' : ''}',
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () => _openMatchInChart(m),
                icon: const Icon(PIcons.track_changes, size: 14),
                label: Text(_l.featPsOpenChart, style: const TextStyle(fontSize: 11)),
              ),
              ..._kbActionChips(kLinks, limit: 3),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAlertsTab() {
    final alerts = asMapList(_alertsData?['alerts']);

    return ListView(
      key: const Key('pattern_alerts_list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _l.featPsUpcoming,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _l.featPsUpcomingSub,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<double>(
                      value: _alertLookaheadDays,
                      dropdownColor: AppTheme.surfaceHighlight,
                      items: [
                        (30.0, _l.featPsNext30d),
                        (180.0, _l.featPsNext6m),
                        (365.0, _l.featPsNext1y),
                        (730.0, _l.featPsNext2y),
                        (1825.0, _l.featPsNext5y),
                      ]
                          .map((e) => DropdownMenuItem(
                              value: e.$1,
                              child: Text(e.$2, style: const TextStyle(fontSize: 12))))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _alertLookaheadDays = v);
                          _evaluateAlerts();
                        }
                      },
                    ),
                    ElevatedButton.icon(
                      key: const Key('refresh_alerts_btn'),
                      onPressed: _loadingAlerts ? null : _evaluateAlerts,
                      icon: const Icon(PIcons.refresh, size: 16),
                      label: Text(_l.featPsScanAlerts),
                    ),
                  ],
                ),
                if (_lastAlertStatusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _lastAlertStatusMsg!,
                    style: TextStyle(color: AppTheme.success, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_loadingAlerts)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator.adaptive()))
        else if (alerts.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                _l.featPsNoAlerts,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ),
          )
        else
          ...alerts.asMap().entries.map((entry) {
            final idx = entry.key;
            final a = entry.value;
            final stage = (a['stage'] as String?) ?? 'active_window';
            final stageBadge = switch (stage) {
              'about_to_begin' => (_l.featPsAboutToBegin, AppTheme.gold),
              'exact_imminent' => (_l.featPsExactImminent, AppTheme.error),
              _ => (_l.featPsActiveWindow, AppTheme.success),
            };
            final kLinks = asMapList(a['knowledgeLinks']);

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: stageBadge.$2.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                                color: stageBadge.$2.withValues(alpha: 0.5)),
                          ),
                          child: Text(
                            stageBadge.$1,
                            style: TextStyle(
                              color: stageBadge.$2,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          (a['title'] as String?) ?? '',
                          style: TextStyle(
                            color: AppTheme.text,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      (a['body'] as String?) ?? '',
                      style: TextStyle(color: AppTheme.text, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _l.featPsAlertDates('${a['windowStartUtc']}', '${a['peakDateUtc']}', '${a['windowEndUtc']}'),
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          key: idx == 0
                              ? const Key('dispatch_alert_push_btn')
                              : Key('dispatch_alert_push_btn_$idx'),
                          onPressed: () => _dispatchAlertNotification(a),
                          icon: const Icon(PIcons.notifications_active_rounded,
                              size: 16),
                          label: Text(_l.featPsSendPush),
                        ),
                        ..._kbActionChips(kLinks, showSlug: true),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        if (_watches.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            _l.featPsSavedRules,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          ..._watches.map(
            (w) => Card(
              child: ListTile(
                title: Text((w['title'] as String?) ?? _l.featPsWatch,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                subtitle: Text(
                    _l.featPsLookahead(((w['lookaheadDays'] as num?) ?? 365).toInt()),
                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                trailing: IconButton(
                  tooltip: _l.featPsDeleteWatch,
                  icon: Icon(PIcons.delete_outline, color: AppTheme.error),
                  onPressed: () {
                    final updated =
                        ParabolaBridge().deletePatternWatch((w['id'] as String?) ?? '');
                    setState(() => _watches = updated);
                    _evaluateAlerts();
                    showUndoToast(
                      context,
                      _l.shellRemovedNamed((w['title'] as String?) ?? _l.featPsWatch),
                      () {
                        final restored = ParabolaBridge().savePatternWatch(w);
                        if (!mounted) return;
                        setState(() => _watches = restored);
                        _evaluateAlerts();
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
