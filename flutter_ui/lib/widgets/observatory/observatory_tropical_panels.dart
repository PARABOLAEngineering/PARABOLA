import 'package:flutter/material.dart';

import '../../services/calendar_event_service.dart';
import '../../ffi_bridge.dart' show ParabolaBridge, ParabolaResearchBridge, asMapList;
import '../../l10n/astro_names.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../astro_primitives.dart';
import '../chart_context_selector_bar.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';
import '../../utils/astro_symbols.dart' show formatJdUtc;
import '../app_feedback.dart';

/// Modular Tropical, Hellenistic, Medieval & Uranian panels for
/// `AdvancedAnalysisHubScreen`.
// shortcut: panels are built synchronously, so the active strings are set per
// build; pass AppLocalizations into each helper if they ever build lazily.
late AppLocalizations _l;

Widget buildObservatoryTropicalPanel(
  BuildContext context, {
  required String featureId,
  required ResolvedChartContext chartContext,
  required Map<String, dynamic>? payload,
  required String boundsProfile,
  required ValueChanged<String> onBoundsChanged,
  required String masterLens,
  required ValueChanged<String> onMasterLensChanged,
  required String hellenisticMethod,
  required ValueChanged<String> onHellenisticMethodChanged,
  required String luminaryPolicy,
  required ValueChanged<String> onLuminaryPolicyChanged,
  bool allowModernPlanets = false,
  ValueChanged<bool>? onAllowModernPlanetsChanged,
  required int zrLotIndex,
  required ValueChanged<int> onZrLotChanged,
}) {
  _l = l10nOf(context);
  final root = payload ?? const <String, dynamic>{};
  final rep = (root['report'] as Map?)?.cast<String, dynamic>() ?? root;

  switch (featureId) {
    case 'overlay_antiscia':
      return _buildOverlaysControlPanel();
    case 'tropical_dignities':
      return _buildTropicalDignitiesPanel(
        rep,
        boundsProfile: boundsProfile,
        onBoundsChanged: onBoundsChanged,
      );
    case 'master_of_nativity':
      return _buildMasterOfNativityPanel(
        rep,
        masterLens: masterLens,
        onMasterLensChanged: onMasterLensChanged,
        hellenisticMethod: hellenisticMethod,
        onHellenisticMethodChanged: onHellenisticMethodChanged,
        luminaryPolicy: luminaryPolicy,
        onLuminaryPolicyChanged: onLuminaryPolicyChanged,
        allowModernPlanets: allowModernPlanets,
        onAllowModernPlanetsChanged: onAllowModernPlanetsChanged,
      );
    case 'antiscia':
      return _buildAntisciaPanel(rep);
    case 'zr_explorer':
      return _buildZrBridgePanel(
        context,
        chartContext,
        root,
        lotIndex: zrLotIndex,
        onLotChanged: onZrLotChanged,
      );
    case 'profections_firdaria':
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildProfectionsFirdariaPanel(root),
          if (root['extraTechniques'] is Map) ...[
            const SizedBox(height: 10),
            _buildExtraTechniquesPanel((root['extraTechniques'] as Map).cast<String, dynamic>()),
          ],
        ],
      );
    case 'primary_directions':
      return _buildPrimaryDirectionsPanel(root);
    case 'tropical_charts':
      return _buildHarmonicsAndDialPanel(root);
    case 'progressions_solar_arc':
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: const Key('obs_open_progressions_btn'),
            onPressed: () => Navigator.pushNamed(context, '/progressions', arguments: chartContext.toChartArgs()),
            icon: const Icon(PIcons.trending_up_rounded, size: 18),
            label: Text(_l.progTitle),
          ),
          const SizedBox(height: 10),
          _buildProgressionsReturnsPanel(root),
        ],
      );
    case 'electional_lab':
      return _buildElectionalLabPanel(context, root, chartContext);
    default:
      return _buildOverviewPanel(context, chartContext, rep);
  }
}

