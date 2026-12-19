import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../l10n/astro_names.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../utils/civil_time.dart';
import '../theme.dart';
import '../ffi_bridge.dart';
import '../widgets/chart_context_selector_bar.dart';
import '../widgets/export_and_send_sheet.dart';
import '../widgets/zr_life_strip.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/button_ink_well.dart';

const int kMaxZrLevel = 8;

const List<String> _kSignOrder = kSignNames;

String _glyphForSign(String sign) {
  final i = _kSignOrder.indexOf(sign);
  return i >= 0 ? kSignGlyphs[i] : '?';
}

String _periodKey(Map<String, dynamic> period) =>
    '${period['level']}:${period['startJd']}';

String formatZrTimestamp(String iso, int level) {
  final dt = DateTime.tryParse(iso);
  if (dt == null) return iso;
  final date =
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  if (level <= 2) return date;
  final hm =
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  if (level <= 4) return '$date $hm';
  final s = dt.second.toString().padLeft(2, '0');
  return '$date $hm:$s';
}

class _ZrArgs {
  final double jdUt, lat, lon, spanYears;
  final String hsys;
  final int lotIndex;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;
  const _ZrArgs(
    this.jdUt,
    this.lat,
    this.lon,
    this.hsys,
    this.spanYears,
    this.lotIndex,
    this.siderealAyanamsa,
    this.siderealConfig,
  );
}

/// The periods, plus the birth chart they are read against.
(Map<String, dynamic>?, Map<String, dynamic>?) _zrIsolateEntry(_ZrArgs args) {
  final periods = ParabolaBridge().getZrPeriods(
    jdUt: args.jdUt,
    lat: args.lat,
    lon: args.lon,
    hsys: args.hsys,
    spanYears: args.spanYears,
    lotIndex: args.lotIndex,
    siderealAyanamsa: args.siderealAyanamsa,
    siderealConfig: args.siderealConfig,
  );
  if (periods == null) return (null, null);
  return (
    periods,
    ParabolaBridge().getChartAnalysis(
      jdUt: args.jdUt,
      lat: args.lat,
      lon: args.lon,
      hsys: args.hsys,
      siderealAyanamsa: args.siderealAyanamsa,
      siderealConfig: args.siderealConfig,
    ),
  );
}

class _ZrSubArgs {
  final double startJd, endJd;
  final String sign;
  final int level;
  const _ZrSubArgs(this.startJd, this.endJd, this.sign, this.level);
}

List<Map<String, dynamic>> _zrSubperiodsIsolateEntry(_ZrSubArgs args) {
  return ParabolaBridge().getZrSubperiods(
    parentStartJd: args.startJd,
    parentEndJd: args.endJd,
    parentSign: args.sign,
    level: args.level,
  );
}

class ZRViewScreen extends StatefulWidget {
  const ZRViewScreen({super.key});

  @override
  State<ZRViewScreen> createState() => _ZRViewScreenState();
}

class _ZRViewScreenState extends State<ZRViewScreen> {
  Map<String, dynamic>? _args;
  ResolvedChartContext? _ctx;
  bool _loading = true;
  bool _jumpingToNow = false;
  String? _error;
  List<Map<String, dynamic>> _l1 = const [];
  List<GlobalKey> _l1Keys = const [];
  Map<String, dynamic>? _natal;

  final Map<String, List<Map<String, dynamic>>> _childrenOf = {};
  final Set<String> _expandedKeys = {};
  final Set<String> _loadingKeys = {};
  final ScrollController _scrollController = ScrollController();

  int _lotIndex = 0; // 0=Fortune .. 6=Nemesis
  double _spanYears = 100.0;
  List<String>? _pendingExpandedKeys;
  late double _nowJd;

  String? get _caseId => (_ctx?.caseId ?? _args?['caseId'] as String?)?.trim();
  String? get _chartId =>
      (_ctx?.chartId ?? _args?['chartId'] as String?)?.trim();

  double get _birthJd =>
      ((_args?['jdUt'] ?? _args?['jd']) as num?)?.toDouble() ?? _nowJd;

