import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../data/acg_knowledge.dart';
import '../data/world_coastlines.dart';
import '../theme.dart';

/// Precomputed unit-sphere (x, y, z) vectors and flat [0..1] rings for zero-trig
/// per-frame rendering at 60-120fps.
class WorldVectorMesh {
  WorldVectorMesh._() {
    landXYZ = _compileXYZ(kGlobeLandRings);
    lakeXYZ = _compileXYZ(kGlobeLakeRings);
    flatLandNorm = _compileFlat(kFlatLandRings);
    flatLakeNorm = _compileFlat(kFlatLakeRings);
  }

  static final WorldVectorMesh instance = WorldVectorMesh._();

  late final List<Float64List> landXYZ;
  late final List<Float64List> lakeXYZ;
  late final List<List<Offset>> flatLandNorm;
  late final List<List<Offset>> flatLakeNorm;

  static List<Float64List> _compileXYZ(List<List<double>> packedRings) {
    return packedRings.map((ring) {
      final n = ring.length ~/ 2;
      final out = Float64List(n * 3);
      for (int i = 0; i < n; i++) {
        final lonRad = ring[i * 2] * math.pi / 180.0;
        final latRad = ring[i * 2 + 1] * math.pi / 180.0;
        final cLat = math.cos(latRad);
        out[i * 3] = cLat * math.cos(lonRad);
        out[i * 3 + 1] = cLat * math.sin(lonRad);
        out[i * 3 + 2] = math.sin(latRad);
      }
      return out;
    }).toList(growable: false);
  }

  static List<List<Offset>> _compileFlat(List<List<double>> packedRings) {
    return packedRings.map((ring) {
      final n = ring.length ~/ 2;
      return List<Offset>.generate(n, (i) {
        final x = (ring[i * 2] + 180.0) / 360.0;
        final y = (90.0 - ring[i * 2 + 1]) / 180.0;
        return Offset(x, y);
      }, growable: false);
    }).toList(growable: false);
  }
}

class GlobePoint {
  final Offset screen;
  final double nx;
  final double ny;
  final double nz;

  const GlobePoint(this.screen, this.nx, this.ny, this.nz);

  bool get visible => nz > 0.0;
}

/// Immutable orthographic camera basis on the unit Earth sphere.
class GlobeProjection {
  final double centerLonDeg;
  final double centerLatDeg;
  final double radiusPx;
  final Offset centerPx;

  late final double _ex, _ey;
  late final double _dx, _dy, _dz;
  late final double _nx, _ny, _nz;

  GlobeProjection({
    required this.centerLonDeg,
    required this.centerLatDeg,
    required this.radiusPx,
    required this.centerPx,
  }) {
    final lon0 = centerLonDeg * math.pi / 180.0;
    final lat0 = centerLatDeg.clamp(-89.5, 89.5) * math.pi / 180.0;
    final sLon = math.sin(lon0);
    final cLon = math.cos(lon0);
    final sLat = math.sin(lat0);
    final cLat = math.cos(lat0);

    // Outward normal toward viewer
    _nx = cLat * cLon;
    _ny = cLat * sLon;
    _nz = sLat;

    // Screen-right (due East along tangent)
    _ex = -sLon;
    _ey = cLon;

    // Screen-down (due South along tangent = right x normal)
    _dx = sLat * cLon;
    _dy = sLat * sLon;
    _dz = -cLat;
  }

  factory GlobeProjection.forSize({
    required Size size,
    required double centerLonDeg,
    required double centerLatDeg,
    required double zoom,
  }) {
    final minDim = math.min(size.width, size.height);
    return GlobeProjection(
      centerLonDeg: centerLonDeg,
      centerLatDeg: centerLatDeg,
      radiusPx: math.max(12.0, minDim * 0.44 * zoom.clamp(0.5, 10.0)),
      centerPx: Offset(size.width * 0.5, size.height * 0.5),
    );
  }

  Rect get globeRect => Rect.fromCircle(center: centerPx, radius: radiusPx);

  GlobePoint projectXYZ(double x, double y, double z) {
    final kx = x * _ex + y * _ey;
    final ky = x * _dx + y * _dy + z * _dz;
    final kz = x * _nx + y * _ny + z * _nz;
    return GlobePoint(
      Offset(centerPx.dx + kx * radiusPx, centerPx.dy + ky * radiusPx),
      kx,
      ky,
      kz,
    );
  }

  GlobePoint projectLonLat(double lonDeg, double latDeg) {
    final lonR = lonDeg * math.pi / 180.0;
    final latR = latDeg * math.pi / 180.0;
    final cLat = math.cos(latR);
    return projectXYZ(
      cLat * math.cos(lonR),
      cLat * math.sin(lonR),
      math.sin(latR),
    );
  }

  /// Exact inverse projection from screen pixel back to (lonDeg, latDeg) if on sphere.
  ({double lon, double lat})? unprojectToLonLat(Offset screenPos) {
    if (radiusPx <= 0.0) return null;
    final kx = (screenPos.dx - centerPx.dx) / radiusPx;
    final ky = (screenPos.dy - centerPx.dy) / radiusPx;
    final r2 = kx * kx + ky * ky;
    if (r2 > 1.0) return null;
    final kz = math.sqrt(math.max(0.0, 1.0 - r2));
    final px = kx * _ex + ky * _dx + kz * _nx;
    final py = kx * _ey + ky * _dy + kz * _ny;
    final pz = ky * _dz + kz * _nz;
    final lat = math.asin(pz.clamp(-1.0, 1.0)) * 180.0 / math.pi;
    final lon = math.atan2(py, px) * 180.0 / math.pi;
    return (lon: lon, lat: lat);
  }
}

