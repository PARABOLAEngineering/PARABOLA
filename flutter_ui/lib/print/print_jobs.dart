import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../media/studio/slide_renderer.dart';
import '../planetarium/actual_sky_frame.dart' show constellationRing;
import '../screens/acg_view_screen.dart' show AcgWorldMapPainter;
import '../screens/chart_wheel_painter.dart';
import '../theme.dart' show DefaultChartSettingsConfig;
import '../utils/civil_time.dart';
import '../widgets/chart_avatar.dart';
import 'print_document.dart';

/// Turns the app's data into printable documents. Everything here reads the
/// same maps the screens show, so paper and screen agree.

typedef JsonMap = Map<String, dynamic>;

double? _d(Object? v) => (v as num?)?.toDouble();
String _name(AppLocalizations l, Object? v) => localizeAstroName(l, '${v ?? ''}');
String _withGlyph(AppLocalizations l, Object? body) {
  final n = '${body ?? ''}', g = bodyGlyph(n);
  return kBodyGlyphs.containsKey(n) && g.length == 1 ? '$g ${_name(l, n)}' : _name(l, n);
}

/// "1°05'"; the sign is dropped.
String formatOrb(Object? deg) {
  final v = _d(deg);
  if (v == null) return '';
  final a = v.abs();
  var d = a.floor(), m = ((a - d) * 60).round();
  if (m == 60) (d, m) = (d + 1, 0);
  return "$d°${m.toString().padLeft(2, '0')}'";
}

String _signed(double v) => '${v < 0 ? '−' : '+'}${formatOrb(v)}';

/// A moment at the place the chart is for, or in local time.
typedef MomentFormat = String Function(double jd);

/// "2026-01-23T09:16:05Z" and "2026-01-23 09:16:05 UTC" as "2026-01-23 09:16".
String _utcText(Object? v) => '${v ?? ''}'
    .replaceFirstMapped(RegExp(r'(\d)T(\d)'), (m) => '${m[1]} ${m[2]}')
    .replaceFirstMapped(RegExp(r'( \d\d:\d\d)(:\d\d(\.\d+)?)?\s*(Z|UTC|\+00:00)?$'), (m) => m[1]!);

// ---------------------------------------------------------------- charts

/// Painted at this size and scaled to the page, so the labels keep the same
/// proportions as a large wheel on screen.
const double _wheelSize = 720;

PrintFigure wheelFigure({
  required ChartWheelPainter Function() painter,
  required String label,
  String? caption,
  double maxHeight = 0.72,
}) =>
    PrintFigure(
      aspect: 1,
      label: label,
      caption: caption,
      maxHeight: maxHeight,
      paint: (c, s) {
        c.scale(s.width / _wheelSize);
        painter().paint(c, const Size.square(_wheelSize));
      },
    );

PrintFigure imageFigure(ui.Image image, {required String label, String? caption, double maxHeight = 0.72}) =>
    PrintFigure(
      aspect: image.width / image.height,
      label: label,
      caption: caption,
      maxHeight: maxHeight,
      paint: (c, s) => paintImage(canvas: c, rect: Offset.zero & s, image: image, filterQuality: FilterQuality.high),
    );

/// A widget drawing (square Vedic chart, bodygraph) as a figure in paper colours.
Future<PrintFigure> widgetFigure(Widget widget,
        {required String label, Size size = const Size.square(720), String? caption, double maxHeight = 0.72}) async =>
    imageFigure(
      await renderWidgetToImage(widget, size, pixelRatio: 3, palette: kPaperPalette),
      label: label,
      caption: caption,
      maxHeight: maxHeight,
    );

/// A wheel straight from a core chart analysis, optionally with [outer] around it.
PrintFigure analysisWheel(
  AppLocalizations l,
  JsonMap chart, {
  JsonMap? outer,
  List<JsonMap> crossAspects = const [],
  bool hasHouses = true,
  String? caption,
  double maxHeight = 0.72,
}) =>
    wheelFigure(
      label: l.printWheelLabel,
      caption: caption,
      maxHeight: maxHeight,
      painter: () => analysisWheelPainter(chart, outer: outer, crossAspects: crossAspects, hasHouses: hasHouses),
    );

/// The core sends body names; the wheel draws their glyphs.
List<JsonMap> _glyphed(Object? planets) =>
    [for (final p in asMapList(planets)) {...p, 'glyph': p['glyph'] ?? bodyGlyph('${p['name'] ?? ''}')}];

ChartWheelPainter analysisWheelPainter(JsonMap chart,
        {JsonMap? outer, List<JsonMap> crossAspects = const [], bool hasHouses = true}) =>
    ChartWheelPainter(
        _glyphed(chart['planets']),
        hasHouses ? [for (final c in (chart['cusps'] as List? ?? const [])) (c as num).toDouble()] : const [],
        lots: hasHouses ? asMapList(chart['lots']) : const [],
        aspects: asMapList(chart['aspects']),
        outerPlanets: _glyphed(outer?['planets']),
        crossAspects: crossAspects,
        ascOverride: hasHouses ? _d(chart['asc']) : null,
        mcOverride: hasHouses ? _d(chart['mc']) : null,
        vertexDeg: hasHouses ? _d(chart['vertex']) : null,
        constellations: chart['framework'] == 'actual_sky' ? constellationRing(_d(chart['jdUt']) ?? 0) : null,
        isDayChart: chart['isDayChart'] != false,
        chartLat: _d(chart['lat']) ?? 0,
        chartArmc: _d(chart['armc']),
        drawInnerPlanetGlyphs: true,
      );

PrintTable positionsTable(AppLocalizations l, List<JsonMap> planets, {bool houses = true}) => PrintTable(
      [l.toolObsBody, l.printColPosition, if (houses) l.toolObsHouse, l.printColMotion, l.toolObsDignity, l.printColDeclination],
      [
        for (final p in planets)
          [
            _withGlyph(l, p['name']),
            if (p['constellation'] case final Map c)
              '${formatChartDegreeLabel(_d(p['lon']) ?? 0, absolute: true)} ${c['name']}'
            else
              formatSignDms(_d(p['lon']) ?? 0),
            if (houses) '${p['house'] ?? ''}',
            [
              if (p['isRetrograde'] == true) l.toolMotionFieldRetrograde,
              if (_d(p['speedLon']) case final v?) l.printDegPerDay(v.toStringAsFixed(3).replaceFirst('-', '−')),
            ].join(' · '),
            localizeAstroPhrase(l, '${p['dignity'] ?? ''}'),
            [
              if (_d(p['dec']) case final v?) _signed(v),
              if (p['isOutOfBounds'] == true) l.printOutOfBounds,
            ].join(' · '),
          ],
      ],
    );

