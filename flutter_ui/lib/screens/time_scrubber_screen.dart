import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/civil_time.dart';
import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../l10n/parabola_l10n.dart';
import '../services/case_tab_session.dart';
import '../services/user_location_service.dart';
import '../theme.dart';
import '../timeline/chart_timeline_scrubber.dart';
import '../timeline/timeline_controller.dart';
import '../timeline/timeline_models.dart';
import '../widgets/astro_info_tooltip.dart';
import 'chart_wheel_painter.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import '../widgets/button_ink_well.dart';

/// Tactile YouTube-style chart timeline scrubber & deep-time winding studio.
///
/// Works seamlessly in both:
/// - **General Sky** mode (`hasLocation == false`: houseless geocentric dial,
///   ideal for sweeping planetary cycles, ingresses, and millennia / BCE spans).
/// - **Location Chart** mode (`hasLocation == true`: full house cusps, ASC/MC,
///   and Hellenistic lots computed live at every scrubbed moment).
class TimeScrubberScreen extends StatefulWidget {
  final Map<String, dynamic>? initialArgs;

  const TimeScrubberScreen({super.key, this.initialArgs});

  @override
  State<TimeScrubberScreen> createState() => _TimeScrubberScreenState();
}

class _TimeScrubberScreenState extends State<TimeScrubberScreen> {
  AppLocalizations get _l => l10nOf(context);

  (String, String) _presetText(String key, String title, String subtitle) {
    final l = _l;
    return switch (key) {
      'timeline_auto_current_year' => (l.featTsPresetYearTitle, l.featTsPresetYearSub),
      'timeline_auto_lunation_window' => (l.featTsPresetLunationTitle, l.featTsPresetLunationSub),
      'timeline_auto_decade' => (l.featTsPresetDecadeTitle, l.featTsPresetDecadeSub),
      'timeline_auto_century' => (l.featTsPresetCenturyTitle, l.featTsPresetCenturySub),
      'timeline_auto_saturn_return' => (l.featTsPresetSaturnTitle, l.featTsPresetSaturnSub('{anchor}')),
      'timeline_auto_rolling_transits' => (l.featTsPresetHorizonTitle, l.featTsPresetHorizonSub),
      'timeline_auto_full_ephemeris' => (l.featTsPresetFullTitle, l.featTsPresetFullSub),
      _ => (title, subtitle),
    };
  }

  late TimelineController _controller;
  bool _initialized = false;
  bool _returnJdOnApply = false;
  String _activePresetCode = '1Y';
  int? _selectedPlanetIndex;
  bool _showAspects = true;
  String? _caseId;
  String? _chartId;
  String? _caseTitle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    final routeArgs =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final args = widget.initialArgs ?? routeArgs ?? const <String, dynamic>{};

    final double anchorJd =
        (args['jdUt'] as num?)?.toDouble() ?? nowUtcJd();
    final bool hasLocArg = args.containsKey('hasLocation')
        ? (args['hasLocation'] as bool? ?? false)
        : (args['lat'] != null && args['lon'] != null);
    final fallbackLoc = UserLocationService.instance.currentLocation;
    final double lat = (args['lat'] as num?)?.toDouble() ?? fallbackLoc.lat;
    final double lon = (args['lon'] as num?)?.toDouble() ?? fallbackLoc.lon;
    final String locName =
        (args['locationName'] as String?) ??
            (args['location'] as String?) ??
            fallbackLoc.locationName;
    final String hsys = (args['hsys'] as String?) ?? 'P';
    final int? sidAyanamsa = (args['siderealAyanamsa'] as num?)?.toInt();
    final Map<String, dynamic>? sidConfig =
        (args['siderealConfig'] as Map?)?.cast<String, dynamic>();
    final double? refJd = (args['referenceJdUt'] as num?)?.toDouble();
    final List<TimelineReferenceChartModel> refCharts =
        ((args['referenceCharts'] as List?) ?? const [])
            .whereType<Map>()
            .map(
              (m) => TimelineReferenceChartModel.fromWire(
                m.cast<String, dynamic>(),
              ),
            )
            .toList();
    final String? activityMode = args['activityMode'] as String?;

    _returnJdOnApply = (args['returnJdOnApply'] as bool?) ?? false;
    _caseId = (args['caseId'] as String?)?.trim();
    _chartId = (args['chartId'] as String?)?.trim();
    _caseTitle = (args['caseTitle'] as String?)?.trim();