class _LimbChain {
  final double entryAngle;
  final double exitAngle;
  final List<Offset> points;

  const _LimbChain(this.entryAngle, this.exitAngle, this.points);
}

class _LimbEvent {
  final double angle;
  final bool isEntry;
  final int chainIndex;

  const _LimbEvent(this.angle, this.isEntry, this.chainIndex);
}

double _normAngle2Pi(double a) {
  final v = a % (math.pi * 2.0);
  return v < 0 ? v + math.pi * 2.0 : v;
}

Offset _limbCross(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  GlobeProjection proj,
) {
  final denom = z0 - z1;
  final t = denom.abs() < 1e-12 ? 0.5 : (z0 / denom).clamp(0.0, 1.0);
  final cx = x0 + t * (x1 - x0);
  final cy = y0 + t * (y1 - y0);
  final len = math.sqrt(cx * cx + cy * cy);
  final nx = len < 1e-12 ? 1.0 : cx / len;
  final ny = len < 1e-12 ? 0.0 : cy / len;
  return Offset(
    proj.centerPx.dx + nx * proj.radiusPx,
    proj.centerPx.dy + ny * proj.radiusPx,
  );
}

/// Clips a screen-CW 3D spherical land ring to the visible circular horizon limb
/// using Weiler-Atherton circular arc closure so filled landmasses never invert.
Path? clipXYZRingToGlobePath(Float64List xyzRing, GlobeProjection proj) {
  final n = xyzRing.length ~/ 3;
  if (n < 3) return null;

  final kx = Float64List(n);
  final ky = Float64List(n);
  final kz = Float64List(n);
  double minZ = double.infinity;
  double maxZ = -double.infinity;

  for (int i = 0; i < n; i++) {
    final x = xyzRing[i * 3];
    final y = xyzRing[i * 3 + 1];
    final z = xyzRing[i * 3 + 2];
    final gx = x * proj._ex + y * proj._ey;
    final gy = x * proj._dx + y * proj._dy + z * proj._dz;
    var gz = x * proj._nx + y * proj._ny + z * proj._nz;
    if (gz.abs() < 1e-6) gz = -1e-6;
    kx[i] = gx;
    ky[i] = gy;
    kz[i] = gz;
    if (gz < minZ) minZ = gz;
    if (gz > maxZ) maxZ = gz;
  }

  if (maxZ <= 0.0) return null;

  // Whole polygon is inside front hemisphere.
  if (minZ >= 0.0) {
    final path = Path()
      ..moveTo(
        proj.centerPx.dx + kx[0] * proj.radiusPx,
        proj.centerPx.dy + ky[0] * proj.radiusPx,
      );
    for (int i = 1; i < n; i++) {
      path.lineTo(
        proj.centerPx.dx + kx[i] * proj.radiusPx,
        proj.centerPx.dy + ky[i] * proj.radiusPx,
      );
    }
    path.close();
    return path;
  }

  // Find a starting vertex strictly outside (kz <= 0) so chains never split mid-run.
  int outStart = -1;
  for (int i = 0; i < n; i++) {
    if (kz[i] <= 0.0) {
      outStart = i;
      break;
    }
  }
  if (outStart < 0) return null;

  final chains = <_LimbChain>[];
  List<Offset>? activePts;
  double entryAng = 0.0;

  for (int step = 0; step < n; step++) {
    final i0 = (outStart + step) % n;
    final i1 = (outStart + step + 1) % n;
    final in0 = kz[i0] > 0.0;
    final in1 = kz[i1] > 0.0;

    if (!in0 && in1) {
      final cross = _limbCross(
          kx[i0], ky[i0], kz[i0], kx[i1], ky[i1], kz[i1], proj);
      entryAng = _normAngle2Pi(
          math.atan2(cross.dy - proj.centerPx.dy, cross.dx - proj.centerPx.dx));
      activePts = [
        cross,
        Offset(
          proj.centerPx.dx + kx[i1] * proj.radiusPx,
          proj.centerPx.dy + ky[i1] * proj.radiusPx,
        ),
      ];
    } else if (in0 && in1) {
      activePts?.add(
        Offset(
          proj.centerPx.dx + kx[i1] * proj.radiusPx,
          proj.centerPx.dy + ky[i1] * proj.radiusPx,
        ),
      );
    } else if (in0 && !in1 && activePts != null) {
      final cross = _limbCross(
          kx[i0], ky[i0], kz[i0], kx[i1], ky[i1], kz[i1], proj);
      final exitAng = _normAngle2Pi(
          math.atan2(cross.dy - proj.centerPx.dy, cross.dx - proj.centerPx.dx));
      activePts.add(cross);
      chains.add(_LimbChain(entryAng, exitAng, activePts));
      activePts = null;
    }
  }

  if (chains.isEmpty) return null;

  final kCount = chains.length;
  final events = <_LimbEvent>[];
  for (int i = 0; i < kCount; i++) {
    events.add(_LimbEvent(chains[i].entryAngle, true, i));
    events.add(_LimbEvent(chains[i].exitAngle, false, i));
  }
  events.sort((a, b) => a.angle.compareTo(b.angle));

  final exitPos = List<int>.filled(kCount, 0);
  for (int i = 0; i < events.length; i++) {
    if (!events[i].isEntry) {
      exitPos[events[i].chainIndex] = i;
    }
  }

  final visited = List<bool>.filled(kCount, false);
  final path = Path();
  final rect = proj.globeRect;

  for (int start = 0; start < kCount; start++) {
    if (visited[start]) continue;
    int curr = start;
    bool moved = false;

    for (int guard = 0; guard <= kCount; guard++) {
      if (visited[curr]) break;
      visited[curr] = true;
      final pts = chains[curr].points;
      if (!moved) {
        path.moveTo(pts.first.dx, pts.first.dy);
        moved = true;
      } else {
        path.lineTo(pts.first.dx, pts.first.dy);
      }
      for (int p = 1; p < pts.length; p++) {
        path.lineTo(pts[p].dx, pts[p].dy);
      }

      // Walk CW around the horizon limb to the next valid Entry intersection.
      final eIdx = exitPos[curr];
      _LimbEvent? nextEntry;
      for (int off = 1; off <= events.length; off++) {
        final cand = events[(eIdx + off) % events.length];
        if (cand.isEntry &&
            (!visited[cand.chainIndex] || cand.chainIndex == start)) {
          nextEntry = cand;
          break;
        }
      }
      if (nextEntry == null) break;

      final startAng = chains[curr].exitAngle;
      var sweep = nextEntry.angle - startAng;
      if (sweep < 0) sweep += math.pi * 2.0;
      if (sweep > 1e-4 && sweep < math.pi * 2.0 - 1e-4) {
        path.arcTo(rect, startAng, sweep, false);
      }

      if (nextEntry.chainIndex == start) {
        path.close();
        break;
      }
      curr = nextEntry.chainIndex;
    }
  }

  return path;
}