PrintTable aspectsTable(AppLocalizations l, List<JsonMap> aspects, {String? headA, String? headB}) => PrintTable(
      [headA ?? l.toolObsBody, l.toolObsAspect, headB ?? l.toolObsBody, l.toolObsOrb, ''],
      [
        for (final a in [...aspects]..sort((x, y) => (_d(x['orbDeg'])?.abs() ?? 99).compareTo(_d(y['orbDeg'])?.abs() ?? 99)))
          [
            _withGlyph(l, a['bodyA']),
            _name(l, a['aspectName']),
            _withGlyph(l, a['bodyB']),
            formatOrb(a['orbDeg']),
            a['isApplying'] == null ? '' : (a['isApplying'] == true ? l.chartApplying : l.chartSeparating),
          ],
      ],
    );

PrintTable housesTable(AppLocalizations l, List<double> cusps) => PrintTable(
      [l.toolObsHouse, l.printColCusp],
      [for (var i = 1; i < cusps.length && i <= 12; i++) ['$i', formatSignDms(cusps[i])]],
    );

/// The parts shared by every chart document. [chart] is a core chart analysis
/// (or the same keys gathered from a screen).
List<PrintSection> chartDataSections(AppLocalizations l, JsonMap chart, {bool hasHouses = true}) {
  final cusps = [for (final c in (chart['cusps'] as List? ?? const [])) (c as num).toDouble()];
  final lots = asMapList(chart['lots']), aspects = asMapList(chart['aspects']), mids = asMapList(chart['midpoints']);
  final houses = hasHouses && cusps.length > 12;
  return [
    PrintSection(l.printSecPositions, [
      PrintHeading(l.printSecPositions),
      positionsTable(l, asMapList(chart['planets']), houses: houses),
    ]),
    if (houses)
      PrintSection(l.chartTabHouses, [
        PrintHeading(l.chartTabHouses),
        PrintFacts([
          (_name(l, 'Ascendant'), formatSignDms(_d(chart['asc']) ?? cusps[1])),
          (_name(l, 'Midheaven'), formatSignDms(_d(chart['mc']) ?? cusps[10])),
          if (_d(chart['vertex']) case final v?) (_name(l, 'Vertex'), formatSignDms(v)),
        ]),
        housesTable(l, cusps),
      ]),
    if (aspects.isNotEmpty)
      PrintSection(l.inspectorAspectsHeading, [PrintHeading(l.inspectorAspectsHeading), aspectsTable(l, aspects)]),
    if (lots.isNotEmpty && houses)
      PrintSection(l.chartToggleLots, [
        PrintHeading(l.chartToggleLots),
        PrintTable([l.setLinkTokenNameLabel, l.printColPosition, l.toolObsHouse, l.printColFormula], [
          for (final x in lots)
            [_name(l, x['name']), formatSignDms(_d(x['lon']) ?? 0), '${x['house'] ?? ''}', '${x['formulaSummary'] ?? ''}'],
        ]),
      ]),
    if (mids.isNotEmpty)
      PrintSection(
        l.chartToggleMidpoints,
        [
          PrintHeading(l.chartToggleMidpoints),
          PrintTable([l.chartToggleMidpoints, l.printColPosition], [
            for (final m in mids) ['${m['pair']}'.split('/').map((n) => _name(l, n)).join(' / '), formatSignDms(_d(m['lon']) ?? 0)],
          ]),
        ],
        included: false,
      ),
  ];
}