Widget _buildOverviewPanel(
  BuildContext context,
  ResolvedChartContext chartContext,
  Map<String, dynamic> p,
) {
  return AstroSectionCard(
    key: const Key('obs_panel_overview'),
    title: _l.toolObsUnifiedEpochBrief,
    subtitle: _l.toolObsSiderealPanchangaCrossSystemAnchors,
    icon: PIcons.auto_awesome_mosaic_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: _l.toolObsTithiPhase,
              value: (p['tithiName'] as String?) ?? 'Shukla Pratipada',
              detail: p['paksha']?.toString() ?? 'Sunrise Limb',
            ),
            AstroMetricTile(
              label: _l.toolObsJanmaActiveNakshatra,
              value: (p['nakshatraName'] as String?) ?? 'Ashwini',
              detail: 'Pada ${p['nakshatraPada'] ?? 1}',
            ),
            AstroMetricTile(
              label: _l.toolObsVaraHoraLord,
              value: (p['horaLord'] as String?) ?? 'Sun',
              detail: (p['varaName'] as String?) ?? 'Solar Vara',
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(PIcons.open_in_new_rounded, size: 15),
              label: Text(_l.toolObsMainGraphicalChart, style: TextStyle(fontSize: 11)),
              onPressed: () => Navigator.pushNamed(
                context,
                '/chart_view',
                arguments: chartContext.toChartArgs(),
              ),
            ),
            ActionChip(
              avatar: const Icon(PIcons.timeline_rounded, size: 15),
              label: Text(_l.toolObsDashaTimeline, style: TextStyle(fontSize: 11)),
              onPressed: () => Navigator.pushNamed(
                context,
                '/dasha_view',
                arguments: chartContext.toChartArgs(),
              ),
            ),
            ActionChip(
              avatar: const Icon(PIcons.timelapse_rounded, size: 15),
              label: Text(_l.toolObsZodiacalReleasing, style: TextStyle(fontSize: 11)),
              onPressed: () => Navigator.pushNamed(
                context,
                '/zr_view',
                arguments: chartContext.toChartArgs(),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

Widget _buildOverlaysControlPanel() {
  final ctrl = AppThemeController.instance;
  final ov = ctrl.defaultChartSettings.chartOverlays;
  return AstroSectionCard(
    key: const Key('chart_overlays_control_card'),
    title: _l.toolObsLiveChartWheelVedicSquareOverlays,
    subtitle: _l.toolObsPersistedCleanlyInsideDefaultChartSettings,
    icon: PIcons.layers_rounded,
    child: Column(
      children: [
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_antiscia'),
          dense: true,
          title: Text(_l.toolObsAntisciaMirrorChords180,
              style: TextStyle(fontSize: 12.5)),
          value: ov.antisciaMirrors,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(antisciaMirrors: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_contra_antiscia'),
          dense: true,
          title: Text(_l.toolObsContraAntisciaReflections360,
              style: TextStyle(fontSize: 12.5)),
          value: ov.contraAntisciaMirrors,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(contraAntisciaMirrors: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_bounds'),
          dense: true,
          title: Text(_l.toolObsEgyptianBoundsTermsTickRing,
              style: TextStyle(fontSize: 12.5)),
          value: ov.boundsTermsRing,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(boundsTermsRing: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_special_lagnas'),
          dense: true,
          title: Text(_l.toolObsSpecialLagnasUpagrahaMarkers,
              style: TextStyle(fontSize: 12.5)),
          value: ov.specialLagnas,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(specialLagnas: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_arudha'),
          dense: true,
          title: Text(_l.toolObsJaiminiArudhaPadasAlUl,
              style: TextStyle(fontSize: 12.5)),
          value: ov.arudhaPadas,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(arudhaPadas: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_almuten'),
          dense: true,
          title: Text(_l.toolObsMasterAlmutenHighlightRing,
              style: TextStyle(fontSize: 12.5)),
          value: ov.almutenHighlight,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(almutenHighlight: v)),
        ),
      ],
    ),
  );
}

Widget _buildTropicalDignitiesPanel(
  Map<String, dynamic> rep, {
  required String boundsProfile,
  required ValueChanged<String> onBoundsChanged,
}) {
  final profiles = asMapList(rep['profiles']);
  return AstroSectionCard(
    key: const Key('obs_panel_dignities'),
    title: _l.toolObsEssentialDignitiesBoundsSect,
    icon: PIcons.shield_outlined,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          children: ['egyptian', 'lilly_ptolemaic', 'critical_greek_ptolemaic']
              .map((bp) => ChoiceChip(
                    label: Text(bp, style: const TextStyle(fontSize: 11)),
                    selected: boundsProfile == bp,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onBoundsChanged(bp),
                  ))
              .toList(),
        ),
        const SizedBox(height: 10),
        if (profiles.isNotEmpty)
          AstroScrollableDataTable(
            columns: [_l.toolObsPlanet, _l.toolObsSign, _l.toolObsHouse, _l.toolObsScore, _l.toolObsPeregrine],
            rows: profiles
                .map((p) => [
                      '${p['planet'] ?? ''}',
                      localizeAstroName(_l, '${p['signName'] ?? ''}'),
                      'H${p['house'] ?? ''}',
                      '${p['score'] ?? 0}',
                      (p['peregrine'] == true ? 'Yes' : 'No'),
                    ])
                .toList(),
          )
        else
          AstroMetricTile(label: _l.toolObsBoundsConvention, value: boundsProfile),
      ],
    ),
  );
}

Widget _buildMasterOfNativityPanel(
  Map<String, dynamic> rep, {
  required String masterLens,
  required ValueChanged<String> onMasterLensChanged,
  required String hellenisticMethod,
  required ValueChanged<String> onHellenisticMethodChanged,
  required String luminaryPolicy,
  required ValueChanged<String> onLuminaryPolicyChanged,
  bool allowModernPlanets = false,
  ValueChanged<bool>? onAllowModernPlanetsChanged,
}) {
  final rawLeader = rep['almutenRawLeader'] as String?;
  final almutenWin = rep['almutenWinner'] as String?;
  final disqs = asMapList(rep['disqualifications']);
  final modernActive = rep['allowModernPlanets'] == true || allowModernPlanets;
  return AstroSectionCard(
    key: const Key('obs_panel_master_of_nativity'),
    title: _l.toolObsMasterOfTheNativityOikodespotesAlmutenFiguri,
    subtitle: modernActive
        ? _l.toolObsModernOuterCoRulersOptedInUranusNeptunePluto
        : _l.toolObsClassicalStewardSelectionSunIsNeverMasterOfT,
    icon: PIcons.workspace_premium_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: ['medieval', 'hellenistic']
              .map((l) => ChoiceChip(
                    label: Text(l.toUpperCase(),
                        style: const TextStyle(fontSize: 11)),
                    selected: masterLens == l,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onMasterLensChanged(l),
                  ))
              .toList(),
        ),
        if (masterLens == 'hellenistic') ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              ('porphyry_antiochus', _l.toolObsPorphyryAntiochus),
              ('valens_bound', _l.toolObsValensBound),
              ('firmicus_maternus', 'Firmicus IV.19'),
            ]
                .map((m) => ChoiceChip(
                      label: Text(m.$2, style: const TextStyle(fontSize: 10.5)),
                      selected: hellenisticMethod == m.$1,
                      visualDensity: AppDensity.compact,
                      onSelected: (_) => onHellenisticMethodChanged(m.$1),
                    ))
                .toList(),
          ),
        ],
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            FilterChip(
              label: Text(_l.toolObsStrict5PlanetRuleExcludeSunMoon,
                  style: TextStyle(fontSize: 10.5)),
              selected: luminaryPolicy == 'exclude_both_lights',
              visualDensity: AppDensity.compact,
              onSelected: (on) => onLuminaryPolicyChanged(
                on ? 'exclude_both_lights' : 'exclude_sun_only',
              ),
            ),
            FilterChip(
              key: const Key('obs_master_allow_modern_chip'),
              label: Text(_l.toolObsAllowModernOuters,
                  style: TextStyle(fontSize: 10.5)),
              selected: allowModernPlanets,
              visualDensity: AppDensity.compact,
              onSelected: onAllowModernPlanetsChanged,
            ),
          ],
        ),
        if (rep['allowModernPlanets'] == true) ...[
          const SizedBox(height: 4),
          Text(
            _l.toolObsModernOuterCoRulersEnabledUranusNeptunePluto,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 10.5,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: _l.toolObsMasterOfTheNativity,
              value: (rep['masterPlanet'] as String?) ??
                  almutenWin ??
                  (rep['oikodespotesWinner'] as String?) ??
                  '—',
              detail: (rep['masterBasis'] as String?) ??
                  (rep['headlineBadge'] as String?),
            ),
            AstroMetricTile(
              label: _l.toolObsPredominatorEpikratetor,
              value: (rep['predominatorName'] as String?) ?? '—',
              detail: rep['predominatorSign'] != null
                  ? '${rep['predominatorSign']} (WSH ${rep['predominatorHouse'] ?? ''})'
                  : null,
            ),
            AstroMetricTile(
              label: _l.toolObsOikodespotesBound,
              value:
                  '${rep['oikodespotesWinner'] ?? rep['oikodespotesDomicile'] ?? '—'} / ${rep['oikodespotesBound'] ?? '—'}',
              detail: (rep['oikodespotesBasis'] as String?),
            ),
            AstroMetricTile(
              label: _l.toolObsFirmicusIv19Dominus,
              value: (rep['firmicusDominus'] as String?) ?? '—',
            ),
            AstroMetricTile(
              label: _l.toolObsKuriosCaptain,
              value: (rep['kuriosWinner'] as String?) ?? '—',
            ),
            AstroMetricTile(
              label: _l.toolObsAlmutenFigurisWinner,
              value: almutenWin ?? '—',
              detail: rawLeader != null && rawLeader != almutenWin
                  ? 'Raw tally: $rawLeader ($rawLeader excluded) • Checksum ${rep['essentialChecksum'] ?? 101}'
                  : 'Essential checksum: ${rep['essentialChecksum'] ?? 101}',
            ),
          ],
        ),
        if (disqs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            _l.toolObsDisqualifications(disqs.length),
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (final d in disqs.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '• ${d['planet'] ?? ''} (${d['role'] ?? ''}): ${d['reason'] ?? ''}',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
              ),
            ),
        ],
      ],
    ),
  );
}

