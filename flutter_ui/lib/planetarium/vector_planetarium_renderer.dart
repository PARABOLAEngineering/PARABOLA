import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../ffi_bridge.dart';
import '../screens/chart_wheel_painter.dart';
import '../theme.dart';
import 'planetarium_renderer.dart';
import 'constellation_figures.dart';
import 'planetarium_scene.dart';
import 'sky_math.dart' as sky;
import '../chart/glyph_assets.dart';
import '../chart/glyph_emoji_pack.dart';

final List<({double raDeg, double decDeg, double mag, bool warm})>
    _kDeepSkyFieldStars = List.generate(220, (i) {
  int h = (i * 0x9E3779B9 ^ 0x517CC1B7) & 0x7FFFFFFF;
  double next() {
    h = (h * 1103515245 + 12345) & 0x7FFFFFFF;
    return h / 0x7FFFFFFF;
  }

  final ra = next() * 360.0;
  final dec = math.asin(next() * 2.0 - 1.0) * 180.0 / math.pi;
  final mag = 3.7 + next() * 2.4;
  final warm = next() > 0.65;
  return (raDeg: ra, decDeg: dec, mag: mag, warm: warm);
});

/// Samples the Galactic Plane in J2000 equatorial coordinates (`RA_NGP = 192.86°`,
/// `Dec_NGP = 27.13°`, Galactic Center at `RA = 266.4°`, `Dec = -29.0°`).
final List<({double raDeg, double decDeg, bool isCore})> _kMilkyWayPlane =
    List.generate(72, (k) {
  const ngpRa = 192.85948 * math.pi / 180.0;
  const ngpDec = 27.12825 * math.pi / 180.0;
  const ascNode = ngpRa + math.pi / 2.0; // ~282.86°
  const inc = math.pi / 2.0 - ngpDec; // ~62.87°
  final u = k * 5.0 * math.pi / 180.0;
  final x = math.cos(u);
  final y = math.sin(u) * math.cos(inc);
  final z = math.sin(u) * math.sin(inc);
  final ra = (ascNode + math.atan2(y, x)) * 180.0 / math.pi;
  final dec = math.asin(z.clamp(-1.0, 1.0)) * 180.0 / math.pi;
  final raNorm = (ra % 360.0 + 360.0) % 360.0;
  final dCore = ((raNorm - 266.4).abs() + (dec + 29.0).abs());
  return (raDeg: raNorm, decDeg: dec, isCore: dCore < 55.0);
});

const List<String> _kZodiacSymbols = [
  '♈',
  '♉',
  '♊',
  '♋',
  '♌',
  '♍',
  '♎',
  '♏',
  '♐',
  '♑',
  '♒',
  '♓',
];

const Map<String, Color> _kPlanetColors = {
  'Sun': Color(0xFFFFD54F),
  'Moon': Color(0xFFE0E6F8),
  'Earth': Color(0xFF29B6F6),
  'Mercury': Color(0xFFB0BEC5),
  'Venus': Color(0xFFF8BBD0),
  'Mars': Color(0xFFFF6E6E),
  'Jupiter': Color(0xFFFFB74D),
  'Saturn': Color(0xFFFFE082),
  'Uranus': Color(0xFF4DD0E1),
  'Neptune': Color(0xFF5C6BC0),
  'Pluto': Color(0xFFBA68C8),
  'Chiron': Color(0xFF80CBC4),
};

Color _planetColor(String name) => _kPlanetColors[name] ?? AppTheme.secondary;

Color _starColorFromBv(double bv) {
  if (bv < -0.05) return const Color(0xFFB5D6FF);
  if (bv < 0.25) return const Color(0xFFE8F1FF);
  if (bv < 0.55) return const Color(0xFFFFF8E8);
  if (bv < 0.95) return const Color(0xFFFFE0A6);
  if (bv < 1.35) return const Color(0xFFFFBA73);
  return const Color(0xFFFF8F5A);
}

class SkyPoint2D {
  final Offset offset;
  final double camZ;
  final double altitudeDeg;

  const SkyPoint2D(this.offset, this.camZ, this.altitudeDeg);
}

/// Conformal stereographic inside-out celestial sky projection.
///
/// Uses a chiral horizontal basis `right = normalize(cross(f, zenith))`
/// (`f × zenith`) so facing South (`azimuth = 180°`) places East (`90°`) on the
/// LEFT and West (`270°`) on the RIGHT, matching how an observer sees the real sky.
class CelestialDomeProjection {
  final Size size;
  final Offset center;
  final double baseScale;
  final double _fx, _fy, _fz;
  final double _rx, _ry, _rz;
  final double _ux, _uy, _uz;

  factory CelestialDomeProjection({
    required Size size,
    required double azimuthDeg,
    required double altitudeDeg,
    required double fovScale,
  }) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseScale = math.min(size.width, size.height) * 0.42 * fovScale;

    final azRad = azimuthDeg * math.pi / 180.0;
    final altRad = altitudeDeg.clamp(-89.0, 89.0) * math.pi / 180.0;
    final cAlt = math.cos(altRad);

    final fx = cAlt * math.sin(azRad);
    final fy = cAlt * math.cos(azRad);
    final fz = math.sin(altRad);

    // right = normalize(f x u0) where u0 = (0, 0, 1) -> (fy, -fx, 0)
    var rx = fy;
    var ry = -fx;
    var rz = 0.0;
    final rNorm = math.sqrt(rx * rx + ry * ry);
    if (rNorm > 1e-8) {
      rx /= rNorm;
      ry /= rNorm;
    } else {
      rx = 1.0;
      ry = 0.0;
    }

    // up = right x f
    final ux = ry * fz - rz * fy;
    final uy = rz * fx - rx * fz;
    final uz = rx * fy - ry * fx;

    return CelestialDomeProjection._(
      size: size,
      center: center,
      baseScale: baseScale,
      fx: fx,
      fy: fy,
      fz: fz,
      rx: rx,
      ry: ry,
      rz: rz,
      ux: ux,
      uy: uy,
      uz: uz,
    );
  }

  const CelestialDomeProjection._({
    required this.size,
    required this.center,
    required this.baseScale,
    required double fx,
    required double fy,
    required double fz,
    required double rx,
    required double ry,
    required double rz,
    required double ux,
    required double uy,
    required double uz,
  })  : _fx = fx,
        _fy = fy,
        _fz = fz,
        _rx = rx,
        _ry = ry,
        _rz = rz,
        _ux = ux,
        _uy = uy,
        _uz = uz;

  SkyPoint2D? projectAzAlt(double azimuthDeg, double altitudeDeg) {
    final az = azimuthDeg * math.pi / 180.0;
    final alt = altitudeDeg * math.pi / 180.0;
    final cAlt = math.cos(alt);
    final px = cAlt * math.sin(az);
    final py = cAlt * math.cos(az);
    final pz = math.sin(alt);

    final camZ = px * _fx + py * _fy + pz * _fz;
    if (camZ <= -0.82) return null;

    final k = 2.0 / (1.0 + camZ);
    final projR = px * _rx + py * _ry + pz * _rz;
    final projU = px * _ux + py * _uy + pz * _uz;

    return SkyPoint2D(
      Offset(
        center.dx + baseScale * k * projR,
        center.dy - baseScale * k * projU,
      ),
      camZ,
      altitudeDeg,
    );
  }

  SkyPoint2D? projectSky({
    required PlanetariumScene scene,
    required double azimuthDeg,
    required double altitudeDeg,
    required double raDeg,
    required double decDeg,
  }) {
    if (scene.hasObserver) {
      return projectAzAlt(azimuthDeg, altitudeDeg);
    }
    return projectAzAlt((-raDeg) % 360.0, decDeg);
  }

  /// Exact inverse stereographic projection from viewport pixel to horizon (az, alt).
  ({double azDeg, double altDeg}) screenToAzAlt(Offset screenPt) {
    final rx = (screenPt.dx - center.dx) / baseScale;
    final ry = -(screenPt.dy - center.dy) / baseScale;
    final r2 = rx * rx + ry * ry;
    final camZ = (4.0 - r2) / (4.0 + r2);
    final k = 2.0 / (1.0 + camZ).clamp(1e-4, 2.0);
    final projR = rx / k;
    final projU = ry / k;
    final px = camZ * _fx + projR * _rx + projU * _ux;
    final py = camZ * _fy + projR * _ry + projU * _uy;
    final pz = (camZ * _fz + projR * _rz + projU * _uz).clamp(-1.0, 1.0);
    final altDeg = math.asin(pz) * 180.0 / math.pi;
    var azDeg = math.atan2(px, py) * 180.0 / math.pi;
    azDeg = (azDeg % 360.0 + 360.0) % 360.0;
    return (azDeg: azDeg, altDeg: altDeg);
  }
}

