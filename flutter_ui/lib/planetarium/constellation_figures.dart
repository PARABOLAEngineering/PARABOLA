import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// Low-poly 3D figures of the classical star-atlas constellations, drawn as
/// faint luminous glass over their stars.
///
/// Meshes live in assets/planetarium/constellation_figures.json: per figure,
/// `vertices` ([x, y, z], x/y spanning about -1..1 with y up, +z toward the
/// viewer), `faces` (vertex index triples) and `facing` ("left" or "right").
class ConstellationFigure {
  final String constellation;
  final Float64List xyz;
  final Int32List faces;
  final bool facesRight;

  ConstellationFigure._(this.constellation, this.xyz, this.faces, this.facesRight);

  static ConstellationFigure? fromJson(Map<String, dynamic> j) {
    final v = (j['vertices'] as List?) ?? const [];
    final f = (j['faces'] as List?) ?? const [];
    if (v.isEmpty || f.isEmpty) return null;
    final xyz = Float64List(v.length * 3);
    for (var i = 0; i < v.length; i++) {
      final p = v[i] as List;
      for (var k = 0; k < 3; k++) {
        xyz[i * 3 + k] = (p[k] as num).toDouble();
      }
    }
    final faces = Int32List(f.length * 3);
    for (var i = 0; i < f.length; i++) {
      final t = f[i] as List;
      for (var k = 0; k < 3; k++) {
        final idx = (t[k] as num).toInt();
        if (idx < 0 || idx >= v.length) return null;
        faces[i * 3 + k] = idx;
      }
    }
    return ConstellationFigure._(
      (j['constellation'] as String?) ?? '',
      xyz,
      faces,
      (j['facing'] as String?) == 'right',
    );
  }
}

/// Where each figure sits: IAU code, approximate centre (J2000) and half
/// extent, which way the atlas figure faces on the sky ("W" = toward the
/// west, i.e. screen-right when facing south), and its element hue.
class _Placement {
  final String code;
  final double raDeg, decDeg, halfDeg;
  final bool facesWest;
  final Color hue;
  const _Placement(this.code, this.raDeg, this.decDeg, this.halfDeg, this.facesWest, this.hue);
}

const _fire = Color(0xFFFFC58A);
const _earth = Color(0xFFB8F0C8);
const _air = Color(0xFFBFE4FF);
const _water = Color(0xFF9FB8FF);
const _myth = Color(0xFFE2CCFF);

const Map<String, _Placement> _placements = {
  'Aries': _Placement('Ari', 40, 20, 12, true, _fire),
  'Taurus': _Placement('Tau', 68, 16, 19, false, _earth),
  'Gemini': _Placement('Gem', 106, 23, 14, true, _air),
  'Cancer': _Placement('Cnc', 130, 20, 10, true, _water),
  'Leo': _Placement('Leo', 162, 14, 20, true, _fire),
  'Virgo': _Placement('Vir', 196, -2, 24, true, _earth),
  'Libra': _Placement('Lib', 228, -15, 12, true, _air),
  'Scorpius': _Placement('Sco', 252, -28, 18, true, _water),
  'Sagittarius': _Placement('Sgr', 285, -28, 18, true, _fire),
  'Capricornus': _Placement('Cap', 315, -18, 14, true, _earth),
  'Aquarius': _Placement('Aqr', 333, -10, 21, true, _air),
  'Pisces': _Placement('Psc', 12, 12, 24, true, _water),
  'Orion': _Placement('Ori', 84, 4, 15, true, _myth),
  'Ursa Major': _Placement('UMa', 168, 52, 27, true, _myth),
  'Cygnus': _Placement('Cyg', 309, 42, 17, true, _myth),
  'Pegasus': _Placement('Peg', 338, 19, 19, true, _myth),
  'Perseus': _Placement('Per', 50, 44, 14, true, _myth),
  'Aquila': _Placement('Aql', 296, 4, 13, true, _myth),
};

class ConstellationFigureLibrary {
  ConstellationFigureLibrary._();
  static final instance = ConstellationFigureLibrary._();

  final Map<String, ConstellationFigure> figures = {};
  Future<void>? _loading;

