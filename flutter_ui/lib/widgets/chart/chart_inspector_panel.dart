part of '../../screens/chart_view_screen.dart';

// ─── Moment Header ───────────────────────────────────────────────────────────
//
// Date, time and place belong together: the first questions a person asks of
// a chart are "when is this?" and "where is this?" They live in one prominent
// card at the top, with the technical Julian Day and ephemeris source folded
// away behind a Details control so they never compete with the answer.

class _JdStatusBar extends StatefulWidget {
  final WindingController controller;
  final bool isInCase;
  final String title;
  final String? locationName;
  final String? caseLabel;
  final VoidCallback? onSave;
  final VoidCallback? onManageCase;
  final VoidCallback? onDeriveWoundChart;
  final VoidCallback? onAddWoundAsOuterRing;
  final VoidCallback? onRevertToStart;

  const _JdStatusBar({
    required this.controller,
    required this.title,
    this.isInCase = false,
    this.locationName,
    this.caseLabel,
    this.onSave,
    this.onManageCase,
    this.onDeriveWoundChart,
    this.onAddWoundAsOuterRing,
    this.onRevertToStart,
  });

  @override
  State<_JdStatusBar> createState() => _JdStatusBarState();
}

class _JdStatusBarState extends State<_JdStatusBar> {
  bool _showTechnicalDetails = false;

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final controller = widget.controller;
    final isWound = controller.isWound;
    final parts = chartMomentParts(
      controller.currentJd,
      lat: controller.lat,
      lon: controller.lon,
      hasLocation: controller.hasLocation,
      context: context,
    );
    final place = (widget.locationName ?? '').trim();
    final placeLabel = place.isNotEmpty
        ? place
        : (controller.hasLocation
            ? '${controller.lat.toStringAsFixed(2)}°, ${controller.lon.toStringAsFixed(2)}°'
            : l10n.chartNoLocationGeneralSky);
    final statusLabel = controller.isDragging
        ? l10n.chartStatusWinding
        : isWound
            ? l10n.chartStatusWound
            : l10n.chartStatusNatal;
    final statusColor = controller.isDragging
        ? AppTheme.primary
        : isWound
            ? AppTheme.secondary
            : AppTheme.success;

