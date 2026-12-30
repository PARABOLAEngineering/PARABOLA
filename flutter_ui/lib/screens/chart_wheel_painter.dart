import 'package:flutter/foundation.dart' show listEquals, mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'dart:math' as math;
import '../accessibility/astro_semantics.dart';
import '../chart/glyph_assets.dart';
import '../chart/glyph_emoji_pack.dart';
import '../chart/glyph_style.dart';
import '../data/zodiac_kb_catalog.dart' show mansionIndexFor, zodiacCatalogJson;
import '../planetarium/actual_sky_frame.dart' show EclipticSpan;
import '../theme.dart';
import '../utils/astro_symbols.dart' show bodyGlyph, appL10n;
import '../ffi_bridge.dart' show kSignGlyphs;
import '../widgets/nakshatra_pictograms.dart';
import '../widgets/body_tooltip.dart' show kKarakaRoles;

const List<String> kZodiacGlyphs = kSignGlyphs;

List<Color> get kZodiacColors => AppTheme.zodiacColors;

Map<String, Color> get kAspectColors => {
      'Conjunction': AppTheme.aspectColor('Conjunction'),
      'Opposition': AppTheme.aspectColor('Opposition'),
      'Trine': AppTheme.aspectColor('Trine'),
      'Square': AppTheme.aspectColor('Square'),
      'Sextile': AppTheme.aspectColor('Sextile'),
      'Quincunx': AppTheme.aspectColor('Quincunx'),
      'Semi-Sextile': const Color(0xFF64D2FF),
      'Semi-Square': const Color(0xFFFF9F0A),
      'Sesquiquadrate': const Color(0xFFFF6961),
      'Quintile': const Color(0xFFBF5AF2),
      'Biquintile': const Color(0xFFBF5AF2),
      'Septile': const Color(0xFF30D158),
      'Novile': const Color(0xFF5E5CE6),
      'Decile': const Color(0xFFFFD60A),
      'Parallel': AppTheme.gold,
      'Contra-Parallel': const Color(0xFFFF453A),
    };

const Map<String, String> kAspectGlyphs = {
  'Conjunction': '☌',
  'Opposition': '☍',
  'Trine': '△',
  'Square': '□',
  'Sextile': '⚹',
  'Quincunx': '⚻',
  'Semi-Sextile': '⚺',
  'Semi-Square': '∠',
  'Sesquiquadrate': '⚼',
  'Quintile': 'Q',
  'Biquintile': 'bQ',
  'Septile': 'S',
  'Novile': 'N',
  'Decile': 'D',
  'Parallel': '∥',
  'Contra-Parallel': '∦',
};

final List<List<(int, String)>> _kEgyptianBounds = [
  for (final sign in zodiacCatalogJson['egyptianBounds'] as List)
    [for (final b in sign as List) ((b as List)[0] as int, bodyGlyph(b[1] as String))],
];

double resolveWheelBaseScreenDeg(String orientation, double customOffsetDeg) {
  switch (orientation) {
    case 'mc_top':
    case 'asc_top':
      return 270.0;
    case 'south_up':
      return 90.0;
    case 'custom':
      return ((180.0 + customOffsetDeg) % 360.0 + 360.0) % 360.0;
    case 'aries_left':
    case 'asc_left':
    default:
      return 180.0;
  }
}

double resolveWheelAnchorLon({
  required String orientation,
  required double ascLon,
  required double mcLon,
  required bool hasHouses,
}) {
  switch (orientation) {
    case 'aries_left':
      return 0.0;
    case 'mc_top':
    case 'south_up':
      return hasHouses ? mcLon : 0.0;
    case 'asc_top':
    case 'asc_left':
    case 'custom':
    default:
      return hasHouses ? ascLon : 0.0;
  }
}

double wheelLonToRad(
  double lon, {
  required double anchorLon,
  double baseScreenDeg = 180.0,
  bool clockwise = false,
}) {
  final signedOffset = clockwise ? (lon - anchorLon) : (anchorLon - lon);
  final screenDeg = ((baseScreenDeg + signedOffset) % 360.0 + 360.0) % 360.0;
  return screenDeg * math.pi / 180.0;
}

double wheelScreenPosToLon(
  Offset localPos,
  double radius, {
  required double anchorLon,
  double baseScreenDeg = 180.0,
  bool clockwise = false,
}) {
  final dx = localPos.dx - radius;
  final dy = localPos.dy - radius;
  final screenDeg = math.atan2(dy, dx) * 180.0 / math.pi;
  final lon = clockwise
      ? (anchorLon + screenDeg - baseScreenDeg)
      : (anchorLon + baseScreenDeg - screenDeg);
  return ((lon % 360.0) + 360.0) % 360.0;
}

/// The ring colour of a zodiac constellation: its sign's, and Ophiuchus one of its own.
Color constellationColor(String abbr) {
  const order = ['Ari', 'Tau', 'Gem', 'Cnc', 'Leo', 'Vir', 'Lib', 'Sco', 'Sgr', 'Cap', 'Aqr', 'Psc'];
  final i = order.indexOf(abbr);
  return i < 0 ? AppTheme.secondary : kZodiacColors[i];
}

/// Decomposes an ecliptic longitude in degrees into zodiac sign index (`0..11`),
/// degree within sign (`0..29`), and arcminute (`0..59`), rolling `29°60'`
/// cleanly into `0°00'` of the next sign.
({int signIndex, int deg, int min}) decomposeZodiacLon(double lon) {
  final norm = ((lon % 360.0) + 360.0) % 360.0;
  final totalArcMin = ((norm * 60.0).round()) % (360 * 60);
  final signIndex = (totalArcMin ~/ (30 * 60)) % 12;
  final inSignMin = totalArcMin % (30 * 60);
  return (
    signIndex: signIndex,
    deg: inSignMin ~/ 60,
    min: inSignMin % 60,
  );
}

/// Formats an ecliptic longitude as a compact on-chart zodiac degree indicator.
String formatChartDegreeLabel(
  double lon, {
  bool includeMinutes = true,
  bool includeSignGlyph = false,
  String precision = 'deg_min',
  bool absolute = false,
}) {
  final norm = ((lon % 360.0) + 360.0) % 360.0;
  if (absolute) {
    // The actual sky has no 30° signs: the plain ecliptic longitude, 0–360°.
    if (precision == 'decimal') return '${norm.toStringAsFixed(2)}°';
    final m = (norm * 60).round() % (360 * 60);
    return precision == 'deg_only' || !includeMinutes
        ? '${m ~/ 60}°'
        : '${m ~/ 60}°${(m % 60).toString().padLeft(2, '0')}\'';
  }
  if (precision == 'decimal') {
    final sign = includeSignGlyph ? kZodiacGlyphs[(norm ~/ 30) % 12] : '';
    return '${(norm % 30.0).toStringAsFixed(2)}°$sign';
  }
  final d = decomposeZodiacLon(norm);
  final minStr = d.min.toString().padLeft(2, '0');
  final withSign = includeSignGlyph || precision == 'deg_sign_min';
  final sign = withSign ? kZodiacGlyphs[d.signIndex] : '';
  if (precision == 'deg_only' || !includeMinutes) {
    return '${d.deg}°$sign';
  }
  return '${d.deg}°$sign$minStr\'';
}

double _signedCircleDiff(double fromDeg, double toDeg) {
  var d = (toDeg - fromDeg) % 360.0;
  if (d > 180.0) d -= 360.0;
  if (d < -180.0) d += 360.0;
  return d;
}

/// Shortest signed angular difference from [fromDeg] to [toDeg] in `(-180, 180]`.
double signedAngleDiffDeg(double fromDeg, double toDeg) {
  var d = (toDeg - fromDeg) % 360.0;
  if (d > 180.0) d -= 360.0;
  if (d <= -180.0) d += 360.0;
  return d;
}

/// Interpolates cleanly along the shortest circular arc from [fromDeg] to [toDeg].
double lerpAngleDeg(double fromDeg, double toDeg, double t) {
  final raw = fromDeg + signedAngleDiffDeg(fromDeg, toDeg) * t;
  return ((raw % 360.0) + 360.0) % 360.0;
}

/// Blends between raw true longitudes (`spreadFactor == 0`, used while dragging
/// like smooth watch hands) and fanned anti-collision longitudes (`spreadFactor == 1`).
List<double> computeBlendedSpreadLongitudes(
  List<double> rawLons,
  double spreadFactor, {
  double minGapDeg = 9.5,
}) {
  final t = spreadFactor.clamp(0.0, 1.0);
  if (t <= 0.001) {
    return List<double>.generate(
      rawLons.length,
      (i) => ((rawLons[i] % 360.0) + 360.0) % 360.0,
    );
  }
  final spread = computeSpreadLongitudes(rawLons, minGapDeg: minGapDeg);
  if (t >= 0.999) return spread;
  return List<double>.generate(
    rawLons.length,
    (i) => lerpAngleDeg(rawLons[i], spread[i], t),
  );
}

/// Computes visually separated longitudes for planet glyphs so tightly conjunct
/// bodies don't overlap, while preserving their relative order and keeping each
/// within ±16° of its true ecliptic longitude.
List<double> computeSpreadLongitudes(List<double> rawLons,
    {double minGapDeg = 9.5}) {
  final n = rawLons.length;
  if (n <= 1) return List<double>.from(rawLons);

  final order = List<int>.generate(n, (i) => i)
    ..sort((a, b) => (rawLons[a] % 360.0).compareTo(rawLons[b] % 360.0));
  final pos = List<double>.generate(n, (i) => rawLons[i] % 360.0);

  for (int iter = 0; iter < 18; iter++) {
    for (int k = 0; k < n; k++) {
      final a = order[k];
      final b = order[(k + 1) % n];
      final sep = _signedCircleDiff(pos[a], pos[b]);
      if (sep >= 0 && sep < minGapDeg) {
        final push = (minGapDeg - sep) * 0.45;
        pos[a] = (pos[a] - push) % 360.0;
        pos[b] = (pos[b] + push) % 360.0;
      } else if (sep < 0 && sep > -minGapDeg) {
        final push = (minGapDeg + sep) * 0.45;
        pos[a] = (pos[a] - push) % 360.0;
        pos[b] = (pos[b] + push) % 360.0;
      }
    }
    // Gentle spring toward true degree and clamp max drift
    for (int i = 0; i < n; i++) {
      final drift = _signedCircleDiff(rawLons[i], pos[i]);
      final pulled = drift * 0.92;
      final clamped = pulled.clamp(-16.0, 16.0);
      pos[i] = (rawLons[i] + clamped) % 360.0;
    }
  }
  return pos;
}

class ChartWheelRing {
  final String label;
  final List<Map<String, dynamic>> planets;
  final Color color;

  const ChartWheelRing({
    required this.label,
    required this.planets,
    required this.color,
  });
}

class ChartWheelGeometry {
  final double outerPlanetR;
  final List<double> extraRingRadii;
  final double outerZodiac;
  final double innerZodiac;
  final double outerNakshatra;
  final double innerNakshatra;
  final bool hasNakshatras;
  /// The lunar-mansion band lies between [innerNakshatra] and this.
  final double innerMansion;
  final double outerHouse;
  final double innerHouse;
  final double innerCore;
  final double glyphR;
  final double degreeLabelR;
  final double aspectR;

  const ChartWheelGeometry({
    required this.outerPlanetR,
    required this.extraRingRadii,
    required this.outerZodiac,
    required this.innerZodiac,
    this.outerNakshatra = 0.0,
    this.innerNakshatra = 0.0,
    this.hasNakshatras = false,
    required this.innerMansion,
    required this.outerHouse,
    required this.innerHouse,
    required this.innerCore,
    required this.glyphR,
    required this.degreeLabelR,
    required this.aspectR,
  });

  static ChartWheelGeometry compute(
    double radius, {
    required int cuspsCount,
    required bool hasOuter,
    int extraRingCount = 0,
    String zodiacRingStyle = 'standard',
    bool showNakshatras = false,
    bool showMansions = false,
  }) {
    final cappedExtra = extraRingCount.clamp(0, 3);
    final s = (radius / 160.0).clamp(0.65, 2.50);
    final ringThickness = (18.0 * s).clamp(13.0, 38.0);
    final outerStep = hasOuter ? (30.0 * s).clamp(22.0, 64.0) : 0.0;
    final totalExtraSpan = cappedExtra * ringThickness;
    final isSubdividedZodiac =
        zodiacRingStyle == 'decans' || zodiacRingStyle == 'bounds_egyptian';
    final effNakshatras = showNakshatras || zodiacRingStyle == 'nakshatras';
    final zodiacBand = isSubdividedZodiac
        ? ((hasOuter ? 33.0 : 37.0) * s).clamp(20.0, 76.0)
        : ((hasOuter ? 22.0 : 25.0) * s).clamp(18.0, 54.0);
    final houseBand = cuspsCount >= 13
        ? ((hasOuter ? 16.0 : 19.0) * s).clamp(13.0, 42.0)
        : (6.0 * s).clamp(5.0, 12.0);

    final outerPlanetR = radius - (12.0 * s).clamp(10.0, 26.0);
    final bezelInset =
        (!hasOuter && cappedExtra == 0 && radius >= 120.0) ? (4.5 * s).clamp(3.0, 10.0) : (2.0 * s).clamp(1.5, 5.0);
    final outerZodiac = math.max(
      radius * 0.42,
      radius - (hasOuter ? outerStep + 2.0 * s : bezelInset) - totalExtraSpan,
    );
    final extraRadii = List<double>.generate(
      cappedExtra,
      (idx) => outerZodiac + (idx + 0.5) * ringThickness,
    );
    final innerZodiac = math.min(
      outerZodiac - 8.0 * s.clamp(0.8, 1.5),
      math.max(outerZodiac * 0.55, outerZodiac - zodiacBand),
    );
    final outerNakshatra = innerZodiac;
    final nakBand = effNakshatras
        ? (radius < 90.0
            ? 8.0
            : (17.0 * s).clamp(12.0, 38.0))
        : 0.0;
    final innerNakshatra = effNakshatras
        ? math.max(innerZodiac * 0.45, math.min(innerZodiac - 6.0, innerZodiac - nakBand))
        : innerZodiac;
    final innerMansion = showMansions
        ? math.max(innerNakshatra * 0.6,
            innerNakshatra - (radius < 90.0 ? 7.0 : (14.0 * s).clamp(10.0, 30.0)))
        : innerNakshatra;
    final outerHouse = effNakshatras || showMansions
        ? math.min(innerMansion, math.max(18.0, innerMansion - 2.0 * s))
        : math.min(innerZodiac, math.max(20.0, innerZodiac - 2.0 * s));
    final innerHouse = math.min(outerHouse, math.max(14.0, outerHouse - houseBand));
    final innerCore = math.min(innerHouse, math.max(12.0, innerHouse - 3.0 * s));
    final glyphGap = (hasOuter || cappedExtra > 0 ? 19.0 : 23.0) * s;
    final degGap = (hasOuter || cappedExtra > 0 ? 14.0 : 17.0) * s;
    final aspectGap = (hasOuter || cappedExtra > 0 ? 10.0 : 13.0) * s;
    final glyphR = math.min(
      innerCore - 4.0,
      math.max(innerCore * 0.42, innerCore - glyphGap),
    );
    final degreeLabelR = math.min(
      glyphR - 4.0,
      math.max(innerCore * 0.28, glyphR - degGap),
    );
    // Keep inner aspect circle strictly proportional so enlarging the chart never
    // causes the aspect disc to consume the planet and zodiac bands.
    final aspectR = math.min(
      math.min(degreeLabelR - 3.0, innerCore * 0.68),
      math.max(9.0, degreeLabelR - aspectGap),
    );

    return ChartWheelGeometry(
      outerPlanetR: outerPlanetR,
      extraRingRadii: extraRadii,
      outerZodiac: outerZodiac,
      innerZodiac: innerZodiac,
      outerNakshatra: outerNakshatra,
      innerNakshatra: innerNakshatra,
      hasNakshatras: effNakshatras,
      innerMansion: innerMansion,
      outerHouse: outerHouse,
      innerHouse: innerHouse,
      innerCore: innerCore,
      glyphR: glyphR,
      degreeLabelR: degreeLabelR,
      aspectR: aspectR,
    );
  }
}

