import 'package:flutter/material.dart';

import '../../ffi_bridge.dart' show ParabolaBridge, asMapList, kSignNames;
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../astro_primitives.dart';
import '../chart_context_selector_bar.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';

/// Modular Jyotish & Panchanga panels for `AdvancedAnalysisHubScreen`.
/// Covers Shadbala, Ashtakavarga, Classical Yogas, Special Lagnas/Upagrahas,
/// Kalachakra Dasha, Jaimini Sutras, Nakshatra & Ashtakoota, Daily Panchanga,
/// Electional Muhurta, and Varshaphala / KP 249.
Widget buildObservatoryJyotishPanel(
  BuildContext context, {
  required String featureId,
  required ResolvedChartContext chartContext,
  required Map<String, dynamic>? payload,
  required double activeMoonLonSid,
  required double partnerMoonLonSid,
  required ValueChanged<double> onPartnerMoonChanged,
  required String muhurtaActivity,
  required ValueChanged<String> onMuhurtaActivityChanged,
  required TextEditingController kpHoraryCtrl,
  required ValueChanged<int?> onCastKpHorary,
}) {
  final root = payload ?? const <String, dynamic>{};
  final rep = (root['report'] as Map?)?.cast<String, dynamic>() ?? root;

  switch (featureId) {
    case 'shadbala':
      return _buildShadbalaCard(rep);
    case 'ashtakavarga':
      return _buildAshtakavargaCard(rep);
    case 'yogas_explorer':
      return _buildYogasCard(rep);
    case 'overlay_special_lagnas':
      return _buildSpecialLagnasCard(rep);
    case 'dasha_explorer':
      return _buildKalachakraCard(context, chartContext, rep);
    case 'jaimini':
      return _buildJaiminiCard(rep);
    case 'nakshatra_explorer':
      return _buildNakshatraAshtakootaCard(
        context,
        rep: rep,
        ayanamsa: chartContext.siderealAyanamsa ?? 1,
        activeMoonLonSid: activeMoonLonSid,
        partnerMoonLonSid: partnerMoonLonSid,
        onPartnerMoonChanged: onPartnerMoonChanged,
      );
    case 'panchanga':
      return _buildPanchangaCard(rep);
    case 'muhurta':
      return _buildMuhurtaCard(
        root,
        activity: muhurtaActivity,
        onActivityChanged: onMuhurtaActivityChanged,
      );
    case 'varshaphala_kp':
      return _buildVarshaphalaKpCard(
        root,
        kpHoraryCtrl: kpHoraryCtrl,
        onCastKpHorary: onCastKpHorary,
      );
    default:
      return _buildPanchangaCard(rep);
  }
}

Widget _buildShadbalaCard(Map<String, dynamic> rep) {
  final grahas = asMapList(rep['grahas']);
  return AstroSectionCard(
    key: const Key('obs_panel_shadbala'),
    title: 'Six-Fold Shadbala Virupas',
    subtitle:
        'Strongest: ${rep['strongestGraha'] ?? '—'} • Weakest: ${rep['weakestGraha'] ?? '—'}',
    icon: PIcons.balance_rounded,
    child: grahas.isEmpty
        ? const Text(
            'Compute with the native Laminar One core for exact 6-fold planetary Virupas.',
            style: TextStyle(fontSize: 12),
          )
        : AstroScrollableDataTable(
            columns: const ['Graha', 'Sthana', 'Dig', 'Kala', 'Cheshta', 'Total'],
            highlightColumn: 5,
            rows: grahas
                .map((g) => [
                      '${g['graha'] ?? ''}',
                      ((g['sthanaBala'] as num?)?.toDouble() ?? 0)
                          .toStringAsFixed(1),
                      ((g['digBala'] as num?)?.toDouble() ?? 0)
                          .toStringAsFixed(1),
                      ((g['kalaBala'] as num?)?.toDouble() ?? 0)
                          .toStringAsFixed(1),
                      ((g['cheshtaBala'] as num?)?.toDouble() ?? 0)
                          .toStringAsFixed(1),
                      ((g['totalVirupas'] as num?)?.toDouble() ?? 0)
                          .toStringAsFixed(1),
                    ])
                .toList(),
          ),
  );
}

