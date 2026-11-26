import 'package:flutter/material.dart';
import 'dart:math' as math;

class NakshatraMeta {
  final int index;
  final String name;
  final String shortCode;
  final String ruler;
  final String symbolName;
  final Color colorTint;

  const NakshatraMeta({
    required this.index,
    required this.name,
    required this.shortCode,
    required this.ruler,
    required this.symbolName,
    required this.colorTint,
  });
}

const List<NakshatraMeta> kNakshatraCatalog = [
  NakshatraMeta(index: 0, name: 'Ashwini', shortCode: 'Asw', ruler: 'Ketu', symbolName: 'Horse Head', colorTint: Color(0xFFFF6B6B)),
  NakshatraMeta(index: 1, name: 'Bharani', shortCode: 'Bha', ruler: 'Venus', symbolName: 'Vessel / Yoni', colorTint: Color(0xFFFF9F43)),
  NakshatraMeta(index: 2, name: 'Krittika', shortCode: 'Kri', ruler: 'Sun', symbolName: 'Flame / Razor', colorTint: Color(0xFFFFD166)),
  NakshatraMeta(index: 3, name: 'Rohini', shortCode: 'Roh', ruler: 'Moon', symbolName: 'Chariot Wheel', colorTint: Color(0xFF06D6A0)),
  NakshatraMeta(index: 4, name: 'Mrigashira', shortCode: 'Mri', ruler: 'Mars', symbolName: 'Antlered Deer', colorTint: Color(0xFF4ECDC4)),
  NakshatraMeta(index: 5, name: 'Ardra', shortCode: 'Ard', ruler: 'Rahu', symbolName: 'Teardrop', colorTint: Color(0xFF45B7D1)),
  NakshatraMeta(index: 6, name: 'Punarvasu', shortCode: 'Pun', ruler: 'Jupiter', symbolName: 'Bow & Arrow', colorTint: Color(0xFF54A0FF)),
  NakshatraMeta(index: 7, name: 'Pushya', shortCode: 'Pus', ruler: 'Saturn', symbolName: 'Lotus Bud', colorTint: Color(0xFF70A1FF)),
  NakshatraMeta(index: 8, name: 'Ashlesha', shortCode: 'Ash', ruler: 'Mercury', symbolName: 'Coiled Serpent', colorTint: Color(0xFF5F27CD)),
  NakshatraMeta(index: 9, name: 'Magha', shortCode: 'Mag', ruler: 'Ketu', symbolName: 'Royal Crown', colorTint: Color(0xFFFF6B81)),
  NakshatraMeta(index: 10, name: 'Purva Phalguni', shortCode: 'PPh', ruler: 'Venus', symbolName: 'Hammock', colorTint: Color(0xFFFF9FF3)),
  NakshatraMeta(index: 11, name: 'Uttara Phalguni', shortCode: 'UPh', ruler: 'Sun', symbolName: 'Bedframe', colorTint: Color(0xFFFECA57)),
  NakshatraMeta(index: 12, name: 'Hasta', shortCode: 'Has', ruler: 'Moon', symbolName: 'Open Palm', colorTint: Color(0xFF1DD1A1)),
  NakshatraMeta(index: 13, name: 'Chitra', shortCode: 'Chi', ruler: 'Mars', symbolName: 'Bright Jewel', colorTint: Color(0xFF00D2D3)),
  NakshatraMeta(index: 14, name: 'Swati', shortCode: 'Swa', ruler: 'Rahu', symbolName: 'Swaying Shoot', colorTint: Color(0xFF48DBFB)),
  NakshatraMeta(index: 15, name: 'Vishakha', shortCode: 'Vis', ruler: 'Jupiter', symbolName: 'Triumphal Arch', colorTint: Color(0xFF2E86DE)),
  NakshatraMeta(index: 16, name: 'Anuradha', shortCode: 'Anu', ruler: 'Saturn', symbolName: 'Stemmed Lotus', colorTint: Color(0xFF6C5CE7)),
  NakshatraMeta(index: 17, name: 'Jyeshtha', shortCode: 'Jye', ruler: 'Mercury', symbolName: 'Royal Umbrella', colorTint: Color(0xFFA29BFE)),
  NakshatraMeta(index: 18, name: 'Mula', shortCode: 'Mul', ruler: 'Ketu', symbolName: 'Tied Roots', colorTint: Color(0xFFE17055)),
  NakshatraMeta(index: 19, name: 'Purva Ashadha', shortCode: 'PAs', ruler: 'Venus', symbolName: 'Winnowing Fan', colorTint: Color(0xFFFD79A8)),
  NakshatraMeta(index: 20, name: 'Uttara Ashadha', shortCode: 'UAs', ruler: 'Sun', symbolName: 'Elephant Tusk', colorTint: Color(0xFFFDCB6E)),
  NakshatraMeta(index: 21, name: 'Shravana', shortCode: 'Shr', ruler: 'Moon', symbolName: 'Three Footprints', colorTint: Color(0xFF55EFC4)),
  NakshatraMeta(index: 22, name: 'Dhanishta', shortCode: 'Dha', ruler: 'Mars', symbolName: 'Damru Drum', colorTint: Color(0xFF81ECEC)),
  NakshatraMeta(index: 23, name: 'Shatabhisha', shortCode: 'Sha', ruler: 'Rahu', symbolName: 'Healing Circle', colorTint: Color(0xFF74B9FF)),
  NakshatraMeta(index: 24, name: 'Purva Bhadrapada', shortCode: 'PBh', ruler: 'Jupiter', symbolName: 'Sword Blade', colorTint: Color(0xFF0984E3)),
  NakshatraMeta(index: 25, name: 'Uttara Bhadrapada', shortCode: 'UBh', ruler: 'Saturn', symbolName: 'Twin Serpents', colorTint: Color(0xFF6C5CE7)),
  NakshatraMeta(index: 26, name: 'Revati', shortCode: 'Rev', ruler: 'Mercury', symbolName: 'Swimming Fish', colorTint: Color(0xFF00CEC9)),
];

