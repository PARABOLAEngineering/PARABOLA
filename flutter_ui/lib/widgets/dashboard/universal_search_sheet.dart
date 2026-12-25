import 'package:flutter/material.dart';

import '../../ffi_bridge.dart';
import '../../l10n/parabola_l10n.dart';
import '../../services/feature_route_dispatcher.dart';
import '../../theme.dart';
import '../astro_primitives.dart';
import '../liquid_glass.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';

Future<void> showUniversalSearchSheet(
  BuildContext context, {
  double? jdUt,
  double? lat,
  double? lon,
  String? hsys,
  int? ayanamsa,
  String? chartName,
  String initialQuery = '',
  void Function(String featureId)? onOpenFeature,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor:
        AppTheme.isLiquidGlass ? Colors.transparent : AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
    ),
    builder: (_) {
      final modal = _UniversalSearchModal(
        jdUt: jdUt,
        lat: lat,
        lon: lon,
        hsys: hsys,
        ayanamsa: ayanamsa,
        chartName: chartName,
        initialQuery: initialQuery,
        onOpenFeature: onOpenFeature,
      );
      if (!AppTheme.isLiquidGlass) return modal;
      return LiquidGlassSurface(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
        blurSigma: 20,
        refraction: 14,
        band: 18,
        specular: 0.5,
        tint: AppTheme.surface,
        tintAmount: 0.30,
        shadow: AppTheme.shadowRaised,
        child: modal,
      );
    },
  );
}

class _UniversalSearchModal extends StatefulWidget {
  final double? jdUt;
  final double? lat;
  final double? lon;
  final String? hsys;
  final int? ayanamsa;
  final String? chartName;
  final String initialQuery;
  final void Function(String featureId)? onOpenFeature;

  const _UniversalSearchModal({
    this.jdUt,
    this.lat,
    this.lon,
    this.hsys,
    this.ayanamsa,
    this.chartName,
    this.initialQuery = '',
    this.onOpenFeature,
  });

  @override
  State<_UniversalSearchModal> createState() => _UniversalSearchModalState();
}

class _UniversalSearchModalState extends State<_UniversalSearchModal> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialQuery);
  String _category = 'all';

  static const List<(String, String)> _categories = [
    ('all', 'All'),
    ('observatory_page', 'Observatory'),
    ('specific_varga', 'Vargas'),
    ('dasha_or_timing_widget', 'Timing'),
    ('strength_metric', 'Strength'),
    ('special_point_or_overlay', 'Overlays'),
    ('knowledgebase_article', 'KB'),
    ('saved_temporal_query', 'Queries'),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hits = ParabolaBridge().searchUniversal(
      query: _ctrl.text,
      categoryFilter: _category == 'all' ? null : _category,
      includeKb: true,
      includeCases: true,
      includeSavedQueries: true,
    );

    return DraggableScrollableSheet(
      key: const Key('universal_search_sheet'),
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => ListenableBuilder(
        listenable: AppThemeController.instance,
        builder: (context, _) {
          final ctrl = AppThemeController.instance;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppTheme.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(PIcons.travel_explore_rounded,
                            color: AppTheme.primary, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10nOf(context).dashSearchTooltip,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const LanguageQuickToggleButton(),
                        IconButton(
                          tooltip: 'Close search',
                          icon: Icon(PIcons.close,
                              size: 18, color: AppTheme.textMuted),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('universal_search_field'),
                      controller: _ctrl,
                      // Arriving with a query, show the answers, not the keyboard.
                      autofocus: widget.initialQuery.isEmpty,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: l10nOf(context).searchModalHint,
                        prefixIcon: const Icon(PIcons.search_rounded, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: AppTheme.surfaceHighlight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppTheme.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _categories.map((c) {
                          final selected = _category == c.$1;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(c.$2,
                                  style: const TextStyle(fontSize: 11)),
                              selected: selected,
                              visualDensity: AppDensity.compact,
                              onSelected: (_) =>
                                  setState(() => _category = c.$1),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: hits.isEmpty
                    ? const AstroEmptyState(
                        icon: PIcons.search_off_rounded,
                        title: 'No matching tools or entries',
                        subtitle:
                            'Try terms like Nadiamsa, Ashtakavarga, Almuten, Jaimini, or KP.',
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: hits.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final h = hits[idx];
                          final id = (h['id'] as String?) ?? '';
                          final title = (h['title'] as String?) ?? id;
                          final sub = (h['subtitle'] as String?) ?? '';
                          final kind = (h['resultKind'] as String?) ?? 'feature';
                          final category =
                              (h['category'] as String?) ?? 'observatory_page';
                          final pinnable = h['pinnable'] == true;
                          final payload =
                              (h['routePayload'] as String?) ?? 'observatory:$id';
                          final pinned = ctrl.isFeaturePinned(id);
                          return Material(
                            color: AppTheme.surfaceHighlight,
                            borderRadius: BorderRadius.circular(12),
                            child: ListTile(
                              key: Key('search_hit_$id'),
                              dense: true,
                              title: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '$kind • $sub',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                              trailing: pinnable
                                  ? IconButton(
                                      key: Key('pin_toggle_$id'),
                                      tooltip: pinned
                                          ? 'Unpin from Dashboard'
                                          : 'Pin to Dashboard',
                                      icon: Icon(
                                        pinned
                                            ? PIcons.push_pin_rounded
                                            : PIcons.push_pin_outlined,
                                        size: 18,
                                        color: pinned
                                            ? AppTheme.gold
                                            : AppTheme.textMuted,
                                      ),
                                      onPressed: () {
                                        ctrl.togglePinnedFeature(
                                          PinnedFeatureRefConfig(
                                            id: id,
                                            kind: category,
                                            label: title,
                                          ),
                                        );
                                      },
                                    )
                                  : Icon(PIcons.chevron_right_rounded,
                                      color: AppTheme.textMuted),
                              onTap: () {
                                Navigator.pop(context);
                                if (widget.onOpenFeature != null &&
                                    payload.startsWith('observatory:')) {
                                  widget.onOpenFeature!(
                                      payload.substring(12));
                                } else {
                                  FeatureRouteDispatcher.dispatch(
                                    context,
                                    payload,
                                    title: title,
                                    kind: category,
                                    jdUt: widget.jdUt,
                                    lat: widget.lat,
                                    lon: widget.lon,
                                    hsys: widget.hsys,
                                    ayanamsa: widget.ayanamsa,
                                    chartName: widget.chartName,
                                  );
                                }
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
