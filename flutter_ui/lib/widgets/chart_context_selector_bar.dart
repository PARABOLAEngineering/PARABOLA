import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/parabola_l10n.dart';
import '../services/feature_route_dispatcher.dart';
import '../services/user_location_service.dart';
import '../services/workspace_tab_manager.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';
import 'globe_location_picker.dart';

/// Normalized chart context used across standalone analytical views
/// (`/zr_view`, `/dasha_view`, `/acg_view`, `/lunations_view`, `/observatory`)
/// so opening any route without arguments falls back intelligently to an active
/// tab, the most recent Vault chart, or Live Sky Now instead of dead-ending.
class ResolvedChartContext {
  final String? caseId;
  final String? caseTitle;
  final String? chartId;
  final String label;
  final double jdUt;
  final double lat;
  final double lon;
  final String? locationName;
  final String hsys;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;
  final bool hasLocation;
  final List<int>? bodyIds;
  final String sourceKind; // route_args | active_tab | vault_case | live_sky | custom

  const ResolvedChartContext({
    this.caseId,
    this.caseTitle,
    this.chartId,
    required this.label,
    required this.jdUt,
    required this.lat,
    required this.lon,
    this.locationName,
    this.hsys = 'W',
    this.siderealAyanamsa,
    this.siderealConfig,
    this.hasLocation = true,
    this.bodyIds,
    this.sourceKind = 'live_sky',
  });

  String get displayTitle => label.trim().isNotEmpty ? label.trim() : 'Chart';

  ResolvedChartContext copyWith({
    String? caseId,
    String? caseTitle,
    String? chartId,
    bool clearCaseAttachment = false,
    String? label,
    double? jdUt,
    double? lat,
    double? lon,
    String? locationName,
    String? hsys,
    int? siderealAyanamsa,
    bool clearAyanamsa = false,
    Map<String, dynamic>? siderealConfig,
    bool? hasLocation,
    List<int>? bodyIds,
    String? sourceKind,
  }) {
    return ResolvedChartContext(
      caseId: clearCaseAttachment ? null : (caseId ?? this.caseId),
      caseTitle: clearCaseAttachment ? null : (caseTitle ?? this.caseTitle),
      chartId: clearCaseAttachment ? null : (chartId ?? this.chartId),
      label: label ?? this.label,
      jdUt: jdUt ?? this.jdUt,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      locationName: locationName ?? this.locationName,
      hsys: hsys ?? this.hsys,
      siderealAyanamsa:
          clearAyanamsa ? null : (siderealAyanamsa ?? this.siderealAyanamsa),
      siderealConfig: siderealConfig ?? this.siderealConfig,
      hasLocation: hasLocation ?? this.hasLocation,
      bodyIds: bodyIds ?? this.bodyIds,
      sourceKind: sourceKind ?? this.sourceKind,
    );
  }

  Map<String, dynamic> toChartArgs() {
    return {
      if (caseId != null && caseId!.isNotEmpty) 'caseId': caseId,
      if (caseTitle != null && caseTitle!.isNotEmpty) 'caseTitle': caseTitle,
      if (chartId != null && chartId!.isNotEmpty) 'chartId': chartId,
      'label': displayTitle,
      'jdUt': jdUt,
      'lat': lat,
      'lon': lon,
      if (locationName != null && locationName!.isNotEmpty)
        'location': locationName,
      'hasLocation': hasLocation,
      'hsys': hsys,
      if (siderealAyanamsa != null) 'siderealAyanamsa': siderealAyanamsa,
      if (siderealConfig != null) 'siderealConfig': siderealConfig,
      if (bodyIds != null) 'bodyIds': bodyIds,
    };
  }

  ObservatoryRouteArgs toObservatoryArgs({String featureId = 'observatory_overview'}) {
    return ObservatoryRouteArgs(
      featureId: featureId,
      jdUt: jdUt,
      lat: lat,
      lon: lon,
      hsys: hsys,
      ayanamsa: siderealAyanamsa ?? 1,
      chartName: displayTitle,
    );
  }