/// Interactive hover / tap target returned by hit-testing either the 3D globe or 2D map.
sealed class AcgHitTarget {
  const AcgHitTarget();
  Offset get screenPos;
}

class AcgHitCity extends AcgHitTarget {
  final Map<String, dynamic> city;
  @override
  final Offset screenPos;
  const AcgHitCity(this.city, this.screenPos);
}

class AcgHitParan extends AcgHitTarget {
  final Map<String, dynamic> paran;
  final int index;
  @override
  final Offset screenPos;
  const AcgHitParan(this.paran, this.index, this.screenPos);
}

class AcgHitZenith extends AcgHitTarget {
  final String planet;
  final bool isNadir;
  final double lat;
  final double lon;
  @override
  final Offset screenPos;
  const AcgHitZenith(
      this.planet, this.isNadir, this.lat, this.lon, this.screenPos);
}

class AcgHitNatal extends AcgHitTarget {
  final double lat;
  final double lon;
  @override
  final Offset screenPos;
  const AcgHitNatal(this.lat, this.lon, this.screenPos);
}

class AcgHitLine extends AcgHitTarget {
  final String planet;
  final String angle;
  final double lat;
  final double lon;
  @override
  final Offset screenPos;
  const AcgHitLine(this.planet, this.angle, this.lat, this.lon, this.screenPos);
}

double _distToSegmentSq(Offset p, Offset a, Offset b) {
  final abx = b.dx - a.dx;
  final aby = b.dy - a.dy;
  final apx = p.dx - a.dx;
  final apy = p.dy - a.dy;
  final len2 = abx * abx + aby * aby;
  if (len2 < 1e-6) return apx * apx + apy * apy;
  final t = ((apx * abx + apy * aby) / len2).clamp(0.0, 1.0);
  final dx = a.dx + t * abx - p.dx;
  final dy = a.dy + t * aby - p.dy;
  return dx * dx + dy * dy;
}

List<Map<String, dynamic>> filterVisibleParans(
  List<Map<String, dynamic>> parans, {
  String? planetFilter,
  String? angleFilter,
  double zoom = 1.0,
}) {
  final out = <Map<String, dynamic>>[];
  final pf = planetFilter;
  final af = angleFilter;
  for (final p in parans) {
    final pa = p['planetA']?.toString() ?? '';
    final pb = p['planetB']?.toString() ?? '';
    final aa = p['angleA']?.toString() ?? '';
    final ab = p['angleB']?.toString() ?? '';
    if (pf != null && pa != pf && pb != pf) continue;
    if (af != null && aa != af && ab != af) continue;
    out.add(p);
    // Avoid overcrowding globe when unfiltered & zoomed out, while keeping top crossings + city hits.
    if (pf == null && af == null && zoom < 1.7 && out.length >= 60) {
      break;
    }
  }
  return out;
}

