import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../utils/civil_time.dart';
import '../l10n/locale_format.dart';
import '../l10n/astro_names.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../theme.dart';
import '../ffi_bridge.dart';
import '../services/case_tab_session.dart';
import '../services/user_location_service.dart';
import '../widgets/chart_context_selector_bar.dart';
import '../icons/parabola_icons.dart';
import '../widgets/button_ink_well.dart';

String _kindLabel(AppLocalizations l, String kind) => switch (kind) {
      'New' => l.featPsPhaseNewMoon,
      'Full' => l.featPsPhaseFullMoon,
      'SolarEclipse' => l.featLunSolarEclipse,
      'LunarEclipse' => l.featLunLunarEclipse,
      _ => kind,
    };

String _linkLabel(AppLocalizations l, String kind) => switch (kind) {
      'Prenatal' => l.featLunPrenatal,
      'CurrentCycleNew' => l.featLunCycleNew,
      'CurrentCycleFull' => l.featLunCycleFull,
      'PreviousEclipseOnAxis' => l.featLunPrevEclipse,
      'PreviousSameSign' => l.featLunPrevSameSign,
      _ => kind,
    };

const List<double> _kWindowOptions = [30.0, 60.0, 180.0, 365.0];

double? _asDouble(dynamic v) => v is num ? v.toDouble() : null;

class _LunationsCtxArgs {
  final double jdEvent, daysBefore, daysAfter;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;
  const _LunationsCtxArgs(
    this.jdEvent,
    this.daysBefore,
    this.daysAfter,
    this.siderealAyanamsa,
    this.siderealConfig,
  );
}

Map<String, dynamic>? _lunationCtxIsolateEntry(_LunationsCtxArgs args) {
  return ParabolaBridge().getLunationContext(
    jdEvent: args.jdEvent,
    daysBefore: args.daysBefore,
    daysAfter: args.daysAfter,
    siderealAyanamsa: args.siderealAyanamsa,
    siderealConfig: args.siderealConfig,
  );
}

class LunationsViewScreen extends StatefulWidget {
  const LunationsViewScreen({super.key});

  @override
  State<LunationsViewScreen> createState() => _LunationsViewScreenState();
}

class _LunationsViewScreenState extends State<LunationsViewScreen> {
  Map<String, dynamic>? _args;
  bool _loading = true;
  String? _error;