  static ResolvedChartContext? tryFromMap(
    Map<String, dynamic> raw, {
    String sourceKind = 'route_args',
  }) {
    final cd = (raw['chartData'] as Map?)?.cast<String, dynamic>() ?? const {};
    final jd = ((cd['jdUt'] ?? cd['jd_ut'] ?? raw['jdUt'] ?? raw['jd_ut'] ?? raw['jd'])
            as num?)
        ?.toDouble();
    if (jd == null || !jd.isFinite) return null;

    final loc = UserLocationService.instance.currentLocation;
    final lat = ((cd['lat'] ?? raw['lat']) as num?)?.toDouble() ?? loc.lat;
    final lon = ((cd['lon'] ?? raw['lon']) as num?)?.toDouble() ?? loc.lon;
    final hasLoc = (raw['hasLocation'] as bool?) ??
        (cd['hasLocation'] as bool?) ??
        true;
    final hsys = (cd['hsys'] as String?) ??
        (raw['hsys'] as String?) ??
        AppThemeController.instance.defaultChartSettings.houseSystem;
    final aya = ((cd['siderealAyanamsa'] ?? raw['siderealAyanamsa']) as num?)
            ?.toInt() ??
        AppThemeController.instance.defaultChartSettings.effectiveSiderealAyanamsa;
    final sidCfg = (cd['siderealConfig'] as Map?)?.cast<String, dynamic>() ??
        (raw['siderealConfig'] as Map?)?.cast<String, dynamic>();
    final bids = (raw['bodyIds'] as List?)?.whereType<num>().map((e) => e.toInt()).toList();
    final title = resolveChartTitle(
      raw,
      fallback: (raw['caseTitle'] as String?) ?? 'Chart',
    );
    return ResolvedChartContext(
      caseId: (raw['caseId'] as String?)?.trim(),
      caseTitle: (raw['caseTitle'] as String?)?.trim(),
      chartId: (raw['chartId'] as String?)?.trim(),
      label: title,
      jdUt: jd,
      lat: lat,
      lon: lon,
      locationName: (raw['location'] as String?) ??
          (raw['locationName'] as String?) ??
          (cd['locationName'] as String?),
      hsys: hsys,
      siderealAyanamsa: aya,
      siderealConfig: sidCfg,
      hasLocation: hasLoc,
      bodyIds: bids,
      sourceKind: sourceKind,
    );
  }
}

/// Converts a UTC [DateTime] into astronomical Julian Day (UT).
double utcDateTimeToJd(DateTime dt) =>
    dt.toUtc().millisecondsSinceEpoch / 86400000.0 + 2440587.5;

/// Converts an astronomical Julian Day (UT) into a UTC [DateTime].
DateTime jdToUtcDateTime(double jdUt) => DateTime.fromMillisecondsSinceEpoch(
      ((jdUt - 2440587.5) * 86400000.0).round(),
      isUtc: true,
    );

/// Formats a compact human-readable UTC timestamp from [jdUt].
String formatJdShortUtc(double jdUt) {
  final dt = jdToUtcDateTime(jdUt);
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm UTC';
}

/// Returns a Current Sky Live Now context localized to [UserLocationService].
ResolvedChartContext buildLiveSkyContext() {
  final loc = UserLocationService.instance.currentLocation;
  final defs = AppThemeController.instance.defaultChartSettings;
  final place = loc.locationName.trim().isNotEmpty ? loc.locationName.trim() : 'Greenwich';
  return ResolvedChartContext(
    label: 'Live Sky • $place',
    jdUt: nowUtcJd(),
    lat: loc.lat,
    lon: loc.lon,
    locationName: place,
    hsys: defs.houseSystem,
    siderealAyanamsa: defs.effectiveSiderealAyanamsa,
    hasLocation: true,
    bodyIds: defs.effectiveBodyIds(),
    sourceKind: 'live_sky',
  );
}