class SignNakshatraSegment {
  final int nakshatraIndex;
  final double startDegInSign;
  final double endDegInSign;
  final double startFrac;
  final double endFrac;
  final int padaStart;
  final int padaEnd;

  const SignNakshatraSegment({
    required this.nakshatraIndex,
    required this.startDegInSign,
    required this.endDegInSign,
    required this.startFrac,
    required this.endFrac,
    required this.padaStart,
    required this.padaEnd,
  });

  double get midFrac => (startFrac + endFrac) * 0.5;
  double get fracSpan => endFrac - startFrac;
}

/// Exact rational Nakshatra index `0..26` using `lon * 3 / 40` (no repeating decimal drift).
int nakshatraIndexForSiderealLon(double lonDeg) {
  final norm = ((lonDeg % 360.0) + 360.0) % 360.0;
  return (norm * 3.0 / 40.0).floor().clamp(0, 26);
}

/// Exact Nakshatra Pada `1..4` using `lon * 3 / 40`.
int nakshatraPadaForSiderealLon(double lonDeg) {
  final norm = ((lonDeg % 360.0) + 360.0) % 360.0;
  final scaled = norm * 3.0 / 40.0;
  final idx = scaled.floor().clamp(0, 26);
  final fElapsed = (scaled - idx).clamp(0.0, 1.0);
  return ((fElapsed * 4.0).floor() + 1).clamp(1, 4);
}

/// Case-insensitive lookup of 0-based Nakshatra index `0..26` by name.
int? nakshatraIndexByName(String? name) {
  if (name == null) return null;
  final norm = name.trim().toLowerCase();
  if (norm.isEmpty) return null;
  for (int i = 0; i < kNakshatraCatalog.length; i++) {
    if (kNakshatraCatalog[i].name.toLowerCase() == norm) {
      return i;
    }
  }
  return null;
}

/// Resolves a 0-based Nakshatra index `0..26`, preferring canonical [name] lookup
/// (protecting against any 1-based test fixtures), then valid 0-based [index], then [siderealLon].
int? resolveNakshatraIndex({
  int? index,
  String? name,
  double? siderealLon,
}) {
  final byName = nakshatraIndexByName(name);
  if (byName != null) return byName;
  if (index != null && index >= 0 && index < 27) return index;
  if (siderealLon != null) return nakshatraIndexForSiderealLon(siderealLon);
  return null;
}