enum ChartWheelRingHitKind { sign, decan, nakshatra, mansion, constellation }

class ChartWheelRingHit {
  final ChartWheelRingHitKind kind;
  final int signIndex;
  final int decan1to3;
  final int nakshatraIndex;
  final int pada1to4;
  final int mansionIndex;
  final double lonDeg;
  final EclipticSpan? constellation;

  const ChartWheelRingHit._({
    required this.kind,
    this.signIndex = 0,
    this.decan1to3 = 1,
    this.nakshatraIndex = 0,
    this.pada1to4 = 1,
    this.mansionIndex = 0,
    this.lonDeg = 0.0,
    this.constellation,
  });

  const ChartWheelRingHit.constellation(EclipticSpan span, {required double lonDeg})
      : this._(
          kind: ChartWheelRingHitKind.constellation,
          constellation: span,
          lonDeg: lonDeg,
        );

  const ChartWheelRingHit.sign({
    required int signIndex,
    required double lonDeg,
  }) : this._(
          kind: ChartWheelRingHitKind.sign,
          signIndex: signIndex,
          lonDeg: lonDeg,
        );

  const ChartWheelRingHit.decan({
    required int signIndex,
    required int decan1to3,
    required double lonDeg,
  }) : this._(
          kind: ChartWheelRingHitKind.decan,
          signIndex: signIndex,
          decan1to3: decan1to3,
          lonDeg: lonDeg,
        );

  const ChartWheelRingHit.nakshatra({
    required int nakshatraIndex,
    required int pada1to4,
    required double lonDeg,
  }) : this._(
          kind: ChartWheelRingHitKind.nakshatra,
          nakshatraIndex: nakshatraIndex,
          pada1to4: pada1to4,
          lonDeg: lonDeg,
        );

  const ChartWheelRingHit.mansion({
    required int mansionIndex,
    required double lonDeg,
  }) : this._(
          kind: ChartWheelRingHitKind.mansion,
          mansionIndex: mansionIndex,
          lonDeg: lonDeg,
        );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChartWheelRingHit &&
          kind == other.kind &&
          signIndex == other.signIndex &&
          decan1to3 == other.decan1to3 &&
          nakshatraIndex == other.nakshatraIndex &&
          pada1to4 == other.pada1to4 &&
          mansionIndex == other.mansionIndex &&
          constellation?.abbr == other.constellation?.abbr;

  @override
  int get hashCode =>
      Object.hash(
      kind, signIndex, decan1to3, nakshatraIndex, pada1to4, mansionIndex, constellation?.abbr);
}

/// Hit-tests a local pointer position inside a [wheelSize]x[wheelSize] square
/// wheel canvas and identifies whether it lies in a Zodiac Sign, Decan (Face),
/// Nakshatra, or lunar mansion. Returns `null` outside those rings.
ChartWheelRingHit? hitTestChartWheelRing({
  required Offset localPos,
  required double wheelSize,
  required int cuspsCount,
  required bool hasOuter,
  int extraRingCount = 0,
  required double anchorLon,
  required double baseScreenDeg,
  required bool clockwise,
  required String zodiacRingStyle,
  required bool showNakshatras,
  double nakshatraOffsetDeg = 0.0,
  List<double>? mansionStarts,
  List<EclipticSpan>? constellations,
}) {
  if (wheelSize <= 0.0) return null;
  final radius = wheelSize / 2.0;
  final dx = localPos.dx - radius;
  final dy = localPos.dy - radius;
  final dist = math.sqrt(dx * dx + dy * dy);
  final geom = ChartWheelGeometry.compute(
    radius,
    cuspsCount: cuspsCount,
    hasOuter: hasOuter,
    extraRingCount: extraRingCount,
    zodiacRingStyle: zodiacRingStyle,
    showNakshatras: showNakshatras,
    showMansions: mansionStarts != null,
  );
  final lon = wheelScreenPosToLon(
    localPos,
    radius,
    anchorLon: anchorLon,
    baseScreenDeg: baseScreenDeg,
    clockwise: clockwise,
  );

  if (geom.hasNakshatras &&
      dist >= geom.innerNakshatra &&
      dist < geom.outerNakshatra) {
    final sidLon = ((lon - nakshatraOffsetDeg) % 360.0 + 360.0) % 360.0;
    return ChartWheelRingHit.nakshatra(
      nakshatraIndex: nakshatraIndexForSiderealLon(sidLon),
      pada1to4: nakshatraPadaForSiderealLon(sidLon),
      lonDeg: lon,
    );
  }

  if (mansionStarts != null &&
      dist >= geom.innerMansion &&
      dist < geom.innerNakshatra) {
    return ChartWheelRingHit.mansion(
      mansionIndex: mansionIndexFor(lon, mansionStarts),
      lonDeg: lon,
    );
  }

  if (dist >= geom.innerZodiac && dist <= geom.outerZodiac) {
    if (constellations != null) {
      return ChartWheelRingHit.constellation(
          constellations.firstWhere((c) => c.holds(lon), orElse: () => constellations.last),
          lonDeg: lon);
    }
    final signIndex = (lon ~/ 30.0).clamp(0, 11);
    final band = geom.outerZodiac - geom.innerZodiac;
    final splitR = geom.innerZodiac + band * 0.48;
    if (zodiacRingStyle == 'decans' && band >= 16.0 && dist < splitR) {
      final decan = ((lon % 30.0) ~/ 10.0).clamp(0, 2) + 1;
      return ChartWheelRingHit.decan(
        signIndex: signIndex,
        decan1to3: decan,
        lonDeg: lon,
      );
    }
    return ChartWheelRingHit.sign(signIndex: signIndex, lonDeg: lon);
  }
  return null;
}

/// Draws a minimalist, whisper-light 3-peak architectural coronet hairline.
void drawSubtleCrown(
  Canvas canvas,
  Offset center, {
  double width = 8.5,
  required Color color,
  double strokeWidth = 0.85,
}) {
  final h = width * 0.50;
  final left = center.dx - width * 0.5;
  final right = center.dx + width * 0.5;
  final top = center.dy - h * 0.5;
  final bottom = center.dy + h * 0.5;
  final baseLeft = Offset(left + width * 0.14, bottom - h * 0.10);
  final baseRight = Offset(right - width * 0.14, bottom - h * 0.10);
  final peakL = Offset(left + width * 0.04, top + h * 0.28);
  final peakC = Offset(center.dx, top + h * 0.05);
  final peakR = Offset(right - width * 0.04, top + h * 0.28);

  final path = Path()
    ..moveTo(baseLeft.dx, baseLeft.dy)
    ..lineTo(peakL.dx, peakL.dy)
    ..lineTo(left + width * 0.30, top + h * 0.60)
    ..lineTo(peakC.dx, peakC.dy)
    ..lineTo(right - width * 0.30, top + h * 0.60)
    ..lineTo(peakR.dx, peakR.dy)
    ..lineTo(baseRight.dx, baseRight.dy)
    ..quadraticBezierTo(center.dx, bottom, baseLeft.dx, baseLeft.dy)
    ..close();

  canvas.drawPath(
    path,
    Paint()
      ..color = color.withValues(alpha: color.a * 0.12)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true,
  );
  canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true,
  );
  final dotPaint = Paint()
    ..color = color
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  final dotR = (strokeWidth * 0.72).clamp(0.45, 0.95);
  canvas.drawCircle(peakL, dotR, dotPaint);
  canvas.drawCircle(peakC, dotR * 1.12, dotPaint);
  canvas.drawCircle(peakR, dotR, dotPaint);
}

class _SubtleCrownPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;

  const _SubtleCrownPainter({required this.color, required this.strokeWidth});

  @override
  void paint(Canvas canvas, Size size) {
    drawSubtleCrown(
      canvas,
      Offset(size.width * 0.5, size.height * 0.5),
      width: size.width,
      color: color,
      strokeWidth: strokeWidth,
    );
  }

  @override
  bool shouldRepaint(_SubtleCrownPainter old) =>
      old.color != color || old.strokeWidth != strokeWidth;
}

/// Delicate vector hairline crown marker for the Master of the Nativity planet.
class SubtleCrownMark extends StatelessWidget {
  final double width;
  final Color? color;
  final double strokeWidth;