/// Enumerates all non-empty saved chart contexts from Vault cases.
List<ResolvedChartContext> listVaultChartContexts({int maxCases = 30}) {
  if (!ParabolaBridge.isAvailable) return const [];
  final out = <ResolvedChartContext>[];
  try {
    final cases = ParabolaBridge().listCases().take(maxCases);
    for (final c in cases) {
      final caseId = (c['id'] as String?)?.trim();
      final caseTitle = ((c['title'] as String?) ?? 'Case').trim();
      final charts = ((c['charts'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (charts.isEmpty) continue;
      final primaryId = c['primaryChartId'] as String?;
      charts.sort((a, b) {
        final ap = a['id'] == primaryId ? 0 : 1;
        final bp = b['id'] == primaryId ? 0 : 1;
        return ap.compareTo(bp);
      });
      for (final ch in charts) {
        final chartId = (ch['id'] as String?)?.trim();
        final chartLabel = ((ch['label'] as String?) ?? 'Chart').trim();
        final jd = ((ch['jdUt'] ?? ch['jd_ut']) as num?)?.toDouble();
        if (jd == null || !jd.isFinite) continue;
        final lat = (ch['lat'] as num?)?.toDouble() ?? 0.0;
        final lon = (ch['lon'] as num?)?.toDouble() ?? 0.0;
        final defs = AppThemeController.instance.defaultChartSettings;
        out.add(
          ResolvedChartContext(
            caseId: caseId,
            caseTitle: caseTitle,
            chartId: chartId,
            label: '$caseTitle — $chartLabel',
            jdUt: jd,
            lat: lat,
            lon: lon,
            locationName: (ch['locationName'] as String?) ??
                (ch['location'] as String?),
            hsys: (ch['hsys'] as String?) ?? defs.houseSystem,
            siderealAyanamsa: (ch['siderealAyanamsa'] as num?)?.toInt() ??
                defs.effectiveSiderealAyanamsa,
            siderealConfig:
                (ch['siderealConfig'] as Map?)?.cast<String, dynamic>(),
            hasLocation: (ch['hasLocation'] as bool?) ?? true,
            sourceKind: 'vault_case',
          ),
        );
      }
    }
  } catch (_) {}
  return out;
}

/// Resolves route args -> active/open chart tab -> latest Vault chart -> Live Sky Now.
ResolvedChartContext resolveSmartChartFallback({
  Object? routeArgs,
  bool preferVaultBeforeLiveSky = true,
}) {
  if (routeArgs is ResolvedChartContext) return routeArgs;
  if (routeArgs is ObservatoryRouteArgs) {
    return ResolvedChartContext(
      label: routeArgs.chartName?.trim().isNotEmpty == true
          ? routeArgs.chartName!.trim()
          : 'Observatory Chart',
      jdUt: routeArgs.jdUt,
      lat: routeArgs.lat,
      lon: routeArgs.lon,
      hsys: routeArgs.hsys,
      siderealAyanamsa: routeArgs.ayanamsa,
      sourceKind: 'route_args',
    );
  }
  if (routeArgs is Map) {
    final parsed = ResolvedChartContext.tryFromMap(
      routeArgs.cast<String, dynamic>(),
      sourceKind: 'route_args',
    );
    if (parsed != null) return parsed;
  }

  final mgr = WorkspaceTabManager.instance;
  final candidates = <WorkspaceTab>[
    if (mgr.activeTab != null) mgr.activeTab!,
    ...mgr.tabs.where((t) => t != mgr.activeTab),
  ];
  for (final tab in candidates) {
    if (!tab.isChartLike || tab.args == null) continue;
    final parsed = ResolvedChartContext.tryFromMap(
      tab.args!,
      sourceKind: 'active_tab',
    );
    if (parsed != null) return parsed;
  }

  if (preferVaultBeforeLiveSky) {
    final vault = listVaultChartContexts(maxCases: 10);
    if (vault.isNotEmpty) return vault.first;
  }

  return buildLiveSkyContext();
}

/// Displays a modal Vault Chart Picker and returns the selected chart context.
Future<ResolvedChartContext?> showVaultChartPickerSheet(
  BuildContext context,
) async {
  final charts = listVaultChartContexts(maxCases: 40);
  final l10n = l10nOf(context);
  return showModalBottomSheet<ResolvedChartContext>(
    context: context,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Icon(PIcons.folder_special_rounded,
                    color: AppTheme.primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.chartContextPickerTitle,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.pushNamed(context, '/create_case');
                  },
                  icon: const Icon(PIcons.add, size: 16),
                  label: Text(l10n.dashNewCaseButton),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.border),
          if (charts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                l10n.chartContextPickerEmpty,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: charts.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: AppTheme.border.withValues(alpha: 0.4)),
                itemBuilder: (_, idx) {
                  final item = charts[idx];
                  return ListTile(
                    dense: true,
                    leading: Icon(PIcons.auto_graph_rounded,
                        color: AppTheme.secondary, size: 18),
                    title: Text(
                      item.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${formatJdShortUtc(item.jdUt)} • ${item.lat.toStringAsFixed(2)}°, ${item.lon.toStringAsFixed(2)}°',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                    onTap: () => Navigator.pop(ctx, item),
                  );
                },
              ),
            ),
        ],
      ),
    ),
  );
}