Widget _buildAshtakavargaCard(Map<String, dynamic> rep) {
  final sav = ((rep['savPoints'] as List?) ?? const [])
      .map((e) => (e as num?)?.toInt() ?? 0)
      .toList();
  final bavs = asMapList(rep['bav']);
  final chancha = (rep['sarvaChancha84Total'] as num?)?.toInt();

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_ashtakavarga'),
        title: 'Sarvashtakavarga (SAV) — 12 Rashi Bindus',
        subtitle:
            'SAV Total: ${rep['savTotal'] ?? 337}${chancha != null ? ' • Sarva Chancha (with Lagna): $chancha' : ''}',
        icon: PIcons.table_chart_rounded,
        child: sav.length < 12
            ? Text(
                'Ashtakavarga matrix evaluates 7 planets across 12 signs (337 Bindus).',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : AstroScrollableDataTable(
                columns: [
                  for (var i = 0; i < 12; i++) kSignNames[i].substring(0, 3),
                ],
                rows: [
                  [for (var i = 0; i < 12; i++) '${sav[i]}'],
                ],
              ),
      ),
      if (bavs.isNotEmpty) ...[
        const SizedBox(height: 10),
        AstroSectionCard(
          title: 'Bhinnashtakavarga & Shodhana Pinda',
          icon: PIcons.grid_on_rounded,
          child: AstroScrollableDataTable(
            columns: const ['Graha', 'Total', 'Rashi Pinda', 'Graha Pinda', 'Shodhya Pinda'],
            highlightColumn: 4,
            rows: bavs
                .map((b) => [
                      '${b['name'] ?? b['owner'] ?? ''}',
                      '${b['total'] ?? 0}',
                      '${b['rashiPinda'] ?? 0}',
                      '${b['grahaPinda'] ?? 0}',
                      '${b['shodhyaPinda'] ?? 0}',
                    ])
                .toList(),
          ),
        ),
      ],
    ],
  );
}

Widget _buildYogasCard(Map<String, dynamic> rep) {
  final all = asMapList(rep['yogas']);
  final active = all.where((y) => '${y['status'] ?? ''}'.toLowerCase() != 'absent').toList();
  final list = active.isNotEmpty ? active : all;
  return AstroSectionCard(
    key: const Key('obs_panel_yogas'),
    title: 'Classical Parashari & Nabhasa Yogas',
    subtitle: 'Active Yogas detected: ${rep['activeCount'] ?? active.length}',
    icon: PIcons.auto_awesome_rounded,
    child: list.isEmpty
        ? Text(
            'Evaluates Pancha-Mahapurusha, Rajayoga, Dhana, Kemadruma, Gajakesari & Nabhasa combinations natively.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          )
        : Column(
            children: list.take(16).map((y) {
              final parts = ((y['participants'] as List?) ?? const [])
                  .map((e) => e.toString())
                  .join(', ');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  tileColor: AppTheme.surfaceHighlight.withValues(alpha: 0.4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  title: Text(
                    '${y['name'] ?? 'Yoga'} (${y['category'] ?? ''})',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '${parts.isNotEmpty ? '$parts • ' : ''}${y['rationale'] ?? ''}',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
                  trailing: AstroStatusPill(
                    label: '${y['status'] ?? 'Active'}',
                    color: y['rajayogaPromoted'] == true
                        ? AppTheme.gold
                        : AppTheme.primary,
                  ),
                ),
              );
            }).toList(),
          ),
  );
}

Widget _buildSpecialLagnasCard(Map<String, dynamic> rep) {
  final lagnas = asMapList(rep['specialLagnas']);
  final upagrahas = asMapList(rep['upagrahas']);
  final padas = asMapList(rep['arudhaPadas']);
  return AstroSectionCard(
    key: const Key('obs_panel_special_lagnas'),
    title: 'Special Lagnas, Upagrahas & Arudha Padas',
    icon: PIcons.adjust_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (lagnas.isNotEmpty) ...[
          AstroScrollableDataTable(
            columns: const ['Point', 'Sign', 'Deg'],
            rows: lagnas
                .map((e) => [
                      '${e['name'] ?? ''}',
                      '${e['signName'] ?? ''}',
                      '${((e['degInSign'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}°',
                    ])
                .toList(),
          ),
          const SizedBox(height: 10),
        ],
        if (upagrahas.isNotEmpty) ...[
          AstroScrollableDataTable(
            columns: const ['Upagraha', 'Sign', 'Deg'],
            rows: upagrahas
                .map((e) => [
                      '${e['name'] ?? ''}',
                      '${e['signName'] ?? ''}',
                      '${((e['degInSign'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}°',
                    ])
                .toList(),
          ),
          const SizedBox(height: 10),
        ],
        if (padas.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: padas
                .map((p) => AstroStatusPill(
                      label: '${p['label'] ?? p['house'] ?? ''}: ${p['signName'] ?? ''}',
                      color: AppTheme.secondary,
                    ))
                .toList(),
          )
        else if (lagnas.isEmpty && upagrahas.isEmpty)
          Text(
            'Evaluates Hora, Ghati, Bhava, Varnada, Indu Lagna, Gulika/Mandi and A1..A12 natively.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
      ],
    ),
  );
}

