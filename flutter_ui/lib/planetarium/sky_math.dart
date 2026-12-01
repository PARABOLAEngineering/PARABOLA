import 'dart:math' as math;
import 'dart:typed_data';

import 'planetarium_scene.dart';

const double _d2r = math.pi / 180.0;
const double _r2d = 180.0 / math.pi;

/// Earth's rotation relative to the stars, degrees of sidereal time per UT day.
const double siderealDegPerDay = 360.98564736629;

/// General precession in ecliptic longitude, degrees per Julian year (IAU 2006).
const double precessionDegPerYear = 50.2879 / 3600.0;

double norm360(double d) => ((d % 360.0) + 360.0) % 360.0;

({double ra, double dec}) eclToEq(double lonDeg, double latDeg, double oblDeg) {
  final l = lonDeg * _d2r, b = latDeg * _d2r, e = oblDeg * _d2r;
  final ra = math.atan2(
      math.sin(l) * math.cos(e) - math.tan(b) * math.sin(e), math.cos(l));
  final dec = math.asin((math.sin(b) * math.cos(e) +
          math.cos(b) * math.sin(e) * math.sin(l))
      .clamp(-1.0, 1.0));
  return (ra: norm360(ra * _r2d), dec: dec * _r2d);
}

/// Azimuth from north through east, altitude above the horizon.
({double az, double alt}) eqToHorizon(
    double raDeg, double decDeg, double lstDeg, double latDeg) {
  final ha = (lstDeg - raDeg) * _d2r;
  final dec = decDeg * _d2r;
  final lat = latDeg * _d2r;
  final sinAlt = math.sin(dec) * math.sin(lat) +
      math.cos(dec) * math.cos(lat) * math.cos(ha);
  final y = -math.cos(dec) * math.sin(ha);
  final x = math.sin(dec) * math.cos(lat) -
      math.cos(dec) * math.sin(lat) * math.cos(ha);
  return (
    az: norm360(math.atan2(y, x) * _r2d),
    alt: math.asin(sinAlt.clamp(-1.0, 1.0)) * _r2d,
  );
}

/// `asc_from_tan_phi_d`; proven to lie on the horizon in formal/ParabolaFormal/Houses.lean.
double ascendantDeg(double armcDeg, double latDeg, double oblDeg) {
  final a = armcDeg * _d2r, f = latDeg * _d2r, e = oblDeg * _d2r;
  return norm360(math.atan2(math.cos(a),
          -(math.sin(a) * math.cos(e) + math.tan(f) * math.sin(e))) *
      _r2d);
}

double midheavenDeg(double armcDeg, double oblDeg) {
  final a = armcDeg * _d2r, e = oblDeg * _d2r;
  return norm360(math.atan2(math.sin(a), math.cos(a) * math.cos(e)) * _r2d);
}

/// The Vertex is the Ascendant of the co-latitude, seen from the opposite meridian.
double vertexDeg(double armcDeg, double latDeg, double oblDeg) =>
    ascendantDeg(armcDeg + 180.0, latDeg >= 0 ? 90.0 - latDeg : -90.0 - latDeg,
        oblDeg);

/// Position of the natal sky among today's stars: shift a tropical longitude of
/// date at [fromJd] to the equinox of date at [toJd].
double precessLon(double lonDeg, double fromJd, double toJd) =>
    norm360(lonDeg + precessionDegPerYear * (toJd - fromJd) / 365.25);

/// The moment at progress [s] (0..1) of a passage from [fromJd] to [toJd].
/// Every sample is a real instant: whole sidereal days are stepped so the stars
/// hold still while the planets travel, and only the leftover fraction of a day
/// turns the sky.
double strobeJd(double fromJd, double toJd, double s) {
  const sidPerSolar = siderealDegPerDay / 360.0;
  final d = toJd - fromJd;
  final turns = (d * sidPerSolar).truncateToDouble();
  final rest = d - turns / sidPerSolar;
  return fromJd + (turns * s).roundToDouble() / sidPerSolar + rest * s;
}

class SkyLot {
  final String id;
  final String name;
  final double lon;
  const SkyLot(this.id, this.name, this.lon);
}

/// The seven Hermetic lots (Paulus/Valens), reversed by night exactly as the
/// core's `arabic_parts.rs` catalogue does.
List<SkyLot> hermeticLots({
  required double asc,
  required Map<String, double> lon,
  required bool isDay,
}) {
  double? g(String n) => lon[n];
  final sun = g('Sun'), moon = g('Moon');
  if (sun == null || moon == null) return const [];
  double arc(double a, double b) => norm360(asc + a - b);
  final fortune = isDay ? arc(moon, sun) : arc(sun, moon);
  final spirit = isDay ? arc(sun, moon) : arc(moon, sun);
  final out = <SkyLot>[
    SkyLot('fortune', 'Fortune', fortune),
    SkyLot('spirit', 'Spirit', spirit),
  ];
  void add(String id, String name, String body, double base) {
    final b = g(body);
    if (b == null) return;
    out.add(SkyLot(id, name, isDay ? arc(b, base) : arc(base, b)));
  }

  add('eros_hermetic', 'Eros', 'Venus', spirit);
  add('victory_hermetic', 'Victory', 'Jupiter', spirit);
  // Necessity, Courage and Nemesis run from Fortune to the body by day.
  void addFrom(String id, String name, String body) {
    final b = g(body);
    if (b == null) return;
    out.add(SkyLot(id, name, isDay ? arc(fortune, b) : arc(b, fortune)));
  }

  addFrom('necessity_hermetic', 'Necessity', 'Mercury');
  addFrom('courage_hermetic', 'Courage', 'Mars');
  addFrom('nemesis_hermetic', 'Nemesis', 'Saturn');
  return out;
}