Widget _buildAntisciaPanel(Map<String, dynamic> rep) {
  final points = asMapList(rep['points']);
  final contacts = asMapList(rep['contacts']);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_antiscia'),
        title: _l.toolObsAntiscia180ContraAntiscia360,
        subtitle: rep['frameNote']?.toString() ??
            _l.toolObsSolsticeAxisMirrorsDeclinationalParallels,
        icon: PIcons.flip_rounded,
        child: points.isEmpty
            ? Text(
                _l.toolObsComputesAntisciaMirrorsContraAntisciaCloseOr,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : AstroScrollableDataTable(
                columns: [_l.toolObsBody, _l.toolObsLongitude, _l.toolObsAntiscion, _l.toolObsContraAntiscion],
                rows: points
                    .map((p) => [
                          '${p['bodyName'] ?? ''}',
                          '${((p['lonDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
                          '${p['antiscionSign'] ?? ''} ${((p['antiscionDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
                          '${p['contraAntiscionSign'] ?? ''} ${((p['contraAntiscionDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
                        ])
                    .toList(),
              ),
      ),
      if (contacts.isNotEmpty) ...[
        const SizedBox(height: 10),
        AstroSectionCard(
          title: 'Active Mirror Contacts (${contacts.length})',
          icon: PIcons.compare_arrows_rounded,
          child: AstroScrollableDataTable(
            columns: [_l.toolObsBodyA, _l.toolObsKind, _l.toolObsBodyB, _l.toolObsOrb],
            rows: contacts
                .map((c) => [
                      '${c['bodyA'] ?? ''}',
                      '${c['kind'] ?? ''}',
                      '${c['bodyB'] ?? ''}',
                      '${((c['orbDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
                    ])
                .toList(),
          ),
        ),
      ],
    ],
  );
}