/// Interactive hit-tester for the 3D Orthographic Globe.
AcgHitTarget? _hitTestAcg({
  required Offset localPos,
  required List<Map<String, dynamic>> curves,
  required List<Map<String, dynamic>> cities,
  required List<Map<String, dynamic>> parans,
  required double paranZoom,
  required bool includeNadir,
  required Offset? Function(double lon, double lat) project,
  required AcgHitLine? Function(String planet, String angle, List seg, double maxDistSq)
      hitTestSegment,
  double lineThreshold = 10.0,
  String? planetFilter,
  String? angleFilter,
  double? birthLat,
  double? birthLon,
}) {
  if (birthLat != null && birthLon != null) {
    final pos = project(birthLon, birthLat);
    if (pos != null && (pos - localPos).distance <= 13.0) {
      return AcgHitNatal(birthLat, birthLon, pos);
    }
  }

  AcgHitCity? bestCity;
  double bestCityDist = 13.0;
  for (final c in cities) {
    final lat = (c['lat'] as num?)?.toDouble();
    final lon = (c['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) continue;
    final planet = c['planet']?.toString() ?? '';
    final angle = c['angle']?.toString() ?? '';
    if (planetFilter != null && planet != planetFilter) continue;
    if (angleFilter != null && angle != angleFilter) continue;
    final pos = project(lon, lat);
    if (pos == null) continue;
    final d = (pos - localPos).distance;
    if (d < bestCityDist) {
      bestCityDist = d;
      bestCity = AcgHitCity(c, pos);
    }
  }
  if (bestCity != null) return bestCity;

  final visibleParans = filterVisibleParans(
    parans,
    planetFilter: planetFilter,
    angleFilter: angleFilter,
    zoom: paranZoom,
  );
  AcgHitParan? bestParan;
  double bestParanDist = 11.5;
  for (int i = 0; i < visibleParans.length; i++) {
    final p = visibleParans[i];
    final lat = (p['lat'] as num?)?.toDouble();
    final lon = (p['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) continue;
    final pos = project(lon, lat);
    if (pos == null) continue;
    final d = (pos - localPos).distance;
    if (d < bestParanDist) {
      bestParanDist = d;
      bestParan = AcgHitParan(p, i, pos);
    }
  }
  if (bestParan != null) return bestParan;

  AcgHitZenith? bestZenith;
  double bestZenithDist = 12.0;
  void checkExtreme(String planet, bool isNadir, double? lat, double? lon) {
    if (lat == null || lon == null) return;
    final pos = project(lon, lat);
    if (pos == null) return;
    final d = (pos - localPos).distance;
    if (d < bestZenithDist) {
      bestZenithDist = d;
      bestZenith = AcgHitZenith(planet, isNadir, lat, lon, pos);
    }
  }

  for (final body in curves) {
    final planet = body['planet']?.toString() ?? '';
    if (planetFilter != null && planet != planetFilter) continue;
    if (angleFilter == null || angleFilter == 'MC') {
      checkExtreme(
        planet,
        false,
        (body['zenithLat'] as num?)?.toDouble(),
        (body['zenithLon'] as num?)?.toDouble(),
      );
    }
    if (includeNadir && (angleFilter == null || angleFilter == 'IC')) {
      checkExtreme(
        planet,
        true,
        (body['nadirLat'] as num?)?.toDouble(),
        (body['nadirLon'] as num?)?.toDouble(),
      );
    }
  }
  if (bestZenith != null) return bestZenith;

  AcgHitLine? bestLine;
  double bestLineDistSq = lineThreshold * lineThreshold;
  for (final body in curves) {
    final planet = body['planet']?.toString() ?? '';
    if (planetFilter != null && planet != planetFilter) continue;
    for (final angle in const ['MC', 'IC', 'ASC', 'DSC']) {
      if (angleFilter != null && angleFilter != angle) continue;
      final segs = body[angle.toLowerCase()];
      if (segs is! List) continue;
      for (final seg in segs) {
        if (seg is! List || seg.length < 2) continue;
        final hit = hitTestSegment(planet, angle, seg, bestLineDistSq);
        if (hit != null) {
          bestLine = hit;
        }
      }
    }
  }
  return bestLine;
}

AcgHitTarget? hitTestGlobe({
  required Offset localPos,
  required Size size,
  required double centerLonDeg,
  required double centerLatDeg,
  required double zoom,
  required List<Map<String, dynamic>> curves,
  required List<Map<String, dynamic>> cities,
  required List<Map<String, dynamic>> parans,
  String? planetFilter,
  String? angleFilter,
  double? birthLat,
  double? birthLon,
}) {
  final proj = GlobeProjection.forSize(
    size: size,
    centerLonDeg: centerLonDeg,
    centerLatDeg: centerLatDeg,
    zoom: zoom,
  );
  if ((localPos - proj.centerPx).distance > proj.radiusPx + 10.0) {
    return null;
  }
  final geoPos = proj.unprojectToLonLat(localPos);
  var runningBestSq = 10.5 * 10.5;
  return _hitTestAcg(
    localPos: localPos,
    curves: curves,
    cities: cities,
    parans: parans,
    paranZoom: zoom,
    includeNadir: true,
    lineThreshold: 10.5,
    planetFilter: planetFilter,
    angleFilter: angleFilter,
    birthLat: birthLat,
    birthLon: birthLon,
    project: (lon, lat) {
      final gp = proj.projectLonLat(lon, lat);
      return gp.visible ? gp.screen : null;
    },
    hitTestSegment: (planet, angle, seg, _) {
      AcgHitLine? hit;
      GlobePoint? prev;
      for (final pt in seg) {
        if (pt is! Map) continue;
        final lat = (pt['lat'] as num?)?.toDouble();
        final lon = (pt['lon'] as num?)?.toDouble();
        if (lat == null || lon == null) continue;
        final cur = proj.projectLonLat(lon, lat);
        if (prev != null && (prev.visible || cur.visible)) {
          final a = prev.visible
              ? prev.screen
              : _limbCross(
                  cur.nx, cur.ny, cur.nz, prev.nx, prev.ny, prev.nz, proj);
          final b = cur.visible
              ? cur.screen
              : _limbCross(
                  prev.nx, prev.ny, prev.nz, cur.nx, cur.ny, cur.nz, proj);
          final d2 = _distToSegmentSq(localPos, a, b);
          if (d2 < runningBestSq) {
            runningBestSq = d2;
            hit = AcgHitLine(
              planet,
              angle,
              geoPos?.lat ?? lat,
              geoPos?.lon ?? lon,
              localPos,
            );
          }
        }
        prev = cur;
      }
      return hit;
    },
  );
}

/// Interactive hit-tester for the flat 2D Equirectangular map.
AcgHitTarget? hitTestFlatMap({
  required Offset localPos,
  required Size size,
  required List<Map<String, dynamic>> curves,
  required List<Map<String, dynamic>> cities,
  required List<Map<String, dynamic>> parans,
  String? planetFilter,
  String? angleFilter,
  double? birthLat,
  double? birthLon,
}) {
  Offset proj(double lon, double lat) => Offset(
        ((lon + 180.0) / 360.0) * size.width,
        ((90.0 - lat) / 180.0) * size.height,
      );
  var runningBestSq = 10.0 * 10.0;
  return _hitTestAcg(
    localPos: localPos,
    curves: curves,
    cities: cities,
    parans: parans,
    paranZoom: 2.0,
    includeNadir: false,
    lineThreshold: 10.0,
    planetFilter: planetFilter,
    angleFilter: angleFilter,
    birthLat: birthLat,
    birthLon: birthLon,
    project: proj,
    hitTestSegment: (planet, angle, seg, _) {
      AcgHitLine? hit;
      Offset? prev;
      for (final pt in seg) {
        if (pt is! Map) continue;
        final lat = (pt['lat'] as num?)?.toDouble();
        final lon = (pt['lon'] as num?)?.toDouble();
        if (lat == null || lon == null) continue;
        final cur = proj(lon, lat);
        if (prev != null) {
          final d2 = _distToSegmentSq(localPos, prev, cur);
          if (d2 < runningBestSq) {
            runningBestSq = d2;
            hit = AcgHitLine(
              planet,
              angle,
              90.0 - (localPos.dy / size.height) * 180.0,
              (localPos.dx / size.width) * 360.0 - 180.0,
              localPos,
            );
          }
        }
        prev = cur;
      }
      return hit;
    },
  );
}

class AcgGlobePainter extends CustomPainter {
  final List<Map<String, dynamic>> curves;
  final List<Map<String, dynamic>> cities;
  final List<Map<String, dynamic>> parans;
  final double centerLonDeg;
  final double centerLatDeg;
  final double zoom;
  final String? planetFilter;
  final String? angleFilter;
  final Map<String, dynamic>? selectedCity;
  final double? birthLat;
  final double? birthLon;
  final String? hoveredPlanet;
  final String? hoveredAngle;
  final Map<String, dynamic>? highlightedParan;
  final String? highlightedZenithPlanet;
  final int? themeToken;

  static int currentThemeToken() => Object.hash(
        AppTheme.palette.id,
        AppTheme.isDark,
        AppTheme.surface,
        AppTheme.primary,
      );

  const AcgGlobePainter({
    required this.curves,
    required this.cities,
    this.parans = const [],
    required this.centerLonDeg,
    required this.centerLatDeg,
    this.zoom = 1.0,
    this.planetFilter,
    this.angleFilter,
    this.selectedCity,
    this.birthLat,
    this.birthLon,
    this.hoveredPlanet,
    this.hoveredAngle,
    this.highlightedParan,
    this.highlightedZenithPlanet,
    this.themeToken,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final proj = GlobeProjection.forSize(
      size: size,
      centerLonDeg: centerLonDeg,
      centerLatDeg: centerLatDeg,
      zoom: zoom,
    );
    final globeRect = proj.globeRect;
    final globeClip = Path()..addOval(globeRect);

    // 1. Deep space atmospheric halo behind globe
    canvas.drawCircle(
      proj.centerPx,
      proj.radiusPx * 1.09,
      Paint()
        ..shader = ui.Gradient.radial(
          proj.centerPx,
          proj.radiusPx * 1.10,
          [
            AppTheme.secondary.withValues(alpha: 0.14),
            AppTheme.primary.withValues(alpha: 0.06),
            Colors.transparent,
          ],
          const [0.78, 0.90, 1.0],
        ),
    );

    // 2. Clipped sphere ocean interior
    canvas.save();
    canvas.clipPath(globeClip);

    canvas.drawCircle(
      proj.centerPx,
      proj.radiusPx,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(
            proj.centerPx.dx - proj.radiusPx * 0.28,
            proj.centerPx.dy - proj.radiusPx * 0.28,
          ),
          proj.radiusPx * 1.38,
          const [
            Color(0xFF142141),
            Color(0xFF0C1329),
            Color(0xFF060914),
          ],
          const [0.0, 0.58, 1.0],
        ),
    );

    // 3. Spherical latitude/longitude graticule & Tropics
    _paintSphericalGraticule(canvas, proj);

    // 4. Natural Earth 110m vector land masses + Caspian Sea cutout
    final mesh = WorldVectorMesh.instance;
    final landFill = Paint()
      ..color = const Color(0xFF1E2949)
      ..style = PaintingStyle.fill;
    final landStroke = Paint()
      ..color = const Color(0xFF4C5E91)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeJoin = StrokeJoin.round;

    for (final ring in mesh.landXYZ) {
      final path = clipXYZRingToGlobePath(ring, proj);
      if (path == null) continue;
      canvas.drawPath(path, landFill);
      canvas.drawPath(path, landStroke);
    }

    final lakeFill = Paint()
      ..color = const Color(0xFF0B1124)
      ..style = PaintingStyle.fill;
    for (final lake in mesh.lakeXYZ) {
      final path = clipXYZRingToGlobePath(lake, proj);
      if (path == null) continue;
      canvas.drawPath(path, lakeFill);
      canvas.drawPath(path, landStroke);
    }

    // 5. Highlighted Paran latitude parallel belt (shows diurnal band resonance)
    if (highlightedParan != null) {
      final pLat = (highlightedParan!['lat'] as num?)?.toDouble();
      if (pLat != null) {
        _paintParallelCircle(
          canvas,
          proj,
          pLat,
          Paint()
            ..color = acgColorForPlanet(
                    highlightedParan!['planetA']?.toString() ?? 'Sun')
                .withValues(alpha: 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
          dashed: true,
        );
      }
    }

    // 6. Planetary ACG lines (MC/IC/ASC/DSC)
    final hasHoverFocus = hoveredPlanet != null;
    final labelPlaced = <Rect>[];

    for (final body in curves) {
      final planet = body['planet']?.toString() ?? '';
      if (planetFilter != null && planet != planetFilter) continue;
      final baseColor = acgColorForPlanet(planet);

      for (final angle in const ['MC', 'IC', 'ASC', 'DSC']) {
        if (angleFilter != null && angleFilter != angle) continue;
        final isFocused = hoveredPlanet == planet &&
            (hoveredAngle == null || hoveredAngle == angle);
        final alpha = isFocused
            ? 1.0
            : (hasHoverFocus ? 0.28 : (angle == 'IC' || angle == 'DSC' ? 0.80 : 0.94));
        final strokeW = isFocused ? 3.2 : (angle == 'MC' || angle == 'ASC' ? 1.7 : 1.35);

        final linePaint = Paint()
          ..color = baseColor.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        final glowPaint = isFocused
            ? (Paint()
              ..color = baseColor.withValues(alpha: 0.32)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 8.0
              ..strokeCap = StrokeCap.round)
            : null;

        final segs = body[angle.toLowerCase()];
        if (segs is! List) continue;
        final dashed = angle == 'IC' || angle == 'DSC';
        Offset? labelAnchor;

        for (final seg in segs) {
          if (seg is! List || seg.length < 2) continue;
          final visibleSeg = <Offset>[];
          GlobePoint? prev;
          for (final pt in seg) {
            if (pt is! Map) continue;
            final lat = (pt['lat'] as num?)?.toDouble();
            final lon = (pt['lon'] as num?)?.toDouble();
            if (lat == null || lon == null) continue;
            final cur = proj.projectLonLat(lon, lat);
            if (prev != null) {
              if (!prev.visible && cur.visible) {
                visibleSeg.add(_limbCross(
                    cur.nx, cur.ny, cur.nz, prev.nx, prev.ny, prev.nz, proj));
                visibleSeg.add(cur.screen);
              } else if (prev.visible && cur.visible) {
                visibleSeg.add(cur.screen);
              } else if (prev.visible && !cur.visible) {
                visibleSeg.add(_limbCross(
                    prev.nx, prev.ny, prev.nz, cur.nx, cur.ny, cur.nz, proj));
                if (visibleSeg.length >= 2) {
                  _strokePolyline(canvas, visibleSeg, linePaint, glowPaint, dashed);
                  labelAnchor ??= visibleSeg[visibleSeg.length ~/ 2];
                }
                visibleSeg.clear();
              }
            } else if (cur.visible) {
              visibleSeg.add(cur.screen);
            }
            prev = cur;
          }
          if (visibleSeg.length >= 2) {
            _strokePolyline(canvas, visibleSeg, linePaint, glowPaint, dashed);
            labelAnchor ??= visibleSeg[visibleSeg.length ~/ 2];
          }
        }

        if (labelAnchor != null && (!hasHoverFocus || isFocused)) {
          _paintTag(
            canvas,
            '${acgSymbolForPlanet(planet)} $angle',
            labelAnchor,
            baseColor,
            labelPlaced,
            force: isFocused || planetFilter != null,
          );
        }
      }
    }

    // 7. Sub-planetary Zenith & Nadir markers
    for (final body in curves) {
      final planet = body['planet']?.toString() ?? '';
      if (planetFilter != null && planet != planetFilter) continue;
      final color = acgColorForPlanet(planet);

      final zLat = (body['zenithLat'] as num?)?.toDouble();
      final zLon = (body['zenithLon'] as num?)?.toDouble();
      if (zLat != null &&
          zLon != null &&
          (angleFilter == null || angleFilter == 'MC')) {
        final gp = proj.projectLonLat(zLon, zLat);
        if (gp.visible) {
          final isZenFocus = highlightedZenithPlanet == planet;
          canvas.drawCircle(
            gp.screen,
            isZenFocus ? 8.5 : 5.5,
            Paint()
              ..color = color.withValues(alpha: isZenFocus ? 0.35 : 0.16)
              ..style = PaintingStyle.fill,
          );
          canvas.drawCircle(
            gp.screen,
            isZenFocus ? 6.0 : 4.2,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4,
          );
          canvas.drawCircle(
            gp.screen,
            1.9,
            Paint()..color = const Color(0xFFFFFFFF),
          );
        }
      }
    }

    // 8. Spherical Paran intersections (diamonds)
    final visibleParans = filterVisibleParans(
      parans,
      planetFilter: planetFilter,
      angleFilter: angleFilter,
      zoom: zoom,
    );
    for (final p in visibleParans) {
      final lat = (p['lat'] as num?)?.toDouble();
      final lon = (p['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final gp = proj.projectLonLat(lon, lat);
      if (!gp.visible) continue;
      final pa = p['planetA']?.toString() ?? 'Sun';
      final isHighlighted = identical(p, highlightedParan) ||
          (highlightedParan != null &&
              highlightedParan!['planetA'] == p['planetA'] &&
              highlightedParan!['angleA'] == p['angleA'] &&
              highlightedParan!['planetB'] == p['planetB'] &&
              highlightedParan!['angleB'] == p['angleB']);
      final col = acgColorForPlanet(pa);
      final r = isHighlighted ? 6.2 : 3.6;
      final dPath = Path()
        ..moveTo(gp.screen.dx, gp.screen.dy - r)
        ..lineTo(gp.screen.dx + r, gp.screen.dy)
        ..lineTo(gp.screen.dx, gp.screen.dy + r)
        ..lineTo(gp.screen.dx - r, gp.screen.dy)
        ..close();
      if (isHighlighted) {
        canvas.drawCircle(
          gp.screen,
          10.5,
          Paint()..color = col.withValues(alpha: 0.28),
        );
      }
      canvas.drawPath(
        dPath,
        Paint()
          ..color = isHighlighted ? Colors.white : col.withValues(alpha: 0.85)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        dPath,
        Paint()
          ..color = AppTheme.background
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    // 9. City markers
    for (final c in cities) {
      final lat = (c['lat'] as num?)?.toDouble();
      final lon = (c['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final planet = c['planet']?.toString() ?? '';
      final angle = c['angle']?.toString() ?? '';
      if (planetFilter != null && planet != planetFilter) continue;
      if (angleFilter != null && angle != angleFilter) continue;

      final gp = proj.projectLonLat(lon, lat);
      if (!gp.visible) continue;

      final color = acgColorForPlanet(planet);
      final isSelected = selectedCity != null &&
          selectedCity!['city'] == c['city'] &&
          selectedCity!['planet'] == planet &&
          selectedCity!['angle'] == angle;

      if (isSelected) {
        canvas.drawCircle(
          gp.screen,
          9.5,
          Paint()..color = color.withValues(alpha: 0.32),
        );
      }
      canvas.drawCircle(
        gp.screen,
        isSelected ? 5.2 : 3.7,
        Paint()..color = isSelected ? Colors.white : color,
      );
      canvas.drawCircle(
        gp.screen,
        isSelected ? 5.2 : 3.7,
        Paint()
          ..color = AppTheme.background
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );

      final name = c['city']?.toString() ?? '';
      if (name.isNotEmpty) {
        _paintTag(
          canvas,
          name,
          gp.screen + const Offset(6, -6),
          isSelected ? Colors.white : AppTheme.text,
          labelPlaced,
          force: isSelected,
          fontSize: isSelected ? 10.0 : 8.5,
        );
      }
    }

    // 10. Birth location reticle
    if (birthLat != null && birthLon != null) {
      final gp = proj.projectLonLat(birthLon!, birthLat!);
      if (gp.visible) {
        final pinPaint = Paint()
          ..color = AppTheme.secondary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6;
        canvas.drawCircle(gp.screen, 7.5, pinPaint);
        canvas.drawLine(gp.screen - const Offset(10, 0),
            gp.screen + const Offset(10, 0), pinPaint);
        canvas.drawLine(gp.screen - const Offset(0, 10),
            gp.screen + const Offset(0, 10), pinPaint);
        canvas.drawCircle(
          gp.screen,
          2.6,
          Paint()..color = Colors.white,
        );
      }
    }

    // 11. Limb specular rim & crisp sphere border
    canvas.drawCircle(
      proj.centerPx,
      proj.radiusPx,
      Paint()
        ..shader = ui.Gradient.radial(
          proj.centerPx,
          proj.radiusPx,
          [
            Colors.transparent,
            Colors.transparent,
            AppTheme.secondary.withValues(alpha: 0.18),
          ],
          const [0.0, 0.86, 1.0],
        ),
    );

    canvas.restore();

    canvas.drawCircle(
      proj.centerPx,
      proj.radiusPx,
      Paint()
        ..color = AppTheme.secondary.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25,
    );
  }

  void _paintSphericalGraticule(Canvas canvas, GlobeProjection proj) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    final eqPaint = Paint()
      ..color = AppTheme.secondary.withValues(alpha: 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    final tropicPaint = Paint()
      ..color = AppTheme.primary.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    for (int lat = -60; lat <= 60; lat += 30) {
      _paintParallelCircle(
          canvas, proj, lat.toDouble(), lat == 0 ? eqPaint : gridPaint);
    }
    _paintParallelCircle(canvas, proj, 23.436, tropicPaint, dashed: true);
    _paintParallelCircle(canvas, proj, -23.436, tropicPaint, dashed: true);

    for (int lon = -180; lon < 180; lon += 30) {
      final paint = lon == 0
          ? (Paint()
            ..color = AppTheme.secondary.withValues(alpha: 0.16)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.85)
          : gridPaint;
      final path = Path();
      bool started = false;
      for (int lat = -90; lat <= 90; lat += 4) {
        final gp = proj.projectLonLat(lon.toDouble(), lat.toDouble());
        if (gp.visible) {
          if (!started) {
            path.moveTo(gp.screen.dx, gp.screen.dy);
            started = true;
          } else {
            path.lineTo(gp.screen.dx, gp.screen.dy);
          }
        } else {
          started = false;
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  void _paintParallelCircle(
    Canvas canvas,
    GlobeProjection proj,
    double latDeg,
    Paint paint, {
    bool dashed = false,
  }) {
    final pts = <Offset>[];
    for (int lon = -180; lon <= 180; lon += 3) {
      final gp = proj.projectLonLat(lon.toDouble(), latDeg);
      if (gp.visible) {
        pts.add(gp.screen);
      } else {
        if (pts.length >= 2) {
          _strokePolyline(canvas, pts, paint, null, dashed);
        }
        pts.clear();
      }
    }
    if (pts.length >= 2) {
      _strokePolyline(canvas, pts, paint, null, dashed);
    }
  }

  void _strokePolyline(
    Canvas canvas,
    List<Offset> pts,
    Paint paint,
    Paint? glow,
    bool dashed,
  ) {
    final path = Path();
    if (!dashed) {
      path.moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
    } else {
      for (int i = 0; i < pts.length - 1; i++) {
        if (i.isEven) {
          path.moveTo(pts[i].dx, pts[i].dy);
          path.lineTo(pts[i + 1].dx, pts[i + 1].dy);
        }
      }
    }
    if (glow != null) canvas.drawPath(path, glow);
    canvas.drawPath(path, paint);
  }

  void _paintTag(
    Canvas canvas,
    String text,
    Offset pos,
    Color color,
    List<Rect> placed, {
    bool force = false,
    double fontSize = 9.0,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color.withValues(alpha: 0.95),
          fontSize: fontSize,
          fontFamily: 'AstroSymbols',
          fontWeight: FontWeight.w700,
          shadows: const [
            Shadow(color: Color(0xFF060914), blurRadius: 3),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = Rect.fromLTWH(pos.dx, pos.dy, tp.width + 4, tp.height + 2);
    if (!force && placed.any((r) => r.overlaps(rect))) {
      return;
    }
    placed.add(rect);
    tp.paint(canvas, pos);
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
        final hemiLon = centerLonDeg >= 0
            ? '${centerLonDeg.toStringAsFixed(1)} degrees East'
            : '${(-centerLonDeg).toStringAsFixed(1)} degrees West';
        final hemiLat = centerLatDeg >= 0
            ? '${centerLatDeg.toStringAsFixed(1)} degrees North'
            : '${(-centerLatDeg).toStringAsFixed(1)} degrees South';
        return [
          CustomPainterSemantics(
            rect: Offset.zero & size,
            properties: SemanticsProperties(
              label:
                  'Astrocartography 3D globe centered near $hemiLat, $hemiLon, displaying ${curves.length} planetary line sets and ${parans.length} parans.',
              textDirection: TextDirection.ltr,
            ),
          ),
        ];
      };

  @override
  bool shouldRepaint(covariant AcgGlobePainter old) =>
      old.centerLonDeg != centerLonDeg ||
      old.centerLatDeg != centerLatDeg ||
      old.zoom != zoom ||
      old.curves != curves ||
      old.cities != cities ||
      old.parans != parans ||
      old.planetFilter != planetFilter ||
      old.angleFilter != angleFilter ||
      old.selectedCity != selectedCity ||
      old.birthLat != birthLat ||
      old.birthLon != birthLon ||
      old.hoveredPlanet != hoveredPlanet ||
      old.hoveredAngle != hoveredAngle ||
      old.highlightedParan != highlightedParan ||
      old.highlightedZenithPlanet != highlightedZenithPlanet ||
      old.themeToken != themeToken;
}