/// Date, time, place and technical details of a saved chart record.
List<(String, String)> birthFacts(AppLocalizations l, JsonMap ch, {bool technical = true}) {
  final exact = (ch['timeType'] ?? 'EXACT') == 'EXACT' && (ch['datePrecision'] ?? 'exact_date') == 'exact_date';
  final jd = _d(ch['jdUt']), lat = _d(ch['lat']), lon = _d(ch['lon']);
  final known = ch['locationKnown'] == true && lat != null && lon != null;
  final y = (ch['year'] as num?)?.toInt(), m = (ch['month'] as num?)?.toInt(), d = (ch['day'] as num?)?.toInt();
  final date = y == null
      ? ''
      : m == null || d == null || y < 1
          ? ['$y', if (m != null) m.toString().padLeft(2, '0'), if (d != null) d.toString().padLeft(2, '0')].join('-')
          : formatCivilDate(DateTime.utc(y, m, d), weekday: false);
  final time = '${ch['timeStr'] ?? ''}'.trim();
  return [
    if (date.isNotEmpty) (l.printDate, date),
    (l.printTime, exact && time.isNotEmpty ? '$time${ch['timezone'] == null ? '' : ' (${ch['timezone']})'}' : l.caseCreateTimeUnknown),
    (l.printPlace, known ? '${ch['locationName'] ?? ''}'.trim().ifEmpty(_latLon(lat, lon)) : l.caseCreateTimeUnknown),
    if (technical && known) (l.printCoordinates, _latLon(lat, lon)),
    if (technical && jd != null) (l.printUniversalTime, '${formatJdUtc(jd)} (JD ${jd.toStringAsFixed(5)})'),
    if (technical && ch['hsys'] != null)
      (l.printHouseSystem, DefaultChartSettingsConfig.houseSystemLabel('${ch['hsys']}')),
  ];
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

String _latLon(double lat, double lon) =>
    '${formatOrb(lat)} ${lat < 0 ? 'S' : 'N'}, ${formatOrb(lon)} ${lon < 0 ? 'W' : 'E'}';

/// Birth data with the person's photo beside it when there is one.
List<PrintBlock> birthBlocks(AppLocalizations l, List<(String, String)> facts, {ui.Image? photo, String name = ''}) => [
      if (photo != null)
        imageFigure(photo, label: l.printPhotoOf(name), maxHeight: 0.2),
      PrintFacts(facts),
    ];

/// A saved chart record, computed afresh: wheel, birth data, positions, aspects.
Future<PrintJob> savedChartJob(AppLocalizations l, JsonMap ch, {String? caseId, List<JsonMap>? media}) async {
  final name = '${ch['label'] ?? ''}'.trim();
  return PrintJob(
    title: name,
    subtitle: birthFacts(l, ch, technical: false).map((f) => f.$2).join(' · '),
    sections: await savedChartSections(l, ch, caseId: caseId, media: media),
  );
}

JsonMap? analyseSavedChart(JsonMap ch) {
  final jd = _d(ch['jdUt']);
  if (jd == null) return null;
  return ParabolaBridge().getChartAnalysis(
    jdUt: jd,
    lat: _d(ch['lat']) ?? 0,
    lon: _d(ch['lon']) ?? 0,
    hsys: '${ch['hsys'] ?? 'W'}',
    siderealAyanamsa: (ch['siderealAyanamsa'] as num?)?.toInt(),
  );
}

bool savedChartHasHouses(JsonMap ch) =>
    ch['locationKnown'] == true && ch['lat'] != null && ch['hasHouses'] != false && (ch['timeType'] ?? 'EXACT') == 'EXACT';

Future<List<PrintSection>> savedChartSections(AppLocalizations l, JsonMap ch, {String? caseId, List<JsonMap>? media}) async {
  final name = '${ch['label'] ?? ''}'.trim();
  if (ch['isLocked'] == true) {
    return [PrintSection(name, [PrintText(l.printLocked, muted: true)])];
  }
  final a = analyseSavedChart(ch);
  final photo = caseId == null ? null : await loadChartPhoto(caseId, ch, media: media);
  final houses = savedChartHasHouses(ch);
  return [
    PrintSection(l.printSecBirth, birthBlocks(l, birthFacts(l, ch), photo: photo, name: name)),
    if (a != null) ...[
      PrintSection(l.printSecChart, [analysisWheel(l, a, hasHouses: houses, caption: '${a['zodiacMode'] ?? ''}')]),
      ...chartDataSections(l, a, hasHouses: houses),
    ],
  ];
}

// ------------------------------------------------- progressions, solar arc

/// A progressed or directed chart around the natal one.
PrintJob progressionJob(
  AppLocalizations l, {
  required String title,
  required String subtitle,
  required List<(String, String)> facts,
  required JsonMap natal,
  required JsonMap progressed,
  required String progressedLabel,
  required String outerLabel,
  required List<JsonMap> contacts,
  required List<JsonMap> lunations,
  required String Function(double jd) date,
  required double Function(double ageYears) lunationJd,
  bool hasHouses = true,
  bool directed = false,
}) =>
    PrintJob(
      title: title,
      subtitle: subtitle,
      sections: [
        PrintSection(l.printSecChart, [
          PrintFacts(facts),
          analysisWheel(l, natal,
              outer: progressed,
              crossAspects: contacts,
              hasHouses: hasHouses,
              caption: l.printBiwheelCaption(outerLabel)),
        ]),
        PrintSection(l.progContacts, [
          PrintHeading(l.progContacts),
          contacts.isEmpty
              ? PrintText(l.progNoContacts, muted: true)
              : aspectsTable(l, contacts, headA: progressedLabel, headB: l.featMwModeNatal),
        ]),
        PrintSection(l.printSecPositions, [
          PrintHeading(l.printSecPositions),
          progressedPositionsTable(l, natal, progressed, progressedLabel, hasHouses: hasHouses, directed: directed),
        ]),
        if (lunations.isNotEmpty)
          PrintSection(l.progLunations, [
            PrintHeading(l.progLunations),
            PrintTable([l.printDate, l.toolObsAge, l.caseCreateRoleEvent, _name(l, 'Moon')], [
              for (final e in lunations)
                [
                  date(lunationJd(_d(e['ageYears']) ?? 0)),
                  (_d(e['ageYears']) ?? 0).toStringAsFixed(1),
                  progressedLunationName(l, '${e['kind']}'),
                  _d(e['moonLonDeg']) == null ? '' : formatSignDms(_d(e['moonLonDeg'])!, includeSeconds: false),
                ],
            ]),
          ]),
      ],
    );

String progressedLunationName(AppLocalizations l, String kind) =>
    kind.contains('Full') ? l.progFullMoon : (kind.contains('New') ? l.progNewMoon : kind);

/// Natal house a longitude falls in, from a 13-entry cusp list.
int? houseOf(double lon, List<double> cusps) {
  if (cusps.length < 13) return null;
  for (var h = 1; h <= 12; h++) {
    final a = cusps[h], b = cusps[h == 12 ? 1 : h + 1];
    if ((lon - a) % 360 < (b - a) % 360) return h;
  }
  return null;
}

String signDegree(double lon, {bool rx = false}) => '${formatSignDms(lon, includeSeconds: false)}${rx ? ' ℞' : ''}';

/// Natal and moved longitudes side by side, angles included.
List<({String name, double natal, bool natalRx, double moved, bool movedRx, int? house})> progressedRows(
    JsonMap natal, JsonMap progressed,
    {bool hasHouses = true, bool directed = false}) {
  final cusps = [for (final c in (natal['cusps'] as List? ?? const [])) (c as num).toDouble()];
  final moved = {for (final p in asMapList(progressed['planets'])) p['name']: p};
  return [
    if (hasHouses)
      for (final (key, name) in const [('asc', 'Ascendant'), ('mc', 'Midheaven')])
        if (_d(natal[key]) != null && _d(progressed[key]) != null)
          (
            name: name,
            natal: _d(natal[key])!,
            natalRx: false,
            moved: _d(progressed[key])!,
            movedRx: false,
            house: houseOf(_d(progressed[key])!, cusps),
          ),
    for (final p in asMapList(natal['planets']))
      if (moved[p['name']] case final m?)
        (
          name: '${p['name']}',
          natal: _d(p['lon']) ?? 0,
          natalRx: p['isRetrograde'] == true,
          moved: _d(m['lon']) ?? 0,
          // Directed positions all move forward, whatever the natal motion.
          movedRx: !directed && m['isRetrograde'] == true,
          house: hasHouses ? houseOf(_d(m['lon']) ?? 0, cusps) : null,
        ),
  ];
}

PrintTable progressedPositionsTable(AppLocalizations l, JsonMap natal, JsonMap progressed, String label,
        {bool hasHouses = true, bool directed = false}) =>
    PrintTable(
      [l.toolObsBody, l.featMwModeNatal, label, if (hasHouses) l.progNatalHouse],
      [
        for (final r in progressedRows(natal, progressed, hasHouses: hasHouses, directed: directed))
          [
            _withGlyph(l, r.name),
            signDegree(r.natal, rx: r.natalRx),
            signDegree(r.moved, rx: r.movedRx),
            if (hasHouses) '${r.house ?? ''}',
          ],
      ],
    );

// ------------------------------------------------------------- time lords

/// Zodiacal releasing: the major periods, then each one's sub-periods as far
/// as [childrenOf] knows them (what the reader opened on screen).
PrintJob zrJob(
  AppLocalizations l, {
  required String title,
  required String subtitle,
  required List<JsonMap> periods,
  required List<JsonMap> Function(JsonMap) childrenOf,
  required MomentFormat date,
}) {
  String flags(JsonMap p) => [
        if (p['isPeak'] == true) l.printZrPeak,
        if (p['isPrePeak'] == true) l.printZrPrePeak,
        if (p['isPostPeak'] == true) l.printZrPostPeak,
        if (p['isForeshadowing'] == true) l.printZrForeshadowing,
        if (p['isLob'] == true) l.printZrLoosing,
      ].join(' · ');
  final head = [l.printColLevel, l.toolObsSign, l.toolObsRuler, l.toolObsStart, l.toolObsEnd, l.printColNotes];
  List<String> row(JsonMap p) {
    final level = (p['level'] as num?)?.toInt() ?? 1;
    return [
      '${'  ' * (level - 1)}L$level',
      _name(l, p['sign']),
      _withGlyph(l, p['ruler']),
      date(_d(p['startJd']) ?? 0),
      date(_d(p['endJd']) ?? 0),
      flags(p),
    ];
  }

  final rows = <List<String>>[];
  final bold = <int>{};
  void walk(JsonMap p) {
    final kids = childrenOf(p);
    if (kids.isNotEmpty && p['level'] == 1) bold.add(rows.length);
    rows.add(row(p));
    kids.forEach(walk);
  }

  periods.forEach(walk);
  return PrintJob(title: title, subtitle: subtitle, sections: [
    PrintSection(l.printMajorPeriods, [PrintHeading(l.printMajorPeriods), PrintTable(head, periods.map(row).toList())]),
    if (rows.length > periods.length)
      PrintSection(l.printSubPeriods, [PrintHeading(l.printSubPeriods), PrintTable(head, rows, boldRows: bold)], startsPage: true),
  ]);
}

PrintJob dashaJob(
  AppLocalizations l, {
  required String title,
  required String subtitle,
  required JsonMap timeline,
  required List<JsonMap> Function(JsonMap) childrenOf,
  required MomentFormat date,
}) {
  final top = asMapList(timeline['mahadashas']);
  final head = [l.printColPeriod, l.toolObsStart, l.toolObsEnd, l.printColYears];
  List<String> row(JsonMap p) {
    final depth = ((p['level'] as num?)?.toInt() ?? 1) - 1;
    return [
      '${'    ' * depth}${_withGlyph(l, p['lord'])}${p['isActive'] == true ? ' • ${l.printNow}' : ''}',
      date(_d(p['startJd']) ?? 0),
      date(_d(p['endJd']) ?? 0),
      (_d(p['durationYears']) ?? 0).toStringAsFixed(2),
    ];
  }

  final rows = <List<String>>[];
  final bold = <int>{};
  void walk(JsonMap p, [bool isTop = false]) {
    if (isTop) bold.add(rows.length);
    rows.add(row(p));
    childrenOf(p).forEach(walk);
  }

  for (final p in top) {
    walk(p, true);
  }
  return PrintJob(title: title, subtitle: subtitle, sections: [
    PrintSection(l.printMajorPeriods, [
      PrintFacts([
        for (final (k, v) in [
          (l.printSystem, timeline['systemLabel']),
          (l.printNakshatra, [timeline['nakshatraName'], timeline['nakshatraPada']].nonNulls.join(' · ')),
          (l.printNakshatraLord, timeline['nakshatraLord'] == null ? null : _name(l, timeline['nakshatraLord'])),
          (l.printBirthBalance, timeline['birthBalanceDisplay']),
          (l.printAyanamsa, timeline['ayanamsaName']),
        ])
          if (v != null && '$v'.isNotEmpty) (k, '$v'),
      ]),
      PrintTable(head, top.map(row).toList()),
    ]),
    if (rows.length > top.length)
      PrintSection(l.printSubPeriods, [PrintHeading(l.printSubPeriods), PrintTable(head, rows, boldRows: bold)], startsPage: true),
  ]);
}

// -------------------------------------------------------- astrocartography

PrintJob acgJob(
  AppLocalizations l, {
  required String title,
  required String subtitle,
  required List<JsonMap> curves,
  required List<JsonMap> cities,
  required List<JsonMap> parans,
  String? planet,
  String? angle,
  double? birthLat,
  double? birthLon,
}) {
  bool shown(JsonMap r) =>
      (planet == null || r['planet'] == planet) && (angle == null || r['angle'] == null || r['angle'] == angle);
  final near = cities.where(shown).toList()..sort((a, b) => (_d(a['orbDeg']) ?? 99).compareTo(_d(b['orbDeg']) ?? 99));
  final crossings = [
    for (final p in parans)
      if (planet == null || p['planetA'] == planet || p['planetB'] == planet) p,
  ];
  PrintFigure map(List<JsonMap> bodies, String label, {double maxHeight = 1}) => PrintFigure(
        aspect: 2,
        label: label,
        maxHeight: maxHeight,
        paint: (c, s) {
          c.scale(s.width / 1200);
          AcgWorldMapPainter(
            curves: bodies,
            cities: const [],
            planetFilter: planet,
            angleFilter: angle,
            birthLat: birthLat,
            birthLon: birthLon,
            forPaper: true,
          ).paint(c, const Size(1200, 600));
        },
      );
  return PrintJob(
    title: title,
    subtitle: subtitle,
    landscape: true,
    sections: [
      PrintSection(l.printSecMap, [
        map(curves, l.printAcgMapLabel),
        PrintText(l.printAcgLegend, muted: true),
      ]),
      if (planet == null)
        PrintSection(
          l.printAcgPerPlanet,
          [
            for (final c in curves) ...[
              PrintHeading(_withGlyph(l, c['planet'])),
              map([c], '${_name(l, c['planet'])}. ${l.printAcgMapLabel}', maxHeight: 0.9),
            ],
          ],
          included: false,
          startsPage: true,
        ),
      if (near.isNotEmpty)
        PrintSection(
          l.printAcgCities,
          [
            PrintHeading(l.printAcgCities),
            PrintTable([l.toolObsPlanet, l.printColAngle, l.featTsCity, l.printColCountry, l.toolObsOrb, l.printColDistance], [
              for (final c in near)
                [
                  _withGlyph(l, c['planet']),
                  _name(l, c['angle']),
                  [c['city'], c['admin1']].where((s) => s != null && '$s'.isNotEmpty).toSet().join(', '),
                  '${c['country'] ?? ''}',
                  formatOrb(c['orbDeg']),
                  l.printKm((_d(c['distanceKm']) ?? 0).round().toString()),
                ],
            ]),
          ],
          startsPage: true,
        ),
      if (crossings.isNotEmpty)
        PrintSection(
          l.printAcgParans,
          [
            PrintHeading(l.printAcgParans),
            PrintTable([l.printAcgParans, l.printColLatitude, l.printColNear], [
              for (final p in crossings)
                [
                  '${_withGlyph(l, p['planetA'])} ${_name(l, p['angleA'])} — ${_withGlyph(l, p['planetB'])} ${_name(l, p['angleB'])}',
                  '${formatOrb(p['lat'])} ${(_d(p['lat']) ?? 0) < 0 ? 'S' : 'N'}',
                  [p['nearestCity'], p['nearestCountry']].where((s) => s != null && '$s'.isNotEmpty).join(', '),
                ],
            ]),
          ],
          startsPage: true,
          included: false,
        ),
    ],
  );
}

// ------------------------------------------------------------ family trees

class _Person {
  final String id, name;
  final List<String> lines;
  final ui.Image? photo;
  const _Person(this.id, this.name, this.lines, this.photo);
}

const double _cardW = 168, _photoR = 34, _gapX = 22, _gapY = 46;

/// Who is drawn where, in generations from the top.
Map<String, Offset> _placeFamily(Map<String, int> gen, List<JsonMap> links, double cardH) {
  final rows = <int, List<String>>{};
  gen.forEach((id, g) => (rows[g] ??= []).add(id));
  final gens = rows.keys.toList()..sort();
  final slot = <String, double>{};
  for (final g in gens) {
    final ids = rows[g]!;
    // Under their parents; partners beside each other; otherwise as given.
    double want(String id) {
      final from = [
        for (final k in links)
          if (k['kind'] == 'parent' && k['toChartId'] == id && slot.containsKey(k['fromChartId'])) slot[k['fromChartId']]!,
      ];
      return from.isEmpty ? double.nan : from.reduce((a, b) => a + b) / from.length;
    }

    final order = {for (final (i, id) in ids.indexed) id: want(id).isNaN ? i - (ids.length - 1) / 2 : want(id)};
    for (final k in links.where((k) => k['kind'] == 'partner')) {
      final a = '${k['fromChartId']}', b = '${k['toChartId']}';
      if (!order.containsKey(a) || !order.containsKey(b)) continue;
      // Someone who married in has no parents here: stand them by their partner.
      if (want(b).isNaN) {
        order[b] = order[a]! + 0.01;
      } else if (want(a).isNaN) {
        order[a] = order[b]! + 0.01;
      }
    }
    final sorted = [...ids];
    final original = {for (final (i, id) in ids.indexed) id: i};
    sorted.sort((a, b) {
      final c = order[a]!.compareTo(order[b]!);
      return c != 0 ? c : original[a]!.compareTo(original[b]!);
    });
    for (final (i, id) in sorted.indexed) {
      slot[id] = i - (sorted.length - 1) / 2;
    }
  }
  final widest = rows.values.map((r) => r.length).fold(1, math.max);
  final mid = (widest * (_cardW + _gapX) - _gapX) / 2;
  return {
    for (final e in slot.entries)
      e.key: Offset(mid + e.value * (_cardW + _gapX) - _cardW / 2, gens.indexOf(gen[e.key]!) * (cardH + _gapY)),
  };
}

void _paintFamily(Canvas c, Map<String, Offset> pos, Map<String, _Person> people, List<JsonMap> links, double cardH) {
  final pen = Paint()
    ..color = const Color(0xFF55555C)
    ..strokeWidth = 1.3
    ..style = PaintingStyle.stroke;
  for (final k in links) {
    final a = pos['${k['fromChartId']}'], b = pos['${k['toChartId']}'];
    if (a == null || b == null) continue;
    if (k['kind'] == 'parent') {
      final from = a + Offset(_cardW / 2, cardH), to = b + const Offset(_cardW / 2, 0);
      final y = to.dy - _gapY / 2;
      c.drawPath(Path()..moveTo(from.dx, from.dy)..lineTo(from.dx, y)..lineTo(to.dx, y)..lineTo(to.dx, to.dy), pen);
      continue;
    }
    final left = a.dx < b.dx ? a : b, right = a.dx < b.dx ? b : a;
    final dash = k['kind'] == 'sibling';
    final path = Path();
    if (right.dx - left.dx <= _cardW + _gapX + 1 && left.dy == right.dy) {
      final y = left.dy + _photoR;
      path..moveTo(left.dx + _cardW, y)..lineTo(right.dx, y);
      if (!dash) path..moveTo(left.dx + _cardW, y + 4)..lineTo(right.dx, y + 4);
    } else {
      // Over the top of whoever stands between them.
      final y = math.min(left.dy, right.dy) - (dash ? 8 : 13);
      final x1 = left.dx + _cardW * 0.7, x2 = right.dx + _cardW * 0.3;
      path..moveTo(x1, left.dy)..lineTo(x1, y)..lineTo(x2, y)..lineTo(x2, right.dy);
      if (!dash) path..moveTo(x1 + 4, left.dy)..lineTo(x1 + 4, y + 4)..lineTo(x2 - 4, y + 4)..lineTo(x2 - 4, right.dy);
    }
    c.drawPath(dash ? dashPath(path, 4, 3) : path, pen);
  }
  TextPainter text(String s, double size, FontWeight w, Color color, int lines) => TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
              color: color, fontSize: size, fontWeight: w, height: 1.25, fontFamily: 'Inter', fontFamilyFallback: const ['AstroSymbols']),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '…',
      )..layout(minWidth: _cardW - 16, maxWidth: _cardW - 16);
  for (final e in pos.entries) {
    final p = people[e.key];
    if (p == null) continue;
    final box = RRect.fromRectAndRadius(e.value & Size(_cardW, cardH), const Radius.circular(10));
    c.drawRRect(box, Paint()..color = Colors.white);
    c.drawRRect(box, pen);
    var y = e.value.dy + 8;
    final centre = Offset(e.value.dx + _cardW / 2, y + _photoR);
    final circle = Rect.fromCircle(center: centre, radius: _photoR);
    if (p.photo case final img?) {
      c.save();
      c.clipPath(Path()..addOval(circle));
      paintImage(canvas: c, rect: circle, image: img, fit: BoxFit.cover, filterQuality: FilterQuality.high);
      c.restore();
    } else {
      c.drawOval(circle, Paint()..color = const Color(0xFFEDEDF2));
      final initials = p.name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w.characters.first).join();
      final t = text(initials, 20, FontWeight.w600, const Color(0xFF4A4A50), 1);
      t.paint(c, Offset(e.value.dx + 8, centre.dy - t.height / 2));
    }
    c.drawOval(circle, pen);
    y += _photoR * 2 + 5;
    final n = text(p.name, 12.5, FontWeight.w700, Colors.black, 2);
    n.paint(c, Offset(e.value.dx + 8, y));
    y += n.height + 2;
    for (final line in p.lines) {
      final t = text(line, 10, FontWeight.w400, const Color(0xFF26262B), 2);
      t.paint(c, Offset(e.value.dx + 8, y));
      y += t.height + 1;
    }
  }
}