/// Exact partition of sign `sign0to11` into contiguous Nakshatra segments using ninths of 30° (`3°20'` = 1 Pada).
List<SignNakshatraSegment> nakshatraSegmentsForSign(int sign0to11) {
  final s = ((sign0to11 % 12) + 12) % 12;
  final out = <SignNakshatraSegment>[];
  var tStart = 0;
  while (tStart < 9) {
    final absPada = s * 9 + tStart;
    final nakIdx = (absPada ~/ 4).clamp(0, 26);
    var tEnd = tStart + 1;
    while (tEnd < 9 && ((s * 9 + tEnd) ~/ 4) == nakIdx) {
      tEnd++;
    }
    final padaStart = (absPada % 4) + 1;
    final padaEnd = ((s * 9 + tEnd - 1) % 4) + 1;
    out.add(
      SignNakshatraSegment(
        nakshatraIndex: nakIdx,
        startDegInSign: tStart * (30.0 / 9.0),
        endDegInSign: tEnd * (30.0 / 9.0),
        startFrac: tStart / 9.0,
        endFrac: tEnd / 9.0,
        padaStart: padaStart,
        padaEnd: padaEnd,
      ),
    );
    tStart = tEnd;
  }
  return out;
}

/// Paints a crisp minimal geometric vector pictogram for Nakshatra [index0to26]
/// centered at [center] within a bounding square of [size] px.
void paintNakshatraPictogram(
  Canvas canvas,
  int index0to26,
  Offset center,
  double size,
  Color color, {
  double? strokeWidth,
}) {
  final idx = ((index0to26 % 27) + 27) % 27;
  final r = math.max(size * 0.44, 2.0);
  final sw = strokeWidth ?? (size * 0.115).clamp(0.9, 2.1);
  final stroke = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = sw
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final fill = Paint()
    ..color = color
    ..style = PaintingStyle.fill;

  final cx = center.dx;
  final cy = center.dy;
  double px(double dx) => cx + dx * r;
  double py(double dy) => cy + dy * r;
  Offset p(double dx, double dy) => Offset(px(dx), py(dy));
  void poly(List<(double, double)> pts, {bool close = false}) {
    final path = Path()..moveTo(px(pts[0].$1), py(pts[0].$2));
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(px(pts[i].$1), py(pts[i].$2));
    }
    if (close) path.close();
    canvas.drawPath(path, stroke);
  }
  void segs(List<(double, double, double, double)> list) {
    for (final s in list) {
      canvas.drawLine(p(s.$1, s.$2), p(s.$3, s.$4), stroke);
    }
  }

  switch (idx) {
    case 0: // Ashwini: Horse Head
      poly(const [
        (-0.45, 0.75), (-0.35, -0.35), (-0.15, -0.82), (0.12, -0.45),
        (0.68, 0.05), (0.45, 0.35), (-0.05, 0.25), (0.05, 0.75),
      ]);
      canvas.drawCircle(p(0.12, -0.15), math.max(sw * 0.65, 0.8), fill);
    case 1: // Bharani: Vessel / Yoni downward triangle
      poly(const [(-0.75, -0.58), (0.75, -0.58), (0.0, 0.76)], close: true);
      canvas.drawCircle(p(0.0, -0.12), math.max(sw * 0.8, 0.9), fill);
    case 2: // Krittika: Flame
      canvas.drawPath(
        Path()
          ..moveTo(px(0.0), py(-0.85))
          ..quadraticBezierTo(px(0.85), py(0.05), px(0.0), py(0.82))
          ..quadraticBezierTo(px(-0.85), py(0.05), px(0.0), py(-0.85)),
        stroke,
      );
      canvas.drawLine(p(-0.42, 0.82), p(0.42, 0.82), stroke);
    case 3: // Rohini: Chariot wheel (4-spoke circle)
      canvas.drawCircle(center, r * 0.78, stroke);
      canvas.drawCircle(center, math.max(sw * 0.9, 1.0), fill);
      segs(const [(-0.78, 0.0, 0.78, 0.0), (0.0, -0.78, 0.0, 0.78)]);
    case 4: // Mrigashira: Antlered deer head
      poly(const [(-0.38, -0.05), (0.0, 0.78), (0.38, -0.05)], close: true);
      segs(const [
        (-0.28, -0.05, -0.72, -0.75), (-0.52, -0.42, -0.20, -0.68),
        (0.28, -0.05, 0.72, -0.75), (0.52, -0.42, 0.20, -0.68),
      ]);
    case 5: // Ardra: Teardrop
      canvas.drawPath(
        Path()
          ..moveTo(px(0.0), py(-0.84))
          ..quadraticBezierTo(px(0.74), py(0.24), px(0.0), py(0.78))
          ..quadraticBezierTo(px(-0.74), py(0.24), px(0.0), py(-0.84)),
        stroke,
      );
    case 6: // Punarvasu: Bow & arrow
      canvas.drawArc(
        Rect.fromCircle(center: p(-0.45, 0.0), radius: r * 0.92),
        -math.pi * 0.36,
        math.pi * 0.72,
        false,
        stroke,
      );
      segs(const [
        (-0.08, -0.82, -0.08, 0.82), (-0.62, 0.0, 0.84, 0.0),
        (0.56, -0.24, 0.84, 0.0), (0.56, 0.24, 0.84, 0.0),
      ]);
    case 7: // Pushya: Lotus bud (3 petals)
      canvas.drawPath(
        Path()
          ..moveTo(px(0.0), py(0.62))
          ..quadraticBezierTo(px(-0.36), py(0.0), px(0.0), py(-0.78))
          ..quadraticBezierTo(px(0.36), py(0.0), px(0.0), py(0.62)),
        stroke,
      );
      canvas.drawArc(Rect.fromCircle(center: p(0.0, 0.2), radius: r * 0.75), 0.15, 2.84, false, stroke);
      segs(const [(-0.72, 0.45, 0.0, 0.62), (0.72, 0.45, 0.0, 0.62)]);
    case 8: // Ashlesha: Coiled serpent
      canvas.drawPath(
        Path()
          ..moveTo(px(0.55), py(-0.58))
          ..cubicTo(px(-0.78), py(-0.75), px(-0.78), py(0.02), px(0.0), py(0.02))
          ..cubicTo(px(0.78), py(0.02), px(0.78), py(0.75), px(-0.55), py(0.65)),
        stroke,
      );
      canvas.drawCircle(p(0.58, -0.56), math.max(sw * 0.9, 1.0), fill);
    case 9: // Magha: Royal Crown
      poly(const [
        (-0.78, 0.58), (-0.78, -0.45), (-0.36, 0.05), (0.0, -0.65),
        (0.36, 0.05), (0.78, -0.45), (0.78, 0.58),
      ], close: true);
    case 10: // Purva Phalguni: Hammock
      segs(const [(-0.76, -0.55, -0.76, 0.65), (0.76, -0.55, 0.76, 0.65)]);
      canvas.drawPath(
        Path()
          ..moveTo(px(-0.76), py(-0.25))
          ..quadraticBezierTo(px(0.0), py(0.62), px(0.76), py(-0.25)),
        stroke,
      );
    case 11: // Uttara Phalguni: Four-post bed
      segs(const [
        (-0.72, -0.55, -0.72, 0.68), (0.72, -0.55, 0.72, 0.68),
        (-0.72, 0.22, 0.72, 0.22), (-0.72, -0.18, 0.72, -0.18),
      ]);
    case 12: // Hasta: Open hand
      segs(const [
        (-0.55, 0.15, -0.55, 0.68), (0.55, 0.15, 0.55, 0.68),
        (-0.55, 0.68, 0.55, 0.68), (-0.52, 0.15, -0.52, -0.68),
        (-0.20, 0.15, -0.20, -0.68), (0.10, 0.15, 0.10, -0.68),
        (0.42, 0.15, 0.42, -0.68), (-0.55, 0.36, -0.88, -0.05),
      ]);
    case 13: // Chitra: Faceted jewel
      poly(const [(0.0, -0.82), (0.68, 0.0), (0.0, 0.82), (-0.68, 0.0)], close: true);
      canvas.drawLine(p(-0.62, 0.0), p(0.62, 0.0), stroke);
    case 14: // Swati: Wind-bent shoot
      canvas.drawPath(
        Path()
          ..moveTo(px(-0.15), py(0.78))
          ..quadraticBezierTo(px(-0.22), py(-0.08), px(0.45), py(-0.72)),
        stroke,
      );
      segs(const [(-0.55, -0.35, 0.10, -0.35), (-0.68, 0.05, -0.08, 0.05)]);
    case 15: // Vishakha: Triumphal arch
      canvas.drawArc(
        Rect.fromLTRB(px(-0.62), py(-0.78), px(0.62), py(0.45)),
        math.pi,
        math.pi,
        false,
        stroke,
      );
      segs(const [
        (-0.62, 0.74, -0.62, -0.15), (0.62, 0.74, 0.62, -0.15),
        (-0.78, 0.74, -0.42, 0.74), (0.42, 0.74, 0.78, 0.74),
      ]);
    case 16: // Anuradha: Stemmed lotus
      canvas.drawArc(Rect.fromCircle(center: p(0.0, -0.35), radius: r * 0.56), 0.1, math.pi - 0.2, false, stroke);
      segs(const [(0.0, 0.10, 0.0, 0.80), (0.0, -0.78, -0.42, -0.10), (0.0, -0.78, 0.42, -0.10)]);
    case 17: // Jyeshtha: Royal umbrella
      canvas.drawArc(
        Rect.fromLTRB(px(-0.80), py(-0.74), px(0.80), py(0.48)),
        math.pi,
        math.pi,
        true,
        stroke,
      );
      canvas.drawLine(p(0.0, -0.12), p(0.0, 0.76), stroke);
      canvas.drawArc(
        Rect.fromCircle(center: p(0.18, 0.66), radius: r * 0.18),
        0.0,
        math.pi,
        false,
        stroke,
      );
    case 18: // Mula: Tied roots
      segs(const [
        (-0.38, -0.15, 0.38, -0.15), (-0.22, -0.72, 0.0, -0.15),
        (0.22, -0.72, 0.0, -0.15), (0.0, -0.15, 0.0, 0.78),
        (0.0, -0.15, -0.60, 0.72), (0.0, -0.15, 0.60, 0.72),
      ]);
    case 19: // Purva Ashadha: Winnowing fan
      poly(const [(-0.36, -0.66), (0.36, -0.66), (0.70, 0.56), (-0.70, 0.56)], close: true);
      canvas.drawLine(p(0.0, -0.35), p(0.0, 0.25), stroke);
    case 20: // Uttara Ashadha: Elephant tusk
      canvas.drawPath(
        Path()
          ..moveTo(px(-0.62), py(0.52))
          ..quadraticBezierTo(px(0.15), py(0.72), px(0.68), py(-0.68))
          ..quadraticBezierTo(px(-0.10), py(0.25), px(-0.70), py(0.18))
          ..close(),
        stroke,
      );
    case 21: // Shravana: Three footprints
      for (final pt in [p(-0.48, 0.48), p(0.02, -0.02), p(0.48, -0.52)]) {
        canvas.drawCircle(pt, math.max(r * 0.22, 1.4), stroke);
      }
    case 22: // Dhanishta: Damru hourglass drum
      poly(const [(-0.56, -0.66), (0.56, -0.66), (-0.56, 0.66), (0.56, 0.66)], close: true);
    case 23: // Shatabhisha: Empty healing circle
      canvas.drawCircle(center, r * 0.74, stroke);
      canvas.drawCircle(center, r * 0.30, stroke);
    case 24: // Purva Bhadrapada: Sword
      segs(const [(-0.60, 0.60, 0.68, -0.68), (-0.54, 0.08, -0.08, 0.54)]);
    case 25: // Uttara Bhadrapada: Twin wavy water/serpents
      for (final dy in [-0.28, 0.28]) {
        canvas.drawPath(
          Path()
            ..moveTo(px(-0.74), py(dy))
            ..quadraticBezierTo(px(-0.36), py(dy - 0.34), px(0.0), py(dy))
            ..quadraticBezierTo(px(0.36), py(dy + 0.34), px(0.74), py(dy)),
          stroke,
        );
      }
    case 26: // Revati: Swimming fish
    default:
      canvas.drawPath(
        Path()
          ..moveTo(px(-0.72), py(0.0))
          ..quadraticBezierTo(px(-0.05), py(-0.68), px(0.45), py(0.0))
          ..lineTo(px(0.76), py(-0.40))
          ..lineTo(px(0.76), py(0.40))
          ..lineTo(px(0.45), py(0.0))
          ..quadraticBezierTo(px(-0.05), py(0.68), px(-0.72), py(0.0)),
        stroke,
      );
      canvas.drawCircle(p(-0.36, -0.06), math.max(sw * 0.7, 0.8), fill);
  }
}

class NakshatraPictogramIcon extends StatelessWidget {
  final int index;
  final double size;
  final Color? color;

  const NakshatraPictogramIcon({
    super.key,
    required this.index,
    this.size = 14.0,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final safeIdx = ((index % 27) + 27) % 27;
    final meta = kNakshatraCatalog[safeIdx];
    return Tooltip(
      message: '${meta.name} • ${meta.symbolName} (${meta.ruler})',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _NakshatraIconPainter(
            index: safeIdx,
            color: color ?? meta.colorTint,
          ),
        ),
      ),
    );
  }
}

class _NakshatraIconPainter extends CustomPainter {
  final int index;
  final Color color;

  const _NakshatraIconPainter({required this.index, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    paintNakshatraPictogram(
      canvas,
      index,
      Offset(size.width * 0.5, size.height * 0.5),
      math.min(size.width, size.height),
      color,
    );
  }

  @override
  bool shouldRepaint(covariant _NakshatraIconPainter oldDelegate) =>
      oldDelegate.index != index || oldDelegate.color != color;
}
