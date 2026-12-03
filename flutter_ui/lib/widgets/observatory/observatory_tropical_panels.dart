import 'package:flutter/material.dart';

import '../../ffi_bridge.dart' show asMapList;
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../astro_primitives.dart';
import '../chart_context_selector_bar.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';

/// Modular Tropical, Hellenistic, Medieval & Uranian panels for
/// `AdvancedAnalysisHubScreen`.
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
      return _buildProfectionsFirdariaPanel(root);
    case 'primary_directions':
      return _buildPrimaryDirectionsPanel(root);
    case 'tropical_charts':
      return _buildHarmonicsAndDialPanel(root);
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
    title: 'Unified Epoch Brief',
    subtitle: 'Sidereal Panchanga + Cross-System Anchors',
    icon: PIcons.auto_awesome_mosaic_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: 'Tithi / Phase',
              value: (p['tithiName'] as String?) ?? 'Shukla Pratipada',
              detail: p['paksha']?.toString() ?? 'Sunrise Limb',
            ),
            AstroMetricTile(
              label: 'Janma / Active Nakshatra',
              value: (p['nakshatraName'] as String?) ?? 'Ashwini',
              detail: 'Pada ${p['nakshatraPada'] ?? 1}',
            ),
            AstroMetricTile(
              label: 'Vara / Hora Lord',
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
              label: const Text('Main Graphical Chart', style: TextStyle(fontSize: 11)),
              onPressed: () => Navigator.pushNamed(
                context,
                '/chart_view',
                arguments: chartContext.toChartArgs(),
              ),
            ),
            ActionChip(
              avatar: const Icon(PIcons.timeline_rounded, size: 15),
              label: const Text('Dasha Timeline', style: TextStyle(fontSize: 11)),
              onPressed: () => Navigator.pushNamed(
                context,
                '/dasha_view',
                arguments: chartContext.toChartArgs(),
              ),
            ),
            ActionChip(
              avatar: const Icon(PIcons.timelapse_rounded, size: 15),
              label: const Text('Zodiacal Releasing', style: TextStyle(fontSize: 11)),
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
    title: 'Live Chart Wheel & Vedic Square Overlays',
    subtitle: 'Persisted cleanly inside Default Chart Settings',
    icon: PIcons.layers_rounded,
    child: Column(
      children: [
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_antiscia'),
          dense: true,
          title: const Text('Antiscia Mirror Chords (180° − λ)',
              style: TextStyle(fontSize: 12.5)),
          value: ov.antisciaMirrors,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(antisciaMirrors: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_contra_antiscia'),
          dense: true,
          title: const Text('Contra-Antiscia Reflections (360° − λ)',
              style: TextStyle(fontSize: 12.5)),
          value: ov.contraAntisciaMirrors,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(contraAntisciaMirrors: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_bounds'),
          dense: true,
          title: const Text('Egyptian Bounds / Terms Tick Ring',
              style: TextStyle(fontSize: 12.5)),
          value: ov.boundsTermsRing,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(boundsTermsRing: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_special_lagnas'),
          dense: true,
          title: const Text('Special Lagnas & Upagraha Markers',
              style: TextStyle(fontSize: 12.5)),
          value: ov.specialLagnas,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(specialLagnas: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_arudha'),
          dense: true,
          title: const Text('Jaimini Arudha Padas (AL / UL)',
              style: TextStyle(fontSize: 12.5)),
          value: ov.arudhaPadas,
          onChanged: (v) =>
              ctrl.updateChartOverlays(ov.copyWith(arudhaPadas: v)),
        ),
        SwitchListTile.adaptive(
          key: const Key('overlay_toggle_almuten'),
          dense: true,
          title: const Text('Master / Almuten Highlight Ring',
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
    title: 'Essential Dignities, Bounds & Sect',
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
            columns: const ['Planet', 'Sign', 'House', 'Score', 'Peregrine'],
            rows: profiles
                .map((p) => [
                      '${p['planet'] ?? ''}',
                      '${p['signName'] ?? ''}',
                      'H${p['house'] ?? ''}',
                      '${p['score'] ?? 0}',
                      (p['peregrine'] == true ? 'Yes' : 'No'),
                    ])
                .toList(),
          )
        else
          AstroMetricTile(label: 'Bounds Convention', value: boundsProfile),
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
    title: 'Master of the Nativity (Oikodespotes / Almuten Figuris / Kurios)',
    subtitle: modernActive
        ? 'Modern outer co-rulers opted in (Uranus/Neptune/Pluto) — Sun is never Master'
        : 'Classical steward selection — Sun is never Master of the Nativity',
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
            children: const [
              ('porphyry_antiochus', 'Porphyry / Antiochus'),
              ('valens_bound', 'Valens Bound'),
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
              label: const Text('Strict 5-Planet Rule (Exclude Sun & Moon)',
                  style: TextStyle(fontSize: 10.5)),
              selected: luminaryPolicy == 'exclude_both_lights',
              visualDensity: AppDensity.compact,
              onSelected: (on) => onLuminaryPolicyChanged(
                on ? 'exclude_both_lights' : 'exclude_sun_only',
              ),
            ),
            FilterChip(
              key: const Key('obs_master_allow_modern_chip'),
              label: const Text('Allow Modern Outers (♅ ♆ ♇)',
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
            'Modern outer co-rulers enabled (Uranus/Neptune/Pluto)',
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
              label: 'Master of the Nativity',
              value: (rep['masterPlanet'] as String?) ??
                  almutenWin ??
                  (rep['oikodespotesWinner'] as String?) ??
                  '—',
              detail: (rep['masterBasis'] as String?) ??
                  (rep['headlineBadge'] as String?),
            ),
            AstroMetricTile(
              label: 'Predominator (Epikratetor)',
              value: (rep['predominatorName'] as String?) ?? '—',
              detail: rep['predominatorSign'] != null
                  ? '${rep['predominatorSign']} (WSH ${rep['predominatorHouse'] ?? ''})'
                  : null,
            ),
            AstroMetricTile(
              label: 'Oikodespotes / Bound',
              value:
                  '${rep['oikodespotesWinner'] ?? rep['oikodespotesDomicile'] ?? '—'} / ${rep['oikodespotesBound'] ?? '—'}',
              detail: (rep['oikodespotesBasis'] as String?),
            ),
            AstroMetricTile(
              label: 'Firmicus IV.19 Dominus',
              value: (rep['firmicusDominus'] as String?) ?? '—',
            ),
            AstroMetricTile(
              label: 'Kurios (Captain)',
              value: (rep['kuriosWinner'] as String?) ?? '—',
            ),
            AstroMetricTile(
              label: 'Almuten Figuris Winner',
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
            'Disqualifications & Transfers (${disqs.length})',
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
        title: 'Antiscia (180° − λ) & Contra-Antiscia (360° − λ)',
        subtitle: rep['frameNote']?.toString() ??
            'Solstice axis mirrors & declinational parallels',
        icon: PIcons.flip_rounded,
        child: points.isEmpty
            ? Text(
                'Computes Antiscia mirrors, Contra-Antiscia & close orb contacts natively.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : AstroScrollableDataTable(
                columns: const ['Body', 'Longitude', 'Antiscion', 'Contra-Antiscion'],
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
            columns: const ['Body A', 'Kind', 'Body B', 'Orb'],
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
    title: 'Zodiacal Releasing (Hellenistic Time-Lords)',
    subtitle: 'Lot of ${lots[lotIndex.clamp(0, lots.length - 1)]}',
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
            'Opens Hellenistic L1–L8 Zodiacal Releasing with Loosing of the Bond detection.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          )
        else
          AstroScrollableDataTable(
            columns: const ['Sign', 'Start', 'End', 'Loosing of Bond'],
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
    title: 'Annual Profections & Persian Firdaria',
    icon: PIcons.rotate_right_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: 'Profected House / Sign',
              value: '${summary['profectedSign'] ?? p['profectedSign'] ?? '—'}',
              detail: 'House ${summary['profectedHouse'] ?? p['profectedHouse'] ?? '—'}',
            ),
            AstroMetricTile(
              label: 'Lord of the Year',
              value: '${summary['lordOfYear'] ?? p['lordOfYear'] ?? '—'}',
            ),
            AstroMetricTile(
              label: 'Active Firdaria Major',
              value: '${summary['firdariaMajor'] ?? '—'}',
              detail: summary['firdariaSub'] != null
                  ? 'Sub: ${summary['firdariaSub']}'
                  : null,
            ),
          ],
        ),
        if (firdaria.isNotEmpty) ...[
          const SizedBox(height: 12),
          AstroScrollableDataTable(
            columns: const ['Major', 'Sub', 'Start Age', 'End Age'],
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
        title: 'Primary Directions & Distributions Through Bounds',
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
                columns: const ['Significator', 'Aspect', 'Promissor', 'Arc', 'Age'],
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
                'Oblique ascension / descension Primary Directions (Ptolemy, Naibod, Placidus).',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            if (steps.isNotEmpty) ...[
              const SizedBox(height: 12),
              AstroScrollableDataTable(
                columns: const ['Bound Lord', 'Sign', 'Ages', 'Arc'],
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
        title: 'Addey Harmonics, Local Space Azimuths & 90° Dial',
        icon: PIcons.donut_large_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (harmonics.isNotEmpty) ...[
              AstroScrollableDataTable(
                columns: const ['Harmonic', 'Strength S(n)'],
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
                columns: const ['Body', 'Azimuth', 'Altitude', 'Cardinal Bearing'],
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
                columns: const ['Entry', '90° Dial', 'Modulus / Axis'],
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
                'Computes H1–H12 harmonic resonance, topocentric horizon azimuths & Uranian 90° dial midpoints natively.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
          ],
        ),
      ),
    ],
  );
}
