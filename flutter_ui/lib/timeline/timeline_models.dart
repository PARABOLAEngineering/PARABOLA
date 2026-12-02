import 'dart:math' as math;
import 'dart:ui' show Color;

import '../models/case_categories.dart';
import '../ffi_bridge.dart';
import '../utils/civil_time.dart' show readDateTimeText;

/// Conservative DE441 ephemeris bounds (`~13,199 BCE .. ~17,191 CE`).
const double kDe441MinJd = -3026600.0;
const double kDe441MaxJd = 7929100.0;
const double kDefaultLifeSpanYears = 120.0;
const double kDefaultRollingTransitHalfYears = 5.0;

/// Quick timeline span presets `(code, spanDays)`.
const List<({String code, double days})> kQuickTimelineSpans = [
  (code: '24H', days: 1.0),
  (code: '7D', days: 7.0),
  (code: '1M', days: 30.4368),
  (code: '1Y', days: 365.25),
  (code: '10Y', days: 3652.5),
  (code: '100Y', days: 36525.0),
  (code: '1000Y', days: 365250.0),
  (code: 'ALL', days: kDe441MaxJd - kDe441MinJd),
];

/// Formats a Julian Date (proleptic Gregorian, incl. negative / BCE years) cleanly.
String deepTimeJdToDisplayUtc(double jdUt) {
  final roundedJd = jdUt + 0.5 / 1440.0;
  final z = (roundedJd + 0.5).floor();
  final f = (roundedJd + 0.5) - z;
  var a = z;
  if (z >= 2299161) {
    final alpha = ((z - 1867216.25) / 36524.25).floor();
    a = z + 1 + alpha - (alpha ~/ 4);
  }
  final b = a + 1524;
  final c = ((b - 122.1) / 365.25).floor();
  final d = (365.25 * c).floor();
  final e = ((b - d) / 30.6001).floor();

  final day = b - d - (30.6001 * e).floor();
  final month = e < 14 ? e - 1 : e - 13;
  final year = month > 2 ? c - 4716 : c - 4715;
  final totalMinutes = (f.clamp(0.0, 0.999999) * 1440.0).floor();
  final hour = (totalMinutes ~/ 60).clamp(0, 23);
  final minute = totalMinutes % 60;

  final yrStr =
      year >= 1 ? year.toString().padLeft(4, '0') : '${1 - year} BCE';
  return '$yrStr-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')} '
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')} UTC';
}

double _gregorianToJdPureDart(int astroYear, int month, int day, [double hour = 0.0]) {
  var y = astroYear;
  var m = month.clamp(1, 12);
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100.0).floor();
  final b = 2 - a + (a / 4.0).floor();
  return (365.25 * (y + 4716)).floor() +
      (30.6001 * (m + 1)).floor() +
      day +
      hour / 24.0 +
      b -
      1524.5;
}