/// Interactive Custom Moment + Offline GeoNames City Lookup dialog.
Future<ResolvedChartContext?> showCustomMomentCityDialog(
  BuildContext context,
  ResolvedChartContext initial,
) async {
  var selectedDt = jdToUtcDateTime(initial.jdUt);
  var lat = initial.lat;
  var lon = initial.lon;
  var placeName = initial.locationName ?? 'Custom Location';
  final labelCtrl = TextEditingController(text: initial.displayTitle);
  final cityCtrl = TextEditingController();
  final latCtrl = TextEditingController(text: lat.toStringAsFixed(4));
  final lonCtrl = TextEditingController(text: lon.toStringAsFixed(4));
  var cityHits = <Map<String, dynamic>>[];
  final l10n = l10nOf(context);

  final result = await showDialog<ResolvedChartContext>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: Text(l10n.chartContextCustomTitle),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: labelCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.chartContextMomentLabel,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(PIcons.calendar_today, size: 15),
                        label: Text(
                          '${selectedDt.year}-${selectedDt.month.toString().padLeft(2, '0')}-${selectedDt.day.toString().padLeft(2, '0')}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: selectedDt,
                            firstDate: DateTime(1800),
                            lastDate: DateTime(2200),
                          );
                          if (picked != null) {
                            setDlg(() {
                              selectedDt = DateTime.utc(
                                picked.year,
                                picked.month,
                                picked.day,
                                selectedDt.hour,
                                selectedDt.minute,
                              );
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(PIcons.access_time, size: 15),
                        label: Text(
                          '${selectedDt.hour.toString().padLeft(2, '0')}:${selectedDt.minute.toString().padLeft(2, '0')} UTC',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay(
                              hour: selectedDt.hour,
                              minute: selectedDt.minute,
                            ),
                          );
                          if (picked != null) {
                            setDlg(() {
                              selectedDt = DateTime.utc(
                                selectedDt.year,
                                selectedDt.month,
                                selectedDt.day,
                                picked.hour,
                                picked.minute,
                              );
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: cityCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.chartContextCitySearchLabel,
                    hintText: l10n.chartContextCitySearchHint,
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: l10n.chartContextSearchCitiesTooltip,
                      icon: const Icon(PIcons.search, size: 18),
                      onPressed: () {
                        if (!ParabolaBridge.isAvailable) return;
                        final hits = ParabolaBridge().searchCities(
                          cityCtrl.text.trim(),
                          limit: 8,
                        );
                        setDlg(() => cityHits = hits);
                      },
                    ),
                  ),
                  onChanged: (q) {
                    if (!ParabolaBridge.isAvailable || q.trim().length < 2) {
                      return;
                    }
                    final hits =
                        ParabolaBridge().searchCities(q.trim(), limit: 6);
                    setDlg(() => cityHits = hits);
                  },
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const Key('chart_context_globe_btn'),
                    icon: const Icon(PIcons.public, size: 16),
                    label: Text(l10n.globePickerAction),
                    onPressed: () async {
                      final p = await showGlobeLocationPicker(
                        ctx,
                        initialLat: double.tryParse(latCtrl.text.trim()) ?? lat,
                        initialLon: double.tryParse(lonCtrl.text.trim()) ?? lon,
                        query: cityCtrl.text.trim(),
                      );
                      if (p == null) return;
                      setDlg(() {
                        lat = p.lat;
                        lon = p.lon;
                        placeName = p.label;
                        latCtrl.text = p.lat.toStringAsFixed(4);
                        lonCtrl.text = p.lon.toStringAsFixed(4);
                        cityHits = const [];
                      });
                    },
                  ),
                ),
                if (cityHits.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    constraints: const BoxConstraints(maxHeight: 130),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppTheme.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: cityHits.length,
                      itemBuilder: (_, idx) {
                        final h = cityHits[idx];
                        final name =
                            '${h['name'] ?? ''}, ${h['country'] ?? ''}'.trim();
                        final hLat = (h['lat'] as num?)?.toDouble();
                        final hLon = (h['lon'] as num?)?.toDouble();
                        return ListTile(
                          dense: true,
                          visualDensity: AppDensity.compact,
                          title: Text(name, style: const TextStyle(fontSize: 12)),
                          onTap: () {
                            if (hLat == null || hLon == null) return;
                            setDlg(() {
                              lat = hLat;
                              lon = hLon;
                              placeName = name;
                              latCtrl.text = lat.toStringAsFixed(4);
                              lonCtrl.text = lon.toStringAsFixed(4);
                              cityHits = const [];
                            });
                          },
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: latCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          labelText: l10n.chartContextLatLabel,
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: lonCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          labelText: l10n.chartContextLonLabel,
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () {
              final pLat = double.tryParse(latCtrl.text.trim()) ?? lat;
              final pLon = double.tryParse(lonCtrl.text.trim()) ?? lon;
              final outLabel = labelCtrl.text.trim().isNotEmpty
                  ? labelCtrl.text.trim()
                  : placeName;
              Navigator.pop(
                ctx,
                initial.copyWith(
                  clearCaseAttachment: true,
                  label: outLabel,
                  jdUt: utcDateTimeToJd(selectedDt),
                  lat: pLat.clamp(-90.0, 90.0),
                  lon: pLon.clamp(-180.0, 180.0),
                  locationName: placeName,
                  hasLocation: true,
                  sourceKind: 'custom',
                ),
              );
            },
            child: Text(l10n.chartContextApply),
          ),
        ],
      ),
    ),
  );
  labelCtrl.dispose();
  cityCtrl.dispose();
  latCtrl.dispose();
  lonCtrl.dispose();
  return result;
}