Widget _buildKalachakraCard(
  BuildContext context,
  ResolvedChartContext chartContext,
  Map<String, dynamic> rep,
) {
  final periods = asMapList(rep['periods']);
  return AstroSectionCard(
    key: const Key('obs_panel_dasha'),
    title: 'Kalachakra & Vimshottari Dasha Explorer',
    subtitle: rep['nakshatraName'] != null
        ? '${rep['nakshatraName']} (Pada ${rep['pada'] ?? 1}) • ${rep['group'] ?? ''}'
        : 'Rashi-based Kalachakra & 5-level Vimshottari / Yogini',
    icon: PIcons.hourglass_bottom_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              key: const Key('obs_open_full_dasha_btn'),
              onPressed: () => Navigator.pushNamed(
                context,
                '/dasha_view',
                arguments: chartContext.toChartArgs(),
              ),
              icon: const Icon(PIcons.timeline_rounded, size: 16),
              label: Text(l10nOf(context).obsOpenFullDashaBtn),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            AstroMetricTile(
              label: 'Deha Sign',
              value: '${rep['dehaSign'] ?? '—'}',
            ),
            AstroMetricTile(
              label: 'Jeeva Sign',
              value: '${rep['jeevaSign'] ?? '—'}',
            ),
            AstroMetricTile(
              label: 'Paramayus',
              value: rep['paramayus'] != null ? '${rep['paramayus']} yrs' : '—',
            ),
          ],
        ),
        if (periods.isNotEmpty) ...[
          const SizedBox(height: 12),
          AstroScrollableDataTable(
            columns: const ['Rashi', 'Years', 'Gati', 'Start', 'End'],
            rows: periods
                .map((p) => [
                      '${p['signName'] ?? ''}',
                      '${p['years'] ?? ''}',
                      '${p['gatiLeap'] ?? 'Regular'}',
                      '${p['startUtc'] ?? ''}'.split(' ').first,
                      '${p['endUtc'] ?? ''}'.split(' ').first,
                    ])
                .toList(),
          ),
        ],
      ],
    ),
  );
}