/// Parses ISO dates, `"now"`, `"J2000"`, `"JD 2451545.0"`, `"500 BCE"`,
/// `"-44-03-15"`, or plain years into a Julian Date (using Rust DE441 parser
/// when native FFI is available, with pure-Dart fallback).
///
/// Everyday text ("Dec 2 2026 6pm", "tomorrow noon", "14/7/98") is read as
/// wall-clock time at [lat]/[lon] (or [timezone]), else the device's zone.
double parseFlexibleTimelineInputToJd(String raw,
    {double? lat, double? lon, String? timezone, bool everyday = true}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('Enter a date, year, or Julian Day.');
  }
  // Internal callers (everyday: false) keep the astronomical UT reading.
  final reading = everyday
      ? readDateTimeText(trimmed, lat: lat, lon: lon, timezone: timezone)
      : null;
  if (reading != null) return reading.jdUt;
  if (ParabolaBridge.isAvailable) {
    final res = ParabolaBridge().parseTimelineDate(trimmed);
    if (res != null) return res.jdUt;
  }
  final lower = trimmed.toLowerCase();
  if (lower == 'now' || lower == 'today' || lower == 'current') {
    return nowUtcJd();
  }
  if (lower == 'j2000' || lower == 'j2000.0') {
    return 2451545.0;
  }
  if (lower.startsWith('jd:') || lower.startsWith('jd ')) {
    return double.parse(trimmed.substring(3).trim());
  }
  final asNum = double.tryParse(trimmed);
  if (asNum != null &&
      ((trimmed.contains('.') && asNum.abs() >= 10000.0) ||
          asNum.abs() >= 100000.0)) {
    return asNum;
  }
  if (lower.endsWith('bce') ||
      lower.endsWith('bc') ||
      lower.endsWith('ce') ||
      lower.endsWith('ad')) {
    final isBce = lower.endsWith('bce') || lower.endsWith('bc');
    final core = trimmed.replaceAll(RegExp(r'[a-zA-Z\s]+$'), '').trim();
    final parts = core.split(RegExp(r'[-/]'));
    final yr = int.parse(parts[0]);
    final astroYr = isBce ? 1 - yr : yr;
    final mo = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
    final dy = parts.length > 2 ? int.tryParse(parts[2]) ?? 1 : 1;
    return _gregorianToJdPureDart(astroYr, mo, dy);
  }
  final splitDt = trimmed.split(RegExp(r'[Tt\s]+'));
  final dateStr = splitDt[0];
  final neg = dateStr.startsWith('-');
  final dParts = (neg ? dateStr.substring(1) : dateStr).split('-');
  final yr = (neg ? -1 : 1) * int.parse(dParts[0]);
  final mo = dParts.length > 1 ? int.parse(dParts[1]) : 1;
  final dy = dParts.length > 2 ? int.parse(dParts[2]) : 1;
  var hr = 0.0;
  if (splitDt.length > 1) {
    final tStr = splitDt[1].replaceAll(RegExp(r'[Zz]$'), '');
    final tParts = tStr.split(':');
    final hh = double.tryParse(tParts[0]) ?? 0.0;
    final mm = tParts.length > 1 ? (double.tryParse(tParts[1]) ?? 0.0) : 0.0;
    final ss = tParts.length > 2 ? (double.tryParse(tParts[2]) ?? 0.0) : 0.0;
    hr = hh + mm / 60.0 + ss / 3600.0;
  }
  return _gregorianToJdPureDart(yr, mo, dy, hr);
}

Map<String, dynamic> decoratePlanetMapForWheel(Map<String, dynamic> raw) {
  final p = Map<String, dynamic>.from(raw);
  final name = (p['name'] as String?) ?? '?';
  final lon = (p['lon'] as num?)?.toDouble() ?? 0.0;
  final deg = (p['deg'] as num?)?.toInt() ?? (lon % 30.0).floor();
  final min =
      (p['min'] as num?)?.toInt() ?? (((lon % 30.0) - deg) * 60.0).floor();
  final sec = (p['sec'] as num?)?.toInt() ?? 0;
  final signName = (p['signName'] as String?) ?? kSignNames[(lon ~/ 30) % 12];
  p['glyph'] = (p['glyph'] as String?) ?? bodyGlyph(name);
  p['formatted'] = (p['formatted'] as String?) ??
      '${deg.toString().padLeft(2, '0')}°${min.toString().padLeft(2, '0')}\'${sec.toString().padLeft(2, '0')}" $signName';
  p['angle'] = (lon + 180.0) % 360.0;
  return p;
}

class TimelineChapterModel {
  final String id;
  final double jdUt;
  final double progress;
  final String displayUtc;
  final String title;
  final String category;
  final String glyph;
  final String? lensId;

  const TimelineChapterModel({
    required this.id,
    required this.jdUt,
    required this.progress,
    required this.displayUtc,
    required this.title,
    required this.category,
    required this.glyph,
    this.lensId,
  });