class OrreryPoint2D {
  final Offset offset;
  final double depth;

  const OrreryPoint2D(this.offset, this.depth);
}

/// 3D perspective/orthographic heliocentric projection for the Solar System Orrery.
class Orrery3DProjection {
  final Offset center;
  final double radiusPx;
  final double yawRad;
  final double pitchRad;
  final bool logDistanceScale;

  Orrery3DProjection({
    required Size size,
    required double yawDeg,
    required double pitchDeg,
    required double zoom,
    required this.logDistanceScale,
  })  : center = Offset(size.width / 2, size.height / 2),
        radiusPx = math.min(size.width, size.height) * 0.42 * zoom,
        yawRad = yawDeg * math.pi / 180.0,
        pitchRad = pitchDeg * math.pi / 180.0;

  double mapRadius(double rAu) {
    if (rAu <= 1e-6) return 0.0;
    if (logDistanceScale) {
      return math.log(1.0 + rAu * 2.8) / math.log(1.0 + 35.0 * 2.8);
    }
    return (rAu / 12.0).clamp(0.0, 5.0);
  }

  List<double> mapAuToNormalized3D(double xAu, double yAu, double zAu) {
    final r = math.sqrt(xAu * xAu + yAu * yAu + zAu * zAu);
    if (r <= 1e-6) return const [0.0, 0.0, 0.0];
    final mr = mapRadius(r);
    return [xAu / r * mr, yAu / r * mr, zAu / r * mr];
  }

  OrreryPoint2D projectNormalized(double nx, double ny, double nz) {
    final cy = math.cos(yawRad);
    final sy = math.sin(yawRad);
    final cp = math.cos(pitchRad);
    final sp = math.sin(pitchRad);

    final x1 = nx * cy - ny * sy;
    final y1 = nx * sy + ny * cy;
    final z1 = nz;

    final y2 = y1 * cp - z1 * sp;
    final z2 = y1 * sp + z1 * cp;

    return OrreryPoint2D(
      Offset(center.dx + radiusPx * x1, center.dy - radiusPx * z2),
      y2,
    );
  }

  OrreryPoint2D projectAu(double xAu, double yAu, double zAu) {
    final v = mapAuToNormalized3D(xAu, yAu, zAu);
    return projectNormalized(v[0], v[1], v[2]);
  }
}

class VectorCanvasPlanetariumRenderer implements PlanetariumRenderStrategy {
  @override
  String get id => 'vector_canvas';

  @override
  String get displayName => 'Vector Sky Canvas';

  @override
  String get description =>
      'Conformal stereographic sky dome & 3D heliocentric vector orrery';

  @override
  Widget buildViewport({
    required PlanetariumScene scene,
    required PlanetariumMode mode,
    required PlanetariumCameraState camera,
    required PlanetariumDisplayOptions options,
    required String? selectedTargetId,
    required String? hoveredTargetId,
    void Function(PlanetariumHit? hit, Offset localPos)? onHover,
    void Function(PlanetariumHit? hit)? onTap,
  }) {
    return CustomPaint(
      size: Size.infinite,
      painter: _PlanetariumVectorPainter(
        scene: scene,
        mode: mode,
        camera: camera,
        options: options,
        selectedTargetId: selectedTargetId,
        hoveredTargetId: hoveredTargetId,
      ),
    );
  }

  @override
  PlanetariumHit? hitTest({
    required Size size,
    required Offset localPosition,
    required PlanetariumScene scene,
    required PlanetariumMode mode,
    required PlanetariumCameraState camera,
    required PlanetariumDisplayOptions options,
  }) {
    if (size.isEmpty) return null;
    const thresholdSq = 20.0 * 20.0;
    PlanetariumHit? best;
    double bestDistSq = thresholdSq;

    if (mode == PlanetariumMode.nightSky) {
      final proj = CelestialDomeProjection(
        size: size,
        azimuthDeg: camera.azimuthDeg,
        altitudeDeg: camera.altitudeDeg,
        fovScale: camera.fovScale,
      );
      final groundOccludes =
          scene.hasObserver && options.showHorizon && !options.translucentGround;

      for (final b in scene.bodies) {
        if (b.id == 14) continue; // Earth not plotted in geocentric sky dome
        final hzAlt = scene.hasObserver ? scene.horizonAltAtAzimuth(b.azimuthDeg) : -90.0;
        if (groundOccludes && b.altitudeDeg < hzAlt - 0.15) continue;
        final sp = proj.projectSky(
          scene: scene,
          azimuthDeg: b.azimuthDeg,
          altitudeDeg: b.altitudeDeg,
          raDeg: b.raDeg,
          decDeg: b.decDeg,
        );
        if (sp == null) continue;
        final dSq = (sp.offset - localPosition).distanceSquared;
        if (dSq < bestDistSq) {
          bestDistSq = dSq;
          best = _hitForBody(b, sp.offset, scene.hasObserver, hzAlt);
        }
      }

      for (final s in scene.stars) {
        final hzAlt = scene.hasObserver ? scene.horizonAltAtAzimuth(s.azimuthDeg) : -90.0;
        if (groundOccludes && s.altitudeDeg < hzAlt - 0.15) continue;
        final sp = proj.projectSky(
          scene: scene,
          azimuthDeg: s.azimuthDeg,
          altitudeDeg: s.altitudeDeg,
          raDeg: s.raDeg,
          decDeg: s.decDeg,
        );
        if (sp == null) continue;
        final dSq = (sp.offset - localPosition).distanceSquared;
        if (dSq < bestDistSq) {
          bestDistSq = dSq;
          best = _hitForStar(s, sp.offset, scene.hasObserver, hzAlt);
        }
      }
      return best;
    } else {
      final proj = Orrery3DProjection(
        size: size,
        yawDeg: camera.orreryYawDeg,
        pitchDeg: camera.orreryPitchDeg,
        zoom: camera.orreryZoom,
        logDistanceScale: camera.logDistanceScale,
      );
      for (final b in scene.bodies) {
        if (b.name == 'Moon' || b.name.contains('Node') || b.name == 'Lilith') {
          continue;
        }
        final pt = proj.projectAu(b.helioXAu, b.helioYAu, b.helioZAu);
        final dSq = (pt.offset - localPosition).distanceSquared;
        if (dSq < bestDistSq) {
          bestDistSq = dSq;
          best = _hitForBody(b, pt.offset, scene.hasObserver, 0.0);
        }
      }
      return best;
    }
  }

  String _compassDir(double azDeg) {
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final idx = ((((azDeg % 360.0) + 360.0) % 360.0 + 22.5) / 45.0).floor() % 8;
    return dirs[idx];
  }

  PlanetariumHit _hitForBody(
      PlanetariumBodyData b, Offset pos, bool hasObserver, double horizonAlt) {
    final slugName = b.name.toLowerCase().replaceAll(' ', '-');
    final belowHz = hasObserver && b.altitudeDeg < horizonAlt;
    final dir = _compassDir(b.azimuthDeg);
    return PlanetariumHit(
      kind: 'body',
      id: 'body_${b.id}',
      name: b.name,
      subtitle:
          '${formatPlanetEcliptic(b)}${b.isRetrograde ? ' ℞' : ''} • mag ${b.visualMag.toStringAsFixed(1)}',
      detailLines: [
        'Ecliptic: ${formatPlanetEcliptic(b)} (${b.eclLon.toStringAsFixed(2)}°)',
        'RA / Dec: ${formatRaHms(b.raDeg)} • ${formatDecDms(b.decDeg)}',
        if (hasObserver)
          belowHz
              ? 'Horizon: Az ${b.azimuthDeg.toStringAsFixed(1)}° ($dir) • Alt ${b.altitudeDeg.toStringAsFixed(1)}° (${(-b.altitudeDeg).toStringAsFixed(1)}° below $dir horizon • underfoot)'
              : 'Horizon: Az ${b.azimuthDeg.toStringAsFixed(1)}° ($dir) • Alt ${b.altitudeDeg.toStringAsFixed(1)}° (above horizon)',
        'Phase: ${(b.phaseFraction * 100).round()}% • Dist: ${b.distAu.toStringAsFixed(3)} AU',
        'Speed: ${b.speedLon >= 0 ? "+" : ""}${b.speedLon.toStringAsFixed(4)}°/d',
      ],
      screenPos: pos,
      kbSlug: 'kb://planetarium/bodies/$slugName',
    );
  }

