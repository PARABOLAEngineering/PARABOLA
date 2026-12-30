import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../theme.dart';
import '../screens/welcome_flow_screen.dart';
import '../widgets/knowledgebase_sheet.dart';

class ObservatoryRouteArgs {
  final String featureId;
  final double jdUt;
  final double lat;
  final double lon;
  final String hsys;
  final int? ayanamsa;
  final String? chartName;
  final String? initialQueryId;

  const ObservatoryRouteArgs({
    this.featureId = 'observatory_overview',
    required this.jdUt,
    required this.lat,
    required this.lon,
    this.hsys = 'W',
    this.ayanamsa = 1,
    this.chartName,
    this.initialQueryId,
  });
}

/// Central URI/route dispatcher unifying Observatory sections, Knowledgebase,
/// Saved Temporal Queries, and Vault Cases.
class FeatureRouteDispatcher {
  static Future<void> dispatch(
    BuildContext context,
    String payload, {
    String? title,
    String kind = 'observatory_page',
    double? jdUt,
    double? lat,
    double? lon,
    String? hsys,
    int? ayanamsa,
    String? chartName,
  }) async {
    final p = payload.trim();
    if (p.isEmpty) return;

    final loc = AppThemeController.instance.userLocation;
    final defSettings = AppThemeController.instance.defaultChartSettings;
    final resolvedJd = jdUt ?? nowUtcJd();
    final resolvedLat = lat ?? loc?.lat ?? 51.4779;
    final resolvedLon = lon ?? loc?.lon ?? -0.0015;
    final resolvedHsys = hsys ?? defSettings.houseSystem;
    final resolvedAya = ayanamsa ?? defSettings.siderealAyanamsa ?? 1;

    // The curated reading list & channels tab (tab index 2 of /knowledgebase).
    if (p == 'kb:reading-list' || p == 'parabola://v1/knowledge/reading-list') {
      await Navigator.pushNamed(
        context,
        '/knowledgebase',
        arguments: {'tab': 2},
      );
      return;
    }

    if (p.startsWith('kb://') || p.startsWith('parabola://v1/knowledge/')) {
      await showKnowledgebaseArticleSheet(context, slug: p);
      return;
    }

    // Scripts, deep links and the GUI can replay the first-install tour without
    // clearing the profile; the caller decides whether it was already seen.
    if (p == 'parabola://v1/welcome' || p.startsWith('welcome:')) {
      await showWelcomeFlow(context, force: true);
      return;
    }

    if (p.startsWith('case:')) {
      final caseId = p.substring(5);
      await Navigator.pushNamed(
        context,
        '/case_workspace',
        arguments: {'caseId': caseId},
      );
      return;
    }

    if (p.startsWith('query:')) {
      final qid = p.substring(6);
      AppThemeController.instance.recordRecentFeature(
        PinnedFeatureRefConfig(
          id: qid,
          kind: 'saved_temporal_query',
          label: title ?? qid,
          targetArg: qid,
        ),
      );
      await Navigator.pushNamed(
        context,
        '/observatory',
        arguments: ObservatoryRouteArgs(
          featureId: 'temporal_research_lab',
          jdUt: resolvedJd,
          lat: resolvedLat,
          lon: resolvedLon,
          hsys: resolvedHsys,
          ayanamsa: resolvedAya,
          chartName: chartName,
          initialQueryId: qid,
        ),
      );
      return;
    }

    final featureId = p.startsWith('observatory:') ? p.substring(12) : p;
    AppThemeController.instance.recordRecentFeature(
      PinnedFeatureRefConfig(id: featureId, kind: kind, label: title),
    );
    if (featureId == 'almanac') {
      await Navigator.pushNamed(context, '/almanac');
      return;
    }
    if (featureId == 'zodiac_palette') {
      await Navigator.pushNamed(context, '/chart_colors');
      return;
    }
    if (featureId == 'progressions_solar_arc') {
      // Its own screen: date controls, biwheel and contacts. The Observatory
      // page of the same name keeps the returns.
      await Navigator.pushNamed(
        context,
        '/progressions',
        arguments: jdUt == null
            ? null
            : {
                'jdUt': jdUt,
                'lat': resolvedLat,
                'lon': resolvedLon,
                'hsys': resolvedHsys,
                'siderealAyanamsa': ?ayanamsa,
                'label': ?chartName,
              },
      );
      return;
    }
    await Navigator.pushNamed(
      context,
      '/observatory',
      arguments: ObservatoryRouteArgs(
        featureId: featureId,
        jdUt: resolvedJd,
        lat: resolvedLat,
        lon: resolvedLon,
        hsys: resolvedHsys,
        ayanamsa: resolvedAya,
        chartName: chartName,
      ),
    );
  }
}