Widget _buildZrBridgePanel(
  BuildContext context,
  ResolvedChartContext chartContext,
  Map<String, dynamic> root, {
  required int lotIndex,
  required ValueChanged<int> onLotChanged,
}) {
  final l1 = asMapList(root['l1']);
  const lots = ['Fortune', 'Spirit', 'Eros', 'Necessity', 'Courage', 'Victory', 'Nemesis'];
  return AstroSectionCard(
    key: const Key('obs_panel_zr_bridge'),
    title: _l.toolObsZodiacalReleasingHellenisticTimeLords,
    subtitle: switch (lots[lotIndex.clamp(0, lots.length - 1)]) {
      'Spirit' => _l.toolObsLotOfSpirit,
      'Eros' => _l.toolObsLotOfEros,
      'Necessity' => _l.toolObsLotOfNecessity,
      'Courage' => _l.toolObsLotOfCourage,
      'Victory' => _l.toolObsLotOfVictory,
      'Nemesis' => _l.toolObsLotOfNemesis,
      _ => _l.toolObsLotOfFortune,
    },
    icon: PIcons.timelapse_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton.tonalIcon(
          key: const Key('obs_open_full_zr_btn'),
          onPressed: () {
            final args = chartContext.toChartArgs();
            args['initialLotIndex'] = lotIndex;
            Navigator.pushNamed(context, '/zr_view', arguments: args);
          },
          icon: const Icon(PIcons.timelapse_rounded, size: 16),
          label: Text(l10nOf(context).obsOpenFullZrBtn),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: List.generate(lots.length, (i) {
            return ChoiceChip(
              key: Key('obs_zr_lot_$i'),
              label: Text(lots[i], style: const TextStyle(fontSize: 11)),
              selected: lotIndex == i,
              visualDensity: AppDensity.compact,
              onSelected: (_) => onLotChanged(i),
            );
          }),
        ),
        const SizedBox(height: 10),
        if (l1.isEmpty)
          Text(
            _l.toolObsOpensHellenisticL1L8ZodiacalReleasingWithLoo,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          )
        else
          AstroScrollableDataTable(
            columns: [_l.toolObsSign, _l.toolObsStart, _l.toolObsEnd, _l.toolObsLoosingOfBond],
            rows: l1
                .take(12)
                .map((p) => [
                      '${p['sign'] ?? ''}',
                      '${p['start'] ?? ''}'.split(' ').first,
                      '${p['end'] ?? ''}'.split(' ').first,
                      p['isLob'] == true ? 'LOBPeak' : '—',
                    ])
                .toList(),
          ),
      ],
    ),
  );
}

Widget _buildProfectionsFirdariaPanel(Map<String, dynamic> p) {
  final summary = (p['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
  final firdaria = asMapList(p['firdariaPeriods']);
  return AstroSectionCard(
    key: const Key('obs_panel_profections'),
    title: _l.toolObsAnnualProfectionsPersianFirdaria,
    icon: PIcons.rotate_right_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: _l.toolObsProfectedHouseSign,
              value: '${summary['profectedSign'] ?? p['profectedSign'] ?? '—'}',
              detail: 'House ${summary['profectedHouse'] ?? p['profectedHouse'] ?? '—'}',
            ),
            AstroMetricTile(
              label: _l.toolObsLordOfTheYear,
              value: '${summary['lordOfYear'] ?? p['lordOfYear'] ?? '—'}',
            ),
            AstroMetricTile(
              label: _l.toolObsActiveFirdariaMajor,
              value: '${summary['firdariaMajor'] ?? '—'}',
              detail: summary['firdariaSub'] != null
                  ? _l.toolObsSub('${summary['firdariaSub']}')
                  : null,
            ),
          ],
        ),
        if (firdaria.isNotEmpty) ...[
          const SizedBox(height: 12),
          AstroScrollableDataTable(
            columns: [_l.toolObsMajor, 'Sub', _l.toolObsStartAge, _l.toolObsEndAge],
            rows: firdaria
                .take(12)
                .map((f) => [
                      '${f['major'] ?? ''}',
                      '${f['sub'] ?? ''}',
                      '${f['startAge'] ?? ''}',
                      '${f['endAge'] ?? ''}',
                    ])
                .toList(),
          ),
        ],
      ],
    ),
  );
}

Widget _buildPrimaryDirectionsPanel(Map<String, dynamic> root) {
  final pd = (root['primaryDirections'] as Map?)?.cast<String, dynamic>() ??
      (root['report'] as Map?)?.cast<String, dynamic>() ??
      root;
  final dist = (root['distributions'] as Map?)?.cast<String, dynamic>() ?? const {};
  final hits = asMapList(pd['hits']);
  final steps = asMapList(dist['steps']);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_primary_directions'),
        title: _l.toolObsPrimaryDirectionsDistributionsThroughBounds,
        icon: PIcons.explore_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pd['polarRegime'] == true || dist['polarRegime'] == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AstroStatusPill(
                  label: pd['statusNote']?.toString() ?? 'Polar Circle Guard Active',
                  icon: PIcons.warning_amber_rounded,
                ),
              ),
            if (hits.isNotEmpty)
              AstroScrollableDataTable(
                columns: [_l.toolObsSignificator, _l.toolObsAspect, _l.toolObsPromissor, _l.toolObsArc, _l.toolObsAge],
                rows: hits
                    .take(15)
                    .map((h) => [
                          '${h['significator'] ?? ''}',
                          '${h['aspect'] ?? ''}',
                          '${h['promissor'] ?? ''}',
                          '${((h['arcDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
                          '${((h['ageYears'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}y',
                        ])
                    .toList(),
              )
            else
              Text(
                _l.toolObsObliqueAscensionDescensionPrimaryDirectionsP,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            if (steps.isNotEmpty) ...[
              const SizedBox(height: 12),
              AstroScrollableDataTable(
                columns: [_l.toolObsBoundLord, _l.toolObsSign, _l.toolObsAges, _l.toolObsArc],
                rows: steps
                    .take(12)
                    .map((s) => [
                          '${s['boundLord'] ?? ''}',
                          '${s['sign'] ?? ''}',
                          '${((s['startAge'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}–${((s['endAge'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}',
                          '${s['lonRange'] ?? ''}',
                        ])
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

Widget _buildHarmonicsAndDialPanel(Map<String, dynamic> root) {
  final harmonics = asMapList((root['harmonics'] as Map?)?['harmonics']);
  final lsBodies = asMapList((root['localSpace'] as Map?)?['bodies']);
  final dial90 = asMapList(root['dial90']);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_tropical_charts'),
        title: _l.toolObsAddeyHarmonicsLocalSpaceAzimuths90Dial,
        icon: PIcons.donut_large_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (harmonics.isNotEmpty) ...[
              AstroScrollableDataTable(
                columns: [_l.toolObsHarmonic, _l.toolObsStrengthSN],
                highlightColumn: 1,
                rows: harmonics
                    .map((h) => [
                          'H${h['harmonic'] ?? ''}',
                          (((h['strength'] as num?)?.toDouble() ?? 0).toStringAsFixed(3)),
                        ])
                    .toList(),
              ),
              const SizedBox(height: 12),
            ],
            if (lsBodies.isNotEmpty) ...[
              AstroScrollableDataTable(
                columns: [_l.toolObsBody, _l.toolObsAzimuth, _l.toolObsAltitude, _l.toolObsCardinalBearing],
                rows: lsBodies
                    .map((b) => [
                          '${b['name'] ?? ''}',
                          '${((b['azimuthDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}°',
                          '${((b['altitudeDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}°',
                          '${b['bearing'] ?? ''}',
                        ])
                    .toList(),
              ),
              const SizedBox(height: 12),
            ],
            if (dial90.isNotEmpty)
              AstroScrollableDataTable(
                columns: [_l.toolObsEntry, _l.toolObs90Dial, _l.toolObsModulusAxis],
                rows: dial90
                    .take(16)
                    .map((d) => [
                          '${d['label'] ?? d['body'] ?? ''}',
                          '${((d['dialDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
                          '${d['axis'] ?? d['modality'] ?? ''}',
                        ])
                    .toList(),
              )
            else if (harmonics.isEmpty && lsBodies.isEmpty)
              Text(
                _l.toolObsComputesH1H12HarmonicResonanceTopocentricHor,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
          ],
        ),
      ),
    ],
  );
}

