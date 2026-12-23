import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../print/print_document.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../services/case_tab_session.dart';
import '../theme.dart';
import '../timeline/chart_timeline_scrubber.dart';
import '../timeline/timeline_controller.dart';
import '../timeline/timeline_models.dart';
import '../widgets/export_and_send_sheet.dart';
import 'chart_wheel_painter.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

class YearEphemerisScreen extends StatefulWidget {
  final Map<String, dynamic>? initialData;

  const YearEphemerisScreen({super.key, this.initialData});

  @override
  State<YearEphemerisScreen> createState() => _YearEphemerisScreenState();
}

class _YearEphemerisScreenState extends State<YearEphemerisScreen> {
  AppLocalizations get _l => l10nOf(context);
  int _year = DateTime.now().toUtc().year;
  String? _locationName;
  double? _lat;
  double? _lon;
  int? _siderealAyanamsa;
  Map<String, dynamic>? _siderealConfig;
  String? _caseId;
  String? _caseTitle;

  bool _initializedArgs = false;
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _data;
  String _categoryFilter = 'all'; // all | ingress | station | lunation | aspect
  TimelineController? _yearTimeline;

  @override
  void dispose() {
    _yearTimeline?.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initializedArgs) return;
    _initializedArgs = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      _year = (args['year'] as num?)?.toInt() ?? _year;
      _locationName = args['locationName'] as String?;
      _lat = (args['lat'] as num?)?.toDouble();
      _lon = (args['lon'] as num?)?.toDouble();
      _siderealAyanamsa = (args['siderealAyanamsa'] as num?)?.toInt();
      _siderealConfig =
          (args['siderealConfig'] as Map?)?.cast<String, dynamic>();
      _caseId = args['caseId'] as String?;
      _caseTitle = args['caseTitle'] as String?;
    }

    if (widget.initialData != null) {
      _data = widget.initialData;
      _year = (_data!['year'] as num?)?.toInt() ?? _year;
      _initYearTimeline();
    } else {
      _loadYear();
    }
  }

  double _yearStartJd(int yr) =>
      parseFlexibleTimelineInputToJd('${yr.toString()}-01-01', everyday: false);

  void _initYearTimeline() {
    final jdStart = _yearStartJd(_year);
    final jdEnd = _yearStartJd(_year + 1);
    final hasLoc = _lat != null && _lon != null;
    final months = asMapList(_data?['months']);

    final customChapters = <TimelineChapterModel>[];
    for (final m in months) {
      for (final ev in asMapList(m['events'])) {
        final jd = (ev['jdUt'] as num?)?.toDouble();
        final title = (ev['title'] as String?) ?? '';
        final cat = (ev['category'] as String?) ?? 'aspect';
        if (jd == null || title.isEmpty || jd < jdStart || jd > jdEnd) continue;
        final prog = ((jd - jdStart) / math.max(1.0, jdEnd - jdStart)).clamp(0.0, 1.0);
        final glyph = switch (cat) {
          'lunation' => '🌑',
          'station' => '℞',
          'ingress' => '➜',
          _ => '✶',
        };
        customChapters.add(
          TimelineChapterModel(
            id: 'yr_${customChapters.length}',
            jdUt: jd,
            progress: prog,
            displayUtc: (ev['utcDate'] as String?) ?? deepTimeJdToDisplayUtc(jd),
            title: title,
            category: cat,
            glyph: glyph,
          ),
        );
        if (customChapters.length >= 24) break;
      }
      if (customChapters.length >= 24) break;
    }

    final spec = TimelineSpecModel(
      title: _l.featYeActivityTitle('$_year'),
      jdStartUt: jdStart,
      jdEndUt: jdEnd,
      hasLocation: hasLoc,
      lat: _lat ?? 51.4779,
      lon: _lon ?? -0.0015,
      locationName: _locationName ?? (hasLoc ? _l.featYeObserverLocation : null),
      hsys: 'W',
      siderealAyanamsa: _siderealAyanamsa,
      siderealConfig: _siderealConfig,
      keyframeCount: 73,
      customChapters: customChapters,
    );

    _yearTimeline?.dispose();
    final ctrl = TimelineController(
      initialSpec: spec,
      initialJd: 0.5 * (jdStart + jdEnd),
    );
    _yearTimeline = ctrl;
    Future.microtask(() {
      if (mounted && _yearTimeline == ctrl) {
        ctrl.loadSpec(spec, initialJd: jdStart + 0.5 * (jdEnd - jdStart));
      }
    });
  }

  Future<void> _loadYear() async {
    if (!ParabolaBridge.isAvailable) {
      setState(() {
        _loading = false;
        _error = _l.featYeLibUnavailable;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final res = ParabolaBridge().getYearEphemeris(
        year: _year,
        lat: _lat,
        lon: _lon,
        siderealAyanamsa: _siderealAyanamsa,
        siderealConfig: _siderealConfig,
      );
      if (!mounted) return;
      if (res == null) {
        setState(() {
          _loading = false;
          _error = _l.featYeComputeFailed('$_year');
        });
        return;
      }
      setState(() {
        _data = res;
        _loading = false;
      });
      _initYearTimeline();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _l.featYeLoadError('$_year', '$e');
      });
    }
  }

  void _changeYear(int nextYear) {
    setState(() {
      _year = nextYear.clamp(-3000, 3000);
    });
    _loadYear();
  }

  Future<void> _pickYearDialog() async {
    final ctrl = TextEditingController(text: _year.toString());
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(_l.featYeSelectYear,
            style: TextStyle(color: AppTheme.text, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: TextStyle(color: AppTheme.text),
          decoration: InputDecoration(
            labelText: _l.featYeYearLabel,
            hintText: _l.featYeYearHint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_l.actionCancel, style: TextStyle(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            onPressed: () {
              final y = int.tryParse(ctrl.text.trim());
              if (y != null) {
                Navigator.pop(ctx, y);
              }
            },
            child: Text(_l.featYeLoadYear),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (picked != null && picked != _year) {
      _changeYear(picked);
    }
  }

  Future<void> _addMonthToCase(int month, String monthName) async {
    if (_caseId == null || !ParabolaBridge.isAvailable) return;
    final updated = ParabolaBridge().upsertCaseChart(
      caseId: _caseId!,
      chart: {
        'label': _l.featYeMonthProfile(monthName, '$_year'),
        'role': 'event',
        'year': _year,
        'month': month,
        'timeType': 'UNKNOWN',
        if (_locationName != null && _locationName!.isNotEmpty)
          'locationName': _locationName,
        'lat': ?_lat,
        'lon': ?_lon,
        'hsys': 'W',
        'siderealAyanamsa': ?_siderealAyanamsa,
      },
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updated != null
              ? _l.featYeAddedMonth(monthName, '$_year', _caseTitle ?? _l.featSkyCaseFallback)
              : _l.featYeAddMonthFailed,
        ),
      ),
    );
  }

  void _openMomentInChart(double jdUt, String title) {
    final dt = jdToUtcDateTime(jdUt);
    final hasLoc = _lat != null && _lon != null;
    CaseTabSessionManager.instance.deriveChartAndOpenTab(
      context: context,
      caseId: _caseId,
      caseTitle: _caseTitle,
      sourceChartId: null,
      label: title,
      jdUt: jdUt,
      lat: _lat ?? 51.4779,
      lon: _lon ?? -0.0015,
      hasLocation: hasLoc,
      locationName: _locationName ?? (hasLoc ? _l.featYeObserverHorizon : null),
      siderealAyanamsa: _siderealAyanamsa,
      siderealConfig: _siderealConfig,
      role: 'event',
      sourceFormat: 'parabola_derived_ephemeris',
      extraChartArgs: {
        'name': title,
        'date':
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}',
        'time':
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}',
      },
    );
  }

  void _openMomentInPlanetarium(double jdUt, String title) {
    Navigator.pushNamed(
      context,
      '/planetarium',
      arguments: {
        'jdUt': jdUt,
        'lat': ?_lat,
        'lon': ?_lon,
        'locationName': ?_locationName,
        'label': title,
      },
    );
  }

  PrintJob? _printJob(AppLocalizations l) => _data == null ? null : yearEphemerisJob(l, _data!, title: l.featYeExportTitle('$_year'));

  @override
  Widget build(BuildContext context) {
    final zodiacMode = (_data?['zodiacMode'] as String?) ??
        (_siderealAyanamsa == null ? _l.featYeTropical : _l.featYeSidereal);
    final locationNotes = _data?['locationNotes'] as String?;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _l.featYeTitle('$_year'),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              _caseTitle != null && _caseTitle!.isNotEmpty
                  ? '${zodiacMode.toUpperCase()} • $_caseTitle'
                  : zodiacMode.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.secondary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
        actions: [
          const LanguageQuickToggleButton(),
          IconButton(
            tooltip: _l.featYePrevYear,
            visualDensity: AppDensity.compact,
            icon: Icon(PIcons.chevron_left_rounded, color: AppTheme.text),
            onPressed: () => _changeYear(_year - 1),
          ),
          // The bar cannot grow: at very large text the year scales down to fit.
          Flexible(
            child: TextButton(
              style: TextButton.styleFrom(
                visualDensity: AppDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(44, 32),
              ),
              onPressed: _pickYearDialog,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$_year',
                  softWrap: false,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: _l.featYeNextYear,
            visualDensity: AppDensity.compact,
            icon: Icon(PIcons.chevron_right_rounded, color: AppTheme.text),
            onPressed: () => _changeYear(_year + 1),
          ),
          if (_data != null) PrintButton(key: const Key('ephemeris_print_btn'), job: _printJob),
          IconButton(
            key: const Key('ephemeris_export_send_btn'),
            tooltip: _l.featYeExport,
            visualDensity: AppDensity.compact,
            icon: Icon(PIcons.ios_share_rounded, color: AppTheme.secondary, size: 18),
            onPressed: () {
              showExportAndSendSheet(
                context,
                printJob: _printJob,
                artifactKind: 'ephemeris',
                title: _l.featYeExportTitle('$_year'),
                year: _year,
                lat: _lat,
                lon: _lon,
                siderealAyanamsa: _siderealAyanamsa,
              );
            },
          ),
          IconButton(
            tooltip: _siderealAyanamsa == null
                ? _l.featYeToSidereal
                : _l.featYeToTropical,
            visualDensity: AppDensity.compact,
            icon: Icon(
              PIcons.brightness_5_rounded,
              color: _siderealAyanamsa == null
                  ? AppTheme.textMuted
                  : AppTheme.secondary,
            ),
            onPressed: () {
              setState(() {
                _siderealAyanamsa = _siderealAyanamsa == null ? 1 : null;
              });
              _loadYear();
            },
          ),
          const SizedBox(width: 2),
        ],
      ),
      body: _loading
          ? Center(
              child: CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary)),
            )
          : _error != null
              ? _buildErrorView()
              : _buildContent(locationNotes),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PIcons.auto_awesome_outlined,
                color: AppTheme.textMuted, size: 42),
            const SizedBox(height: 12),
            Text(
              _error ?? _l.featYeNoData,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadYear,
              icon: const Icon(PIcons.refresh_rounded, size: 18),
              label: Text(_l.actionRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(String? locationNotes) {
    final annualBodies = asMapList(_data?['annualBodies']);
    final months = asMapList(_data?['months']);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopSummaryBanner(locationNotes, months),
          if (_yearTimeline != null) ...[
            const SizedBox(height: 12),
            _buildYearTimelineSection(),
          ],
          const SizedBox(height: 14),
          if (annualBodies.isNotEmpty) ...[
            _buildSectionHeader(_l.featYeResidencies),
            const SizedBox(height: 10),
            _buildAnnualBodiesCard(annualBodies),
            const SizedBox(height: 18),
          ],
          _buildCategoryFilters(),
          const SizedBox(height: 14),
          _buildSectionHeader(_l.featYeMonthByMonth('$_year')),
          const SizedBox(height: 10),
          if (months.isEmpty)
            Text(
              _l.featYeNoMonthly,
              style: TextStyle(color: AppTheme.textMuted),
            )
          else
            ...months.map(_buildMonthCard),
        ],
      ),
    );
  }

  Widget _buildYearTimelineSection() {
    final ctrl = _yearTimeline!;
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final frame = ctrl.currentFrame;
        final peakLabel = frame?.activityLabel;
        return Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          clipBehavior: Clip.none,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Row(
                  children: [
                    Icon(PIcons.show_chart_rounded,
                        size: 16, color: AppTheme.secondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _l.featYeActivityHeader('$_year'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    if (peakLabel != null && peakLabel.isNotEmpty)
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.gold.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppTheme.gold.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            peakLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.gold,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              ChartTimelineScrubberBar(
                key: const Key('year_ephemeris_timeline_scrubber'),
                controller: ctrl,
                compact: true,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopSummaryBanner(
    String? locationNotes,
    List<Map<String, dynamic>> months,
  ) {
    final hasLoc = _lat != null && _lon != null;
    final jan1Jd = _yearStartJd(_year);

    int ingressCnt = 0;
    int stationCnt = 0;
    int lunationCnt = 0;
    int aspectCnt = 0;
    for (final m in months) {
      for (final raw in asMapList(m['events'])) {
        switch (raw['category'] as String? ?? '') {
          case 'ingress':
            ingressCnt++;
          case 'station':
            stationCnt++;
          case 'lunation':
            lunationCnt++;
          case 'aspect':
            aspectCnt++;
        }
      }
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _pillBadge(
                badgeKey: const Key('year_ephemeris_last_resort_badge'),
                label: _l.featYeFallbackBadge,
                color: AppTheme.warning,
                hPad: 8,
                vPad: 3,
                bgAlpha: 0.16,
                borderAlpha: 0.45,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
              Text(
                _l.featYeCounts('$ingressCnt', '$stationCnt', '$lunationCnt', '$aspectCnt'),
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _l.featYeLastResort,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                hasLoc ? PIcons.public_rounded : PIcons.blur_on_rounded,
                color: AppTheme.secondary,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  hasLoc
                      ? (_locationName ??
                          '${_lat!.toStringAsFixed(2)}, ${_lon!.toStringAsFixed(2)}')
                      : _l.featYeGlobalProfile,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (locationNotes != null && locationNotes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              locationNotes,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _bannerActionButton(
                label: _l.featYeYearWheel,
                icon: PIcons.donut_large_rounded,
                color: AppTheme.primary,
                onPressed: () =>
                    _openMomentInChart(jan1Jd, _l.featYeSparseProfile('$_year')),
              ),
              if (_yearTimeline != null)
                _bannerActionButton(
                  label: _l.featYeOpenScrubbed,
                  icon: PIcons.play_circle_outline_rounded,
                  color: AppTheme.gold,
                  onPressed: () => _openMomentInChart(
                    _yearTimeline!.currentJd,
                    _l.featYeMomentChart(deepTimeJdToDisplayUtc(_yearTimeline!.currentJd)),
                  ),
                ),
              _bannerActionButton(
                label: _l.featYePlanetarium,
                icon: PIcons.auto_awesome_rounded,
                color: AppTheme.secondary,
                onPressed: () =>
                    _openMomentInPlanetarium(jan1Jd, _l.featYeSky('$_year')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pillBadge({
    Key? badgeKey,
    required String label,
    required Color color,
    double hPad = 7,
    double vPad = 2,
    double bgAlpha = 0.14,
    double borderAlpha = 0.35,
    double fontSize = 10,
    FontWeight fontWeight = FontWeight.w700,
    double? letterSpacing,
  }) {
    return Container(
      key: badgeKey,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      decoration: BoxDecoration(
        color: color.withValues(alpha: bgAlpha),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: borderAlpha)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          letterSpacing: letterSpacing,
        ),
      ),
    );
  }

  Widget _bannerActionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.5)),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Semantics(header: true, child: Text(
      title,
      style: TextStyle(
        color: AppTheme.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.5,
      ),
    ));
  }

  double? _utcStringToYearFraction(String raw, double yrStart, double yrEnd) {
    try {
      final clean = raw.trim().split(' ').first;
      if (clean.isEmpty) return null;
      final jd = parseFlexibleTimelineInputToJd(clean);
      return ((jd - yrStart) / math.max(1.0, yrEnd - yrStart)).clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  Widget _buildAnnualBodiesCard(List<Map<String, dynamic>> bodies) {
    final yrStart = _yearStartJd(_year);
    final yrEnd = _yearStartJd(_year + 1);
    const monthLetters = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: monthLetters
                  .map(
                    (m) => Expanded(
                      child: Text(
                        m,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          ...bodies.map((b) {
            final name = b['name'] as String? ?? '';
            final minLon = (b['minLon'] as num?)?.toDouble() ?? 0.0;
            final maxLon = (b['maxLon'] as num?)?.toDouble() ?? 0.0;
            final residencies = asMapList(b['signResidencies']);
            final retros = asMapList(b['retrogradeWindows']);

            final retroSpans = <({double start, double end})>[];
            for (final rw in retros) {
              final sRaw = rw['startUtc']?.toString() ?? '';
              final eRaw = rw['endUtc']?.toString() ?? '';
              final sFrac = _utcStringToYearFraction(sRaw, yrStart, yrEnd);
              final eFrac = _utcStringToYearFraction(eRaw, yrStart, yrEnd);
              if (sFrac != null && eFrac != null) {
                retroSpans.add((
                  start: math.min(sFrac, eFrac),
                  end: math.max(sFrac, eFrac),
                ));
              }
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: AppTheme.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        bodyGlyph(name),
                        style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 16,
                          fontFamily: 'AstroSymbols',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          localizeAstroName(_l, name),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _l.featYeSpan(formatDecimal(minLon, 1), formatDecimal(maxLon, 1)),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (residencies.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 22,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _PlanetaryYearTimelineTrack(
                          residencies: residencies,
                          retroSpans: retroSpans,
                          zodiacColors: kZodiacColors,
                          errorColor: AppTheme.error,
                          borderColor: AppTheme.border,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: residencies.map((r) {
                        final sIdx = (r['signIndex'] as num?)?.toInt() ?? 0;
                        final pct = (r['sharePct'] as num?)?.toDouble() ?? 0.0;
                        final col = kZodiacColors[sIdx % kZodiacColors.length];
                        return _pillBadge(
                          label: '${r['signName']} ${pct.toStringAsFixed(0)}%',
                          color: col,
                        );
                      }).toList(),
                    ),
                  ],
                  if (retros.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: retros
                          .map((rw) => _pillBadge(
                                label:
                                    '℞ ${rw['startUtc']} → ${rw['endUtc']} (${rw['startSign']}–${rw['endSign']})',
                                color: AppTheme.error,
                                bgAlpha: 0.12,
                                fontWeight: FontWeight.w600,
                              ))
                          .toList(),
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCategoryFilters() {
    final items = [
      ('all', _l.featYeAllEvents),
      ('ingress', _l.featSkyKindIngresses),
      ('station', _l.featSkyKindStations),
      ('lunation', _l.featYeLunationsEclipses),
      ('aspect', _l.featYeOuterAspects),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: items.map((item) {
          final selected = _categoryFilter == item.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                item.$2,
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
                color: selected ? AppTheme.primary : AppTheme.border,
              ),
              onSelected: (_) => setState(() => _categoryFilter = item.$1),
            ),
          );
        }).toList(),
      ),
    );
  }

  Color _categoryColor(String cat) {
    switch (cat) {
      case 'ingress':
        return AppTheme.secondary;
      case 'station':
        return AppTheme.warning;
      case 'lunation':
        return AppTheme.gold;
      case 'aspect':
        return AppTheme.primary;
      default:
        return AppTheme.textMuted;
    }
  }

  Widget _buildMonthCard(Map<String, dynamic> monthMap) {
    final month = (monthMap['month'] as num?)?.toInt() ?? 1;
    // The core reports English month names; other languages format their own.
    final coreName = monthMap['monthName'] as String? ?? 'Month $month';
    final monthName =
        _l.localeName.startsWith('en') ? coreName : appDateFormat('MMMM').format(DateTime(2000, month));
    final fastSigns = ((monthMap['fastBodySigns'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final events = asMapList(monthMap['events'])
        .where((e) =>
            _categoryFilter == 'all' || e['category'] == _categoryFilter)
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                monthName.toUpperCase(),
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              Wrap(
                children: [
                  if (_caseId != null)
                    TextButton.icon(
                      onPressed: () => _addMonthToCase(month, monthName),
                      icon: const Icon(PIcons.add_circle_outline_rounded, size: 15),
                      label: Text(_l.featYeAddMonthChart),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.secondary,
                        visualDensity: AppDensity.compact,
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () {
                      final wheelTitle = _l.featYeMonthProfile(monthName, '$_year');
                      final hasLoc = _lat != null && _lon != null;
                      final midJd = utcDateTimeToJd(
                        DateTime.utc(_year, month, 15, 12, 0, 0),
                      );
                      CaseTabSessionManager.instance.deriveChartAndOpenTab(
                        context: context,
                        caseId: _caseId,
                        caseTitle: _caseTitle,
                        sourceChartId: null,
                        label: wheelTitle,
                        jdUt: midJd,
                        lat: _lat ?? 51.4779,
                        lon: _lon ?? -0.0015,
                        hasLocation: hasLoc,
                        locationName: _locationName ?? _l.featYeHouseless,
                        siderealAyanamsa: _siderealAyanamsa,
                        siderealConfig: _siderealConfig,
                        role: 'event',
                        sourceFormat: 'parabola_derived_ephemeris',
                        extraChartArgs: {
                          'name': wheelTitle,
                          'datePrecision': 'year_month',
                          'year': _year,
                          'month': month,
                          'timeType': 'UNKNOWN',
                        },
                      );
                    },
                    icon: const Icon(PIcons.donut_small_rounded, size: 15),
                    label: Text(_l.featYeSparseWheel),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      visualDensity: AppDensity.compact,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (fastSigns.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: fastSigns
                  .map(
                    (s) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceHighlight,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Text(
                        localizeAstroPhrase(_l, s),
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          if (events.isEmpty)
            Text(
              _l.featYeNoMonthEvents,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            )
          else
            ...events.map((ev) {
              final cat = (ev['category'] as String?) ?? 'event';
              final color = _categoryColor(cat);
              final title = (ev['title'] as String?) ?? '';
              final detail = (ev['detail'] as String?) ?? '';
              final utcDate = (ev['utcDate'] as String?) ?? '';
              final jdUt = (ev['jdUt'] as num?)?.toDouble();

              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: AppTheme.background.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: jdUt == null
                        ? null
                        : () => _openMomentInChart(jdUt, title),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  cat.toUpperCase(),
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  utcDate,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                              if (jdUt != null) ...[
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () =>
                                      _openMomentInPlanetarium(jdUt, title),
                                  child: Text(
                                    _l.featYeSky2,
                                    style: TextStyle(
                                      color: AppTheme.secondary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            localizeAstroPhrase(_l, title),
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (detail.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              localizeAstroPhrase(_l, detail),
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _PlanetaryYearTimelineTrack extends CustomPainter {
  final List<Map<String, dynamic>> residencies;
  final List<({double start, double end})> retroSpans;
  final List<Color> zodiacColors;
  final Color errorColor;
  final Color borderColor;

  const _PlanetaryYearTimelineTrack({
    required this.residencies,
    required this.retroSpans,
    required this.zodiacColors,
    required this.errorColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final barRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 2, w, h - 8),
      const Radius.circular(5),
    );

    canvas.save();
    canvas.clipRRect(barRect);

    double totalPct = 0.0;
    for (final r in residencies) {
      totalPct += ((r['sharePct'] as num?)?.toDouble() ?? 10.0).clamp(0.5, 100.0);
    }
    if (totalPct <= 0.0) totalPct = 100.0;

    double curX = 0.0;
    for (final r in residencies) {
      final pct = ((r['sharePct'] as num?)?.toDouble() ?? 10.0).clamp(0.5, 100.0);
      final segW = (pct / totalPct) * w;
      final sIdx = (r['signIndex'] as num?)?.toInt() ?? 0;
      final color = zodiacColors[sIdx % zodiacColors.length];

      canvas.drawRect(
        Rect.fromLTWH(curX, 2, segW, h - 8),
        Paint()..color = color.withValues(alpha: 0.78),
      );

      if (segW >= 20.0) {
        final glyph = kZodiacGlyphs[sIdx % kZodiacGlyphs.length];
        final tp = TextPainter(
          text: TextSpan(
            text: glyph,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              fontFamily: 'AstroSymbols',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset(curX + (segW - tp.width) / 2, 2 + (h - 8 - tp.height) / 2),
        );
      }

      curX += segW;
      if (curX < w - 1) {
        canvas.drawLine(
          Offset(curX, 2),
          Offset(curX, h - 6),
          Paint()
            ..color = Colors.black.withValues(alpha: 0.35)
            ..strokeWidth = 1.0,
        );
      }
    }

    // Subtle 12-month divider grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 0.6;
    for (var m = 1; m < 12; m++) {
      final gx = (m / 12.0) * w;
      canvas.drawLine(Offset(gx, 2), Offset(gx, h - 6), gridPaint);
    }

    canvas.restore();

    // Retrograde span highlight bars below/overlapping bottom edge
    for (final span in retroSpans) {
      final x1 = (span.start.clamp(0.0, 1.0)) * w;
      final x2 = math.max(x1 + 3.0, (span.end.clamp(0.0, 1.0)) * w);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x1, h - 6, x2, h - 1),
          const Radius.circular(2.5),
        ),
        Paint()..color = errorColor,
      );
    }

    canvas.drawRRect(
      barRect,
      Paint()
        ..color = borderColor.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _PlanetaryYearTimelineTrack old) =>
      old.residencies != residencies || old.retroSpans.length != retroSpans.length;
}
