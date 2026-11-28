import 'package:flutter/material.dart';
import 'dart:math' as math;

import '../ffi_bridge.dart' show bodyGlyph, kSignGlyphs, kSignShortNames;
import '../models/varga_catalog.dart' show normalizeVargaCode, vargaMetaForCode;
import '../screens/chart_wheel_painter.dart' show SubtleCrownMark;
import '../theme.dart';
import 'astro_info_tooltip.dart';
import 'nakshatra_pictograms.dart';

/// Planet badge labeling mode for Vedic Square Charts.
/// - `'vedic_abbr'`: Traditional Jyotish 2-letter codes (`Su`, `Mo`, `Ra`, `Ke`).
/// - `'western_glyphs'`: Astronomical glyphs (`☉`, `☽`, `☊`, `☋`).
/// - `'both'`: Combined glyph + abbreviation (`☉Su`, `☽Mo`).
String normalizeVedicLabelStyle(String? raw) {
  switch (raw?.trim().toLowerCase()) {
    case 'western_glyphs':
    case 'western':
    case 'glyphs':
      return 'western_glyphs';
    case 'both':
      return 'both';
    default:
      return 'vedic_abbr';
  }
}

/// Pure geometry and mapping helpers for North Indian (Diamond / Bhava-fixed)
/// and South Indian (4x4 / Rashi-fixed) Vedic square charts.
class VedicSquareChartGeometry {
  static const List<String> signShortNames = kSignShortNames;

  static const List<String> signSanskritNames = [
    'Mesha',
    'Vrishabha',
    'Mithuna',
    'Karka',
    'Simha',
    'Kanya',
    'Tula',
    'Vrishchika',
    'Dhanu',
    'Makara',
    'Kumbha',
    'Meena',
  ];

  /// In North Indian charts, houses 1..12 occupy fixed diamond/triangular
  /// regions counter-clockwise starting with House 1 at Top-Center.
  /// Returns the Rashi number (1..12, where 1 = Aries, 12 = Pisces) inside [house1to12].
  static int northIndianRashiForHouse(int house1to12, int ascSign0to11) {
    final h = ((house1to12 - 1) % 12 + 12) % 12;
    final asc = ((ascSign0to11 % 12) + 12) % 12;
    return ((asc + h) % 12) + 1;
  }

  /// Given a planet in sidereal sign [sign0to11] and Lagna [ascSign0to11],
  /// returns its whole-sign house index (1..12) for North Indian placement.
  static int northIndianHouseForSign(int sign0to11, int ascSign0to11) {
    final s = ((sign0to11 % 12) + 12) % 12;
    final asc = ((ascSign0to11 % 12) + 12) % 12;
    return ((s - asc + 12) % 12) + 1;
  }

  static const List<(int, int)> _kSouthGridCells = [
    (1, 0), (2, 0), (3, 0), (3, 1), (3, 2), (3, 3),
    (2, 3), (1, 3), (0, 3), (0, 2), (0, 1), (0, 0),
  ];

  /// In South Indian charts, the 12 Rashis occupy a fixed clockwise perimeter
  /// on a 4x4 grid starting with Pisces at (col=0, row=0) and Aries at (1, 0).
  static (int col, int row) southIndianGridCellForSign(int sign0to11) =>
      _kSouthGridCells[((sign0to11 % 12) + 12) % 12];

  /// Normalized `[0,1]x[0,1]` polygon vertices for North Indian house `1..12`.
  static List<Offset> northHousePolygon(int house1to12) {
    switch (house1to12) {
      case 1: // Top Center Diamond
        return const [
          Offset(0.50, 0.00),
          Offset(0.25, 0.25),
          Offset(0.50, 0.50),
          Offset(0.75, 0.25),
        ];
      case 2: // Top-Left Upper Triangle
        return const [
          Offset(0.00, 0.00),
          Offset(0.50, 0.00),
          Offset(0.25, 0.25),
        ];
      case 3: // Left-Top Outer Triangle
        return const [
          Offset(0.00, 0.00),
          Offset(0.00, 0.50),
          Offset(0.25, 0.25),
        ];
      case 4: // Left Center Diamond
        return const [
          Offset(0.00, 0.50),
          Offset(0.25, 0.75),
          Offset(0.50, 0.50),
          Offset(0.25, 0.25),
        ];
      case 5: // Left-Bottom Outer Triangle
        return const [
          Offset(0.00, 0.50),
          Offset(0.00, 1.00),
          Offset(0.25, 0.75),
        ];
      case 6: // Bottom-Left Lower Triangle
        return const [
          Offset(0.00, 1.00),
          Offset(0.50, 1.00),
          Offset(0.25, 0.75),
        ];
      case 7: // Bottom Center Diamond
        return const [
          Offset(0.50, 0.50),
          Offset(0.25, 0.75),
          Offset(0.50, 1.00),
          Offset(0.75, 0.75),
        ];
      case 8: // Bottom-Right Lower Triangle
        return const [
          Offset(0.50, 1.00),
          Offset(1.00, 1.00),
          Offset(0.75, 0.75),
        ];
      case 9: // Right-Bottom Outer Triangle
        return const [
          Offset(1.00, 0.50),
          Offset(0.75, 0.75),
          Offset(1.00, 1.00),
        ];
      case 10: // Right Center Diamond
        return const [
          Offset(0.50, 0.50),
          Offset(0.75, 0.75),
          Offset(1.00, 0.50),
          Offset(0.75, 0.25),
        ];
      case 11: // Right-Top Outer Triangle
        return const [
          Offset(1.00, 0.00),
          Offset(0.75, 0.25),
          Offset(1.00, 0.50),
        ];
      case 12: // Top-Right Upper Triangle
      default:
        return const [
          Offset(0.50, 0.00),
          Offset(1.00, 0.00),
          Offset(0.75, 0.25),
        ];
    }
  }