Widget _buildJaiminiCard(Map<String, dynamic> rep) {
  final karakas = asMapList(rep['karakas']);
  final km = (rep['karakamsaSvamsa'] as Map?)?.cast<String, dynamic>();
  final arudha = (rep['arudhaReport'] as Map?)?.cast<String, dynamic>();
  final padas = asMapList(arudha?['padas']);
  final dashas = asMapList((rep['dashaResult'] as Map?)?['periods']);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_jaimini'),
        title: 'Jaimini Chara Karakas, Karakamsha & Chara Dasha',
        subtitle: km != null
            ? 'Karakamsha: ${km['karakamsaSignName'] ?? ''} • Svamsa: ${km['svamsaSignName'] ?? ''}'
            : 'Chara Karakas, Arudha Padas & Rashi Dashas',
        icon: PIcons.hub_rounded,
        child: karakas.isEmpty
            ? Text(
                'Computes 7/8 Chara Karakas (AK..DK), AL/UL Arudhas, and Chara Dasha spans natively.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AstroScrollableDataTable(
                    columns: const ['Role', 'Graha', 'Sign', 'Deg in Sign'],
                    rows: karakas
                        .map((k) => [
                              '${k['role'] ?? ''}',
                              '${k['graha'] ?? ''}',
                              '${k['signName'] ?? ''}',
                              '${((k['rawDegInSign'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}°',
                            ])
                        .toList(),
                  ),
                  if (padas.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: padas
                          .map((p) => AstroStatusPill(
                                label: '${p['name'] ?? p['house'] ?? ''}: ${p['signName'] ?? ''}',
                                color: AppTheme.gold,
                              ))
                          .toList(),
                    ),
                  ],
                  if (dashas.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    AstroScrollableDataTable(
                      columns: const ['Sign', 'Years', 'Start', 'End'],
                      rows: dashas
                          .take(12)
                          .map((d) => [
                                '${d['signName'] ?? ''}',
                                '${d['years'] ?? ''}',
                                '${d['startUtc'] ?? ''}'.split(' ').first,
                                '${d['endUtc'] ?? ''}'.split(' ').first,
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

Widget _buildNakshatraAshtakootaCard(
  BuildContext context, {
  required Map<String, dynamic> rep,
  required int ayanamsa,
  required double activeMoonLonSid,
  required double partnerMoonLonSid,
  required ValueChanged<double> onPartnerMoonChanged,
}) {
  final ashta = (rep['ashtakoota'] as Map?)?.cast<String, dynamic>() ??
      (rep['report'] as Map?)?.cast<String, dynamic>() ??
      rep;
  final kootas = asMapList(ashta['kootas']);
  final total = (ashta['totalPoints'] as num?)?.toDouble();
  final maxPts = (ashta['maxPoints'] as num?)?.toDouble() ?? 36.0;
  final natal = (rep['natal'] as Map?)?.cast<String, dynamic>() ?? const {};
  final gandanta = (natal['gandanta'] as Map?)?.cast<String, dynamic>();
  final vaultChoices = listVaultChartContexts(maxCases: 20);

  return AstroSectionCard(
    key: const Key('obs_panel_nakshatra'),
    title: 'Nakshatra Micro-Metrics & 36-Point Ashtakoota',
    subtitle:
        'Active Moon: ${activeMoonLonSid.toStringAsFixed(2)}° • Partner/Target Moon: ${partnerMoonLonSid.toStringAsFixed(2)}°',
    icon: PIcons.brightness_3_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AstroMetricTile(
              label: 'Active Sidereal Moon',
              value: '${activeMoonLonSid.toStringAsFixed(2)}°',
              detail: '${natal['name'] ?? ashta['moonANak'] ?? rep['nakshatraName'] ?? 'Nakshatra'}',
            ),
            if (gandanta != null &&
                (gandanta['inGandanta'] == true ||
                    gandanta['gandaMoola'] == true))
              AstroMetricTile(
                label: 'Gandanta',
                value: gandanta['inGandanta'] == true
                    ? '${(gandanta['distanceDeg'] as num?)?.toStringAsFixed(2) ?? '?'}°'
                    : 'Ganda Moola',
                detail: gandanta['inGandanta'] == true
                    ? '${gandanta['rashiJunction']} • '
                        '${gandanta['side'] == 'water' ? 'water side' : 'fire side'}'
                        '${gandanta['abhuktaMula'] == true ? ' • Abhukta Mula' : ''}'
                    : '${natal['name'] ?? 'Nakshatra'} (outside junction orb)',
              ),
            if (total != null)
              AstroMetricTile(
                label: 'Ashtakoota Score',
                value: '${total.toStringAsFixed(1)} / ${maxPts.toInt()}',
                detail: ashta['nadiDosha'] == true
                    ? (ashta['nadiCancelled'] == true
                        ? 'Nadi Dosha (Cancelled)'
                        : 'Nadi Dosha Present')
                    : 'No Nadi Dosha',
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              'Partner Moon (°): ${partnerMoonLonSid.toStringAsFixed(1)}°',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
            ),
            Expanded(
              child: Slider.adaptive(
                key: const Key('obs_partner_moon_slider'),
                min: 0.0,
                max: 359.9,
                value: partnerMoonLonSid.clamp(0.0, 359.9),
                onChanged: onPartnerMoonChanged,
              ),
            ),
            if (vaultChoices.isNotEmpty)
              PopupMenuButton<ResolvedChartContext>(
                tooltip: 'Compare with Vault Chart Moon',
                icon: Icon(PIcons.folder_open_rounded,
                    size: 18, color: AppTheme.primary),
                itemBuilder: (_) => [
                  for (final v in vaultChoices)
                    PopupMenuItem<ResolvedChartContext>(
                      value: v,
                      child: Text(v.displayTitle,
                          overflow: TextOverflow.ellipsis),
                    ),
                ],
                onSelected: (v) {
                  // The chart's sidereal Moon, from the core.
                  final planets = asMapList(ParabolaBridge().getChartAnalysis(
                    jdUt: v.jdUt,
                    lat: v.lat,
                    lon: v.lon,
                    hsys: v.hsys,
                    siderealAyanamsa: ayanamsa,
                    bodyIds: const [1],
                  )?['planets']);
                  final moon = planets.where((p) => p['id'] == 1).firstOrNull;
                  final lon = (moon?['lon'] as num?)?.toDouble();
                  if (lon != null) onPartnerMoonChanged(lon);
                },
              ),
          ],
        ),
        if (kootas.isNotEmpty) ...[
          const SizedBox(height: 8),
          AstroScrollableDataTable(
            columns: const ['Koota', 'Points', 'Max', 'Note'],
            rows: kootas
                .map((k) => [
                      '${k['name'] ?? ''}',
                      '${k['points'] ?? k['score'] ?? 0}',
                      '${k['maxPoints'] ?? k['max'] ?? ''}',
                      '${k['note'] ?? k['summary'] ?? ''}',
                    ])
                .toList(),
          ),
        ],
      ],
    ),
  );
}