    final initialSpec = TimelineSpecModel(
      title: (args['title'] as String?) ?? '1Y Sky Timeline',
      jdStartUt: (args['jdStartUt'] as num?)?.toDouble() ?? (anchorJd - 182.625),
      jdEndUt: (args['jdEndUt'] as num?)?.toDouble() ?? (anchorJd + 182.625),
      hasLocation: hasLocArg,
      lat: lat,
      lon: lon,
      locationName: locName,
      hsys: hsys,
      siderealAyanamsa: sidAyanamsa,
      siderealConfig: sidConfig,
      referenceJdUt: refJd,
      referenceCharts: refCharts,
      activityMode: activityMode,
      keyframeCount: 96,
    );

    _controller = TimelineController(
      initialSpec: initialSpec,
      initialJd: anchorJd,
    );

    // Load manifest & evaluate initial frame cleanly without blocking first paint.
    Future.microtask(() {
      if (mounted) {
        _controller.loadSpec(initialSpec, initialJd: anchorJd);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applyQuickSpan(({String code, double days}) preset) {
    final centerJd = _controller.currentJd;
    setState(() {
      _activePresetCode = preset.code;
      _selectedPlanetIndex = null;
    });
    if (preset.code == 'ALL') {
      _controller.loadFullEphemeris(anchorJd: centerJd);
      return;
    }
    final half = preset.days / 2.0;
    _controller.loadSpec(
      _controller.spec.copyWith(
        title: _l.featTsQuickTitle(preset.code),
        jdStartUt: (centerJd - half).clamp(kDe441MinJd, kDe441MaxJd - 1.0),
        jdEndUt: (centerJd + half).clamp(kDe441MinJd + 1.0, kDe441MaxJd),
      ),
      initialJd: centerJd,
    );
  }

  void _setLocationMode(bool enabled) {
    setState(() {
      _selectedPlanetIndex = null;
    });
    _controller.loadSpec(
      _controller.spec.copyWith(hasLocation: enabled),
      initialJd: _controller.currentJd,
    );
  }

  Future<void> _pickCity() async {
    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> initialResults;
    try {
      initialResults = ParabolaBridge().searchCities('London', limit: 10);
    } catch (_) {
      initialResults = const [];
    }
    if (initialResults.isEmpty) {
      initialResults = const [
        {'name': 'Greenwich', 'country': 'GB', 'lat': 51.4779, 'lon': -0.0015},
        {'name': 'New York', 'country': 'US', 'lat': 40.7128, 'lon': -74.0060},
        {'name': 'Tokyo', 'country': 'JP', 'lat': 35.6762, 'lon': 139.6503},
        {'name': 'Cairo', 'country': 'EG', 'lat': 30.0444, 'lon': 31.2357},
      ];
    }

    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        var results = List<Map<String, dynamic>>.from(initialResults);
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(_l.featTsSelectCity),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const Key('timeline_city_search_field'),
                    controller: searchCtrl,
                    decoration: InputDecoration(
                      labelText: _l.featTsSearchCity,
                      prefixIcon: const Icon(PIcons.search_rounded),
                    ),
                    onChanged: (q) {
                      if (q.trim().length < 2) return;
                      try {
                        final hits = ParabolaBridge().searchCities(q, limit: 12);
                        setDialogState(() => results = hits);
                      } catch (_) {}
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 220,
                    child: results.isEmpty
                        ? Center(
                            child: Text(
                              _l.featTsNoCities,
                              style: TextStyle(color: AppTheme.textMuted),
                            ),
                          )
                        : ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (_, i) {
                              final c = results[i];
                              final name = (c['name'] as String?) ?? _l.featTsUnknown;
                              final admin1 = (c['admin1'] as String?) ?? '';
                              final country = (c['country'] as String?) ?? '';
                              final subtitle = [
                                if (admin1.isNotEmpty) admin1,
                                if (country.isNotEmpty) country,
                                '${(c['lat'] as num?)?.toStringAsFixed(2)}, ${(c['lon'] as num?)?.toStringAsFixed(2)}',
                              ].join(' • ');
                              return ListTile(
                                dense: true,
                                title: Text(name),
                                subtitle: Text(subtitle),
                                onTap: () => Navigator.pop(ctx, c),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(_l.actionCancel),
              ),
            ],
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    final name = (picked['name'] as String?) ?? 'Selected City';
    final country = (picked['country'] as String?) ?? '';
    final label = country.isNotEmpty ? '$name, $country' : name;
    final lat = (picked['lat'] as num?)?.toDouble() ?? _controller.spec.lat;
    final lon = (picked['lon'] as num?)?.toDouble() ?? _controller.spec.lon;

    _controller.loadSpec(
      _controller.spec.copyWith(
        hasLocation: true,
        lat: lat,
        lon: lon,
        locationName: label,
      ),
      initialJd: _controller.currentJd,
    );
  }

  Future<void> _openCustomSpanDialog() async {
    final spec = _controller.spec;
    final startCtrl = TextEditingController(
      text: _controller.manifest?.startDisplayUtc.split(' ').first ??
          deepTimeJdToDisplayUtc(spec.jdStartUt).split(' ').first,
    );
    final endCtrl = TextEditingController(
      text: _controller.manifest?.endDisplayUtc.split(' ').first ??
          deepTimeJdToDisplayUtc(spec.jdEndUt).split(' ').first,
    );
    final titleCtrl = TextEditingController(
      text: spec.title ?? _l.featTsCustomTitleDefault,
    );
    String? validationError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          key: const Key('timeline_custom_span_dialog'),
          title: Text(_l.featTsCustomSpanTitle),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _l.featTsCustomHelp,
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('timeline_custom_title_field'),
                    controller: titleCtrl,
                    decoration: InputDecoration(labelText: _l.featTsTimelineTitle),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('timeline_custom_start_field'),
                    controller: startCtrl,
                    decoration: InputDecoration(
                      labelText: _l.featTsStartDate,
                      hintText: _l.featTsStartHint,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('timeline_custom_end_field'),
                    controller: endCtrl,
                    decoration: InputDecoration(
                      labelText: _l.featTsEndDate,
                      hintText: _l.featTsEndHint,
                    ),
                  ),
                  if (validationError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      validationError!,
                      style: TextStyle(color: AppTheme.error, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(_l.actionCancel),
            ),
            FilledButton(
              key: const Key('timeline_custom_apply_btn'),
              onPressed: () {
                double jdA;
                double jdB;
                try {
                  jdA = parseFlexibleTimelineInputToJd(startCtrl.text);
                  jdB = parseFlexibleTimelineInputToJd(endCtrl.text);
                } on Object catch (e) {
                  setDialogState(() {
                    validationError = e is FormatException
                        ? e.message
                        : _l.featTsParseError;
                  });
                  return;
                }
                if ((jdB - jdA).abs() < 1e-4) {
                  setDialogState(() {
                    validationError = _l.featTsDatesMustDiffer;
                  });
                  return;
                }
                final startJd = math.min(jdA, jdB);
                final endJd = math.max(jdA, jdB);
                setState(() => _activePresetCode = 'CUSTOM');
                _controller.loadSpec(
                  _controller.spec.copyWith(
                    title: titleCtrl.text.trim().isEmpty
                        ? _l.featTsCustomSpan
                        : titleCtrl.text.trim(),
                    jdStartUt: startJd,
                    jdEndUt: endJd,
                  ),
                  initialJd: startJd + (endJd - startJd) * 0.5,
                );
                Navigator.pop(ctx);
              },
              child: Text(_l.featTsApplySpan),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _buildAutoRequest(
    String kind, {
    double? centerJdUt,
    String? caseId,
    double? spanYears,
  }) {
    final s = _controller.spec;
    return {
      'kind': kind,
      'centerJdUt': ?centerJdUt,
      'caseId': ?caseId,
      'spanYears': ?spanYears,
      'hasLocation': s.hasLocation,
      'lat': s.lat,
      'lon': s.lon,
      if (s.locationName != null) 'locationName': s.locationName,
      'hsys': s.hsys,
      if (s.siderealAyanamsa != null) 'siderealAyanamsa': s.siderealAyanamsa,
      if (s.siderealConfig != null) 'siderealConfig': s.siderealConfig,
    };
  }

  static const List<
      ({
        String key,
        IconData icon,
        String title,
        String subtitle,
        String kind,
        String code,
        int anchorMode, // 0=none, 1=currentJd, 2=refOrCurrent
      })> _kAutoPresets = [
    (
      key: 'timeline_auto_current_year',
      icon: PIcons.calendar_today_rounded,
      title: 'Current Year Overview',
      subtitle: 'All solar ingresses, stations, and Full/New Moons',
      kind: 'current_year',
      code: 'AUTO',
      anchorMode: 0,
    ),
    (
      key: 'timeline_auto_lunation_window',
      icon: PIcons.brightness_3_rounded,
      title: 'Lunation Window (32 Days)',
      subtitle: 'Full synodic lunar cycle around scrubbed date',
      kind: 'lunation_window',
      code: 'AUTO',
      anchorMode: 1,
    ),
    (
      key: 'timeline_auto_decade',
      icon: PIcons.timelapse_rounded,
      title: 'Decade Overview (10 Years)',
      subtitle: 'Outer planet ingresses and major conjunctions',
      kind: 'decade',
      code: 'AUTO',
      anchorMode: 1,
    ),
    (
      key: 'timeline_auto_century',
      icon: PIcons.public_rounded,
      title: 'Century Sweeper (100 Years)',
      subtitle: 'Long-wave secular Jupiter-Saturn-Pluto cycles',
      kind: 'century',
      code: 'AUTO',
      anchorMode: 1,
    ),
    (
      key: 'timeline_auto_saturn_return',
      icon: PIcons.track_changes_rounded,
      title: 'Saturn Return Window',
      subtitle:
          'Biwheel reference at {anchor} across ~29.5y cycle',
      kind: 'saturn_return',
      code: 'AUTO',
      anchorMode: 2,
    ),
    (
      key: 'timeline_auto_rolling_transits',
      icon: PIcons.date_range_rounded,
      title: 'Transit Horizon (±5Y Centered)',
      subtitle:
          'Symmetric orbital window around current sky without countdown framing',
      kind: 'rolling_transit_window',
      code: 'HORIZON',
      anchorMode: 1,
    ),
    (
      key: 'timeline_auto_full_ephemeris',
      icon: PIcons.all_inclusive_rounded,
      title: 'Full DE441 Ephemeris (~30,000 Years)',
      subtitle: 'Explore the entire JPL DE441 deep-time horizon',
      kind: 'full_ephemeris',
      code: 'ALL',
      anchorMode: 1,
    ),
  ];

  Future<void> _openAutoPresets() async {
    List<Map<String, dynamic>> cases = const [];
    try {
      cases = ParabolaBridge().listCases();
    } catch (_) {}

    final anchorLabel =
        _controller.spec.referenceJdUt != null ? _l.featTsAnchorCase : _l.featTsAnchorJd;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: Container(
          key: const Key('timeline_auto_preset_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _l.featTsAutoTimelines,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                ..._kAutoPresets.map(
                  (preset) => _AutoPresetTile(
                    key: Key(preset.key),
                    icon: preset.icon,
                    title: _presetText(preset.key, preset.title, preset.subtitle).$1,
                    subtitle: _presetText(preset.key, preset.title, preset.subtitle).$2.replaceAll('{anchor}', anchorLabel),
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() => _activePresetCode = preset.code);
                      if (preset.kind == 'full_ephemeris') {
                        _controller.loadFullEphemeris(
                          anchorJd: _controller.currentJd,
                        );
                      } else {
                        final centerJd = switch (preset.anchorMode) {
                          1 => _controller.currentJd,
                          2 =>
                            _controller.spec.referenceJdUt ??
                                _controller.currentJd,
                          _ => null,
                        };
                        _controller.loadAuto(
                          _buildAutoRequest(preset.kind, centerJdUt: centerJd),
                        );
                      }
                    },
                  ),
                ),
                if (cases.isNotEmpty) ...[
                  const Divider(height: 16),
                  Text(
                    _l.featTsCaseMaps,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ...cases.take(6).map((c) {
                    final cid = (c['id'] as String?) ?? '';
                    final ctitle = (c['title'] as String?) ?? _l.featSkyCaseFallback;
                    return _AutoPresetTile(
                      icon: PIcons.folder_shared_rounded,
                      title: _l.featTsCaseMapTitle(ctitle),
                      subtitle: _l.featTsCaseMapSub,
                      onTap: () {
                        Navigator.pop(ctx);
                        setState(() => _activePresetCode = 'CASE');
                        _controller.loadAuto(
                          _buildAutoRequest(
                            'case_life_span',
                            caseId: cid,
                            spanYears: 120.0,
                          ),
                        );
                      },
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openChartAtScrubbedTime() {
    final s = _controller.spec;
    final jd = _controller.currentJd;
    final label = s.hasLocation
        ? '${s.locationName ?? _l.featTsLocation} • ${deepTimeJdToDisplayUtc(jd)}'
        : '${_l.featTsGeneralSky} • ${deepTimeJdToDisplayUtc(jd)}';
    CaseTabSessionManager.instance.deriveChartAndOpenTab(
      context: context,
      caseId: _caseId,
      caseTitle: _caseTitle,
      sourceChartId: _chartId,
      label: label,
      jdUt: jd,
      lat: s.lat,
      lon: s.lon,
      hasLocation: s.hasLocation,
      locationName: s.hasLocation ? (s.locationName ?? 'Greenwich, UK') : null,
      hsys: s.hsys,
      siderealAyanamsa: s.siderealAyanamsa,
      siderealConfig: s.siderealConfig,
      role: 'derived',
      sourceFormat: 'parabola_derived_timeline',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('time_scrubber_screen'),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        title: Text(
          _l.featTsTitle,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          const LanguageQuickToggleButton(),
          if (_returnJdOnApply)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.icon(
                key: const Key('timeline_apply_to_chart_btn'),
                onPressed: () =>
                    Navigator.pop(context, _controller.currentJd),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: AppTheme.background,
                  visualDensity: AppDensity.compact,
                ),
                icon: const Icon(PIcons.check_rounded, size: 16),
                label: Text(
                  _l.featTsApply,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          IconButton(
            key: const Key('timeline_open_chart_btn'),
            tooltip: _l.featTsOpenChart,
            icon: const Icon(PIcons.open_in_new_rounded),
            onPressed: _openChartAtScrubbedTime,
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final spec = _controller.spec;
            final manifest = _controller.manifest;
            final frame = _controller.currentFrame;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopControlStrip(spec),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 820) {
                        return Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: _buildWheelStage(
                                context,
                                frame,
                                manifest,
                                spec,
                              ),
                            ),
                            Container(
                              width: 340,
                              decoration: BoxDecoration(
                                color: AppTheme.surface.withValues(alpha: 0.55),
                                border: Border(
                                  left: BorderSide(color: AppTheme.border),
                                ),
                              ),
                              child: _buildTelemetryPanel(frame, manifest),
                            ),
                          ],
                        );
                      }
                      if (constraints.maxHeight < 260) {
                        return SingleChildScrollView(
                          child: SizedBox(
                            height: 260,
                            child: _buildWheelStage(
                              context,
                              frame,
                              manifest,
                              spec,
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: [
                          Expanded(
                            child: _buildWheelStage(
                              context,
                              frame,
                              manifest,
                              spec,
                            ),
                          ),
                          _buildMobileTelemetryStrip(frame),
                        ],
                      );
                    },
                  ),
                ),
                ChartTimelineScrubberBar(
                  controller: _controller,
                  compact: MediaQuery.of(context).size.width < 520,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopControlStrip(TimelineSpecModel spec) {
    final locLabel = spec.locationName ?? 'Greenwich, UK';
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  key: const Key('timeline_mode_general_chip'),
                  visualDensity: AppDensity.compact,
                  avatar: Icon(
                    PIcons.public_rounded,
                    size: 15,
                    color: !spec.hasLocation
                        ? AppTheme.primary
                        : AppTheme.textMuted,
                  ),
                  label: Text(_l.featTsGeneralSky, style: const TextStyle(fontSize: 12)),
                  selected: !spec.hasLocation,
                  onSelected: (_) => _setLocationMode(false),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  key: const Key('timeline_mode_location_chip'),
                  visualDensity: AppDensity.compact,
                  avatar: Icon(
                    PIcons.location_on_rounded,
                    size: 15,
                    color: spec.hasLocation
                        ? AppTheme.secondary
                        : AppTheme.textMuted,
                  ),
                  label: Text(
                    _l.featTsLocationChip(locLabel),
                    style: const TextStyle(fontSize: 12),
                  ),
                  selected: spec.hasLocation,
                  onSelected: (_) => _setLocationMode(true),
                ),
                const SizedBox(width: 6),
                ActionChip(
                  key: const Key('timeline_pick_location_btn'),
                  visualDensity: AppDensity.compact,
                  avatar: const Icon(PIcons.edit_location_alt_rounded, size: 15),
                  label: Text(_l.featTsCity, style: const TextStyle(fontSize: 12)),
                  onPressed: _pickCity,
                ),
                if (spec.hasLocation) ...[
                  const SizedBox(width: 6),
                  PopupMenuButton<String>(
                    key: const Key('timeline_hsys_btn'),
                    tooltip: _l.featTsHouseSystem,
                    onSelected: (h) {
                      _controller.loadSpec(
                        spec.copyWith(hsys: h),
                        initialJd: _controller.currentJd,
                      );
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'P', child: Text('Placidus (P)')),
                      PopupMenuItem(value: 'W', child: Text(_l.featTsWholeSign)),
                      const PopupMenuItem(value: 'K', child: Text('Koch (K)')),
                      PopupMenuItem(value: 'E', child: Text(_l.featTsEqual)),
                      const PopupMenuItem(value: 'R', child: Text('Regiomontanus (R)')),
                    ],
                    child: Chip(
                      visualDensity: AppDensity.compact,
                      label: Text(
                        _l.featTsHouses(spec.hsys),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                ActionChip(
                  key: const Key('timeline_custom_span_btn'),
                  visualDensity: AppDensity.compact,
                  avatar: const Icon(PIcons.date_range_rounded, size: 15),
                  label: Text(_l.featTsCustomSpan, style: const TextStyle(fontSize: 12)),
                  onPressed: _openCustomSpanDialog,
                ),
                const SizedBox(width: 6),
                ActionChip(
                  key: const Key('timeline_auto_preset_btn'),
                  visualDensity: AppDensity.compact,
                  avatar: const Icon(PIcons.auto_awesome_rounded, size: 15),
                  label: Text(_l.featTsAuto, style: const TextStyle(fontSize: 12)),
                  onPressed: _openAutoPresets,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kQuickTimelineSpans.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final preset = kQuickTimelineSpans[i];
                final active = _activePresetCode == preset.code;
                return Semantics(
                  button: true,
                  selected: active,
                  label: _l.featTsQuickSpan(preset.code),
                  child: ButtonInkWell(
                    key: Key('timeline_span_${preset.code.toLowerCase()}'),
                    onTap: () => _applyQuickSpan(preset),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? AppTheme.primary.withValues(alpha: 0.2)
                            : AppTheme.surfaceHighlight,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: active ? AppTheme.primary : AppTheme.border,
                        ),
                      ),
                      child: Text(
                        preset.code,
                        style: TextStyle(
                          color: active ? AppTheme.primaryText : AppTheme.text,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWheelStage(
    BuildContext context,
    TimelineFrameModel? frame,
    TimelineManifestModel? manifest,
    TimelineSpecModel spec,
  ) {
    final planets = frame?.planets ?? const <Map<String, dynamic>>[];
    final cusps = (frame != null && frame.hasHouses)
        ? frame.cusps
        : const <double>[];
    final outerPlanets = manifest?.referencePlanets ?? const <Map<String, dynamic>>[];
    final crossAspects = frame?.crossAspects ?? const <Map<String, dynamic>>[];
    final aspects = frame?.aspects ?? const <Map<String, dynamic>>[];
    final lots = (frame != null && frame.hasHouses)
        ? frame.lots
        : const <Map<String, dynamic>>[];
    final ascOverride = (frame != null && frame.hasHouses) ? frame.asc : null;
    final mcOverride = (frame != null && frame.hasHouses) ? frame.mc : null;

    return Padding(
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wheelSize =
              math.max(120.0, math.min(constraints.maxWidth, constraints.maxHeight) - 12);

          return Center(
            child: SizedBox(
              width: wheelSize,
              height: wheelSize,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: ChartWheelPainter(
                        planets,
                        cusps,
                        lots: lots,
                        aspects: aspects,
                        outerPlanets: outerPlanets,
                        crossAspects: crossAspects,
                        ascOverride: ascOverride,
                        mcOverride: mcOverride,
                        showAspects: _showAspects,
                        showLots: spec.hasLocation,
                        selectedPlanetIndex: _selectedPlanetIndex,
                      ),
                    ),
                  ),
                  ..._buildPlanetGlyphOverlays(
                    planets,
                    cusps,
                    outerPlanets.isNotEmpty,
                    wheelSize,
                    ascOverride,
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Text(
                        spec.hasLocation
                            ? _l.featTsLocatedDial
                            : _l.featTsHouselessSky,
                        style: TextStyle(
                          color: spec.hasLocation
                              ? AppTheme.secondary
                              : AppTheme.primaryText,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: ButtonInkWell(
                      onTap: () => setState(() => _showAspects = !_showAspects),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Text(
                          _showAspects ? _l.featTsAspectsOn : _l.featTsAspectsOff,
                          style: TextStyle(
                            color: _showAspects
                                ? AppTheme.text
                                : AppTheme.textMuted,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildPlanetGlyphOverlays(
    List<Map<String, dynamic>> planets,
    List<double> cusps,
    bool hasOuter,
    double wheelSize,
    double? ascOverride,
  ) {
    if (planets.isEmpty) return const [];
    final radius = wheelSize / 2;
    final chartDefs = AppThemeController.instance.defaultChartSettings;
    final geom = ChartWheelGeometry.compute(
      radius,
      cuspsCount: cusps.length,
      hasOuter: hasOuter,
      zodiacRingStyle: chartDefs.zodiacRingStyle,
      showNakshatras: chartDefs.showNakshatrasDefault,
    );
    final glyphR = geom.glyphR;
    final ascLon = ascOverride ?? (cusps.length > 1 ? cusps[1] : 0.0);

    final rawLons =
        planets.map((p) => (p['lon'] as num?)?.toDouble() ?? 0.0).toList();
    final spreadLons = computeSpreadLongitudes(rawLons);

    return List<Widget>.generate(planets.length, (i) {
      final p = planets[i];
      final rad = ((180.0 + ascLon - spreadLons[i]) % 360.0) * math.pi / 180.0;
      final x = radius + glyphR * math.cos(rad) - 13.0;
      final y = radius + glyphR * math.sin(rad) - 13.0;
      final selected = _selectedPlanetIndex == i;
      final rx = p['isRetrograde'] == true;
      final glyph = (p['glyph'] as String?) ?? '?';
      final spoken = formatSpokenPlanet(
        p,
        ascAnchorLon: ascLon,
        includeClock: AppThemeController
            .instance
            .accessibility
            .clockFaceWheelNavigation,
      );

      return Positioned(
        left: x,
        top: y,
        width: 26,
        height: 26,
        child: Semantics(
          button: true,
          selected: selected,
          label: spoken,
          child: GestureDetector(
            onTap: () => setState(() {
              _selectedPlanetIndex = selected ? null : i;
            }),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? AppTheme.secondary.withValues(alpha: 0.25)
                    : AppTheme.background.withValues(alpha: 0.72),
                border: Border.all(
                  color: selected
                      ? AppTheme.secondary
                      : (rx ? AppTheme.warning : AppTheme.border),
                  width: selected ? 1.5 : 0.8,
                ),
              ),
              child: Text(
                glyph,
                style: TextStyle(
                  color: selected
                      ? AppTheme.secondary
                      : (rx ? AppTheme.warning : AppTheme.text),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildMobileTelemetryStrip(TimelineFrameModel? frame) {
    if (frame == null) return const SizedBox.shrink();
    final selectedPlanet = (_selectedPlanetIndex != null &&
            _selectedPlanetIndex! >= 0 &&
            _selectedPlanetIndex! < frame.planets.length)
        ? frame.planets[_selectedPlanetIndex!]
        : null;

    final chips = <Widget>[
      if (selectedPlanet != null)
        _TelemetryChip(
          label:
              '${localizeAstroName(_l, '${selectedPlanet['name']}')} ${selectedPlanet['formatted'] ?? ""}',
          accent: AppTheme.secondary,
        ),
      if (frame.hasHouses)
        _TelemetryChip(
          label: 'ASC ${_fmtDeg(frame.asc)} • MC ${_fmtDeg(frame.mc)}',
          accent: AppTheme.primary,
        ),
      ...frame.planets.take(4).map(
            (p) => _TelemetryChip(
              label:
                  '${p['glyph'] ?? p['name']} ${(p['signName'] as String? ?? '').substring(0, math.min(3, (p['signName'] as String? ?? '').length))} ${(p['deg'] ?? 0)}°${p['isRetrograde'] == true ? "Rx" : ""}',
              accent: p['isRetrograde'] == true ? AppTheme.warning : null,
            ),
          ),
    ];

    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }

  Widget _buildTelemetryPanel(
    TimelineFrameModel? frame,
    TimelineManifestModel? manifest,
  ) {
    if (frame == null) {
      return Center(
        child: Text(
          _l.featTsScrubHint,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Text(
          manifest?.spec.title ?? _l.featTsTelemetry,
          style: TextStyle(
            color: AppTheme.secondary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          formatChartMoment(frame.jdUt,
              lat: frame.lat, lon: frame.lon, hasLocation: frame.hasLocation),
          style: TextStyle(
            color: AppTheme.text,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          '${frame.zodiacMode} • ${frame.ephemerisSource} • ${frame.moonPhaseName}',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
        ),
        if (frame.hasHouses) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${frame.locationName} (${frame.hsys})',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'ASC ${_fmtDeg(frame.asc)}  •  MC ${_fmtDeg(frame.mc)}',
                  style: TextStyle(
                    color: AppTheme.primaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (frame.crossAspects.isNotEmpty || frame.aspects.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            _l.featTsRelevant,
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          ...((frame.crossAspects.isNotEmpty
                  ? frame.crossAspects
                  : frame.aspects)
              .take(3)
              .map((asp) {
            final bA = (asp['bodyA'] as String?) ?? '';
            final bB = (asp['bodyB'] as String?) ?? '';
            final aspName = (asp['aspectName'] as String?) ?? '';
            final orb = (asp['orbDeg'] as num?)?.toDouble();
            final applying = asp['isApplying'] as bool?;
            final col = kAspectColors[aspName] ?? AppTheme.secondary;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: TransitTooltipCard(
                compact: true,
                title:
                    '${bodyGlyph(bA)} ${localizeAstroName(_l, bA)} ${kAspectGlyphs[aspName] ?? aspName} ${bodyGlyph(bB)} ${localizeAstroName(_l, bB)}',
                subtitle: '${localizeAstroPhrase(_l, '$bA ${aspName.toLowerCase()} $bB')} • ${formatChartMoment(frame.jdUt, lat: frame.lat, lon: frame.lon, hasLocation: frame.hasLocation)}',
                bodyA: bA,
                bodyB: bB,
                aspectName: aspName,
                orbDeg: orb,
                isApplying: applying,
                dateDisplay: formatChartMoment(frame.jdUt,
                    lat: frame.lat, lon: frame.lon, hasLocation: frame.hasLocation),
                accentColor: col,
              ),
            );
          })),
        ],
        const SizedBox(height: 14),
        Text(
          _l.featTsBodies,
          style: TextStyle(
            color: AppTheme.textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 6),
        ...frame.planets.asMap().entries.map((entry) {
          final i = entry.key;
          final p = entry.value;
          final selected = _selectedPlanetIndex == i;
          final rx = p['isRetrograde'] == true;
          final houseNum = (p['house'] as num?)?.toInt() ?? 0;
          return ButtonInkWell(
            onTap: () => setState(() {
              _selectedPlanetIndex = selected ? null : i;
            }),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.secondary.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      (p['glyph'] as String?) ?? '?',
                      style: TextStyle(
                        color: rx ? AppTheme.warning : AppTheme.primaryText,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      localizeAstroName(_l, (p['name'] as String?) ?? ''),
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (rx)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: Text(
                        'Rx',
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  // Flexible so long names or large text wrap instead of overflowing.
                  Flexible(
                    child: Text(
                      (p['formatted'] as String?) ?? '',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (frame.hasHouses && houseNum > 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      _l.featTsHouseAbbr('$houseNum'),
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
        if (frame.crossAspects.isNotEmpty)
          ..._buildAspectListSection(
            heading: _l.featTsCrossAspects,
            headingColor: AppTheme.secondary,
            items: frame.crossAspects,
            connector: _l.featTsRefConnector,
          )
        else if (frame.aspects.isNotEmpty)
          ..._buildAspectListSection(
            heading: _l.featTsActiveAspects(frame.aspects.length),
            headingColor: AppTheme.textMuted,
            items: frame.aspects,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildAspectListSection({
    required String heading,
    required Color headingColor,
    required List<Map<String, dynamic>> items,
    String connector = '',
  }) {
    return [
      const SizedBox(height: 14),
      Text(
        heading,
        style: TextStyle(
          color: headingColor,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
      const SizedBox(height: 6),
      ...items.take(8).map((a) {
        final p1 = a['bodyA'] ?? a['p1'] ?? a['planet1'] ?? '';
        final p2 = a['bodyB'] ?? a['p2'] ?? a['planet2'] ?? '';
        final type = a['aspectName'] ?? a['aspect'] ?? a['type'] ?? '';
        final orb = ((a['orbDeg'] ?? a['orb']) as num?)?.toDouble();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            '${localizeAstroPhrase(_l, '$p1 $type')} $connector${localizeAstroName(_l, '$p2')}${orb != null ? " (${formatDecimal(orb, 2)}°)" : ""}',
            style: TextStyle(color: AppTheme.text, fontSize: 11),
          ),
        );
      }),
    ];
  }

  String _fmtDeg(double lon) {
    final norm = ((lon % 360.0) + 360.0) % 360.0;
    final si = (norm ~/ 30) % 12;
    final deg = (norm % 30.0).floor();
    final min = (((norm % 30.0) - deg) * 60.0).floor();
    final sign = localizeAstroName(_l, kSignNames[si]).substring(0, 3);
    return '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\' $sign';
  }
}

class _AutoPresetTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AutoPresetTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(icon, color: AppTheme.primary),
      title: Text(
        title,
        style: TextStyle(
          color: AppTheme.text,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
      ),
      onTap: onTap,
    );
  }
}

class _TelemetryChip extends StatelessWidget {
  final String label;
  final Color? accent;

  const _TelemetryChip({required this.label, this.accent});

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppTheme.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (accent ?? AppTheme.border).withValues(alpha: 0.55),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