  /// Tests whether normalized point [p] lies strictly inside North Indian house [house1to12].
  static bool isPointStrictlyInNorthHouse(
    int house1to12,
    Offset p, {
    double eps = 0.002,
  }) {
    final verts = northHousePolygon(house1to12);
    if (verts.length < 3) return false;
    final orientCross =
        (verts[1].dx - verts[0].dx) * (verts[2].dy - verts[0].dy) -
            (verts[1].dy - verts[0].dy) * (verts[2].dx - verts[0].dx);
    if (orientCross == 0.0) return false;
    final orient = orientCross > 0.0 ? 1.0 : -1.0;

    for (var i = 0; i < verts.length; i++) {
      final a = verts[i];
      final b = verts[(i + 1) % verts.length];
      final dx = b.dx - a.dx;
      final dy = b.dy - a.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len <= 0.0) return false;
      final signedDist =
          orient * (dx * (p.dy - a.dy) - dy * (p.dx - a.dx)) / len;
      if (signedDist <= eps) return false;
    }
    return true;
  }

  static const List<(double cx, double cy, double w, double h)> _kNorthRectsNak = [
    (0.50, 0.225, 0.21, 0.145),
    (0.25, 0.102, 0.18, 0.072),
    (0.102, 0.25, 0.072, 0.18),
    (0.225, 0.50, 0.145, 0.18),
    (0.102, 0.75, 0.072, 0.18),
    (0.25, 0.898, 0.18, 0.072),
    (0.50, 0.775, 0.21, 0.145),
    (0.75, 0.898, 0.18, 0.072),
    (0.898, 0.75, 0.072, 0.18),
    (0.775, 0.50, 0.145, 0.18),
    (0.898, 0.25, 0.072, 0.18),
    (0.75, 0.102, 0.18, 0.072),
  ];

  static const List<(double cx, double cy, double w, double h)>
      _kNorthRectsPlain = [
    (0.50, 0.240, 0.23, 0.165),
    (0.25, 0.080, 0.20, 0.090),
    (0.080, 0.25, 0.090, 0.20),
    (0.235, 0.50, 0.175, 0.19),
    (0.080, 0.75, 0.090, 0.20),
    (0.25, 0.920, 0.20, 0.090),
    (0.50, 0.760, 0.23, 0.165),
    (0.75, 0.920, 0.20, 0.090),
    (0.920, 0.75, 0.090, 0.20),
    (0.765, 0.50, 0.175, 0.19),
    (0.920, 0.25, 0.090, 0.20),
    (0.75, 0.080, 0.20, 0.090),
  ];

  static const List<Offset> _kNorthRashiAnchors = [
    Offset(0.50, 0.432),
    Offset(0.25, 0.200),
    Offset(0.200, 0.25),
    Offset(0.432, 0.50),
    Offset(0.200, 0.75),
    Offset(0.25, 0.800),
    Offset(0.50, 0.568),
    Offset(0.75, 0.800),
    Offset(0.800, 0.75),
    Offset(0.568, 0.50),
    Offset(0.800, 0.25),
    Offset(0.75, 0.200),
  ];

  /// Strict interior bounding rect (in `[0, 1]^2`) for placing planet badges in North Indian house `1..12`.
  static Rect northHousePlanetRect(int house1to12, {bool showNakshatras = false}) {
    final idx = ((house1to12 - 1) % 12 + 12) % 12;
    final (cx, cy, w, h) =
        showNakshatras ? _kNorthRectsNak[idx] : _kNorthRectsPlain[idx];
    return Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
  }

  /// Strict interior anchor for the Rashi number & label inside North Indian house `1..12`.
  static Offset northHouseRashiAnchor(int house1to12) =>
      _kNorthRashiAnchors[((house1to12 - 1) % 12 + 12) % 12];

  /// Whether badges in North Indian house [house1to12] should flow vertically first (tall side triangles).
  static bool northHouseIsVerticalTriangle(int house1to12) =>
      house1to12 == 3 || house1to12 == 5 || house1to12 == 9 || house1to12 == 11;

  /// Pixel rects for each house's painted Nakshatra perimeter strip on an NxN North Indian diamond.
  static List<({int house, int nakshatraIndex, Rect rect})>
      northNakshatraSegmentTargets(double side, int ascSign) {
    final stripThickness = (side * 0.042).clamp(8.0, 18.0);
    final specs = <(int, Offset, Offset, Offset)>[
      (2, Offset(side * 0.50, 0), Offset.zero, const Offset(0, 1)),
      (3, Offset.zero, Offset(0, side * 0.50), const Offset(1, 0)),
      (5, Offset(0, side * 0.50), Offset(0, side), const Offset(1, 0)),
      (6, Offset(0, side), Offset(side * 0.50, side), const Offset(0, -1)),
      (8, Offset(side * 0.50, side), Offset(side, side), const Offset(0, -1)),
      (9, Offset(side, side), Offset(side, side * 0.50), const Offset(-1, 0)),
      (11, Offset(side, side * 0.50), Offset(side, 0), const Offset(-1, 0)),
      (12, Offset(side, 0), Offset(side * 0.50, 0), const Offset(0, 1)),
    ];
    final out = <({int house, int nakshatraIndex, Rect rect})>[];
    for (final (house, edgeA, edgeB, normal) in specs) {
      final sign0 = northIndianRashiForHouse(house, ascSign) - 1;
      for (final seg in nakshatraSegmentsForSign(sign0)) {
        final s = 0.08 + seg.startFrac * 0.84;
        final e = 0.08 + seg.endFrac * 0.84;
        final pA = Offset.lerp(edgeA, edgeB, s)!;
        final pB = Offset.lerp(edgeA, edgeB, e)!;
        out.add((
          house: house,
          nakshatraIndex: seg.nakshatraIndex,
          rect: Rect.fromPoints(pA, pB + normal * stripThickness),
        ));
      }
    }
    final diamondStrips = <(int, Rect, bool)>[
      (1, Rect.fromLTWH(side * 0.39, side * 0.315, side * 0.22, stripThickness), true),
      (4, Rect.fromLTWH(side * 0.320, side * 0.39, stripThickness, side * 0.22), false),
      (7, Rect.fromLTWH(side * 0.39, side * 0.685 - stripThickness, side * 0.22, stripThickness), true),
      (10, Rect.fromLTWH(side * 0.680 - stripThickness, side * 0.39, stripThickness, side * 0.22), false),
    ];
    for (final (house, bandRect, isHoriz) in diamondStrips) {
      final sign0 = northIndianRashiForHouse(house, ascSign) - 1;
      for (final seg in nakshatraSegmentsForSign(sign0)) {
        final r = isHoriz
            ? Rect.fromLTWH(
                bandRect.left + seg.startFrac * bandRect.width,
                bandRect.top,
                seg.fracSpan * bandRect.width,
                bandRect.height,
              )
            : Rect.fromLTWH(
                bandRect.left,
                bandRect.top + seg.startFrac * bandRect.height,
                bandRect.width,
                seg.fracSpan * bandRect.height,
              );
        out.add((house: house, nakshatraIndex: seg.nakshatraIndex, rect: r));
      }
    }
    return out;
  }

  /// Pixel rects for each sign's painted Nakshatra perimeter strip on an NxN South Indian 4x4 grid.
  static List<({int sign, int nakshatraIndex, Rect rect})>
      southNakshatraSegmentTargets(double side) {
    final cell = side / 4.0;
    final strip = (cell * 0.16).clamp(10.0, 18.0);
    final out = <({int sign, int nakshatraIndex, Rect rect})>[];
    for (var sign = 0; sign < 12; sign++) {
      final (col, row) = southIndianGridCellForSign(sign);
      final left = col * cell;
      final top = row * cell;
      for (final seg in nakshatraSegmentsForSign(sign)) {
        final Rect r;
        if (row == 0) {
          r = Rect.fromLTWH(
            left + seg.startFrac * cell,
            top,
            seg.fracSpan * cell,
            strip,
          );
        } else if (col == 3) {
          r = Rect.fromLTWH(
            left + cell - strip,
            top + seg.startFrac * cell,
            strip,
            seg.fracSpan * cell,
          );
        } else if (row == 3) {
          r = Rect.fromLTWH(
            left + (1.0 - seg.endFrac) * cell,
            top + cell - strip,
            seg.fracSpan * cell,
            strip,
          );
        } else {
          r = Rect.fromLTWH(
            left,
            top + (1.0 - seg.endFrac) * cell,
            strip,
            seg.fracSpan * cell,
          );
        }
        out.add((sign: sign, nakshatraIndex: seg.nakshatraIndex, rect: r));
      }
    }
    return out;
  }

  /// Canonical 2-letter Jyotish / astronomical abbreviation for chart cells.
  static String vedicPlanetShortLabel(String name, {int? id}) {
    switch (id) {
      case 0:
        return 'Su';
      case 1:
        return 'Mo';
      case 2:
        return 'Me';
      case 3:
        return 'Ve';
      case 4:
        return 'Ma';
      case 5:
        return 'Ju';
      case 6:
        return 'Sa';
      case 7:
        return 'Ur';
      case 8:
        return 'Ne';
      case 9:
        return 'Pl';
      case 10:
      case 11:
        return 'Ra';
      case -101:
        return 'Ke';
      case 15:
        return 'Ch';
      case 12:
      case 13:
      case 21:
        return 'Li';
    }
    final lower = name.trim().toLowerCase();
    if (lower.startsWith('sun') || lower == 'surya') return 'Su';
    if (lower.startsWith('moon') || lower == 'chandra') return 'Mo';
    if (lower.startsWith('merc') || lower == 'budha') return 'Me';
    if (lower.startsWith('ven') || lower == 'shukra') return 'Ve';
    if (lower.startsWith('mar') || lower == 'mangala' || lower == 'kuja') {
      return 'Ma';
    }
    if (lower.startsWith('jup') || lower == 'guru' || lower == 'brihaspati') {
      return 'Ju';
    }
    if (lower.startsWith('sat') || lower == 'shani') return 'Sa';
    if (lower.startsWith('ura')) return 'Ur';
    if (lower.startsWith('nep')) return 'Ne';
    if (lower.startsWith('plu')) return 'Pl';
    if (lower.contains('north node') ||
        lower.contains('true node') ||
        lower.contains('mean node') ||
        lower.startsWith('rahu')) {
      return 'Ra';
    }
    if (lower.contains('south node') || lower.startsWith('ketu')) return 'Ke';
    if (lower.startsWith('chir')) return 'Ch';
    if (lower.contains('lilith')) return 'Li';
    final cleaned = name.trim();
    if (cleaned.isEmpty) return '?';
    if (cleaned.length <= 2) return cleaned;
    return '${cleaned[0].toUpperCase()}${cleaned[1].toLowerCase()}';
  }

  /// Returns Western astronomical symbol for a body (`☉`, `☽`, `☿`, ...).
  static String westernPlanetGlyphFor(String name, {int? id, String? existing}) {
    if (existing != null && existing.trim().isNotEmpty && existing != '?') {
      return existing.trim();
    }
    switch (id) {
      case 0:
        return '☉';
      case 1:
        return '☽';
      case 2:
        return '☿';
      case 3:
        return '♀';
      case 4:
        return '♂';
      case 5:
        return '♃';
      case 6:
        return '♄';
      case 7:
        return '♅';
      case 8:
        return '♆';
      case 9:
        return '♇';
      case 10:
      case 11:
        return '☊';
      case -101:
        return '☋';
      case 15:
        return '⚷';
    }
    return bodyGlyph(name);
  }

  /// Canonical house (or cell) sign index 0..11 from a planet map.
  static int planetSignIndex(Map<String, dynamic> p) {
    final idx = (p['signIndex'] as num?)?.toInt();
    if (idx != null) return ((idx % 12) + 12) % 12;
    final lon = (p['lon'] as num?)?.toDouble() ?? 0.0;
    final norm = ((lon % 360.0) + 360.0) % 360.0;
    return (norm ~/ 30) % 12;
  }

  /// Normalized within-sign degree integer (0..29) for compact cell readouts.
  static int planetDegInSign(Map<String, dynamic> p) {
    final d = (p['deg'] as num?)?.toInt();
    if (d != null) return d.clamp(0, 29);
    final lon = (p['lon'] as num?)?.toDouble() ?? 0.0;
    final norm = ((lon % 360.0) + 360.0) % 360.0;
    return (norm % 30.0).floor().clamp(0, 29);
  }

  /// Resolves Lagna sign (0..11), falling back to Chandra Lagna (Moon sign)
  /// or Aries (0) when birth time/location is unavailable (houseless chart).
  static ({int sign, bool isChandraFallback}) resolveAnchorSign({
    required bool hasHouses,
    required double ascLon,
    required List<Map<String, dynamic>> planets,
  }) {
    if (hasHouses) {
      final norm = ((ascLon % 360.0) + 360.0) % 360.0;
      return (sign: (norm ~/ 30) % 12, isChandraFallback: false);
    }
    for (final p in planets) {
      final id = (p['id'] as num?)?.toInt();
      final name = (p['name'] as String?)?.toLowerCase() ?? '';
      if (id == 1 || name == 'moon') {
        return (sign: planetSignIndex(p), isChandraFallback: true);
      }
    }
    return (sign: 0, isChandraFallback: true);
  }

  /// Maps a Dasha lord string ("Sun", "Moon", "Rahu", "Ketu", etc.) to canonical
  /// short code ("Su", "Mo", "Ra", "Ke", ...) for badge highlighting.
  static String dashaLordShortCode(String? lordName) {
    if (lordName == null || lordName.trim().isEmpty) return '';
    return vedicPlanetShortLabel(lordName);
  }
}

