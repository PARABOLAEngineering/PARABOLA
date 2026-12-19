import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../utils/civil_time.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../services/notification_bus_service.dart';
import '../theme.dart';
import '../widgets/astro_info_tooltip.dart';
import '../widgets/chart_context_selector_bar.dart';
import '../widgets/export_and_send_sheet.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../widgets/nakshatra_pictograms.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/button_ink_well.dart';

const int kMaxDashaLevel = 5;

const List<({String id, String label})> kDashaYearBasisOptions = [
  (id: 'tropical_365_2422', label: '365.2422d Solar (BPHS)'),
  (id: 'julian_365_25', label: '365.25d Julian'),
  (id: 'sidereal_365_2564', label: '365.2564d Sidereal'),
  (id: 'savana_360', label: '360d Savana'),
];

String dashaLevelName(int level) {
  switch (level) {
    case 1:
      return 'Mahadasha';
    case 2:
      return 'Antardasha';
    case 3:
      return 'Pratyantardasha';
    case 4:
      return 'Sookshmadasha';
    case 5:
      return 'Pranadasha';
    default:
      return 'L$level';
  }
}

String formatDashaTimestamp(String? utc, int level) {
  if (utc == null || utc.isEmpty) return '—';
  final clean = utc.replaceFirst('T', ' ').replaceFirst('Z', '');
  if (level <= 1 && clean.length >= 10) return clean.substring(0, 10);
  if (level <= 3 && clean.length >= 16) return '${clean.substring(0, 16)} UTC';
  return '$clean UTC';
}

String formatDashaDuration(double? years, double? days) {
  final y = years ?? 0.0;
  final d = days ?? 0.0;
  if (y >= 1.0) return '${y.toStringAsFixed(2)}y';
  if (d >= 1.0) return '${d.toStringAsFixed(1)}d';
  return '${(d * 24.0).toStringAsFixed(1)}h';
}

class DashaTimelineArgs {
  final double jdUt;
  final double? lat;
  final double? lon;
  final String hsys;
  final String system;
  final String yearBasis;
  final String seed;
  final int maxLevel;
  final double? spanYears;
  final double referenceJdUt;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;

  const DashaTimelineArgs({
    required this.jdUt,
    required this.lat,
    required this.lon,
    required this.hsys,
    required this.system,
    required this.yearBasis,
    this.seed = 'moon',
    this.maxLevel = 2,
    this.spanYears,
    required this.referenceJdUt,
    required this.siderealAyanamsa,
    required this.siderealConfig,
  });
}

Map<String, dynamic>? dashaTimelineIsolateEntry(DashaTimelineArgs a) {
  if (!ParabolaBridge.isAvailable) return null;
  return ParabolaBridge().getDashaTimeline(
    jdUt: a.jdUt,
    lat: a.lat,
    lon: a.lon,
    hsys: a.hsys,
    system: a.system,
    yearBasis: a.yearBasis,
    seed: a.seed,
    maxLevel: a.maxLevel,
    spanYears: a.spanYears ?? (a.system == 'yogini' ? 108.0 : 120.0),
    referenceJdUt: a.referenceJdUt,
    siderealAyanamsa: a.siderealAyanamsa,
    siderealConfig: a.siderealConfig,
  );
}

class _DashaSubArgs {
  final String system;
  final String yearBasis;
  final double birthJdUt;
  final int parentLordIndex;
  final double parentUnclippedStartJd;
  final double parentEndJd;
  final String parentPath;
  final int childLevel;
  final double? referenceJdUt;

  const _DashaSubArgs({
    required this.system,
    required this.yearBasis,
    required this.birthJdUt,
    required this.parentLordIndex,
    required this.parentUnclippedStartJd,
    required this.parentEndJd,
    required this.parentPath,
    required this.childLevel,
    required this.referenceJdUt,
  });
}

