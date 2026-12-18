part of '../../screens/chart_view_screen.dart';

// ─── Tabbed Analysis Panel ────────────────────────────────────────────────────

class _DashaTabConfig {
  final bool showTab;
  final Map<String, dynamic>? data;
  final bool loading;
  final bool subscribed;
  final Set<String> expandedPaths;
  final ValueChanged<String> onTogglePath;
  final VoidCallback onOpenFull;
  final VoidCallback? onToggleSubscribe;

  const _DashaTabConfig({
    required this.showTab,
    required this.data,
    required this.loading,
    required this.subscribed,
    required this.expandedPaths,
    required this.onTogglePath,
    required this.onOpenFull,
    this.onToggleSubscribe,
  });
}

class _ArabicPartsTabConfig {
  final bool enabled;
  final bool showOnWheel;
  final String query;
  final String category;
  final bool traditionalOnly;
  final Set<String> pinnedIds;
  final List<Map<String, dynamic>> parts;
  final int totalCatalog;
  final bool effectiveDay;
  final ValueChanged<bool> onToggleEnabled;
  final ValueChanged<bool> onToggleOnWheel;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onCategoryChanged;
  final ValueChanged<bool> onToggleTraditionalOnly;
  final ValueChanged<String> onTogglePin;

  const _ArabicPartsTabConfig({
    required this.enabled,
    required this.showOnWheel,
    required this.query,
    required this.category,
    required this.traditionalOnly,
    required this.pinnedIds,
    required this.parts,
    required this.totalCatalog,
    required this.effectiveDay,
    required this.onToggleEnabled,
    required this.onToggleOnWheel,
    required this.onQueryChanged,
    required this.onCategoryChanged,
    required this.onToggleTraditionalOnly,
    required this.onTogglePin,
  });
}

class _FixedStarsTabConfig {
  final bool showOnWheel;
  final String catalog;
  final double orbDeg;
  final bool conjunctionsOnly;
  final String query;
  final Set<String> pinnedIds;
  final List<Map<String, dynamic>> stars;
  final int totalCatalog;
  final ValueChanged<bool> onToggleOnWheel;
  final ValueChanged<String> onCatalogChanged;
  final ValueChanged<double> onOrbChanged;
  final ValueChanged<bool> onToggleConjunctionsOnly;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onTogglePin;

  const _FixedStarsTabConfig({
    required this.showOnWheel,
    required this.catalog,
    required this.orbDeg,
    required this.conjunctionsOnly,
    required this.query,
    required this.pinnedIds,
    required this.stars,
    required this.totalCatalog,
    required this.onToggleOnWheel,
    required this.onCatalogChanged,
    required this.onOrbChanged,
    required this.onToggleConjunctionsOnly,
    required this.onQueryChanged,
    required this.onTogglePin,
  });
}

class _AsteroidsTabConfig {
  final bool showOnWheel;
  final String tier;
  final double orbDeg;
  final bool conjunctionsOnly;
  final String query;
  final Set<int> pinnedIds;
  final List<Map<String, dynamic>> asteroids;
  final int totalCatalog;
  /// Matches for the query among every minor planet in the catalogue.
  final List<Map<String, dynamic>> catalogHits;
  final ValueChanged<bool> onToggleOnWheel;
  final ValueChanged<String> onTierChanged;
  final ValueChanged<double> onOrbChanged;
  final ValueChanged<bool> onToggleConjunctionsOnly;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<int> onTogglePin;

  const _AsteroidsTabConfig({
    required this.showOnWheel,
    required this.tier,
    required this.orbDeg,
    required this.conjunctionsOnly,
    required this.query,
    required this.pinnedIds,
    required this.asteroids,
    required this.totalCatalog,
    this.catalogHits = const [],
    required this.onToggleOnWheel,
    required this.onTierChanged,
    required this.onOrbChanged,
    required this.onToggleConjunctionsOnly,
    required this.onQueryChanged,
    required this.onTogglePin,
  });
}

class _AnalysisTabPanel extends StatelessWidget {
  final WindingController controller;
  final int activeTab;
  final int? selectedPlanetIndex;
  final ValueChanged<int> onTabChanged;
  final ValueChanged<int> onPlanetTapped;
  final _DashaTabConfig dashas;
  final _ArabicPartsTabConfig arabicParts;
  final _FixedStarsTabConfig fixedStars;
  final _AsteroidsTabConfig asteroids;
  final ValueChanged<String>? onLotTapped;

  const _AnalysisTabPanel({
    required this.controller,
    required this.activeTab,
    required this.selectedPlanetIndex,
    required this.onTabChanged,
    required this.onPlanetTapped,
    required this.dashas,
    required this.arabicParts,
    required this.fixedStars,
    required this.asteroids,
    this.onLotTapped,
  });

