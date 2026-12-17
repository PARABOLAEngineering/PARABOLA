import 'package:flutter/material.dart';

import '../../ffi_bridge.dart';
import '../../l10n/parabola_l10n.dart';
import '../../services/feature_route_dispatcher.dart';
import '../../theme.dart';
import 'universal_search_sheet.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';
import '../app_feedback.dart';

class PinnedFeaturesStrip extends StatelessWidget {
  final double? jdUt;
  final double? lat;
  final double? lon;
  final String? hsys;
  final int? ayanamsa;
  final String? chartName;

  const PinnedFeaturesStrip({
    super.key,
    this.jdUt,
    this.lat,
    this.lon,
    this.hsys,
    this.ayanamsa,
    this.chartName,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        final pins = ctrl.pinnedDashboardFeatures;
        final loc = ctrl.userLocation;
        final resolvedJd = jdUt ?? nowUtcJd();
        final resolvedLat = lat ?? loc?.lat ?? 51.4779;
        final resolvedLon = lon ?? loc?.lon ?? -0.0015;
        final resolvedAya = ayanamsa ?? ctrl.defaultChartSettings.siderealAyanamsa ?? 1;

        if (pins.isEmpty) {
          return Padding(
            key: const Key('pinned_features_strip_empty'),
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  key: const Key('open_universal_search_btn'),
                  avatar: Icon(PIcons.search_rounded,
                      size: 15, color: AppTheme.primary),
                  label: const Text('Find & Pin Tools',
                      style: TextStyle(fontSize: 11.5)),
                  visualDensity: AppDensity.compact,
                  onPressed: () => showUniversalSearchSheet(
                    context,
                    jdUt: resolvedJd,
                    lat: resolvedLat,
                    lon: resolvedLon,
                    hsys: hsys,
                    ayanamsa: resolvedAya,
                    chartName: chartName,
                  ),
                ),
                ActionChip(
                  key: const Key('open_observatory_hub_btn'),
                  avatar: Icon(PIcons.auto_awesome_mosaic_rounded,
                      size: 15, color: AppTheme.secondary),
                  label: Text(
                    'Observatory (${ctrl.exposureLevel})',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  visualDensity: AppDensity.compact,
                  onPressed: () => FeatureRouteDispatcher.dispatch(
                    context,
                    'observatory:observatory_overview',
                    jdUt: resolvedJd,
                    lat: resolvedLat,
                    lon: resolvedLon,
                    hsys: hsys,
                    ayanamsa: resolvedAya,
                    chartName: chartName,
                  ),
                ),
              ],
            ),
          );
        }

        final evaluated = ParabolaBridge().evaluatePinnedFeatures(
          pins: pins.map((p) => p.toWire()).toList(),
          jdUt: resolvedJd,
          lat: resolvedLat,
          lon: resolvedLon,
          siderealAyanamsa: resolvedAya,
        );

        return Padding(
          key: const Key('pinned_features_strip'),
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${l10nOf(context).dashPinnedSectionTitle.toUpperCase()} (${evaluated.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.secondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('open_universal_search_btn'),
                    style: TextButton.styleFrom(
                      visualDensity: AppDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => showUniversalSearchSheet(
                      context,
                      jdUt: resolvedJd,
                      lat: resolvedLat,
                      lon: resolvedLon,
                      hsys: hsys,
                      ayanamsa: resolvedAya,
                      chartName: chartName,
                    ),
                    icon: const Icon(PIcons.add_rounded, size: 15),
                    label: const Text('Pin / Find',
                        style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 82,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: evaluated.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final item = evaluated[idx];
                    final id = (item['id'] as String?) ?? '';
                    final title = (item['title'] as String?) ?? id;
                    final summary = (item['summaryValue'] as String?) ?? title;
                    final sub = (item['subtitle'] as String?) ?? '';
                    final payload = (item['routePayload'] as String?) ??
                        'observatory:$id';
                    return Material(
                      key: Key('pinned_feature_card_$id'),
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => FeatureRouteDispatcher.dispatch(
                          context,
                          payload,
                          title: title,
                          jdUt: resolvedJd,
                          lat: resolvedLat,
                          lon: resolvedLon,
                          hsys: hsys,
                          ayanamsa: resolvedAya,
                          chartName: chartName,
                        ),
                        child: Container(
                          width: 196,
                          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: AppTheme.primary.withValues(alpha: 0.35)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Tooltip(
                                    message: l10nOf(context).dashUnpinNamed(title),
                                    child: InkWell(
                                      key: Key('unpin_feature_$id'),
                                      onTap: () {
                                        ctrl.togglePinnedFeature(
                                          pins.firstWhere((p) => p.id == id,
                                              orElse: () => PinnedFeatureRefConfig(id: id)),
                                        );
                                        showUndoToast(
                                          context,
                                          l10nOf(context).shellRemovedNamed(title),
                                          () => ctrl.updateWorkspacePreferences(
                                            ctrl.workspacePreferences.copyWith(
                                              // The old order, plus anything pinned since.
                                              pinnedDashboardFeatures: {
                                                for (final p in [...pins, ...ctrl.pinnedDashboardFeatures])
                                                  (p.id, p.targetArg): p,
                                              }.values.toList(),
                                            ),
                                          ),
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(10, 2, 4, 6),
                                        child: Icon(PIcons.close,
                                            size: 16, color: AppTheme.textMuted),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                summary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 10,
                                ),
                              ),
                            ],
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
      },
    );
  }
}