Widget _buildPanchangaCard(Map<String, dynamic> rep) {
  return AstroSectionCard(
    key: const Key('obs_panel_panchanga'),
    title: 'Daily Panchanga & Limbs',
    subtitle: 'Traditional 5-Limb Sidereal Ephemeris',
    icon: PIcons.wb_sunny_outlined,
    child: Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        AstroMetricTile(
          label: 'Tithi / Paksha',
          value: (rep['tithiName'] as String?) ?? 'Shukla Pratipada',
          detail: rep['paksha']?.toString() ?? 'Solar-Lunar Arc',
        ),
        AstroMetricTile(
          label: 'Nakshatra',
          value: (rep['nakshatraName'] as String?) ?? 'Ashwini',
          detail: 'Pada ${rep['nakshatraPada'] ?? 1}',
        ),
        AstroMetricTile(
          label: 'Vara / Ruler',
          value: (rep['varaName'] as String?) ?? '—',
          detail: rep['varaRuler']?.toString(),
        ),
        AstroMetricTile(
          label: 'Yoga / Karana',
          value: (rep['yogaName'] as String?) ?? '—',
          detail: rep['karanaName']?.toString(),
        ),
      ],
    ),
  );
}

Widget _buildMuhurtaCard(
  Map<String, dynamic> root, {
  required String activity,
  required ValueChanged<String> onActivityChanged,
}) {
  final cands = asMapList(root['candidates']);
  return AstroSectionCard(
    key: const Key('obs_panel_muhurta'),
    title: 'Electional Muhurta Scanner (7-Day Window)',
    icon: PIcons.event_available_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          children: ['general_auspicious', 'travel', 'marriage', 'business']
              .map((act) => ChoiceChip(
                    key: Key('obs_muhurta_act_$act'),
                    label: Text(act, style: const TextStyle(fontSize: 11)),
                    selected: activity == act,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onActivityChanged(act),
                  ))
              .toList(),
        ),
        const SizedBox(height: 10),
        if (cands.isNotEmpty)
          AstroScrollableDataTable(
            columns: const ['UTC Start', 'Score', 'Tithi', 'Nakshatra'],
            rows: cands
                .take(12)
                .map((c) => [
                      '${c['startUtc'] ?? ''}',
                      (((c['score'] as num?)?.toDouble() ?? 0).toStringAsFixed(1)),
                      '${c['tithiName'] ?? ''}',
                      '${c['nakshatraName'] ?? ''}',
                    ])
                .toList(),
          )
        else
          Text(
            'Evaluates Panchanga limbs, Abhijit/Rahu Kalam & Tarabala cleanly.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
      ],
    ),
  );
}