double _familyCardH(Iterable<_Person> people) {
  var most = 0.0;
  for (final p in people) {
    double lines(String s, double size, FontWeight w) {
      final t = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: size, fontWeight: w, height: 1.25, fontFamily: 'Inter', fontFamilyFallback: const ['AstroSymbols'])),
        textDirection: TextDirection.ltr,
        maxLines: 2,
      )..layout(maxWidth: _cardW - 16);
      return t.height;
    }

    var h = 8 + _photoR * 2 + 5 + lines(p.name, 12.5, FontWeight.w700) + 2;
    for (final s in p.lines) {
      h += lines(s, 10, FontWeight.w400) + 1;
    }
    most = math.max(most, h + 8);
  }
  return most;
}

/// "Sun 12° Leo · Moon 3° Aries · Ascendant 9° Libra". The Moon and Ascendant
/// need a known time (the Ascendant a place too).
String _bigThree(AppLocalizations l, JsonMap ch) {
  final JsonMap? a;
  try {
    a = analyseSavedChart(ch);
  } catch (_) {
    return '';
  }
  if (a == null || (ch['datePrecision'] ?? 'exact_date') != 'exact_date') return '';
  final exact = (ch['timeType'] ?? 'EXACT') == 'EXACT';
  String at(double lon) => '${lonToZodiacDms(lon).deg}° ${localizedSignName(lonToZodiacDms(lon).signIndex)}';
  return [
    for (final p in asMapList(a['planets']))
      if (p['name'] == 'Sun' || (p['name'] == 'Moon' && exact)) '${_withGlyph(l, p['name'])} ${at(_d(p['lon']) ?? 0)}',
    if (savedChartHasHouses(ch) && _d(a['asc']) != null) '${_name(l, 'Ascendant')} ${at(_d(a['asc'])!)}',
  ].join(' · ');
}