  factory TimelineChapterModel.fromWire(Map<String, dynamic> j) =>
      TimelineChapterModel(
        id: (j['id'] as String?) ?? '',
        jdUt: (j['jdUt'] as num?)?.toDouble() ?? 2451545.0,
        progress: ((j['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
        displayUtc: (j['displayUtc'] as String?) ?? '',
        title: (j['title'] as String?) ?? 'Chapter',
        category: (j['category'] as String?) ?? 'custom',
        glyph: (j['glyph'] as String?) ?? '✶',
        lensId: j['lensId'] as String?,
      );

  Map<String, dynamic> toWire() => {
        'id': id,
        'jdUt': jdUt,
        'progress': progress,
        'displayUtc': displayUtc,
        'title': title,
        'category': category,
        'glyph': glyph,
        if (lensId != null) 'lensId': lensId,
      };
}

class TimelineActivityTrackModel {
  final String id;
  final String label;
  final String shortLabel;
  final String symbol;
  final String tradition;
  final String colorHex;
  final String description;
  final List<double> scores;
  final List<String?> labels;
  final List<int> peakIndices;
  final List<TimelineChapterModel> chapters;
  final String? kbSlug;

  const TimelineActivityTrackModel({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.symbol,
    required this.tradition,
    required this.colorHex,
    required this.description,
    required this.scores,
    required this.labels,
    required this.peakIndices,
    required this.chapters,
    this.kbSlug,
  });

  Color get color {
    final clean = colorHex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final v = int.tryParse(clean, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    } else if (clean.length == 8) {
      final v = int.tryParse(clean, radix: 16);
      if (v != null) return Color(v);
    }
    return const Color(0xFF38BDF8);
  }

  factory TimelineActivityTrackModel.fromWire(Map<String, dynamic> j) =>
      TimelineActivityTrackModel(
        id: (j['id'] as String?) ?? 'transits',
        label: (j['label'] as String?) ?? 'Peak Activity',
        shortLabel: (j['shortLabel'] as String?) ?? 'Track',
        symbol: (j['symbol'] as String?) ?? '✶',
        tradition: (j['tradition'] as String?) ?? 'modern',
        colorHex: (j['colorHex'] as String?) ?? '#38BDF8',
        description: (j['description'] as String?) ?? '',
        scores: ((j['scores'] as List?) ?? const [])
            .map((e) => ((e as num).toDouble()).clamp(0.0, 1.0))
            .toList(),
        labels: ((j['labels'] as List?) ?? const [])
            .map((e) => e?.toString())
            .toList(),
        peakIndices: ((j['peakIndices'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        chapters: ((j['chapters'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => TimelineChapterModel.fromWire(m.cast<String, dynamic>()))
            .toList(),
        kbSlug: j['kbSlug'] as String?,
      );
}

class TimelineReferenceChartModel {
  final String id;
  final String label;
  final double jdUt;
  final bool hasLocation;
  final double lat;
  final double lon;
  final String hsys;

  const TimelineReferenceChartModel({
    required this.id,
    required this.label,
    required this.jdUt,
    this.hasLocation = true,
    this.lat = 51.4779,
    this.lon = -0.0015,
    this.hsys = 'W',
  });

  factory TimelineReferenceChartModel.fromWire(Map<String, dynamic> j) =>
      TimelineReferenceChartModel(
        id: (j['id'] as String?) ?? 'chart',
        label: (j['label'] as String?) ?? 'Base Chart',
        jdUt: (j['jdUt'] as num?)?.toDouble() ?? 2451545.0,
        hasLocation: j['hasLocation'] != false,
        lat: (j['lat'] as num?)?.toDouble() ?? 51.4779,
        lon: (j['lon'] as num?)?.toDouble() ?? -0.0015,
        hsys: (j['hsys'] as String?) ?? 'W',
      );

  Map<String, dynamic> toWire() => {
        'id': id,
        'label': label,
        'jdUt': jdUt,
        'hasLocation': hasLocation,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
      };
}

class TimelineReferenceRingModel {
  final String id;
  final String label;
  final double jdUt;
  final bool hasHouses;
  final double asc;
  final double mc;
  final List<double> cusps;
  final List<Map<String, dynamic>> planets;

  const TimelineReferenceRingModel({
    required this.id,
    required this.label,
    required this.jdUt,
    required this.hasHouses,
    required this.asc,
    required this.mc,
    required this.cusps,
    required this.planets,
  });

  factory TimelineReferenceRingModel.fromWire(Map<String, dynamic> j) =>
      TimelineReferenceRingModel(
        id: (j['id'] as String?) ?? 'ring',
        label: (j['label'] as String?) ?? 'Chart',
        jdUt: (j['jdUt'] as num?)?.toDouble() ?? 2451545.0,
        hasHouses: j['hasHouses'] == true,
        asc: (j['asc'] as num?)?.toDouble() ?? 0.0,
        mc: (j['mc'] as num?)?.toDouble() ?? 0.0,
        cusps: ((j['cusps'] as List?) ?? const [])
            .map((e) => (e as num).toDouble())
            .toList(),
        planets: ((j['planets'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => decoratePlanetMapForWheel(m.cast<String, dynamic>()))
            .toList(),
      );
}

class TimelineSpecModel {
  final String? title;
  final double jdStartUt;
  final double jdEndUt;
  final bool hasLocation;
  final double lat;
  final double lon;
  final String? locationName;
  final String hsys;
  final int? siderealAyanamsa;
  final Map<String, dynamic>? siderealConfig;
  final List<int> bodyIds;
  final double? referenceJdUt;
  final List<TimelineReferenceChartModel> referenceCharts;
  final String? activityMode;
  final int keyframeCount;
  final List<TimelineChapterModel> customChapters;

  const TimelineSpecModel({
    this.title,
    required this.jdStartUt,
    required this.jdEndUt,
    this.hasLocation = true,
    this.lat = 51.4779,
    this.lon = -0.0015,
    this.locationName = 'Greenwich, UK',
    this.hsys = 'W',
    this.siderealAyanamsa,
    this.siderealConfig,
    this.bodyIds = const [],
    this.referenceJdUt,
    this.referenceCharts = const [],
    this.activityMode,
    this.keyframeCount = 129,
    this.customChapters = const [],
  });

  double get spanDays => math.max(1.0 / 1440.0, jdEndUt - jdStartUt);

  factory TimelineSpecModel.fromWire(Map<String, dynamic> j) =>
      TimelineSpecModel(
        title: j['title'] as String?,
        jdStartUt: (j['jdStartUt'] as num?)?.toDouble() ?? 2451545.0,
        jdEndUt: (j['jdEndUt'] as num?)?.toDouble() ?? 2451910.25,
        hasLocation: j['hasLocation'] != false,
        lat: (j['lat'] as num?)?.toDouble() ?? 51.4779,
        lon: (j['lon'] as num?)?.toDouble() ?? -0.0015,
        locationName: j['locationName'] as String?,
        hsys: (j['hsys'] as String?) ?? 'W',
        siderealAyanamsa: (j['siderealAyanamsa'] as num?)?.toInt(),
        siderealConfig: (j['siderealConfig'] as Map?)?.cast<String, dynamic>(),
        bodyIds: ((j['bodyIds'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        referenceJdUt: (j['referenceJdUt'] as num?)?.toDouble(),
        referenceCharts: ((j['referenceCharts'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                TimelineReferenceChartModel.fromWire(m.cast<String, dynamic>()))
            .toList(),
        activityMode: j['activityMode'] as String?,
        keyframeCount: (j['keyframeCount'] as num?)?.toInt() ?? 129,
        customChapters: ((j['customChapters'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => TimelineChapterModel.fromWire(m.cast<String, dynamic>()))
            .toList(),
      );

  Map<String, dynamic> toWire() => {
        'title': ?title,
        'jdStartUt': jdStartUt,
        'jdEndUt': jdEndUt,
        'hasLocation': hasLocation,
        'lat': lat,
        'lon': lon,
        'locationName': ?locationName,
        'hsys': hsys,
        'siderealAyanamsa': ?siderealAyanamsa,
        'siderealConfig': ?siderealConfig,
        if (bodyIds.isNotEmpty) 'bodyIds': bodyIds,
        'referenceJdUt': ?referenceJdUt,
        if (referenceCharts.isNotEmpty)
          'referenceCharts': referenceCharts.map((r) => r.toWire()).toList(),
        'activityMode': ?activityMode,
        'keyframeCount': keyframeCount,
        if (customChapters.isNotEmpty)
          'customChapters': customChapters.map((c) => c.toWire()).toList(),
      };

  TimelineSpecModel copyWith({
    String? title,
    double? jdStartUt,
    double? jdEndUt,
    bool? hasLocation,
    double? lat,
    double? lon,
    String? locationName,
    String? hsys,
    int? siderealAyanamsa,
    bool clearAyanamsa = false,
    Map<String, dynamic>? siderealConfig,
    bool clearSiderealConfig = false,
    List<int>? bodyIds,
    double? referenceJdUt,
    bool clearReferenceJd = false,
    List<TimelineReferenceChartModel>? referenceCharts,
    String? activityMode,
    bool clearActivityMode = false,
    int? keyframeCount,
    List<TimelineChapterModel>? customChapters,
  }) =>
      TimelineSpecModel(
        title: title ?? this.title,
        jdStartUt: jdStartUt ?? this.jdStartUt,
        jdEndUt: jdEndUt ?? this.jdEndUt,
        hasLocation: hasLocation ?? this.hasLocation,
        lat: lat ?? this.lat,
        lon: lon ?? this.lon,
        locationName: locationName ?? this.locationName,
        hsys: hsys ?? this.hsys,
        siderealAyanamsa:
            clearAyanamsa ? null : (siderealAyanamsa ?? this.siderealAyanamsa),
        siderealConfig:
            clearSiderealConfig ? null : (siderealConfig ?? this.siderealConfig),
        bodyIds: bodyIds ?? this.bodyIds,
        referenceJdUt:
            clearReferenceJd ? null : (referenceJdUt ?? this.referenceJdUt),
        referenceCharts: referenceCharts ?? this.referenceCharts,
        activityMode:
            clearActivityMode ? null : (activityMode ?? this.activityMode),
        keyframeCount: keyframeCount ?? this.keyframeCount,
        customChapters: customChapters ?? this.customChapters,
      );
}

class TimelineKeyframeModel {
  final int index;
  final double progress;
  final double jdUt;
  final String displayUtc;
  final String sunSign;
  final String moonSign;
  final double moonPhaseAngle;
  final double tightAspectScore;
  final double activityScore;
  final double activityNormalized;
  final String? activityLabel;
  final bool isActivityPeak;
  final int retrogradeCount;

  const TimelineKeyframeModel({
    required this.index,
    required this.progress,
    required this.jdUt,
    required this.displayUtc,
    required this.sunSign,
    required this.moonSign,
    required this.moonPhaseAngle,
    required this.tightAspectScore,
    this.activityScore = 0.0,
    double? activityNormalized,
    this.activityLabel,
    this.isActivityPeak = false,
    required this.retrogradeCount,
  }) : activityNormalized = activityNormalized ?? tightAspectScore;

  factory TimelineKeyframeModel.fromWire(Map<String, dynamic> j) {
    final tight =
        ((j['tightAspectScore'] as num?)?.toDouble() ?? 0.25).clamp(0.0, 1.0);
    final rawNorm = (j['activityNormalized'] as num?)?.toDouble();
    return TimelineKeyframeModel(
      index: (j['index'] as num?)?.toInt() ?? 0,
      progress: ((j['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      jdUt: (j['jdUt'] as num?)?.toDouble() ?? 2451545.0,
      displayUtc: (j['displayUtc'] as String?) ?? '',
      sunSign: (j['sunSign'] as String?) ?? 'Capricorn',
      moonSign: (j['moonSign'] as String?) ?? 'Scorpio',
      moonPhaseAngle: (j['moonPhaseAngle'] as num?)?.toDouble() ?? 0.0,
      tightAspectScore: tight,
      activityScore: (j['activityScore'] as num?)?.toDouble() ?? tight,
      activityNormalized: (rawNorm ?? tight).clamp(0.0, 1.0),
      activityLabel: j['activityLabel'] as String?,
      isActivityPeak: j['isActivityPeak'] == true,
      retrogradeCount: (j['retrogradeCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class TimelineManifestModel {
  final TimelineSpecModel spec;
  final double spanDays;
  final String spanHumanLabel;
  final String startDisplayUtc;
  final String endDisplayUtc;
  final List<Map<String, dynamic>> referencePlanets;
  final List<TimelineReferenceRingModel> referenceRings;
  final String activityMode;
  final double peakActivityScore;
  final double ephemerisMinJd;
  final double ephemerisMaxJd;
  final List<TimelineKeyframeModel> keyframes;
  final List<TimelineChapterModel> chapters;
  final List<TimelineActivityTrackModel> activityTracks;

  const TimelineManifestModel({
    required this.spec,
    required this.spanDays,
    required this.spanHumanLabel,
    required this.startDisplayUtc,
    required this.endDisplayUtc,
    required this.referencePlanets,
    this.referenceRings = const [],
    this.activityMode = 'mundane',
    this.peakActivityScore = 1.0,
    this.ephemerisMinJd = kDe441MinJd,
    this.ephemerisMaxJd = kDe441MaxJd,
    required this.keyframes,
    required this.chapters,
    this.activityTracks = const [],
  });

  factory TimelineManifestModel.fromWire(Map<String, dynamic> j) {
    final specMap = (j['spec'] as Map?)?.cast<String, dynamic>() ?? const {};
    return TimelineManifestModel(
      spec: TimelineSpecModel.fromWire(specMap),
      spanDays: (j['spanDays'] as num?)?.toDouble() ?? 365.25,
      spanHumanLabel: (j['spanHumanLabel'] as String?) ?? '1.0 years',
      startDisplayUtc: (j['startDisplayUtc'] as String?) ?? '',
      endDisplayUtc: (j['endDisplayUtc'] as String?) ?? '',
      referencePlanets: ((j['referencePlanets'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => decoratePlanetMapForWheel(m.cast<String, dynamic>()))
          .toList(),
      referenceRings: ((j['referenceRings'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) =>
              TimelineReferenceRingModel.fromWire(m.cast<String, dynamic>()))
          .toList(),
      activityMode: (j['activityMode'] as String?) ?? 'mundane',
      peakActivityScore:
          (j['peakActivityScore'] as num?)?.toDouble() ?? 1.0,
      ephemerisMinJd:
          (j['ephemerisMinJd'] as num?)?.toDouble() ?? kDe441MinJd,
      ephemerisMaxJd:
          (j['ephemerisMaxJd'] as num?)?.toDouble() ?? kDe441MaxJd,
      keyframes: ((j['keyframes'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => TimelineKeyframeModel.fromWire(m.cast<String, dynamic>()))
          .toList(),
      chapters: ((j['chapters'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => TimelineChapterModel.fromWire(m.cast<String, dynamic>()))
          .toList(),
      activityTracks: ((j['activityTracks'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) =>
              TimelineActivityTrackModel.fromWire(m.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class TimelineFrameModel {
  final double jdUt;
  final double progress;
  final String displayUtc;
  final String zodiacMode;
  final double ayanamsaDeg;
  final String ephemerisSource;
  final bool hasLocation;
  final bool hasHouses;
  final String locationName;
  final double lat;
  final double lon;
  final String hsys;
  final bool isDayChart;
  final double asc;
  final double mc;
  final double dsc;
  final double ic;
  final double armc;
  final double vertex;
  final List<double> cusps;
  final List<Map<String, dynamic>> planets;
  final List<Map<String, dynamic>> lots;
  final List<Map<String, dynamic>> aspects;
  final List<Map<String, dynamic>> crossAspects;
  final String moonPhaseName;
  final double moonPhaseAngle;
  final double activityScore;
  final String? activityLabel;
  final String? activeChapterTitle;

  const TimelineFrameModel({
    required this.jdUt,
    required this.progress,
    required this.displayUtc,
    required this.zodiacMode,
    required this.ayanamsaDeg,
    required this.ephemerisSource,
    required this.hasLocation,
    required this.hasHouses,
    required this.locationName,
    required this.lat,
    required this.lon,
    required this.hsys,
    required this.isDayChart,
    required this.asc,
    required this.mc,
    required this.dsc,
    required this.ic,
    this.armc = 0.0,
    this.vertex = 0.0,
    required this.cusps,
    required this.planets,
    required this.lots,
    required this.aspects,
    required this.crossAspects,
    required this.moonPhaseName,
    required this.moonPhaseAngle,
    this.activityScore = 0.0,
    this.activityLabel,
    this.activeChapterTitle,
  });

  factory TimelineFrameModel.fromWire(Map<String, dynamic> j) =>
      TimelineFrameModel(
        jdUt: (j['jdUt'] as num?)?.toDouble() ?? 2451545.0,
        progress: ((j['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
        displayUtc: (j['displayUtc'] as String?) ?? '',
        zodiacMode: (j['zodiacMode'] as String?) ?? 'Tropical',
        ayanamsaDeg: (j['ayanamsaDeg'] as num?)?.toDouble() ?? 0.0,
        ephemerisSource: (j['ephemerisSource'] as String?) ?? 'Laminar One',
        hasLocation: j['hasLocation'] != false,
        hasHouses: j['hasHouses'] == true,
        locationName: (j['locationName'] as String?) ?? 'Geocentric Sky',
        lat: (j['lat'] as num?)?.toDouble() ?? 0.0,
        lon: (j['lon'] as num?)?.toDouble() ?? 0.0,
        hsys: (j['hsys'] as String?) ?? 'W',
        isDayChart: j['isDayChart'] != false,
        asc: (j['asc'] as num?)?.toDouble() ?? 0.0,
        mc: (j['mc'] as num?)?.toDouble() ?? 0.0,
        dsc: (j['dsc'] as num?)?.toDouble() ?? 180.0,
        ic: (j['ic'] as num?)?.toDouble() ?? 180.0,
        armc: (j['armc'] as num?)?.toDouble() ?? 0.0,
        vertex: (j['vertex'] as num?)?.toDouble() ?? 0.0,
        cusps: ((j['cusps'] as List?) ?? const [])
            .map((e) => (e as num).toDouble())
            .toList(),
        planets: ((j['planets'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => decoratePlanetMapForWheel(m.cast<String, dynamic>()))
            .toList(),
        lots: ((j['lots'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList(),
        aspects: ((j['aspects'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList(),
        crossAspects: ((j['crossAspects'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList(),
        moonPhaseName: (j['moonPhaseName'] as String?) ?? 'Moon',
        moonPhaseAngle: (j['moonPhaseAngle'] as num?)?.toDouble() ?? 0.0,
        activityScore: (j['activityScore'] as num?)?.toDouble() ?? 0.0,
        activityLabel: j['activityLabel'] as String?,
        activeChapterTitle: j['activeChapterTitle'] as String?,
      );
}

({
  TimelineSpecModel spec,
  double initialJd,
  bool defaultBiwheelMode,
  String contextKind,
}) buildSmartChartTimelineSpec({
  required double baseJdUt,
  String? chartType,
  String? caseCategory,
  bool hasLocation = true,
  bool hasHouses = true,
  bool isLiveSky = false,
  String? caseId,
  double lat = 51.4779,
  double lon = -0.0015,
  String? locationName,
  String hsys = 'W',
  int? siderealAyanamsa,
  Map<String, dynamic>? siderealConfig,
  double lifeSpanYears = kDefaultLifeSpanYears,
  List<TimelineReferenceChartModel> referenceCharts = const [],
  String? label,
  // Opens the transit horizon at this moment (e.g. an alert's exact time).
  double? focusJd,
}) {
  final normType = (chartType ?? '').trim().toLowerCase();
  final normCase = (caseCategory ?? '').trim().toLowerCase();
  final isNatalContext = !isLiveSky &&
      hasLocation &&
      hasHouses &&
      (normType == 'natal' ||
          normType == 'partner' ||
          (isPersonLikeCategory(normCase) && normType.isEmpty));

  final effectiveRefs = referenceCharts.isNotEmpty
      ? referenceCharts
      : ((caseId != null || isNatalContext)
          ? [
              TimelineReferenceChartModel(
                id: 'base',
                label: (label != null && label.trim().isNotEmpty)
                    ? label.trim()
                    : 'Base Chart',
                jdUt: baseJdUt,
                hasLocation: hasLocation && hasHouses,
                lat: lat,
                lon: lon,
                hsys: hsys,
              ),
            ]
          : const <TimelineReferenceChartModel>[]);

  if (isNatalContext) {
    final nowJd = nowUtcJd();
    final centerJd = focusJd ??
        ((nowJd - baseJdUt).abs() <= 150.0 * 365.25 ? nowJd : baseJdUt);
    final halfDays = kDefaultRollingTransitHalfYears * 365.25;
    final jdStart =
        (centerJd - halfDays).clamp(kDe441MinJd, kDe441MaxJd - 365.25);
    final jdEnd = (centerJd + halfDays).clamp(jdStart + 30.0, kDe441MaxJd);
    final halfRound = kDefaultRollingTransitHalfYears.round();

    return (
      spec: TimelineSpecModel(
        title: 'Transit Horizon (±${halfRound}Y)',
        jdStartUt: jdStart,
        jdEndUt: jdEnd,
        hasLocation: hasLocation,
        lat: lat,
        lon: lon,
        locationName: locationName,
        hsys: hsys,
        siderealAyanamsa: siderealAyanamsa,
        siderealConfig: siderealConfig,
        referenceJdUt: baseJdUt,
        referenceCharts: effectiveRefs,
        activityMode: 'transits',
        keyframeCount: 161,
      ),
      initialJd: centerJd.clamp(jdStart, jdEnd),
      defaultBiwheelMode: true,
      contextKind: 'rolling_transits',
    );
  }

  final hasExplicitBiwheelCase =
      (caseId != null && effectiveRefs.isNotEmpty) ||
          ((normType == 'natal' || normType == 'partner') && !isLiveSky);

  return (
    spec: TimelineSpecModel(
      title: 'Full DE441 Ephemeris (~30,000 Years)',
      jdStartUt: kDe441MinJd,
      jdEndUt: kDe441MaxJd,
      hasLocation: hasLocation,
      lat: lat,
      lon: lon,
      locationName: locationName,
      hsys: hsys,
      siderealAyanamsa: siderealAyanamsa,
      siderealConfig: siderealConfig,
      referenceJdUt: hasExplicitBiwheelCase ? baseJdUt : null,
      referenceCharts: hasExplicitBiwheelCase ? effectiveRefs : const [],
      activityMode: hasExplicitBiwheelCase ? 'transits' : 'mundane',
      keyframeCount: 209,
    ),
    initialJd: baseJdUt.clamp(kDe441MinJd, kDe441MaxJd),
    defaultBiwheelMode: hasExplicitBiwheelCase,
    contextKind: 'full_ephemeris',
  );
}