List<List<String>> _chartBodyRows(Map<String, dynamic>? chart) {
  if (chart == null) return const [];
  final planets = asMapList(chart['planets']);
  return planets
      .where((p) => (p['name'] as String?)?.isNotEmpty ?? false)
      .map((p) => [
            localizeAstroName(_l, '${p['name'] ?? ''}'),
            '${((p['lon'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}°',
            localizeAstroName(_l, '${p['signName'] ?? ''}'),
            '${p['house'] ?? ''}',
            (p['isRetrograde'] == true) ? 'R' : '',
            '${p['dignity'] ?? ''}',
          ])
      .toList();
}

Widget _buildProgressionsReturnsPanel(Map<String, dynamic> root) {
  final prog = (root['progression'] as Map?)?.cast<String, dynamic>();
  final tertiary = (root['tertiary'] as Map?)?.cast<String, dynamic>();
  final minor = (root['minor'] as Map?)?.cast<String, dynamic>();
  final arc = (root['solarArc'] as Map?)?.cast<String, dynamic>();
  final sunReturn = (root['sunReturn'] as Map?)?.cast<String, dynamic>();
  final moonReturn = (root['moonReturn'] as Map?)?.cast<String, dynamic>();

  Widget chartCard({
    required Key key,
    required String title,
    required String subtitle,
    required Map<String, dynamic>? chart,
  }) {
    final rows = _chartBodyRows(chart);
    return AstroSectionCard(
      key: key,
      title: title,
      subtitle: subtitle,
      icon: PIcons.timeline_rounded,
      child: chart == null
          ? Text(
              _l.toolObsUnavailableForThisChartMoment,
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    AstroMetricTile(
                      label: _l.toolObsEpochUtc,
                      value: '${chart['utcDatetime'] ?? ''}',
                      detail: chart['zodiacMode']?.toString(),
                    ),
                    AstroMetricTile(
                      label: 'ASC / MC',
                      value:
                          '${((chart['asc'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}° / ${((chart['mc'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)}°',
                      detail: _l.toolObsHouses('${chart['hsys'] ?? ''}'),
                    ),
                  ],
                ),
                if (rows.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AstroScrollableDataTable(
                    columns: [_l.toolObsBody, _l.toolObsLongitude, _l.toolObsSign, _l.toolObsHouse, 'R', _l.toolObsDignity],
                    rows: rows,
                  ),
                ],
              ],
            ),
    );
  }

  Widget returnCard({
    required Key key,
    required String title,
    required Map<String, dynamic>? report,
  }) {
    if (report == null) {
      return AstroSectionCard(
        key: key,
        title: title,
        icon: PIcons.event_available_rounded,
        child: Text(
          _l.toolObsNoReturnFoundInTheSearchWindow,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
      );
    }
    final chart = (report['chart'] as Map?)?.cast<String, dynamic>();
    return AstroSectionCard(
      key: key,
      title: title,
      subtitle: _l.toolObsExplicitReturnInstantNotApproximate,
      icon: PIcons.event_available_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              AstroMetricTile(
                label: _l.toolObsReturnUtc,
                value: '${report['returnUtc'] ?? ''}',
                detail: 'JD ${((report['returnJdUt'] as num?)?.toDouble() ?? 0).toStringAsFixed(4)}',
              ),
              AstroMetricTile(
                label: _l.toolObsNatalTarget,
                value:
                    '${((report['targetLonDeg'] as num?)?.toDouble() ?? 0).toStringAsFixed(3)}°',
                detail: '${report['bodyName'] ?? 'Sun'}',
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (chart != null)
            AstroScrollableDataTable(
              columns: [_l.toolObsBody, _l.toolObsLongitude, _l.toolObsSign, _l.toolObsHouse, 'R', _l.toolObsDignity],
              rows: _chartBodyRows(chart),
            ),
        ],
      ),
    );
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      chartCard(
        key: const Key('obs_panel_secondary_progression'),
        title: _l.toolObsSecondaryProgressionDayForAYear,
        subtitle: _l.toolObsOneEphemerisDayAfterBirthMapsToOneYearOfLife,
        chart: prog,
      ),
      const SizedBox(height: 10),
      chartCard(
        key: const Key('obs_panel_tertiary_progression'),
        title: _l.toolObsTertiaryProgressionDayForAMonth,
        subtitle: _l.toolObsOneEphemerisDayAfterBirthMapsToOneSiderealMo,
        chart: tertiary,
      ),
      const SizedBox(height: 10),
      chartCard(
        key: const Key('obs_panel_minor_progression'),
        title: _l.toolObsMinorProgressionMonthForAYear,
        subtitle: _l.toolObsOneSiderealMonthAfterBirthMapsToOneYearOfLif,
        chart: minor,
      ),
      const SizedBox(height: 10),
      chartCard(
        key: const Key('obs_panel_solar_arc'),
        title: _l.toolObsSolarArcDirections,
        subtitle: _l.toolObsArcOfTheProgressedSunAppliedToEveryBody,
        chart: arc,
      ),
      const SizedBox(height: 10),
      returnCard(
        key: const Key('obs_panel_solar_return'),
        title: _l.toolObsSolarReturn,
        report: sunReturn,
      ),
      const SizedBox(height: 10),
      returnCard(
        key: const Key('obs_panel_lunar_return'),
        title: _l.toolObsLunarReturn,
        report: moonReturn,
      ),
    ],
  );
}