  double _windowDays = 60.0;
  Map<String, dynamic>? _context;
  List<Map<String, dynamic>> _lunations = const [];
  ResolvedChartContext? _ctx;
  AppLocalizations get _l => l10nOf(context);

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
      _load();
    }
  }

  void _applyContext(ResolvedChartContext next) {
    setState(() {
      _ctx = next;
      _args = {
        ...(_args ?? const {}),
        ...next.toChartArgs(),
      };
    });
    _load();
  }

  Future<void> _load() async {
    final jdUt = _asDouble(_args?['jdUt']);
    if (jdUt == null) {
      setState(() {
        _loading = false;
        _error = _l.featLunNoChart;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final siderealAyanamsa = (_args?['siderealAyanamsa'] as num?)?.toInt();
      final siderealConfig =
          (_args?['siderealConfig'] as Map?)?.cast<String, dynamic>();
      final ctx = await compute(
        _lunationCtxIsolateEntry,
        _LunationsCtxArgs(
          jdUt,
          _windowDays,
          _windowDays,
          siderealAyanamsa,
          siderealConfig,
        ),
      );
      if (!mounted) return;
      if (ctx == null) {
        setState(() {
          _loading = false;
          _error = _l.featLunScanFailed;
        });
        return;
      }
      final events = ((ctx['events'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList()
        ..sort((a, b) => (a['jd'] as num).compareTo(b['jd'] as num));

      setState(() {
        _context = ctx;
        _lunations = events;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _l.featLunScanError('$e');
      });
    }
  }

  void _openLunationChart(Map<String, dynamic> l) {
    final jd = (l['jd'] as num).toDouble();
    final kind = l['kind'] as String? ?? 'Lunation';
    final label = _kindLabel(_l, kind);
    final dateStr = formatJdLocal(jd);
    final fallbackLoc = UserLocationService.instance.currentLocation;
    final lat = _asDouble(_args?['lat']) ?? fallbackLoc.lat;
    final lon = _asDouble(_args?['lon']) ?? fallbackLoc.lon;
    final hasLoc = (_args?['hasLocation'] as bool?) ?? true;
    final locName = (_args?['location'] as String?) ?? fallbackLoc.locationName;

    CaseTabSessionManager.instance.deriveChartAndOpenTab(
      context: context,
      caseId: (_args?['caseId'] as String?)?.trim(),
      caseTitle: (_args?['caseTitle'] as String?)?.trim(),
      sourceChartId: (_args?['chartId'] as String?)?.trim(),
      label: '$label ($dateStr)',
      jdUt: jd,
      lat: lat,
      lon: lon,
      hasLocation: hasLoc,
      locationName: locName,
      hsys: (_args?['hsys'] as String?) ?? 'W',
      siderealAyanamsa: (_args?['siderealAyanamsa'] as num?)?.toInt(),
      siderealConfig:
          (_args?['siderealConfig'] as Map?)?.cast<String, dynamic>(),
      role: 'event',
      sourceFormat: 'parabola_derived_lunation',
      extraChartArgs: {'date': dateStr},
    );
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
            Text(
              _l.featLunTitle,
              overflow: TextOverflow.ellipsis,
            ),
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
          if (_lunations.isNotEmpty)
            PrintButton(
              key: const Key('lunations_print_btn'),
              job: (l) => eventsJob(
                l,
                title: l.featLunTitle,
                subtitle: chartTitle,
                columns: [l.printDate, l.caseCreateRoleEvent, l.printColPosition],
                rows: [
                  for (final e in _lunations)
                    [
                      formatJdLocal((e['jd'] as num).toDouble(), weekday: false),
                      localizeAstroPhrase(l, '${e['kind'] ?? ''}'),
                      formatSignDms((e['eclipticLongitude'] as num?)?.toDouble() ?? 0, includeSeconds: false),
                    ],
                ],
              ),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildWindowSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Text(
            _l.featLunWindow,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _kWindowOptions.map((days) {
                  final selected = _windowDays == days;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        '±${_l.featLunDaysShort('${days.toInt()}')}',
                        style: TextStyle(
                          color: selected ? Colors.white : AppTheme.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      selected: selected,
                      selectedColor: AppTheme.primary,
                      backgroundColor: AppTheme.surface,
                      side: BorderSide(
                          color: selected ? AppTheme.primary : AppTheme.border),
                      onSelected: _loading
                          ? null
                          : (_) {
                              if (_windowDays != days) {
                                setState(() => _windowDays = days);
                                _load();
                              }
                            },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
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
        _buildWindowSelector(),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator.adaptive()))
        else if (_error != null)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text(_error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.textMuted)),
              ),
            ),
          )
        else
          Expanded(
            child: CustomScrollView(
              slivers: [
                if (_context != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: _buildForensicsCard(_context!),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      _l.featLunTimeline(_windowDays.toInt(), _lunations.length),
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ),
                if (_lunations.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(_l.featLunNone,
                          style: TextStyle(color: AppTheme.textMuted)),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16.0, vertical: 10.0),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildTile(_lunations[index]),
                        childCount: _lunations.length,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildForensicsCard(Map<String, dynamic> ctx) {
    final isVoc = ctx['isMoonVoidOfCourse'] as bool? ?? false;
    final phaseName = ctx['moonPhaseName'] as String? ?? '—';
    final phaseDeg = (ctx['moonPhaseDeg'] as num?)?.toDouble() ?? 0.0;
    final links = ((ctx['links'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PIcons.nightlight_round,
                  color: AppTheme.secondary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$phaseName (${phaseDeg.toStringAsFixed(1)}°)',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (isVoc ? AppTheme.error : AppTheme.success)
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isVoc ? _l.featLunVoc : _l.featLunInCourse,
                  style: TextStyle(
                    color: isVoc ? AppTheme.error : AppTheme.success,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          if (links.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _l.featLunLinks,
              style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            ...links.map((link) {
              final linkKind = link['linkKind'] as String? ?? '';
              final orbDays = (link['orbDays'] as num?)?.toDouble() ?? 0.0;
              final lun = (link['lunation'] as Map).cast<String, dynamic>();
              final lKind = lun['kind'] as String? ?? '';
              final lLon = (lun['eclipticLongitude'] as num).toDouble();
              final lJd = (lun['jd'] as num).toDouble();
              final isEclipse = lun['isEclipse'] as bool? ?? false;

              return ButtonInkWell(
                onTap: () => _openLunationChart(lun),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isEclipse
                          ? AppTheme.primary.withValues(alpha: 0.6)
                          : AppTheme.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_linkLabel(_l, linkKind)} • ${_kindLabel(_l, lKind)}',
                              style: TextStyle(
                                color: isEclipse
                                    ? AppTheme.primaryText
                                    : AppTheme.text,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              formatJdLocal(lJd),
                              style: TextStyle(
                                  color: AppTheme.textMuted, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatSignDms(lLon, includeSeconds: false),
                            style: TextStyle(
                              color: AppTheme.secondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            _l.featLunOrbDays(formatDecimal(orbDays, 1)),
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 10),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildTile(Map<String, dynamic> l) {
    final kind = l['kind'] as String;
    final isEclipse = l['isEclipse'] as bool? ?? false;
    final lon = (l['eclipticLongitude'] as num).toDouble();
    final jd = (l['jd'] as num).toDouble();
    final eventJd = _asDouble(_args?['jdUt']) ?? jd;
    final deltaDays = jd - eventJd;
    final deltaLabel = deltaDays >= 0
        ? '+${_l.featLunDaysShort(formatDecimal(deltaDays, 1))}'
        : _l.featLunDaysShort(formatDecimal(deltaDays, 1));

    final dateStr = formatJdLocal(jd);
    final nodeOrb = (l['nodeOrb'] as num).toDouble();
    final posStr = formatSignDms(lon, includeSeconds: false);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14.0),
      child: ButtonInkWell(
        onTap: () => _openLunationChart(l),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isEclipse ? AppTheme.primary : AppTheme.border,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: isEclipse
                      ? AppTheme.primary
                      : (kind == 'Full'
                          ? AppTheme.secondary
                          : AppTheme.textMuted),
                  shape: BoxShape.circle,
                  boxShadow: isEclipse
                      ? [
                          BoxShadow(
                              color: AppTheme.primary.withValues(alpha: 0.8),
                              blurRadius: 8)
                        ]
                      : null,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          _kindLabel(_l, kind).toUpperCase(),
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          deltaLabel,
                          style: TextStyle(
                              color: AppTheme.textMuted, fontSize: 10),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(dateStr,
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 11)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    posStr,
                    style: TextStyle(
                      color: AppTheme.secondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  if (isEclipse)
                    Text(
                      _l.featLunNode(formatDecimal(nodeOrb, 2)),
                      style: TextStyle(
                        color: AppTheme.error,
                        fontWeight: FontWeight.w600,
                        fontSize: 10,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 6),
              Icon(PIcons.chevron_right,
                  size: 18, color: AppTheme.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
