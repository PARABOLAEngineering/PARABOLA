import 'package:flutter/material.dart';

import '../../ffi_bridge.dart' show ParabolaBridge, asMapList, kSignNames;
import '../../l10n/astro_names.dart';
import '../../l10n/locale_format.dart';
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
// shortcut: panels are built synchronously, so the active strings are set per
// build; pass AppLocalizations into each helper if they ever build lazily.
late AppLocalizations _l;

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
  _l = l10nOf(context);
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
    title: _l.toolObsSixFoldShadbalaVirupas,
    subtitle:
        _l.toolObsStrongestWeakest('${rep['strongestGraha'] ?? '—'}', '${rep['weakestGraha'] ?? '—'}'),
    icon: PIcons.balance_rounded,
    child: grahas.isEmpty
        ? Text(
            _l.toolObsComputeWithTheNativeLaminarOneCoreForExact6F,
            style: TextStyle(fontSize: 12),
          )
        : AstroScrollableDataTable(
            columns: ['Graha', 'Sthana', 'Dig', 'Kala', 'Cheshta', _l.toolObsTotal],
            highlightColumn: 5,
            rows: grahas
                .map((g) => [
                      localizeAstroName(_l, '${g['graha'] ?? ''}'),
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
        title: _l.toolObsSarvashtakavargaSav12RashiBindus,
        subtitle:
            '${_l.toolObsSavTotal('${rep['savTotal'] ?? 337}')}${chancha != null ? ' • ${_l.toolObsSarvaChancha('$chancha')}' : ''}',
        icon: PIcons.table_chart_rounded,
        child: sav.length < 12
            ? Text(
                _l.toolObsAshtakavargaMatrixEvaluates7PlanetsAcross12S,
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
          title: _l.toolObsBhinnashtakavargaShodhanaPinda,
          icon: PIcons.grid_on_rounded,
          child: AstroScrollableDataTable(
            columns: ['Graha', _l.toolObsTotal, 'Rashi Pinda', 'Graha Pinda', 'Shodhya Pinda'],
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
    title: _l.toolObsClassicalParashariNabhasaYogas,
    subtitle: _l.toolObsActiveYogas('${rep['activeCount'] ?? active.length}'),
    icon: PIcons.auto_awesome_rounded,
    child: list.isEmpty
        ? Text(
            _l.toolObsEvaluatesPanchaMahapurushaRajayogaDhanaKemad,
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
    title: _l.toolObsSpecialLagnasUpagrahasArudhaPadas,
    icon: PIcons.adjust_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (lagnas.isNotEmpty) ...[
          AstroScrollableDataTable(
            columns: [_l.toolObsPoint, _l.toolObsSign, _l.toolObsDeg],
            rows: lagnas
                .map((e) => [
                      '${e['name'] ?? ''}',
                      localizeAstroName(_l, '${e['signName'] ?? ''}'),
                      '${((e['degInSign'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}°',
                    ])
                .toList(),
          ),
          const SizedBox(height: 10),
        ],
        if (upagrahas.isNotEmpty) ...[
          AstroScrollableDataTable(
            columns: ['Upagraha', _l.toolObsSign, _l.toolObsDeg],
            rows: upagrahas
                .map((e) => [
                      '${e['name'] ?? ''}',
                      localizeAstroName(_l, '${e['signName'] ?? ''}'),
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
            _l.toolObsEvaluatesHoraGhatiBhavaVarnadaInduLagnaGulik,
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
    title: _l.toolObsKalachakraVimshottariDashaExplorer,
    subtitle: rep['nakshatraName'] != null
        ? '${rep['nakshatraName']} (${_l.toolObsPada('${rep['pada'] ?? 1}')}) • ${rep['group'] ?? ''}'
        : _l.toolObsRashiBasedKalachakra5LevelVimshottariYogini,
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
              label: _l.toolObsDehaSign,
              value: '${rep['dehaSign'] ?? '—'}',
            ),
            AstroMetricTile(
              label: _l.toolObsJeevaSign,
              value: '${rep['jeevaSign'] ?? '—'}',
            ),
            AstroMetricTile(
              label: 'Paramayus',
              value: rep['paramayus'] != null ? _l.toolObsYearsShort('${rep['paramayus']}') : '—',
            ),
          ],
        ),
        if (periods.isNotEmpty) ...[
          const SizedBox(height: 12),
          AstroScrollableDataTable(
            columns: ['Rashi', _l.toolObsYears, 'Gati', _l.toolObsStart, _l.toolObsEnd],
            rows: periods
                .map((p) => [
                      localizeAstroName(_l, '${p['signName'] ?? ''}'),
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
  final sthira = asMapList(rep['sthiraKarakas']);
  final naisargika = asMapList(rep['naisargikaKarakas']);
  final bhava = asMapList(rep['bhavaKarakas']);
  final km = (rep['karakamsaSvamsa'] as Map?)?.cast<String, dynamic>();
  final arudha = (rep['arudhaReport'] as Map?)?.cast<String, dynamic>();
  final padas = asMapList(arudha?['padas']);
  final dashas = asMapList((rep['dashaResult'] as Map?)?['periods']);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AstroSectionCard(
        key: const Key('obs_panel_jaimini'),
        title: _l.toolObsJaiminiCharaKarakasKarakamshaCharaDasha,
        subtitle: km != null
            ? 'Karakamsha: ${localizeAstroName(_l, '${km['karakamsaSignName'] ?? ''}')} • Svamsa: ${localizeAstroName(_l, '${km['svamsaSignName'] ?? ''}')}'
            : _l.toolObsCharaKarakasArudhaPadasRashiDashas,
        icon: PIcons.hub_rounded,
        child: karakas.isEmpty
            ? Text(
                _l.toolObsComputes78CharaKarakasAkDkAlUlArudhasAndChar,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AstroScrollableDataTable(
                    columns: [_l.toolObsRole, 'Graha', _l.toolObsSign, _l.toolObsDegInSign],
                    rows: karakas
                        .map((k) => [
                              '${k['role'] ?? ''}',
                              localizeAstroName(_l, '${k['graha'] ?? ''}'),
                              localizeAstroName(_l, '${k['signName'] ?? ''}'),
                              '${((k['rawDegInSign'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2)}°',
                            ])
                        .toList(),
                  ),
                  if (sthira.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_l.toolObsSthiraFixedKarakas,
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700)),
                    AstroScrollableDataTable(
                      key: const Key('jaimini_sthira_karakas'),
                      columns: [_l.toolObsRole, 'Graha', _l.toolObsSignifies],
                      rows: sthira
                          .map((k) => ['${k['role'] ?? ''}', localizeAstroName(_l, '${k['graha'] ?? ''}'), '${k['note'] ?? ''}'])
                          .toList(),
                    ),
                  ],
                  if (naisargika.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_l.toolObsNaisargikaNaturalKarakas,
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700)),
                    AstroScrollableDataTable(
                      key: const Key('jaimini_naisargika_karakas'),
                      columns: ['Graha', _l.toolObsSignifies],
                      rows: naisargika
                          .map((k) => [localizeAstroName(_l, '${k['graha'] ?? ''}'), '${k['signifies'] ?? ''}'])
                          .toList(),
                    ),
                  ],
                  if (bhava.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_l.toolObsBhavaHouseKarakas,
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w700)),
                    AstroScrollableDataTable(
                      key: const Key('jaimini_bhava_karakas'),
                      columns: [_l.toolObsHouse, 'Karaka', _l.toolObsSignifies],
                      rows: bhava
                          .map((k) => [
                                '${k['house'] ?? ''}',
                                ((k['grahas'] as List?) ?? const []).join(', '),
                                '${k['signifies'] ?? ''}',
                              ])
                          .toList(),
                    ),
                  ],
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
                      columns: [_l.toolObsSign, _l.toolObsYears, _l.toolObsStart, _l.toolObsEnd],
                      rows: dashas
                          .take(12)
                          .map((d) => [
                                localizeAstroName(_l, '${d['signName'] ?? ''}'),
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
    title: _l.toolObsNakshatraMicroMetrics36PointAshtakoota,
    subtitle:
        _l.toolObsActivePartnerMoon(formatDecimal(activeMoonLonSid, 2), formatDecimal(partnerMoonLonSid, 2)),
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
              label: _l.toolObsActiveSiderealMoon,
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
                        '${gandanta['side'] == 'water' ? _l.toolObsWaterSide : _l.toolObsFireSide}'
                        '${gandanta['abhuktaMula'] == true ? ' • Abhukta Mula' : ''}'
                    : _l.toolObsOutsideJunctionOrb('${natal['name'] ?? 'Nakshatra'}'),
              ),
            if (total != null)
              AstroMetricTile(
                label: _l.toolObsAshtakootaScore,
                value: '${total.toStringAsFixed(1)} / ${maxPts.toInt()}',
                detail: ashta['nadiDosha'] == true
                    ? (ashta['nadiCancelled'] == true
                        ? _l.toolObsNadiDoshaCancelled
                        : _l.toolObsNadiDoshaPresent)
                    : _l.toolObsNoNadiDosha,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              _l.toolObsPartnerMoonDeg(formatDecimal(partnerMoonLonSid, 1)),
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
                tooltip: _l.toolObsCompareWithVaultChartMoon,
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
            columns: ['Koota', _l.toolObsPoints, _l.toolObsMax, _l.toolObsNote],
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
    title: _l.toolObsDailyPanchangaLimbs,
    subtitle: _l.toolObsTraditional5LimbSiderealEphemeris,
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
          detail: _l.toolObsPada('${rep['nakshatraPada'] ?? 1}'),
        ),
        AstroMetricTile(
          label: _l.toolObsVaraRuler,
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
    title: _l.toolObsElectionalMuhurtaScanner7DayWindow,
    icon: PIcons.event_available_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          children: ['general_auspicious', 'travel', 'marriage', 'business']
              .map((act) => ChoiceChip(
                    key: Key('obs_muhurta_act_$act'),
                    label: Text(switch (act) {
                      'travel' => _l.toolObsMuhurtaTravel,
                      'marriage' => _l.toolObsMuhurtaMarriage,
                      'business' => _l.toolObsMuhurtaBusiness,
                      _ => _l.toolObsMuhurtaGeneral,
                    }, style: const TextStyle(fontSize: 11)),
                    selected: activity == act,
                    visualDensity: AppDensity.compact,
                    onSelected: (_) => onActivityChanged(act),
                  ))
              .toList(),
        ),
        const SizedBox(height: 10),
        if (cands.isNotEmpty)
          AstroScrollableDataTable(
            columns: [_l.toolObsUtcStart, _l.toolObsScore, 'Tithi', 'Nakshatra'],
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
            _l.toolObsEvaluatesPanchangaLimbsAbhijitRahuKalamTarab,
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
        title: _l.toolObsKp249SubLordsTajikaVarshaphala,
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
                    decoration: InputDecoration(
                      labelText: _l.toolObsKpPrashnaSeed1249,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  key: const Key('obs_kp_cast_btn'),
                  onPressed: () =>
                      onCastKpHorary(int.tryParse(kpHoraryCtrl.text.trim())),
                  child: Text(_l.toolObsCast),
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
                    detail: 'Muntha: ${localizeAstroName(_l, '${taj['munthaSignName'] ?? ''}')}',
                  ),
                if (taj['returnUtc'] != null)
                  AstroMetricTile(
                    label: _l.toolObsSolarReturnTajika,
                    value: '${taj['returnUtc']}'.split(' ').first,
                  ),
              ],
            ),
            if (cusps.isNotEmpty) ...[
              const SizedBox(height: 10),
              AstroScrollableDataTable(
                columns: [_l.toolObsCusp, _l.toolObsSign, _l.toolObsStarLord, _l.toolObsSubLord, _l.toolObsSubSub],
                rows: cusps
                    .map((c) => [
                          '${c['label'] ?? ''}',
                          localizeAstroName(_l, '${c['signName'] ?? ''}'),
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
                columns: ['Graha', _l.toolObsTotalBala, _l.toolObsStrength],
                rows: pv
                    .map((p) => [
                          localizeAstroName(_l, '${p['graha'] ?? ''}'),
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