Widget _buildVarshaphalaKpCard(
  Map<String, dynamic> root, {
  required TextEditingController kpHoraryCtrl,
  required ValueChanged<int?> onCastKpHorary,
}) {
  final kp = (root['kp'] as Map?)?.cast<String, dynamic>() ?? const {};
  final taj = (root['tajika'] as Map?)?.cast<String, dynamic>() ?? const {};
  final cusps = asMapList(kp['cusps']);
  final pv = asMapList(taj['panchavargiya']);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_varshaphala_kp'),
        title: 'KP 249 Sub-Lords & Tajika Varshaphala',
        icon: PIcons.track_changes_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('obs_kp_horary_field'),
                    controller: kpHoraryCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'KP Prashna Seed (1–249)',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  key: const Key('obs_kp_cast_btn'),
                  onPressed: () =>
                      onCastKpHorary(int.tryParse(kpHoraryCtrl.text.trim())),
                  child: const Text('Cast'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (taj['varshesha'] != null)
                  AstroMetricTile(
                    label: 'Varsheshwara',
                    value: '${taj['varshesha']}',
                    detail: 'Muntha: ${taj['munthaSignName'] ?? ''}',
                  ),
                if (taj['returnUtc'] != null)
                  AstroMetricTile(
                    label: 'Solar Return (Tajika)',
                    value: '${taj['returnUtc']}'.split(' ').first,
                  ),
              ],
            ),
            if (cusps.isNotEmpty) ...[
              const SizedBox(height: 10),
              AstroScrollableDataTable(
                columns: const ['Cusp', 'Sign', 'Star Lord', 'Sub Lord', 'Sub-Sub'],
                rows: cusps
                    .map((c) => [
                          '${c['label'] ?? ''}',
                          '${c['signName'] ?? ''}',
                          '${c['starLord'] ?? ''}',
                          '${c['subLord'] ?? ''}',
                          '${c['subSubLord'] ?? ''}',
                        ])
                    .toList(),
              ),
            ],
            if (pv.isNotEmpty) ...[
              const SizedBox(height: 10),
              AstroScrollableDataTable(
                columns: const ['Graha', 'Total Bala', 'Strength'],
                rows: pv
                    .map((p) => [
                          '${p['graha'] ?? ''}',
                          (((p['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)),
                          '${p['grade'] ?? ''}',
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