/// Winds a keyframe [PlanetariumScene] through diurnal motion without touching
/// the native core: every star, body and ecliptic sample is rotated by the
/// change in sidereal time in one pass over typed arrays. Bodies also drift
/// along the ecliptic at their keyframe speed, so the Moon does not stall
/// between keyframes.
class DiurnalSky {
  final PlanetariumScene key;
  late final Float64List _ra;
  late final Float64List _dec;
  late final double _ascFix;
  late final double _vxFix;
  late final bool _wholeSign;

  DiurnalSky(this.key) {
    final curves = [
      ...key.eclipticPoints,
      ...key.eclipticNorthPoints,
      ...key.eclipticSouthPoints,
    ];
    final n = key.stars.length + curves.length;
    _ra = Float64List(n);
    _dec = Float64List(n);
    var i = 0;
    for (final s in key.stars) {
      _ra[i] = s.raDeg;
      _dec[i++] = s.decDeg;
    }
    for (final p in curves) {
      _ra[i] = p.raDeg;
      _dec[i++] = p.decDeg;
    }
    final armc = key.armc ?? key.lstDeg;
    // Inside the polar circles the core flips the Ascendant to the rising
    // intersection; carry the same 0/180 offset through the winding.
    double fix(double? core, double raw) => core == null
        ? 0.0
        : (norm360(core - raw + 90.0) >= 180.0 ? 180.0 : 0.0);
    _ascFix = fix(key.asc, ascendantDeg(armc, key.lat, key.trueObliquityDeg));
    _vxFix = fix(key.vertex, vertexDeg(armc, key.lat, key.trueObliquityDeg));
    _wholeSign = key.cusps.length >= 13 &&
        key.cusps.skip(1).every((c) => (c % 30.0).abs() < 1e-6 || (30.0 - c % 30.0) < 1e-6);
  }

  double lstAt(double jdUt) =>
      norm360(key.lstDeg + siderealDegPerDay * (jdUt - key.jdUt));

  PlanetariumScene at(double jdUt) {
    final dt = jdUt - key.jdUt;
    final lst = lstAt(jdUt);
    final gst = norm360(key.gstDeg + siderealDegPerDay * dt);
    final obl = key.trueObliquityDeg;

    final bodies = <PlanetariumBodyData>[];
    for (final b in key.bodies) {
      if (b.id == 14) {
        bodies.add(b);
        continue;
      }
      // Keep the keyframe's apparent/topocentric offset so motion is continuous.
      final k = eclToEq(b.eclLon, b.eclLat, obl);
      final lon = norm360(b.eclLon + b.speedLon * dt);
      final e = eclToEq(lon, b.eclLat, obl);
      final ra = norm360(e.ra + (b.raDeg - k.ra));
      final dec = e.dec + (b.decDeg - k.dec);
      final h = eqToHorizon(ra, dec, lst, key.lat);
      bodies.add(b.moved(eclLon: lon, raDeg: ra, decDeg: dec, azimuthDeg: h.az, altitudeDeg: h.alt));
    }

    final n = _ra.length;
    final az = Float64List(n), alt = Float64List(n);
    final sinLat = math.sin(key.lat * _d2r), cosLat = math.cos(key.lat * _d2r);
    for (var i = 0; i < n; i++) {
      final ha = (lst - _ra[i]) * _d2r;
      final d = _dec[i] * _d2r;
      final sd = math.sin(d), cd = math.cos(d), ch = math.cos(ha);
      alt[i] = math.asin((sd * sinLat + cd * cosLat * ch).clamp(-1.0, 1.0)) * _r2d;
      az[i] = norm360(math.atan2(-cd * math.sin(ha), sd * cosLat - cd * sinLat * ch) * _r2d);
    }
    var i = 0;
    final stars = [
      for (final s in key.stars) s.withHorizon(az[i], alt[i++]),
    ];
    List<SkyCurvePointData> curve(List<SkyCurvePointData> src) =>
        [for (final p in src) p.withHorizon(az[i], alt[i++])];
    final ecl = curve(key.eclipticPoints);
    final eclN = curve(key.eclipticNorthPoints);
    final eclS = curve(key.eclipticSouthPoints);

    double? asc, mc, vx;
    var cusps = key.cusps;
    if (key.hasObserver && key.asc != null) {
      asc = norm360(ascendantDeg(lst, key.lat, obl) + _ascFix);
      mc = midheavenDeg(lst, obl);
      vx = key.vertex == null ? null : norm360(vertexDeg(lst, key.lat, obl) + _vxFix);
      if (_wholeSign) {
        final first = (asc / 30.0).floor() * 30.0;
        cusps = [0.0, for (var h = 0; h < 12; h++) norm360(first + 30.0 * h)];
      }
    }
    final sun = bodies.where((b) => b.id == 0);

    return key.copyWith(
      jdUt: jdUt,
      gstDeg: gst,
      lstDeg: lst,
      armc: key.hasObserver ? lst : null,
      sunAltitudeDeg: sun.isEmpty ? key.sunAltitudeDeg : sun.first.altitudeDeg,
      asc: asc,
      mc: mc,
      vertex: vx,
      cusps: cusps,
      bodies: bodies,
      stars: stars,
      eclipticPoints: ecl,
      eclipticNorthPoints: eclN,
      eclipticSouthPoints: eclS,
    );
  }
}

/// Lots for the scene's own moment: sect from the Sun's altitude, the core's
/// default `horizon` boundary.
List<SkyLot> sceneLots(PlanetariumScene s) {
  final asc = s.asc;
  if (asc == null) return const [];
  final lon = {for (final b in s.bodies) b.name: b.eclLon};
  return hermeticLots(asc: asc, lon: lon, isDay: s.sunAltitudeDeg >= 0.0);
}