class PlacedVedicPlanet {
  final int? natalIndex;
  final bool isTransit;
  final Map<String, dynamic> planet;
  final String shortCode;
  final String westernGlyph;
  final int deg;
  final bool isRetrograde;
  final int? nakshatraIndex;

  const PlacedVedicPlanet({
    required this.natalIndex,
    required this.isTransit,
    required this.planet,
    required this.shortCode,
    required this.westernGlyph,
    required this.deg,
    required this.isRetrograde,
    this.nakshatraIndex,
  });
}

/// Interactive North Indian Diamond (`vedic_north`) or South Indian 4x4
/// Fixed-Rashi (`vedic_south`) Vedic chart widget.
class VedicSquareChart extends StatelessWidget {
  final String style; // 'vedic_north' | 'vedic_south'
  final String planetLabelStyle; // 'vedic_abbr' | 'western_glyphs' | 'both'
  final bool showNakshatras;
  final double nakshatraOffsetDeg;
  final List<Map<String, dynamic>> planets;
  final List<Map<String, dynamic>> outerPlanets;
  final double ascLon;
  final bool hasHouses;
  final int? selectedPlanetIndex;
  final ValueChanged<int>? onPlanetSelected;
  final String? chartTitle;
  final String? ayanamsaLabel;
  final Map<String, dynamic>? dashaSummary;
  final Map<String, dynamic>? activeDasha;
  final bool interactive;
  final bool transparentBackground;
  final ChartOverlayPreferencesConfig? chartOverlays;
  final String? masterOfNativityPlanetName;
  final String vargaDivision;
  final List<Map<String, dynamic>> asteroids;
  final bool showAsteroids;

  const VedicSquareChart({
    super.key,
    required this.style,
    this.planetLabelStyle = 'vedic_abbr',
    this.showNakshatras = false,
    this.nakshatraOffsetDeg = 0.0,
    required this.planets,
    this.outerPlanets = const [],
    required this.ascLon,
    this.hasHouses = true,
    this.selectedPlanetIndex,
    this.onPlanetSelected,
    this.chartTitle,
    this.ayanamsaLabel,
    this.dashaSummary,
    this.activeDasha,
    this.interactive = true,
    this.transparentBackground = false,
    this.chartOverlays,
    this.masterOfNativityPlanetName,
    this.vargaDivision = 'D1',
    this.asteroids = const [],
    this.showAsteroids = false,
  });

  bool get _isSouth => style == 'vedic_south';