Widget _buildElectionalLabPanel(BuildContext context, Map<String, dynamic> root, ResolvedChartContext chartContext) {
  final elections = (root['elections'] as Map?)?.cast<String, dynamic>();
  final hours = (root['hours'] as Map?)?.cast<String, dynamic>();
  final mundane = (root['mundane'] as Map?)?.cast<String, dynamic>();
  final decumbiture = (root['decumbiture'] as Map?)?.cast<String, dynamic>();
  final alerts = asMapList(root['alerts']);

  final candidates = asMapList(elections?['candidates']);
  final disclaimer = (elections?['disclaimer'] as String?) ?? '';
  final hourRows = asMapList(hours?['hours']);
  final ingresses = asMapList(mundane?['ingresses']);
  final conjunctions = asMapList(mundane?['grandConjunctions']);

  Future<void> saveAlert(int leadMinutes) async {
    if (candidates.isEmpty) return;
    final c = candidates.first;
    final jd = (c['jdUt'] as num?)?.toDouble();
    if (jd == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final label = leadMinutes >= 1440
        ? '${leadMinutes ~/ 1440}d'
        : '${leadMinutes ~/ 60}h';
    await ParabolaBridge().setElectionAlert({
      'id': 'election-${jd.round()}-$leadMinutes',
      'title': _l.toolObsBestElection('${elections?['category'] ?? 'general'}'),
      'category': '${elections?['category'] ?? 'general'}',
      'targetJdUt': jd,
      'targetUtc': '${c['utc'] ?? ''}',
      'leadMinutes': leadMinutes,
      'createdUtc': DateTime.now().toUtc().toIso8601String(),
      'note': _l.toolObsAlertNote(label),
      'delivered': false,
      'dismissed': false,
      'score': (c['score'] as num?)?.toDouble(),
    });
    messenger?.showSnackBar(
      SnackBar(content: Text(_l.toolObsAlertSaved(label))),
    );
  }

  Future<void> addToCalendar() async {
    final category = '${elections?['category'] ?? 'general'}';
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(_l.calElectionPick,
                  style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w700)),
            ),
            for (final (i, c) in candidates.indexed)
              ListTile(
                key: ValueKey('election_calendar_pick_$i'),
                title: Text('${c['utc'] ?? ''}', style: TextStyle(color: AppTheme.text)),
                subtitle: Text(
                  _l.calElectionScore(((c['score'] as num?)?.toDouble() ?? 0).toStringAsFixed(1), '${c['grade'] ?? ''}'),
                  style: TextStyle(color: AppTheme.textMuted),
                ),
                trailing: Icon(PIcons.event_available_rounded, color: AppTheme.primary),
                onTap: () => Navigator.of(ctx).pop(c),
              ),
          ],
        ),
      ),
    );
    final jd = (picked?['jdUt'] as num?)?.toDouble();
    if (picked == null || jd == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final lat = chartContext.hasLocation ? chartContext.lat : null;
    final lon = chartContext.hasLocation ? chartContext.lon : null;
    final png = await renderChartPicture(
      inner: momentQuery(jd, lat: lat, lon: lon, hsys: chartContext.hsys),
    );
    final score = ((picked['score'] as num?)?.toDouble() ?? 0).toStringAsFixed(1);
    final ok = await CalendarEventService.add(CalendarEventRequest(
      title: _l.calElectionEventTitle(category),
      startUtc: utcFromJd(jd),
      description: [
        _l.calElectionScore(score, '${picked['grade'] ?? ''}'),
        _l.calElectionDetails(
          localizeAstroName(_l, '${picked['planetaryDayRuler'] ?? '—'}'),
          localizeAstroName(_l, '${picked['planetaryHourRuler'] ?? '—'}'),
          localizeAstroName(_l, '${picked['moonSign'] ?? '—'}'),
          '${picked['moonPhase'] ?? ''}',
        ),
        if (disclaimer.isNotEmpty) disclaimer,
      ].join('\n'),
      location: chartContext.locationName,
      deepLink: chartMomentLink(chartContext.caseId, chartContext.chartId, jd),
      chartPng: png,
    ));
    messenger?.showSnackBar(SnackBar(content: Text(ok ? _l.calOpened : _l.calNotOpened)));
  }

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_electional_search'),
        title: _l.toolObsElectionalSearchFitnessRankedWindows,
        subtitle:
            _l.toolObsChartsScanned('${elections?['scannedCharts'] ?? 0}', candidates.length),
        icon: PIcons.event_available_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (disclaimer.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SelectableText(
                  disclaimer,
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            if (elections?['thresholdRelaxed'] == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AstroStatusPill(
                  label:
                      _l.toolObsNoWindowClearedThe55100ThresholdShowingBestA,
                  icon: PIcons.warning_amber_rounded,
                ),
              ),
            if (candidates.isEmpty)
              Text(
                _l.toolObsNoCandidateScoredAboveTheThresholdWidenTheDa,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            else
              AstroScrollableDataTable(
                columns: [
                  'UTC',
                  _l.toolObsScore,
                  _l.toolObsGrade,
                  _l.toolObsDayRuler,
                  _l.toolObsHourRuler,
                  _l.toolObsMoon,
                  _l.toolObsPhase,
                ],
                highlightColumn: 1,
                rows: candidates
                    .map((c) => [
                          '${c['utc'] ?? ''}',
                          ((c['score'] as num?)?.toDouble() ?? 0)
                              .toStringAsFixed(1),
                          '${c['grade'] ?? ''}',
                          '${c['planetaryDayRuler'] ?? ''}',
                          '${c['planetaryHourRuler'] ?? ''}',
                          '${c['moonSign'] ?? ''}',
                          '${c['moonPhase'] ?? ''}',
                        ])
                    .toList(),
              ),
            if (candidates.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('election_add_alert_btn'),
                    onPressed: () => saveAlert(120),
                    icon: const Icon(PIcons.notifications_active_rounded, size: 16),
                    label: Text(_l.toolObsAlert2hBeforeBest),
                  ),
                  OutlinedButton.icon(
                    key: const Key('election_add_alert_1h_btn'),
                    onPressed: () => saveAlert(60),
                    icon: const Icon(PIcons.notifications_none_rounded, size: 16),
                    label: Text(_l.toolObsAlert1hBefore),
                  ),
                  OutlinedButton.icon(
                    key: const Key('election_add_alert_1d_btn'),
                    onPressed: () => saveAlert(1440),
                    icon: const Icon(PIcons.notifications_none_rounded, size: 16),
                    label: Text(_l.toolObsAlert1DayBefore),
                  ),
                  OutlinedButton.icon(
                    key: const Key('election_add_calendar_btn'),
                    onPressed: addToCalendar,
                    icon: const Icon(PIcons.event_available_rounded, size: 16),
                    label: Text(_l.calAddToCalendar),
                  ),
                ],
              ),
            ],
            if (((elections?['notes'] as List?) ?? const []).isNotEmpty) ...[
              const SizedBox(height: 8),
              ...((elections?['notes'] as List?) ?? const [])
                  .take(4)
                  .map((n) => Text(
                        '• $n',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                      )),
            ],
          ],
        ),
      ),
      const SizedBox(height: 10),
      AstroSectionCard(
        key: const Key('obs_panel_planetary_hours'),
        title: _l.toolObsUnequalPlanetaryHours,
        subtitle: hours?['polarRegime'] == true
            ? '${hours?['statusNote'] ?? _l.toolObsPolarRegime}'
            : _l.toolObsDayRulerSunrise(localizeAstroName(_l, '${hours?['dayRuler'] ?? '—'}')),
        icon: PIcons.access_time_rounded,
        child: hourRows.isEmpty
            ? Text(
                _l.toolObsPlanetaryHoursAreUndefinedAtThisLatitudeDate,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : AstroScrollableDataTable(
                columns: ['#', _l.toolObsDayNight, _l.toolObsRuler, _l.toolObsStartUtc, _l.toolObsEndUtc],
                rows: hourRows
                    .map((h) => [
                          '${((h['index'] as num?)?.toInt() ?? 0) + 1}',
                          h['isDay'] == true ? _l.toolObsDay : _l.toolObsNight,
                          '${h['ruler'] ?? ''}',
                          '${h['startUtc'] ?? ''}',
                          '${h['endUtc'] ?? ''}',
                        ])
                    .toList(),
              ),
      ),
      const SizedBox(height: 10),
      AstroSectionCard(
        key: const Key('obs_panel_mundane'),
        title: _l.toolObsMundaneCycles,
        subtitle:
            '${ingresses.length} Aries ingress(es) • ${conjunctions.length} grand conjunction(s)',
        icon: PIcons.public_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ingresses.isNotEmpty)
              AstroScrollableDataTable(
                columns: [_l.toolObsYear, _l.toolObsIngressUtc, _l.toolObsIngressSign],
                rows: ingresses
                    .take(10)
                    .map((i) => [
                          '${i['year'] ?? ''}',
                          '${i['utc'] ?? ''}',
                          '${i['signName'] ?? ''}',
                        ])
                    .toList(),
              ),
            if (conjunctions.isNotEmpty) ...[
              const SizedBox(height: 8),
              AstroScrollableDataTable(
                columns: [_l.toolObsCycle, 'UTC', _l.toolObsSign, _l.toolObsTrigonShift],
                rows: conjunctions
                    .take(10)
                    .map((c) => [
                          '${c['cycleNumber'] ?? ''}',
                          '${c['utc'] ?? ''}',
                          '${c['signName'] ?? ''}',
                          '${c['trigonShift'] ?? ''}',
                        ])
                    .toList(),
              ),
            ],
            if (ingresses.isEmpty && conjunctions.isEmpty)
              Text(
                _l.toolObsNoAriesIngressOrJupiterSaturnConjunctionInsi,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      AstroSectionCard(
        key: const Key('obs_panel_decumbiture'),
        title: _l.toolObsDecumbitureCrisisDays,
        subtitle: decumbiture == null
            ? _l.toolObsNoDecumbitureReportForThisMoment
            : _l.toolObsDecumbitureSubtitle('${decumbiture['severity'] ?? '—'}', localizeAstroName(_l, '${decumbiture['illnessHouseLord'] ?? '—'}'), localizeAstroName(_l, '${decumbiture['deathHouseLord'] ?? '—'}'), localizeAstroName(_l, '${decumbiture['twelfthHouseLord'] ?? '—'}')),
        icon: PIcons.hourglass_bottom_rounded,
        child: decumbiture == null
            ? Text(
                _l.toolObsCastAChartToReadTheIllnessSignificatorsAndTh,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (asMapList(decumbiture['crisisDays']).isNotEmpty)
                    AstroScrollableDataTable(
                      columns: [_l.toolObsDay, 'UTC', _l.toolObsPhase, _l.toolObsNote],
                      rows: asMapList(decumbiture['crisisDays'])
                          .map((c) => [
                                '${c['day'] ?? ''}',
                                '${c['utc'] ?? ''}',
                                '${c['moonPhase'] ?? ''}',
                                '${c['note'] ?? ''}',
                              ])
                          .toList(),
                    ),
                  ...((decumbiture['notes'] as List?) ?? const [])
                      .take(4)
                      .map((n) => Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '• $n',
                              style: TextStyle(
                                  color: AppTheme.textMuted, fontSize: 11.5),
                            ),
                          )),
                ],
              ),
      ),
      const SizedBox(height: 10),
      StatefulBuilder(builder: (context, setState) => AstroSectionCard(
        key: const Key('obs_panel_election_alerts'),
        title: _l.toolObsSavedElectionAlerts,
        subtitle: _l.toolObsAlertsSaved(alerts.length),
        icon: PIcons.notifications_none_rounded,
        child: alerts.isEmpty
            ? Text(
                _l.toolObsSaveACandidateAboveOrUseParabolaElectionsAle,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : Column(
                children: alerts
                    .map((a) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${a['title'] ?? ''}',
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${a['targetUtc'] ?? ''} • ${_l.toolObsLeadMinutes('${a['leadMinutes'] ?? 0}')} • ${a['category'] ?? ''}',
                            style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                          ),
                          trailing: IconButton(
                            tooltip: _l.toolObsDeleteAlert,
                            icon: const Icon(PIcons.delete_outline_rounded, size: 18),
                            onPressed: () async {
                              final id = a['id'] as String?;
                              if (id == null) return;
                              await ParabolaBridge().deleteElectionAlert(id);
                              if (!context.mounted) return;
                              setState(() => root['alerts'] = alerts..remove(a));
                              showUndoToast(context, _l.shellRemovedNamed('${a['title'] ?? ''}'), () async {
                                await ParabolaBridge().setElectionAlert(a);
                                if (context.mounted) setState(() => root['alerts'] = alerts..add(a));
                              });
                            },
                          ),
                        ))
                    .toList(),
              ),
      )),
    ],
  );
}

