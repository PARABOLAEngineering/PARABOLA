import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'planetarium_scene.dart';
import 'sky_math.dart' show precessionDegPerYear;

typedef Vec3 = (double, double, double);

const double _d2r = math.pi / 180.0;
const double _obliquityJ2000 = 23.4392911 * _d2r;

/// The 8,404 real stars of the Yale Bright Star Catalogue, down to the faintest
/// the eye can see, as unit vectors in J2000 equatorial coordinates.
class StarField {
  StarField._(this.vectors, this.mags, this.bvs);

  /// Null until [load] has read the bundled catalogue.
  static final ValueNotifier<StarField?> instance = ValueNotifier(null);
  static Future<void>? _loading;

  final Float64List vectors;
  final Float64List mags;
  final Float64List bvs;

  int get length => mags.length;

  static Future<void> load() => _loading ??= () async {
        try {
          instance.value =
              parse(await rootBundle.load('assets/planetarium/stars.dat'));
        } catch (e) {
          debugPrint('Star catalogue not loaded: $e');
          _loading = null;
        }
      }();

  /// Records of four little-endian floats: RA and Dec in degrees, V, B−V.
  static StarField parse(ByteData data) {
    final n = data.lengthInBytes ~/ 16;
    double at(int star, int field) =>
        data.getFloat32(star * 16 + field * 4, Endian.little);
    // Brightest first, so a magnitude limit ends the loop.
    final order = List<int>.generate(n, (i) => i)
      ..sort((a, b) => at(a, 2).compareTo(at(b, 2)));
    final v = Float64List(n * 3), mag = Float64List(n), bv = Float64List(n);
    for (var i = 0; i < n; i++) {
      final ra = at(order[i], 0) * _d2r, dec = at(order[i], 1) * _d2r;
      v[i * 3] = math.cos(dec) * math.cos(ra);
      v[i * 3 + 1] = math.cos(dec) * math.sin(ra);
      v[i * 3 + 2] = math.sin(dec);
      mag[i] = at(order[i], 2);
      bv[i] = at(order[i], 3);
    }
    return StarField._(v, mag, bv);
  }

  /// Draws every star down to [magLimit]. [frame] turns a catalogue vector into
  /// the view's axes and [project] puts that on the screen, or returns null.
  void paint(
    Canvas canvas, {
    required double magLimit,
    required Vec3 Function(double x, double y, double z) frame,
    required Offset? Function(double x, double y, double z) project,
    double opacity = 1.0,
  }) {
    // The frame is a rotation, so its three axes are all that is needed.
    final (ax, ay, az) = frame(1, 0, 0);
    final (bx, by, bz) = frame(0, 1, 0);
    final (cx, cy, cz) = frame(0, 0, 1);
    final batches = <(int, int), List<double>>{};
    for (var i = 0; i < length && mags[i] <= magLimit; i++) {
      final x = vectors[i * 3], y = vectors[i * 3 + 1], z = vectors[i * 3 + 2];
      final p = project(
          x * ax + y * bx + z * cx, x * ay + y * by + z * cy, x * az + y * bz + z * cz);
      if (p == null) continue;
      final tint = bvs[i] < 0.3 ? 0 : (bvs[i] < 1.0 ? 1 : 2);
      (batches[((mags[i] * 2).round(), tint)] ??= [])
        ..add(p.dx)
        ..add(p.dy);
    }
    const tints = [Color(0xFFCFE0FF), Color(0xFFFFF8EC), Color(0xFFFFDDB5)];
    batches.forEach((key, points) {
      final mag = key.$1 / 2;
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.fromList(points),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2 * (2.4 - 0.34 * mag).clamp(0.5, 2.2)
          ..color = tints[key.$2]
              .withValues(alpha: (1.15 - 0.14 * mag).clamp(0.28, 0.95) * opacity),
      );
    });
  }
}

/// J2000 equatorial to the ecliptic of [jdUt].
// shortcut: precession as a steady turn of the ecliptic longitude, good to about a
// tenth of a degree per millennium; use the core's full model if that ever shows.
Vec3 j2000ToEclipticOfDate(double x, double y, double z, double jdUt) {
  final c = math.cos(_obliquityJ2000), s = math.sin(_obliquityJ2000);
  final ye = y * c + z * s, ze = z * c - y * s;
  final p = precessionDegPerYear * (jdUt - 2451545.0) / 365.25 * _d2r;
  return (
    x * math.cos(p) - ye * math.sin(p),
    x * math.sin(p) + ye * math.cos(p),
    ze,
  );
}

/// J2000 equatorial to the east, north and up axes of [scene]; without an
/// observer, to the same axes the dome projection uses for RA and Dec.
Vec3 j2000ToSky(double x, double y, double z, PlanetariumScene scene) {
  final (xe, ye, ze) = j2000ToEclipticOfDate(x, y, z, scene.jdUt);
  final e = scene.trueObliquityDeg * _d2r;
  final yq = ye * math.cos(e) - ze * math.sin(e);
  final zq = ye * math.sin(e) + ze * math.cos(e);
  if (!scene.hasObserver) return (-yq, xe, zq);
  final t = scene.lstDeg * _d2r, f = scene.lat * _d2r;
  final meridian = xe * math.cos(t) + yq * math.sin(t);
  return (
    yq * math.cos(t) - xe * math.sin(t),
    zq * math.cos(f) - meridian * math.sin(f),
    zq * math.sin(f) + meridian * math.cos(f),
  );
}

/// Lifts an east, north, up vector by the air's refraction, as the engine does
/// for its own stars and planets (1013.25 hPa, 15 °C; Saemundsson 1986).
Vec3 liftByAir(double x, double y, double z) {
  final alt = math.asin(z.clamp(-1.0, 1.0)) * 180.0 / math.pi;
  if (alt <= -2.0 || alt > 89.0) return (x, y, z); // none to speak of overhead
  final lift = 1.02 / 60.0 /
      math.tan((alt + 10.3 / (alt + 5.11)) * _d2r) *
      (1013.25 / 1010.0) *
      (283.0 / 288.15);
  if (alt + lift <= 0) return (x, y, z);
  final raised = (alt + lift) * _d2r;
  final k = math.cos(raised) / math.sqrt(x * x + y * y);
  return (x * k, y * k, math.sin(raised));
}