    return Container(
      key: const Key('chart_moment_header'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: isWound
              ? AppTheme.primary.withValues(alpha: 0.5)
              : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Chart name and where it lives.
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption(context).copyWith(
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              // Capped so a long translation or large text wraps the button
              // label instead of overflowing; English fits well under the cap.
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.45),
                child: widget.isInCase
                    ? _caseChip(context)
                    : _saveButton(context),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),

          // The answer: when this chart is, in the largest type on the card.
          Semantics(
            label:
                '${parts.dateLabel}, ${parts.yearLabel}, ${parts.timeLabel}. $placeLabel',
            excludeSemantics: true,
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpace.sm,
              runSpacing: 2,
              children: [
                Text(
                  '${parts.dateLabel}, ${parts.yearLabel}',
                  key: const Key('chart_moment_date'),
                  style: AppText.title(context).copyWith(
                    color: AppTheme.text,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  parts.timeLabel,
                  key: const Key('chart_moment_time'),
                  style: AppText.headline(context).copyWith(
                    color: AppTheme.secondary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.xs),

          // Where it is, immediately under when it is.
          Row(
            children: [
              Icon(
                controller.hasLocation
                    ? PIcons.location_on_rounded
                    : PIcons.public_rounded,
                size: 14,
                color: controller.hasLocation
                    ? AppTheme.secondary
                    : AppTheme.textMuted,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  placeLabel,
                  key: const Key('chart_moment_location'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(context).copyWith(
                    color: AppTheme.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (isWound) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              l10n.chartBirthMoment(controller.displayNatalMoment),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.micro(context).copyWith(
                color: AppTheme.textMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.sm),

          // One predictable row of actions; nothing else competes with it.
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                ),
                child: Text(
                  statusLabel,
                  softWrap: false,
                  style: AppText.micro(context).copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              _momentAction(
                key: const Key('chart_now_btn'),
                icon: PIcons.access_time_rounded,
                label: l10n.chartNowButton,
                color: AppTheme.secondary,
                onTap: () => controller.jumpToJd(nowUtcJd()),
              ),
              if (isWound)
                _momentAction(
                  key: const Key('chart_revert_start_time_btn'),
                  icon: PIcons.restore_rounded,
                  label: l10n.chartRevertToStart,
                  color: AppTheme.primary,
                  onTap: widget.onRevertToStart ??
                      () => controller.jumpToJd(controller.natalJd),
                ),
              if (isWound &&
                  !controller.isDragging &&
                  widget.onAddWoundAsOuterRing != null)
                _momentAction(
                  key: const Key('chart_add_wound_outer_ring_btn'),
                  icon: PIcons.donut_large_rounded,
                  label: l10n.chartOuterRingAction,
                  color: AppTheme.secondary,
                  onTap: widget.onAddWoundAsOuterRing!,
                ),
              if (isWound && widget.onDeriveWoundChart != null)
                _momentAction(
                  key: const Key('chart_derive_wound_btn'),
                  icon: PIcons.add_rounded,
                  label: widget.isInCase ? l10n.chartSaveAsTab : l10n.chartNewTab,
                  color: AppTheme.gold,
                  onTap: widget.onDeriveWoundChart!,
                ),
              _momentAction(
                key: const Key('chart_moment_details_btn'),
                icon: _showTechnicalDetails
                    ? PIcons.expand_less_rounded
                    : PIcons.expand_more_rounded,
                label: _showTechnicalDetails ? 'Less' : 'Details',
                color: AppTheme.textMuted,
                onTap: () => setState(
                  () => _showTechnicalDetails = !_showTechnicalDetails,
                ),
              ),
            ],
          ),
          if (_showTechnicalDetails) ...[
            const SizedBox(height: AppSpace.sm),
            Divider(height: 1, color: AppTheme.border),
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'JD ${controller.currentJd.toStringAsFixed(4)}',
                  style: AppText.mono(context).copyWith(
                    color: AppTheme.textMuted,
                    fontSize: 10,
                  ),
                ),
                _miniBadge(
                  !controller.hasHouses
                      ? l10n.chartNoHouses
                      : (controller.isDayChart ? l10n.chartDaySect : l10n.chartNightSect),
                  !controller.hasHouses
                      ? AppTheme.warning
                      : (controller.isDayChart
                          ? AppTheme.gold
                          : AppTheme.primary),
                ),
                if (controller.ephemerisSource.isNotEmpty)
                  _miniBadge(controller.ephemerisSource, AppTheme.textMuted),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _caseChip(BuildContext context) {
    final label = (widget.caseLabel ?? '').trim();
    final l10n = l10nOf(context);
    final spoken = label.isEmpty ? l10n.chartSavedChart : l10n.chartTabsSavedIn(label);
    return TouchTarget(
      child: Tooltip(
        message: spoken,
        child: Semantics(
          button: true,
          label: l10n.chartTapToManage(spoken),
          child: ButtonInkWell(
            key: const Key('chart_case_chip'),
            onTap: widget.onManageCase,
            borderRadius: BorderRadius.circular(AppRadius.chip),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppRadius.chip),
                border:
                    Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PIcons.folder_special_rounded,
                      size: 13, color: AppTheme.primary),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      l10n.chartSaved,
                      style: AppText.micro(context).copyWith(
                        color: AppTheme.primaryText,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Semantics(
                    button: true,
                    label: l10n.chartManageSavedChart,
                    child: ButtonInkWell(
                      key: const Key('chart_case_manage_btn'),
                      onTap: widget.onManageCase,
                      customBorder: const CircleBorder(),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          PIcons.more_horiz_rounded,
                          size: 13,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _saveButton(BuildContext context) => FilledButton.icon(
        key: const Key('chart_save_btn'),
        onPressed: widget.onSave,
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.warning,
          foregroundColor: AppTheme.background,
          visualDensity: AppDensity.compact,
          minimumSize: Size(0, AppDensity.hit(context)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        icon: const Icon(PIcons.bookmark_add_rounded, size: 15),
        label: Text(
          MediaQuery.sizeOf(context).width < 340 ? l10nOf(context).actionSave : l10nOf(context).chartSaveChart,
          style: AppText.micro(context).copyWith(fontWeight: FontWeight.w800),
        ),
      );

  Widget _momentAction({
    required Key key,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) =>
      TouchTarget(
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: ButtonInkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.chip),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.chip),
                border: Border.all(color: color.withValues(alpha: 0.42)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 13, color: color),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    softWrap: false,
                    style: AppText.micro(context).copyWith(
                      color: color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _miniBadge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: AppTheme.background,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppTheme.border),
        ),
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: color, fontSize: 9, fontWeight: FontWeight.w700),
        ),
      );
}

// ─── Winding Overlay ──────────────────────────────────────────────────────────

class _WindingOverlay extends StatelessWidget {
  final WindingController controller;
  const _WindingOverlay({required this.controller});

  @override
  Widget build(BuildContext context) {
    final idx = controller.dragPlanetIndex;
    final planetName = (idx != null && idx < controller.planets.length)
        ? controller.planets[idx]['name'] as String
        : '—';
    final targetLon = controller.dragPlanetLon;
    final deltaDeg = controller.dragDeltaLon;
    final liveJd = controller.resolvedDragJd ?? controller.currentJd;
    final dtLabel = formatChartMoment(liveJd,
        lat: controller.lat,
        lon: controller.lon,
        hasLocation: controller.hasLocation);
    final signPrefix = deltaDeg >= 0 ? '+' : '';
    final l10n = l10nOf(context);

    return Container(
      key: const ValueKey('winding_overlay'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('⟳ ',
                style: TextStyle(color: AppTheme.primaryText, fontSize: 14)),
            Expanded(
              child: Text(
                l10n.chartWindingOverlay(localizeAstroName(l10n, planetName), controller.dragForward ? l10n.chartWindingForward : l10n.chartWindingBackward, '$signPrefix${formatDecimal(deltaDeg, 1)}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          if (targetLon != null)
            Builder(builder: (_) {
              final z = lonToZodiacDms(targetLon);
              return Row(
                key: const ValueKey('winding_sign_degree_readout'),
                children: [
                  Text(
                    kSignGlyphs[z.signIndex],
                    style: TextStyle(
                      fontFamily: 'AstroSymbols',
                      fontSize: 18,
                      color: AppTheme.secondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${z.deg}°${z.min.toString().padLeft(2, '0')}′',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${z.signName} · ${targetLon.toStringAsFixed(2)}°',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ],
              );
            }),
          Text(
            '$dtLabel (JD ${liveJd.toStringAsFixed(4)})',
            style: TextStyle(
              color: AppTheme.secondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.chartWindingHint,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

// ─── Planet HUD Inspector Card ────────────────────────────────────────────────

class _PlanetInspectorCard extends StatefulWidget {
  final Map<String, dynamic> planet;
  final double jdUt;
  final List<Map<String, dynamic>> aspects;
  final Map<String, dynamic>? activeDasha;
  final double nakshatraOffsetDeg;
  final List<double>? mansionStarts;
  final Map<String, dynamic>? masterOfNativityReport;
  final String? masterPlanetName;
  final VoidCallback onClose;
  /// The chart's place, so times read in its local zone (null: device zone).
  final double? lat;
  final double? lon;

  const _PlanetInspectorCard({
    this.lat,
    this.lon,
    required this.planet,
    required this.jdUt,
    required this.aspects,
    this.activeDasha,
    this.nakshatraOffsetDeg = 0.0,
    this.mansionStarts,
    this.masterOfNativityReport,
    this.masterPlanetName,
    required this.onClose,
  });

  @override
  State<_PlanetInspectorCard> createState() => _PlanetInspectorCardState();
}

class _PlanetInspectorCardState extends State<_PlanetInspectorCard> {
  Map<String, dynamic>? _pheno;
  int? _phenoBodyId;
  double? _phenoJdUt;
  double? _phenoLat;
  double? _phenoLon;

  void _refreshPhenomenaIfNeeded() {
    final bodyId = (widget.planet['id'] as num?)?.toInt();
    if (_phenoBodyId == bodyId &&
        _phenoJdUt == widget.jdUt &&
        _phenoLat == widget.lat &&
        _phenoLon == widget.lon) {
      return;
    }
    _phenoBodyId = bodyId;
    _phenoJdUt = widget.jdUt;
    _phenoLat = widget.lat;
    _phenoLon = widget.lon;
    Map<String, dynamic>? next;
    if (bodyId != null && ParabolaBridge.isAvailable) {
      try {
        final list = ParabolaBridge().getPlanetaryPhenomena(
          jdUt: widget.jdUt,
          bodyId: bodyId,
          lat: widget.lat,
          lon: widget.lon,
        );
        if (list.isNotEmpty) next = list.first;
      } catch (_) {}
    }
    _pheno = next;
  }

  @override
  void initState() {
    super.initState();
    _refreshPhenomenaIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _PlanetInspectorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refreshPhenomenaIfNeeded();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final planet = widget.planet;
    final jdUt = widget.jdUt;
    final aspects = widget.aspects;
    final activeDasha = widget.activeDasha;
    final nakshatraOffsetDeg = widget.nakshatraOffsetDeg;
    final onClose = widget.onClose;
    final name = planet['name'] as String? ?? '?';
    final glyph = planet['glyph'] as String? ?? '?';
    final formatted = planet['formatted'] as String? ?? '';
    final house = planet['house'];
    final speed = (planet['speedLon'] as num?)?.toDouble() ?? 0.0;
    final ra = (planet['ra'] as num?)?.toDouble() ?? 0.0;
    final dec = (planet['dec'] as num?)?.toDouble() ?? 0.0;
    final bodyId = (planet['id'] as num?)?.toInt();
    final isRx = planet['isRetrograde'] == true;
    final isOob = planet['isOutOfBounds'] == true;
    final dignity = planet['dignity'] as String?;
    final uncSpan = (planet['uncertaintySpanDeg'] as num?)?.toDouble() ?? 0.0;
    final possibleSigns = ((planet['possibleSigns'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final houseNum = (house as num?)?.toInt() ?? 0;
    // Latitude-aware house, shown only when it differs from the ecliptic one.
    final mundo = (planet['houseInMundo'] as num?)?.toDouble();
    final mundoHouse = mundo?.floor();
    final mundoNote = (mundoHouse != null && houseNum > 0 && mundoHouse != houseNum)
        ? ' (${l10n.chartHouseInMundo(formatDecimal(mundo!, 2))})'
        : '';
    final lon = (planet['lon'] as num?)?.toDouble();
    final sabian = lon != null ? resolveSabianSummaryForLon(lon) : null;
    final normLon = lon != null ? (((lon % 360.0) + 360.0) % 360.0) : 0.0;
    final signIdx = (planet['signIndex'] as num?)?.toInt() ??
        (normLon ~/ 30.0).clamp(0, 11);
    final signMeta = kZodiacSignKbCatalog[((signIdx % 12) + 12) % 12];
    final decan1to3 = ((normLon % 30.0) ~/ 10.0).clamp(0, 2) + 1;
    final decanInfo = decanInfoFor(signMeta.index, decan1to3);
    final sidLonForNak = (planet['nakshatra'] != null)
        ? normLon
        : ((normLon - nakshatraOffsetDeg) % 360.0 + 360.0) % 360.0;
    final nakIdx = resolveNakshatraIndex(
          index: (planet['nakshatraIndex'] as num?)?.toInt(),
          name: planet['nakshatra'] as String?,
          siderealLon: sidLonForNak,
        ) ??
        nakshatraIndexForSiderealLon(sidLonForNak);
    final nakPada = (planet['nakshatraPada'] as num?)?.toInt() ??
        nakshatraPadaForSiderealLon(sidLonForNak);
    final nakMeta = kNakshatraKbCatalog[nakIdx];

    final pheno = _pheno;
    final bodyKbSlug = knowledgeSlugForBodyName(name);
    final phaseLabel = pheno?['phaseLabel'] as String?;
    final visState = pheno?['solarVisibilityState'] as String?;
    final apsisStatus = pheno?['apsisStatus'] as String?;
    final seasonSummary = pheno?['seasonSummary'] as String?;
    final hasDistinctSeasons = pheno?['hasDistinctSeasons'] == true;
    final geoDistAu = (pheno?['geoDistanceAu'] as num?)?.toDouble();
    final visualMag = (pheno?['visualMagnitude'] as num?)?.toDouble();

    final planetShort = VedicSquareChartGeometry.vedicPlanetShortLabel(
      name,
      id: bodyId,
    );
    final mdShort = VedicSquareChartGeometry.dashaLordShortCode(
      activeDasha?['mahadasha']?['lord'] as String?,
    );
    final adShort = VedicSquareChartGeometry.dashaLordShortCode(
      activeDasha?['antardasha']?['lord'] as String?,
    );
    final pdShort = VedicSquareChartGeometry.dashaLordShortCode(
      activeDasha?['pratyantardasha']?['lord'] as String?,
    );
    final isMdLord = activeDasha != null && planetShort == mdShort;
    final isAdLord = activeDasha != null && planetShort == adShort;
    final isPdLord = activeDasha != null && planetShort == pdShort;

    final bodyAspects = aspects
        .where((a) => a['bodyA'] == name || a['bodyB'] == name)
        .toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHighlight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.secondary.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(glyph,
                  style: TextStyle(
                      color: AppTheme.secondary,
                      fontSize: 22,
                      fontFamily: 'AstroSymbols')),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${localizeAstroName(l10n, name)} • ${localizeAstroPhrase(l10n, formatted)}',
                      style: TextStyle(
                          color: AppTheme.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${houseNum > 0 ? l10n.chartHouseN('$houseNum') : l10n.chartStageHouseless}$mundoNote • ${l10n.chartSpeed('${speed >= 0 ? "+" : ""}${formatDecimal(speed, 4)}')}'
                      '${uncSpan >= 0.4 ? " • ±${(uncSpan / 2).toStringAsFixed(1)}°" : ""}',
                      style: TextStyle(
                          color: AppTheme.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.chartCloseInspector,
                visualDensity: AppDensity.compact,
                icon: Icon(PIcons.close,
                    size: 16, color: AppTheme.textMuted),
                onPressed: onClose,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final l10n = l10nOf(context);
              final isTraditional =
                  AppThemeController.instance.isTraditionalLensActive;
              final isMasterPlanet = isTraditional &&
                  widget.masterPlanetName != null &&
                  widget.masterPlanetName!.trim().toLowerCase() ==
                      name.trim().toLowerCase();
              if (!isMasterPlanet) return const SizedBox.shrink();
              final summary =
                  (widget.masterOfNativityReport?['headlineBadge'] as String?) ??
                      '';
              final basis =
                  (widget.masterOfNativityReport?['masterBasis'] as String?) ??
                      '';
              final predTrace = (widget.masterOfNativityReport?['predominatorTrace']
                      as String?) ??
                  '';
              return Container(
                key: const Key('inspector_master_nativity_banner'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.gold.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.gold.withValues(alpha: 0.30),
                    width: 0.75,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SubtleCrownMark(
                          width: 11.0,
                          color: AppTheme.gold.withValues(alpha: 0.80),
                          strokeWidth: 0.95,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.inspectorMasterCrownBadge,
                            style: TextStyle(
                              color: AppTheme.gold.withValues(alpha: 0.92),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        summary,
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 10.5),
                      ),
                    ],
                    if (basis.isNotEmpty && basis != summary) ...[
                      const SizedBox(height: 2),
                      Text(
                        basis,
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 10.0),
                      ),
                    ],
                    if (predTrace.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        predTrace,
                        style: TextStyle(
                            color: AppTheme.textMuted, fontSize: 9.8),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('inspector_master_kb_btn'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: AppDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            side: BorderSide(
                                color: AppTheme.gold.withValues(alpha: 0.6)),
                            foregroundColor: AppTheme.gold,
                          ),
                          onPressed: () => showKnowledgebaseArticleSheet(
                            context,
                            slug: 'kb://traditions/master-of-the-nativity',
                          ),
                          icon: const Icon(PIcons.menu_book_outlined, size: 13),
                          label: Text(
                            l10n.inspectorMasterWhatIsButton,
                            style: const TextStyle(
                                fontSize: 10.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton.icon(
                          key: const Key('inspector_master_breakdown_btn'),
                          style: TextButton.styleFrom(
                            visualDensity: AppDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            foregroundColor: AppTheme.primary,
                          ),
                          onPressed: () => FeatureRouteDispatcher.dispatch(
                            context,
                            'observatory:master_of_nativity',
                            jdUt: widget.jdUt,
                          ),
                          icon: const Icon(
                              PIcons.auto_awesome_mosaic_rounded,
                              size: 13),
                          label: Text(
                            l10n.inspectorMasterBreakdownButton,
                            style: const TextStyle(
                                fontSize: 10.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          if (pheno != null) SkyVisibilityLine(pheno: pheno),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _chip('RA ${formatRaHms(ra)}', AppTheme.textMuted),
              _chip('Dec ${formatDecDms(dec)}', AppTheme.textMuted),
              if (uncSpan >= 0.4)
                _chip(l10n.chartUncertaintyChip(formatDecimal(uncSpan / 2, 1)),
                    AppTheme.warning),
              if (planet['crossesSignBoundary'] == true &&
                  possibleSigns.isNotEmpty)
                _chip(l10n.chartSignsChip(possibleSigns.map((s) => localizeAstroName(l10n, '$s')).join(' / ')),
                    AppTheme.warning),
              if (isRx)
                AstroInfoTooltipBadge(
                  compact: true,
                  label: l10n.chartRetrogradeBadge,
                  summary: l10n.chartRetrogradeSummary,
                  kbSlug: 'kb://astronomy/retrograde-and-synodic-cycles',
                  accentColor: AppTheme.error,
                  icon: PIcons.replay_rounded,
                ),
              if (isOob)
                AstroInfoTooltipBadge(
                  compact: true,
                  label: l10n.chartOobBadge,
                  summary: l10n.chartOobSummary,
                  kbSlug: 'kb://astronomy/ecliptic-declination-out-of-bounds',
                  accentColor: AppTheme.gold,
                  icon: PIcons.height_rounded,
                ),
              if (dignity != null) _chip(dignity.toUpperCase(), AppTheme.success),
              if (isMdLord)
                _chip(l10n.chartActiveMahadasha, AppTheme.primary),
              if (isAdLord)
                _chip(l10n.chartActiveAntardasha, AppTheme.secondary),
              if (isPdLord)
                _chip(l10n.chartActivePratyantardasha, AppTheme.gold),
              if (phaseLabel != null && phaseLabel.isNotEmpty)
                AstroInfoTooltipBadge(
                  compact: true,
                  label: phaseLabel,
                  summary: l10n.chartPhaseSummary,
                  kbSlug: 'kb://astronomy/planetary-phases-and-seasons',
                  bulletFacts: [
                    ?visState,
                    if (visualMag != null) l10n.chartApparentMag(formatDecimal(visualMag, 2)),
                    if (geoDistAu != null) l10n.chartGeocentricDist(formatDecimal(geoDistAu, 4)),
                  ],
                  accentColor: AppTheme.secondary,
                  icon: PIcons.brightness_6_rounded,
                ),
              if (apsisStatus != null &&
                  apsisStatus.isNotEmpty &&
                  apsisStatus != 'Apsides unavailable')
                AstroInfoTooltipBadge(
                  compact: true,
                  label: apsisStatus,
                  summary: l10n.chartApsisSummary,
                  kbSlug: 'kb://astronomy/perigee-apogee-apsides',
                  accentColor: AppTheme.primary,
                  icon: PIcons.track_changes_rounded,
                ),
              if (seasonSummary != null &&
                  seasonSummary.isNotEmpty &&
                  hasDistinctSeasons)
                AstroInfoTooltipBadge(
                  compact: true,
                  label: seasonSummary,
                  summary: l10n.chartSeasonSummary,
                  kbSlug: 'kb://astronomy/planetary-phases-and-seasons',
                  accentColor: AppTheme.gold,
                  icon: PIcons.wb_sunny_outlined,
                ),
              AstroInfoTooltipBadge(
                key: const Key('planet_inspector_kb_link'),
                compact: true,
                label: l10n.chartNasaScience(localizeAstroName(l10n, name)),
                summary: l10n.chartNasaScienceSummary(localizeAstroName(l10n, name)),
                kbSlug: bodyKbSlug,
                accentColor: AppTheme.secondary,
                icon: PIcons.menu_book_rounded,
              ),
              if (planet['constellation'] is Map)
                Text(
                  l10n.chartActualSkyNotDefined,
                  key: const Key('inspector_actual_sky_not_defined'),
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                )
              else if (lon != null) ...[
                _kbPill(
                  key: const Key('inspector_sign_tooltip_pill'),
                  tooltip: signHoverSummary(signMeta.index),
                  label: '${signMeta.glyph} ${localizeAstroName(l10n, signMeta.name)}',
                  color: AppTheme.zodiacColors[signMeta.index],
                  onTap: () => showSignTooltipPopover(context, signMeta.index),
                ),
                _kbPill(
                  key: const Key('inspector_decan_tooltip_pill'),
                  tooltip: decanHoverSummary(signMeta.index, decan1to3),
                  label: l10n.chartDecanPill(decanInfo.roman, localizeAstroName(l10n, decanInfo.chaldeanRuler)),
                  color: AppTheme.primary,
                  leading: Icon(PIcons.pie_chart_outline_rounded,
                      size: 11, color: AppTheme.primary),
                  onTap: () => showDecanTooltipPopover(
                    context,
                    signMeta.index,
                    decan1to3,
                  ),
                ),
                _kbPill(
                  key: const Key('inspector_nakshatra_tooltip_pill'),
                  tooltip: nakshatraHoverSummary(nakIdx, pada: nakPada),
                  label: '${nakMeta.name} P$nakPada',
                  color: AppTheme.gold,
                  leading: NakshatraPictogramIcon(
                    index: nakIdx,
                    size: 11,
                    color: AppTheme.gold,
                  ),
                  onTap: () => showNakshatraTooltipPopover(
                    context,
                    nakIdx,
                    pada: nakPada,
                  ),
                ),
              ],
              if (widget.mansionStarts case final starts? when lon != null)
                () {
                  final i = mansionIndexFor(normLon, starts);
                  return _kbPill(
                    key: const Key('inspector_mansion_tooltip_pill'),
                    tooltip: mansionHoverSummary(l10n, i),
                    label: l10n.chartMansionTitle(
                        kMansionKbCatalog[i].name, '${i + 1}'),
                    color: AppTheme.primary,
                    onTap: () => showMansionTooltipPopover(context, i,
                        starts: starts, natal: name == 'Moon'),
                  );
                }(),
              if (houseNum >= 1 && houseNum <= 12)
                _kbPill(
                  key: const Key('inspector_house_tooltip_pill'),
                  tooltip: houseHoverSummary(houseNum),
                  label: 'H$houseNum • ${kHouseKbCatalog[houseNum - 1].sanskritShort}',
                  color: AppTheme.primary,
                  leading: Icon(
                    PIcons.home_work_outlined,
                    size: 11,
                    color: AppTheme.primary,
                  ),
                  onTap: () => showHouseTooltipPopover(context, houseNum),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final ctrl = AppThemeController.instance;
              final isTraditional = ctrl.isTraditionalLensActive;
              final isVedic = ctrl.knowledgeLenses.isLensActive('vedic');
              final jumps = <(String, String)>[
                if (isVedic) ('observatory:shadbala', 'Shadbala'),
                if (isTraditional)
                  ('observatory:tropical_dignities', l10n.chartJumpDignities),
                if (isTraditional) ('observatory:antiscia', l10n.chartJumpAntiscia),
                if (isTraditional)
                  ('observatory:master_of_nativity', l10n.chartJumpMaster),
                if (isVedic) ('observatory:varga_explorer', 'Vargas'),
              ];
              if (jumps.isEmpty && !isVedic) return const SizedBox.shrink();
              final defs = ctrl.defaultChartSettings;
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (isVedic)
                    FilterChip(
                      key: const Key('inspector_karaka_badges_chip'),
                      label: Text(l10n.chartKarakasChip, style: const TextStyle(fontSize: 10.5)),
                      tooltip: l10n.setCdShowKarakasSub,
                      selected: defs.showKarakaBadges,
                      visualDensity: AppDensity.compact,
                      onSelected: (v) => ctrl.updateDefaultChartSettings(defs.copyWith(showKarakaBadges: v)),
                    ),
                  for (final j in jumps)
                    ActionChip(
                      key: Key('inspector_jump_${j.$1.substring(12)}'),
                      label: Text(j.$2, style: const TextStyle(fontSize: 10.5)),
                      visualDensity: AppDensity.compact,
                      onPressed: () => FeatureRouteDispatcher.dispatch(
                        context,
                        j.$1,
                        jdUt: jdUt,
                      ),
                    ),
                ],
              );
            },
          ),
          if (sabian != null) ...[
            const SizedBox(height: 10),
            ButtonInkWell(
              key: const Key('planet_inspector_sabian_card'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => showKnowledgebaseArticleSheet(
                context,
                slug: (sabian['slug'] as String?) ?? 'kb://traditions/sabian-symbols',
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.background.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: AppTheme.secondary.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '◎ SABIAN ${sabian['label']} • ${sabian['keyword']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.secondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '“${sabian['imageTitle']}”',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      PIcons.chevron_right_rounded,
                      size: 18,
                      color: AppTheme.secondary,
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (bodyAspects.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              l10n.chartAspectsToBody,
              style: TextStyle(
                  color: AppTheme.primaryText,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List<Widget>.generate(bodyAspects.length, (idx) {
                final a = bodyAspects[idx];
                final other =
                    (a['bodyA'] == name ? a['bodyB'] : a['bodyA']) as String? ??
                        '';
                final aspName = a['aspectName'] as String? ?? '';
                final orb = (a['orbDeg'] as num?)?.toDouble() ?? 0.0;
                final applying = a['isApplying'] == true;
                final col = kAspectColors[aspName] ?? AppTheme.textMuted;
                return ButtonInkWell(
                  key: Key('inspector_aspect_tooltip_$idx'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => showTransitTooltipDialog(
                    context,
                    title:
                        '${bodyGlyph(name)} ${localizeAstroName(l10n, name)} ${kAspectGlyphs[aspName] ?? localizeAstroName(l10n, aspName)} ${bodyGlyph(other)} ${localizeAstroName(l10n, other)}',
                    subtitle:
                        '${localizeAstroName(l10n, name)} ${localizeAstroName(l10n, aspName).toLowerCase()} ${localizeAstroName(l10n, other)} (${applying ? l10n.chartApplying : l10n.chartSeparating})',
                    bodyA: name,
                    bodyB: other,
                    aspectName: aspName,
                    orbDeg: orb,
                    isApplying: applying,
                    dateDisplay: formatChartMoment(jdUt,
                        lat: widget.lat,
                        lon: widget.lon,
                        hasLocation: widget.lat != null),
                    accentColor: col,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: col.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: col.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(PIcons.menu_book_rounded, size: 13, color: col),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            '${kAspectGlyphs[aspName] ?? ""} ${localizeAstroName(l10n, other)} ${localizeAstroName(l10n, aspName)} ${formatDecimal(orb, 2)}° ${applying ? l10n.chartApplyingLetter : l10n.chartSeparatingLetter} →',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: col,
                              fontSize: 12.5,
                              fontFamily: 'AstroSymbols',
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                              decorationColor: col.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(
          text,
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w700),
        ),
      );

  Widget _kbPill({
    required Key key,
    required String tooltip,
    required String label,
    required Color color,
    Widget? leading,
    required VoidCallback onTap,
  }) =>
      Tooltip(
        message: tooltip,
        child: ButtonInkWell(
          key: key,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  leading,
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.underline,
                    decorationColor: color.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

// ─── Step Controls ────────────────────────────────────────────────────────────

class _StepOption {
  final String label;
  final double days;
  const _StepOption(this.label, this.days);
}

class _StepControls extends StatelessWidget {
  final WindingController controller;
  final List<_StepOption> stepOptions;
  final int selectedStep;
  final ValueChanged<int> onStepSelected;

  const _StepControls({
    required this.controller,
    required this.stepOptions,
    required this.selectedStep,
    required this.onStepSelected,
  });

  @override
  Widget build(BuildContext context) {
    final step = stepOptions[selectedStep].days;

    return Column(children: [
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: stepOptions.asMap().entries.map((e) {
          final selected = e.key == selectedStep;
          return Semantics(
            button: true,
            selected: selected,
            child: GestureDetector(
            onTap: () => onStepSelected(e.key),
            child: AnimatedContainer(
              duration: AppMotion.fast,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.primary.withValues(alpha: 0.2)
                    : AppTheme.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? AppTheme.primary : AppTheme.border,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Text(
                e.value.label,
                style: TextStyle(
                  color: selected ? AppTheme.primaryText : AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),);
        }).toList(),
      ),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _WindButton(
          icon: PIcons.fast_rewind_rounded,
          semanticLabel: l10nOf(context).chartStepBackward,
          onTap: () {
            controller.stepBack(days: step);
            final a11y = AppThemeController.instance.accessibility;
            if (AppThemeController.instance.screenReaderActive && a11y.announceTimeWinding) {
              announceForAccessibility(
                context,
                l10nOf(context).chartWoundBackwardTo(controller.displayMoment),
              );
            }
          },
        ),
        const SizedBox(width: 24),
        _WindButton(
          icon: PIcons.fast_forward_rounded,
          semanticLabel: l10nOf(context).chartStepForward,
          onTap: () {
            controller.stepForward(days: step);
            final a11y = AppThemeController.instance.accessibility;
            if (AppThemeController.instance.screenReaderActive && a11y.announceTimeWinding) {
              announceForAccessibility(
                context,
                l10nOf(context).chartWoundForwardTo(controller.displayMoment),
              );
            }
          },
        ),
      ]),
    ]);
  }
}

class _WindButton extends StatelessWidget {
  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;
  const _WindButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 72,
          height: 44,
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border),
          ),
          child: Icon(icon, color: AppTheme.text, size: 22),
        ),
      ),
    );
  }
}