Future<List<PrintSection>> familySections(AppLocalizations l, JsonMap caseData, String caseId) async {
  final charts = asMapList(caseData['charts']), links = asMapList(caseData['familyLinks']), media = asMapList(caseData['media']);
  var gen = <String, int>{};
  var patterns = const <JsonMap>[];
  if (links.isNotEmpty) {
    final r = await ParabolaBridge().getCaseFamilyPatterns(caseId);
    gen = {
      for (final g in (r['generations'] as List? ?? const []))
        if (g is List && g.length == 2) '${g[0]}': (g[1] as num).toInt(),
    };
    patterns = asMapList(r['patterns']);
  }
  final byId = {for (final c in charts) '${c['id']}': c};
  final people = <String, _Person>{};
  final table = <List<String>>[];
  for (final ch in charts) {
    final id = '${ch['id']}', name = '${ch['label'] ?? ''}'.trim();
    if (ch['isLocked'] == true) {
      people[id] = _Person(id, name, [l.setBkLockedWord], null);
      table.add([name, l.setBkLockedWord, '', '', '']);
      continue;
    }
    final facts = birthFacts(l, ch, technical: false);
    String fact(String k) => facts.where((f) => f.$1 == k).firstOrNull?.$2 ?? '';
    final signs = _bigThree(l, ch);
    people[id] = _Person(id, name, [
      fact(l.printDate),
      fact(l.printTime),
      fact(l.printPlace),
      ...signs.split(' · '),
    ].where((s) => s.isNotEmpty && s != l.caseCreateTimeUnknown).toList(), gen.containsKey(id) ? await loadChartPhoto(caseId, ch, media: media) : null);
    String names(Iterable<Object?> ids) => ids.map((i) => '${byId['$i']?['label'] ?? ''}').where((s) => s.isNotEmpty).join(', ');
    final relations = [
      for (final (label, who) in [
        (l.printParents, names(links.where((k) => k['kind'] == 'parent' && k['toChartId'] == id).map((k) => k['fromChartId']))),
        (l.printPartners, names(links.where((k) => k['kind'] == 'partner' && (k['fromChartId'] == id || k['toChartId'] == id)).map((k) => k['fromChartId'] == id ? k['toChartId'] : k['fromChartId']))),
        (l.printChildren, names(links.where((k) => k['kind'] == 'parent' && k['fromChartId'] == id).map((k) => k['toChartId']))),
      ])
        if (who.isNotEmpty) '$label: $who',
    ].join('\n');
    table.add([name, fact(l.printDate), fact(l.printTime), fact(l.printPlace), [signs, relations].where((s) => s.isNotEmpty).join('\n')]);
  }
  final inTree = {for (final e in gen.entries) if (people.containsKey(e.key)) e.key: e.value};
  final cardH = _familyCardH(inTree.keys.map((id) => people[id]!));
  final pos = _placeFamily(inTree, links, cardH);
  final w = pos.values.fold(0.0, (m, o) => math.max(m, o.dx + _cardW)) + 4;
  final h = pos.values.fold(0.0, (m, o) => math.max(m, o.dy + cardH)) + 18;
  // A small family shouldn't be blown up to poster size.
  final drawW = math.max(w, 620.0), dx = (drawW - w) / 2;
  return [
    if (pos.isNotEmpty)
      PrintSection(l.printSecFamily, [
        PrintFigure(
          aspect: drawW / h,
          label: l.printFamilyLabel(pos.length),
          caption: l.printFamilyLegend,
          paint: (c, s) {
            c.scale(s.width / drawW);
            c.translate(dx + 2, 15);
            _paintFamily(c, pos, people, links, cardH);
          },
        ),
      ]),
    PrintSection(l.printSecPeople, [
      PrintHeading(l.printSecPeople),
      PrintTable([l.setLinkTokenNameLabel, l.printDate, l.printTime, l.printPlace, l.printColNotes], table),
    ]),
    if (patterns.isNotEmpty)
      PrintSection(l.caseFamilyPatternsHeading, [
        PrintHeading(l.caseFamilyPatternsHeading),
        for (final p in patterns)
          PrintText('• ${p['description'] ?? l.caseFamilyPatternFallback(_name(l, p['body']), _name(l, p['sign']))}'),
      ]),
  ];
}