  @override
  Widget build(BuildContext context) {
    final normLabelStyle = normalizeVedicLabelStyle(planetLabelStyle);
    return LayoutBuilder(
      builder: (context, constraints) {
        final rawW = constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        final rawH =
            constraints.maxHeight.isFinite ? constraints.maxHeight : rawW;
        final side = math.min(rawW, rawH).clamp(72.0, 720.0);
        final isMiniature = !interactive || side < 175.0;

        final anchor = VedicSquareChartGeometry.resolveAnchorSign(
          hasHouses: hasHouses,
          ascLon: ascLon,
          planets: planets,
        );

        final resolvedActive = activeDasha ??
            (dashaSummary?['active'] as Map?)?.cast<String, dynamic>();
        final activeMdLord = VedicSquareChartGeometry.dashaLordShortCode(
          resolvedActive?['mahadasha']?['lord'] as String?,
        );
        final activeAdLord = VedicSquareChartGeometry.dashaLordShortCode(
          resolvedActive?['antardasha']?['lord'] as String?,
        );

        final nakName = dashaSummary?['nakshatraName'] as String?;
        final nakPada = (dashaSummary?['nakshatraPada'] as num?)?.toInt();
        final activeSummary = resolvedActive?['summaryLine'] as String?;

        final Map<int, List<PlacedVedicPlanet>> buckets = {};
        void addBody(
          Map<String, dynamic> p, {
          int? natalIndex,
          required bool isTransit,
        }) {
          final sign = VedicSquareChartGeometry.planetSignIndex(p);
          final key = _isSouth
              ? sign
              : VedicSquareChartGeometry.northIndianHouseForSign(
                  sign,
                  anchor.sign,
                );
          final name = (p['name'] as String?) ?? '?';
          final id = (p['id'] as num?)?.toInt();
          final rawLon = (p['lon'] as num?)?.toDouble();
          final int? nakIdx = rawLon != null
              ? nakshatraIndexForSiderealLon(rawLon - nakshatraOffsetDeg)
              : null;
          buckets.putIfAbsent(key, () => []).add(
                PlacedVedicPlanet(
                  natalIndex: natalIndex,
                  isTransit: isTransit,
                  planet: p,
                  shortCode: VedicSquareChartGeometry.vedicPlanetShortLabel(
                    name,
                    id: id,
                  ),
                  westernGlyph: VedicSquareChartGeometry.westernPlanetGlyphFor(
                    name,
                    id: id,
                    existing: p['glyph'] as String?,
                  ),
                  deg: VedicSquareChartGeometry.planetDegInSign(p),
                  isRetrograde: p['isRetrograde'] == true,
                  nakshatraIndex: nakIdx,
                ),
              );
        }

        for (var i = 0; i < planets.length; i++) {
          addBody(planets[i], natalIndex: i, isTransit: false);
        }
        for (final t in outerPlanets) {
          addBody(t, natalIndex: null, isTransit: true);
        }

        final painter = VedicSquareChartPainter(
          isSouth: _isSouth,
          planetLabelStyle: normLabelStyle,
          showNakshatras: showNakshatras,
          ascSign: anchor.sign,
          hasHouses: hasHouses,
          isChandraFallback: anchor.isChandraFallback,
          chartTitle: chartTitle,
          ayanamsaLabel: ayanamsaLabel,
          nakshatraLabel: nakName != null
              ? '$nakName${nakPada != null ? " P$nakPada" : ""}'
              : null,
          activeDashaLabel: activeSummary,
          transparentBackground: transparentBackground,
          paintPlanetTextOnly: isMiniature,
          buckets: buckets,
          selectedPlanetIndex: selectedPlanetIndex,
          activeMdShortCode: activeMdLord,
          activeAdShortCode: activeAdLord,
          chartOverlays: chartOverlays ??
              AppThemeController.instance.defaultChartSettings.chartOverlays,
          vargaDivision: vargaDivision,
          asteroids: asteroids,
          showAsteroids: showAsteroids,
        );

        if (isMiniature) {
          return Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              key: Key(_isSouth ? 'vedic_south_chart' : 'vedic_north_chart'),
              width: side,
              height: side,
              child: CustomPaint(painter: painter),
            ),
          );
        }

        return Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            key: Key(_isSouth ? 'vedic_south_chart' : 'vedic_north_chart'),
            width: side,
            height: side,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: painter),
                ),
                if (interactive)
                  if (!_isSouth)
                    ..._buildNorthKbHitTargets(
                      context: context,
                      side: side,
                      ascSign: anchor.sign,
                    )
                  else
                    ..._buildSouthKbHitTargets(
                      context: context,
                      side: side,
                      ascSign: anchor.sign,
                    ),
                if (!_isSouth)
                  Positioned(
                    left: side * 0.50 - 26,
                    top: side * (showNakshatras ? 0.048 : 0.032),
                    width: 52,
                    child: IgnorePointer(
                      child: Text(
                        hasHouses ? 'Asc' : 'Ch-Lg',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.gold,
                          fontSize: (side * 0.025).clamp(8.5, 10.5),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                if (!_isSouth)
                  ..._buildNorthPlanetOverlays(
                    side: side,
                    buckets: buckets,
                    labelStyle: normLabelStyle,
                    activeMd: activeMdLord,
                    activeAd: activeAdLord,
                  )
                else
                  ..._buildSouthPlanetOverlays(
                    side: side,
                    buckets: buckets,
                    labelStyle: normLabelStyle,
                    activeMd: activeMdLord,
                    activeAd: activeAdLord,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVedicKbHitTarget({
    required Key key,
    required Rect rect,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Positioned.fromRect(
      rect: rect,
      child: Tooltip(
        message: tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: key,
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildNorthKbHitTargets({
    required BuildContext context,
    required double side,
    required int ascSign,
  }) {
    final out = <Widget>[];
    final signW = (side * 0.115).clamp(24.0, 38.0);
    const signH = 18.0;
    for (var house = 1; house <= 12; house++) {
      final sign0 =
          VedicSquareChartGeometry.northIndianRashiForHouse(house, ascSign) - 1;
      final anchor = VedicSquareChartGeometry.northHouseRashiAnchor(house);
      out.add(
        _buildVedicKbHitTarget(
          key: Key('vedic_north_sign_hit_$house'),
          rect: Rect.fromCenter(
            center: Offset(anchor.dx * side, anchor.dy * side),
            width: signW,
            height: signH,
          ),
          tooltip: signHoverSummary(sign0),
          onTap: () => showSignTooltipPopover(context, sign0),
        ),
      );
    }
    if (showNakshatras) {
      for (final t in VedicSquareChartGeometry.northNakshatraSegmentTargets(
        side,
        ascSign,
      )) {
        out.add(
          _buildVedicKbHitTarget(
            key: Key('vedic_north_nak_hit_${t.house}_${t.nakshatraIndex}'),
            rect: t.rect,
            tooltip: nakshatraHoverSummary(t.nakshatraIndex),
            onTap: () => showNakshatraTooltipPopover(context, t.nakshatraIndex),
          ),
        );
      }
    }
    return out;
  }

  List<Widget> _buildSouthKbHitTargets({
    required BuildContext context,
    required double side,
    required int ascSign,
  }) {
    final out = <Widget>[];
    final cell = side / 4.0;
    final stripPad = showNakshatras ? (cell * 0.16).clamp(10.0, 18.0) : 0.0;
    final headerPad = (cell * 0.24).clamp(14.0, 22.0);
    for (var sign = 0; sign < 12; sign++) {
      final (col, row) =
          VedicSquareChartGeometry.southIndianGridCellForSign(sign);
      final isAsc = sign == ascSign;
      final leftInset = (isAsc ? cell * 0.21 : 4.0) +
          ((showNakshatras && col == 0 && (row == 1 || row == 2))
              ? stripPad
              : 0.0);
      final rightInset =
          (showNakshatras && col == 3 && (row == 1 || row == 2))
              ? stripPad + 2.0
              : 4.0;
      final top = row * cell + (row == 0 ? stripPad + 1.0 : 1.0);
      out.add(
        _buildVedicKbHitTarget(
          key: Key('vedic_south_sign_hit_$sign'),
          rect: Rect.fromLTWH(
            col * cell + leftInset,
            top,
            math.max(cell - leftInset - rightInset, 16.0),
            math.max(headerPad - 2.0, 14.0),
          ),
          tooltip: signHoverSummary(sign),
          onTap: () => showSignTooltipPopover(context, sign),
        ),
      );
    }
    if (showNakshatras) {
      for (final t
          in VedicSquareChartGeometry.southNakshatraSegmentTargets(side)) {
        out.add(
          _buildVedicKbHitTarget(
            key: Key('vedic_south_nak_hit_${t.sign}_${t.nakshatraIndex}'),
            rect: t.rect,
            tooltip: nakshatraHoverSummary(t.nakshatraIndex),
            onTap: () => showNakshatraTooltipPopover(context, t.nakshatraIndex),
          ),
        );
      }
    }
    return out;
  }

  Widget _buildWrappedPlanetOverlay({
    required Rect box,
    required List<PlacedVedicPlanet> entries,
    required double side,
    required String labelStyle,
    required String activeMd,
    required String activeAd,
    bool isVertical = false,
    bool topLeftAlign = false,
  }) {
    final minBadgeLayoutW =
        (labelStyle == 'both' ? 92.0 : 72.0) + (showNakshatras ? 16.0 : 0.0);
    final isCompact = side < 290.0 || entries.length > 3;
    final align = topLeftAlign ? Alignment.topLeft : Alignment.center;
    final badges = <Widget>[
      for (final e in entries)
        _buildPlanetBadge(
          entry: e,
          labelStyle: labelStyle,
          compact: isCompact,
          activeMd: activeMd,
          activeAd: activeAd,
        ),
    ];
    return Positioned(
      left: box.left,
      top: box.top,
      width: box.width,
      height: box.height,
      child: Align(
        alignment: align,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: align,
          child: ConstrainedBox(
            constraints: isVertical
                ? BoxConstraints(maxHeight: math.max(box.height, 58.0))
                : BoxConstraints(maxWidth: math.max(box.width, minBadgeLayoutW)),
            child: Wrap(
              direction: isVertical ? Axis.vertical : Axis.horizontal,
              alignment: isVertical ? WrapAlignment.center : WrapAlignment.start,
              runAlignment: WrapAlignment.center,
              spacing: isCompact ? 2.0 : (isVertical ? 3.0 : 3.5),
              runSpacing: isCompact ? 2.0 : 3.0,
              children: badges,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildNorthPlanetOverlays({
    required double side,
    required Map<int, List<PlacedVedicPlanet>> buckets,
    required String labelStyle,
    required String activeMd,
    required String activeAd,
  }) {
    final widgets = <Widget>[];
    for (var house = 1; house <= 12; house++) {
      final entries = buckets[house];
      if (entries == null || entries.isEmpty) continue;
      final norm = VedicSquareChartGeometry.northHousePlanetRect(
        house,
        showNakshatras: showNakshatras,
      );
      widgets.add(
        _buildWrappedPlanetOverlay(
          box: Rect.fromLTWH(
            norm.left * side,
            norm.top * side,
            norm.width * side,
            norm.height * side,
          ),
          entries: entries,
          side: side,
          labelStyle: labelStyle,
          activeMd: activeMd,
          activeAd: activeAd,
          isVertical:
              VedicSquareChartGeometry.northHouseIsVerticalTriangle(house),
        ),
      );
    }
    return widgets;
  }

  List<Widget> _buildSouthPlanetOverlays({
    required double side,
    required Map<int, List<PlacedVedicPlanet>> buckets,
    required String labelStyle,
    required String activeMd,
    required String activeAd,
  }) {
    final widgets = <Widget>[];
    final cell = side / 4.0;
    final stripPad = showNakshatras ? (cell * 0.16).clamp(10.0, 18.0) : 0.0;
    final headerPad = (cell * 0.24).clamp(14.0, 22.0);
    for (var sign = 0; sign < 12; sign++) {
      final entries = buckets[sign];
      if (entries == null || entries.isEmpty) continue;
      final (col, row) =
          VedicSquareChartGeometry.southIndianGridCellForSign(sign);
      final leftInset =
          (showNakshatras && col == 0 && (row == 1 || row == 2))
              ? stripPad + 2.0
              : 3.0;
      final rightInset =
          (showNakshatras && col == 3 && (row == 1 || row == 2))
              ? stripPad + 2.0
              : 3.0;
      final topInset =
          headerPad + ((showNakshatras && row == 0) ? stripPad : 0.0);
      final botInset = (showNakshatras && row == 3) ? stripPad + 2.0 : 3.0;
      widgets.add(
        _buildWrappedPlanetOverlay(
          box: Rect.fromLTWH(
            col * cell + leftInset,
            row * cell + topInset,
            math.max(cell - leftInset - rightInset, 12.0),
            math.max(cell - topInset - botInset, 12.0),
          ),
          entries: entries,
          side: side,
          labelStyle: labelStyle,
          activeMd: activeMd,
          activeAd: activeAd,
          topLeftAlign: true,
        ),
      );
    }
    return widgets;
  }

  Widget _buildPlanetBadge({
    required PlacedVedicPlanet entry,
    required String labelStyle,
    required bool compact,
    required String activeMd,
    required String activeAd,
  }) {
    final isSelected =
        !entry.isTransit &&
        entry.natalIndex != null &&
        selectedPlanetIndex == entry.natalIndex;
    final isMd = !entry.isTransit &&
        activeMd.isNotEmpty &&
        entry.shortCode == activeMd;
    final isAd = !entry.isTransit &&
        activeAd.isNotEmpty &&
        entry.shortCode == activeAd;

    final baseColor = entry.isTransit
        ? AppTheme.secondary
        : isSelected
            ? AppTheme.secondary
            : isMd
                ? AppTheme.primary
                : isAd
                    ? AppTheme.gold
                    : AppTheme.text;

    final bgColor = entry.isTransit
        ? AppTheme.secondary.withValues(alpha: 0.14)
        : isSelected
            ? AppTheme.secondary.withValues(alpha: 0.24)
            : isMd
                ? AppTheme.primary.withValues(alpha: 0.16)
                : isAd
                    ? AppTheme.gold.withValues(alpha: 0.14)
                    : AppTheme.surface.withValues(alpha: 0.78);

    final borderColor = isSelected
        ? AppTheme.secondary
        : entry.isTransit
            ? AppTheme.secondary.withValues(alpha: 0.55)
            : isMd
                ? AppTheme.primary
                : isAd
                    ? AppTheme.gold.withValues(alpha: 0.85)
                    : AppTheme.border;

    final rxMark = entry.isRetrograde ? 'ᴿ' : '';
    final fontSize = compact ? 9.5 : 10.5;
    final showGlyph =
        labelStyle == 'western_glyphs' || labelStyle == 'both';
    final showAbbr = labelStyle == 'vedic_abbr' || labelStyle == 'both';

    final spans = <InlineSpan>[
      if (entry.isTransit)
        TextSpan(
          text: 'TR ',
          style: TextStyle(
            color: baseColor,
            fontSize: fontSize - 0.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      if (showGlyph)
        TextSpan(
          text: entry.westernGlyph,
          style: TextStyle(
            color: baseColor,
            fontSize: fontSize + 1.0,
            fontFamily: 'AstroSymbols',
            fontWeight: FontWeight.w700,
          ),
        ),
      if (showGlyph && showAbbr)
        TextSpan(
          text: ' ',
          style: TextStyle(fontSize: fontSize),
        ),
      if (showAbbr)
        TextSpan(
          text: entry.shortCode,
          style: TextStyle(
            color: baseColor,
            fontSize: fontSize,
            fontWeight: isSelected || isMd ? FontWeight.w800 : FontWeight.w700,
          ),
        ),
      TextSpan(
        text: entry.isTransit ? rxMark : '$rxMark ${entry.deg}°',
        style: TextStyle(
          color: baseColor,
          fontSize: fontSize,
          fontWeight: isSelected || isMd ? FontWeight.w800 : FontWeight.w700,
        ),
      ),
    ];

    final chip = Container(
      key: (!entry.isTransit && entry.natalIndex != null)
          ? Key('vedic_planet_badge_${entry.natalIndex}')
          : null,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 3.5 : 5.0,
        vertical: compact ? 1.5 : 2.5,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: borderColor,
          width: isSelected || isMd ? 1.35 : 0.85,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!entry.isTransit &&
                AppThemeController.instance.isTraditionalLensActive &&
                masterOfNativityPlanetName != null &&
                masterOfNativityPlanetName!.trim().toLowerCase() != 'sun' &&
                ((entry.planet['name'] as String?) ?? '').trim().toLowerCase() ==
                    masterOfNativityPlanetName!.trim().toLowerCase()) ...[
              SubtleCrownMark(
                key: const Key('vedic_master_crown_badge'),
                width: (fontSize * 0.72).clamp(6.8, 9.5),
                color: AppTheme.gold.withValues(alpha: 0.68),
                strokeWidth: 0.8,
              ),
              const SizedBox(width: 2.5),
            ],
            Text.rich(
              TextSpan(children: spans),
              maxLines: 1,
              softWrap: false,
            ),
            if (showNakshatras && !entry.isTransit && entry.nakshatraIndex != null) ...[
              const SizedBox(width: 2.5),
              NakshatraPictogramIcon(
                index: entry.nakshatraIndex!,
                size: compact ? 9.0 : 10.5,
                color: baseColor.withValues(alpha: 0.9),
              ),
            ],
          ],
        ),
      ),
    );

    if (entry.isTransit || entry.natalIndex == null || onPlanetSelected == null) {
      return chip;
    }

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${entry.planet['name'] ?? entry.shortCode} ${entry.deg} degrees',
      child: InkWell(
        onTap: () => onPlanetSelected!(entry.natalIndex!),
        borderRadius: BorderRadius.circular(5),
        child: chip,
      ),
    );
  }
}

class VedicSquareChartPainter extends CustomPainter {
  final bool isSouth;
  final String planetLabelStyle;
  final bool showNakshatras;
  final int ascSign;
  final bool hasHouses;
  final bool isChandraFallback;
  final String? chartTitle;
  final String? ayanamsaLabel;
  final String? nakshatraLabel;
  final String? activeDashaLabel;
  final bool transparentBackground;
  final bool paintPlanetTextOnly;
  final Map<int, List<PlacedVedicPlanet>> buckets;
  final int? selectedPlanetIndex;
  final String activeMdShortCode;
  final String activeAdShortCode;
  final ChartOverlayPreferencesConfig chartOverlays;
  final String vargaDivision;
  final List<Map<String, dynamic>> asteroids;
  final bool showAsteroids;
  final int themeToken;

  VedicSquareChartPainter({
    required this.isSouth,
    required this.planetLabelStyle,
    required this.showNakshatras,
    required this.ascSign,
    required this.hasHouses,
    required this.isChandraFallback,
    required this.chartTitle,
    required this.ayanamsaLabel,
    required this.nakshatraLabel,
    required this.activeDashaLabel,
    required this.transparentBackground,
    required this.paintPlanetTextOnly,
    required this.buckets,
    required this.selectedPlanetIndex,
    required this.activeMdShortCode,
    required this.activeAdShortCode,
    this.chartOverlays = const ChartOverlayPreferencesConfig(),
    this.vargaDivision = 'D1',
    this.asteroids = const [],
    this.showAsteroids = false,
  }) : themeToken = Object.hash(
          AppTheme.palette.id,
          AppTheme.isDark,
          AppTheme.surface,
          AppTheme.primary,
        );

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final rect = Rect.fromLTWH(0, 0, side, side);

    final bgPaint = Paint()
      ..color = transparentBackground
          ? AppTheme.surface.withValues(alpha: AppTheme.isDark ? 0.34 : 0.42)
          : AppTheme.surface;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      bgPaint,
    );

    final outerStroke = Paint()
      ..color = AppTheme.primary.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final gridStroke = Paint()
      ..color = AppTheme.border.withValues(alpha: AppTheme.isDark ? 0.95 : 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05;

    if (isSouth) {
      _paintSouthIndian(canvas, side, outerStroke, gridStroke);
    } else {
      _paintNorthIndian(canvas, side, outerStroke, gridStroke);
    }

    if (!paintPlanetTextOnly) {
      final normVarga = normalizeVargaCode(vargaDivision);
      if (normVarga != 'D1' && !isSouth) {
        final meta = vargaMetaForCode(normVarga);
        final vLabel = side >= 220 ? '$normVarga • ${meta.sanskrit}' : normVarga;
        final vTp = TextPainter(
          text: TextSpan(
            text: vLabel,
            style: TextStyle(
              color: AppTheme.gold,
              fontSize: (side * 0.032).clamp(8.5, 11.5),
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: side * 0.42);
        final pill = RRect.fromRectAndRadius(
          Rect.fromLTWH(6.0, 6.0, vTp.width + 10.0, vTp.height + 4.0),
          const Radius.circular(8),
        );
        canvas.drawRRect(
          pill,
          Paint()..color = AppTheme.surface.withValues(alpha: 0.88),
        );
        canvas.drawRRect(
          pill,
          Paint()
            ..color = AppTheme.gold.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9,
        );
        vTp.paint(canvas, const Offset(11.0, 8.0));
      }
      if (showAsteroids && asteroids.isNotEmpty) {
        _paintAsteroidTags(canvas, side);
      }
    }

    if (!paintPlanetTextOnly &&
        (chartOverlays.specialLagnas || chartOverlays.arudhaPadas)) {
      final tags = <String>[
        if (chartOverlays.specialLagnas) 'HL/GL',
        if (chartOverlays.arudhaPadas) 'AL/UL',
      ].join(' • ');
      final tp = TextPainter(
        text: TextSpan(
          text: tags,
          style: TextStyle(
            color: AppTheme.gold.withValues(alpha: 0.9),
            fontSize: 9.0,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(side - tp.width - 8, side - tp.height - 6));
    }
  }

  String _miniPlanetLabel(PlacedVedicPlanet e) {
    switch (planetLabelStyle) {
      case 'western_glyphs':
        return e.westernGlyph;
      case 'both':
        return '${e.westernGlyph}${e.shortCode}';
      default:
        return e.shortCode;
    }
  }

  void _paintNorthIndian(
    Canvas canvas,
    double side,
    Paint outerStroke,
    Paint gridStroke,
  ) {
    // Highlight Lagna house (H1) diamond softly so orientation is obvious.
    final lagnaPath = Path()
      ..moveTo(side * 0.5, 0)
      ..lineTo(side * 0.25, side * 0.25)
      ..lineTo(side * 0.5, side * 0.5)
      ..lineTo(side * 0.75, side * 0.25)
      ..close();
    canvas.drawPath(
      lagnaPath,
      Paint()
        ..color = AppTheme.gold.withValues(alpha: AppTheme.isDark ? 0.08 : 0.09)
        ..style = PaintingStyle.fill,
    );

    // Optional proportional Nakshatra perimeter & Kendra strips
    if (showNakshatras) {
      _paintNorthNakshatraStrips(canvas, side);
    }

    // Diagonals
    canvas.drawLine(Offset.zero, Offset(side, side), gridStroke);
    canvas.drawLine(Offset(side, 0), Offset(0, side), gridStroke);

    // Inner diamond
    final midTop = Offset(side * 0.5, 0);
    final midLeft = Offset(0, side * 0.5);
    final midBot = Offset(side * 0.5, side);
    final midRight = Offset(side, side * 0.5);
    final diamond = Path()
      ..moveTo(midTop.dx, midTop.dy)
      ..lineTo(midLeft.dx, midLeft.dy)
      ..lineTo(midBot.dx, midBot.dy)
      ..lineTo(midRight.dx, midRight.dy)
      ..close();
    canvas.drawPath(diamond, gridStroke);

    // Outer frame
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0.8, 0.8, side - 1.6, side - 1.6),
        const Radius.circular(12),
      ),
      outerStroke,
    );

    // Unambiguous Rashi numbers + sign cues inside all 12 fixed houses
    final numFont = (side * 0.029).clamp(7.5, 11.5);
    for (var house = 1; house <= 12; house++) {
      final rashi = VedicSquareChartGeometry.northIndianRashiForHouse(
        house,
        ascSign,
      );
      final sign0 = rashi - 1;
      final anchor = VedicSquareChartGeometry.northHouseRashiAnchor(house);
      final isLagna = house == 1;
      final isDiamond = house == 1 || house == 4 || house == 7 || house == 10;
      final signCue = planetLabelStyle == 'western_glyphs'
          ? kSignGlyphs[sign0]
          : VedicSquareChartGeometry.signShortNames[sign0];
      final labelText = isDiamond && !paintPlanetTextOnly
          ? '$rashi $signCue'
          : '$rashi';

      _drawCenteredText(
        canvas,
        text: labelText,
        center: Offset(side * anchor.dx, side * anchor.dy),
        maxWidth: side * 0.14,
        style: TextStyle(
          color: isLagna
              ? AppTheme.gold
              : AppTheme.textMuted.withValues(alpha: 0.92),
          fontSize: numFont,
          fontWeight: isLagna ? FontWeight.w800 : FontWeight.w700,
        ),
      );
    }

    if (paintPlanetTextOnly) {
      final pFont = (side * 0.044).clamp(6.0, 10.5);
      for (var house = 1; house <= 12; house++) {
        final entries = buckets[house];
        if (entries == null || entries.isEmpty) continue;
        final rect = VedicSquareChartGeometry.northHousePlanetRect(
          house,
          showNakshatras: showNakshatras,
        );
        final text = entries.map(_miniPlanetLabel).take(4).join(' ');
        _drawCenteredText(
          canvas,
          text: text,
          center: Offset(rect.center.dx * side, rect.center.dy * side),
          maxWidth: rect.width * side,
          style: TextStyle(
            color: AppTheme.text,
            fontSize: pFont,
            fontWeight: FontWeight.w700,
          ),
        );
      }
    }
  }

  void _paintNorthNakshatraStrips(Canvas canvas, double side) {
    final stripThickness = (side * 0.042).clamp(8.0, 18.0);
    _paintNakshatraTargets(
      canvas,
      iconSize: (stripThickness * 0.72).clamp(5.5, 13.0),
      strokeWidth: 0.8,
      borderAlpha: 0.65,
      fillAlpha: AppTheme.isDark ? 0.14 : 0.11,
      iconScale: 0.78,
      targets: VedicSquareChartGeometry.northNakshatraSegmentTargets(
        side,
        ascSign,
      ).map((t) => (t.nakshatraIndex, t.rect)),
    );
  }

  void _paintSouthIndian(
    Canvas canvas,
    double side,
    Paint outerStroke,
    Paint gridStroke,
  ) {
    final cell = side / 4.0;

    // Tint the Lagna / Chandra-Lagna sign cell lightly
    final (ascCol, ascRow) =
        VedicSquareChartGeometry.southIndianGridCellForSign(ascSign);
    final ascRect = Rect.fromLTWH(ascCol * cell, ascRow * cell, cell, cell);
    canvas.drawRect(
      ascRect,
      Paint()
        ..color = AppTheme.gold.withValues(alpha: AppTheme.isDark ? 0.08 : 0.09),
    );

    if (showNakshatras) {
      _paintSouthNakshatraPerimeter(canvas, cell);
    }

    // Center 2x2 well tint
    final centerRect = Rect.fromLTWH(cell, cell, cell * 2.0, cell * 2.0);
    canvas.drawRect(
      centerRect,
      Paint()
        ..color = AppTheme.surfaceHighlight
            .withValues(alpha: transparentBackground ? 0.35 : 0.55),
    );

    // Interior grid lines around center 2x2 box
    for (var i = 1; i <= 3; i++) {
      final pos = cell * i;
      if (i == 2) {
        canvas.drawLine(Offset(pos, 0), Offset(pos, cell), gridStroke);
        canvas.drawLine(Offset(pos, cell * 3), Offset(pos, side), gridStroke);
        canvas.drawLine(Offset(0, pos), Offset(cell, pos), gridStroke);
        canvas.drawLine(Offset(cell * 3, pos), Offset(side, pos), gridStroke);
      } else {
        canvas.drawLine(Offset(pos, 0), Offset(pos, side), gridStroke);
        canvas.drawLine(Offset(0, pos), Offset(side, pos), gridStroke);
      }
    }

    // Outer frame
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0.8, 0.8, side - 1.6, side - 1.6),
        const Radius.circular(12),
      ),
      outerStroke,
    );

    // Compact Lagna double diagonal corner hatch in top-left of ascendant Rashi box
    final hatchPaint = Paint()
      ..color = hasHouses ? AppTheme.gold : AppTheme.secondary.withValues(alpha: 0.75)
      ..strokeWidth = 1.3;
    final d1 = cell * 0.11;
    final d2 = cell * 0.18;
    canvas.drawLine(
      Offset(ascRect.left, ascRect.top + d1),
      Offset(ascRect.left + d1, ascRect.top),
      hatchPaint,
    );
    canvas.drawLine(
      Offset(ascRect.left, ascRect.top + d2),
      Offset(ascRect.left + d2, ascRect.top),
      hatchPaint,
    );

    final signFont = (cell * 0.145).clamp(7.5, 11.0);
    final topTextOffset = showNakshatras ? (cell * 0.16).clamp(10.0, 18.0) : 0.0;
    for (var sign = 0; sign < 12; sign++) {
      final (col, row) =
          VedicSquareChartGeometry.southIndianGridCellForSign(sign);
      final left = col * cell;
      final top = row * cell;
      final isAsc = sign == ascSign;
      final houseNum =
          VedicSquareChartGeometry.northIndianHouseForSign(sign, ascSign);
      final signStr = switch (planetLabelStyle) {
        'western_glyphs' => kSignGlyphs[sign],
        'both' =>
          '${kSignGlyphs[sign]}${VedicSquareChartGeometry.signShortNames[sign]}',
        _ => VedicSquareChartGeometry.signShortNames[sign],
      };
      final header = isAsc
          ? '$signStr • ${hasHouses ? "Asc" : "Ch"}'
          : '$signStr H$houseNum';
      final leftInset = (isAsc ? cell * 0.21 : 5.0) +
          ((showNakshatras && col == 0 && (row == 1 || row == 2))
              ? (cell * 0.16).clamp(10.0, 18.0)
              : 0.0);

      final tp = TextPainter(
        text: TextSpan(
          text: header,
          style: TextStyle(
            color: isAsc ? AppTheme.gold : AppTheme.textMuted,
            fontSize: signFont,
            fontWeight: isAsc ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(cell - leftInset - 4, 10.0));
      tp.paint(
        canvas,
        Offset(left + leftInset, top + (row == 0 ? topTextOffset + 2.5 : 3.5)),
      );

      if (paintPlanetTextOnly) {
        final entries = buckets[sign];
        if (entries != null && entries.isNotEmpty) {
          _drawCenteredText(
            canvas,
            text: entries.map(_miniPlanetLabel).take(4).join(' '),
            center: Offset(left + cell * 0.5, top + cell * 0.62),
            maxWidth: cell - 6.0,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: (cell * 0.19).clamp(6.0, 10.5),
              fontWeight: FontWeight.w700,
            ),
          );
        }
      }
    }

    // Center 2x2 metadata
    final centerW = centerRect.width - 14;
    final normVarga = normalizeVargaCode(vargaDivision);
    final vargaMeta = vargaMetaForCode(normVarga);
    final defaultTitle = normVarga == 'D1'
        ? 'RASHI D-1'
        : '$normVarga ${vargaMeta.sanskrit.toUpperCase()}';
    final titleText = (chartTitle?.trim().isNotEmpty == true)
        ? chartTitle!.trim()
        : defaultTitle;
    final lines = <_CenterTextLine>[
      _CenterTextLine(
        titleText,
        TextStyle(
          color: AppTheme.text,
          fontSize: (side * 0.036).clamp(8.5, 13.5),
          fontWeight: FontWeight.w800,
        ),
      ),
      if (ayanamsaLabel?.trim().isNotEmpty == true)
        _CenterTextLine(
          ayanamsaLabel!.trim(),
          TextStyle(
            color: AppTheme.secondary,
            fontSize: (side * 0.029).clamp(7.0, 11.0),
            fontWeight: FontWeight.w700,
          ),
        ),
      if (nakshatraLabel?.trim().isNotEmpty == true)
        _CenterTextLine(
          nakshatraLabel!.trim(),
          TextStyle(
            color: AppTheme.textMuted,
            fontSize: (side * 0.027).clamp(6.5, 10.5),
            fontWeight: FontWeight.w600,
          ),
        ),
      if (activeDashaLabel?.trim().isNotEmpty == true)
        _CenterTextLine(
          activeDashaLabel!.trim(),
          TextStyle(
            color: AppTheme.primaryText,
            fontSize: (side * 0.027).clamp(6.5, 10.5),
            fontWeight: FontWeight.w700,
          ),
        ),
    ];

    var totalH = 0.0;
    final painters = <TextPainter>[];
    for (final line in lines) {
      final tp = TextPainter(
        text: TextSpan(text: line.text, style: line.style),
        textAlign: TextAlign.center,
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: centerW);
      painters.add(tp);
      totalH += tp.height + 3.0;
    }
    var y = centerRect.center.dy - (totalH - 3.0) / 2.0;
    for (final tp in painters) {
      tp.paint(canvas, Offset(centerRect.center.dx - tp.width / 2.0, y));
      y += tp.height + 3.0;
    }
  }

  void _paintNakshatraTargets(
    Canvas canvas, {
    required double iconSize,
    required double strokeWidth,
    required double borderAlpha,
    required double fillAlpha,
    required double iconScale,
    required Iterable<(int nakshatraIndex, Rect rect)> targets,
  }) {
    final borderPaint = Paint()
      ..color = AppTheme.border.withValues(alpha: borderAlpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final fillPaint = Paint();
    for (final (nakIdx, rect) in targets) {
      final meta = kNakshatraCatalog[nakIdx];
      fillPaint.color = meta.colorTint.withValues(alpha: fillAlpha);
      canvas.drawRect(rect, fillPaint);
      canvas.drawRect(rect, borderPaint);
      paintNakshatraPictogram(
        canvas,
        nakIdx,
        rect.center,
        math.min(iconSize, math.min(rect.width, rect.height) * iconScale),
        meta.colorTint.withValues(alpha: 0.92),
      );
    }
  }

  void _paintSouthNakshatraPerimeter(Canvas canvas, double cell) {
    final strip = (cell * 0.16).clamp(10.0, 18.0);
    _paintNakshatraTargets(
      canvas,
      iconSize: (strip * 0.72).clamp(5.5, 13.0),
      strokeWidth: 0.75,
      borderAlpha: 0.6,
      fillAlpha: AppTheme.isDark ? 0.16 : 0.12,
      iconScale: 0.8,
      targets: VedicSquareChartGeometry.southNakshatraSegmentTargets(cell * 4.0)
          .map((t) => (t.nakshatraIndex, t.rect)),
    );
  }

  void _paintAsteroidTags(Canvas canvas, double side) {
    final normVarga = normalizeVargaCode(vargaDivision);
    final limit = isSouth ? 10 : 8;
    final visible = asteroids.take(limit).toList();
    if (visible.isEmpty) return;

    // Group visible asteroid codes by zero-based sign / house so each cell
    // displays at most 2 compact tags along its bottom corner without crowding.
    // On non-D1 Parashari vargas, only plot asteroids that carry an explicit
    // projected `vargaSignIndex` rather than approximating with harmonics.
    final byCell = <int, List<String>>{};
    for (final a in visible) {
      final int sign;
      if (normVarga != 'D1') {
        final rawSign = a['vargaSignIndex'] ?? a['varga_sign_index'];
        if (rawSign is! num) continue;
        sign = ((rawSign.toInt() % 12) + 12) % 12;
      } else {
        final lon = ((a['lon'] as num?)?.toDouble() ?? 0.0) % 360.0;
        sign = ((lon / 30.0).floor()) % 12;
      }
      final cellKey = isSouth
          ? sign
          : VedicSquareChartGeometry.northIndianHouseForSign(sign, ascSign);
      final name = ((a['name'] as String?) ?? '${a['mpcNumber'] ?? ''}').trim();
      final code = name.length <= 3 ? name : name.substring(0, 3);
      final list = byCell.putIfAbsent(cellKey, () => <String>[]);
      if (list.length < 2) list.add(code);
    }

    final cell = side / 4.0;
    for (final entry in byCell.entries) {
      final text = entry.value.join(' ');
      Offset pos;
      double maxW;
      if (isSouth) {
        final (col, row) =
            VedicSquareChartGeometry.southIndianGridCellForSign(entry.key);
        pos = Offset(col * cell + cell / 2.0, (row + 1) * cell - 8.5);
        maxW = cell - 6.0;
      } else {
        final normRect = VedicSquareChartGeometry.northHousePlanetRect(
          entry.key,
          showNakshatras: showNakshatras,
        );
        pos = Offset(
          normRect.center.dx * side,
          math.min(side - 9.0, normRect.bottom * side - 5.0),
        );
        maxW = math.max(24.0, normRect.width * side);
      }
      _drawCenteredText(
        canvas,
        text: text,
        center: pos,
        maxWidth: maxW,
        style: TextStyle(
          color: AppTheme.secondary.withValues(alpha: 0.85),
          fontSize: (side * 0.023).clamp(6.8, 8.8),
          fontWeight: FontWeight.w700,
        ),
      );
    }
  }

  void _drawCenteredText(
    Canvas canvas, {
    required String text,
    required Offset center,
    required double maxWidth,
    required TextStyle style,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: math.max(maxWidth, 12.0));
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  static bool _sameBuckets(
    Map<int, List<PlacedVedicPlanet>> a,
    Map<int, List<PlacedVedicPlanet>> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final bList = b[entry.key];
      final aList = entry.value;
      if (bList == null || aList.length != bList.length) return false;
      for (var i = 0; i < aList.length; i++) {
        final x = aList[i];
        final y = bList[i];
        if (x.natalIndex != y.natalIndex ||
            x.isTransit != y.isTransit ||
            x.shortCode != y.shortCode ||
            x.westernGlyph != y.westernGlyph ||
            x.deg != y.deg ||
            x.isRetrograde != y.isRetrograde ||
            x.nakshatraIndex != y.nakshatraIndex) {
          return false;
        }
      }
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant VedicSquareChartPainter oldDelegate) {
    return themeToken != oldDelegate.themeToken ||
        isSouth != oldDelegate.isSouth ||
        vargaDivision != oldDelegate.vargaDivision ||
        showAsteroids != oldDelegate.showAsteroids ||
        asteroids != oldDelegate.asteroids ||
        planetLabelStyle != oldDelegate.planetLabelStyle ||
        showNakshatras != oldDelegate.showNakshatras ||
        ascSign != oldDelegate.ascSign ||
        hasHouses != oldDelegate.hasHouses ||
        isChandraFallback != oldDelegate.isChandraFallback ||
        chartTitle != oldDelegate.chartTitle ||
        ayanamsaLabel != oldDelegate.ayanamsaLabel ||
        nakshatraLabel != oldDelegate.nakshatraLabel ||
        activeDashaLabel != oldDelegate.activeDashaLabel ||
        transparentBackground != oldDelegate.transparentBackground ||
        paintPlanetTextOnly != oldDelegate.paintPlanetTextOnly ||
        selectedPlanetIndex != oldDelegate.selectedPlanetIndex ||
        activeMdShortCode != oldDelegate.activeMdShortCode ||
        activeAdShortCode != oldDelegate.activeAdShortCode ||
        chartOverlays != oldDelegate.chartOverlays ||
        !_sameBuckets(buckets, oldDelegate.buckets);
  }
}

class _CenterTextLine {
  final String text;
  final TextStyle style;
  const _CenterTextLine(this.text, this.style);
}