List<Map<String, dynamic>> _dashaSubperiodsIsolateEntry(_DashaSubArgs a) {
  if (!ParabolaBridge.isAvailable) return const [];
  return ParabolaBridge().getDashaSubperiods(
    system: a.system,
    yearBasis: a.yearBasis,
    birthJdUt: a.birthJdUt,
    parentLordIndex: a.parentLordIndex,
    parentUnclippedStartJd: a.parentUnclippedStartJd,
    parentEndJd: a.parentEndJd,
    parentPath: a.parentPath,
    childLevel: a.childLevel,
    referenceJdUt: a.referenceJdUt,
  );
}

class DashaViewScreen extends StatefulWidget {
  const DashaViewScreen({super.key});

  @override
  State<DashaViewScreen> createState() => _DashaViewScreenState();
}

class _DashaViewScreenState extends State<DashaViewScreen> {
  Map<String, dynamic>? _args;
  bool _initialized = false;

  String _system = 'vimshottari';
  String _yearBasis = 'tropical_365_2422';
  String _seed = 'moon';
  late double _refJd;

  bool _loading = true;
  bool _jumpingToNow = false;
  bool _togglingAlerts = false;
  bool _dashaSubscribed = false;
  String? _error;

  Map<String, dynamic>? _timeline;
  List<Map<String, dynamic>> _l1 = const [];
  final Map<String, List<Map<String, dynamic>>> _childrenOf = {};
  final Set<String> _expandedKeys = {};
  final Set<String> _loadingKeys = {};
  ResolvedChartContext? _ctx;

  final ScrollController _scrollController = ScrollController();

  String? get _caseId => (_ctx?.caseId ?? _args?['caseId'] as String?);
  String? get _chartId => (_ctx?.chartId ?? _args?['chartId'] as String?);
  bool get _hasLocation => (_args?['hasLocation'] as bool?) ?? true;