Future<PrintJob> familyTreeJob(AppLocalizations l, JsonMap caseData, String caseId) async => PrintJob(
      title: l.printFamilyTitle('${caseData['title'] ?? ''}'.trim()),
      sections: await familySections(l, caseData, caseId),
      landscape: true,
    );

// ---------------------------------------------- calculations and free data

/// A PowerGlove or engine calculation, saved or just run.
List<PrintBlock> calculationBlocks(AppLocalizations l, JsonMap calc, {bool script = true}) {
  final blocks = <PrintBlock>[
    if ('${calc['summary'] ?? ''}'.isNotEmpty) PrintText(localizeAstroPhrase(l, '${calc['summary']}')),
    PrintFacts([
      if (calc['executedUtc'] != null) (l.printRun, '${_utcText(calc['executedUtc'])} UTC'),
      if (calc['hitCount'] != null) (l.printHits, '${calc['hitCount']}'),
    ]),
  ];
  for (final s in asMapList(calc['sections'])) {
    final rows = asMapList(s['rows']), cols = [for (final c in (s['columns'] as List? ?? const [])) c is Map ? c : {'key': '$c', 'label': '$c'}];
    final heading = '${s['heading'] ?? ''}';
    if (heading.isNotEmpty) blocks.add(PrintHeading(heading));
    if (rows.isNotEmpty) {
      final keys = cols.isNotEmpty
          ? [for (final c in cols) ('${c['key'] ?? c['id'] ?? c['label']}', '${c['label'] ?? c['key']}')]
          : [for (final k in {for (final r in rows) ...((r['cells'] as Map?)?.keys ?? r.keys)}) ('$k', humanizeKey('$k'))];
      String cell(JsonMap r, String k) {
        final cells = r['cells'] as Map?;
        final v = cells?[k] ?? r[k];
        return v == null ? '' : printValue(l, k, v);
      }

      // Columns nobody filled would only take room.
      final used = [for (final k in keys) if (rows.any((r) => cell(r, k.$1).isNotEmpty)) k];
      final labelled = !used.any((k) => k.$1 == 'label') && rows.any((r) => '${r['label'] ?? ''}'.isNotEmpty);
      // When each hit happens sits beside its cells, not among them.
      final timed = [
        for (final (k, name) in [
          ('peakUtc', l.printPeak),
          ('startUtc', l.printStartUtc),
          ('endUtc', l.printEndUtc),
          ('tightestOrbDeg', l.toolObsOrb),
        ])
          if (!keys.any((c) => c.$1 == k) && rows.any((r) => r[k] != null)) (k, name),
      ];
      blocks.add(PrintTable(
        [for (final k in timed) k.$2, if (labelled) l.caseCreateRoleEvent, for (final k in used) k.$2],
        [
          for (final r in rows)
            [
              for (final k in timed) k.$1 == 'tightestOrbDeg' ? formatOrb(r[k.$1]) : _utcText(r[k.$1]),
              if (labelled) localizeAstroPhrase(l, '${r['label'] ?? ''}'),
              for (final k in used) cell(r, k.$1),
            ],
        ],
      ));
    }
    if (s['stats'] is Map && (s['stats'] as Map).isNotEmpty) {
      blocks.addAll(dataBlocks(l, (s['stats'] as Map).cast<String, dynamic>()));
    }
  }
  final warnings = (calc['warnings'] as List?) ?? const [];
  if (warnings.isNotEmpty) blocks.add(PrintText(warnings.map((w) => '⚠ $w').join('\n'), muted: true));
  return blocks;
}