  bool get isLoaded => figures.isNotEmpty;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final raw = await rootBundle.loadString('assets/planetarium/constellation_figures.json');
      for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) {
        final f = ConstellationFigure.fromJson(j);
        if (f != null && _placements.containsKey(f.constellation)) {
          figures[f.constellation] = f;
        }
      }
    } catch (_) {
      // No figures: the planetarium falls back to its sign pictograms.
    }
  }
}

/// Projects a sky direction (RA/Dec, degrees) to the screen, or null when hidden.
typedef SkyProjector = Offset? Function(double raDeg, double decDeg);

/// Altitude of a sky direction, for fading figures near the horizon; null
/// when the scene has no observer.
typedef SkyAltitude = double? Function(double raDeg, double decDeg);

/// Paints every loaded figure. [screen] is the viewport; [reduceMotion]
/// is accepted for parity with animated layers (figures are static).
void paintConstellationFigures(
  Canvas canvas,
  Size screen, {
  required SkyProjector project,
  required SkyAltitude altitude,
  double opacity = 1.0,
}) {
  final lib = ConstellationFigureLibrary.instance;
  if (!lib.isLoaded || opacity <= 0) return;
  final minSide = screen.shortestSide;
  final centre = screen.center(Offset.zero);

  // Light from upper-left-front; a fixed 3/4 tilt reveals the facets.
  final light = _norm(-0.45, 0.6, 0.66);
  const yaw = 0.32, pitch = -0.14;
  final cy = math.cos(yaw), sy = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);

  for (final entry in lib.figures.entries) {
    final place = _placements[entry.key]!;
    final fig = entry.value;

    // Staging: fade near/below the horizon and toward the screen edge.
    final alt = altitude(place.raDeg, place.decDeg);
    final altFade = alt == null ? 1.0 : _smooth((alt + 4.0) / 18.0);
    if (altFade <= 0.01) continue;
    final anchor = project(place.raDeg, place.decDeg);
    if (anchor == null) continue;
    final edge = (anchor - centre).distance / (minSide * 0.75);
    final edgeFade = 1.0 - _smooth((edge - 0.55) / 0.6);
    if (edgeFade <= 0.01) continue;

    // Tangent plane at the anchor: east and north unit vectors.
    final c = _radec(place.raDeg, place.decDeg);
    final east = _norm(-c.$2, c.$1, 0);
    final north = _cross(c, east);
    final scale = math.tan(place.halfDeg * math.pi / 180.0);
    // Facing west means the head is screen-right; models say which way they face.
    final mirror = place.facesWest == fig.facesRight ? 1.0 : -1.0;

    final n = fig.xyz.length ~/ 3;
    final pts = List<Offset?>.filled(n, null);
    final rotated = Float64List(n * 3);
    for (var i = 0; i < n; i++) {
      final x0 = fig.xyz[i * 3] * mirror, y0 = fig.xyz[i * 3 + 1], z0 = fig.xyz[i * 3 + 2];
      final x1 = x0 * cy + z0 * sy, z1 = -x0 * sy + z0 * cy;
      final y2 = y0 * cp - z1 * sp, z2 = y0 * sp + z1 * cp;
      rotated[i * 3] = x1;
      rotated[i * 3 + 1] = y2;
      rotated[i * 3 + 2] = z2;
      // Screen-right is west (-east) for an observer facing the sky.
      final u = -x1 * scale, v = y2 * scale;
      final d = _norm(c.$1 + u * east.$1 + v * north.$1, c.$2 + u * east.$2 + v * north.$2,
          c.$3 + u * east.$3 + v * north.$3);
      final dec = math.asin(d.$3.clamp(-1.0, 1.0)) * 180.0 / math.pi;
      final ra = (math.atan2(d.$2, d.$1) * 180.0 / math.pi) % 360.0;
      pts[i] = project(ra, dec);
    }

    // Size staging: dissolve when tiny or when it fills the view.
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final p in pts) {
      if (p == null) continue;
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    if (!minX.isFinite) continue;
    final extent = math.max(maxX - minX, maxY - minY);
    final sizeFade = _smooth((extent - 36.0) / 60.0) * (1.0 - _smooth((extent / minSide - 1.1) / 0.8));
    final a = opacity * altFade * edgeFade * sizeFade;
    if (a <= 0.01) continue;

    // Halo behind the figure.
    final bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
    canvas.drawOval(
      bounds.inflate(extent * 0.12),
      Paint()
        ..shader = ui.Gradient.radial(bounds.center, extent * 0.62, [
          place.hue.withValues(alpha: 0.10 * a),
          place.hue.withValues(alpha: 0.0),
        ])
        ..blendMode = BlendMode.plus,
    );

    // Faces, back to front, flat-shaded; drawn additively so they glow.
    final order = List<int>.generate(fig.faces.length ~/ 3, (k) => k)
      ..sort((p, q) => _faceZ(rotated, fig.faces, p).compareTo(_faceZ(rotated, fig.faces, q)));
    final positions = <Offset>[];
    final colors = <Color>[];
    final edges = Path();
    for (final k in order) {
      final ia = fig.faces[k * 3], ib = fig.faces[k * 3 + 1], ic = fig.faces[k * 3 + 2];
      final pa = pts[ia], pb = pts[ib], pc = pts[ic];
      if (pa == null || pb == null || pc == null) continue;
      if ((pb - pa).distance > minSide || (pc - pa).distance > minSide) continue;
      final nrm = _faceNormal(rotated, ia, ib, ic);
      final lambert = (nrm.$1 * light.$1 + nrm.$2 * light.$2 + nrm.$3 * light.$3).abs();
      final shade = 0.35 + 0.65 * lambert;
      final col = Color.lerp(const Color(0xFF1A2244), place.hue, shade)!
          .withValues(alpha: (0.10 + 0.16 * lambert) * a);
      positions..add(pa)..add(pb)..add(pc);
      colors..add(col)..add(col)..add(col);
      edges
        ..moveTo(pa.dx, pa.dy)
        ..lineTo(pb.dx, pb.dy)
        ..lineTo(pc.dx, pc.dy)
        ..close();
    }
    if (positions.isEmpty) continue;
    canvas.drawVertices(
      ui.Vertices(ui.VertexMode.triangles, positions, colors: colors),
      // Modulating with opaque white yields the vertex colours on Skia and Impeller alike.
      BlendMode.modulate,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..blendMode = BlendMode.plus,
    );
    canvas.drawPath(
      edges,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = place.hue.withValues(alpha: 0.16 * a)
        ..blendMode = BlendMode.plus,
    );

    // A quiet, widely spaced caption under the figure.
    final tp = TextPainter(
      text: TextSpan(
        text: entry.key.toUpperCase(),
        style: TextStyle(
          color: place.hue.withValues(alpha: 0.55 * a),
          fontSize: 9.5,
          letterSpacing: 3.2,
          fontWeight: FontWeight.w300,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(bounds.center.dx - tp.width / 2, maxY + 6));
  }
}

double _smooth(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

(double, double, double) _radec(double raDeg, double decDeg) {
  final ra = raDeg * math.pi / 180.0, dec = decDeg * math.pi / 180.0;
  return (math.cos(dec) * math.cos(ra), math.cos(dec) * math.sin(ra), math.sin(dec));
}

(double, double, double) _norm(double x, double y, double z) {
  final l = math.sqrt(x * x + y * y + z * z);
  return l == 0 ? (0, 0, 1) : (x / l, y / l, z / l);
}

(double, double, double) _cross((double, double, double) a, (double, double, double) b) =>
    (a.$2 * b.$3 - a.$3 * b.$2, a.$3 * b.$1 - a.$1 * b.$3, a.$1 * b.$2 - a.$2 * b.$1);

double _faceZ(Float64List r, Int32List f, int k) =>
    r[f[k * 3] * 3 + 2] + r[f[k * 3 + 1] * 3 + 2] + r[f[k * 3 + 2] * 3 + 2];

(double, double, double) _faceNormal(Float64List r, int a, int b, int c) {
  final ux = r[b * 3] - r[a * 3], uy = r[b * 3 + 1] - r[a * 3 + 1], uz = r[b * 3 + 2] - r[a * 3 + 2];
  final vx = r[c * 3] - r[a * 3], vy = r[c * 3 + 1] - r[a * 3 + 1], vz = r[c * 3 + 2] - r[a * 3 + 2];
  return _norm(uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx);
}