/// Interactive chart context strip for standalone views (`/zr_view`,
/// `/dasha_view`, `/acg_view`, `/lunations_view`, `/observatory`).
class ChartContextSelectorBar extends StatelessWidget {
  final ResolvedChartContext current;
  final ValueChanged<ResolvedChartContext> onContextChanged;
  final bool showOpenInMainChart;

  const ChartContextSelectorBar({
    super.key,
    required this.current,
    required this.onContextChanged,
    this.showOpenInMainChart = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final sourceBadge = switch (current.sourceKind) {
      'vault_case' => l10n.chartContextBadgeVault,
      'active_tab' => l10n.chartContextBadgeTab,
      'live_sky' => l10n.chartContextBadgeLiveSky,
      'custom' => l10n.chartContextBadgeCustom,
      _ => l10n.chartContextBadgeChart,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 540;
        final items = <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              sourceBadge,
              style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: compact ? 160 : 260),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  current.displayTitle,
                  key: const Key('chart_context_active_label'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${formatJdShortUtc(current.jdUt)} • ${current.lat.toStringAsFixed(2)}°, ${current.lon.toStringAsFixed(2)}°',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 9.5),
                ),
              ],
            ),
          ),
          ActionChip(
            key: const Key('chart_context_vault_btn'),
            visualDensity: AppDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            avatar: Icon(PIcons.folder_open_rounded,
                size: 14, color: AppTheme.primary),
            label: Text(l10n.chartContextVaultBtn,
                style: const TextStyle(fontSize: 11)),
            onPressed: () async {
              final picked = await showVaultChartPickerSheet(context);
              if (picked != null) onContextChanged(picked);
            },
          ),
          ActionChip(
            key: const Key('chart_context_live_btn'),
            visualDensity: AppDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            avatar: Icon(PIcons.public_rounded,
                size: 14, color: AppTheme.secondary),
            label: Text(l10n.chartContextLiveSkyBtn,
                style: const TextStyle(fontSize: 11)),
            onPressed: () => onContextChanged(buildLiveSkyContext()),
          ),
          ActionChip(
            key: const Key('chart_context_custom_btn'),
            visualDensity: AppDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            avatar: Icon(PIcons.edit_calendar_rounded,
                size: 14, color: AppTheme.gold),
            label: Text(l10n.chartContextCustomBtn,
                style: const TextStyle(fontSize: 11)),
            onPressed: () async {
              final custom =
                  await showCustomMomentCityDialog(context, current);
              if (custom != null) onContextChanged(custom);
            },
          ),
          if (showOpenInMainChart)
            ActionChip(
              key: const Key('chart_context_open_main_btn'),
              visualDensity: AppDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              avatar: Icon(PIcons.open_in_new_rounded,
                  size: 14, color: AppTheme.text),
              label: Text(l10n.chartContextOpenMainBtn,
                  style: const TextStyle(fontSize: 11)),
              onPressed: () => Navigator.pushNamed(
                context,
                '/chart_view',
                arguments: current.toChartArgs(),
              ),
            ),
        ];

        return Container(
          key: const Key('chart_context_selector_bar'),
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 5 : 8,
          ),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.85),
            border: Border(
              bottom: BorderSide(color: AppTheme.border.withValues(alpha: 0.7)),
            ),
          ),
          child: compact
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        items[i],
                      ],
                    ],
                  ),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: items,
                ),
        );
      },
    );
  }
}