  @override
  void initState() {
    super.initState();
    _nowJd = nowUtcJd();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_args == null) {
      final rawArgs = ModalRoute.of(context)?.settings.arguments;
      final resolved = resolveSmartChartFallback(routeArgs: rawArgs);
      _ctx = resolved;
      final merged = rawArgs is Map
          ? Map<String, dynamic>.from(rawArgs.cast<String, dynamic>())
          : <String, dynamic>{};
      merged.addAll(resolved.toChartArgs());
      _args = merged;
      final initLot = (_args!['initialLotIndex'] as num?)?.toInt();
      if (initLot != null && initLot >= 0 && initLot < kLotNames.length) {
        _lotIndex = initLot;
      }
      _spanYears = (_args!['spanYears'] as num?)?.toDouble() ?? 100.0;
      final exp = _args!['initialExpandedKeys'];
      if (exp is List) {
        _pendingExpandedKeys = exp.map((e) => e.toString()).toList();
      }
      _load();
    }
  }

  void _applyContext(ResolvedChartContext next) {
    setState(() {
      _ctx = next;
      _args = {...(_args ?? const {}), ...next.toChartArgs()};
    });
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _isPeriodActive(Map<String, dynamic> period) {
    final s = (period['startJd'] as num?)?.toDouble();
    final e = (period['endJd'] as num?)?.toDouble();
    if (s == null || e == null) return false;
    return _nowJd >= s && _nowJd < e;
  }

  Future<void> _saveToCaseDialog() async {
    if (!ParabolaBridge.isAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10nOf(context).toolZrVaultStorageRequiresNativeCoreLibrary),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final defaultTitle =
        (_args?['savedTitle'] as String?) ??
        l10nOf(context).toolZrLotSpan(kLotNames[_lotIndex], _spanYears.round());
    final titleCtrl = TextEditingController(text: defaultTitle);
    final notesCtrl = TextEditingController();
    final vaultTargets = listVaultChartContexts(
      maxCases: 40,
    ).where((c) => c.caseId != null && c.chartId != null).toList();
    String? targetCaseId = _caseId;
    String? targetChartId = _chartId;
    if ((targetCaseId == null || targetChartId == null) &&
        vaultTargets.isNotEmpty) {
      targetCaseId = vaultTargets.first.caseId;
      targetChartId = vaultTargets.first.chartId;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: Text(
            l10nOf(context).toolZrSaveZrInvestigationToCase,
            style: TextStyle(color: AppTheme.text, fontSize: 16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_caseId == null || _chartId == null) ...[
                if (vaultTargets.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: const Key('zr_save_case_picker_dropdown'),
                    value: '$targetCaseId::$targetChartId',
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10nOf(context).toolZrTargetCaseChart,
                      isDense: true,
                    ),
                    items: [
                      for (final t in vaultTargets)
                        DropdownMenuItem<String>(
                          value: '${t.caseId}::${t.chartId}',
                          child: Text(
                            t.displayTitle,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      final parts = v.split('::');
                      if (parts.length == 2) {
                        setDlg(() {
                          targetCaseId = parts[0];
                          targetChartId = parts[1];
                        });
                      }
                    },
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx, false);
                      Navigator.pushNamed(context, '/create_case');
                    },
                    icon: const Icon(PIcons.add, size: 16),
                    label: Text(l10nOf(context).toolZrCreateCaseFirst),
                  ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: titleCtrl,
                style: TextStyle(color: AppTheme.text),
                decoration: InputDecoration(labelText: l10nOf(context).toolZrBookmarkTitle),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 3,
                style: TextStyle(color: AppTheme.text),
                decoration: InputDecoration(
                  labelText: l10nOf(context).toolZrResearchNotesOptional,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                l10nOf(context).actionCancel,
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
            ElevatedButton(
              onPressed: (targetCaseId != null && targetChartId != null)
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text(l10nOf(context).toolZrSaveToCase),
            ),
          ],
        ),
      ),
    );

    final title = titleCtrl.text.trim();
    final notes = notesCtrl.text.trim();
    titleCtrl.dispose();
    notesCtrl.dispose();

    if (ok == true && targetCaseId != null && targetChartId != null) {
      final updated = ParabolaBridge().saveCaseZrPage(
        caseId: targetCaseId!,
        title: title.isNotEmpty ? title : defaultTitle,
        chartId: targetChartId!,
        lotIndex: _lotIndex,
        lotName: kLotNames[_lotIndex],
        spanYears: _spanYears,
        expandedKeys: _expandedKeys.toList(),
        notes: notes,
      );
      if (!mounted) return;
      if (updated != null && _ctx != null) {
        setState(() {
          _ctx = _ctx!.copyWith(caseId: targetCaseId, chartId: targetChartId);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated != null
                ? l10nOf(context).toolZrSavedPage(defaultTitle)
                : l10nOf(context).toolZrFailedToSaveZrPage,
          ),
        ),
      );
    }
  }

  Future<void> _load() async {
    final jdUt = ((_args?['jdUt'] ?? _args?['jd']) as num?)?.toDouble();
    final lat = (_args?['lat'] as num?)?.toDouble();
    final lon = (_args?['lon'] as num?)?.toDouble();
    final hsys = (_args?['hsys'] as String?) ?? 'P';
    if (jdUt == null || lat == null || lon == null) {
      setState(() {
        _loading = false;
        _error = l10nOf(context).toolZrNoChartSelected;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _childrenOf.clear();
      _expandedKeys.clear();
      _loadingKeys.clear();
    });

    try {
      _nowJd = nowUtcJd();
      final siderealAyanamsa = (_args?['siderealAyanamsa'] as num?)?.toInt();
      final siderealConfig = (_args?['siderealConfig'] as Map?)
          ?.cast<String, dynamic>();
      final (result, natal) = await compute(
        _zrIsolateEntry,
        _ZrArgs(
          jdUt,
          lat,
          lon,
          hsys,
          _spanYears,
          _lotIndex,
          siderealAyanamsa,
          siderealConfig,
        ),
      );
      if (!mounted) return;
      if (result == null) {
        setState(() {
          _loading = false;
          _error =
              l10nOf(context).toolZrComputeUnavailable;
        });
        return;
      }
      final l1 = (result['l1'] as List).cast<Map<String, dynamic>>();
      final l2 = (result['l2'] as List).cast<Map<String, dynamic>>();
      setState(() {
        _l1 = l1;
        _l1Keys = [for (final _ in l1) GlobalKey()];
        _natal = natal;
        for (var i = 0; i < l1.length; i++) {
          _childrenOf[_periodKey(l1[i])] = l2
              .where((c) => c['parent'] == i)
              .toList();
        }
        _expandedKeys.addAll(_pendingExpandedKeys ?? const []);
        _loading = false;
      });
      final restored = _pendingExpandedKeys != null;
      _pendingExpandedKeys = null;
      if (!restored && l1.any(_isPeriodActive)) await _jumpToCurrent();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = l10nOf(context).toolZrComputeFailed('$e');
      });
    }
  }

  Future<List<Map<String, dynamic>>> _ensureChildren(
    Map<String, dynamic> period,
  ) async {
    final key = _periodKey(period);
    if (_childrenOf.containsKey(key)) {
      return _childrenOf[key]!;
    }
    final level = (period['level'] as num).toInt();
    if (level >= kMaxZrLevel) return const [];

    setState(() => _loadingKeys.add(key));
    try {
      final children = await compute(
        _zrSubperiodsIsolateEntry,
        _ZrSubArgs(
          (period['startJd'] as num).toDouble(),
          (period['endJd'] as num).toDouble(),
          period['sign'] as String,
          level + 1,
        ),
      );
      if (mounted) {
        setState(() {
          _childrenOf[key] = children;
          _loadingKeys.remove(key);
        });
      }
      return children;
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
    if (_childrenOf.containsKey(key)) {
      setState(() => _expandedKeys.add(key));
      return;
    }
    final level = (period['level'] as num).toInt();
    if (level >= kMaxZrLevel) return;

    try {
      await _ensureChildren(period);
      if (mounted) {
        setState(() => _expandedKeys.add(key));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10nOf(context).toolZrSubperiodsFailed('$e'))));
    }
  }

  /// Automatically drills L1 -> L2 -> L3 -> L4 containing the current UTC JD
  /// and scrolls to the active L1 block.
  Future<void> _jumpToCurrent() async {
    if (_l1.isEmpty || _jumpingToNow) return;
    _nowJd = nowUtcJd();

    final l1Idx = _l1.indexWhere(_isPeriodActive);
    if (l1Idx < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10nOf(context).toolZrCurrentDateIsOutsideThis100YearZrSpan),
        ),
      );
      return;
    }

    setState(() => _jumpingToNow = true);
    try {
      final p1 = _l1[l1Idx];
      _expandedKeys.add(_periodKey(p1));

      final l2List = await _ensureChildren(p1);
      final p2 = l2List.where(_isPeriodActive).firstOrNull;
      if (p2 != null) {
        _expandedKeys.add(_periodKey(p2));
        final l3List = await _ensureChildren(p2);
        final p3 = l3List.where(_isPeriodActive).firstOrNull;
        if (p3 != null) {
          _expandedKeys.add(_periodKey(p3));
          await _ensureChildren(p3);
        }
      }

      if (!mounted) return;
      setState(() {});
      _scrollToL1(l1Idx);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10nOf(context).toolZrExpandFailed('$e'))),
        );
      }
    } finally {
      if (mounted) setState(() => _jumpingToNow = false);
    }
  }

  void _scrollToL1(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _l1Keys.elementAtOrNull(index)?.currentContext;
      if (row == null) return;
      Scrollable.ensureVisible(
        row,
        duration: MediaQuery.disableAnimationsOf(row)
            ? Duration.zero
            : const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _openL1(int index) {
    setState(() => _expandedKeys.add(_periodKey(_l1[index])));
    _scrollToL1(index);
  }

  /// "House 4 · Moon, Mars": what [sign] holds in this birth chart.
  String? _signInChart(String sign) {
    final asc = (_natal?['asc'] as num?)?.toDouble();
    final signIndex = _kSignOrder.indexOf(sign);
    if (asc == null || signIndex < 0) return null;
    final l10n = l10nOf(context);
    const classical = {
      'Sun', 'Moon', 'Mercury', 'Venus', 'Mars', 'Jupiter', 'Saturn', //
    };
    final planets = [
      for (final p in (_natal?['planets'] as List? ?? const []).whereType<Map>())
        if (classical.contains(p['name']) &&
            (p['signIndex'] as num?)?.toInt() == signIndex)
          localizeAstroName(l10n, '${p['name']}'),
    ];
    return [
      l10n.chartHouseN('${(signIndex - asc ~/ 30) % 12 + 1}'),
      if (planets.isNotEmpty) planets.join(', '),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final chartTitle = resolveChartTitle(_args, fallback: '');

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10nOf(context).toolZrZodiacalReleasing, overflow: TextOverflow.ellipsis),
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
              tooltip: l10nOf(context).zrCurrentButtonLabel,
              visualDensity: AppDensity.compact,
              onPressed: _jumpingToNow ? null : _jumpToCurrent,
              icon: _jumpingToNow
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 1.5,
                        valueColor: AlwaysStoppedAnimation<Color>(AppTheme.secondary),
                      ),
                    )
                  : Icon(
                      PIcons.my_location_rounded,
                      size: 18,
                      color: AppTheme.secondary,
                    ),
            ),
          if (!_loading && _l1.isNotEmpty)
            IconButton(
              key: const Key('zr_save_to_case_btn'),
              tooltip: l10nOf(context).zrSaveToCaseLabel,
              visualDensity: AppDensity.compact,
              onPressed: _saveToCaseDialog,
              icon: Icon(
                PIcons.bookmark_add_outlined,
                size: 18,
                color: AppTheme.primary,
              ),
            ),
          if (!_loading && _l1.isNotEmpty) PrintButton(key: const Key('zr_print_btn'), job: _printJob),
          if (!_loading && _l1.isNotEmpty)
            IconButton(
              key: const Key('zr_export_send_btn'),
              tooltip: l10nOf(context).toolZrExportZrReport,
              visualDensity: AppDensity.compact,
              icon: Icon(
                PIcons.ios_share_rounded,
                color: AppTheme.secondary,
                size: 18,
              ),
              onPressed: () {
                showExportAndSendSheet(
                  context,
                  printJob: _printJob,
                  artifactKind: 'zr',
                  title: 'ZR • ${kLotNames[_lotIndex]}',
                  caseId: _caseId,
                  itemId: _chartId,
                  jdUt: (_args?['jdUt'] as num?)?.toDouble(),
                  lat: (_args?['lat'] as num?)?.toDouble(),
                  lon: (_args?['lon'] as num?)?.toDouble(),
                  hsys: _args?['hsys'] as String?,
                  siderealAyanamsa: (_args?['siderealAyanamsa'] as num?)
                      ?.toInt(),
                  lotIndex: _lotIndex,
                );
              },
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildBody(),
    );
  }

  PrintJob _printJob(AppLocalizations l) => zrJob(
        l,
        title: [resolveChartTitle(_args, fallback: ''), l.progZr].where((s) => s.isNotEmpty).join(' — '),
        subtitle: localizeAstroName(l, kLotNames[_lotIndex]),
        periods: _l1,
        childrenOf: (p) => _childrenOf[_periodKey(p)] ?? const [],
        date: formatJdDay,
      );

  Widget _buildLotSelector() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: List.generate(kLotNames.length, (i) {
          final selected = _lotIndex == i;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                kLotNames[i],
                style: TextStyle(
                  color: selected ? Colors.white : AppTheme.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              selected: selected,
              selectedColor: AppTheme.primary,
              backgroundColor: AppTheme.surface,
              side: BorderSide(
                color: selected ? AppTheme.primary : AppTheme.border,
              ),
              onSelected: _loading
                  ? null
                  : (_) {
                      if (_lotIndex != i) {
                        setState(() => _lotIndex = i);
                        _load();
                      }
                    },
            ),
          );
        }),
      ),
    );
  }

  Widget _buildBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_ctx != null)
          ChartContextSelectorBar(
            current: _ctx!,
            onContextChanged: _applyContext,
          ),
        _buildLotSelector(),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator.adaptive()))
        else if (_error != null)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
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
                l10nOf(context).toolZrNoPeriodsComputed,
                style: TextStyle(color: AppTheme.textMuted),
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ZrLifeStrip(
              periods: _l1,
              birthJd: _birthJd,
              nowJd: _nowJd,
              onSelect: _openL1,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              l10nOf(context).toolZrDrillHint(
                localizeAstroName(l10nOf(context), kLotNames[_lotIndex])
                    .toUpperCase(),
                kMaxZrLevel,
              ),
              style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            // Built whole, a dozen rows at most, so any of them can be scrolled to.
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              // Its own Material, so rows scrolled away are clipped with it.
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (var i = 0; i < _l1.length; i++)
                      KeyedSubtree(
                        key: _l1Keys[i],
                        child: _buildPeriodNode(_l1[i], depth: 0),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPeriodNode(Map<String, dynamic> period, {required int depth}) {
    final key = _periodKey(period);
    final level = (period['level'] as num).toInt();
    final isLob = period['isLob'] as bool? ?? false;
    final isActive = _isPeriodActive(period);
    final sign = period['sign'] as String? ?? '?';
    final expanded = _expandedKeys.contains(key);
    final loading = _loadingKeys.contains(key);
    final canExpand = level < kMaxZrLevel;
    final inChart = level <= 2 ? _signInChart(sign) : null;

    final startStr = formatZrTimestamp(period['start'] as String, level);
    final endStr = formatZrTimestamp(period['end'] as String, level);

    return Padding(
      padding: EdgeInsets.only(
        left: depth == 0 ? 0 : 14.0,
        bottom: depth == 0 ? 12.0 : 6.0,
      ),
      child: Column(
        children: [
          ButtonInkWell(
            onTap: canExpand ? () => _toggleExpand(period) : null,
            borderRadius: BorderRadius.circular(depth == 0 ? 14.0 : 10.0),
            child: Ink(
              padding: EdgeInsets.all(depth == 0 ? 16.0 : 11.0),
              decoration: BoxDecoration(
                color: isActive
                    ? AppTheme.secondary.withValues(alpha: 0.1)
                    : depth == 0
                    ? (isLob ? const Color(0x0DFF4A6B) : AppTheme.surface)
                    : (isLob
                          ? const Color(0x1AFF4A6B)
                          : AppTheme.surfaceHighlight),
                borderRadius: BorderRadius.circular(depth == 0 ? 14.0 : 10.0),
                border: Border.all(
                  color: isActive
                      ? AppTheme.secondary
                      : isLob
                      ? AppTheme.error.withValues(alpha: depth == 0 ? 0.9 : 0.6)
                      : AppTheme.border,
                  width: isActive ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Text(
                          _glyphForSign(sign),
                          style: TextStyle(
                            color: isActive
                                ? AppTheme.secondary
                                : depth == 0
                                ? AppTheme.primaryText
                                : AppTheme.secondary,
                            fontSize: depth == 0 ? 22 : 14,
                            fontFamily: 'AstroSymbols',
                          ),
                        ),
                        SizedBox(width: depth == 0 ? 12 : 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    depth == 0 ? localizeAstroName(l10nOf(context), sign).toUpperCase() : localizeAstroName(l10nOf(context), sign),
                                    style: TextStyle(
                                      color: AppTheme.text,
                                      fontSize: depth == 0 ? 15 : 12,
                                      fontWeight: depth == 0
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                  ),
                                  _badge(
                                    'L$level',
                                    AppTheme.textMuted,
                                    AppTheme.surface,
                                  ),
                                  if (isActive)
                                    _badge(
                                      l10nOf(context).toolZrActive,
                                      Colors.black,
                                      AppTheme.secondary,
                                    ),
                                  if (isLob)
                                    _badge(l10nOf(context).toolObsLoosingOfBond,
                                        Colors.white, AppTheme.error),
                                ],
                              ),
                              if (depth == 0) ...[
                                const SizedBox(height: 3),
                                Text(
                                  l10nOf(context).toolZrRuledBy(localizeAstroName(l10nOf(context), '${period['ruler']}')),
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                              if (inChart != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  inChart,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 3),
                              if (level <= 2)
                                Text(
                                  l10nOf(context).toolZrAge(
                                    ageAt((period['startJd'] as num).toDouble(),
                                        _birthJd),
                                    ageAt((period['endJd'] as num).toDouble(),
                                        _birthJd),
                                  ),
                                  style: TextStyle(
                                    color: isActive
                                        ? AppTheme.text
                                        : AppTheme.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              Text(
                                '$startStr → $endStr',
                                style: TextStyle(
                                  color: isActive
                                      ? AppTheme.text
                                      : AppTheme.textMuted,
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (loading)
                        Padding(
                          padding: EdgeInsets.only(left: 8),
                          child: SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator.adaptive(
                              strokeWidth: 1.5,
                              valueColor: AlwaysStoppedAnimation<Color>(AppTheme.secondary),
                            ),
                          ),
                        )
                      else if (canExpand)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            expanded
                                ? PIcons.expand_less_rounded
                                : PIcons.expand_more_rounded,
                            color: AppTheme.textMuted,
                            size: 18,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            ...(_childrenOf[key] ?? const []).map(
              (child) => _buildPeriodNode(child, depth: depth + 1),
            ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color fg, Color bg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );
}