  const SubtleCrownMark({
    super.key,
    this.width = 8.5,
    this.color,
    this.strokeWidth = 0.85,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? AppTheme.gold.withValues(alpha: 0.68);
    return SizedBox(
      width: width,
      height: width * 0.56,
      child: CustomPaint(
        painter: _SubtleCrownPainter(
          color: resolvedColor,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class ChartWheelPainter extends CustomPainter {
  final List<Map<String, dynamic>> planets;
  final List<double> cusps;
  final List<Map<String, dynamic>> lots;
  final List<Map<String, dynamic>> aspects;
  final List<ChartWheelRing> extraRings;
  final List<Map<String, dynamic>> outerPlanets;
  final List<Map<String, dynamic>> crossAspects;
  final double? ascOverride;
  final double? mcOverride;
  /// Vertex longitude; drawn as an angle when given (charts with a location).
  final double? vertexDeg;
  final double? wheelAnchorLon;
  final double houseOpacity;
  final double spreadFactor;
  final double watchHandOpacity;
  final int? draggingPlanetIndex;
  final bool showAspects;
  /// Bodies whose aspect lines are not drawn.
  final Set<String> hiddenAspectBodies;
  final bool showLots;
  final bool showDegreeIndicators;
  final bool drawInnerPlanetGlyphs;
  final int? selectedPlanetIndex;
  final String? paletteId;
  final bool dashAspects;
  final double backgroundOpacity;
  final String wheelOrientation;
  final double wheelRotationOffsetDeg;
  final bool clockwise;
  final String zodiacRingStyle;
  final String degreeLabelPrecision;
  final double planetGlyphSpreadDeg;
  final bool showRetrogradeBadge;
  final bool showOobBadge;

  /// Body name -> Jaimini chara-karaka role, drawn under the glyph; empty hides badges.
  final Map<String, String> karakaRoles;
  final List<Map<String, dynamic>> arabicParts;
  final bool showArabicPartsOnWheel;
  final List<Map<String, dynamic>> fixedStars;
  final bool showFixedStarsOnWheel;
  final List<Map<String, dynamic>> asteroids;
  final bool showAsteroidsOnWheel;

  /// Every midpoint of the chart ({pair: "Sun/Moon", lon}), drawn as an
  /// inner-ring overlay when [showMidpointsOnWheel] is on.
  final List<Map<String, dynamic>> midpoints;
  final bool showMidpointsOnWheel;
  final String vargaDivision;
  final bool showNakshatras;
  final double nakshatraOffsetDeg;
  /// Where the 28 lunar mansions begin, in chart longitude; null draws no ring.
  final List<double>? mansionStarts;

  /// A wheel of the actual sky: these replace the twelve signs, and nothing sign-based is drawn.
  final List<EclipticSpan>? constellations;
  final ChartOverlayPreferencesConfig chartOverlays;
  final String? masterOfNativityPlanetName;
  final bool traditionalLensActive;
  final GlyphStyleConfig glyphStyle;
  final double chartLat;
  final double? chartArmc;
  final double chartObliquity;
  final bool isDayChart;
  final int themeToken;

  ChartWheelPainter(
    this.planets,
    this.cusps, {
    this.lots = const [],
    this.aspects = const [],
    this.extraRings = const [],
    this.outerPlanets = const [],
    this.crossAspects = const [],
    this.ascOverride,
    this.mcOverride,
    this.vertexDeg,
    this.wheelAnchorLon,
    this.houseOpacity = 1.0,
    this.spreadFactor = 1.0,
    this.watchHandOpacity = 0.0,
    this.draggingPlanetIndex,
    this.showAspects = true,
    this.hiddenAspectBodies = const {},
    this.showLots = true,
    this.showDegreeIndicators = true,
    this.drawInnerPlanetGlyphs = false,
    this.selectedPlanetIndex,
    String? paletteId,
    bool? dashAspects,
    this.backgroundOpacity = 1.0,
    String? wheelOrientation,
    double? wheelRotationOffsetDeg,
    bool? clockwise,
    String? zodiacRingStyle,
    String? degreeLabelPrecision,
    double? planetGlyphSpreadDeg,
    bool? showRetrogradeBadge,
    bool? showOobBadge,
    this.karakaRoles = const {},
    this.arabicParts = const [],
    this.showArabicPartsOnWheel = false,
    this.fixedStars = const [],
    this.showFixedStarsOnWheel = false,
    this.asteroids = const [],
    this.showAsteroidsOnWheel = false,
    this.midpoints = const [],
    this.showMidpointsOnWheel = false,
    String vargaDivision = 'D1',
    bool? showNakshatras,
    this.nakshatraOffsetDeg = 0.0,
    this.mansionStarts,
    this.constellations,
    ChartOverlayPreferencesConfig? chartOverlays,
    this.masterOfNativityPlanetName,
    bool? traditionalLensActive,
    GlyphStyleConfig? glyphStyle,
    this.chartLat = 0.0,
    this.chartArmc,
    this.chartObliquity = 23.4393,
    this.isDayChart = true,
  })  : vargaDivision = normalizeVargaCode(vargaDivision),
        paletteId = paletteId ?? AppTheme.palette.id,
        chartOverlays = chartOverlays ??
            AppThemeController.instance.defaultChartSettings.chartOverlays,
        traditionalLensActive = traditionalLensActive ??
            AppThemeController.instance.isTraditionalLensActive,
        glyphStyle = glyphStyle ?? AppThemeController.instance.chartAppearance.glyphs,
        dashAspects = dashAspects ?? AppTheme.useAspectDashPatterns,
        wheelOrientation = wheelOrientation ??
            AppThemeController.instance.defaultChartSettings.wheelOrientation,
        wheelRotationOffsetDeg = wheelRotationOffsetDeg ??
            AppThemeController
                .instance.defaultChartSettings.wheelRotationOffsetDeg,
        clockwise = clockwise ??
            (AppThemeController.instance.defaultChartSettings.wheelDirection ==
                'clockwise'),
        zodiacRingStyle = constellations != null
            ? 'standard'
            : zodiacRingStyle ??
                AppThemeController.instance.defaultChartSettings.zodiacRingStyle,
        degreeLabelPrecision = degreeLabelPrecision ??
            AppThemeController
                .instance.defaultChartSettings.degreeLabelPrecision,
        planetGlyphSpreadDeg = planetGlyphSpreadDeg ??
            AppThemeController
                .instance.defaultChartSettings.planetGlyphSpreadDeg,
        showRetrogradeBadge = showRetrogradeBadge ??
            AppThemeController
                .instance.defaultChartSettings.showRetrogradeBadge,
        showOobBadge = showOobBadge ??
            AppThemeController.instance.defaultChartSettings.showOobBadge,
        showNakshatras = constellations != null ? false : showNakshatras ??
            (AppThemeController
                    .instance.defaultChartSettings.showNakshatrasDefault ||
                (zodiacRingStyle ??
                        AppThemeController
                            .instance.defaultChartSettings.zodiacRingStyle) ==
                    'nakshatras'),
        themeToken = Object.hash(
          AppTheme.palette.id,
          AppTheme.isDark,
          AppTheme.surface,
          AppTheme.primary,
          Object.hashAll(kChartColorKeys.map(AppTheme.palette.chartColor)),
          AppThemeController.instance.chartAppearance.aspectLineScale,
        ),
        super(repaint: GlyphAssetCache.instance.revision);

  double get _ascLon =>
      ascOverride ?? (cusps.length > 1 ? cusps[1] : 0.0);

  double get _mcLon =>
      mcOverride ?? (cusps.length > 10 ? cusps[10] : (_ascLon + 270.0) % 360.0);

  double get _wheelAnchor =>
      wheelAnchorLon ??
      resolveWheelAnchorLon(
        orientation: wheelOrientation,
        ascLon: _ascLon,
        mcLon: _mcLon,
        hasHouses: cusps.length >= 13,
      );

  double _lonToRad(double lon) => wheelLonToRad(
        lon,
        anchorLon: _wheelAnchor,
        baseScreenDeg:
            resolveWheelBaseScreenDeg(wheelOrientation, wheelRotationOffsetDeg),
        clockwise: clockwise,
      );

  static double decanRulerFontSizeForBand(double bandWidth) =>
      (bandWidth * 0.34).clamp(8.5, 13.0);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width, size.height) / 2.0;
    if (radius <= 4.0) return;
    final center = Offset(size.width / 2.0, size.height / 2.0);
    final s = (radius / 160.0).clamp(0.75, 2.25);

    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      doAntiAlias: true,
    );

    final hasOuter = outerPlanets.isNotEmpty;
    final geom = ChartWheelGeometry.compute(
      radius,
      cuspsCount: cusps.length,
      hasOuter: hasOuter,
      extraRingCount: extraRings.length,
      zodiacRingStyle: zodiacRingStyle,
      showNakshatras: showNakshatras,
      showMansions: mansionStarts != null,
    );

    _drawBackground(canvas, center, radius);
    if (hasOuter || extraRings.isNotEmpty) {
      _drawOuterRingBackdrop(canvas, center, radius, geom.outerZodiac);
    }
    _drawZodiacRing(canvas, center, geom.outerZodiac, geom.innerZodiac);
    if (geom.hasNakshatras) {
      _drawNakshatraRing(
        canvas,
        center,
        geom.outerNakshatra,
        geom.innerNakshatra,
      );
    }
    if (mansionStarts case final starts?) {
      _drawMansionRing(
          canvas, center, geom.innerNakshatra, geom.innerMansion, starts);
    }
    _drawHouseRing(canvas, center, geom, radius);
    _drawInnerDegreeScale(canvas, center, geom.innerCore, radius);
    _drawUncertaintyArcs(canvas, center, geom.innerCore - 2.0 * s);
    if (showAspects && geom.aspectR >= 10.0) {
      canvas.drawCircle(
        center,
        geom.aspectR,
        Paint()
          ..color = AppTheme.surface.withValues(alpha: AppTheme.isDark ? 0.30 : 0.42)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        center,
        geom.aspectR,
        Paint()
          ..color = _structureInk(0.34)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85 * s,
      );
      if (geom.aspectR > 16.0) {
        canvas.drawCircle(
          center,
          geom.aspectR - 2.0 * s,
          Paint()
            ..color = _structureInk(0.14)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.55 * s,
        );
      }
      if (hasOuter || extraRings.isNotEmpty) {
        _drawCrossAspects(canvas, center, geom.aspectR);
      } else {
        _drawAspects(canvas, center, geom.aspectR);
      }
    }
    if (watchHandOpacity > 0.01) {
      _drawWatchHands(canvas, center, geom.outerZodiac, geom.glyphR);
    }
    if (showLots) _drawLotMarkers(canvas, center, geom.innerHouse, geom.aspectR);
    if (showArabicPartsOnWheel && arabicParts.isNotEmpty) {
      _drawArabicPartMarkers(canvas, center, geom);
    }
    _drawPlanetTicksAndDots(canvas, center, geom, radius);
    _drawResearchOverlays(canvas, center, geom, radius);
    _drawExtraRings(canvas, center, geom);
    if (showFixedStarsOnWheel && fixedStars.isNotEmpty) {
      _drawFixedStarMarkers(canvas, center, geom, radius, hasOuter: hasOuter);
    }
    if (showAsteroidsOnWheel && asteroids.isNotEmpty) {
      _drawAsteroidMarkers(canvas, center, geom, radius);
    }
    if (showMidpointsOnWheel && midpoints.isNotEmpty) {
      _drawMidpointMarkers(canvas, center, geom, radius);
    }
    if (hasOuter) {
      _drawOuterPlanets(canvas, center, radius, geom);
    }
    canvas.restore();
    _drawVargaCornerBadge(canvas, size, radius);
  }

  void _drawResearchOverlays(
    Canvas canvas,
    Offset center,
    ChartWheelGeometry geom,
    double radius,
  ) {
    final ov = chartOverlays;
    if (!traditionalLensActive) return;
    if (!ov.antisciaMirrors &&
        !ov.contraAntisciaMirrors &&
        !ov.boundsTermsRing &&
        !ov.almutenHighlight) {
      return;
    }

    final s = (radius / 160.0).clamp(0.75, 2.25);

    if (ov.boundsTermsRing && constellations == null && zodiacRingStyle != 'bounds_egyptian') {
      final tickPaint = Paint()
        ..color = AppTheme.gold.withValues(alpha: 0.65)
        ..strokeWidth = 0.9 * s;
      for (var sIdx = 0; sIdx < 12; sIdx++) {
        for (final pair in _kEgyptianBounds[sIdx]) {
          final rad = _lonToRad(sIdx * 30.0 + pair.$1);
          canvas.drawLine(
            _polar(center, geom.innerZodiac, rad),
            _polar(center, geom.innerZodiac + 4.5 * s, rad),
            tickPaint,
          );
        }
      }
    }

    if (ov.antisciaMirrors || ov.contraAntisciaMirrors) {
      final rChord = math.max(12.0, geom.aspectR);
      final antPaint = Paint()
        ..color = AppTheme.secondary.withValues(alpha: 0.45)
        ..strokeWidth = 0.9 * s
        ..style = PaintingStyle.stroke;
      final contraPaint = Paint()
        ..color = AppTheme.gold.withValues(alpha: 0.42)
        ..strokeWidth = 0.9 * s
        ..style = PaintingStyle.stroke;
      for (var i = 0; i < planets.length && i < 7; i++) {
        final raw = (planets[i]['lon'] as num?)?.toDouble();
        if (raw == null) continue;
        final srcRad = _lonToRad(raw);
        final pSrc = _polar(center, rChord, srcRad);
        if (ov.antisciaMirrors) {
          final antDeg = (180.0 - raw) % 360.0;
          final pAnt = _polar(center, rChord, _lonToRad(antDeg));
          canvas.drawLine(pSrc, pAnt, antPaint);
          canvas.drawCircle(
            _polar(center, geom.innerHouse, _lonToRad(antDeg)),
            2.4 * s,
            Paint()..color = AppTheme.secondary.withValues(alpha: 0.8),
          );
        }
        if (ov.contraAntisciaMirrors) {
          final cDeg = (360.0 - raw) % 360.0;
          final pContra = _polar(center, rChord, _lonToRad(cDeg));
          canvas.drawLine(pSrc, pContra, contraPaint);
          canvas.drawCircle(
            _polar(center, geom.innerHouse, _lonToRad(cDeg)),
            2.4 * s,
            Paint()..color = AppTheme.gold.withValues(alpha: 0.8),
          );
        }
      }
    }

    if (ov.almutenHighlight &&
        masterOfNativityPlanetName != null &&
        planets.isNotEmpty) {
      final masterName = masterOfNativityPlanetName!.trim().toLowerCase();
      Map<String, dynamic>? match;
      for (final p in planets) {
        if ((p['name'] as String?)?.trim().toLowerCase() == masterName) {
          match = p;
          break;
        }
      }
      final masterLon = (match?['lon'] as num?)?.toDouble();
      if (masterLon != null) {
        final pRing = _polar(center, geom.glyphR, _lonToRad(masterLon));
        canvas.drawCircle(
          pRing,
          12.0 * s,
          Paint()
            ..color = AppTheme.gold.withValues(alpha: 0.28)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.85 * s,
        );
      }
    }
  }

  static Offset _polar(Offset center, double r, double rad) =>
      Offset(center.dx + r * math.cos(rad), center.dy + r * math.sin(rad));

  static Path _donutPath(Offset center, double outerR, double innerR) => Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: center, radius: outerR))
    ..addOval(Rect.fromCircle(center: center, radius: innerR));

  static Path _annularSectorPath(
    Offset center,
    double innerR,
    double outerR,
    double startRad,
    double sweepRad,
  ) =>
      Path()
        ..moveTo(
          center.dx + innerR * math.cos(startRad),
          center.dy + innerR * math.sin(startRad),
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: outerR),
          startRad,
          sweepRad,
          false,
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: innerR),
          startRad + sweepRad,
          -sweepRad,
          false,
        )
        ..close();

  static TextPainter _layoutTp(
    String text, {
    required TextStyle style,
  }) =>
      _laidOut(('style', text, style), () => TextSpan(text: text, style: style));

  void _drawBackground(Canvas canvas, Offset center, double radius) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final op = backgroundOpacity.clamp(0.0, 1.0);
    final bgPaint = Paint()
      ..color = AppTheme.background.withValues(alpha: op)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, bgPaint);

    // Subtle concentric depth gradient grounding the outer bezel instead of washing it out
    final depthPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          AppTheme.primary.withValues(alpha: 0.04 * op),
          Colors.transparent,
          AppTheme.background.withValues(alpha: math.min(1.0, op + 0.14)),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    // On paper it would only be grey ink.
    if (paletteId != 'paper') canvas.drawCircle(center, radius, depthPaint);

    if (op < 0.99) {
      final glassSheen = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: AppTheme.isDark ? 0.035 : 0.09),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, glassSheen);
    }

    canvas.drawCircle(
      center,
      math.max(1.0, radius - 0.6 * s),
      Paint()
        ..color = _structureInk(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9 * s,
    );
  }

  void _drawOuterRingBackdrop(
    Canvas canvas,
    Offset center,
    double radius,
    double outerZodiac,
  ) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final op = backgroundOpacity.clamp(0.0, 1.0);
    final outerR = math.max(outerZodiac + 1.0, radius - 1.0);
    canvas.drawPath(
      _donutPath(center, outerR, outerZodiac),
      Paint()
        ..color = AppTheme.background.withValues(
          alpha: op < 0.99
              ? (AppTheme.isDark ? 0.42 : 0.46)
              : (AppTheme.isDark ? 0.18 : 0.22),
        )
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      outerZodiac,
      Paint()
        ..color = _structureInk(0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9 * s,
    );
  }

  /// The 28 mansions, numbered, with the Moon's own lit.
  void _drawMansionRing(Canvas canvas, Offset center, double outer, double inner,
      List<double> starts) {
    final band = outer - inner;
    if (band < 5.0) return;
    final s = (outer / 150.0).clamp(0.75, 2.25);
    final line = Paint()
      ..color = _structureInk(0.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75 * s;
    canvas.drawCircle(center, inner, line);
    final moon = planets.where((p) => p['name'] == 'Moon').firstOrNull;
    final moonIn = moon == null
        ? -1
        : mansionIndexFor((moon['lon'] as num).toDouble(), starts);
    final midR = (outer + inner) / 2;
    final fill = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < 28; i++) {
      final width = (starts[(i + 1) % 28] - starts[i] + 360.0) % 360.0;
      final startRad = _lonToRad(starts[i]);
      final sweep = (clockwise ? width : -width) * math.pi / 180.0;
      final lit = i == moonIn;
      fill.color = AppTheme.primary
          .withValues(alpha: lit ? 0.34 : (i.isEven ? 0.10 : 0.04));
      canvas.drawPath(
          _annularSectorPath(center, inner, outer, startRad, sweep), fill);
      canvas.drawLine(_polar(center, inner, startRad),
          _polar(center, outer, startRad), line);
      // A very narrow star mansion (the 28th) has no room for its number.
      final room = midR * sweep.abs();
      final size = math.min(band * 0.62, room * 0.62).clamp(0.0, 15.0);
      if (size < 5.0) continue;
      _paintText(
        canvas,
        '${i + 1}',
        _polar(center, midR, startRad + sweep / 2),
        color: lit ? AppTheme.text : AppTheme.text.withValues(alpha: 0.78),
        fontSize: size,
        bold: lit,
        tabular: true,
      );
    }
  }

  void _drawNakshatraRing(
    Canvas canvas,
    Offset center,
    double outer,
    double inner,
  ) {
    final band = outer - inner;
    if (band < 5.0) return;
    final s = (outer / 150.0).clamp(0.75, 2.25);

    canvas.drawCircle(
      center,
      inner,
      Paint()
        ..color = _structureInk(0.52)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 * s,
    );

    final dividerPaint = Paint()
      ..color = _structureInk(0.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75 * s;
    final padaPaint = Paint()
      ..color = _structureInk(0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55 * s;
    final fillPaint = Paint()..style = PaintingStyle.fill;

    final nakSweep =
        clockwise ? (2.0 * math.pi / 27.0) : (-2.0 * math.pi / 27.0);
    const double nakSpanDeg = 40.0 / 3.0;
    final double midR = (outer + inner) * 0.5;
    final double chordW = 2.0 * midR * math.sin(math.pi / 27.0);
    final double iconSize =
        math.min(band * 0.68, chordW * 0.72).clamp(4.5, 28.0).toDouble();
    final double iconStroke = (iconSize * 0.115).clamp(0.85, 2.6).toDouble();

    for (int k = 0; k < 27; k++) {
      final startDeg =
          ((nakshatraOffsetDeg + k * nakSpanDeg) % 360.0 + 360.0) % 360.0;
      final startRad = _lonToRad(startDeg);
      final meta = kNakshatraCatalog[k];

      fillPaint.color =
          meta.colorTint.withValues(alpha: k.isEven ? 0.13 : 0.07);
      canvas.drawPath(
        _annularSectorPath(center, inner, outer, startRad, nakSweep),
        fillPaint,
      );
      canvas.drawLine(
        _polar(center, inner, startRad),
        _polar(center, outer, startRad),
        dividerPaint,
      );

      if (band >= 11.0) {
        for (int p = 1; p <= 3; p++) {
          final pRad = startRad + nakSweep * (p / 4.0);
          canvas.drawLine(
            _polar(center, outer, pRad),
            _polar(center, outer - 2.8 * s, pRad),
            padaPaint,
          );
        }
      }

      final midRad = startRad + nakSweep * 0.5;
      final iconColor = Color.lerp(
        meta.colorTint,
        AppTheme.text,
        AppTheme.isDark ? 0.35 : 0.55,
      )!;
      paintNakshatraPictogram(
        canvas,
        k,
        _polar(center, midR, midRad),
        iconSize,
        iconColor,
        strokeWidth: iconStroke,
      );
    }
  }

  void _drawZodiacRing(Canvas canvas, Offset center, double outer, double inner) {
    final s = (outer / 150.0).clamp(0.75, 2.25);
    final band = outer - inner;
    final isSubdivided =
        (zodiacRingStyle == 'decans' || zodiacRingStyle == 'bounds_egyptian') &&
            band >= 16.0;
    final splitR = inner + band * 0.48;

    if (isSubdivided) {
      canvas.drawPath(
        _donutPath(center, splitR, inner),
        Paint()
          ..color = AppTheme.background.withValues(
            alpha: AppTheme.isDark ? 0.38 : 0.44,
          )
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        center,
        splitR,
        Paint()
          ..color = _structureInk(0.50)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 * s,
      );
    }

    canvas.drawCircle(
      center,
      outer,
      Paint()
        ..color = _structureInk(0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25 * s,
    );
    canvas.drawCircle(
      center,
      inner,
      Paint()
        ..color = _structureInk(0.56)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9 * s,
    );

    final dividerPaint = Paint()
      ..color = _structureInk(0.52)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * s;
    final decanTickPaint = Paint()
      ..color = _structureInk(0.65)
      ..strokeWidth = 0.95 * s;
    final decanSubTickPaint = Paint()
      ..color = _structureInk(0.25)
      ..strokeWidth = 0.65 * s;
    final boundTickPaint = Paint()
      ..color = AppTheme.gold.withValues(alpha: 0.72)
      ..strokeWidth = 0.9 * s;
    final degTickPaint = Paint()
      ..color = _structureInk(0.30)
      ..strokeWidth = 0.65 * s;
    final sectorPaint = Paint()..style = PaintingStyle.fill;

    final rulerShadows = <Shadow>[
      Shadow(
        color: AppTheme.background.withValues(alpha: 0.92),
        blurRadius: 2.5 * s,
      ),
    ];

    final sectorSweep = clockwise ? (math.pi / 6.0) : (-math.pi / 6.0);
    final fillOpacity = zodiacRingStyle == 'element_tint' ? 0.19 : 0.085;
    final sky = constellations;
    if (sky != null) {
      for (final c in sky) {
        final startRad = _lonToRad(c.start);
        final color = constellationColor(c.abbr);
        final sweep = c.width * math.pi / 180.0 * (clockwise ? 1 : -1);
        sectorPaint.color = color.withValues(alpha: fillOpacity);
        canvas.drawPath(_annularSectorPath(center, inner, outer, startRad, sweep), sectorPaint);
        canvas.drawLine(_polar(center, inner, startRad), _polar(center, outer, startRad), dividerPaint);
        // Scorpius is under 7° wide: its name shrinks to its own slice.
        final room = c.width * math.pi / 180.0 * (inner + outer) / 2;
        _paintText(
          canvas,
          c.abbr,
          _polar(center, (outer + inner) / 2, _lonToRad(c.start + c.width / 2)),
          color: color.withValues(alpha: 0.94),
          fontSize: math.min(math.min(band * 0.5, 11.0 * s), room / 2.0).clamp(6.0, 22.0),
          bold: true,
        );
      }
      for (var deg = 0; deg < 360; deg += 5) {
        final rad = _lonToRad(deg.toDouble());
        canvas.drawLine(_polar(center, outer, rad), _polar(center, outer - 3.2 * s, rad), degTickPaint);
      }
      return;
    }
    final tr =
        isSubdivided ? inner + (splitR - inner) * 0.52 : inner + band * 0.24;
    for (int i = 0; i < 12; i++) {
      final startRad = _lonToRad(i * 30.0);

      sectorPaint.color = kZodiacColors[i].withValues(alpha: fillOpacity);
      canvas.drawPath(
        _annularSectorPath(center, inner, outer, startRad, sectorSweep),
        sectorPaint,
      );

      canvas.drawLine(
        _polar(center, inner, startRad),
        _polar(center, outer, startRad),
        dividerPaint,
      );

      final midRad = _lonToRad(i * 30.0 + 15.0);
      final glyphR =
          isSubdivided ? splitR + (outer - splitR) * 0.50 : (outer + inner) / 2;
      final signFontSize = isSubdivided
          ? math.min((outer - splitR) * 0.76, 12.8 * s)
          : math.min(band * 0.56, 12.5 * s);
      _paintText(
        canvas,
        kZodiacGlyphs[i],
        _polar(center, glyphR, midRad),
        color: kZodiacColors[i].withValues(alpha: 0.94),
        fontSize: signFontSize.clamp(9.0, 26.0),
        bold: !AppTheme.isDark,
      );

      if (zodiacRingStyle == 'decans') {
        final decanTickOuter = isSubdivided ? splitR : outer;
        for (int dec = 1; dec <= 2; dec++) {
          final decRad = _lonToRad(i * 30.0 + dec * 10.0);
          canvas.drawLine(
            _polar(center, inner, decRad),
            _polar(center, decanTickOuter, decRad),
            decanTickPaint,
          );
          if (isSubdivided) {
            canvas.drawLine(
              _polar(center, splitR, decRad),
              _polar(center, outer, decRad),
              decanSubTickPaint,
            );
          }
        }
        if (band >= 12.0) {
          const chaldean = ['♂', '☉', '♀', '☿', '☽', '♄', '♃'];
          final decanFontSize = decanRulerFontSizeForBand(band);
          for (int decIdx = 0; decIdx < 3; decIdx++) {
            final dMidRad = _lonToRad(i * 30.0 + decIdx * 10.0 + 5.0);
            _paintText(
              canvas,
              chaldean[(i * 3 + decIdx) % 7],
              _polar(center, tr, dMidRad),
              color: AppTheme.text.withValues(alpha: 0.95),
              fontSize: decanFontSize,
              bold: true,
              shadows: rulerShadows,
            );
          }
        }
      } else if (zodiacRingStyle == 'bounds_egyptian') {
        final bounds = _kEgyptianBounds[i];
        final boundTickOuter = isSubdivided ? splitR : (inner + band * 0.45);
        var prevEnd = 0;
        for (final (endDeg, rulerGlyph) in bounds) {
          if (endDeg < 30) {
            final bRad = _lonToRad(i * 30.0 + endDeg);
            canvas.drawLine(
              _polar(center, inner, bRad),
              _polar(center, boundTickOuter, bRad),
              boundTickPaint,
            );
          }
          if (band >= 12.0) {
            final tRad = _lonToRad(i * 30.0 + (prevEnd + endDeg) / 2.0);
            _paintText(
              canvas,
              rulerGlyph,
              _polar(center, tr, tRad),
              color: AppTheme.gold.withValues(alpha: 0.95),
              fontSize: (band * 0.31).clamp(8.0, 20.0),
              bold: true,
              shadows: rulerShadows,
            );
          }
          prevEnd = endDeg;
        }
      } else {
        for (int d = 1; d < 6; d++) {
          final tickRad = _lonToRad(i * 30.0 + d * 5.0);
          canvas.drawLine(
            _polar(center, outer, tickRad),
            _polar(center, outer - 3.2 * s, tickRad),
            degTickPaint,
          );
        }
      }
    }
  }

  void _drawHouseRing(
      Canvas canvas, Offset center, ChartWheelGeometry geom, double radius) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final outer = geom.outerHouse;
    final inner = geom.innerHouse;
    if (cusps.length < 13) {
      canvas.drawCircle(
        center,
        outer,
        Paint()
          ..color = _structureInk(0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9 * s,
      );
      return;
    }

    final hAlpha = houseOpacity.clamp(0.0, 1.0);
    if (hAlpha > 0.01) {
      final borderPaint = Paint()
        ..color = AppTheme.border.withValues(alpha: 0.38 * hAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9 * s;

      canvas.drawCircle(center, outer, borderPaint);
      canvas.drawCircle(center, inner, borderPaint);

      final ascPaint = Paint()
        ..color = AppTheme.secondary.withValues(alpha: hAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9 * s;
      final mcPaint = Paint()
        ..color = AppTheme.primary.withValues(alpha: hAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.55 * s;

      for (int i = 1; i <= 12; i++) {
        final c1 = cusps[i];
        final c2 = i == 12 ? cusps[1] : cusps[i + 1];
        var diff = c2 - c1;
        if (diff < 0) diff += 360;

        // Subtle alternating house shading so angular/succedent/cadent houses read clearly
        if (i.isEven && outer > inner) {
          final sRad = _lonToRad(c1);
          final sweepRad = (clockwise ? diff : -diff) * math.pi / 180.0;
          canvas.drawPath(
            _annularSectorPath(center, inner, outer, sRad, sweepRad),
            Paint()
              ..color = AppTheme.text.withValues(alpha: 0.022 * hAlpha)
              ..style = PaintingStyle.fill,
          );
        }

        final rad = _lonToRad(c1);
        final isAngle = (i == 1 || i == 4 || i == 7 || i == 10);
        final paint = i == 1 || i == 7
            ? ascPaint
            : i == 4 || i == 10
                ? mcPaint
                : borderPaint;

        canvas.drawLine(
          _polar(center, inner, rad),
          _polar(center, outer, rad),
          paint,
        );

        // Crisp miniature arrowhead pointing outward along ASC and MC spokes
        if (i == 1 || i == 10) {
          final arrowTip = Offset(
            center.dx + (outer + 1.5 * s) * math.cos(rad),
            center.dy + (outer + 1.5 * s) * math.sin(rad),
          );
          final leftWing = Offset(
            center.dx + (outer - 4.0 * s) * math.cos(rad) - 2.4 * s * math.sin(rad),
            center.dy + (outer - 4.0 * s) * math.sin(rad) + 2.4 * s * math.cos(rad),
          );
          final rightWing = Offset(
            center.dx + (outer - 4.0 * s) * math.cos(rad) + 2.4 * s * math.sin(rad),
            center.dy + (outer - 4.0 * s) * math.sin(rad) - 2.4 * s * math.cos(rad),
          );
          final arrowPath = Path()
            ..moveTo(arrowTip.dx, arrowTip.dy)
            ..lineTo(leftWing.dx, leftWing.dy)
            ..lineTo(rightWing.dx, rightWing.dy)
            ..close();
          canvas.drawPath(
            arrowPath,
            Paint()
              ..color = (i == 1 ? AppTheme.secondary : AppTheme.primary)
                  .withValues(alpha: hAlpha)
              ..style = PaintingStyle.fill,
          );
        }

        final midRad = _lonToRad(c1 + diff / 2);
        final lr = (outer + inner) / 2;
        _paintText(
          canvas,
          i.toString(),
          Offset(center.dx + lr * math.cos(midRad),
              center.dy + lr * math.sin(midRad)),
          color: (isAngle
                  ? AppTheme.secondary.withValues(alpha: 0.85)
                  : AppTheme.textMuted)
              .withValues(alpha: hAlpha),
          fontSize: 8.2 * s,
          bold: isAngle,
        );
      }
    } else {
      // Houses faded away during freehand watch winding: keep a faint inner guide ring
      canvas.drawCircle(
        center,
        outer,
        Paint()
          ..color = _structureInk(0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 * s,
      );
    }

    final ascDeg = ascOverride ?? cusps[1];
    final mcDeg = mcOverride ?? cusps[10];
    final dscDeg = (ascDeg + 180.0) % 360.0;
    final icDeg = (mcDeg + 180.0) % 360.0;

    // Place angle callouts cleanly on the cusp spoke inside the house band so they never occlude zodiac sign glyphs.
    final houseSpan = (outer - inner).abs();
    final badgeR = houseSpan >= 14.0
        ? (inner + outer) * 0.5
        : math.max(geom.innerCore + 6.0 * s, geom.innerMansion - 6.0 * s);
    _drawAxisLabel(
      canvas,
      center,
      ascDeg,
      geom.innerCore,
      badgeR,
      radius,
      'ASC',
      AppTheme.secondary,
    );
    _drawAxisLabel(
      canvas,
      center,
      dscDeg,
      geom.innerCore,
      badgeR,
      radius,
      'DSC',
      AppTheme.secondary,
    );
    _drawAxisLabel(
      canvas,
      center,
      mcDeg,
      geom.innerCore,
      badgeR,
      radius,
      'MC',
      AppTheme.primary,
    );
    _drawAxisLabel(
      canvas,
      center,
      icDeg,
      geom.innerCore,
      badgeR,
      radius,
      'IC',
      AppTheme.primary,
    );
    if (vertexDeg != null) {
      _drawAxisLabel(
        canvas,
        center,
        vertexDeg!,
        geom.innerCore,
        badgeR,
        radius,
        'Vx',
        AppTheme.textMuted,
      );
    }
  }

  void _drawInnerDegreeScale(
    Canvas canvas,
    Offset center,
    double innerCore,
    double radius,
  ) {
    if (innerCore <= 14.0) return;
    final s = (radius / 160.0).clamp(0.75, 2.25);

    canvas.drawCircle(
      center,
      innerCore,
      Paint()
        ..color = _structureInk(0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9 * s,
    );

    final compact = radius < 140.0;
    final step = radius >= 105.0 ? 1 : 5;
    for (int deg = 0; deg < 360; deg += step) {
      final rad = _lonToRad(deg.toDouble());
      final double len;
      final Color tickColor;
      final double strokeWidth;

      if (deg % 30 == 0) {
        len = (compact ? 6.2 : 7.5) * s;
        tickColor = (constellations == null ? kZodiacColors[(deg ~/ 30) % 12] : AppTheme.textMuted)
            .withValues(alpha: 0.72);
        strokeWidth = 1.25 * s;
      } else if (deg % 10 == 0) {
        len = (compact ? 4.8 : 5.8) * s;
        tickColor = AppTheme.textMuted.withValues(alpha: 0.60);
        strokeWidth = 0.95 * s;
      } else if (deg % 5 == 0) {
        len = (compact ? 3.4 : 4.4) * s;
        tickColor = _structureInk(0.48);
        strokeWidth = 0.75 * s;
      } else {
        len = (compact ? 1.8 : 2.4) * s;
        tickColor = _structureInk(0.22);
        strokeWidth = 0.5 * s;
      }

      canvas.drawLine(
        Offset(center.dx + innerCore * math.cos(rad),
            center.dy + innerCore * math.sin(rad)),
        Offset(center.dx + (innerCore - len) * math.cos(rad),
            center.dy + (innerCore - len) * math.sin(rad)),
        Paint()
          ..color = tickColor
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawWatchHands(
    Canvas canvas,
    Offset center,
    double outerZodiac,
    double glyphR,
  ) {
    final whAlpha = watchHandOpacity.clamp(0.0, 1.0);
    if (whAlpha <= 0.01) return;

    final rawLons = planets.map((p) => (p['lon'] as num).toDouble()).toList();
    final stemLons = computeBlendedSpreadLongitudes(
      rawLons,
      spreadFactor,
      minGapDeg: planetGlyphSpreadDeg,
    );

    for (int i = 0; i < planets.length; i++) {
      final isDragged = draggingPlanetIndex == i;
      final rad = _lonToRad(stemLons[i]);
      final stemEndR = math.max(12.0, glyphR - 14.0);
      final endPt = Offset(
        center.dx + stemEndR * math.cos(rad),
        center.dy + stemEndR * math.sin(rad),
      );
      canvas.drawLine(
        center,
        endPt,
        Paint()
          ..color = (isDragged ? AppTheme.secondary : AppTheme.border)
              .withValues(alpha: (isDragged ? 0.78 : 0.28) * whAlpha)
          ..strokeWidth = isDragged ? 2.0 : 0.9
          ..strokeCap = StrokeCap.round,
      );

      if (isDragged) {
        final trueRad = _lonToRad(rawLons[i]);
        final needleStart = Offset(
          center.dx + math.min(outerZodiac - 4.0, glyphR + 12.0) * math.cos(trueRad),
          center.dy + math.min(outerZodiac - 4.0, glyphR + 12.0) * math.sin(trueRad),
        );
        final needleTip = Offset(
          center.dx + outerZodiac * math.cos(trueRad),
          center.dy + outerZodiac * math.sin(trueRad),
        );
        canvas.drawLine(
          needleStart,
          needleTip,
          Paint()
            ..color = AppTheme.secondary.withValues(alpha: 0.9 * whAlpha)
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    canvas.drawCircle(
      center,
      5.5,
      Paint()
        ..color = AppTheme.surface.withValues(alpha: 0.92 * whAlpha)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      5.5,
      Paint()
        ..color = AppTheme.secondary.withValues(alpha: 0.85 * whAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(
      center,
      2.2,
      Paint()
        ..color = AppTheme.primary.withValues(alpha: 0.95 * whAlpha)
        ..style = PaintingStyle.fill,
    );
  }

  void _drawAxisLabel(
    Canvas canvas,
    Offset center,
    double lon,
    double innerCore,
    double badgeR,
    double radius,
    String label,
    Color color,
  ) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final rad = _lonToRad(lon);
    final tickInner = Offset(
      center.dx + math.max(8.0, innerCore - 7.5 * s) * math.cos(rad),
      center.dy + math.max(8.0, innerCore - 7.5 * s) * math.sin(rad),
    );
    final tickOuter = Offset(
      center.dx + (innerCore + 3.0 * s) * math.cos(rad),
      center.dy + (innerCore + 3.0 * s) * math.sin(rad),
    );
    canvas.drawLine(
      tickInner,
      tickOuter,
      Paint()
        ..color = color.withValues(alpha: 0.85)
        ..strokeWidth = 1.35 * s
        ..strokeCap = StrokeCap.round,
    );

    final dotPt = Offset(
      center.dx + innerCore * math.cos(rad),
      center.dy + innerCore * math.sin(rad),
    );
    canvas.drawCircle(dotPt, 2.4 * s, Paint()..color = color);

    final badgeCenter = Offset(
      center.dx + badgeR * math.cos(rad),
      center.dy + badgeR * math.sin(rad),
    );
    if (!showDegreeIndicators || radius < 85.0) {
      _paintText(canvas, label, badgeCenter, color: color, fontSize: 9.0 * s, bold: true);
      return;
    }

    final degLabel = formatChartDegreeLabel(
      lon,
      includeMinutes: radius >= 135.0,
      includeSignGlyph: radius >= 150.0,
      precision: degreeLabelPrecision,
      absolute: constellations != null,
    );
    final compact = radius < 140.0;
    final labelTp = _layoutTp(
      label,
      style: TextStyle(
        color: color,
        fontSize: (compact ? 7.6 : 8.4) * s,
        fontWeight: FontWeight.w800,
        height: 1.0,
      ),
    );
    final degTp = _layoutTp(
      degLabel,
      style: TextStyle(
        color: AppTheme.text,
        fontSize: (compact ? 6.8 : 7.5) * s,
        fontFamily: 'AstroSymbols',
        fontWeight: FontWeight.w600,
        height: 1.05,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    final boxW = math.max(labelTp.width, degTp.width) + 6.0 * s;
    final boxH = labelTp.height + degTp.height + 4.0 * s;
    _drawHaloPill(
      canvas,
      center: badgeCenter,
      width: boxW,
      height: boxH,
      radius: 6.0 * s,
      fillAlpha: 0.94,
      borderColor: color.withValues(alpha: 0.78),
      borderWidth: 0.9 * s,
    );
    labelTp.paint(
      canvas,
      Offset(
        badgeCenter.dx - labelTp.width / 2,
        badgeCenter.dy - boxH / 2 + 1.8 * s,
      ),
    );
    degTp.paint(
      canvas,
      Offset(
        badgeCenter.dx - degTp.width / 2,
        badgeCenter.dy - boxH / 2 + 2.2 * s + labelTp.height,
      ),
    );
  }

  void _drawUncertaintyArcs(Canvas canvas, Offset center, double arcR) {
    if (arcR <= 16) return;
    final rect = Rect.fromCircle(center: center, radius: arcR);
    for (int i = 0; i < planets.length; i++) {
      final p = planets[i];
      final span = (p['uncertaintySpanDeg'] as num?)?.toDouble() ?? 0.0;
      if (span < 0.4) continue;
      final startLon = (p['arcStartLon'] as num?)?.toDouble() ??
          (p['lon'] as num?)?.toDouble() ??
          0.0;
      final startRad = _lonToRad(startLon);
      final sign = clockwise ? 1.0 : -1.0;
      final sweepRad = sign * (span.clamp(0.4, 360.0) * math.pi / 180.0);
      final isSelected = selectedPlanetIndex == i;
      final color = isSelected
          ? AppTheme.secondary
          : AppTheme.warning;

      canvas.drawArc(
        rect,
        startRad,
        sweepRad,
        false,
        Paint()
          ..color = color.withValues(alpha: isSelected ? 0.55 : 0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 7.0 : 5.0
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawCrossAspects(Canvas canvas, Offset center, double r) {
    if (r <= 10) return;
    final s = (r / 75.0).clamp(0.75, 2.25);
    final innerByName = <String, double>{};
    for (final p in planets) {
      innerByName[p['name'] as String] = (p['lon'] as num).toDouble();
    }
    final extraByName = <String, double>{};
    for (final ring in extraRings) {
      for (final p in ring.planets) {
        final bName = p['name'] as String? ?? '';
        final bLon = (p['lon'] as num).toDouble();
        extraByName['$bName (${ring.label})'] = bLon;
        extraByName.putIfAbsent(bName, () => bLon);
      }
    }
    final outerByName = <String, double>{};
    for (final p in outerPlanets) {
      outerByName[p['name'] as String] = (p['lon'] as num).toDouble();
    }
    for (final asp in crossAspects) {
      final aKey = asp['bodyA'] as String? ?? '';
      final bKey = asp['bodyB'] as String? ?? '';
      if (hiddenAspectBodies.contains(aKey) || hiddenAspectBodies.contains(bKey)) {
        continue;
      }
      final lonA = innerByName[aKey] ?? outerByName[aKey] ?? extraByName[aKey];
      final lonB = outerByName[bKey] ?? innerByName[bKey] ?? extraByName[bKey];
      if (lonA == null || lonB == null) continue;
      final name =
          (asp['aspectName'] as String?) ?? (asp['type'] as String?) ?? '';
      final color = kAspectColors[name] ?? AppTheme.textMuted;
      final orb =
          (asp['orbDeg'] as num?)?.toDouble() ?? (asp['orb'] as num?)?.toDouble() ?? 3.0;
      final certain = asp['certain'] != false;
      final rad1 = _lonToRad(lonA);
      final rad2 = _lonToRad(lonB);
      final exactFactor = orb < 1.0 ? 0.74 : (orb < 3.0 ? 0.50 : 0.26);
      _drawStyledAspectLine(
        canvas,
        Offset(center.dx + r * math.cos(rad1), center.dy + r * math.sin(rad1)),
        Offset(center.dx + r * math.cos(rad2), center.dy + r * math.sin(rad2)),
        Paint()
          ..color = color.withValues(alpha: certain ? exactFactor : 0.22)
          ..strokeWidth = (certain ? (orb < 1.0 ? 1.5 : 1.15) : 0.85) * s,
        name,
      );
    }
  }

  void _drawExtraRings(
      Canvas canvas, Offset center, ChartWheelGeometry geom) {
    final s = (geom.outerZodiac / 145.0).clamp(0.75, 2.25);
    final visible = math.min(extraRings.length, geom.extraRingRadii.length);
    for (int rIdx = 0; rIdx < visible; rIdx++) {
      final ring = extraRings[rIdx];
      final ringR = geom.extraRingRadii[rIdx];
      final boundaryR = geom.outerZodiac + (rIdx + 1) * (ringR - geom.outerZodiac) * 2 / (2 * rIdx + 1);
      canvas.drawCircle(
        center,
        boundaryR,
        Paint()
          ..color = ring.color.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 * s,
      );
      if (ring.planets.isEmpty) continue;
      final rawLons =
          ring.planets.map((p) => (p['lon'] as num).toDouble()).toList();
      final spreadLons = computeSpreadLongitudes(rawLons, minGapDeg: 8.0);
      for (int i = 0; i < ring.planets.length; i++) {
        final p = ring.planets[i];
        final trueRad = _lonToRad(rawLons[i]);
        final visualRad = _lonToRad(spreadLons[i]);
        final dotPt = Offset(
          center.dx + (geom.outerZodiac + 2.0 * s) * math.cos(trueRad),
          center.dy + (geom.outerZodiac + 2.0 * s) * math.sin(trueRad),
        );
        canvas.drawLine(
          Offset(
            center.dx + (geom.outerZodiac - 2.5 * s) * math.cos(trueRad),
            center.dy + (geom.outerZodiac - 2.5 * s) * math.sin(trueRad),
          ),
          Offset(
            center.dx + (geom.outerZodiac + 3.5 * s) * math.cos(trueRad),
            center.dy + (geom.outerZodiac + 3.5 * s) * math.sin(trueRad),
          ),
          Paint()
            ..color = ring.color.withValues(alpha: 0.72)
            ..strokeWidth = 1.0 * s,
        );
        final glyphPt = Offset(
          center.dx + ringR * math.cos(visualRad),
          center.dy + ringR * math.sin(visualRad),
        );
        canvas.drawCircle(dotPt, 1.8 * s, Paint()..color = ring.color);
        _paintText(
          canvas,
          _displayGlyphText(p),
          glyphPt,
          color: ring.color,
          fontSize: 11.0 * s,
          bold: true,
        );
      }
    }
  }

  void _drawOuterPlanets(
      Canvas canvas, Offset center, double radius, ChartWheelGeometry geom) {
    if (outerPlanets.isEmpty) return;
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final outerZodiac = geom.extraRingRadii.isNotEmpty
        ? (geom.extraRingRadii.last + 8.0 * s)
        : geom.outerZodiac;
    final showOuterDeg =
        showDegreeIndicators && radius >= 120.0 && (geom.outerPlanetR - outerZodiac) >= 16.0;
    final planetR = showOuterDeg ? (radius - 10.5 * s) : geom.outerPlanetR;
    final degR = outerZodiac + 10.5 * s;
    final rawLons =
        outerPlanets.map((p) => (p['lon'] as num).toDouble()).toList();
    final spreadLons =
        computeSpreadLongitudes(rawLons, minGapDeg: planetGlyphSpreadDeg);
    for (int i = 0; i < outerPlanets.length; i++) {
      final p = outerPlanets[i];
      final trueRad = _lonToRad(rawLons[i]);
      final visualRad = _lonToRad(spreadLons[i]);
      final dotPt = Offset(
        center.dx + (outerZodiac + 2.5 * s) * math.cos(trueRad),
        center.dy + (outerZodiac + 2.5 * s) * math.sin(trueRad),
      );
      canvas.drawLine(
        Offset(
          center.dx + (outerZodiac - 3.0 * s) * math.cos(trueRad),
          center.dy + (outerZodiac - 3.0 * s) * math.sin(trueRad),
        ),
        Offset(
          center.dx + (outerZodiac + 4.5 * s) * math.cos(trueRad),
          center.dy + (outerZodiac + 4.5 * s) * math.sin(trueRad),
        ),
        Paint()
          ..color = AppTheme.secondary.withValues(alpha: 0.72)
          ..strokeWidth = 1.0 * s,
      );
      final glyphPt = Offset(
        center.dx + planetR * math.cos(visualRad),
        center.dy + planetR * math.sin(visualRad),
      );
      final midOuterR = (outerZodiac + planetR) * 0.52;
      final ctrlOuterPt = Offset(
        center.dx + midOuterR * math.cos(trueRad),
        center.dy + midOuterR * math.sin(trueRad),
      );
      final outerLeaderPath = Path()
        ..moveTo(dotPt.dx, dotPt.dy)
        ..quadraticBezierTo(ctrlOuterPt.dx, ctrlOuterPt.dy, glyphPt.dx, glyphPt.dy);
      canvas.drawPath(
        outerLeaderPath,
        Paint()
          ..color = AppTheme.secondary.withValues(alpha: 0.44)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85 * s
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        dotPt,
        3.2 * s,
        Paint()
          ..color = AppTheme.background.withValues(alpha: 0.85)
          ..style = PaintingStyle.fill,
      );
      final vargaConjunct = p['conjunctVargaLagna'] == true ||
          p['conjunctVargaLagnaLord'] == true;
      final outerColor = vargaConjunct ? AppTheme.gold : AppTheme.secondary;
      canvas.drawCircle(dotPt, 2.3 * s, Paint()..color = outerColor);
      _paintText(
        canvas,
        _displayGlyphText(p),
        glyphPt,
        color: outerColor,
        fontSize: (radius < 140.0 ? 11.0 : 12.8) * s,
        bold: true,
      );
      if (showOuterDeg) {
        final degPt = Offset(
          center.dx + degR * math.cos(visualRad),
          center.dy + degR * math.sin(visualRad),
        );
        _paintHaloDegreeLabel(
          canvas,
          formatChartDegreeLabel(
            rawLons[i],
            includeMinutes: false,
            precision: degreeLabelPrecision,
            absolute: constellations != null,
          ),
          degPt,
          textColor: AppTheme.secondary.withValues(alpha: 0.94),
          fontSize: (radius < 140.0 ? 7.2 : 7.8) * s,
          bold: true,
        );
      }
    }
  }

  /// Structural ink for rings, ticks and grids.
  ///
  /// `AppTheme.border` is a ~1.45:1 hairline on dark: ideal for list
  /// separators, too faint for chart geometry. Mixing the *text* tone at a
  /// reduced alpha keeps the chart quiet but legible (~2.2:1 on dark).
  Color _structureInk(double alpha) =>
      AppTheme.textMuted.withValues(alpha: (alpha * 0.62).clamp(0.0, 1.0));

  void _drawAspects(Canvas canvas, Offset center, double r) {
    if (r <= 10) return;
    final s = (r / 75.0).clamp(0.75, 2.25);
    final lonByName = <String, double>{};
    for (final p in planets) {
      lonByName[p['name'] as String] = (p['lon'] as num).toDouble();
    }

    if (aspects.isNotEmpty) {
      for (final asp in aspects) {
        if (hiddenAspectBodies.contains(asp['bodyA']) ||
            hiddenAspectBodies.contains(asp['bodyB'])) {
          continue;
        }
        final lonA = lonByName[asp['bodyA']];
        final lonB = lonByName[asp['bodyB']];
        if (lonA == null || lonB == null) continue;
        final name =
            (asp['aspectName'] as String?) ?? (asp['type'] as String?) ?? '';
        final color = kAspectColors[name] ?? AppTheme.textMuted;
        final orb = (asp['orbDeg'] as num?)?.toDouble() ??
            (asp['orb'] as num?)?.toDouble() ??
            3.0;
        final rad1 = _lonToRad(lonA);
        final rad2 = _lonToRad(lonB);
        final p1 =
            Offset(center.dx + r * math.cos(rad1), center.dy + r * math.sin(rad1));
        final p2 =
            Offset(center.dx + r * math.cos(rad2), center.dy + r * math.sin(rad2));
        final highlighted = selectedPlanetIndex != null &&
            selectedPlanetIndex! < planets.length &&
            (planets[selectedPlanetIndex!]['name'] == asp['bodyA'] ||
                planets[selectedPlanetIndex!]['name'] == asp['bodyB']);
        final baseAlpha = orb < 1.0 ? 0.88 : (orb < 3.0 ? 0.52 : 0.18);
        final effAlpha = selectedPlanetIndex != null
            ? (highlighted ? 0.94 : 0.09)
            : baseAlpha;
        final baseWidth = orb < 1.0
            ? 1.80
            : (orb < 3.0 ? 1.25 : 0.72);
        final effWidth = (highlighted
                ? 2.0
                : (name == 'Conjunction' ? baseWidth * 1.2 : baseWidth)) *
            s;
        _drawStyledAspectLine(
          canvas,
          p1,
          p2,
          Paint()
            ..color = color.withValues(alpha: effAlpha)
            ..strokeWidth = effWidth,
          name,
        );
      }
      return;
    }

    final selectedName = (selectedPlanetIndex != null &&
            selectedPlanetIndex! < planets.length)
        ? planets[selectedPlanetIndex!]['name'] as String?
        : null;
    final lons = planets.map((p) => (p['lon'] as num).toDouble()).toList();
    for (int i = 0; i < lons.length; i++) {
      if (hiddenAspectBodies.contains(planets[i]['name'])) continue;
      for (int j = i + 1; j < lons.length; j++) {
        if (hiddenAspectBodies.contains(planets[j]['name'])) continue;
        var diff = (lons[i] - lons[j]).abs() % 360;
        if (diff > 180) diff = 360 - diff;
        Color? color;
        String aspectName = '';
        double exactOrb = 8.0;
        if (diff <= 8) {
          aspectName = 'Conjunction';
          exactOrb = diff;
        } else if ((diff - 180).abs() <= 8) {
          aspectName = 'Opposition';
          exactOrb = (diff - 180).abs();
        } else if ((diff - 120).abs() <= 6) {
          aspectName = 'Trine';
          exactOrb = (diff - 120).abs();
        } else if ((diff - 90).abs() <= 6) {
          aspectName = 'Square';
          exactOrb = (diff - 90).abs();
        } else if ((diff - 60).abs() <= 4) {
          aspectName = 'Sextile';
          exactOrb = (diff - 60).abs();
        } else if ((diff - 150).abs() <= 3) {
          aspectName = 'Quincunx';
          exactOrb = (diff - 150).abs();
        }
        if (aspectName.isEmpty) continue;
        color = kAspectColors[aspectName] ?? AppTheme.textMuted;
        final highlighted = selectedPlanetIndex != null &&
            (selectedPlanetIndex == i ||
                selectedPlanetIndex == j ||
                selectedName == planets[i]['name'] ||
                selectedName == planets[j]['name']);
        final baseAlpha = exactOrb < 1.0 ? 0.68 : (exactOrb < 3.0 ? 0.44 : 0.25);
        final effAlpha = selectedPlanetIndex != null
            ? (highlighted ? 0.92 : 0.09)
            : baseAlpha;
        final rad1 = _lonToRad(lons[i]);
        final rad2 = _lonToRad(lons[j]);
        _drawStyledAspectLine(
          canvas,
          Offset(center.dx + r * math.cos(rad1), center.dy + r * math.sin(rad1)),
          Offset(center.dx + r * math.cos(rad2), center.dy + r * math.sin(rad2)),
          Paint()
            ..color = color.withValues(alpha: effAlpha)
            ..strokeWidth = (highlighted ? 1.9 : (exactOrb < 1.0 ? 1.35 : 0.95)) *
                s *
                AppThemeController.instance.chartAppearance.aspectLineScale,
          aspectName,
        );
      }
    }
  }

  void _drawStyledAspectLine(
    Canvas canvas,
    Offset p1,
    Offset p2,
    Paint paint,
    String aspectName,
  ) {
    if (!dashAspects) {
      canvas.drawLine(p1, p2, paint);
      return;
    }
    final List<double>? pattern;
    if (aspectName == 'Opposition') {
      pattern = const [10.0, 5.0];
    } else if (aspectName == 'Square') {
      pattern = const [5.0, 4.0];
    } else if (aspectName == 'Sextile') {
      pattern = const [8.0, 4.0, 2.0, 4.0];
    } else if (aspectName == 'Quincunx') {
      pattern = const [2.2, 4.2];
    } else {
      pattern = null; // Solid line for Conjunction & Trine
    }
    if (pattern == null) {
      final boldPaint = Paint()
        ..color = paint.color
        ..strokeWidth = aspectName == 'Conjunction' ? paint.strokeWidth * 1.35 : paint.strokeWidth
        ..style = PaintingStyle.stroke;
      canvas.drawLine(p1, p2, boldPaint);
      return;
    }
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final total = math.sqrt(dx * dx + dy * dy);
    if (total < 1.0) return;
    final ux = dx / total;
    final uy = dy / total;
    double dist = 0.0;
    int idx = 0;
    bool draw = true;
    while (dist < total) {
      final seg = pattern[idx % pattern.length];
      final next = math.min(total, dist + seg);
      if (draw) {
        canvas.drawLine(
          Offset(p1.dx + ux * dist, p1.dy + uy * dist),
          Offset(p1.dx + ux * next, p1.dy + uy * next),
          paint,
        );
      }
      dist = next;
      draw = !draw;
      idx++;
    }
  }

  void _drawLotMarkers(
      Canvas canvas, Offset center, double innerHouse, double aspectR) {
    for (final lot in lots) {
      final name = lot['name'] as String? ?? '';
      if (name != 'Fortune' && name != 'Spirit') continue;
      final lon = (lot['lon'] as num?)?.toDouble();
      if (lon == null) continue;
      final rad = _lonToRad(lon);
      final glyph = name == 'Fortune' ? '⊗' : '⊕';
      final color = name == 'Fortune' ? AppTheme.gold : AppTheme.secondary;
      final markerR = math.max(12.0, aspectR - 10.0);
      if (markerR <= 14) continue;
      canvas.drawLine(
        Offset(center.dx + innerHouse * math.cos(rad),
            center.dy + innerHouse * math.sin(rad)),
        Offset(center.dx + (markerR + 7) * math.cos(rad),
            center.dy + (markerR + 7) * math.sin(rad)),
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..strokeWidth = 0.8,
      );
      _paintText(
        canvas,
        glyph,
        Offset(center.dx + markerR * math.cos(rad),
            center.dy + markerR * math.sin(rad)),
        color: color,
        fontSize: 11,
        bold: true,
      );
    }
  }

  String _shortOverlayName(String raw, int maxLen) {
    var clean = raw.trim();
    for (final prefix in const ['Part of ', 'Lot of ']) {
      if (clean.startsWith(prefix)) {
        clean = clean.substring(prefix.length).trim();
      }
    }
    final parenIdx = clean.indexOf('(');
    if (parenIdx > 2) {
      clean = clean.substring(0, parenIdx).trim();
    }
    if (clean.length <= maxLen) return clean;
    return clean.substring(0, maxLen);
  }

  void _drawArabicPartMarkers(
    Canvas canvas,
    Offset center,
    ChartWheelGeometry geom,
  ) {
    final visibleParts = arabicParts.take(24).toList();
    if (visibleParts.isEmpty) return;
    final rawLons =
        visibleParts.map((p) => (p['lon'] as num).toDouble()).toList();
    final spreadLons = computeSpreadLongitudes(rawLons, minGapDeg: 9.0);
    final bandSpan = math.max(18.0, geom.innerHouse - geom.aspectR);
    final glyphR = geom.aspectR + bandSpan * 0.42;
    final labelR = math.max(geom.aspectR + 8.0, glyphR - 11.0);
    final tickInnerR = geom.innerHouse - 3.5;

    for (int i = 0; i < visibleParts.length; i++) {
      final part = visibleParts[i];
      final trueRad = _lonToRad(rawLons[i]);
      final visualRad = _lonToRad(spreadLons[i]);
      final color = AppTheme.gold;

      final tickStart = Offset(
        center.dx + geom.innerHouse * math.cos(trueRad),
        center.dy + geom.innerHouse * math.sin(trueRad),
      );
      final tickEnd = Offset(
        center.dx + tickInnerR * math.cos(trueRad),
        center.dy + tickInnerR * math.sin(trueRad),
      );
      final glyphPt = Offset(
        center.dx + glyphR * math.cos(visualRad),
        center.dy + glyphR * math.sin(visualRad),
      );
      canvas.drawLine(
        tickStart,
        tickEnd,
        Paint()
          ..color = color.withValues(alpha: 0.85)
          ..strokeWidth = 1.1,
      );
      canvas.drawLine(
        tickEnd,
        glyphPt,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..strokeWidth = 0.75,
      );

      final diamond = Path()
        ..moveTo(glyphPt.dx, glyphPt.dy - 3.6)
        ..lineTo(glyphPt.dx + 3.6, glyphPt.dy)
        ..lineTo(glyphPt.dx, glyphPt.dy + 3.6)
        ..lineTo(glyphPt.dx - 3.6, glyphPt.dy)
        ..close();
      canvas.drawPath(
        diamond,
        Paint()
          ..color = color.withValues(alpha: 0.22)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        diamond,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );

      if (bandSpan >= 28.0) {
        final name = (part['name'] as String?) ?? '';
        _paintText(
          canvas,
          _shortOverlayName(name, 7),
          Offset(
            center.dx + labelR * math.cos(visualRad),
            center.dy + labelR * math.sin(visualRad),
          ),
          color: color.withValues(alpha: 0.92),
          fontSize: 8.0,
          bold: true,
        );
      }
    }
  }

  void _drawFixedStarMarkers(
    Canvas canvas,
    Offset center,
    ChartWheelGeometry geom,
    double radius, {
    required bool hasOuter,
  }) {
    final visibleStars = fixedStars.take(32).toList();
    if (visibleStars.isEmpty) return;
    final rimR = geom.extraRingRadii.isNotEmpty
        ? (geom.extraRingRadii.last + 6.0)
        : geom.outerZodiac;
    final rawLons =
        visibleStars.map((s) => (s['lon'] as num).toDouble()).toList();
    final spreadLons = computeSpreadLongitudes(rawLons, minGapDeg: 9.5);
    final availableOuter = radius - rimR;
    final starGlyphR = math.min(
      radius - 5.0,
      rimR + (hasOuter ? 7.5 : math.min(9.5, math.max(5.5, availableOuter * 0.48))),
    );
    final starLabelR = starGlyphR + 9.0;
    final showNames = !hasOuter && availableOuter >= 18.0 && starLabelR <= radius - 3.5;

    for (int i = 0; i < visibleStars.length; i++) {
      final star = visibleStars[i];
      final trueRad = _lonToRad(rawLons[i]);
      final visualRad = _lonToRad(spreadLons[i]);
      final contacts = (star['contacts'] as List?) ?? const [];
      final hasContact = contacts.isNotEmpty;
      final isRoyal = star['isRoyal'] == true;
      final color = hasContact
          ? AppTheme.gold
          : (isRoyal
              ? AppTheme.secondary.withValues(alpha: 0.88)
              : AppTheme.textMuted.withValues(alpha: 0.78));

      canvas.drawLine(
        Offset(
          center.dx + (rimR - 1.5) * math.cos(trueRad),
          center.dy + (rimR - 1.5) * math.sin(trueRad),
        ),
        Offset(
          center.dx + (rimR + 3.0) * math.cos(trueRad),
          center.dy + (rimR + 3.0) * math.sin(trueRad),
        ),
        Paint()
          ..color = color.withValues(alpha: hasContact ? 0.95 : 0.65)
          ..strokeWidth = hasContact ? 1.3 : 0.9,
      );

      final glyphPt = Offset(
        center.dx + starGlyphR * math.cos(visualRad),
        center.dy + starGlyphR * math.sin(visualRad),
      );
      if (hasContact) {
        canvas.drawCircle(
          glyphPt,
          5.0,
          Paint()..color = AppTheme.gold.withValues(alpha: 0.16),
        );
      }
      _paintText(
        canvas,
        '✦',
        glyphPt,
        color: color,
        fontSize: hasContact ? 10.5 : 8.5,
        bold: hasContact || isRoyal,
      );

      if (showNames) {
        final name = (star['name'] as String?) ?? '';
        _paintText(
          canvas,
          _shortOverlayName(name, 8),
          Offset(
            center.dx + starLabelR * math.cos(visualRad),
            center.dy + starLabelR * math.sin(visualRad),
          ),
          color: color.withValues(alpha: hasContact ? 0.96 : 0.80),
          fontSize: 7.2,
          bold: hasContact,
        );
      }
    }
  }

  /// All midpoints as fine ticks on a ring just inside the houses, with
  /// pair glyphs spread apart so they stay legible.
  void _drawMidpointMarkers(
    Canvas canvas,
    Offset center,
    ChartWheelGeometry geom,
    double radius,
  ) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final rawLons = midpoints
        .map((m) => ((m['lon'] as num?)?.toDouble() ?? 0.0) % 360.0)
        .toList();
    final spreadLons =
        computeBlendedSpreadLongitudes(rawLons, spreadFactor, minGapDeg: 5.5);
    final ringR = math.max(geom.aspectR + 4.0 * s, geom.innerHouse - 14.0 * s);
    final labelR = ringR - 9.0 * s;
    final color = AppTheme.secondary.withValues(alpha: 0.85);
    final tick = Paint()
      ..color = color
      ..strokeWidth = 0.9;
    for (var i = 0; i < midpoints.length; i++) {
      final trueRad = _lonToRad(rawLons[i]);
      final visualRad = _lonToRad(spreadLons[i]);
      final dir = Offset(math.cos(trueRad), math.sin(trueRad));
      canvas.drawLine(
        center + dir * (ringR - 3.0 * s),
        center + dir * (ringR + 3.0 * s),
        tick,
      );
      final pair = (midpoints[i]['pair'] as String?) ?? '';
      final slash = pair.indexOf('/');
      final label = slash > 0 ? bodyGlyph(pair) : pair;
      _paintText(
        canvas,
        label,
        center + Offset(math.cos(visualRad), math.sin(visualRad)) * labelR,
        color: color,
        fontSize: (6.2 * s).clamp(5.5, 8.5),
      );
    }
  }

  void _drawAsteroidMarkers(
    Canvas canvas,
    Offset center,
    ChartWheelGeometry geom,
    double radius,
  ) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final prioritized = List<Map<String, dynamic>>.from(asteroids)
      ..sort((a, b) {
        final ca = ((a['contacts'] as List?)?.isNotEmpty ?? false) ? 0 : 1;
        final cb = ((b['contacts'] as List?)?.isNotEmpty ?? false) ? 0 : 1;
        if (ca != cb) return ca.compareTo(cb);
        final na = (a['mpcNumber'] as num?)?.toInt() ?? 99999;
        final nb = (b['mpcNumber'] as num?)?.toInt() ?? 99999;
        return na.compareTo(nb);
      });
    final visible = prioritized.take(24).toList();
    if (visible.isEmpty) return;

    final rawLons = visible
        .map((a) => ((a['lon'] as num?)?.toDouble() ?? 0.0) % 360.0)
        .toList();
    final spreadLons = computeBlendedSpreadLongitudes(
      rawLons,
      spreadFactor,
      minGapDeg: 9.0,
    );
    final ringR = math.max(geom.aspectR + 8.5 * s, geom.innerHouse - 6.0 * s);
    final labelR = math.max(geom.aspectR + 2.5 * s, ringR - 10.5 * s);

    for (var i = 0; i < visible.length; i++) {
      final ast = visible[i];
      final trueRad = _lonToRad(rawLons[i]);
      final visualRad = _lonToRad(spreadLons[i]);
      final contacts = (ast['contacts'] as List?) ?? const [];
      final hasContact = contacts.isNotEmpty;
      final isRet = ast['isRetrograde'] == true ||
          ast['retrograde'] == true ||
          (((ast['speedLon'] ?? ast['speed']) as num?)?.toDouble() ?? 0.0) < 0;
      final color = hasContact
          ? AppTheme.secondary
          : AppTheme.gold.withValues(alpha: 0.78);

      final p = Offset(
        center.dx + ringR * math.cos(trueRad),
        center.dy + ringR * math.sin(trueRad),
      );
      final d = 2.6 * s;
      final diamond = Path()
        ..moveTo(p.dx, p.dy - d)
        ..lineTo(p.dx + d, p.dy)
        ..lineTo(p.dx, p.dy + d)
        ..lineTo(p.dx - d, p.dy)
        ..close();
      canvas.drawPath(
        diamond,
        Paint()
          ..color = color
          ..style = hasContact ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );

      final rawName = ((ast['name'] as String?) ?? '${ast['mpcNumber'] ?? ''}').trim();
      final shortCode = rawName.length <= 4
          ? rawName
          : '${rawName.substring(0, 3)}${isRet ? '℞' : ''}';
      _paintText(
        canvas,
        shortCode,
        Offset(
          center.dx + labelR * math.cos(visualRad),
          center.dy + labelR * math.sin(visualRad),
        ),
        color: color,
        fontSize: (7.0 * s).clamp(6.5, 9.5),
        bold: hasContact,
      );
    }
  }

  void _drawVargaCornerBadge(Canvas canvas, Size size, double radius) {
    final norm = normalizeVargaCode(vargaDivision);
    if (norm == 'D1') return;
    final meta = vargaMetaForCode(norm);
    final label = radius < 95 ? norm : '$norm • ${meta.sanskrit}';
    final fontSize = radius < 95 ? 8.5 : 10.0;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: AppTheme.gold,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(48.0, size.width * 0.44));
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6.0, 6.0, tp.width + 14.0, tp.height + 6.0),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = AppTheme.surface.withValues(alpha: 0.90),
    );
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = AppTheme.gold.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    tp.paint(canvas, const Offset(13.0, 9.0));
  }

  void _drawPlanetTicksAndDots(
    Canvas canvas,
    Offset center,
    ChartWheelGeometry geom,
    double radius,
  ) {
    final s = (radius / 160.0).clamp(0.75, 2.25);
    final innerCore = geom.innerCore;
    final glyphR = geom.glyphR;
    final rawLons = planets.map((p) => (p['lon'] as num).toDouble()).toList();
    final spreadLons = computeBlendedSpreadLongitudes(
      rawLons,
      spreadFactor,
      minGapDeg: planetGlyphSpreadDeg,
    );

    // Precompute circular neighbor order for crowded-cluster staggering
    final n = planets.length;
    final sortedIdx = List<int>.generate(n, (i) => i)
      ..sort((a, b) => spreadLons[a].compareTo(spreadLons[b]));
    final minGapByIdx = List<double>.filled(n, 360.0);
    final clusterRankByIdx = List<int>.filled(n, 0);
    if (n > 1) {
      for (int k = 0; k < n; k++) {
        final cur = sortedIdx[k];
        final prev = sortedIdx[(k - 1 + n) % n];
        final next = sortedIdx[(k + 1) % n];
        final gapPrev = signedAngleDiffDeg(spreadLons[prev], spreadLons[cur]).abs();
        final gapNext = signedAngleDiffDeg(spreadLons[cur], spreadLons[next]).abs();
        minGapByIdx[cur] = math.min(gapPrev, gapNext);
        if (gapPrev < 14.0) {
          clusterRankByIdx[cur] = clusterRankByIdx[prev] + 1;
        }
      }
    }

    final degreeLabels = <_DegreeLabel>[];
    for (int i = 0; i < n; i++) {
      final p = planets[i];
      final trueRad = _lonToRad(rawLons[i]);
      final visualRad = _lonToRad(spreadLons[i]);
      final isSelected =
          selectedPlanetIndex == i || draggingPlanetIndex == i;
      final accent = isSelected ? AppTheme.secondary : AppTheme.primary;

      // Exact radial pointer crossing the inner 360° degree ruler
      final rulerInner = Offset(
        center.dx + math.max(8.0, innerCore - 7.0 * s) * math.cos(trueRad),
        center.dy + math.max(8.0, innerCore - 7.0 * s) * math.sin(trueRad),
      );
      final rulerOuter = Offset(
        center.dx + (innerCore + 3.0 * s) * math.cos(trueRad),
        center.dy + (innerCore + 3.0 * s) * math.sin(trueRad),
      );
      canvas.drawLine(
        rulerInner,
        rulerOuter,
        Paint()
          ..color = accent.withValues(alpha: isSelected ? 0.95 : 0.72)
          ..strokeWidth = (isSelected ? 1.6 : 1.15) * s,
      );

      final dotPt = Offset(center.dx + innerCore * math.cos(trueRad),
          center.dy + innerCore * math.sin(trueRad));
      final leaderMidR = (innerCore + glyphR) * 0.54;
      final leaderCtrlPt = Offset(
        center.dx + leaderMidR * math.cos(trueRad),
        center.dy + leaderMidR * math.sin(trueRad),
      );
      final tickEnd = Offset(center.dx + (glyphR + 9.0 * s) * math.cos(visualRad),
          center.dy + (glyphR + 9.0 * s) * math.sin(visualRad));

      final leaderPath = Path()
        ..moveTo(dotPt.dx, dotPt.dy)
        ..quadraticBezierTo(
          leaderCtrlPt.dx,
          leaderCtrlPt.dy,
          tickEnd.dx,
          tickEnd.dy,
        );
      canvas.drawPath(
        leaderPath,
        Paint()
          ..color = accent.withValues(alpha: isSelected ? 0.90 : 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (isSelected ? 1.5 : 0.85) * s
          ..strokeCap = StrokeCap.round,
      );

      canvas.drawCircle(
        dotPt,
        (isSelected ? 4.0 : 2.8) * s + 1.0 * s,
        Paint()..color = AppTheme.background.withValues(alpha: 0.88),
      );
      canvas.drawCircle(
        dotPt,
        (isSelected ? 4.0 : 2.8) * s,
        Paint()
          ..color = isSelected
              ? AppTheme.secondary
              : AppTheme.primary.withValues(alpha: 0.92),
      );

      if (drawInnerPlanetGlyphs) {
        final glyphCenter = Offset(
          center.dx + glyphR * math.cos(visualRad),
          center.dy + glyphR * math.sin(visualRad),
        );
        final glyphColor = isSelected
            ? AppTheme.secondary
            : (glyphStyle.overrideFor(_bodyKey(p))?.colorValue ??
                AppTheme.text);
        _drawBodyGlyph(
          canvas,
          p,
          glyphCenter,
          (radius < 140.0 ? 11.5 : 13.5) * s,
          glyphColor,
        );
        final pName = ((p['name'] as String?) ?? '').trim().toLowerCase();
        final masterName = masterOfNativityPlanetName?.trim().toLowerCase();
        if (traditionalLensActive &&
            masterName != null &&
            masterName.isNotEmpty &&
            masterName != 'sun' &&
            pName == masterName) {
          drawSubtleCrown(
            canvas,
            glyphCenter.translate(0, -9.2 * s),
            width: (8.2 * s).clamp(7.0, 11.0),
            color: AppTheme.gold.withValues(alpha: 0.64),
            strokeWidth: (0.8 * s).clamp(0.7, 1.1),
          );
        }
      }

      if (showDegreeIndicators && radius >= 85.0 && geom.degreeLabelR >= 11.0) {
        final crowded = minGapByIdx[i] < 14.0;
        final fullMinutes = radius >= 130.0 &&
            !(outerPlanets.isNotEmpty && radius < 165.0) &&
            !crowded;
        degreeLabels.add(_DegreeLabel(
          text: formatChartDegreeLabel(
            rawLons[i],
            includeMinutes: fullMinutes,
            precision: degreeLabelPrecision,
            absolute: constellations != null,
          ),
          rad: visualRad,
          selected: isSelected,
        ));
      }
    }
    _paintDegreeSpokes(canvas, center, geom, radius, s, glyphR, degreeLabels);
  }

  /// Inner degree labels as short upright stacks (degree and sign over
  /// minutes) on each body's spoke, just inside its glyph. A stack that would
  /// overlap one already placed steps inward along its own spoke, so tight
  /// clusters fan out in depth instead of piling up.
  void _paintDegreeSpokes(Canvas canvas, Offset center, ChartWheelGeometry geom,
      double radius, double s, double glyphR, List<_DegreeLabel> labels) {
    if (labels.isEmpty) return;
    final minR = math.min(geom.degreeLabelR, geom.aspectR + 4.5 * s);
    final glyphHalf = (radius < 140.0 ? 11.5 : 13.5) * s * 0.62;
    final placed = <Rect>[];
    // Selected label first, so it keeps the best slot.
    final order = List<int>.generate(labels.length, (k) => k)
      ..sort((a, b) => (labels[b].selected ? 1 : 0) - (labels[a].selected ? 1 : 0));
    for (final k in order) {
      final l = labels[k];
      final fontSize = (radius < 140.0 ? 7.3 : 8.0) * s * (l.selected ? 1.06 : 1.0);
      final style = _degreeStyle(fontSize, l.selected);
      final color = l.selected
          ? AppTheme.secondary
          : AppTheme.text.withValues(alpha: 0.86);
      // Split "12°♈34'" into "12°♈" over "34'".
      final cut = l.text.indexOf('°');
      final lines = <String>[
        if (cut >= 0 && cut + 1 < l.text.length) ...[
          l.text.substring(0, l.text.length - (l.text.endsWith("'") ? 3 : 0)),
          if (l.text.endsWith("'")) l.text.substring(l.text.length - 3),
        ] else
          l.text,
      ];
      final tps = [
        for (final t in lines) _layoutTp(t, style: style.copyWith(color: color))
      ];
      final w = tps.map((t) => t.width).reduce(math.max);
      final h = tps.fold<double>(0, (a, t) => a + t.height * 0.92);
      final cosA = math.cos(l.rad), sinA = math.sin(l.rad);
      // How far an upright w x h box reaches along this spoke.
      final reach = (cosA.abs() * w + sinA.abs() * h) / 2;
      final startR = glyphR - glyphHalf - reach - 1.5 * s;
      Rect boxAt(double r) => Rect.fromCenter(
          center: Offset(center.dx + r * cosA, center.dy + r * sinA),
          width: w + 2,
          height: h + 1);
      double overlap(Rect b) => placed.fold<double>(0, (a, p) {
            final x = b.intersect(p);
            return a + (x.width > 0 && x.height > 0 ? x.width * x.height : 0);
          });
      var bestR = startR;
      var bestCost = double.infinity;
      final step = math.max(h * 0.75, 5.0 * s);
      // Past the aspect ring if the band is full: the halo cuts the lines.
      final floorR = math.min(minR, geom.aspectR * 0.45) + reach;
      for (var r = startR; r >= floorR || r == startR; r -= step) {
        final cost = overlap(boxAt(r));
        if (cost < bestCost) {
          bestCost = cost;
          bestR = r;
        }
        if (cost == 0) break;
      }
      final box = boxAt(bestR);
      placed.add(box);
      if (bestR < startR - step * 0.5) {
        // Displaced inward: a hairline on its own spoke back to the glyph.
        canvas.drawLine(
          Offset(center.dx + (bestR + reach + 1) * cosA,
              center.dy + (bestR + reach + 1) * sinA),
          Offset(center.dx + (startR + reach) * cosA,
              center.dy + (startR + reach) * sinA),
          Paint()
            ..color = color.withValues(alpha: 0.35)
            ..strokeWidth = 0.7 * s,
        );
      }
      var y = box.top + 0.5;
      for (var n = 0; n < tps.length; n++) {
        final at = Offset(box.center.dx - tps[n].width / 2, y);
        _paintHaloText(canvas, lines[n], style, at, fontSize, 0.80);
        tps[n].paint(canvas, at);
        y += tps[n].height * 0.92;
      }
    }
  }

  /// Degree text with a knockout halo (a background-coloured outline under
  /// the glyphs, as on maps) instead of an opaque box, so lines and
  /// wallpapers show through and close labels never hide each other.
  void _paintHaloDegreeLabel(
    Canvas canvas,
    String text,
    Offset center, {
    required Color textColor,
    required double fontSize,
    bool bold = false,
    double haloAlpha = 0.78,
    Color? borderColor,
  }) {
    final style = _degreeStyle(fontSize, bold);
    final fill = _layoutTp(text, style: style.copyWith(color: textColor));
    final at = Offset(center.dx - fill.width / 2, center.dy - fill.height / 2);
    _paintHaloText(canvas, text, style, at, fontSize, haloAlpha);
    fill.paint(canvas, at);
    if (borderColor != null) {
      // Selection: a short underline in the accent instead of a frame.
      canvas.drawLine(
        Offset(at.dx + 0.5, at.dy + fill.height + 0.6),
        Offset(at.dx + fill.width - 0.5, at.dy + fill.height + 0.6),
        Paint()
          ..color = borderColor
          ..strokeWidth = 1.0
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  static TextStyle _degreeStyle(double fontSize, bool bold) => TextStyle(
        fontSize: fontSize,
        fontFamily: 'AstroSymbols',
        fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  void _paintHaloText(Canvas canvas, String text, TextStyle style, Offset at,
      double fontSize, double haloAlpha) {
    final halo = _layoutTp(
      text,
      style: style.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (fontSize * 0.42).clamp(2.2, 4.0)
          ..strokeJoin = StrokeJoin.round
          ..color = AppTheme.background
              .withValues(alpha: math.min(1.0, haloAlpha + 0.14)),
      ),
    );
    halo.paint(canvas, at);
  }

  void _drawHaloPill(
    Canvas canvas, {
    required Offset center,
    required double width,
    required double height,
    required double radius,
    required double fillAlpha,
    Color? borderColor,
    double borderWidth = 0.8,
  }) {
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: width, height: height),
      Radius.circular(radius),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = AppTheme.background.withValues(alpha: fillAlpha),
    );
    if (borderColor != null) {
      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth,
      );
    }
  }

  // ── Planet glyph customisation ─────────────────────────────────────────────

  static double _norm360(double deg) {
    final v = deg % 360.0;
    return v < 0.0 ? v + 360.0 : v;
  }

  static double _norm180(double deg) {
    final v = _norm360(deg);
    return v > 180.0 ? v - 360.0 : v;
  }

  static String _bodyKey(Map<String, dynamic> p) =>
      normalizeGlyphBody((p['name'] as String?) ?? '');

  String _displayGlyphText(Map<String, dynamic> p) {
    final custom = glyphStyle.overrideFor(_bodyKey(p))?.text;
    if (custom != null && custom.isNotEmpty) return custom;
    if (glyphStyle.pack == GlyphPack.emoji) {
      final emoji = emojiPackGlyph(_bodyKey(p));
      if (emoji != null) return emoji;
    }
    return (p['glyph'] as String?) ?? '•';
  }

  /// Sun altitude and hour angle at the chart moment. Uses the chart's ARMC
  /// and true obliquity, so it needs no extra ephemeris round-trip.
  (double, double)? _sunHorizon() {
    final armc = chartArmc;
    if (armc == null || !armc.isFinite) return null;
    Map<String, dynamic>? sun;
    for (final p in planets) {
      if (_bodyKey(p) == 'sun') {
        sun = p;
        break;
      }
    }
    final lon = (sun?['lon'] as num?)?.toDouble();
    if (sun == null || lon == null || !lon.isFinite) return null;

    final lat = chartLat * math.pi / 180.0;
    final obl = chartObliquity * math.pi / 180.0;
    final lam = lon * math.pi / 180.0;
    final ra = math.atan2(math.sin(lam) * math.cos(obl), math.cos(lam));
    final dec = math.asin(math.sin(obl) * math.sin(lam));
    final haDeg = _norm180(armc - ra * 180.0 / math.pi);
    final ha = haDeg * math.pi / 180.0;
    final alt = math.asin(
      math.sin(lat) * math.sin(dec) +
          math.cos(lat) * math.cos(dec) * math.cos(ha),
    );
    return (alt * 180.0 / math.pi, haDeg);
  }

  SunGlyphPhase _sunPhase() {
    final horizon = _sunHorizon();
    if (horizon == null) {
      return isDayChart ? SunGlyphPhase.day : SunGlyphPhase.night;
    }
    final alt = horizon.$1;
    final ha = horizon.$2;
    if (alt <= -6.0) return SunGlyphPhase.night;
    if (alt < 6.0) {
      // Twilight: east of the meridian the Sun is still rising.
      return ha < 0.0 ? SunGlyphPhase.sunrise : SunGlyphPhase.sunset;
    }
    final absHa = ha.abs();
    if (absHa <= 25.0) return SunGlyphPhase.noon;
    if (ha > 0.0) return SunGlyphPhase.afternoon;
    return SunGlyphPhase.day;
  }

  double _moonElongationDeg() {
    double? sun;
    double? moon;
    for (final p in planets) {
      final key = _bodyKey(p);
      final lon = (p['lon'] as num?)?.toDouble();
      if (lon == null || !lon.isFinite) continue;
      if (key == 'sun') sun = lon;
      if (key == 'moon') moon = lon;
    }
    if (sun == null || moon == null) return 0.0;
    return _norm360(moon - sun);
  }

  String _suffixFor(Map<String, dynamic> p) {
    final rx = (showRetrogradeBadge && p['isRetrograde'] == true) ? '℞' : '';
    final oob = (showOobBadge && p['isOutOfBounds'] == true) ? '⁺' : '';
    return '$rx$oob';
  }

  void _paintSuffix(
    Canvas canvas,
    String suffix,
    Offset center,
    double fontSize,
    Color color,
  ) {
    if (suffix.isEmpty) return;
    _paintText(
      canvas,
      suffix,
      Offset(center.dx + fontSize * 0.66, center.dy - fontSize * 0.58),
      color: color.withValues(alpha: 0.92),
      fontSize: (fontSize * 0.66).clamp(5.5, 12.0),
      bold: true,
    );
  }

  void _paintUserText(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    required double fontSize,
  }) {
    final glyphCount = text.runes.length;
    final size = glyphCount <= 2
        ? fontSize
        : (fontSize * (1.45 / glyphCount)).clamp(fontSize * 0.55, fontSize);
    final tp = _laidOut(
      ('user', text, color, size),
      () => TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w700,
          fontFamilyFallback: const [
            'Apple Color Emoji',
            'Noto Color Emoji',
            'Segoe UI Emoji',
            'DejaVu Sans',
          ],
        ),
      ),
    );
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  /// Bundled Twemoji when decoded, the system emoji font otherwise.
  void _paintEmoji(
      Canvas canvas, String emoji, Offset center, double fontSize, Color color) {
    final art = GlyphAssetCache.instance.resolve(twemojiAsset(emoji));
    if (art != null && art.isReady) {
      _paintArtwork(canvas, art, center, fontSize, color: color, tint: false);
      return;
    }
    _paintUserText(canvas, emoji, center, color: color, fontSize: fontSize);
  }

  void _paintArtwork(
    Canvas canvas,
    GlyphArtwork art,
    Offset center,
    double box, {
    required Color color,
    required bool tint,
  }) {
    final w = art.size.width;
    final h = art.size.height;
    if (w <= 0.0 || h <= 0.0) return;
    final scale = box / math.max(w, h);
    final outW = w * scale;
    final outH = h * scale;
    final left = center.dx - outW / 2.0;
    final top = center.dy - outH / 2.0;
    final filter = tint ? ColorFilter.mode(color, BlendMode.srcIn) : null;
    final image = art.image;
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0.0, 0.0, w, h),
        Rect.fromLTWH(left, top, outW, outH),
        Paint()
          ..filterQuality = FilterQuality.high
          ..colorFilter = filter,
      );
      return;
    }
    final picture = art.picture;
    if (picture == null) return;
    canvas.save();
    canvas.translate(left, top);
    canvas.scale(scale);
    if (filter != null) {
      canvas.saveLayer(Rect.fromLTWH(0.0, 0.0, w, h), Paint()..colorFilter = filter);
    }
    canvas.drawPicture(picture);
    if (filter != null) canvas.restore();
    canvas.restore();
  }

  void _paintSunVector(
    Canvas canvas,
    Offset center,
    double fontSize,
    Color color, {
    required bool night,
  }) {
    final r = fontSize * 0.31;
    if (night) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = color.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (fontSize * 0.085).clamp(0.8, 2.2),
      );
      canvas.drawCircle(
        center,
        r * 0.28,
        Paint()..color = color.withValues(alpha: 0.30),
      );
      return;
    }
    canvas.drawCircle(center, r, Paint()..color = color);
    final rayPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (fontSize * 0.072).clamp(0.7, 1.8)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4.0;
      final inner = Offset(
        center.dx + r * 1.32 * math.cos(a),
        center.dy + r * 1.32 * math.sin(a),
      );
      final outer = Offset(
        center.dx + r * 1.78 * math.cos(a),
        center.dy + r * 1.78 * math.sin(a),
      );
      canvas.drawLine(inner, outer, rayPaint);
    }
  }

  Path _moonLitPath(Offset center, double r, double elongationRad) {
    final theta = elongationRad % (2 * math.pi);
    final waxing = theta < math.pi;
    final rx = math.max(0.01, r * math.cos(theta).abs());
    final circle = Rect.fromCircle(center: center, radius: r);
    final ellipse = Rect.fromCenter(
      center: center,
      width: rx * 2.0,
      height: r * 2.0,
    );
    final path = Path()..moveTo(center.dx, center.dy - r);
    if (waxing) {
      // Top -> right limb -> bottom.
      path.arcTo(circle, -math.pi / 2.0, math.pi, false);
      if (theta <= math.pi / 2.0) {
        // Crescent: terminator bulges right, subtracting from the lit half.
        path.arcTo(ellipse, math.pi / 2.0, -math.pi, false);
      } else {
        // Gibbous: terminator bulges left, adding to the lit half.
        path.arcTo(ellipse, math.pi / 2.0, math.pi, false);
      }
    } else {
      // Top -> left limb -> bottom.
      path.arcTo(circle, -math.pi / 2.0, -math.pi, false);
      if (theta <= 3.0 * math.pi / 2.0) {
        // Gibbous: mirror terminator bulge on the right.
        path.arcTo(ellipse, math.pi / 2.0, -math.pi, false);
      } else {
        // Crescent: terminator bulges left, subtracting from the lit half.
        path.arcTo(ellipse, math.pi / 2.0, math.pi, false);
      }
    }
    return path..close();
  }

  void _paintMoonVector(
    Canvas canvas,
    Offset center,
    double fontSize,
    Color color,
  ) {
    final elongation = _moonElongationDeg();
    final theta = elongation * math.pi / 180.0;
    final illum = (1.0 - math.cos(theta)) / 2.0;
    final r = fontSize * 0.51;

    canvas.drawCircle(
      center,
      r,
      Paint()..color = color.withValues(alpha: 0.20),
    );
    if (illum >= 0.04) {
      canvas.save();
      if (chartLat < 0.0) {
        canvas.translate(center.dx, center.dy);
        canvas.scale(-1.0, 1.0);
        canvas.translate(-center.dx, -center.dy);
      }
      canvas.drawPath(
        _moonLitPath(center, r, theta),
        Paint()..color = color,
      );
      canvas.restore();
    }
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = color.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (fontSize * 0.075).clamp(0.7, 1.8),
    );
  }

  /// Paints one body's glyph the way the wheel resolves it: artwork and text
  /// overrides, the active pack (emoji or classic) and the dynamic Sun/Moon.
  /// Used by widgets drawn over the wheel, such as the draggable planet chips.
  void paintBodyGlyph(
    Canvas canvas,
    Map<String, dynamic> p,
    Offset center,
    double fontSize,
    Color color,
  ) =>
      _drawBodyGlyph(canvas, p, center, fontSize, color);

  /// Whether [paintBodyGlyph] would draw anything other than the plain classic
  /// symbol for this body.
  bool hasStyledGlyph(Map<String, dynamic> p) {
    final body = _bodyKey(p);
    return glyphStyle.pack != GlyphPack.classic ||
        glyphStyle.overrideFor(body) != null ||
        (glyphStyle.dynamicSunMoon && (body == 'sun' || body == 'moon'));
  }

  /// The pack emoji for [body], with the live Sun/Moon variant when enabled.
  String? _packEmoji(String body) {
    final emoji = emojiPackGlyph(body);
    if (emoji == null || !glyphStyle.dynamicSunMoon) return emoji;
    if (body == 'sun') return emojiSunGlyph(_sunPhase());
    if (body == 'moon') return emojiMoonGlyph(_moonElongationDeg());
    return emoji;
  }

  void _drawBodyGlyph(
    Canvas canvas,
    Map<String, dynamic> p,
    Offset center,
    double fontSize,
    Color color,
  ) {
    _drawBodyGlyphInner(canvas, p, center, fontSize, color);
    final role = karakaRoles[p['name']];
    if (role != null) {
      _paintText(
        canvas,
        role,
        Offset(center.dx, center.dy + fontSize * 0.95),
        color: color.withValues(alpha: 0.9),
        fontSize: (fontSize * 0.5).clamp(5.5, 10.0),
        bold: true,
      );
    }
  }

  void _drawBodyGlyphInner(
    Canvas canvas,
    Map<String, dynamic> p,
    Offset center,
    double fontSize,
    Color color,
  ) {
    final body = _bodyKey(p);
    final override = glyphStyle.overrideFor(body);
    final suffix = _suffixFor(p);

    final asset = override?.asset;
    if (asset != null && asset.isNotEmpty) {
      final art = GlyphAssetCache.instance.resolve(asset);
      if (art != null && art.isReady) {
        _paintArtwork(
          canvas,
          art,
          center,
          fontSize * 1.55,
          color: color,
          tint: !GlyphAssetCache.instance.isBundledColored(asset),
        );
        _paintSuffix(canvas, suffix, center, fontSize, color);
        return;
      }
    }

    final customText = override?.text;
    if (customText != null && customText.isNotEmpty) {
      _paintUserText(
        canvas,
        '$customText$suffix',
        center,
        color: color,
        fontSize: fontSize,
      );
      return;
    }

    if (glyphStyle.pack == GlyphPack.emojiPaired) {
      final emoji = _packEmoji(body);
      if (emoji != null) {
        // The classic glyph below takes the emoji's colour (kept readable on
        // this background) unless the user picked one; the emoji sits beside it.
        if (override?.colorValue == null) {
          color = readableTint(kEmojiGlyphColors[emoji] ?? color, AppTheme.background);
        }
        _paintEmoji(
          canvas,
          emoji,
          center.translate(-fontSize * 0.8, -fontSize * 0.62),
          fontSize * 0.62,
          color,
        );
      }
    }

    if (glyphStyle.pack == GlyphPack.emoji) {
      final emoji = _packEmoji(body);
      if (emoji != null) {
        _paintEmoji(canvas, emoji, center, fontSize * 1.05, color);
        _paintSuffix(canvas, suffix, center, fontSize, color);
        return;
      }
    }

    if (glyphStyle.pack != GlyphPack.emoji &&
        glyphStyle.dynamicSunMoon &&
        body == 'sun') {
      final phase = _sunPhase();
      if (phase == SunGlyphPhase.sunrise || phase == SunGlyphPhase.sunset) {
        final icon = phase == SunGlyphPhase.sunrise
            ? 'assets/glyphs/icons8_sunrise.png'
            : 'assets/glyphs/icons8_sunset.png';
        final art = GlyphAssetCache.instance.resolve(icon);
        if (art != null && art.isReady) {
          _paintArtwork(
            canvas,
            art,
            center,
            fontSize * 1.62,
            color: color,
            tint: false,
          );
          _paintSuffix(canvas, suffix, center, fontSize, color);
          return;
        }
      }
      _paintSunVector(
        canvas,
        center,
        fontSize,
        color,
        night: phase == SunGlyphPhase.night,
      );
      _paintSuffix(canvas, suffix, center, fontSize, color);
      return;
    }

    if (glyphStyle.pack != GlyphPack.emoji &&
        glyphStyle.dynamicSunMoon &&
        body == 'moon') {
      _paintMoonVector(canvas, center, fontSize, color);
      _paintSuffix(canvas, suffix, center, fontSize, color);
      return;
    }

    _paintText(
      canvas,
      '${p['glyph'] ?? '?'}$suffix',
      center,
      color: color,
      fontSize: fontSize,
      bold: true,
    );
  }

  // The wheel repaints the same few hundred labels every frame (signs, degrees,
  // glyphs) and text layout dominates a paint, so laid-out painters are reused.
  // Keys hold every style input; the cache is bounded and simply reset when full.
  static final Map<Object, TextPainter> _textCache = {};

  static TextPainter _laidOut(Object key, TextSpan Function() span) {
    final hit = _textCache[key];
    if (hit != null) return hit;
    if (_textCache.length >= 800) _textCache.clear();
    return _textCache[key] =
        TextPainter(text: span(), textDirection: TextDirection.ltr)..layout();
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset center, {
    Color color = Colors.white,
    double fontSize = 10,
    bool bold = false,
    bool tabular = false,
    List<Shadow>? shadows,
  }) {
    TextSpan span() => TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontFamily: 'AstroSymbols',
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
            shadows: shadows,
          ),
        );
    final tp = shadows == null
        ? _laidOut(('text', text, color, fontSize, bold, tabular), span)
        : (TextPainter(text: span(), textDirection: TextDirection.ltr)..layout());
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  /// "12 degrees Leo", or on a wheel of the actual sky "150 degrees, in Leo" (the constellation).
  String _spokenLon(double lon) {
    final sky = constellations;
    if (sky == null) return formatSpokenSignLon(lon);
    final c = sky.firstWhere((c) => c.holds(lon), orElse: () => sky.last);
    return '${formatChartDegreeLabel(lon, absolute: true)}, ${c.name}';
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
        final radius = size.width / 2;
        final nodes = <CustomPainterSemantics>[];
        final l = appL10n();
        final ascStr = cusps.length > 1
            ? l.chartWheelAscAt9(_spokenLon(ascOverride ?? cusps[1]))
            : l.chartWheelHouselessDial;
        final mcStr = cusps.length > 10
            ? l.chartWheelMcNear12(_spokenLon(mcOverride ?? cusps[10]))
            : '';
        nodes.add(
          CustomPainterSemantics(
            rect: Rect.fromCircle(center: Offset(radius, radius), radius: radius * 0.25),
            properties: SemanticsProperties(
              label:
                  l.chartWheelSemantic(planets.length, '$ascStr$mcStr'),
              textDirection: TextDirection.ltr,
            ),
          ),
        );
        if (cusps.length >= 13) {
          final ascDeg = ascOverride ?? cusps[1];
          final mcDeg = mcOverride ?? cusps[10];
          final axes = [
            (l.chartWheelAxisAsc, ascDeg, Offset(8, radius - 14)),
            (l.chartWheelAxisMc, mcDeg, Offset(radius - 30, 8)),
            (l.chartWheelAxisDsc, (ascDeg + 180.0) % 360.0, Offset(size.width - 56, radius - 14)),
            (l.chartWheelAxisIc, (mcDeg + 180.0) % 360.0, Offset(radius - 30, size.height - 32)),
          ];
          for (final a in axes) {
            nodes.add(
              CustomPainterSemantics(
                rect: Rect.fromLTWH(
                  a.$3.dx.clamp(0.0, size.width - 24),
                  a.$3.dy.clamp(0.0, size.height - 24),
                  48,
                  24,
                ),
                properties: SemanticsProperties(
                  label: '${a.$1}: ${_spokenLon(a.$2)}',
                  textDirection: TextDirection.ltr,
                ),
              ),
            );
          }
        }
        // One focusable node per body: touch exploration lands on the glyph
        // and announces a full spoken sentence, not a raw symbol. The rect is
        // approximate by design (glyphs are spread for legibility), but it is
        // always inside the wheel so a screen reader can find it.
        final ascLon = ascOverride ?? (cusps.length > 1 ? cusps[1] : null);
        for (final p in planets) {
          final lon = (p['lon'] as num?)?.toDouble();
          if (lon == null) continue;
          final rad = _lonToRad(lon);
          final ringR = radius * 0.62;
          final cx = (radius + ringR * math.cos(rad)).clamp(24.0, size.width - 24.0);
          final cy = (radius + ringR * math.sin(rad)).clamp(20.0, size.height - 20.0);
          nodes.add(
            CustomPainterSemantics(
              rect: Rect.fromCenter(
                center: Offset(cx, cy),
                width: 48,
                height: 40,
              ),
              properties: SemanticsProperties(
                // The badge is drawn, so speak it too.
                label: switch (kKarakaRoles[karakaRoles[p['name']]]) {
                  final k? => '${formatSpokenPlanet(p, ascAnchorLon: ascLon)}, ${k.name}',
                  null => formatSpokenPlanet(p, ascAnchorLon: ascLon),
                },
                textDirection: TextDirection.ltr,
              ),
            ),
          );
        }
        return nodes;
      };

  @override
  bool shouldRepaint(covariant ChartWheelPainter old) =>
      old.planets != planets ||
      old.cusps != cusps ||
      old.lots != lots ||
      old.aspects != aspects ||
      old.extraRings != extraRings ||
      old.outerPlanets != outerPlanets ||
      old.crossAspects != crossAspects ||
      old.ascOverride != ascOverride ||
      old.mcOverride != mcOverride ||
      old.vertexDeg != vertexDeg ||
      old.wheelAnchorLon != wheelAnchorLon ||
      old.houseOpacity != houseOpacity ||
      old.spreadFactor != spreadFactor ||
      old.watchHandOpacity != watchHandOpacity ||
      old.draggingPlanetIndex != draggingPlanetIndex ||
      old.showAspects != showAspects ||
      !setEquals(old.hiddenAspectBodies, hiddenAspectBodies) ||
      old.showLots != showLots ||
      old.showDegreeIndicators != showDegreeIndicators ||
      old.drawInnerPlanetGlyphs != drawInnerPlanetGlyphs ||
      old.selectedPlanetIndex != selectedPlanetIndex ||
      old.paletteId != paletteId ||
      old.dashAspects != dashAspects ||
      old.backgroundOpacity != backgroundOpacity ||
      old.wheelOrientation != wheelOrientation ||
      old.wheelRotationOffsetDeg != wheelRotationOffsetDeg ||
      old.clockwise != clockwise ||
      old.zodiacRingStyle != zodiacRingStyle ||
      old.degreeLabelPrecision != degreeLabelPrecision ||
      old.planetGlyphSpreadDeg != planetGlyphSpreadDeg ||
      old.showRetrogradeBadge != showRetrogradeBadge ||
      old.showOobBadge != showOobBadge ||
      !mapEquals(old.karakaRoles, karakaRoles) ||
      old.arabicParts != arabicParts ||
      old.showArabicPartsOnWheel != showArabicPartsOnWheel ||
      old.fixedStars != fixedStars ||
      old.showFixedStarsOnWheel != showFixedStarsOnWheel ||
      old.asteroids != asteroids ||
      old.showAsteroidsOnWheel != showAsteroidsOnWheel ||
      old.midpoints != midpoints ||
      old.showMidpointsOnWheel != showMidpointsOnWheel ||
      old.vargaDivision != vargaDivision ||
      old.showNakshatras != showNakshatras ||
      old.nakshatraOffsetDeg != nakshatraOffsetDeg ||
      !listEquals(old.mansionStarts, mansionStarts) ||
      old.constellations != constellations ||
      old.chartOverlays != chartOverlays ||
      old.masterOfNativityPlanetName != masterOfNativityPlanetName ||
      old.traditionalLensActive != traditionalLensActive ||
      old.glyphStyle != glyphStyle ||
      old.chartLat != chartLat ||
      old.chartArmc != chartArmc ||
      old.chartObliquity != chartObliquity ||
      old.isDayChart != isDayChart ||
      old.themeToken != themeToken;
}

class _DegreeLabel {
  final String text;
  final double rad;
  final bool selected;
  const _DegreeLabel({required this.text, required this.rad, required this.selected});
}