  PlanetariumHit _hitForStar(
      PlanetariumStarData s, Offset pos, bool hasObserver, double horizonAlt) {
    final belowHz = hasObserver && s.altitudeDeg < horizonAlt;
    final dir = _compassDir(s.azimuthDeg);
    return PlanetariumHit(
      kind: 'star',
      id: 'star_${s.id}',
      name: '${s.name} (${s.constellation})',
      subtitle: 'Magnitude ${s.mag.toStringAsFixed(2)} • B-V ${s.bv.toStringAsFixed(2)}',
      detailLines: [
        'Constellation: ${s.constellation}',
        'RA / Dec: ${formatRaHms(s.raDeg)} • ${formatDecDms(s.decDeg)}',
        if (hasObserver)
          belowHz
              ? 'Horizon: Az ${s.azimuthDeg.toStringAsFixed(1)}° ($dir) • Alt ${s.altitudeDeg.toStringAsFixed(1)}° (below horizon • underfoot)'
              : 'Horizon: Az ${s.azimuthDeg.toStringAsFixed(1)}° ($dir) • Alt ${s.altitudeDeg.toStringAsFixed(1)}°',
        'Visual Mag: ${s.mag.toStringAsFixed(2)} • B-V Color: ${s.bv.toStringAsFixed(2)}',
      ],
      screenPos: pos,
      kbSlug: 'kb://planetarium/stars/${s.id}',
    );
  }
}

class _PlanetariumVectorPainter extends CustomPainter {
  final PlanetariumScene scene;
  final PlanetariumMode mode;
  final PlanetariumCameraState camera;
  final PlanetariumDisplayOptions options;
  final String? selectedTargetId;
  final String? hoveredTargetId;
  final int themeToken;