PrintJob calculationJob(AppLocalizations l, JsonMap calc) {
  final title = '${calc['title'] ?? ''}'.trim();
  final source = '${calc['scriptSource'] ?? ''}'.trim();
  return PrintJob(
    title: title.isEmpty ? l.printCalculation : title,
    sections: [
      PrintSection(l.printResults, calculationBlocks(l, calc)),
      if (source.isNotEmpty) PrintSection(l.printScript, [PrintHeading(l.printScript), PrintText(source, mono: true)]),
    ],
  );
}

/// "nearestCity" / "nearest_city" → "Nearest city".
String humanizeKey(String key) {
  final s = key
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]!.toLowerCase()}')
      .replaceAll('_', ' ')
      .trim();
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// One value the way a reader would write it: longitudes as zodiac degrees,
/// Julian Days as dates, long decimals shortened.
String printValue(AppLocalizations l, String key, Object? v) {
  final k = key.toLowerCase();
  if (v is bool) return v ? '✓' : '';
  if (v is int) return k.endsWith('jd') || k.startsWith('jd') ? formatJdLocal(v.toDouble(), weekday: false) : '$v';
  if (v is double) {
    if ((k.endsWith('jd') || k.startsWith('jd') || k.endsWith('jdut') || k.endsWith('jd_ut')) && v > 1e6) {
      return formatJdLocal(v, weekday: false);
    }
    if (RegExp(r'(^lon$|longitude|londeg$|_lon$|^lon_)').hasMatch(k) && v >= 0 && v < 360 && !k.contains('geo')) {
      return formatSignDms(v);
    }
    if (k.contains('orb')) return formatOrb(v);
    return v == v.roundToDouble() && v.abs() < 1e9 ? '${v.round()}' : v.toStringAsFixed(v.abs() < 1 ? 4 : 2);
  }
  if (v is List) return v.where((e) => e is! Map && e is! List).map((e) => printValue(l, key, e)).join(', ');
  if (v is Map) return v.entries.where((e) => e.value is! Map && e.value is! List).map((e) => '${humanizeKey('${e.key}')}: ${printValue(l, '${e.key}', e.value)}').join(', ');
  final s = '${v ?? ''}';
  return RegExp(r'^\d{4}-\d\d-\d\dT').hasMatch(s) ? _utcText(s) : localizeAstroPhrase(l, s);
}