  @override
  void initState() {
    super.initState();
    _refJd = nowUtcJd();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final rawArgs = ModalRoute.of(context)?.settings.arguments;
    final resolved = resolveSmartChartFallback(routeArgs: rawArgs);
    _ctx = resolved;
    final merged = (rawArgs as Map?)?.cast<String, dynamic>() ?? {};
    _args = {
      ...merged,
      ...resolved.toChartArgs(),
    };

    final defs = AppThemeController.instance.defaultChartSettings;
    final argSys = _args?['system'] as String?;
    _system = (argSys == 'yogini' || argSys == 'vimshottari')
        ? argSys!
        : defs.dashaSystem;
    final argBasis = _args?['yearBasis'] as String?;
    _yearBasis = kDashaYearBasisOptions.any((o) => o.id == argBasis)
        ? argBasis!
        : defs.dashaYearBasis;
    final argSeed = _args?['seed'] as String?;
    if (argSeed == 'lagna' && _hasLocation) {
      _seed = 'lagna';
    }
    final argRef = (_args?['referenceJdUt'] as num?)?.toDouble();
    if (argRef != null && argRef.isFinite) {
      _refJd = argRef;
    }

    _syncAlertSubscriptionStatus();

    final initialTimeline =
        (_args?['initialTimeline'] as Map?)?.cast<String, dynamic>();
    if (initialTimeline != null) {
      _applyTimelineResult(initialTimeline);
      return;
    }
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _syncAlertSubscriptionStatus() {
    final cid = _caseId;
    final chId = _chartId;
    if (cid == null || chId == null || !ParabolaBridge.isAvailable) return;
    try {
      final prefs = ParabolaBridge().getNotificationPreferences();
      final key = '$cid:$chId';
      final ov = prefs.perChartOverrides[key];
      final chartActive = ov?.enabled ?? false;
      if (mounted) {
        setState(() {
          _dashaSubscribed = prefs.categories.dashaShifts && chartActive;
        });
      }
    } catch (_) {}
  }

  String _periodKey(Map<String, dynamic> period, [int? fallbackIndex]) {
    final p = period['path'] as String?;
    if (p != null && p.isNotEmpty) return p;
    final lvl = period['level'] ?? 1;
    final lord = period['lord'] ?? '?';
    final s = (period['startJd'] as num?)?.toStringAsFixed(6) ?? '${fallbackIndex ?? 0}';
    return '$lvl:$lord:$s';
  }

  void _applyTimelineResult(Map<String, dynamic> result) {
    final rawL1 = (result['mahadashas'] as List?) ?? const [];
    final l1 = rawL1
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final nextChildren = <String, List<Map<String, dynamic>>>{};
    final nextExpanded = <String>{};

    void seedSubperiods(Map<String, dynamic> parent) {
      final key = _periodKey(parent);
      final subs = ((parent['subperiods'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (subs.isNotEmpty) {
        nextChildren[key] = subs;
        if (parent['isActive'] == true) {
          nextExpanded.add(key);
        }
        for (final sub in subs) {
          seedSubperiods(sub);
        }
      }
    }

    for (final m in l1) {
      seedSubperiods(m);
    }

    setState(() {
      _timeline = result;
      _l1 = l1;
      _childrenOf
        ..clear()
        ..addAll(nextChildren);
      _expandedKeys
        ..clear()
        ..addAll(nextExpanded);
      _loadingKeys.clear();
      _loading = false;
      _error = null;
    });
  }

  Future<void> _load() async {
    final jdUt = (_args?['jdUt'] as num?)?.toDouble() ??
        (_args?['jd'] as num?)?.toDouble() ??
        2451545.0;
    final lat = _hasLocation ? (_args?['lat'] as num?)?.toDouble() : null;
    final lon = _hasLocation ? (_args?['lon'] as num?)?.toDouble() : null;
    final hsys = (_args?['hsys'] as String?) ?? 'W';
    final sidAyanamsa = (_args?['siderealAyanamsa'] as num?)?.toInt();
    final sidConfig =
        (_args?['siderealConfig'] as Map?)?.cast<String, dynamic>();

    setState(() {
      _loading = true;
      _error = null;
      _childrenOf.clear();
      _expandedKeys.clear();
      _loadingKeys.clear();
    });

    try {
      final res = await compute(
        dashaTimelineIsolateEntry,
        DashaTimelineArgs(
          jdUt: jdUt,
          lat: lat,
          lon: lon,
          hsys: hsys,
          system: _system,
          yearBasis: _yearBasis,
          seed: _seed,
          maxLevel: 2,
          spanYears: _system == 'yogini' ? 108.0 : 120.0,
          referenceJdUt: _refJd,
          siderealAyanamsa: sidAyanamsa,
          siderealConfig: sidConfig,
        ),
      );
      if (!mounted) return;
      if (res == null) {
        setState(() {
          _loading = false;
          _error = ParabolaBridge.isAvailable
              ? l10nOf(context).toolDashaCouldNotComputeDashaPeriodsForThisChart
              : l10nOf(context).toolDashaParabolaCoreEngineUnavailableInThisEnvironme;
        });
        return;
      }
      _applyTimelineResult(res);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = l10nOf(context).toolDashaFailed('$e');
      });
    }
  }

  Future<List<Map<String, dynamic>>> _ensureChildren(
      Map<String, dynamic> period) async {
    final key = _periodKey(period);
    if (_childrenOf.containsKey(key)) return _childrenOf[key]!;
    final level = (period['level'] as num?)?.toInt() ?? 1;
    if (level >= kMaxDashaLevel) return const [];

    final birthJdUt = (_timeline?['birthJdUt'] as num?)?.toDouble() ??
        (_args?['jdUt'] as num?)?.toDouble() ??
        (_args?['jd'] as num?)?.toDouble() ??
        2451545.0;
    final lordIndex = (period['lordIndex'] as num?)?.toInt() ?? 0;
    final unclippedStart =
        (period['unclippedStartJd'] as num?)?.toDouble() ??
            (period['startJd'] as num?)?.toDouble() ??
            birthJdUt;
    final endJd = (period['endJd'] as num?)?.toDouble() ?? unclippedStart;
    final path = (period['path'] as String?) ?? key;

    setState(() => _loadingKeys.add(key));
    try {
      final subs = await compute(
        _dashaSubperiodsIsolateEntry,
        _DashaSubArgs(
          system: _system,
          yearBasis: _yearBasis,
          birthJdUt: birthJdUt,
          parentLordIndex: lordIndex,
          parentUnclippedStartJd: unclippedStart,
          parentEndJd: endJd,
          parentPath: path,
          childLevel: level + 1,
          referenceJdUt: _refJd,
        ),
      );
      if (mounted) {
        setState(() {
          _childrenOf[key] = subs;
          _loadingKeys.remove(key);
        });
      }
      return subs;
    } catch (e) {
      if (mounted) setState(() => _loadingKeys.remove(key));
      rethrow;
    }
  }

  Future<void> _toggleExpand(Map<String, dynamic> period) async {
    final key = _periodKey(period);
    if (_expandedKeys.contains(key)) {
      setState(() => _expandedKeys.remove(key));
      return;
    }
    await _ensureChildren(period);
    if (!mounted) return;
    setState(() => _expandedKeys.add(key));
  }

  bool _isPeriodActive(Map<String, dynamic> period) {
    if (period['isActive'] == true) return true;
    final start = (period['startJd'] as num?)?.toDouble();
    final end = (period['endJd'] as num?)?.toDouble();
    if (start == null || end == null) return false;
    return _refJd >= start && _refJd < end;
  }

  Future<void> _jumpToNow() async {
    if (_l1.isEmpty) return;
    setState(() {
      _jumpingToNow = true;
      _refJd = nowUtcJd();
    });
    try {
      if (ParabolaBridge.isAvailable) {
        await _load();
      }
      if (!mounted) return;
      final activeIdx = _l1.indexWhere(_isPeriodActive);
      if (activeIdx >= 0) {
        final md = _l1[activeIdx];
        final mdKey = _periodKey(md);
        final ads = await _ensureChildren(md);
        if (!mounted) return;
        setState(() => _expandedKeys.add(mdKey));
        final ad = ads.cast<Map<String, dynamic>?>().firstWhere(
              (a) => a != null && _isPeriodActive(a),
              orElse: () => null,
            );
        if (ad != null) {
          await _ensureChildren(ad);
          if (!mounted) return;
          setState(() => _expandedKeys.add(_periodKey(ad)));
        }
        if (_scrollController.hasClients && _l1.isNotEmpty) {
          final maxScroll = _scrollController.position.maxScrollExtent;
          final target = (activeIdx / _l1.length) * maxScroll;
          await _scrollController.animateTo(
            target.clamp(0.0, maxScroll),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      }
    } finally {
      if (mounted) setState(() => _jumpingToNow = false);
    }
  }

  Future<void> _toggleDashaAlerts() async {
    final cid = _caseId;
    final chId = _chartId;
    if (cid == null || chId == null) {
      await Navigator.pushNamed(context, '/notifications');
      return;
    }
    if (!ParabolaBridge.isAvailable) return;
    setState(() => _togglingAlerts = true);
    try {
      final nextEnabled = !_dashaSubscribed;
      ParabolaBridge().subscribeChartDashaAlerts(
        caseId: cid,
        chartId: chId,
        enabled: nextEnabled,
        system: _system,
        yearBasis: _yearBasis,
      );
      await NotificationBusService.instance
          .evaluateNow(dispatchOsAlerts: false);
      if (!mounted) return;
      setState(() => _dashaSubscribed = nextEnabled);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextEnabled
                ? l10nOf(context).toolDashaSubscribed(_system)
                : l10nOf(context).toolDashaUnsubscribedFromDashaAlertsForThisChart,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10nOf(context).toolDashaSubscribeFailed('$e'))),
      );
    } finally {
      if (mounted) setState(() => _togglingAlerts = false);
    }
  }

  PrintJob _printJob(AppLocalizations l) {
    final name = '${_args?['label'] ?? _args?['name'] ?? _args?['caseTitle'] ?? ''}'.trim();
    return dashaJob(
      l,
      title: [name, l.chartHubDashas].where((s) => s.isNotEmpty).join(' — '),
      subtitle: _timeline?['systemLabel']?.toString() ?? '',
      timeline: {..._timeline!, 'mahadashas': _l1},
      childrenOf: (p) => _childrenOf[_periodKey(p)] ?? const [],
      date: formatJdDay,
    );
  }

  @override
  Widget build(BuildContext context) {
    final chartTitle = (_args?['label'] as String?) ??
        (_args?['name'] as String?) ??
        (_args?['caseTitle'] as String?) ??
        '';
    final systemTitle = _system == 'yogini' ? 'YOGINI DASHA' : 'VIMSHOTTARI DASHA'; // Sanskrit names, not translated

    return Scaffold(
      key: const Key('dasha_view_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(systemTitle, overflow: TextOverflow.ellipsis),
            if (chartTitle.isNotEmpty)
              Text(
                chartTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        actions: [
          const LanguageQuickToggleButton(),
          if (!_loading && _l1.isNotEmpty)
            IconButton(
              key: const Key('dasha_jump_now_btn'),
              tooltip: l10nOf(context).toolDashaJumpToActiveDashaNow,
              visualDensity: AppDensity.compact,
              onPressed: _jumpingToNow ? null : _jumpToNow,
              icon: _jumpingToNow
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator.adaptive(
                          strokeWidth: 1.5, valueColor: AlwaysStoppedAnimation<Color>(AppTheme.secondary)),
                    )
                  : Icon(PIcons.my_location_rounded,
                      size: 18, color: AppTheme.secondary),
            ),
          IconButton(
            key: const Key('dasha_subscribe_alerts_btn'),
            tooltip: _dashaSubscribed
                ? l10nOf(context).toolDashaDashaTransitionAlertsEnabled
                : l10nOf(context).toolDashaSubscribeToDashaTransitionAlerts,
            visualDensity: AppDensity.compact,
            onPressed: _togglingAlerts ? null : _toggleDashaAlerts,
            icon: Icon(
              _dashaSubscribed
                  ? PIcons.notifications_active_rounded
                  : PIcons.notifications_none_rounded,
              size: 18,
              color: _dashaSubscribed ? AppTheme.gold : AppTheme.textMuted,
            ),
          ),
          if (!_loading && _timeline != null) PrintButton(key: const Key('dasha_print_btn'), job: _printJob),
          if (!_loading && _timeline != null)
            IconButton(
              key: const Key('dasha_export_send_btn'),
              tooltip: l10nOf(context).toolDashaExportDashaTimeline,
              visualDensity: AppDensity.compact,
              onPressed: () {
                showExportAndSendSheet(
                  context,
                  printJob: _printJob,
                  artifactKind: 'calculation',
                  title:
                      '${_system == 'yogini' ? 'Yogini' : 'Vimshottari'} Dasha • $chartTitle',
                  caseId: _caseId,
                  itemId: _chartId,
                  jdUt: (_args?['jdUt'] as num?)?.toDouble(),
                  lat: (_args?['lat'] as num?)?.toDouble(),
                  lon: (_args?['lon'] as num?)?.toDouble(),
                  hsys: _args?['hsys'] as String?,
                  siderealAyanamsa: (_args?['siderealAyanamsa'] as num?)?.toInt(),
                  calculationRecord: {
                    'kind': 'dasha',
                    'system': _system,
                    'yearBasis': _yearBasis,
                    'seed': _seed,
                    'timeline': _timeline,
                  },
                );
              },
              icon: Icon(PIcons.ios_share_rounded,
                  size: 18, color: AppTheme.secondary),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildControlsBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                key: const Key('dasha_system_vimshottari'),
                label: Text(
                  l10nOf(context).toolDashaVimshottari120y,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _system == 'vimshottari'
                        ? Colors.white
                        : AppTheme.textMuted,
                  ),
                ),
                selected: _system == 'vimshottari',
                selectedColor: AppTheme.primary,
                backgroundColor: AppTheme.surface,
                onSelected: _loading
                    ? null
                    : (_) {
                        if (_system != 'vimshottari') {
                          setState(() => _system = 'vimshottari');
                          _load();
                        }
                      },
              ),
              ChoiceChip(
                key: const Key('dasha_system_yogini'),
                label: Text(
                  l10nOf(context).toolDashaYogini36y,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color:
                        _system == 'yogini' ? Colors.white : AppTheme.textMuted,
                  ),
                ),
                selected: _system == 'yogini',
                selectedColor: AppTheme.primary,
                backgroundColor: AppTheme.surface,
                onSelected: _loading
                    ? null
                    : (_) {
                        if (_system != 'yogini') {
                          setState(() => _system = 'yogini');
                          _load();
                        }
                      },
              ),
              ChoiceChip(
                key: const Key('dasha_seed_moon'),
                label: Text(
                  l10nOf(context).toolDashaMoon,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _seed == 'moon'
                        ? AppTheme.secondary
                        : AppTheme.textMuted,
                  ),
                ),
                selected: _seed == 'moon',
                selectedColor: AppTheme.secondary.withValues(alpha: 0.16),
                backgroundColor: AppTheme.surface,
                onSelected: _loading
                    ? null
                    : (_) {
                        if (_seed != 'moon') {
                          setState(() => _seed = 'moon');
                          _load();
                        }
                      },
              ),
              ChoiceChip(
                key: const Key('dasha_seed_lagna'),
                label: Text(
                  'Lagna',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: !_hasLocation
                        ? AppTheme.textMuted.withValues(alpha: 0.45)
                        : _seed == 'lagna'
                            ? AppTheme.secondary
                            : AppTheme.textMuted,
                  ),
                ),
                selected: _seed == 'lagna',
                selectedColor: AppTheme.secondary.withValues(alpha: 0.16),
                backgroundColor: AppTheme.surface,
                onSelected: (_loading || !_hasLocation)
                    ? null
                    : (_) {
                        if (_seed != 'lagna') {
                          setState(() => _seed = 'lagna');
                          _load();
                        }
                      },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const Key('dasha_year_basis_dropdown'),
                  value: kDashaYearBasisOptions.any((o) => o.id == _yearBasis)
                      ? _yearBasis
                      : kDashaYearBasisOptions.first.id,
                  isExpanded: true,
                  dropdownColor: AppTheme.surface,
                  style: TextStyle(color: AppTheme.text, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: l10nOf(context).toolDashaYearLengthBasis,
                    labelStyle:
                        TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    isDense: true,
                    filled: true,
                    fillColor: AppTheme.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppTheme.border),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                  ),
                  items: kDashaYearBasisOptions
                      .map(
                        (o) => DropdownMenuItem<String>(
                          value: o.id,
                          child: Text(o.label, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: _loading
                      ? null
                      : (v) {
                          if (v != null && v != _yearBasis) {
                            setState(() => _yearBasis = v);
                            _load();
                          }
                        },
                ),
              ),
              const SizedBox(width: 8),
              ButtonInkWell(
                key: const Key('dasha_kb_link'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => showKnowledgebaseArticleSheet(
                  context,
                  slug: 'kb://traditions/vimshottari-dasha',
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(PIcons.menu_book_rounded,
                          size: 16, color: AppTheme.secondary),
                      const SizedBox(width: 5),
                      Text(
                        l10nOf(context).toolDashaBphsGuide,
                        style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBirthAndActiveHeader(BuildContext context) {
    final t = _timeline;
    if (t == null) return const SizedBox.shrink();
    final nakName = (t['nakshatraName'] as String?) ?? '?';
    final pada = (t['nakshatraPada'] as num?)?.toInt() ?? 1;
    final nakLord = (t['nakshatraLord'] as String?) ?? '?';
    final elapsedPct =
        (t['nakshatraElapsedPct'] as num?)?.toDouble() ?? 0.0;
    final balanceStr = (t['birthBalanceDisplay'] as String?) ?? '—';
    final ayanamsaName = (t['ayanamsaName'] as String?) ?? 'Lahiri';
    final ayanamsaDeg = (t['ayanamsaDeg'] as num?)?.toDouble() ?? 0.0;
    final isFallbackLahiri = t['isFallbackLahiri'] == true;
    final active = (t['active'] as Map?)?.cast<String, dynamic>();
    final summaryLine = (active?['summaryLine'] as String?) ?? '—';
    final nextAd = (active?['nextAntardashaShift'] as Map?)?.cast<String, dynamic>();
    final nextMd = (active?['nextMahadashaShift'] as Map?)?.cast<String, dynamic>();

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const Key('dasha_birth_balance_card'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Builder(builder: (_) {
                  final nakIdx = resolveNakshatraIndex(
                    index: (t['nakshatraIndex'] as num?)?.toInt(),
                    name: nakName,
                    siderealLon: (t['seedSiderealLon'] as num?)?.toDouble(),
                  );
                  return Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: nakIdx != null
                              ? nakshatraHoverSummary(nakIdx, pada: pada)
                              : l10nOf(context).toolDashaNakLine(nakName, '$pada', localizeAstroName(l10nOf(context), nakLord)),
                          child: ButtonInkWell(
                            key: const Key('dasha_nakshatra_kb_tap'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: nakIdx == null
                                ? null
                                : () => showNakshatraTooltipPopover(
                                      context,
                                      nakIdx,
                                      pada: pada,
                                    ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  if (nakIdx != null)
                                    NakshatraPictogramIcon(
                                      index: nakIdx,
                                      size: 18,
                                      color: AppTheme.gold,
                                    )
                                  else
                                    Icon(PIcons.brightness_3_rounded,
                                        size: 16, color: AppTheme.gold),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      l10nOf(context).toolDashaNakLine(nakName, '$pada', localizeAstroName(l10nOf(context), nakLord)),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.text,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        decoration: nakIdx != null
                                            ? TextDecoration.underline
                                            : null,
                                        decorationColor: AppTheme.gold
                                            .withValues(alpha: 0.45),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l10nOf(context).toolDashaTraversed(elapsedPct.toStringAsFixed(1)),
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  );
                }),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _infoPill(
                      l10nOf(context).toolDashaBirthBalance(balanceStr),
                      AppTheme.primary,
                    ),
                    _infoPill(
                      '$ayanamsaName (${ayanamsaDeg.toStringAsFixed(2)}°)',
                      AppTheme.secondary,
                    ),
                    if (isFallbackLahiri)
                      AstroInfoTooltipBadge(
                        compact: true,
                        label: l10nOf(context).toolDashaLahiriSiderealAutoApplied,
                        summary:
                            l10nOf(context).toolDashaVimshottariYoginiDashasAlwaysRequireSidereal,
                        kbSlug: 'kb://traditions/vimshottari-dasha',
                        accentColor: AppTheme.gold,
                        icon: PIcons.info_outline_rounded,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (active != null) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('dasha_active_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.secondary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: AppTheme.secondary.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10nOf(context).toolDashaActive(summaryLine),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.secondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (nextAd != null || nextMd != null) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        if (nextAd != null)
                          Text(
                            '${l10nOf(context).toolDashaNextAd(localizeAstroName(l10nOf(context), '${nextAd['lord']}'))} (${formatDashaTimestamp(nextAd['startUtc'] as String?, 2)})',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 11),
                          ),
                        if (nextMd != null)
                          Text(
                            '${l10nOf(context).toolDashaNextMd(localizeAstroName(l10nOf(context), '${nextMd['lord']}'))} (${formatDashaTimestamp(nextMd['startUtc'] as String?, 1)})',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 11),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoPill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  void _applyContext(ResolvedChartContext next) {
    setState(() {
      _ctx = next;
      _args = {
        ...(_args ?? const {}),
        ...next.toChartArgs(),
      };
    });
    _syncAlertSubscriptionStatus();
    _load();
  }

  Widget _buildBody(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_ctx != null)
          ChartContextSelectorBar(
            current: _ctx!,
            onContextChanged: _applyContext,
          ),
        _buildControlsBar(),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator.adaptive()))
        else if (_error != null)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted),
                ),
              ),
            ),
          )
        else if (_l1.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                'No Dasha periods computed.',
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
          )
        else ...[
          _buildBirthAndActiveHeader(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              l10nOf(context).toolDashaDrillHint(kMaxDashaLevel),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              itemCount: _l1.length,
              itemBuilder: (context, i) => _buildPeriodNode(
                _l1[i],
                depth: 0,
                index: i,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPeriodNode(
    Map<String, dynamic> period, {
    required int depth,
    int? index,
  }) {
    final key = _periodKey(period, index);
    final level = (period['level'] as num?)?.toInt() ?? (depth + 1);
    final isActive = _isPeriodActive(period);
    final isBalance = period['isBirthBalance'] == true;
    final lord = (period['lord'] as String?) ?? '?';
    final sanskrit = (period['lordSanskrit'] as String?) ?? '';
    final glyph = (period['lordGlyph'] as String?) ?? '•';
    final yogini = (period['yoginiName'] as String?) ?? '';
    final expanded = _expandedKeys.contains(key);
    final loading = _loadingKeys.contains(key);
    final canExpand = level < kMaxDashaLevel;

    final startStr = formatDashaTimestamp(period['startUtc'] as String?, level);
    final endStr = formatDashaTimestamp(period['endUtc'] as String?, level);
    final durStr = formatDashaDuration(
      (period['durationYears'] as num?)?.toDouble(),
      (period['durationDays'] as num?)?.toDouble(),
    );

    final lordName = localizeAstroName(l10nOf(context), lord);
    final titleLabel = yogini.isNotEmpty
        ? '$yogini ($lordName)'
        : sanskrit.isNotEmpty && sanskrit != lord
            ? '$lordName ($sanskrit)'
            : lordName;

    final children = _childrenOf[key] ?? const [];

    return Padding(
      padding: EdgeInsets.only(
        left: depth == 0 ? 0.0 : 12.0,
        bottom: depth == 0 ? 10.0 : 5.0,
      ),
      child: Column(
        children: [
          ButtonInkWell(
            key: Key('dasha_period_${period['path'] ?? key}'),
            onTap: canExpand ? () => _toggleExpand(period) : null,
            borderRadius: BorderRadius.circular(depth == 0 ? 12.0 : 9.0),
            child: Ink(
              padding: EdgeInsets.all(depth == 0 ? 13.0 : 10.0),
              decoration: BoxDecoration(
                color: isActive
                    ? AppTheme.secondary.withValues(alpha: 0.12)
                    : depth == 0
                        ? AppTheme.surface
                        : AppTheme.surfaceHighlight,
                borderRadius: BorderRadius.circular(depth == 0 ? 12.0 : 9.0),
                border: Border.all(
                  color: isActive ? AppTheme.secondary : AppTheme.border,
                  width: isActive ? 1.4 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: depth == 0 ? 28 : 22,
                    child: Text(
                      glyph,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isActive ? AppTheme.secondary : AppTheme.primaryText,
                        fontSize: depth == 0 ? 19 : 14,
                        fontFamily: 'AstroSymbols',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${dashaLevelName(level)}: $titleLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: depth == 0 ? 13.5 : 12.0,
                                  fontWeight: isActive
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isBalance)
                              _badge(l10nOf(context).toolDashaBalanceBadge, AppTheme.gold),
                            if (isActive)
                              _badge(l10nOf(context).toolDashaActiveBadge, AppTheme.secondary),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$startStr  ->  $endStr  ($durStr)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: depth == 0 ? 11.5 : 10.5,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (canExpand) ...[
                    const SizedBox(width: 6),
                    if (loading)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator.adaptive(strokeWidth: 1.6),
                      )
                    else
                      Icon(
                        expanded
                            ? PIcons.expand_less_rounded
                            : PIcons.expand_more_rounded,
                        size: 18,
                        color: AppTheme.textMuted,
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (expanded && children.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++)
                    _buildPeriodNode(children[i], depth: depth + 1, index: i),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _badge(String label, Color color) => Container(
        margin: const EdgeInsets.only(left: 5),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 9,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
}