Widget _buildExtraTechniquesPanel(Map<String, dynamic> rep) {
  final decennials = asMapList(rep['decennials']);
  final current = decennials.where((d) => d['isCurrent'] == true).firstOrNull;
  final orb = asMapList(rep['lordOfOrb']);
  final orbNow = orb.where((y) => y['isCurrent'] == true).firstOrNull;
  final gauq = asMapList(rep['gauquelin']);
  String date(Object? jd) => jd is num ? formatJdUtc(jd.toDouble(), includeSeconds: false).split(' ').first : '';
  return AstroSectionCard(
    key: const Key('obs_panel_extra_time_lords'),
    title: _l.toolObsDecennialsLordOfTheOrbGauquelinSectors,
    subtitle: _l.toolObsDecennialsSubtitle,
    icon: PIcons.timelapse_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: _l.toolObsDecennialLordNow,
              value: '${current?['lord'] ?? '—'}',
              detail: current == null ? null : '${date(current['startJdUt'])} – ${date(current['endJdUt'])}',
            ),
            AstroMetricTile(
              label: _l.toolObsLordOfTheOrbThisYear,
              value: '${orbNow?['lord'] ?? '—'}',
              detail: rep['lordOfOrbBirthHour'] == null ? null : _l.toolObsBirthHour('${rep['lordOfOrbBirthHour']}'),
            ),
          ],
        ),
        if (current != null) ...[
          const SizedBox(height: 10),
          AstroScrollableDataTable(
            key: const Key('extra_decennial_subs'),
            columns: [_l.toolObsSubLordHyphen, _l.toolObsStart, _l.toolObsEnd],
            rows: asMapList(current['subs'])
                .map((s) => ['${s['lord']}', date(s['startJdUt']), date(s['endJdUt'])])
                .toList(),
          ),
        ],
        if (gauq.isNotEmpty) ...[
          const SizedBox(height: 10),
          AstroScrollableDataTable(
            key: const Key('extra_gauquelin'),
            columns: [_l.toolObsBody, _l.toolObsSector, _l.toolObsPlusZone],
            rows: gauq
                .map((g) => ['${g['body']}', '${g['sector']}', g['plusZone'] == true ? 'Yes' : ''])
                .toList(),
          ),
        ],
      ],
    ),
  );
}