/// Any result of the engine as facts, tables and headings, for pages with no
/// layout of their own.
List<PrintBlock> dataBlocks(AppLocalizations l, JsonMap data, {int depth = 0}) {
  bool scalar(Object? v) => v is! Map && v is! List;
  final out = <PrintBlock>[];
  final facts = [
    for (final e in data.entries)
      if (e.key != 'op' && scalar(e.value) && e.value != null && '${e.value}'.isNotEmpty && e.value != false && '${e.value}'.length <= 160)
        (humanizeKey(e.key), printValue(l, e.key, e.value)),
  ];
  if (facts.isNotEmpty) out.add(PrintFacts(facts));
  for (final e in data.entries) {
    final v = e.value, title = humanizeKey(e.key);
    if (v is String && v.length > 160) {
      out..add(PrintHeading(title))..add(PrintText(v));
    } else if (v is List && v.isNotEmpty) {
      if (v.every(scalar)) {
        out..add(PrintHeading(title))..add(PrintText(v.map((x) => printValue(l, e.key, x)).join(', ')));
        continue;
      }
      final rows = asMapList(v);
      if (rows.isEmpty) continue;
      final keys = <String>[
        for (final k in {for (final r in rows) ...r.keys})
          if (rows.any((r) => r[k] != null && printValue(l, k, r[k]).isNotEmpty)) k,
      ];
      out
        ..add(PrintHeading(title))
        ..add(PrintTable([for (final k in keys) humanizeKey(k)], [for (final r in rows) [for (final k in keys) r[k] == null ? '' : printValue(l, k, r[k])]]));
    } else if (v is Map && v.isNotEmpty && depth < 4) {
      final inner = dataBlocks(l, v.cast<String, dynamic>(), depth: depth + 1);
      if (inner.isNotEmpty) {
        out..add(PrintHeading(title))..addAll(inner);
      }
    }
  }
  return out;
}

PrintJob dataJob(AppLocalizations l, {required String title, String subtitle = '', required JsonMap data, bool landscape = false}) =>
    PrintJob(title: title, subtitle: subtitle, landscape: landscape, sections: [PrintSection(l.printResults, dataBlocks(l, data))]);

String _text(Object? v) => '${v ?? ''}'.trim();

PrintJob yearEphemerisJob(AppLocalizations l, JsonMap data, {required String title}) {
  final annual = asMapList(data['annualBodies']);
  return PrintJob(title: title, subtitle: _text(data['zodiacMode']), sections: [
    if (annual.isNotEmpty)
      PrintSection(l.printYearSigns, [
        PrintHeading(l.printYearSigns),
        PrintTable([l.toolObsBody, l.toolObsSign, l.printStartUtc, l.printEndUtc], [
          for (final b in annual)
            for (final r in asMapList(b['signResidencies']))
              [_withGlyph(l, b['name']), _name(l, r['signName']), _utcText(r['entryUtc']), _utcText(r['exitUtc'])],
        ]),
      ]),
    for (final m in asMapList(data['months']))
      if (asMapList(m['events']).isNotEmpty)
        PrintSection('${m['monthName'] ?? m['month']}', [
          PrintHeading('${m['monthName'] ?? m['month']}'),
          PrintTable([l.printDateUtc, l.caseCreateRoleEvent, l.printColDetails], [
            for (final e in asMapList(m['events']))
              [
                _utcText(e['utcDate']),
                localizeAstroPhrase(l, '${e['title'] ?? ''}'),
                localizeAstroPhrase(l, '${e['detail'] ?? ''}'),
              ],
          ]),
        ]),
  ]);
}

/// A list of dated events (sky calendar, lunations, pattern search).
PrintJob eventsJob(AppLocalizations l,
        {required String title, String subtitle = '', required List<List<String>> rows, required List<String> columns, List<(String, String)> facts = const []}) =>
    PrintJob(title: title, subtitle: subtitle, sections: [
      PrintSection(l.printResults, rows.isEmpty ? const [] : [PrintFacts(facts), PrintTable(columns, rows)]),
    ]);

// ------------------------------------------------------------------- cases

/// Everything in a case. The largest parts start switched off.
Future<PrintJob> caseJob(AppLocalizations l, JsonMap data, String caseId) async {
  final charts = asMapList(data['charts']), media = asMapList(data['media']);
  final locked = PrintText(l.printLocked, muted: true);
  return PrintJob(
    title: _text(data['title']),
    subtitle: _text(data['summary'] ?? data['description']),
    sections: [
      if (asMapList(data['familyLinks']).isNotEmpty) ...await familySections(l, data, caseId),
      for (final ch in charts)
        PrintSection(
          '${ch['label'] ?? ''}'.trim(),
          [
            PrintHeading('${ch['label'] ?? ''}'.trim()),
            if (ch['isLocked'] == true)
              locked
            else
              for (final s in await savedChartSections(l, ch, caseId: caseId, media: media))
                if (s.included) ...s.blocks,
          ],
          startsPage: true,
        ),
      if (asMapList(data['notes']).isNotEmpty)
        PrintSection(l.caseWorkspaceNotesTab, [
          for (final n in asMapList(data['notes'])) ...[
            PrintHeading('${n['title'] ?? ''}'.trim().ifEmpty(l.caseWorkspaceNotesTab)),
            n['isLocked'] == true ? locked : PrintText(plainNoteText('${n['content'] ?? ''}')),
          ],
        ], startsPage: true),
      for (final s in asMapList(data['sheets'])) PrintSection('${s['title'] ?? ''}', sheetBlocks(l, s)),
      for (final c in asMapList(data['calculations']))
        PrintSection('${c['title'] ?? l.printCalculation}', [
          PrintHeading('${c['title'] ?? l.printCalculation}'),
          if (c['isLocked'] == true) locked else ...calculationBlocks(l, c),
        ]),
    ],
  );
}

List<PrintBlock> sheetBlocks(AppLocalizations l, JsonMap s) => [
      PrintHeading('${s['title'] ?? ''}'),
      if (s['isLocked'] == true)
        PrintText(l.printLocked, muted: true)
      else
        PrintTable(
          [for (final c in (s['columns'] as List? ?? const [])) c is Map ? '${c['label'] ?? c['name'] ?? c['title'] ?? ''}' : '$c'],
          [
            for (final r in (s['rows'] as List? ?? const []))
              if (r is List) [for (final v in r) '${v ?? ''}'] else if (r is Map) [for (final v in (r['cells'] as List? ?? r.values)) '${v ?? ''}'],
          ],
        ),
    ];

/// Notes are Markdown; on paper the marks are noise.
String plainNoteText(String md) => md
    .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]*)\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'^#{1,6}\s+', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
    .replaceAllMapped(RegExp(r'(\*\*|__|`)(.+?)\1'), (m) => m[2]!);
