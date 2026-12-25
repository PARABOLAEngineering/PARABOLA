// The core's `ActualSkyFrame`: everything in ecliptic-of-date degrees.
import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/locale_format.dart';
import '../utils/astro_symbols.dart' show appL10n;

double _d(Object? v) => (v as num?)?.toDouble() ?? 0.0;

class SkyConstellation {
  final String abbr;
  final String name;
  const SkyConstellation(this.abbr, this.name);

  static SkyConstellation? fromWire(Object? j) => j is Map
      ? SkyConstellation('${j['abbr'] ?? ''}', '${j['name'] ?? j['abbr'] ?? ''}')
      : null;
}

/// One constellation of the ecliptic, from [start] to [end] degrees of longitude.
class EclipticSpan {
  final String abbr, name;
  final double start, end;
  const EclipticSpan(this.abbr, this.name, this.start, this.end);

  double get width => (end - start) % 360;
  bool holds(double lon) => (lon - start) % 360 < width;
}

/// Spans from the core's `ecliptic` list, which gives only where each one starts.
List<EclipticSpan>? eclipticSpansFromWire(Object? raw) {
  final l = (raw as List? ?? const []).whereType<Map>().toList();
  if (l.length < 2) return null;
  return [
    for (var i = 0; i < l.length; i++)
      EclipticSpan('${l[i]['abbr']}', '${l[i]['name']}', _d(l[i]['startLon']), _d(l[(i + 1) % l.length]['startLon'])),
  ];
}

(int, List<EclipticSpan>)? _lastRing;

/// The thirteen constellations a wheel of the actual sky is ringed with at [jdUt]; null without the
/// engine. One year is kept: precession moves the borders 50″ in that time.
List<EclipticSpan>? constellationRing(double jdUt) {
  final year = jdUt ~/ 365.25;
  if (_lastRing?.$1 == year) return _lastRing!.$2;
  if (!ParabolaBridge.isAvailable) return null;
  try {
    final spans = eclipticSpansFromWire(
        ParabolaBridge().getActualSkyFrame(jdUt: jdUt, bodyIds: const [], bodiesOnly: true)?['ecliptic']);
    if (spans != null) _lastRing = (year, spans);
    return spans;
  } catch (_) {
    return null;
  }
}

class ActualSkyBody {
  final int id;
  final String name;
  final double lon, lat, ra, dec, speedLon;
  final SkyConstellation constellation;
  final double boundaryDistDeg;
  final SkyConstellation? nearestNeighbour;

  const ActualSkyBody({
    required this.id,
    required this.name,
    required this.lon,
    required this.lat,
    required this.ra,
    required this.dec,
    required this.speedLon,
    required this.constellation,
    required this.boundaryDistDeg,
    this.nearestNeighbour,
  });

  bool get nearBoundary => nearestNeighbour != null && boundaryDistDeg < 0.5;

  /// "Mars in Ophiuchus, 1.2 degrees from the Scorpius boundary".
  String get spokenSummary {
    final l = appL10n();
    final n = nearestNeighbour;
    final base = l.skyBodyIn(localizeAstroName(l, name), constellation.name);
    if (n == null) return base;
    return l.skySpokenBoundary(base, formatDecimal(boundaryDistDeg, 1), n.name);
  }

  factory ActualSkyBody.fromWire(Map j) => ActualSkyBody(
        id: (j['id'] as num?)?.toInt() ?? -1,
        name: '${j['name'] ?? ''}',
        lon: _d(j['lon']),
        lat: _d(j['lat']),
        ra: _d(j['ra']),
        dec: _d(j['dec']),
        speedLon: _d(j['speedLon']),
        constellation: SkyConstellation.fromWire(j['constellation']) ??
            const SkyConstellation('', 'unknown'),
        boundaryDistDeg: _d(j['boundaryDistDeg']),
        nearestNeighbour: SkyConstellation.fromWire(j['nearestNeighbour']),
      );
}

class ActualSkyStar {
  final String key, name, con;
  final double lon, lat, mag, ra, dec;

  /// In the fixed-star catalogue: named on the strip, with an article of its own.
  final bool catalogue;
  const ActualSkyStar(this.key, this.name, this.con, this.lon, this.lat, this.mag,
      {this.ra = 0, this.dec = 0, this.catalogue = false});
}

class ActualSkyLabel {
  final String abbr, name;
  final double lon, lat;
  const ActualSkyLabel(this.abbr, this.name, this.lon, this.lat);
}

/// A boundary between constellations [a] and [b], as [lon, lat] points.
class ActualSkyBoundary {
  final String a, b;
  final List<List<double>> points;
  const ActualSkyBoundary(this.a, this.b, this.points);
}

/// Figure lines of one constellation, each [lon1, lat1, lon2, lat2].
class ActualSkyFigure {
  final String abbr;
  final List<List<double>> segments;
  const ActualSkyFigure(this.abbr, this.segments);
}

class ActualSkyFrame {
  final double jdUt;
  final bool topocentric;
  final double bandDeg;
  final List<ActualSkyBody> bodies;
  final List<ActualSkyStar> stars;
  final List<ActualSkyBoundary> boundaries;
  final List<ActualSkyLabel> labels;
  final List<ActualSkyFigure> figures;

  const ActualSkyFrame({
    required this.jdUt,
    required this.topocentric,
    required this.bandDeg,
    required this.bodies,
    required this.stars,
    required this.boundaries,
    required this.labels,
    required this.figures,
  });

  static List<double> _nums(Object? v) =>
      v is List ? v.map(_d).toList() : const <double>[];

  /// [backdrop] lends its stars, boundaries, labels and figures when [j] holds only bodies.
  factory ActualSkyFrame.fromWire(Map<String, dynamic> j, {ActualSkyFrame? backdrop}) {
    List<Map> maps(String k) => ((j[k] as List?) ?? const []).whereType<Map>().toList();
    return ActualSkyFrame(
      jdUt: _d(j['jdUt']),
      topocentric: j['topocentric'] == true,
      bandDeg: (j['bandDeg'] as num?)?.toDouble() ?? 30.0,
      bodies: maps('bodies').map(ActualSkyBody.fromWire).toList(),
      stars: backdrop?.stars ?? maps('stars')
          .map((s) => ActualSkyStar('${s['key'] ?? ''}', '${s['name'] ?? ''}',
              '${s['con'] ?? ''}', _d(s['lon']), _d(s['lat']), _d(s['mag']),
              ra: _d(s['ra']), dec: _d(s['dec']), catalogue: s['catalogue'] == true))
          .toList(),
      boundaries: backdrop?.boundaries ?? maps('boundaries')
          .map((b) => ActualSkyBoundary(
              '${b['a'] ?? ''}',
              '${b['b'] ?? ''}',
              ((b['points'] as List?) ?? const [])
                  .map(_nums)
                  .where((p) => p.length >= 2)
                  .toList()))
          .toList(),
      labels: backdrop?.labels ?? maps('labels')
          .map((l) => ActualSkyLabel('${l['abbr'] ?? ''}',
              '${l['name'] ?? l['abbr'] ?? ''}', _d(l['lon']), _d(l['lat'])))
          .toList(),
      figures: backdrop?.figures ?? maps('figures')
          .map((f) => ActualSkyFigure(
              '${f['abbr'] ?? ''}',
              ((f['segments'] as List?) ?? const [])
                  .map(_nums)
                  .where((s) => s.length >= 4)
                  .toList()))
          .toList(),
    );
  }
}