  static Widget _catalogCard({required List<Widget> children}) => Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: AppTheme.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  static Widget _catalogSearchField({
    required Key key,
    required String initialValue,
    required ValueChanged<String> onChanged,
    required String hintText,
  }) =>
      TextFormField(
        key: key,
        initialValue: initialValue,
        onChanged: onChanged,
        style: TextStyle(color: AppTheme.text, fontSize: 12.5),
        decoration: InputDecoration(
          isDense: true,
          hintText: hintText,
          hintStyle: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          prefixIcon: Icon(PIcons.search_rounded, size: 16, color: AppTheme.textMuted),
          filled: true,
          fillColor: AppTheme.surfaceHighlight,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: AppTheme.border),
          ),
        ),
      );

  static Widget _wheelPinButton({
    required Key key,
    required bool isPinned,
    required String pinTooltip,
    required String unpinTooltip,
    required VoidCallback onPressed,
  }) =>
      IconButton(
        key: key,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.padded,
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(36),
        ),
        tooltip: isPinned ? unpinTooltip : pinTooltip,
        icon: Icon(
          isPinned ? PIcons.push_pin_rounded : PIcons.push_pin_outlined,
          size: 16,
          color: isPinned ? AppTheme.gold : AppTheme.textMuted,
        ),
        onPressed: onPressed,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final tabDefs = <({int idx, String label, Key? key})>[
      (idx: 0, label: l10n.chartTabPlanets(controller.planets.length), key: null),
      (idx: 1, label: l10n.chartTabHouses, key: null),
      (idx: 2, label: l10n.chartTabLots(controller.lots.length), key: null),
      (idx: 3, label: l10n.chartTabAspects(controller.aspects.length), key: null),
      (idx: 4, label: l10n.chartTabMidpoints(controller.midpoints.length), key: null),
      (
        idx: 5,
        label: fixedStars.stars.isNotEmpty
            ? l10n.chartTabStarsCount(fixedStars.stars.length)
            : l10n.chartTabStars,
        key: const Key('chart_tab_fixed_stars'),
      ),
      if (dashas.showTab) (idx: 6, label: l10n.chartHubDashas, key: null),
      (
        idx: 7,
        label: asteroids.asteroids.isNotEmpty
            ? l10n.chartTabAsteroidsCount(asteroids.asteroids.length)
            : l10n.chartToggleAsteroids,
        key: const Key('chart_tab_asteroids'),
      ),
    ];
    final effectiveTab = (!dashas.showTab && activeTab == 6) ? 0 : activeTab;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: tabDefs.map((tab) {
                final selected = tab.idx == activeTab;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: tab.key,
                    label: Text(
                      tab.label,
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
                    onSelected: (_) => onTabChanged(tab.idx),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          if (effectiveTab == 0) _buildPlanetsTab(l10n),
          if (effectiveTab == 1) _buildHousesTab(context),
          if (controller.isActualSky && (effectiveTab == 2 || effectiveTab == 6))
            Text(
              effectiveTab == 2
                  ? l10n.chartLotsNotInActualSky
                  : l10n.chartDashasNotInActualSky,
              key: const Key('actual_sky_tab_not_defined'),
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            )
          else if (effectiveTab == 2) _buildLotsTab(context),
          if (effectiveTab == 3) _buildAspectsTab(context),
          if (effectiveTab == 4) _buildMidpointsTab(l10n),
          if (effectiveTab == 5) _buildFixedStarsTab(context),
          if (effectiveTab == 6 && dashas.showTab && !controller.isActualSky)
            _buildDashasTab(context),
          if (effectiveTab == 7) _buildAsteroidsTab(context),
        ],
      ),
    );
  }

  Widget _buildDashasTab(BuildContext context) {
    final l10n = l10nOf(context);
    final d = dashas.data;
    if (dashas.loading && d == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: CircularProgressIndicator.adaptive(strokeWidth: 2)),
      );
    }
    if (d == null) {
      return Column(
        key: const Key('chart_dashas_tab_panel'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.chartDashaTabEmpty,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('chart_dasha_open_explorer_btn'),
            onPressed: dashas.onOpenFull,
            icon: Icon(PIcons.auto_graph_rounded, size: 16, color: AppTheme.gold),
            label: Text(
              l10n.chartOpenDashaExplorer,
              style: TextStyle(color: AppTheme.secondary, fontSize: 12),
            ),
          ),
        ],
      );
    }

    final nakName = (d['nakshatraName'] as String?) ?? '?';
    final pada = (d['nakshatraPada'] as num?)?.toInt() ?? 1;
    final nakLord = (d['nakshatraLord'] as String?) ?? '?';
    final balanceStr = (d['birthBalanceDisplay'] as String?) ?? '—';
    final ayanamsaName = (d['ayanamsaName'] as String?) ?? 'Lahiri';
    final active = (d['active'] as Map?)?.cast<String, dynamic>();
    final summaryLine = (active?['summaryLine'] as String?) ?? '—';
    final mahadashas = ((d['mahadashas'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    return Column(
      key: const Key('chart_dashas_tab_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l10n.chartBakedDasha(((d['system'] as String?) ?? 'vimshottari').toUpperCase()),
              style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (dashas.onToggleSubscribe != null)
                  OutlinedButton.icon(
                    key: const Key('chart_dasha_subscribe_btn'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: AppDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      side: BorderSide(
                        color: dashas.subscribed
                            ? AppTheme.gold
                            : AppTheme.secondary.withValues(alpha: 0.5),
                      ),
                    ),
                    onPressed: dashas.onToggleSubscribe,
                    icon: Icon(
                      dashas.subscribed
                          ? PIcons.notifications_active_rounded
                          : PIcons.notifications_none_rounded,
                      size: 14,
                      color:
                          dashas.subscribed ? AppTheme.gold : AppTheme.secondary,
                    ),
                    label: Text(
                      dashas.subscribed
                          ? l10n.chartDashaAlertsActive
                          : l10n.chartDashaAlertsSubscribe,
                      style: TextStyle(
                        color: dashas.subscribed
                            ? AppTheme.gold
                            : AppTheme.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: l10n.chartDashaGuideTooltip,
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                    minimumSize: const Size.square(36),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(PIcons.menu_book_rounded,
                      size: 16, color: AppTheme.secondary),
                  onPressed: () => showKnowledgebaseArticleSheet(
                    context,
                    slug: 'kb://traditions/vimshottari-dasha',
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Builder(builder: (_) {
                final nakIdx = resolveNakshatraIndex(
                  index: (d['nakshatraIndex'] as num?)?.toInt(),
                  name: nakName,
                  siderealLon: (d['seedSiderealLon'] as num?)?.toDouble(),
                );
                return Tooltip(
                  message: nakIdx != null
                      ? nakshatraHoverSummary(nakIdx, pada: pada)
                      : l10n.chartNakshatraPadaLord(nakName, '$pada', localizeAstroName(l10n, nakLord)),
                  child: InkWell(
                    key: const Key('chart_dasha_nak_kb_tap'),
                    borderRadius: BorderRadius.circular(6),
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
                          if (nakIdx != null) ...[
                            NakshatraPictogramIcon(
                              index: nakIdx,
                              size: 16,
                              color: AppTheme.gold,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              l10n.chartNakshatraPadaLordAyanamsa(nakName, '$pada', localizeAstroName(l10n, nakLord), ayanamsaName),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                decoration: nakIdx != null
                                    ? TextDecoration.underline
                                    : null,
                                decorationColor:
                                    AppTheme.gold.withValues(alpha: 0.45),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 3),
              Text(
                l10n.chartBirthBalanceActive(balanceStr, localizeAstroPhrase(l10n, summaryLine)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppTheme.secondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final md in mahadashas) ...[
          _buildChartDashaMdRow(l10n, md),
        ],
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: const Key('chart_dasha_open_explorer_btn'),
          onPressed: dashas.onOpenFull,
          icon: Icon(PIcons.open_in_new_rounded,
              size: 15, color: AppTheme.secondary),
          label: Text(
            l10n.chartOpenFullDashaExplorer,
            style: TextStyle(color: AppTheme.secondary, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildChartDashaMdRow(AppLocalizations l10n, Map<String, dynamic> md) {
    final path = (md['path'] as String?) ?? '${md['lord']}';
    final lord = (md['lord'] as String?) ?? '?';
    final glyph = (md['lordGlyph'] as String?) ?? '•';
    final isActive = md['isActive'] == true;
    final isBalance = md['isBirthBalance'] == true;
    final expanded = dashas.expandedPaths.contains(path) || isActive;
    final subs = ((md['subperiods'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final start = formatDashaTimestamp(md['startUtc'] as String?, 1);
    final end = formatDashaTimestamp(md['endUtc'] as String?, 1);
    final dur = formatDashaDuration(
      (md['durationYears'] as num?)?.toDouble(),
      (md['durationDays'] as num?)?.toDouble(),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: isActive
            ? AppTheme.secondary.withValues(alpha: 0.1)
            : AppTheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive ? AppTheme.secondary : AppTheme.border,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: subs.isNotEmpty ? () => dashas.onTogglePath(path) : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Text(
                    glyph,
                    style: TextStyle(
                      color: isActive ? AppTheme.secondary : AppTheme.primaryText,
                      fontSize: 15,
                      fontFamily: 'AstroSymbols',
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
                                '${dashaLevelName(1)}: ${localizeAstroName(l10n, lord)}${isBalance ? l10n.chartDashaBalanceSuffix : ""}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 12,
                                  fontWeight: isActive
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isActive)
                              Text(
                                l10n.chartActiveBadge,
                                style: TextStyle(
                                  color: AppTheme.secondary,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                          ],
                        ),
                        Text(
                          '$start -> $end ($dur)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (subs.isNotEmpty)
                    Icon(
                      expanded
                          ? PIcons.expand_less_rounded
                          : PIcons.expand_more_rounded,
                      size: 16,
                      color: AppTheme.textMuted,
                    ),
                ],
              ),
            ),
          ),
          if (expanded && subs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
              child: Column(
                children: [
                  for (final ad in subs)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          Text(
                            '${ad['lord'] ?? '?'} AD',
                            style: TextStyle(
                              color: ad['isActive'] == true
                                  ? AppTheme.secondary
                                  : AppTheme.text,
                              fontSize: 10.5,
                              fontWeight: ad['isActive'] == true
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Flexible(
                            child: Text(
                              '${formatDashaTimestamp(ad['startUtc'] as String?, 2)} -> ${formatDashaTimestamp(ad['endUtc'] as String?, 2)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 9.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlanetsTab(AppLocalizations l10n) {
    if (controller.planets.isEmpty) {
      return Text(l10n.chartNoPlanetaryData,
          style: TextStyle(color: AppTheme.textMuted));
    }
    final sky = controller.isActualSky;
    return Column(
      children: [
        if (sky)
          Padding(
            key: const Key('actual_sky_not_defined_note'),
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              l10n.chartActualSkyPlanetsNote,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
            ),
          ),
        ...controller.planets.asMap().entries.map((entry) {
        final i = entry.key;
        final p = entry.value;
        final isSelected = selectedPlanetIndex == i;
        final isRx = p['isRetrograde'] == true;
        final isOob = p['isOutOfBounds'] == true;
        final dignity = p['dignity'] as String?;
        final house = p['house'];
        final speed = (p['speedLon'] as num?)?.toDouble() ?? 0.0;

        final houseNum = (house as num?)?.toInt() ?? 0;
        final uncSpan = (p['uncertaintySpanDeg'] as num?)?.toDouble() ?? 0.0;
        final possibleSigns = ((p['possibleSigns'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();

        final spokenPlanet = formatSpokenPlanet(
          p,
          ascAnchorLon: controller.hasHouses ? controller.asc : 0.0,
          includeClock: AppThemeController.instance.accessibility.clockFaceWheelNavigation,
        );
        final planetLon = (p['lon'] as num?)?.toDouble();
        final planetSabian = planetLon != null && !sky
            ? resolveSabianSummaryForLon(planetLon)
            : null;
        final con = p['constellation'];
        final neighbour = con is Map ? con['nearestNeighbour'] : null;
        final skyNote = neighbour is Map
            ? ' • ${l10n.chartDegFrom(formatDecimal((con['boundaryDistDeg'] as num?) ?? 0, 1), '${neighbour['name']}')}'
            : '';

        return Semantics(
          button: true,
          selected: isSelected,
          label: spokenPlanet,
          excludeSemantics: true,
          child: InkWell(
            onTap: () => onPlanetTapped(i),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.secondary.withValues(alpha: 0.12)
                  : AppTheme.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: isSelected ? AppTheme.secondary : AppTheme.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    p['glyph'] as String,
                    style: TextStyle(
                      color: AppTheme.primaryText,
                      fontSize: 16,
                      fontFamily: 'AstroSymbols',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              runSpacing: 2,
                              children: [
                                Text(
                                  localizeAstroName(l10n, p['name'] as String),
                                  style: TextStyle(
                                      color: AppTheme.text,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600),
                                ),
                                if (isRx) _tag('℞', AppTheme.error),
                                if (isOob) _tag('OOB', AppTheme.gold),
                                if (dignity != null)
                                  _tag(dignity, AppTheme.success),
                                if (p['isVargottama'] == true)
                                  _tag('Vargottama', AppTheme.gold),
                                if (p['isPushkaraNavamsa'] == true ||
                                    p['isPushkaraBhaga'] == true)
                                  _tag('Pushkara', AppTheme.success),
                                if (p['d60Deity'] is String)
                                  _tag(
                                    'D60: ${p['d60Deity']}',
                                    p['d60IsBenefic'] == true
                                        ? AppTheme.success
                                        : AppTheme.warning,
                                  ),
                                if (p['nakshatra'] != null)
                                  Builder(builder: (itemCtx) {
                                    final pNakIdx = resolveNakshatraIndex(
                                      index:
                                          (p['nakshatraIndex'] as num?)?.toInt(),
                                      name: p['nakshatra'] as String?,
                                      siderealLon:
                                          (p['lon'] as num?)?.toDouble(),
                                    );
                                    final pPada =
                                        (p['nakshatraPada'] as num?)?.toInt() ??
                                            1;
                                    final badgeRow = Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (pNakIdx != null) ...[
                                          NakshatraPictogramIcon(
                                            index: pNakIdx,
                                            size: 13,
                                            color: AppTheme.secondary,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Flexible(
                                          child: _tag(
                                              '${p['nakshatra']} P$pPada • ${p['nakshatraLord'] ?? ''}',
                                              AppTheme.secondary),
                                        ),
                                      ],
                                    );
                                    if (pNakIdx == null) return badgeRow;
                                    return Tooltip(
                                      message: nakshatraHoverSummary(
                                        pNakIdx,
                                        pada: pPada,
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(6),
                                        onTap: () => showNakshatraTooltipPopover(
                                          itemCtx,
                                          pNakIdx,
                                          pada: pPada,
                                        ),
                                        child: badgeRow,
                                      ),
                                    );
                                  }),
                                if (uncSpan >= 0.4)
                                  _tag('±${(uncSpan / 2).toStringAsFixed(1)}°',
                                      AppTheme.warning),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Builder(builder: (posCtx) {
                              final pLon = (p['lon'] as num?)?.toDouble();
                              final pSignIdx = sky
                                  ? null
                                  : (p['signIndex'] as num?)?.toInt() ??
                                      (pLon != null
                                          ? ((((pLon % 360.0) + 360.0) % 360.0) ~/
                                                  30.0)
                                              .clamp(0, 11)
                                          : null);
                              final fmtText = Text(
                                localizeAstroPhrase(l10n, p['formatted'] as String),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: 'monospace',
                                  decoration: pSignIdx != null
                                      ? TextDecoration.underline
                                      : null,
                                  decorationColor: AppTheme.secondary
                                      .withValues(alpha: 0.4),
                                ),
                              );
                              if (pSignIdx == null) return fmtText;
                              return Tooltip(
                                message: signHoverSummary(pSignIdx),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: () => showSignTooltipPopover(
                                    posCtx,
                                    pSignIdx,
                                  ),
                                  child: fmtText,
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${houseNum > 0 ? "H$houseNum" : l10n.chartStageHouseless} • ${speed >= 0 ? "+" : ""}${formatDecimal(speed, 3)}°/d$skyNote'
                        '${p['crossesSignBoundary'] == true && possibleSigns.isNotEmpty ? " • ${l10n.chartSignsList(possibleSigns.map((s) => localizeAstroName(l10n, s)).join("/"))}" : ""}',
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 10),
                      ),
                      if (planetSabian != null) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          '◎ ${planetSabian['degree']}°${planetSabian['signGlyph']} • ${planetSabian['imageTitle']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.secondary.withValues(alpha: 0.85),
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        );
      }),
      ],
    );
  }

  Widget _tag(String label, Color color) => Container(
        margin: const EdgeInsets.only(left: 5),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: TextStyle(
              color: color, fontSize: 9, fontWeight: FontWeight.w800),
        ),
      );

  Widget _buildHousesTab(BuildContext context) {
    final l10n = l10nOf(context);
    if (!controller.hasHouses) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metaBox(l10n.chartTabHouses, l10n.chartHousesOmitted),
              _metaBox(l10n.chartMetaZodiac, controller.zodiacMode),
              if (controller.ayanamsaDeg != 0)
                _metaBox(
                    l10n.chartMetaAyanamsa, '${formatDecimal(controller.ayanamsaDeg, 4)}°'),
              _metaBox(l10n.chartMetaObliquity,
                  '${formatDecimal(controller.trueObliquityDeg, 4)}°'),
            ],
          ),
          if (controller.reproducibilityFingerprint != null) ...[
            const SizedBox(height: 10),
            _siderealProvenanceBar(context),
          ],
          const SizedBox(height: 12),
          Text(
            l10n.chartHouselessNote,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
        ],
      );
    }

    final cusps = controller.cusps;
    final angles = [
      (l10n.chartAngleAsc, controller.asc, AppTheme.secondary),
      (l10n.chartAngleMc, controller.mc, AppTheme.primary),
      (l10n.chartAngleDsc, controller.dsc, AppTheme.secondary),
      (l10n.chartAngleIc, controller.ic, AppTheme.primary),
      ('ARMC', controller.armc, AppTheme.textMuted),
      (l10n.astroBodyVertex, controller.vertex, AppTheme.textMuted),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _metaBox(l10n.chartHouseSystemLabel, controller.hsys),
            _metaBox(l10n.chartMetaZodiac, controller.zodiacMode),
            if (controller.ayanamsaDeg != 0)
              _metaBox(l10n.chartMetaAyanamsa, '${formatDecimal(controller.ayanamsaDeg, 4)}°'),
            _metaBox(
                l10n.chartMetaObliquity, '${formatDecimal(controller.trueObliquityDeg, 4)}°'),
            _metaBox(l10n.chartMetaSect, controller.isDayChart ? l10n.chartSectDay : l10n.chartSectNight),
          ],
        ),
        if (controller.hasLocation)
          Builder(builder: (_) {
            final r = TwilightCard.reportFor(controller.currentJd, controller.lat, controller.lon);
            return r == null ? const SizedBox.shrink() : TwilightCard(report: r);
          }),
        if (controller.reproducibilityFingerprint != null) ...[
          const SizedBox(height: 10),
          _siderealProvenanceBar(context),
        ],
        const SizedBox(height: 12),
        Text(
          l10n.chartCardinalAngles,
          style: TextStyle(
              color: AppTheme.primaryText,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2),
        ),
        const SizedBox(height: 6),
        ...angles.map((a) {
          final normLon = ((a.$2 % 360.0) + 360.0) % 360.0;
          final signIdx = (normLon ~/ 30.0).clamp(0, 11);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(a.$1,
                    style: TextStyle(
                        color: a.$3,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                Tooltip(
                  message: signHoverSummary(signIdx),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => showSignTooltipPopover(context, signIdx),
                    child: Text(
                      formatSignDms(a.$2),
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 12,
                        fontFamily: 'monospace',
                        decoration: TextDecoration.underline,
                        decorationColor:
                            AppTheme.secondary.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ActionChip(
              key: const Key('houses_asc_sabian_chip'),
              visualDensity: AppDensity.compact,
              avatar: Text('◎',
                  style: TextStyle(color: AppTheme.secondary, fontSize: 12)),
              label: Text(
                'ASC ${resolveSabianSummaryForLon(controller.asc)['label']}',
                style: const TextStyle(fontSize: 11),
              ),
              onPressed: () => showKnowledgebaseArticleSheet(
                context,
                slug: sabianSlugForLongitude(controller.asc),
              ),
            ),
            ActionChip(
              key: const Key('houses_mc_sabian_chip'),
              visualDensity: AppDensity.compact,
              avatar: Text('◎',
                  style: TextStyle(color: AppTheme.primaryText, fontSize: 12)),
              label: Text(
                'MC ${resolveSabianSummaryForLon(controller.mc)['label']}',
                style: const TextStyle(fontSize: 11),
              ),
              onPressed: () => showKnowledgebaseArticleSheet(
                context,
                slug: sabianSlugForLongitude(controller.mc),
              ),
            ),
          ],
        ),
        if (cusps.length >= 13) ...[
          const SizedBox(height: 12),
          Text(
            l10n.chartHouseCusps,
            style: TextStyle(
                color: AppTheme.primaryText,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2),
          ),
          const SizedBox(height: 6),
          ...List.generate(12, (idx) {
            final house = idx + 1;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Tooltip(
                    message: houseHoverSummary(house),
                    child: InkWell(
                      key: Key('house_cusp_kb_link_$house'),
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => showHouseTooltipPopover(context, house),
                      child: Text(
                        l10n.chartHouseN('$house'),
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                          decoration: TextDecoration.underline,
                          decorationColor:
                              AppTheme.primaryText.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  ),
                  Text(formatSignDms(cusps[house]),
                      style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 12,
                          fontFamily: 'monospace')),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _siderealProvenanceBar(BuildContext context) {
    final l10n = l10nOf(context);
    final fp = controller.reproducibilityFingerprint ?? '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(PIcons.verified_outlined, size: 15, color: AppTheme.secondary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.chartSiderealFingerprint,
                  style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 9,
                      fontWeight: FontWeight.w800),
                ),
                Text(
                  fp,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 11,
                      fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pushNamed(
              context,
              '/sidereal_observatory',
              arguments: {
                'jdUt': controller.currentJd,
                'bodyIds': controller.bodyIds,
                'initialConfig': controller.siderealConfig,
                'ayanamshaId': controller.siderealAyanamsa ?? 1,
              },
            ),
            child: Text(l10n.chartObservatoryButton, style: const TextStyle(fontSize: 10)),
          ),
        ],
      ),
    );
  }

  Widget _metaBox(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.border),
        ),
        child: Text(
          '$label: $value',
          style: TextStyle(color: AppTheme.text, fontSize: 11),
        ),
      );

  Widget _buildLotsTab(BuildContext context) {
    final l10n = l10nOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.lots.isEmpty)
          Text(
            l10n.chartLotsUnavailable,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          )
        else
          ...controller.lots.map((lot) {
            final name = lot['name'] as String? ?? '';
            final formula = lot['formulaSummary'] as String? ?? '';
            final sign = lot['signName'] as String? ?? '';
            final deg = (lot['deg'] as num).toInt();
            final min = (lot['min'] as num).toInt();
            final sec = (lot['sec'] as num).toInt();
            final house = lot['house'];
            final glyph =
                name == 'Fortune' ? '⊗' : (name == 'Spirit' ? '⊕' : '◈');
            return Semantics(
              label: formatSpokenLot(lot),
              hint: l10n.lotCardTapHint,
              button: true,
              excludeSemantics: true,
              child: InkWell(
                key: Key('lot_row_$name'),
                borderRadius: BorderRadius.circular(10),
                onTap: onLotTapped == null ? null : () => onLotTapped!(name),
                child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Text(glyph,
                        style: TextStyle(
                            color: AppTheme.gold,
                            fontSize: 16,
                            fontFamily: 'AstroSymbols')),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.chartLotOf(_lotName(l10n, name), '$house'),
                              style: TextStyle(
                                  color: AppTheme.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                          Text(formula,
                              style: TextStyle(
                                  color: AppTheme.textMuted, fontSize: 10)),
                        ],
                      ),
                    ),
                    Text(
                      '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\'${sec.toString().padLeft(2, '0')}" ${localizeAstroName(l10n, sign)}',
                      style: TextStyle(
                          color: AppTheme.secondary,
                          fontSize: 12,
                          fontFamily: 'monospace'),
                    ),
                  ],
                ),
              ),
              ),
            );
          }),
        const SizedBox(height: 8),
        _buildArabicPartsCatalogSection(context),
      ],
    );
  }

  Widget _buildArabicPartsCatalogSection(BuildContext context) {
    final l10n = l10nOf(context);
    const categories = [
      'All',
      'Hermetic',
      'Love & Family',
      'Career & Wealth',
      'Mind & Spirit',
      'Health & Crisis',
      'Travel & Destiny',
      'General',
    ];
    return _catalogCard(
      children: [
        SwitchListTile.adaptive(
          key: const Key('chart_arabic_parts_enable_switch'),
          dense: true,
          title: Text(
            l10n.chartArabicPartsTitle,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            l10n.chartArabicPartsSubtitle,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
          value: arabicParts.enabled,
          onChanged: arabicParts.onToggleEnabled,
        ),
        if (arabicParts.enabled) ...[
          Divider(height: 1, color: AppTheme.border),
          SwitchListTile.adaptive(
            key: const Key('chart_arabic_parts_wheel_switch'),
            dense: true,
            title: Text(
              l10n.chartArabicPartsPlotPinned(arabicParts.pinnedIds.length),
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              l10n.chartArabicPartsPinHint,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
            ),
            value: arabicParts.showOnWheel,
            onChanged: arabicParts.onToggleOnWheel,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _catalogSearchField(
                  key: const Key('chart_arabic_parts_search'),
                  initialValue: arabicParts.query,
                  onChanged: arabicParts.onQueryChanged,
                  hintText: l10n.chartArabicPartsSearchHint,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      key: const Key('chart_arabic_parts_traditional_chip'),
                      label: Text(l10n.chartArabicPartsTraditional,
                          style: const TextStyle(fontSize: 10.5)),
                      selected: arabicParts.traditionalOnly,
                      onSelected: arabicParts.onToggleTraditionalOnly,
                    ),
                    for (final cat in categories)
                      ChoiceChip(
                        key: Key(
                            'chart_arabic_parts_cat_${cat.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]+"), "_")}'),
                        label:
                            Text(_arabicCategoryLabel(l10n, cat), style: const TextStyle(fontSize: 10.5)),
                        selected: arabicParts.category == cat,
                        onSelected: (_) => arabicParts.onCategoryChanged(cat),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  (arabicParts.totalCatalog > 0
                          ? l10n.chartArabicPartsShowingOf(arabicParts.parts.length, arabicParts.totalCatalog)
                          : l10n.chartArabicPartsShowing(arabicParts.parts.length)) +
                      (arabicParts.effectiveDay ? l10n.chartArabicPartsDayFormulas : l10n.chartArabicPartsNightFormulas),
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                if (arabicParts.parts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l10n.chartArabicPartsNoMatch,
                      style: TextStyle(
                          color: AppTheme.textMuted, fontSize: 11.5),
                    ),
                  )
                else
                  for (final part in arabicParts.parts) ...[
                    Builder(
                      builder: (context) {
                        final id = (part['id'] as String?) ?? '';
                        final name = (part['name'] as String?) ?? '';
                        final formula =
                            (part['formulaSummary'] as String?) ?? '';
                        final sign = (part['signName'] as String?) ?? '';
                        final deg = (part['deg'] as num?)?.toInt() ?? 0;
                        final min = (part['min'] as num?)?.toInt() ?? 0;
                        final house = (part['house'] as num?)?.toInt() ?? 1;
                        final isPinned = arabicParts.pinnedIds.contains(id);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceHighlight,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isPinned
                                  ? AppTheme.gold.withValues(alpha: 0.7)
                                  : AppTheme.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Text(
                                '◇',
                                style: TextStyle(
                                  color: isPinned
                                      ? AppTheme.gold
                                      : AppTheme.textMuted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${localizeAstroName(l10n, name)} (H$house)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppTheme.text,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 2,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\' ${localizeAstroName(l10n, sign)}',
                                          style: TextStyle(
                                            color: AppTheme.secondary,
                                            fontSize: 10.5,
                                            fontFamily: 'monospace',
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          formula,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              _wheelPinButton(
                                key: Key('arabic_part_pin_$id'),
                                isPinned: isPinned,
                                pinTooltip: l10n.chartPinOntoWheel,
                                unpinTooltip: l10n.chartUnpinFromWheel,
                                onPressed: () => arabicParts.onTogglePin(id),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFixedStarsTab(BuildContext context) {
    final l10n = l10nOf(context);
    final q = fixedStars.query.trim().toLowerCase();
    final filtered = fixedStars.stars.where((s) {
      if (q.isEmpty) return true;
      final hay = [
        s['name'],
        s['bayer'],
        s['constellation'],
        s['nature'],
        s['brief'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _catalogCard(
          children: [
            SwitchListTile.adaptive(
              key: const Key('chart_fixed_stars_wheel_switch'),
              dense: true,
              title: Text(
                l10n.chartMenuShowFixedStars,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                l10n.chartStarsCatalogSubtitle(fixedStars.totalCatalog > 0 ? fixedStars.totalCatalog : fixedStars.stars.length),
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
              value: fixedStars.showOnWheel,
              onChanged: fixedStars.onToggleOnWheel,
            ),
            Divider(height: 1, color: AppTheme.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.chartStarsPreset,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cat in [
                        ('royal_4', 'Royal 4'),
                        ('behenian_15', 'Behenian 15'),
                        ('major_30', 'Major 30'),
                        ('all', l10n.chartStarsAll),
                      ])
                        ChoiceChip(
                          key: Key('chart_star_catalog_${cat.$1}'),
                          label: Text(cat.$2,
                              style: const TextStyle(fontSize: 10.5)),
                          selected: fixedStars.catalog == cat.$1,
                          onSelected: (_) => fixedStars.onCatalogChanged(cat.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.chartStarsConjunctionOrb,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final orb in const [1.0, 1.5, 2.0, 3.0])
                        ChoiceChip(
                          key: Key('chart_star_orb_${orb.toStringAsFixed(1)}'),
                          label: Text('${orb.toStringAsFixed(1)}°',
                              style: const TextStyle(fontSize: 10.5)),
                          selected: (fixedStars.orbDeg - orb).abs() < 0.05,
                          onSelected: (_) => fixedStars.onOrbChanged(orb),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            SwitchListTile.adaptive(
              key: const Key('chart_star_conj_only_switch'),
              dense: true,
              title: Text(
                l10n.chartConjunctionsOnly(formatDecimal(fixedStars.orbDeg, 1)),
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                l10n.chartStarsPinnedHint,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
              ),
              value: fixedStars.conjunctionsOnly,
              onChanged: fixedStars.onToggleConjunctionsOnly,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _catalogSearchField(
                key: const Key('chart_fixed_stars_search'),
                initialValue: fixedStars.query,
                onChanged: fixedStars.onQueryChanged,
                hintText: l10n.chartStarsFilterHint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          Text(
            fixedStars.conjunctionsOnly
                ? l10n.chartStarsNoneWithinOrb(formatDecimal(fixedStars.orbDeg, 1))
                : l10n.chartStarsNoMatch,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          )
        else
          for (final star in filtered) ...[
            Builder(
              builder: (context) {
                final id = (star['id'] as String?) ?? '';
                final name = (star['name'] as String?) ?? '';
                final bayer = (star['bayer'] as String?) ?? '';
                final constellation = (star['constellation'] as String?) ?? '';
                final mag = (star['mag'] as num?)?.toDouble() ?? 0.0;
                final nature = (star['nature'] as String?) ?? '';
                final brief = (star['brief'] as String?) ?? '';
                final sign = (star['signName'] as String?) ?? '';
                final deg = (star['deg'] as num?)?.toInt() ?? 0;
                final min = (star['min'] as num?)?.toInt() ?? 0;
                final house = (star['house'] as num?)?.toInt() ?? 1;
                final contacts = (star['contacts'] as List?) ?? const [];
                final isPinned = fixedStars.pinnedIds.contains(id);
                final isRoyal = star['isRoyal'] == true;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: contacts.isNotEmpty || isPinned
                          ? AppTheme.gold.withValues(alpha: 0.72)
                          : AppTheme.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '✦',
                            style: TextStyle(
                              color: contacts.isNotEmpty
                                  ? AppTheme.gold
                                  : AppTheme.secondary,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$name ($bayer • $constellation)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.text,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\' ${localizeAstroName(l10n, sign)} (H$house)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.secondary,
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          _wheelPinButton(
                            key: Key('fixed_star_pin_$id'),
                            isPinned: isPinned,
                            pinTooltip: l10n.chartPinStar,
                            unpinTooltip: l10n.chartUnpinFromWheel,
                            onPressed: () => fixedStars.onTogglePin(id),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${isRoyal ? l10n.chartRoyalStarPrefix : ''}${l10n.chartMag(formatDecimal(mag, 2))} • $nature',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (brief.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          brief,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                      if (contacts.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final c in contacts.whereType<Map>())
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppTheme.gold.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color:
                                        AppTheme.gold.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  '☌ ${localizeAstroName(l10n, '${c['targetName']}')} ${formatDecimal((c['orbDeg'] as num?)?.toDouble() ?? 0.0, 2)}°',
                                  style: TextStyle(
                                    color: AppTheme.gold,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
      ],
    );
  }

  Widget _buildAspectsTab(BuildContext context) {
    final l10n = l10nOf(context);
    if (controller.aspects.isEmpty) {
      return Text(l10n.chartNoAspectsWithinOrb,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12));
    }
    return Column(
      children: controller.aspects.map((asp) {
        final a = asp['bodyA'] as String? ?? '';
        final b = asp['bodyB'] as String? ?? '';
        final name = asp['aspectName'] as String? ?? '';
        final aL = localizeAstroName(l10n, a);
        final bL = localizeAstroName(l10n, b);
        final nameL = localizeAstroName(l10n, name);
        final orb = (asp['orbDeg'] as num).toDouble();
        final applying = asp['isApplying'] == true;
        final color = kAspectColors[name] ?? AppTheme.textMuted;
        final orbDeg = orb.floor();
        final orbMin = ((orb - orbDeg) * 60).round();
        final hasCertainty =
            asp.containsKey('certain') && controller.windowHours > 0.01;
        final certain = asp['certain'] != false;
        final activeFrac =
            (asp['activeFraction'] as num?)?.toDouble() ?? 1.0;

        return Semantics(
          label: formatSpokenAspect(asp),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showTransitTooltipDialog(
                context,
                title:
                    '${bodyGlyph(a)} $aL ${kAspectGlyphs[name] ?? nameL} ${bodyGlyph(b)} $bL',
                subtitle:
                    '$aL ${nameL.toLowerCase()} $bL • $orbDeg°${orbMin.toString().padLeft(2, '0')}\' ${applying ? l10n.chartApplying : l10n.chartSeparating}',
                bodyA: a,
                bodyB: b,
                aspectName: name,
                orbDeg: orb,
                isApplying: applying,
                dateDisplay: controller.displayMoment,
                accentColor: color,
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${bodyGlyph(a)} $aL  ${kAspectGlyphs[name] ?? ""}  ${bodyGlyph(b)} $bL',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 12.5,
                          fontFamily: 'AstroSymbols',
                        ),
                      ),
                    ),
                    Text(
                      '$nameL $orbDeg°${orbMin.toString().padLeft(2, '0')}\'',
                      style: TextStyle(
                          color: color,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: l10n.chartAspectInfoTooltip(nameL),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                          border:
                              Border.all(color: color.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(PIcons.menu_book_rounded,
                                size: 12, color: color),
                            const SizedBox(width: 3),
                            Text(
                              'KB',
                              style: TextStyle(
                                color: color,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              if (hasCertainty) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (certain
                            ? AppTheme.success
                            : AppTheme.warning)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    certain
                        ? l10n.chartAspectCertain
                        : l10n.chartAspectTimeDependent((activeFrac * 100).round()),
                    style: TextStyle(
                      color: certain
                          ? AppTheme.success
                          : AppTheme.warning,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: (applying ? AppTheme.success : AppTheme.textMuted)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  applying ? l10n.chartApplyingShort : l10n.chartSeparatingShort,
                  style: TextStyle(
                    color: applying ? AppTheme.success : AppTheme.textMuted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
        ),
        );
      }).toList(),
    );
  }

  Widget _buildMidpointsTab(AppLocalizations l10n) {
    if (controller.midpoints.isEmpty) {
      return Text(l10n.chartNoMidpoints,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12));
    }
    return Column(
      children: controller.midpoints.map((mp) {
        final pair = mp['pair'] as String? ?? '';
        final sign = mp['signName'] as String? ?? '';
        final deg = (mp['deg'] as num).toInt();
        final min = (mp['min'] as num).toInt();
        final sec = (mp['sec'] as num).toInt();
        return Semantics(
          label: l10n.chartMidpointSemantic(localizeAstroPhrase(l10n, pair), deg, min, localizeAstroName(l10n, sign)),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(localizeAstroPhrase(l10n, pair),
                    style: TextStyle(
                        color: AppTheme.textMuted, fontSize: 12)),
                Text(
                  '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\'${sec.toString().padLeft(2, '0')}" ${localizeAstroName(l10n, sign)}',
                  style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 12,
                      fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildAsteroidsTab(BuildContext context) {
    final l10n = l10nOf(context);
    final q = asteroids.query.trim().toLowerCase();
    final filtered = asteroids.asteroids.where((a) {
      if (q.isEmpty) return true;
      final hay = [
        a['name'],
        a['orbitClass'],
        a['signName'],
        a['number']?.toString(),
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    return Column(
      key: const Key('chart_asteroids_tab_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _catalogCard(
          children: [
            SwitchListTile.adaptive(
              key: const Key('chart_asteroids_wheel_switch'),
              dense: true,
              title: Text(
                l10n.chartAsteroidsShowOnWheel,
                style: TextStyle(
                  color: AppTheme.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                asteroids.totalCatalog > 300
                    ? l10n.chartAsteroidsFullCatalog(asteroids.totalCatalog)
                    : l10n.chartAsteroids300Catalog,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
              ),
              value: asteroids.showOnWheel,
              onChanged: asteroids.onToggleOnWheel,
            ),
            Divider(height: 1, color: AppTheme.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.chartAsteroidsTier,
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in [
                        ('goddess_4', 'Goddess 4'),
                        ('classic_16', 'Classic 16'),
                        ('extended_50', 'Extended 50'),
                        ('all_300', l10n.chartAsteroidsAll300),
                      ])
                        ChoiceChip(
                          key: Key('chart_asteroid_tier_${t.$1}'),
                          label: Text(t.$2,
                              style: const TextStyle(fontSize: 10.5)),
                          selected: asteroids.tier == t.$1,
                          onSelected: (_) => asteroids.onTierChanged(t.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.chartAsteroidsAspectOrb(formatDecimal(asteroids.orbDeg, 1)),
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final orb in const [0.5, 1.0, 1.5, 2.5, 3.5])
                        ChoiceChip(
                          label: Text('${orb.toStringAsFixed(1)}°',
                              style: const TextStyle(fontSize: 10.5)),
                          selected: (asteroids.orbDeg - orb).abs() < 0.05,
                          onSelected: (_) => asteroids.onOrbChanged(orb),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      l10n.chartConjunctionsOnly(formatDecimal(asteroids.orbDeg, 1)),
                      style: TextStyle(color: AppTheme.text, fontSize: 12),
                    ),
                    value: asteroids.conjunctionsOnly,
                    onChanged: asteroids.onToggleConjunctionsOnly,
                  ),
                  const SizedBox(height: 6),
                  _catalogSearchField(
                    key: const Key('chart_asteroids_search_field'),
                    initialValue: asteroids.query,
                    onChanged: asteroids.onQueryChanged,
                    hintText: asteroids.totalCatalog > 300
                        ? l10n.chartAsteroidsSearchAll(asteroids.totalCatalog)
                        : l10n.chartAsteroidsFilterHint,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (asteroids.catalogHits.isNotEmpty) ...[
          Text(l10n.chartAsteroidsAddFromCatalogue,
              style: TextStyle(color: AppTheme.text, fontSize: 12.5, fontWeight: FontWeight.w700)),
          for (final hit in asteroids.catalogHits)
            Builder(builder: (context) {
              final id = (hit['bodyId'] as num).toInt();
              final a = (hit['semiMajorAu'] as num?)?.toDouble();
              return ListTile(
                key: Key('asteroid_catalog_hit_$id'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${hit['name']}', style: TextStyle(color: AppTheme.text, fontSize: 12.5)),
                subtitle: Text(
                  [hit['glyph'], hit['orbitClass'], if (a != null) 'a ${a.toStringAsFixed(2)} AU']
                      .whereType<Object>()
                      .join(' · '),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
                trailing: _wheelPinButton(
                  key: Key('asteroid_pin_$id'),
                  isPinned: asteroids.pinnedIds.contains(id),
                  pinTooltip: l10n.chartPinNamed('${hit['name']}'),
                  unpinTooltip: l10n.chartUnpinFromWheel,
                  onPressed: () => asteroids.onTogglePin(id),
                ),
              );
            }),
          const SizedBox(height: 10),
        ],
        if (filtered.isEmpty)
          Text(
            asteroids.conjunctionsOnly
                ? l10n.chartAsteroidsNoneWithinOrb(formatDecimal(asteroids.orbDeg, 1))
                : l10n.chartAsteroidsEnableHint,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          )
        else
          ...filtered.take(80).map((ast) {
            final id = (ast['sweId'] as num?)?.toInt() ??
                (ast['id'] as num?)?.toInt() ??
                0;
            final name = localizeAstroName(l10n, (ast['name'] as String?) ?? l10n.chartAsteroid);
            final numStr = ast['mpcNumber'] ?? ast['number'];
            final orbClass = (ast['orbitClass'] as String?) ?? '';
            final sign = (ast['signName'] as String?) ?? '';
            final deg = (ast['deg'] as num?)?.toInt() ?? 0;
            final min = (ast['min'] as num?)?.toInt() ?? 0;
            final house = (ast['house'] as num?)?.toInt() ?? 1;
            final isRx = ast['isRetrograde'] == true;
            final contacts = (ast['contacts'] as List?) ?? const [];
            final isPinned = asteroids.pinnedIds.contains(id);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: contacts.isNotEmpty || isPinned
                      ? AppTheme.secondary.withValues(alpha: 0.72)
                      : AppTheme.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '⚳',
                        style: TextStyle(
                          color: contacts.isNotEmpty
                              ? AppTheme.gold
                              : AppTheme.secondary,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${numStr != null ? '($numStr) ' : ''}$name${isRx ? ' ℞' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\' ${localizeAstroName(l10n, sign)} (H$house)${orbClass.isNotEmpty ? ' • $orbClass' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.secondary,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      _wheelPinButton(
                        key: Key('asteroid_pin_$id'),
                        isPinned: isPinned,
                        pinTooltip: l10n.chartPinAsteroid,
                        unpinTooltip: l10n.chartUnpinFromWheel,
                        onPressed: () => asteroids.onTogglePin(id),
                      ),
                    ],
                  ),
                  if (contacts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: contacts.take(3).whereType<Map>().map((c) {
                        final orb = (c['orbDeg'] as num?)?.toDouble() ?? 0.0;
                        return _tag(
                          '${localizeAstroName(l10n, '${c['aspectName'] ?? ''}')} ${localizeAstroName(l10n, '${c['bodyName'] ?? ''}')} (${formatDecimal(orb, 2)}°)',
                          AppTheme.gold,
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }
}


/// Lot names from the core ("Fortune", "Spirit"…) as used in [AppLocalizations.chartLotOf]
/// (Spanish carries the preposition: "de la Fortuna").
String _lotName(AppLocalizations l, String name) => switch (name) {
      'Fortune' => l.chartLotFortune,
      'Spirit' => l.chartLotSpirit,
      'Eros' => l.chartLotEros,
      'Necessity' => l.chartLotNecessity,
      'Courage' => l.chartLotCourage,
      'Victory' => l.chartLotVictory,
      'Nemesis' => l.chartLotNemesis,
      _ => name,
    };

/// Display label for an Arabic-parts category filter value (the value stays English).
String _arabicCategoryLabel(AppLocalizations l, String cat) => switch (cat) {
      'All' => l.chartArabicCatAll,
      'Hermetic' => l.chartArabicCatHermetic,
      'Love & Family' => l.chartArabicCatLove,
      'Career & Wealth' => l.chartArabicCatCareer,
      'Mind & Spirit' => l.chartArabicCatMind,
      'Health & Crisis' => l.chartArabicCatHealth,
      'Travel & Destiny' => l.chartArabicCatTravel,
      'General' => l.chartArabicCatGeneral,
      _ => cat,
    };