  _PlanetariumVectorPainter({
    required this.scene,
    required this.mode,
    required this.camera,
    required this.options,
    this.selectedTargetId,
    this.hoveredTargetId,
  }) : themeToken = Object.hash(
          AppTheme.palette.id,
          AppTheme.isDark,
          AppTheme.surface,
          AppTheme.primary,
        ),
        super(repaint: GlyphAssetCache.instance.revision);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    if (mode == PlanetariumMode.nightSky) {
      _paintNightSky(canvas, size);
    } else {
      _paintSolarSystem(canvas, size);
    }
  }

  void _paintNightSky(Canvas canvas, Size size) {
    final proj = CelestialDomeProjection(
      size: size,
      azimuthDeg: camera.azimuthDeg,
      altitudeDeg: camera.altitudeDeg,
      fovScale: camera.fovScale,
    );

    // 1. Peaceful multi-stop cosmos & atmospheric twilight gradient
    final sunAlt = options.darkSky ? -25.0 : scene.sunAltitudeDeg;
    final isNight = !scene.hasObserver || sunAlt < -6.0 || options.darkSky;
    final List<Color> skyColors;
    if (!scene.hasObserver || sunAlt < -12.0 || options.darkSky) {
      skyColors = const [
        Color(0xFF02040B),
        Color(0xFF060C1D),
        Color(0xFF0C1833),
        Color(0xFF162849),
      ];
    } else if (sunAlt < 0.0) {
      final t = ((sunAlt + 12.0) / 12.0).clamp(0.0, 1.0);
      skyColors = [
        Color.lerp(const Color(0xFF02040B), const Color(0xFF0E1B3E), t)!,
        Color.lerp(const Color(0xFF060C1D), const Color(0xFF1A2D5A), t)!,
        Color.lerp(const Color(0xFF0C1833), const Color(0xFF2E3868), t)!,
        Color.lerp(const Color(0xFF162849), const Color(0xFF534873), t)!,
      ];
    } else {
      final t = (sunAlt / 35.0).clamp(0.0, 1.0);
      skyColors = [
        Color.lerp(const Color(0xFF132E62), const Color(0xFF1D4F98), t)!,
        Color.lerp(const Color(0xFF21467F), const Color(0xFF2E69B5), t)!,
        Color.lerp(const Color(0xFF355E93), const Color(0xFF4C86C4), t)!,
        Color.lerp(const Color(0xFF4F78A8), const Color(0xFF79AED9), t)!,
      ];
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.42, 0.78, 1.0],
          colors: skyColors,
        ).createShader(Offset.zero & size),
    );

    // 1b. Luminous Milky Way Galactic Band & tranquil deep-sky stardust
    if (isNight) {
      _paintMilkyWayAndStardust(canvas, size, proj);
    }

    // 2. Celestial Equator (if enabled)
    if (options.showEquator) {
      _drawGreatCircleRaDec(
        canvas,
        proj,
        Paint()
          ..color = const Color(0xFF4DD0E1).withValues(alpha: 0.24)
          ..strokeWidth = 1.0,
        (deg) => (ra: deg, dec: 0.0),
      );
    }

    // 3. Realistic Observer-Tilted +-8 deg Zodiacal Belt + Ecliptic Centerline
    if (options.showEcliptic && scene.eclipticPoints.isNotEmpty) {
      _paintZodiacalBelt(canvas, size, proj);
    }

    // 4. Horizon-dependent house arcs
    if (options.showHouses && scene.hasObserver && scene.cusps.length >= 13) {
      final ob = scene.trueObliquityDeg * math.pi / 180.0;
      for (int h = 1; h <= 12; h++) {
        final lonRad = scene.cusps[h] * math.pi / 180.0;
        final ra = math.atan2(
              math.sin(lonRad) * math.cos(ob),
              math.cos(lonRad),
            ) *
            180.0 /
            math.pi;
        final dec = math.asin(math.sin(lonRad) * math.sin(ob)) * 180.0 / math.pi;
        final hz = _eqToHorizon(ra, dec, scene.lstDeg, scene.lat);
        final sp = proj.projectAzAlt(hz.az, hz.alt);
        if (sp != null) {
          canvas.drawCircle(
            sp.offset,
            2.4,
            Paint()..color = AppTheme.primary.withValues(alpha: 0.42),
          );
          _paintLabel(
            canvas,
            'H$h',
            sp.offset + const Offset(8, -8),
            color: AppTheme.primary.withValues(alpha: 0.75),
            fontSize: 9,
          );
        }
      }
    }

    // 4a. Star-atlas figures as faint glass, behind the stars and lines
    if (options.showConstellationFigures && isNight) {
      paintConstellationFigures(
        canvas,
        size,
        project: (ra, dec) => _projectRaDec(proj, ra, dec)?.offset,
        altitude: (ra, dec) => scene.hasObserver
            ? _eqToHorizon(ra, dec, scene.lstDeg, scene.lat).alt
            : null,
      );
    }

    // 4b. Translucent sidereal sign figures and nakshatra symbols, behind the stars
    if (options.showSignPictograms || options.showNakshatraPictograms) {
      _paintPictograms(canvas, proj);
    }

    // 5. Star projection map + Constellation stick figures
    final starMap = <String, ({PlanetariumStarData star, SkyPoint2D pt})>{};
    for (final s in scene.stars) {
      final sp = proj.projectSky(
        scene: scene,
        azimuthDeg: s.azimuthDeg,
        altitudeDeg: s.altitudeDeg,
        raDeg: s.raDeg,
        decDeg: s.decDeg,
      );
      if (sp != null) {
        starMap[s.id] = (star: s, pt: sp);
      }
    }

    if (options.showConstellations) {
      final conPaint = Paint()
        ..color = const Color(0xFF8AB4FF).withValues(alpha: isNight ? 0.30 : 0.22)
        ..strokeWidth = 1.0;
      for (final seg in scene.constellations) {
        final a = starMap[seg.aId];
        final b = starMap[seg.bId];
        if (a == null || b == null) continue;
        if ((a.pt.offset - b.pt.offset).distance < size.longestSide) {
          canvas.drawLine(a.pt.offset, b.pt.offset, conPaint);
        }
      }
    }

    // 6. Named Stars (with delicate diffraction glow for brightest jewels)
    for (final entry in starMap.entries) {
      final s = entry.value.star;
      final sp = entry.value.pt;
      final color = _starColorFromBv(s.bv);
      final hzAlt = scene.hasObserver ? scene.horizonAltAtAzimuth(s.azimuthDeg) : -90.0;
      final belowHz = scene.hasObserver && sp.altitudeDeg < hzAlt;
      if (belowHz && scene.hasObserver && options.showHorizon && !options.translucentGround) {
        continue;
      }
      final alpha = belowHz ? 0.35 : 0.96;
      final r = (3.4 - s.mag * 0.52).clamp(1.2, 4.4);
      final isSel =
          selectedTargetId == 'star_${s.id}' || hoveredTargetId == 'star_${s.id}';

      if (s.mag < 1.35) {
        canvas.drawCircle(
          sp.offset,
          r * 3.0,
          Paint()..color = color.withValues(alpha: belowHz ? 0.08 : 0.20),
        );
        if (!belowHz && s.mag < 0.9) {
          final spike = r * 2.7;
          final spPaint = Paint()
            ..color = color.withValues(alpha: 0.32)
            ..strokeWidth = 0.8;
          canvas.drawLine(
            sp.offset - Offset(spike, 0),
            sp.offset + Offset(spike, 0),
            spPaint,
          );
          canvas.drawLine(
            sp.offset - Offset(0, spike),
            sp.offset + Offset(0, spike),
            spPaint,
          );
        }
      }
      if (isSel) {
        canvas.drawCircle(
          sp.offset,
          r + 6,
          Paint()
            ..color = AppTheme.secondary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
      canvas.drawCircle(sp.offset, r, Paint()..color = color.withValues(alpha: alpha));

      if (options.showStarLabels && (s.mag <= 1.85 || isSel)) {
        _paintLabel(
          canvas,
          s.name,
          sp.offset + Offset(r + 6, -4),
          color: color.withValues(alpha: belowHz ? 0.55 : 0.88),
          fontSize: 10,
        );
      }
    }

    // 7. Planets with atmospheric glow, rings (Saturn), phases & underfoot indicator
    for (final b in scene.bodies) {
      if (b.id == 14) continue;
      final hzAlt = scene.hasObserver ? scene.horizonAltAtAzimuth(b.azimuthDeg) : -90.0;
      final belowHz = scene.hasObserver && b.altitudeDeg < hzAlt;
      if (belowHz && scene.hasObserver && options.showHorizon && !options.translucentGround) {
        continue;
      }
      final sp = proj.projectSky(
        scene: scene,
        azimuthDeg: b.azimuthDeg,
        altitudeDeg: b.altitudeDeg,
        raDeg: b.raDeg,
        decDeg: b.decDeg,
      );
      if (sp == null) continue;
      final col = _planetColor(b.name);
      final isSel =
          selectedTargetId == 'body_${b.id}' || hoveredTargetId == 'body_${b.id}';
      final discR = b.name == 'Sun'
          ? 10.0
          : (b.name == 'Moon' ? 9.0 : (7.5 - b.visualMag * 0.35).clamp(4.5, 8.5));

      if (isSel) {
        canvas.drawCircle(
          sp.offset,
          discR + 7,
          Paint()
            ..color = AppTheme.secondary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }

      // Soft celestial aura
      canvas.drawCircle(
        sp.offset,
        discR * 2.2,
        Paint()..color = col.withValues(alpha: belowHz ? 0.10 : 0.22),
      );

      if (b.name == 'Saturn') {
        canvas.save();
        canvas.translate(sp.offset.dx, sp.offset.dy);
        canvas.rotate(-0.32);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: discR * 3.1,
            height: discR * 0.95,
          ),
          Paint()
            ..color = col.withValues(alpha: belowHz ? 0.45 : 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
        canvas.restore();
      }

      if (b.name == 'Moon' || (b.name == 'Venus' && b.phaseFraction < 0.92)) {
        _drawPhasedDisc(
          canvas,
          sp.offset,
          discR,
          col.withValues(alpha: belowHz ? 0.55 : 0.96),
          b.phaseFraction,
        );
      } else {
        canvas.drawCircle(
          sp.offset,
          discR,
          Paint()..color = col.withValues(alpha: belowHz ? 0.55 : 0.97),
        );
      }

      final underfootTag = belowHz ? ' ↓' : '';
      _paintLabel(
        canvas,
        '${planetGlyphFor(b.name)} ${b.name}${b.isRetrograde ? ' ℞' : ''}$underfootTag',
        sp.offset + Offset(discR + 8, -7),
        color: col.withValues(alpha: belowHz ? 0.72 : 0.97),
        fontSize: 11,
        fontFamily: 'AstroSymbols',
        bold: true,
      );
    }

    // 7b. Chart points on the ecliptic; the ground mask below still occludes them
    if (options.showChartOverlay && scene.chartOverlay != null) {
      _paintChartOverlay(canvas, proj, scene.chartOverlay!);
    }
    if (options.showLots) _paintLots(canvas, proj);
    if (options.showAngles) _paintAngles(canvas, proj);

    // 8. Observer Earth Mask, Subterranean Guides & Peaceful Dark-Sky Scenery Silhouette
    if (options.showHorizon && scene.hasObserver) {
      _paintHorizonGroundAndScenery(
        canvas,
        size,
        proj,
        isNight: isNight,
        translucent: options.translucentGround,
      );
    }
  }

  void _paintMilkyWayAndStardust(
      Canvas canvas, Size size, CelestialDomeProjection proj) {
    // Soft translucent galactic dust ribbon
    for (int i = 0; i < _kMilkyWayPlane.length; i++) {
      final mw = _kMilkyWayPlane[i];
      final SkyPoint2D? sp;
      if (scene.hasObserver) {
        final hz = _eqToHorizon(mw.raDeg, mw.decDeg, scene.lstDeg, scene.lat);
        if (hz.alt < -2.0 && !options.translucentGround) continue;
        sp = proj.projectAzAlt(hz.az, hz.alt);
      } else {
        sp = proj.projectAzAlt((-mw.raDeg) % 360.0, mw.decDeg);
      }
      if (sp == null) continue;
      final cloudRadius = (mw.isCore ? 56.0 : 38.0) * camera.fovScale.clamp(0.7, 1.5);
      final cloudColor = mw.isCore
          ? const Color(0xFFFFD8A6).withValues(alpha: 0.036)
          : const Color(0xFF9AC0FF).withValues(alpha: 0.030);
      canvas.drawCircle(sp.offset, cloudRadius, Paint()..color = cloudColor);
    }

    // Delicate faint stardust background
    for (final st in _kDeepSkyFieldStars) {
      final SkyPoint2D? sp;
      if (scene.hasObserver) {
        final hz = _eqToHorizon(st.raDeg, st.decDeg, scene.lstDeg, scene.lat);
        if (hz.alt < 0.0) continue;
        sp = proj.projectAzAlt(hz.az, hz.alt);
      } else {
        sp = proj.projectAzAlt((-st.raDeg) % 360.0, st.decDeg);
      }
      if (sp == null) continue;
      final extFade = scene.hasObserver
          ? (sp.altitudeDeg / 14.0).clamp(0.25, 1.0)
          : 1.0;
      final alpha = ((6.4 - st.mag) / 3.0).clamp(0.18, 0.58) * extFade;
      final col = st.warm ? const Color(0xFFFFE5BD) : const Color(0xFFD6E6FF);
      canvas.drawCircle(
        sp.offset,
        st.mag < 4.5 ? 1.15 : 0.85,
        Paint()..color = col.withValues(alpha: alpha),
      );
    }
  }

  void _paintZodiacalBelt(
      Canvas canvas, Size size, CelestialDomeProjection proj) {
    final pts = scene.eclipticPoints;
    final nPts = scene.eclipticNorthPoints;
    final sPts = scene.eclipticSouthPoints;
    final hasBeltBounds = nPts.length == pts.length && sPts.length == pts.length;

    SkyPoint2D? projectPt(SkyCurvePointData pt) => proj.projectSky(
          scene: scene,
          azimuthDeg: pt.azimuthDeg,
          altitudeDeg: pt.altitudeDeg,
          raDeg: pt.raDeg,
          decDeg: pt.decDeg,
        );

    if (hasBeltBounds) {
      final beltFillPaint = Paint()
        ..color = const Color(0xFFFFD670).withValues(alpha: 0.065)
        ..style = PaintingStyle.fill;
      final beltEdgePaint = Paint()
        ..color = const Color(0xFFFFD670).withValues(alpha: 0.20)
        ..strokeWidth = 0.85
        ..style = PaintingStyle.stroke;

      final cuspTickPaint = Paint()
        ..color = const Color(0xFFFFD670).withValues(alpha: 0.22)
        ..strokeWidth = 0.85;
      Offset? prevN;
      Offset? prevS;
      for (int i = 0; i <= pts.length; i++) {
        final idx = i % pts.length;
        final pn = projectPt(nPts[idx]);
        final ps = projectPt(sPts[idx]);
        if (pn == null || ps == null) {
          prevN = null;
          prevS = null;
          continue;
        }
        if (prevN != null &&
            prevS != null &&
            (pn.offset - prevN).distance < size.longestSide * 0.7 &&
            (ps.offset - prevS).distance < size.longestSide * 0.7) {
          final quad = Path()
            ..moveTo(prevN.dx, prevN.dy)
            ..lineTo(pn.offset.dx, pn.offset.dy)
            ..lineTo(ps.offset.dx, ps.offset.dy)
            ..lineTo(prevS.dx, prevS.dy)
            ..close();
          canvas.drawPath(quad, beltFillPaint);
          canvas.drawLine(prevN, pn.offset, beltEdgePaint);
          canvas.drawLine(prevS, ps.offset, beltEdgePaint);
        }
        if (i < pts.length && (pts[idx].eclLon % 30.0).abs() < 2.6) {
          if ((pn.offset - ps.offset).distance < size.longestSide * 0.6) {
            canvas.drawLine(pn.offset, ps.offset, cuspTickPaint);
          }
        }
        prevN = pn.offset;
        prevS = ps.offset;
      }
    }

    _strokeSkyArc(
      canvas,
      size.longestSide,
      pts.length + 1,
      (i) => projectPt(pts[i % pts.length]),
      Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: 0.45)
        ..strokeWidth = 1.3
        ..style = PaintingStyle.stroke,
      onPoint: (i, sp) {
        final pt = pts[i % pts.length];
        if (i < pts.length && (pt.eclLon % 30.0).abs() < 2.6) {
          final signIdx = (pt.eclLon / 30.0).floor() % 12;
          _paintLabel(
            canvas,
            _kZodiacSymbols[signIdx],
            sp.offset + const Offset(0, -10),
            color: kZodiacColors[signIdx].withValues(alpha: 0.88),
            fontSize: 11,
            fontFamily: 'AstroSymbols',
          );
        }
      },
    );
  }

  SkyPoint2D? _projectRaDec(
    CelestialDomeProjection proj,
    double raDeg,
    double decDeg,
  ) {
    if (scene.hasObserver) {
      final hz = _eqToHorizon(raDeg, decDeg, scene.lstDeg, scene.lat);
      return proj.projectAzAlt(hz.az, hz.alt);
    }
    return proj.projectAzAlt((-raDeg) % 360.0, decDeg);
  }

  void _strokeSkyArc(
    Canvas canvas,
    double maxDist,
    int count,
    SkyPoint2D? Function(int i) sample,
    Paint paint, {
    void Function(int i, SkyPoint2D sp)? onPoint,
  }) {
    Offset? prev;
    for (int i = 0; i < count; i++) {
      final sp = sample(i);
      if (sp == null) {
        prev = null;
        continue;
      }
      if (prev != null && (sp.offset - prev).distance < maxDist) {
        canvas.drawLine(prev, sp.offset, paint);
      }
      prev = sp.offset;
      onPoint?.call(i, sp);
    }
  }

  void _fillHorizonPolygon(
    Canvas canvas,
    double bottomY,
    List<Offset> pts,
    Color color,
  ) {
    final path = Path()
      ..moveTo(pts.first.dx - 160, bottomY)
      ..lineTo(pts.first.dx - 160, pts.first.dy);
    for (final pt in pts) {
      path.lineTo(pt.dx, pt.dy);
    }
    path
      ..lineTo(pts.last.dx + 160, pts.last.dy)
      ..lineTo(pts.last.dx + 160, bottomY)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _paintHorizonGroundAndScenery(
    Canvas canvas,
    Size size,
    CelestialDomeProjection proj, {
    required bool isNight,
    required bool translucent,
  }) {
    // 1. Optional subterranean altitude guides when Translucent Ground is active
    if (translucent) {
      final subRingPaint = Paint()
        ..color = AppTheme.secondary.withValues(alpha: 0.24)
        ..strokeWidth = 0.9
        ..style = PaintingStyle.stroke;
      for (final altRing in const [-30.0, -60.0]) {
        _strokeSkyArc(
          canvas,
          size.longestSide,
          73,
          (i) => proj.projectAzAlt(i * 5.0, altRing),
          subRingPaint,
        );
      }
      final nadir = proj.projectAzAlt(180.0, -90.0);
      if (nadir != null) {
        canvas.drawCircle(
          nadir.offset,
          3.2,
          Paint()..color = AppTheme.secondary.withValues(alpha: 0.45),
        );
        _paintLabel(
          canvas,
          'NADIR (-90°)',
          nadir.offset + const Offset(0, -12),
          color: AppTheme.secondary.withValues(alpha: 0.65),
          fontSize: 9,
          bold: true,
        );
      }
    }

    // 2. Compute horizon scenery silhouette polygon across visible azimuth arc
    final probes = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
      Offset(size.width / 2, size.height / 2),
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
    ];
    bool anyBelow = false;
    bool anyAbove = false;
    for (final pr in probes) {
      final dir = proj.screenToAzAlt(pr);
      final hzAlt = scene.horizonAltAtAzimuth(dir.azDeg);
      if (dir.altDeg < hzAlt) {
        anyBelow = true;
      } else {
        anyAbove = true;
      }
    }

    final groundColor = isNight
        ? const Color(0xFF03060D).withValues(alpha: translucent ? 0.56 : 1.0)
        : const Color(0xFF1A2636).withValues(alpha: translucent ? 0.54 : 0.96);
    final mistColor = isNight
        ? const Color(0xFF0C1528).withValues(alpha: translucent ? 0.34 : 0.82)
        : const Color(0xFF28374E).withValues(alpha: translucent ? 0.32 : 0.72);
    final rimColor = isNight
        ? const Color(0xFF7FA8E8).withValues(alpha: translucent ? 0.38 : 0.24)
        : AppTheme.secondary.withValues(alpha: 0.45);

    final scenery = scene.horizonScenery;
    final ridgePts = <Offset>[];
    final mistPts = <Offset>[];
    final ridgeAzList = <double>[];

    const int steps = 112;
    const double halfArc = 140.0;
    for (int i = 0; i <= steps; i++) {
      final az = camera.azimuthDeg - halfArc + (2.0 * halfArc * i / steps);
      final alt = scene.horizonAltAtAzimuth(az);
      final sp = proj.projectAzAlt(az, alt);
      final spMist = proj.projectAzAlt(az, alt + 1.35);
      if (sp != null && sp.camZ > -0.18) {
        ridgePts.add(sp.offset);
        ridgeAzList.add(az);
        if (spMist != null) mistPts.add(spMist.offset);
      }
    }

    if (!anyAbove && anyBelow && camera.altitudeDeg < -35.0) {
      canvas.drawRect(Offset.zero & size, Paint()..color = groundColor);
    } else if (ridgePts.length >= 2) {
      if (isNight &&
          (scenery.archetype == 'high_mountain_countryside' ||
              scenery.archetype == 'alpine_metropolis' ||
              scenery.archetype == 'metropolis_skyline') &&
          mistPts.length >= 2) {
        _fillHorizonPolygon(canvas, size.height + 240, mistPts, mistColor);
      }

      _fillHorizonPolygon(canvas, size.height + 240, ridgePts, groundColor);

      // Soft nocturnal crest / horizon highlight
      final rimPath = Path()..moveTo(ridgePts.first.dx, ridgePts.first.dy);
      for (int i = 1; i < ridgePts.length; i++) {
        rimPath.lineTo(ridgePts[i].dx, ridgePts[i].dy);
      }
      canvas.drawPath(
        rimPath,
        Paint()
          ..color = rimColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = translucent ? 1.5 : 1.1,
      );

      // Gentle dark-sky biome accents (serene stars/water reflection or quiet sleeping lights)
      if (isNight && scenery.archetype == 'oceanic_coast') {
        final shimmerPaint = Paint()..strokeWidth = 1.2;
        for (final b in scene.bodies) {
          if (b.name != 'Moon' && b.name != 'Venus' && b.name != 'Jupiter') {
            continue;
          }
          if (b.altitudeDeg <= 1.0 || b.altitudeDeg > 48.0) continue;
          final refSp = proj.projectAzAlt(b.azimuthDeg, -2.5);
          if (refSp != null &&
              refSp.offset.dx >= 0 &&
              refSp.offset.dx <= size.width &&
              refSp.offset.dy >= 0 &&
              refSp.offset.dy <= size.height) {
            shimmerPaint.color =
                (b.name == 'Moon' ? const Color(0xFFDDE9FF) : const Color(0xFFFFE5B4))
                    .withValues(alpha: 0.18);
            for (int r = 0; r < 5; r++) {
              final dy = r * 5.0;
              final w = (24.0 - r * 3.5).clamp(6.0, 26.0);
              canvas.drawLine(
                Offset(refSp.offset.dx - w, refSp.offset.dy + dy),
                Offset(refSp.offset.dx + w, refSp.offset.dy + dy),
                shimmerPaint,
              );
            }
          }
        }
      } else if (isNight &&
          (scenery.archetype == 'metropolis_skyline' ||
              scenery.archetype == 'alpine_metropolis' ||
              scenery.archetype == 'town_and_hills')) {
        final lightPaint = Paint()
          ..color = const Color(0xFFFFD88A).withValues(alpha: 0.24);
        for (int i = 4; i < ridgePts.length - 4; i += 7) {
          final alt = scene.horizonAltAtAzimuth(ridgeAzList[i]);
          if (alt < 1.8) continue;
          final pt = ridgePts[i];
          if (pt.dx >= 0 &&
              pt.dx <= size.width &&
              pt.dy >= 0 &&
              pt.dy <= size.height - 8) {
            canvas.drawCircle(Offset(pt.dx, pt.dy + 6.0), 1.1, lightPaint);
          }
        }
      }
    }

    // 3. Compass reference arc at 0° mathematical horizon & Cardinal badges
    final hzPaint = Paint()
      ..color = AppTheme.secondary.withValues(alpha: translucent ? 0.55 : 0.34)
      ..strokeWidth = 1.1;
    Offset? prev;
    for (int i = 0; i <= 72; i++) {
      final az = i * 5.0;
      final sp = proj.projectAzAlt(az, 0.0);
      if (sp == null) {
        prev = null;
        continue;
      }
      if (prev != null && (sp.offset - prev).distance < size.longestSide) {
        canvas.drawLine(prev, sp.offset, hzPaint);
      }
      prev = sp.offset;
    }

    const cardinals = [
      (0.0, 'N'),
      (45.0, 'NE'),
      (90.0, 'E'),
      (135.0, 'SE'),
      (180.0, 'S'),
      (225.0, 'SW'),
      (270.0, 'W'),
      (315.0, 'NW'),
    ];
    for (final c in cardinals) {
      final crestAlt = scene.horizonAltAtAzimuth(c.$1);
      final sp = proj.projectAzAlt(c.$1, math.max(1.5, crestAlt + 1.4));
      if (sp != null) {
        _paintLabel(
          canvas,
          c.$2,
          sp.offset,
          color: c.$2.length == 1
              ? AppTheme.secondary
              : AppTheme.textMuted.withValues(alpha: 0.85),
          fontSize: c.$2.length == 1 ? 12 : 9,
          bold: c.$2.length == 1,
        );
      }
    }
  }

  void _drawGreatCircleRaDec(
    Canvas canvas,
    CelestialDomeProjection proj,
    Paint paint,
    ({double ra, double dec}) Function(double deg) sampler,
  ) =>
      _strokeSkyArc(
        canvas,
        proj.size.longestSide,
        73,
        (i) {
          final s = sampler(i * 5.0);
          return _projectRaDec(proj, s.ra, s.dec);
        },
        paint,
      );

  ({double az, double alt}) _eqToHorizon(
          double raDeg, double decDeg, double lstDeg, double latDeg) =>
      sky.eqToHorizon(raDeg, decDeg, lstDeg, latDeg);

  SkyPoint2D? _projectEcliptic(
      CelestialDomeProjection proj, double lonDeg, double latDeg) {
    final e = sky.eclToEq(lonDeg, latDeg, scene.trueObliquityDeg);
    final h = sky.eqToHorizon(e.ra, e.dec, scene.lstDeg, scene.lat);
    return proj.projectSky(
      scene: scene,
      azimuthDeg: h.az,
      altitudeDeg: h.alt,
      raDeg: e.ra,
      decDeg: e.dec,
    );
  }

  /// A short tick across the ecliptic with a label above it.
  void _paintEclipticMarker(
    Canvas canvas,
    CelestialDomeProjection proj,
    double lonDeg,
    String label,
    Color color, {
    double halfSpanDeg = 2.5,
    double strokeWidth = 1.6,
    double fontSize = 10,
  }) {
    final a = _projectEcliptic(proj, lonDeg, -halfSpanDeg);
    final b = _projectEcliptic(proj, lonDeg, halfSpanDeg);
    if (a == null || b == null) return;
    canvas.drawLine(
      a.offset,
      b.offset,
      Paint()
        ..color = color
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );
    final up = b.offset - a.offset;
    final dir = up.distance < 1e-6 ? const Offset(0, -1) : up / up.distance;
    _paintLabel(canvas, label, b.offset + dir * (fontSize + 2),
        color: color, fontSize: fontSize, bold: true);
  }

  void _paintAngles(Canvas canvas, CelestialDomeProjection proj) {
    final asc = scene.asc, mc = scene.mc;
    if (!scene.hasObserver || asc == null || mc == null) return;
    final angleInk = AppTheme.secondary;
    final axisInk = AppTheme.primaryText;
    _paintEclipticMarker(canvas, proj, asc, 'ASC', angleInk);
    _paintEclipticMarker(canvas, proj, asc + 180.0, 'DSC', angleInk);
    _paintEclipticMarker(canvas, proj, mc, 'MC', axisInk);
    _paintEclipticMarker(canvas, proj, mc + 180.0, 'IC', axisInk);
    final vx = scene.vertex;
    if (vx != null) {
      final muted = AppTheme.textMuted;
      _paintEclipticMarker(canvas, proj, vx, 'Vx', muted, strokeWidth: 1.2);
      _paintEclipticMarker(canvas, proj, vx + 180.0, 'AVx', muted,
          strokeWidth: 1.2, fontSize: 9);
    }
  }

  void _paintLots(Canvas canvas, CelestialDomeProjection proj) {
    final ink = AppTheme.gold;
    for (final lot in sky.sceneLots(scene)) {
      final sp = _projectEcliptic(proj, lot.lon, 0.0);
      if (sp == null) continue;
      final c = sp.offset;
      final path = Path()
        ..moveTo(c.dx, c.dy - 5)
        ..lineTo(c.dx + 5, c.dy)
        ..lineTo(c.dx, c.dy + 5)
        ..lineTo(c.dx - 5, c.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = ink.withValues(alpha: 0.85));
      _paintLabel(
        canvas,
        lot.id == 'fortune' ? '⊗ Fortune' : lot.name,
        c + const Offset(0, 13),
        color: ink,
        fontSize: 9.5,
        bold: lot.id == 'fortune' || lot.id == 'spirit',
      );
    }
  }

  static const _signPictograms = [
    ('🐏', 'Aries'), ('🐂', 'Taurus'), ('👬', 'Gemini'), ('🦀', 'Cancer'),
    ('🦁', 'Leo'), ('🌾', 'Virgo'), ('⚖️', 'Libra'), ('🦂', 'Scorpio'),
    ('🏹', 'Sagittarius'), ('🐐', 'Capricorn'), ('🏺', 'Aquarius'), ('🐟', 'Pisces'),
  ];

  // Traditional nakshatra symbols, nearest common emoji.
  static const _nakshatraPictograms = [
    ('🐴', 'Ashwini'), ('🔺', 'Bharani'), ('🔪', 'Krittika'), ('🐂', 'Rohini'),
    ('🦌', 'Mrigashira'), ('💧', 'Ardra'), ('🏹', 'Punarvasu'), ('🌸', 'Pushya'),
    ('🐍', 'Ashlesha'), ('👑', 'Magha'), ('🛏️', 'P. Phalguni'), ('🛏️', 'U. Phalguni'),
    ('✋', 'Hasta'), ('💎', 'Chitra'), ('🌱', 'Swati'), ('⛩️', 'Vishakha'),
    ('🌺', 'Anuradha'), ('☂️', 'Jyeshtha'), ('🌿', 'Mula'), ('🧺', 'P. Ashadha'),
    ('🐘', 'U. Ashadha'), ('👂', 'Shravana'), ('🥁', 'Dhanishta'), ('⭕', 'Shatabhisha'),
    ('⚔️', 'P. Bhadrapada'), ('👥', 'U. Bhadrapada'), ('🐟', 'Revati'),
  ];

  /// Sidereal (Lahiri) placement so each figure sits on its own stars: signs
  /// above the zodiacal belt, nakshatras below it.
  void _paintPictograms(Canvas canvas, CelestialDomeProjection proj) {
    final px = (30.0 * camera.fovScale).clamp(18.0, 96.0);
    void draw(String emoji, String name, double lon, double lat, double alpha) {
      final sp = _projectEcliptic(proj, lon, lat);
      if (sp == null) return;
      canvas.saveLayer(
        Rect.fromCircle(center: sp.offset, radius: px * 1.8),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      final art = GlyphAssetCache.instance.resolve(twemojiAsset(emoji));
      if (art != null && art.isReady && art.picture != null) {
        final scale = px / math.max(art.size.width, art.size.height);
        canvas.save();
        canvas.translate(sp.offset.dx - art.size.width * scale / 2,
            sp.offset.dy - art.size.height * scale / 2);
        canvas.scale(scale);
        canvas.drawPicture(art.picture!);
        canvas.restore();
      } else {
        _paintLabel(canvas, emoji, sp.offset, fontSize: px);
      }
      _paintLabel(canvas, name, sp.offset + Offset(0, px * 0.78),
          color: AppTheme.text, fontSize: 9);
      canvas.restore();
    }

    final aya = scene.ayanamsaDeg;
    if (options.showSignPictograms) {
      for (var i = 0; i < 12; i++) {
        final p = _signPictograms[i];
        draw(p.$1, p.$2, i * 30.0 + 15.0 + aya, 12.0, 0.24);
      }
    }
    if (options.showNakshatraPictograms) {
      const span = 360.0 / 27.0;
      for (var k = 0; k < 27; k++) {
        final p = _nakshatraPictograms[k];
        draw(p.$1, p.$2, (k + 0.5) * span + aya, -12.0, 0.2);
      }
    }
  }

  /// The chart's own wheel laid on the sky: its zodiac ring, cusps, angles and
  /// bodies, each precessed to the sky's date.
  void _paintChartOverlay(
      Canvas canvas, CelestialDomeProjection proj, ChartSkyOverlay ov) {
    double here(double lon) => sky.precessLon(lon, ov.jdUt, scene.jdUt);
    final ink = AppTheme.success;

    for (var k = 0; k < 12; k++) {
      _paintEclipticMarker(canvas, proj, here(k * 30.0), '', ink.withValues(alpha: 0.4),
          halfSpanDeg: 8.0, strokeWidth: 0.8);
    }
    if (ov.cusps.length >= 13) {
      for (var h = 1; h <= 12; h++) {
        _paintEclipticMarker(canvas, proj, here(ov.cusps[h]), '$h',
            ink.withValues(alpha: 0.7),
            halfSpanDeg: 4.0, strokeWidth: 1.0, fontSize: 9);
      }
    }
    if (ov.asc != null) {
      _paintEclipticMarker(canvas, proj, here(ov.asc!), '◌ASC', ink, halfSpanDeg: 5.0);
      _paintEclipticMarker(canvas, proj, here(ov.asc! + 180.0), '◌DSC', ink, halfSpanDeg: 5.0);
    }
    if (ov.mc != null) {
      _paintEclipticMarker(canvas, proj, here(ov.mc!), '◌MC', ink, halfSpanDeg: 5.0);
      _paintEclipticMarker(canvas, proj, here(ov.mc! + 180.0), '◌IC', ink, halfSpanDeg: 5.0);
    }
    if (ov.vertex != null) {
      _paintEclipticMarker(canvas, proj, here(ov.vertex!), '◌Vx',
          ink.withValues(alpha: 0.75), strokeWidth: 1.1, fontSize: 9);
    }
    for (final b in ov.bodies) {
      final sp = _projectEcliptic(proj, here(b.eclLon), b.eclLat);
      if (sp == null) continue;
      final col = _planetColor(b.name);
      canvas.drawCircle(
        sp.offset,
        7.0,
        Paint()
          ..color = col.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      _paintLabel(canvas, planetGlyphFor(b.name), sp.offset + const Offset(0, -15),
          color: col.withValues(alpha: 0.9), fontSize: 11, fontFamily: 'AstroSymbols');
    }
  }

  void _drawPhasedDisc(
      Canvas canvas, Offset c, double r, Color litColor, double phaseFraction) {
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1A2033));
    final frac = phaseFraction.clamp(0.02, 1.0);
    final terminatorRx = (2.0 * frac - 1.0) * r;
    final limbRect = Rect.fromCircle(center: c, radius: r);
    final litPath = Path()
      ..arcTo(limbRect, -math.pi / 2, math.pi, false);
    if (terminatorRx.abs() < 0.01) {
      litPath.close();
    } else {
      final termRect = Rect.fromCenter(
        center: c,
        width: terminatorRx.abs() * 2.0,
        height: r * 2.0,
      );
      litPath
        ..arcTo(
          termRect,
          math.pi / 2,
          terminatorRx > 0 ? math.pi : -math.pi,
          false,
        )
        ..close();
    }
    canvas.drawPath(litPath, Paint()..color = litColor);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = litColor.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  void _paintSolarSystem(Canvas canvas, Size size) {
    final proj = Orrery3DProjection(
      size: size,
      yawDeg: camera.orreryYawDeg,
      pitchDeg: camera.orreryPitchDeg,
      zoom: camera.orreryZoom,
      logDistanceScale: camera.logDistanceScale,
    );

    // 1. Deep space radial background
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0xFF0E1730), Color(0xFF040712), Color(0xFF020308)],
          stops: const [0.0, 0.6, 1.0],
        ).createShader(Rect.fromCircle(
            center: proj.center, radius: size.longestSide * 0.72)),
    );

    // 1b. Tranquil Solar System ambient starfield backdrop
    final fieldStarPaint = Paint()
      ..color = const Color(0xFFD6E5FF).withValues(alpha: 0.28);
    for (int i = 0; i < 80; i++) {
      final st = _kDeepSkyFieldStars[i * 2];
      final x = ((st.raDeg * 7.3 + camera.orreryYawDeg * 0.15) % 360.0) / 360.0 * size.width;
      final y = ((st.decDeg + 90.0 + camera.orreryPitchDeg * 0.1) % 180.0) / 180.0 * size.height;
      canvas.drawCircle(
        Offset(x, y),
        st.mag < 4.5 ? 1.1 : 0.75,
        fieldStarPaint,
      );
    }

    // 2. Outer Tropical Zodiac reference ring at normalized radius 1.05
    const zodiacR = 1.05;
    final ringPaint = Paint()
      ..color = AppTheme.primary.withValues(alpha: 0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    Offset? prevRing;
    for (int i = 0; i <= 72; i++) {
      final rad = i * 5.0 * math.pi / 180.0;
      final pt = proj.projectNormalized(
          zodiacR * math.cos(rad), zodiacR * math.sin(rad), 0.0);
      if (prevRing != null) {
        canvas.drawLine(prevRing, pt.offset, ringPaint);
      }
      prevRing = pt.offset;
    }
    for (int i = 0; i < 12; i++) {
      final rad = (i * 30.0 + 15.0) * math.pi / 180.0;
      final cuspRad = (i * 30.0) * math.pi / 180.0;
      final ptCuspA = proj.projectNormalized(
          (zodiacR - 0.04) * math.cos(cuspRad),
          (zodiacR - 0.04) * math.sin(cuspRad),
          0.0);
      final ptCuspB = proj.projectNormalized(
          (zodiacR + 0.04) * math.cos(cuspRad),
          (zodiacR + 0.04) * math.sin(cuspRad),
          0.0);
      canvas.drawLine(
          ptCuspA.offset,
          ptCuspB.offset,
          Paint()
            ..color = AppTheme.border
            ..strokeWidth = 1.0);

      final ptLbl = proj.projectNormalized(
          (zodiacR + 0.08) * math.cos(rad),
          (zodiacR + 0.08) * math.sin(rad),
          0.0);
      _paintLabel(
        canvas,
        _kZodiacSymbols[i],
        ptLbl.offset,
        color: kZodiacColors[i].withValues(alpha: 0.9),
        fontSize: 12,
        fontFamily: 'AstroSymbols',
      );
    }

    // 3. 3D inclined planetary orbits
    if (options.showOrbits) {
      for (final b in scene.bodies) {
        if (!b.hasHelioOrbit || b.orbitXyz.isEmpty) continue;
        final col = _planetColor(b.name);
        final abovePaint = Paint()
          ..color = col.withValues(alpha: 0.45)
          ..strokeWidth = 1.1;
        final belowPaint = Paint()
          ..color = col.withValues(alpha: 0.18)
          ..strokeWidth = 0.8;

        Offset? prevPt;
        for (int i = 0; i <= b.orbitXyz.length; i++) {
          final xyz = b.orbitXyz[i % b.orbitXyz.length];
          final pt = proj.projectAu(xyz[0], xyz[1], xyz[2]);
          if (prevPt != null) {
            canvas.drawLine(
              prevPt,
              pt.offset,
              xyz[2] >= 0 ? abovePaint : belowPaint,
            );
          }
          prevPt = pt.offset;
        }
      }
    }

    // 4. Geocentric Earth -> Selected Planet Sightline onto Zodiac Ring
    final earth = scene.bodies
        .cast<PlanetariumBodyData?>()
        .firstWhere((b) => b?.id == 14 || b?.name == 'Earth', orElse: () => null);
    PlanetariumBodyData? targetBody;
    if (selectedTargetId != null) {
      targetBody = scene.bodies.cast<PlanetariumBodyData?>().firstWhere(
            (b) =>
                b != null &&
                'body_${b.id}' == selectedTargetId &&
                b.id != 14 &&
                b.id != 0,
            orElse: () => null,
          );
    }
    targetBody ??= scene.bodies.cast<PlanetariumBodyData?>().firstWhere(
          (b) => b != null && b.name == 'Mars',
          orElse: () => null,
        );

    if (options.showSightline && earth != null && targetBody != null) {
      final earthNorm =
          proj.mapAuToNormalized3D(earth.helioXAu, earth.helioYAu, earth.helioZAu);
      final eclRad = targetBody.eclLon * math.pi / 180.0;
      final rayEndNorm = [zodiacR * math.cos(eclRad), zodiacR * math.sin(eclRad), 0.0];
      final pEarth = proj.projectNormalized(earthNorm[0], earthNorm[1], earthNorm[2]);
      final pPlanet = proj.projectAu(
          targetBody.helioXAu, targetBody.helioYAu, targetBody.helioZAu);
      final pZodiac = proj.projectNormalized(rayEndNorm[0], rayEndNorm[1], 0.0);

      canvas.drawLine(
        pEarth.offset,
        pPlanet.offset,
        Paint()
          ..color = AppTheme.secondary.withValues(alpha: 0.85)
          ..strokeWidth = 1.6,
      );
      canvas.drawLine(
        pPlanet.offset,
        pZodiac.offset,
        Paint()
          ..color = AppTheme.secondary.withValues(alpha: 0.45)
          ..strokeWidth = 1.1,
      );
      canvas.drawCircle(
        pZodiac.offset,
        4.5,
        Paint()..color = AppTheme.secondary,
      );
      _paintLabel(
        canvas,
        'Geocentric ${formatPlanetEcliptic(targetBody)}',
        pZodiac.offset + const Offset(10, -10),
        color: AppTheme.secondary,
        fontSize: 10,
        bold: true,
      );
    }

    // 5. Sort visible orrery bodies back-to-front by camera depth
    final orreryBodies = scene.bodies
        .where((b) =>
            b.name != 'Moon' && !b.name.contains('Node') && b.name != 'Lilith')
        .map((b) => (body: b, pt: proj.projectAu(b.helioXAu, b.helioYAu, b.helioZAu)))
        .toList()
      ..sort((a, b) => a.pt.depth.compareTo(b.pt.depth));

    for (final entry in orreryBodies) {
      final b = entry.body;
      final pt = entry.pt.offset;
      final col = _planetColor(b.name);
      final r = b.id == 0
          ? 12.0
          : (b.id == 14 ? 5.8 : (b.id == 5 || b.id == 6 ? 7.5 : 5.0));
      final isSel =
          selectedTargetId == 'body_${b.id}' || hoveredTargetId == 'body_${b.id}';

      if (b.id == 0) {
        canvas.drawCircle(
          pt,
          r * 2.4,
          Paint()..color = col.withValues(alpha: 0.22),
        );
      }
      if (isSel) {
        canvas.drawCircle(
          pt,
          r + 5,
          Paint()
            ..color = AppTheme.secondary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
      canvas.drawCircle(pt, r, Paint()..color = col);
      _paintLabel(
        canvas,
        b.name,
        pt + Offset(r + 6, -4),
        color: col,
        fontSize: 10,
        bold: b.id == 0 || b.id == 14 || isSel,
      );
    }
  }

  void _paintLabel(
    Canvas canvas,
    String text,
    Offset pos, {
    Color color = Colors.white,
    double fontSize = 10,
    String? fontFamily,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontFamily: fontFamily,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
        final nodes = <CustomPainterSemantics>[];
        if (mode == PlanetariumMode.nightSky) {
          final scenery = scene.horizonScenery;
          final groundNote = options.translucentGround
              ? 'Translucent ground active so below-horizon planets remain visible underfoot.'
              : 'Opaque horizon silhouette active.';
          nodes.add(
            CustomPainterSemantics(
              rect: Rect.fromLTWH(8, 8, (size.width - 16).clamp(40.0, 9999.0), 36),
              properties: SemanticsProperties(
                label:
                    'Planetarium Night Sky Dome. Environment: ${scenery.archetypeLabel} near ${scenery.nearestCityName}. $groundNote',
                textDirection: TextDirection.ltr,
              ),
            ),
          );
          final proj = CelestialDomeProjection(
            size: size,
            azimuthDeg: camera.azimuthDeg,
            altitudeDeg: camera.altitudeDeg,
            fovScale: camera.fovScale,
          );
          final groundOccludes =
              scene.hasObserver && options.showHorizon && !options.translucentGround;
          for (final b in scene.bodies) {
            if (b.id == 14) continue;
            final hzAlt =
                scene.hasObserver ? scene.horizonAltAtAzimuth(b.azimuthDeg) : -90.0;
            final belowHz = scene.hasObserver && b.altitudeDeg < hzAlt;
            if (groundOccludes && belowHz) continue;
            final sp = proj.projectSky(
              scene: scene,
              azimuthDeg: b.azimuthDeg,
              altitudeDeg: b.altitudeDeg,
              raDeg: b.raDeg,
              decDeg: b.decDeg,
            );
            if (sp == null) continue;
            if (sp.offset.dx < 0 ||
                sp.offset.dx > size.width ||
                sp.offset.dy < 0 ||
                sp.offset.dy > size.height) {
              continue;
            }
            nodes.add(
              CustomPainterSemantics(
                rect: Rect.fromCenter(center: sp.offset, width: 32, height: 32),
                properties: SemanticsProperties(
                  label:
                      '${b.name} at ${b.eclLon.toStringAsFixed(0)} degrees, azimuth ${b.azimuthDeg.toStringAsFixed(0)} degrees, altitude ${b.altitudeDeg.toStringAsFixed(0)} degrees${belowHz ? ", underfoot below horizon" : ""}',
                  textDirection: TextDirection.ltr,
                ),
              ),
            );
          }
        } else {
          nodes.add(
            CustomPainterSemantics(
              rect: Offset.zero & size,
              properties: const SemanticsProperties(
                label: 'Three-dimensional Solar System heliocentric orrery.',
                textDirection: TextDirection.ltr,
              ),
            ),
          );
        }
        return nodes;
      };

  @override
  bool shouldRepaint(covariant _PlanetariumVectorPainter oldDelegate) {
    return oldDelegate.scene != scene ||
        oldDelegate.mode != mode ||
        oldDelegate.camera != camera ||
        oldDelegate.options != options ||
        oldDelegate.selectedTargetId != selectedTargetId ||
        oldDelegate.hoveredTargetId != hoveredTargetId ||
        oldDelegate.themeToken != themeToken;
  }
}
