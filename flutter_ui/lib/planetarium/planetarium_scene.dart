import 'dart:math' as math;
import 'dart:ui';

import '../ffi_bridge.dart';

enum PlanetariumMode { nightSky, solarSystem, arSky }

class HorizonSceneryData {
  final String archetype;
  final String archetypeLabel;
  final String nearestCityName;
  final String nearestCityAdmin1;
  final String nearestCityCountry;
  final double distanceKm;
  final int population;
  final int estimatedElevationM;
  final int reliefProminenceM;
  final double dominantRidgeAzDeg;
  final List<double> silhouetteAltDeg; // 144 samples at 2.5 deg steps

  const HorizonSceneryData({
    required this.archetype,
    required this.archetypeLabel,
    required this.nearestCityName,
    required this.nearestCityAdmin1,
    required this.nearestCityCountry,
    required this.distanceKm,
    required this.population,
    required this.estimatedElevationM,
    required this.reliefProminenceM,
    required this.dominantRidgeAzDeg,
    required this.silhouetteAltDeg,
  });

  factory HorizonSceneryData.calmValley() {
    final profile = List<double>.generate(144, (k) {
      final rad = (k * 2.5) * math.pi / 180.0;
      return 1.4 + 1.2 * math.sin(rad * 2.0 + 0.5).abs() + 0.4 * math.cos(rad * 5.0).abs();
    });
    return HorizonSceneryData(
      archetype: 'countryside_woodland',
      archetypeLabel: 'Pastoral Countryside & Woodland',
      nearestCityName: 'Observatory Ridge',
      nearestCityAdmin1: '',
      nearestCityCountry: '',
      distanceKm: 12.0,
      population: 12000,
      estimatedElevationM: 180,
      reliefProminenceM: 140,
      dominantRidgeAzDeg: 270.0,
      silhouetteAltDeg: profile,
    );
  }

  factory HorizonSceneryData.fromJson(Map<String, dynamic> j) {
    final rawSil = ((j['silhouetteAltDeg'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();
    return HorizonSceneryData(
      archetype: (j['archetype'] as String?) ?? 'countryside_woodland',
      archetypeLabel:
          (j['archetypeLabel'] as String?) ?? 'Pastoral Countryside & Woodland',
      nearestCityName: (j['nearestCityName'] as String?) ?? '',
      nearestCityAdmin1: (j['nearestCityAdmin1'] as String?) ?? '',
      nearestCityCountry: (j['nearestCityCountry'] as String?) ?? '',
      distanceKm: (j['distanceKm'] as num?)?.toDouble() ?? 0.0,
      population: (j['population'] as num?)?.toInt() ?? 0,
      estimatedElevationM: (j['estimatedElevationM'] as num?)?.toInt() ?? 0,
      reliefProminenceM: (j['reliefProminenceM'] as num?)?.toInt() ?? 0,
      dominantRidgeAzDeg:
          (j['dominantRidgeAzDeg'] as num?)?.toDouble() ?? 180.0,
      silhouetteAltDeg: rawSil.isNotEmpty
          ? rawSil
          : HorizonSceneryData.calmValley().silhouetteAltDeg,
    );
  }

  Map<String, dynamic> toJson() => {
        'archetype': archetype,
        'archetypeLabel': archetypeLabel,
        'nearestCityName': nearestCityName,
        'nearestCityAdmin1': nearestCityAdmin1,
        'nearestCityCountry': nearestCityCountry,
        'distanceKm': distanceKm,
        'population': population,
        'estimatedElevationM': estimatedElevationM,
        'reliefProminenceM': reliefProminenceM,
        'dominantRidgeAzDeg': dominantRidgeAzDeg,
        'silhouetteAltDeg': silhouetteAltDeg,
      };

  double horizonAltAtAzimuth(double azDeg) {
    if (silhouetteAltDeg.isEmpty) return 0.0;
    final n = silhouetteAltDeg.length;
    final norm = ((azDeg % 360.0) + 360.0) % 360.0;
    final pos = norm * n / 360.0;
    final i0 = pos.floor() % n;
    final i1 = (i0 + 1) % n;
    final frac = pos - pos.floor();
    return silhouetteAltDeg[i0] * (1.0 - frac) + silhouetteAltDeg[i1] * frac;
  }
}

class PlanetariumBodyData {
  final int id;
  final String name;
  final double eclLon;
  final double eclLat;
  final double distAu;
  final double speedLon;
  final bool isRetrograde;
  final int signIndex;
  final String signName;
  final double raDeg;
  final double decDeg;
  final double azimuthDeg;
  final double altitudeDeg;
  final double phaseFraction;
  final double visualMag;
  final double helioXAu;
  final double helioYAu;
  final double helioZAu;
  final bool hasHelioOrbit;
  final List<List<double>> orbitXyz;

  const PlanetariumBodyData({
    required this.id,
    required this.name,
    required this.eclLon,
    required this.eclLat,
    required this.distAu,
    required this.speedLon,
    required this.isRetrograde,
    required this.signIndex,
    required this.signName,
    required this.raDeg,
    required this.decDeg,
    required this.azimuthDeg,
    required this.altitudeDeg,
    required this.phaseFraction,
    required this.visualMag,
    required this.helioXAu,
    required this.helioYAu,
    required this.helioZAu,
    required this.hasHelioOrbit,
    required this.orbitXyz,
  });

  factory PlanetariumBodyData.fromJson(Map<String, dynamic> j) {
    final rawOrbit = (j['orbitXyz'] as List?) ?? const [];
    final orbit = rawOrbit
        .map((pt) => (pt as List).map((v) => (v as num).toDouble()).toList())
        .where((pt) => pt.length >= 3)
        .toList();

    return PlanetariumBodyData(
      id: (j['id'] as num?)?.toInt() ?? 0,
      name: (j['name'] as String?) ?? 'Body',
      eclLon: (j['eclLon'] as num?)?.toDouble() ?? 0.0,
      eclLat: (j['eclLat'] as num?)?.toDouble() ?? 0.0,
      distAu: (j['distAu'] as num?)?.toDouble() ?? 1.0,
      speedLon: (j['speedLon'] as num?)?.toDouble() ?? 0.0,
      isRetrograde: j['isRetrograde'] == true,
      signIndex: (j['signIndex'] as num?)?.toInt() ?? 0,
      signName: (j['signName'] as String?) ?? '',
      raDeg: (j['raDeg'] as num?)?.toDouble() ?? 0.0,
      decDeg: (j['decDeg'] as num?)?.toDouble() ?? 0.0,
      azimuthDeg: (j['azimuthDeg'] as num?)?.toDouble() ?? 180.0,
      altitudeDeg: (j['altitudeDeg'] as num?)?.toDouble() ?? 0.0,
      phaseFraction: (j['phaseFraction'] as num?)?.toDouble() ?? 1.0,
      visualMag: (j['visualMag'] as num?)?.toDouble() ?? 0.0,
      helioXAu: (j['helioXAu'] as num?)?.toDouble() ?? 0.0,
      helioYAu: (j['helioYAu'] as num?)?.toDouble() ?? 0.0,
      helioZAu: (j['helioZAu'] as num?)?.toDouble() ?? 0.0,
      hasHelioOrbit: j['hasHelioOrbit'] == true,
      orbitXyz: orbit,
    );
  }

  PlanetariumBodyData moved({
    required double eclLon,
    required double raDeg,
    required double decDeg,
    required double azimuthDeg,
    required double altitudeDeg,
  }) =>
      PlanetariumBodyData(
        id: id,
        name: name,
        eclLon: eclLon,
        eclLat: eclLat,
        distAu: distAu,
        speedLon: speedLon,
        isRetrograde: isRetrograde,
        signIndex: (eclLon ~/ 30.0) % 12,
        signName: signIndex == (eclLon ~/ 30.0) % 12 ? signName : kSignNames[(eclLon ~/ 30.0) % 12],
        raDeg: raDeg,
        decDeg: decDeg,
        azimuthDeg: azimuthDeg,
        altitudeDeg: altitudeDeg,
        phaseFraction: phaseFraction,
        visualMag: visualMag,
        helioXAu: helioXAu,
        helioYAu: helioYAu,
        helioZAu: helioZAu,
        hasHelioOrbit: hasHelioOrbit,
        orbitXyz: orbitXyz,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'eclLon': eclLon,
        'eclLat': eclLat,
        'distAu': distAu,
        'speedLon': speedLon,
        'isRetrograde': isRetrograde,
        'signIndex': signIndex,
        'signName': signName,
        'raDeg': raDeg,
        'decDeg': decDeg,
        'azimuthDeg': azimuthDeg,
        'altitudeDeg': altitudeDeg,
        'phaseFraction': phaseFraction,
        'visualMag': visualMag,
        'helioXAu': helioXAu,
        'helioYAu': helioYAu,
        'helioZAu': helioZAu,
        'hasHelioOrbit': hasHelioOrbit,
        'orbitXyz': orbitXyz,
      };
}

class PlanetariumStarData {
  final String id;
  final String name;
  final String constellation;
  final double mag;
  final double bv;
  final double raDeg;
  final double decDeg;
  final double azimuthDeg;
  final double altitudeDeg;

  const PlanetariumStarData({
    required this.id,
    required this.name,
    required this.constellation,
    required this.mag,
    required this.bv,
    required this.raDeg,
    required this.decDeg,
    required this.azimuthDeg,
    required this.altitudeDeg,
  });

  factory PlanetariumStarData.fromJson(Map<String, dynamic> j) {
    return PlanetariumStarData(
      id: (j['id'] as String?) ?? '',
      name: (j['name'] as String?) ?? '',
      constellation: (j['constellation'] as String?) ?? '',
      mag: (j['mag'] as num?)?.toDouble() ?? 2.5,
      bv: (j['bv'] as num?)?.toDouble() ?? 0.4,
      raDeg: (j['raDeg'] as num?)?.toDouble() ?? 0.0,
      decDeg: (j['decDeg'] as num?)?.toDouble() ?? 0.0,
      azimuthDeg: (j['azimuthDeg'] as num?)?.toDouble() ?? 0.0,
      altitudeDeg: (j['altitudeDeg'] as num?)?.toDouble() ?? 0.0,
    );
  }

  PlanetariumStarData withHorizon(double az, double alt) => PlanetariumStarData(
        id: id,
        name: name,
        constellation: constellation,
        mag: mag,
        bv: bv,
        raDeg: raDeg,
        decDeg: decDeg,
        azimuthDeg: az,
        altitudeDeg: alt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'constellation': constellation,
        'mag': mag,
        'bv': bv,
        'raDeg': raDeg,
        'decDeg': decDeg,
        'azimuthDeg': azimuthDeg,
        'altitudeDeg': altitudeDeg,
      };
}

class ConstellationSegmentData {
  final String constellation;
  final String aId;
  final String bId;

  const ConstellationSegmentData({
    required this.constellation,
    required this.aId,
    required this.bId,
  });

  factory ConstellationSegmentData.fromJson(Map<String, dynamic> j) {
    return ConstellationSegmentData(
      constellation: (j['constellation'] as String?) ?? '',
      aId: (j['aId'] as String?) ?? '',
      bId: (j['bId'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'constellation': constellation,
        'aId': aId,
        'bId': bId,
      };
}

class SkyCurvePointData {
  final double raDeg;
  final double decDeg;
  final double azimuthDeg;
  final double altitudeDeg;
  final double eclLon;

  const SkyCurvePointData({
    required this.raDeg,
    required this.decDeg,
    required this.azimuthDeg,
    required this.altitudeDeg,
    required this.eclLon,
  });

  factory SkyCurvePointData.fromJson(Map<String, dynamic> j) {
    return SkyCurvePointData(
      raDeg: (j['raDeg'] as num?)?.toDouble() ?? 0.0,
      decDeg: (j['decDeg'] as num?)?.toDouble() ?? 0.0,
      azimuthDeg: (j['azimuthDeg'] as num?)?.toDouble() ?? 0.0,
      altitudeDeg: (j['altitudeDeg'] as num?)?.toDouble() ?? 0.0,
      eclLon: (j['eclLon'] as num?)?.toDouble() ?? 0.0,
    );
  }

  SkyCurvePointData withHorizon(double az, double alt) => SkyCurvePointData(
        raDeg: raDeg,
        decDeg: decDeg,
        azimuthDeg: az,
        altitudeDeg: alt,
        eclLon: eclLon,
      );

  Map<String, dynamic> toJson() => {
        'raDeg': raDeg,
        'decDeg': decDeg,
        'azimuthDeg': azimuthDeg,
        'altitudeDeg': altitudeDeg,
        'eclLon': eclLon,
      };
}

/// A chart frozen at its own moment, drawn over a different sky. Longitudes are
/// tropical of the chart's date; the renderer precesses them to the sky's date
/// so each natal point sits exactly where it was among the stars.
class ChartSkyOverlay {
  final String label;
  final double jdUt;
  final List<PlanetariumBodyData> bodies;
  final double? asc;
  final double? mc;
  final double? vertex;
  final List<double> cusps;

  const ChartSkyOverlay({
    required this.label,
    required this.jdUt,
    required this.bodies,
    this.asc,
    this.mc,
    this.vertex,
    this.cusps = const [],
  });

  factory ChartSkyOverlay.fromScene(PlanetariumScene s, String label) =>
      ChartSkyOverlay(
        label: label,
        jdUt: s.jdUt,
        bodies: s.bodies.where((b) => b.id != 14).toList(),
        asc: s.asc,
        mc: s.mc,
        vertex: s.vertex,
        cusps: s.cusps,
      );
}

class PlanetariumScene {
  final double jdUt;
  final bool hasObserver;
  final double lat;
  final double lon;
  final double gstDeg;
  final double lstDeg;
  final double trueObliquityDeg;
  final double sunAltitudeDeg;
  final double? asc;
  final double? mc;
  final double? armc;
  final double? vertex;
  final double ayanamsaDeg;
  final List<double> cusps;
  final List<PlanetariumBodyData> bodies;
  final List<PlanetariumStarData> stars;
  final List<ConstellationSegmentData> constellations;
  final List<SkyCurvePointData> eclipticPoints;
  final List<SkyCurvePointData> eclipticNorthPoints;
  final List<SkyCurvePointData> eclipticSouthPoints;
  final HorizonSceneryData horizonScenery;
  final ChartSkyOverlay? chartOverlay;

  PlanetariumScene({
    required this.jdUt,
    required this.hasObserver,
    required this.lat,
    required this.lon,
    required this.gstDeg,
    required this.lstDeg,
    required this.trueObliquityDeg,
    required this.sunAltitudeDeg,
    this.asc,
    this.mc,
    this.armc,
    this.vertex,
    this.ayanamsaDeg = 23.85,
    this.cusps = const [],
    this.bodies = const [],
    this.stars = const [],
    this.constellations = const [],
    this.eclipticPoints = const [],
    this.eclipticNorthPoints = const [],
    this.eclipticSouthPoints = const [],
    HorizonSceneryData? horizonScenery,
    this.chartOverlay,
  }) : horizonScenery = horizonScenery ?? HorizonSceneryData.calmValley();

  /// Angles and cusps pass through as given (null clears them), since a wound
  /// sky recomputes them; everything else defaults to this scene.
  PlanetariumScene copyWith({
    double? jdUt,
    double? gstDeg,
    double? lstDeg,
    double? sunAltitudeDeg,
    required double? asc,
    required double? mc,
    required double? armc,
    required double? vertex,
    List<double>? cusps,
    List<PlanetariumBodyData>? bodies,
    List<PlanetariumStarData>? stars,
    List<SkyCurvePointData>? eclipticPoints,
    List<SkyCurvePointData>? eclipticNorthPoints,
    List<SkyCurvePointData>? eclipticSouthPoints,
  }) =>
      PlanetariumScene(
        jdUt: jdUt ?? this.jdUt,
        hasObserver: hasObserver,
        lat: lat,
        lon: lon,
        gstDeg: gstDeg ?? this.gstDeg,
        lstDeg: lstDeg ?? this.lstDeg,
        trueObliquityDeg: trueObliquityDeg,
        sunAltitudeDeg: sunAltitudeDeg ?? this.sunAltitudeDeg,
        asc: asc,
        mc: mc,
        armc: armc,
        vertex: vertex,
        ayanamsaDeg: ayanamsaDeg,
        cusps: cusps ?? this.cusps,
        bodies: bodies ?? this.bodies,
        stars: stars ?? this.stars,
        constellations: constellations,
        eclipticPoints: eclipticPoints ?? this.eclipticPoints,
        eclipticNorthPoints: eclipticNorthPoints ?? this.eclipticNorthPoints,
        eclipticSouthPoints: eclipticSouthPoints ?? this.eclipticSouthPoints,
        horizonScenery: horizonScenery,
        chartOverlay: chartOverlay,
      );

  PlanetariumScene withOverlay(ChartSkyOverlay? overlay) => PlanetariumScene(
        jdUt: jdUt,
        hasObserver: hasObserver,
        lat: lat,
        lon: lon,
        gstDeg: gstDeg,
        lstDeg: lstDeg,
        trueObliquityDeg: trueObliquityDeg,
        sunAltitudeDeg: sunAltitudeDeg,
        asc: asc,
        mc: mc,
        armc: armc,
        vertex: vertex,
        ayanamsaDeg: ayanamsaDeg,
        cusps: cusps,
        bodies: bodies,
        stars: stars,
        constellations: constellations,
        eclipticPoints: eclipticPoints,
        eclipticNorthPoints: eclipticNorthPoints,
        eclipticSouthPoints: eclipticSouthPoints,
        horizonScenery: horizonScenery,
        chartOverlay: overlay,
      );

  double horizonAltAtAzimuth(double azDeg) =>
      hasObserver ? horizonScenery.horizonAltAtAzimuth(azDeg) : -90.0;

  factory PlanetariumScene.fromJson(Map<String, dynamic> j) {
    return PlanetariumScene(
      jdUt: (j['jdUt'] as num?)?.toDouble() ?? 2451545.0,
      hasObserver: j['hasObserver'] == true,
      lat: (j['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (j['lon'] as num?)?.toDouble() ?? 0.0,
      gstDeg: (j['gstDeg'] as num?)?.toDouble() ?? 0.0,
      lstDeg: (j['lstDeg'] as num?)?.toDouble() ?? 0.0,
      trueObliquityDeg: (j['trueObliquityDeg'] as num?)?.toDouble() ?? 23.4393,
      sunAltitudeDeg: (j['sunAltitudeDeg'] as num?)?.toDouble() ?? -20.0,
      asc: (j['asc'] as num?)?.toDouble(),
      mc: (j['mc'] as num?)?.toDouble(),
      armc: (j['armc'] as num?)?.toDouble(),
      vertex: (j['vertex'] as num?)?.toDouble(),
      ayanamsaDeg: (j['ayanamsaDeg'] as num?)?.toDouble() ?? 23.85,
      cusps: ((j['cusps'] as List?) ?? const [])
          .map((e) => (e as num).toDouble())
          .toList(),
      bodies: ((j['bodies'] as List?) ?? const [])
          .map((e) =>
              PlanetariumBodyData.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      stars: ((j['stars'] as List?) ?? const [])
          .map((e) =>
              PlanetariumStarData.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      constellations: ((j['constellations'] as List?) ?? const [])
          .map((e) => ConstellationSegmentData.fromJson(
              (e as Map).cast<String, dynamic>()))
          .toList(),
      eclipticPoints: ((j['eclipticPoints'] as List?) ?? const [])
          .map((e) =>
              SkyCurvePointData.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      eclipticNorthPoints: ((j['eclipticNorthPoints'] as List?) ?? const [])
          .map((e) =>
              SkyCurvePointData.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      eclipticSouthPoints: ((j['eclipticSouthPoints'] as List?) ?? const [])
          .map((e) =>
              SkyCurvePointData.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      horizonScenery: j['horizonScenery'] is Map
          ? HorizonSceneryData.fromJson(
              (j['horizonScenery'] as Map).cast<String, dynamic>())
          : HorizonSceneryData.calmValley(),
    );
  }

  Map<String, dynamic> toJson() => {
        'jdUt': jdUt,
        'hasObserver': hasObserver,
        'lat': lat,
        'lon': lon,
        'gstDeg': gstDeg,
        'lstDeg': lstDeg,
        'trueObliquityDeg': trueObliquityDeg,
        'sunAltitudeDeg': sunAltitudeDeg,
        if (asc != null) 'asc': asc,
        if (mc != null) 'mc': mc,
        if (armc != null) 'armc': armc,
        if (vertex != null) 'vertex': vertex,
        'ayanamsaDeg': ayanamsaDeg,
        'cusps': cusps,
        'bodies': bodies.map((b) => b.toJson()).toList(),
        'stars': stars.map((s) => s.toJson()).toList(),
        'constellations': constellations.map((c) => c.toJson()).toList(),
        'eclipticPoints': eclipticPoints.map((p) => p.toJson()).toList(),
        'eclipticNorthPoints':
            eclipticNorthPoints.map((p) => p.toJson()).toList(),
        'eclipticSouthPoints':
            eclipticSouthPoints.map((p) => p.toJson()).toList(),
        'horizonScenery': horizonScenery.toJson(),
      };

  /// Deterministic lightweight sky/solar-system scene used when FFI native
  /// library is absent in pure unit tests.
  factory PlanetariumScene.demoFallback({
    double jdUt = 2451545.0,
    bool hasObserver = true,
    double lat = 38.85,
    double lon = -77.31,
  }) {
    return PlanetariumScene(
      jdUt: jdUt,
      hasObserver: hasObserver,
      lat: lat,
      lon: lon,
      gstDeg: 280.46,
      lstDeg: 203.15,
      trueObliquityDeg: 23.4393,
      sunAltitudeDeg: -24.0,
      asc: 42.0,
      mc: 312.0,
      armc: 314.5,
      vertex: 228.0,
      cusps: List<double>.generate(13, (i) => i == 0 ? 0.0 : ((i - 1) * 30.0)),
      bodies: const [
        PlanetariumBodyData(
          id: 0,
          name: 'Sun',
          eclLon: 280.0,
          eclLat: 0.0,
          distAu: 0.983,
          speedLon: 1.019,
          isRetrograde: false,
          signIndex: 9,
          signName: 'Capricorn',
          raDeg: 281.0,
          decDeg: -23.0,
          azimuthDeg: 185.0,
          altitudeDeg: -24.0,
          phaseFraction: 1.0,
          visualMag: -26.7,
          helioXAu: 0.0,
          helioYAu: 0.0,
          helioZAu: 0.0,
          hasHelioOrbit: false,
          orbitXyz: [],
        ),
        PlanetariumBodyData(
          id: 1,
          name: 'Moon',
          eclLon: 220.0,
          eclLat: 2.1,
          distAu: 0.0026,
          speedLon: 13.1,
          isRetrograde: false,
          signIndex: 7,
          signName: 'Scorpio',
          raDeg: 218.0,
          decDeg: -13.0,
          azimuthDeg: 162.0,
          altitudeDeg: 34.0,
          phaseFraction: 0.42,
          visualMag: -10.5,
          helioXAu: 0.985,
          helioYAu: 0.172,
          helioZAu: 0.0,
          hasHelioOrbit: false,
          orbitXyz: [],
        ),
        PlanetariumBodyData(
          id: 14,
          name: 'Earth',
          eclLon: 100.0,
          eclLat: 0.0,
          distAu: 0.0,
          speedLon: 1.0,
          isRetrograde: false,
          signIndex: 3,
          signName: 'Cancer',
          raDeg: 0.0,
          decDeg: 0.0,
          azimuthDeg: 180.0,
          altitudeDeg: -90.0,
          phaseFraction: 1.0,
          visualMag: 0.0,
          helioXAu: 0.983,
          helioYAu: 0.17,
          helioZAu: 0.0,
          hasHelioOrbit: true,
          orbitXyz: [
            [1.0, 0.0, 0.0],
            [0.0, 1.0, 0.0],
            [-1.0, 0.0, 0.0],
            [0.0, -1.0, 0.0],
          ],
        ),
        PlanetariumBodyData(
          id: 4,
          name: 'Mars',
          eclLon: 325.0,
          eclLat: -1.1,
          distAu: 1.85,
          speedLon: 0.72,
          isRetrograde: false,
          signIndex: 10,
          signName: 'Aquarius',
          raDeg: 328.0,
          decDeg: -14.2,
          azimuthDeg: 210.0,
          altitudeDeg: 28.0,
          phaseFraction: 0.91,
          visualMag: 1.1,
          helioXAu: 1.12,
          helioYAu: 0.89,
          helioZAu: 0.04,
          hasHelioOrbit: true,
          orbitXyz: [
            [1.52, 0.0, 0.04],
            [0.0, 1.52, 0.0],
            [-1.52, 0.0, -0.04],
            [0.0, -1.52, 0.0],
          ],
        ),
        PlanetariumBodyData(
          id: 5,
          name: 'Jupiter',
          eclLon: 25.0,
          eclLat: -1.3,
          distAu: 4.55,
          speedLon: 0.18,
          isRetrograde: false,
          signIndex: 0,
          signName: 'Aries',
          raDeg: 24.0,
          decDeg: 8.4,
          azimuthDeg: 138.0,
          altitudeDeg: 41.0,
          phaseFraction: 0.99,
          visualMag: -2.5,
          helioXAu: 4.5,
          helioYAu: 2.2,
          helioZAu: -0.1,
          hasHelioOrbit: true,
          orbitXyz: [
            [5.2, 0.0, 0.1],
            [0.0, 5.2, 0.0],
            [-5.2, 0.0, -0.1],
            [0.0, -5.2, 0.0],
          ],
        ),
      ],
      stars: const [
        PlanetariumStarData(
          id: 'alf_cma',
          name: 'Sirius',
          constellation: 'CMa',
          mag: -1.46,
          bv: 0.0,
          raDeg: 101.29,
          decDeg: -16.72,
          azimuthDeg: 175.0,
          altitudeDeg: 33.0,
        ),
        PlanetariumStarData(
          id: 'alf_ori',
          name: 'Betelgeuse',
          constellation: 'Ori',
          mag: 0.45,
          bv: 1.85,
          raDeg: 88.79,
          decDeg: 7.41,
          azimuthDeg: 182.0,
          altitudeDeg: 52.0,
        ),
        PlanetariumStarData(
          id: 'bet_ori',
          name: 'Rigel',
          constellation: 'Ori',
          mag: 0.18,
          bv: -0.03,
          raDeg: 78.63,
          decDeg: -8.20,
          azimuthDeg: 196.0,
          altitudeDeg: 38.0,
        ),
      ],
      constellations: const [
        ConstellationSegmentData(
          constellation: 'Ori',
          aId: 'alf_ori',
          bId: 'bet_ori',
        ),
      ],
      eclipticPoints: List<SkyCurvePointData>.generate(24, (i) {
        final az = 100.0 + i * 7.0;
        return SkyCurvePointData(
          raDeg: i * 15.0,
          decDeg: 10.0,
          azimuthDeg: az % 360.0,
          altitudeDeg: 25.0 + 12.0 * math.sin(i * 0.25),
          eclLon: i * 15.0,
        );
      }),
      eclipticNorthPoints: List<SkyCurvePointData>.generate(24, (i) {
        final az = 100.0 + i * 7.0;
        return SkyCurvePointData(
          raDeg: i * 15.0,
          decDeg: 18.0,
          azimuthDeg: az % 360.0,
          altitudeDeg: 33.0 + 12.0 * math.sin(i * 0.25),
          eclLon: i * 15.0,
        );
      }),
      eclipticSouthPoints: List<SkyCurvePointData>.generate(24, (i) {
        final az = 100.0 + i * 7.0;
        return SkyCurvePointData(
          raDeg: i * 15.0,
          decDeg: 2.0,
          azimuthDeg: az % 360.0,
          altitudeDeg: 17.0 + 12.0 * math.sin(i * 0.25),
          eclLon: i * 15.0,
        );
      }),
      horizonScenery: HorizonSceneryData.calmValley(),
    );
  }
}

class PlanetariumCameraState {
  final double azimuthDeg;
  final double altitudeDeg;
  final double fovScale;
  final double orreryYawDeg;
  final double orreryPitchDeg;
  final double orreryZoom;
  final bool logDistanceScale;

  static const double defaultAltitudeDeg = 48.0;

  /// Aims high enough that the sky fills the view and the ground is a low rim;
  /// a tall phone screen has to look higher than a wide window.
  static double framingAltitudeDeg(Size view) =>
      view.height > view.width ? 66.0 : defaultAltitudeDeg;

  const PlanetariumCameraState({
    this.azimuthDeg = 180.0,
    this.altitudeDeg = defaultAltitudeDeg,
    this.fovScale = 1.0,
    this.orreryYawDeg = -35.0,
    this.orreryPitchDeg = 28.0,
    this.orreryZoom = 1.0,
    this.logDistanceScale = true,
  });

  PlanetariumCameraState copyWith({
    double? azimuthDeg,
    double? altitudeDeg,
    double? fovScale,
    double? orreryYawDeg,
    double? orreryPitchDeg,
    double? orreryZoom,
    bool? logDistanceScale,
  }) {
    return PlanetariumCameraState(
      azimuthDeg: azimuthDeg ?? this.azimuthDeg,
      altitudeDeg: altitudeDeg ?? this.altitudeDeg,
      fovScale: fovScale ?? this.fovScale,
      orreryYawDeg: orreryYawDeg ?? this.orreryYawDeg,
      orreryPitchDeg: orreryPitchDeg ?? this.orreryPitchDeg,
      orreryZoom: orreryZoom ?? this.orreryZoom,
      logDistanceScale: logDistanceScale ?? this.logDistanceScale,
    );
  }
}

class PlanetariumDisplayOptions {
  final bool showConstellations;
  final bool showStarLabels;
  final bool showEcliptic;
  final bool showEquator;
  final bool showHorizon;
  final bool translucentGround;
  final bool showHouses;
  final bool darkSky;
  final bool showOrbits;
  final bool showSightline;
  final bool showSignPictograms;
  /// Luminous low-poly star-atlas figures over their constellations.
  final bool showConstellationFigures;
  final bool showNakshatraPictograms;
  final bool showAngles;
  final bool showLots;
  final bool showChartOverlay;

  const PlanetariumDisplayOptions({
    this.showConstellations = true,
    this.showStarLabels = true,
    this.showEcliptic = true,
    this.showEquator = false,
    this.showHorizon = true,
    this.translucentGround = false,
    this.showHouses = true,
    this.darkSky = false,
    this.showOrbits = true,
    this.showSightline = true,
    this.showSignPictograms = false,
    this.showConstellationFigures = true,
    this.showNakshatraPictograms = false,
    this.showAngles = true,
    this.showLots = false,
    this.showChartOverlay = false,
  });

  PlanetariumDisplayOptions copyWith({
    bool? showConstellations,
    bool? showStarLabels,
    bool? showEcliptic,
    bool? showEquator,
    bool? showHorizon,
    bool? translucentGround,
    bool? showHouses,
    bool? darkSky,
    bool? showOrbits,
    bool? showSightline,
    bool? showSignPictograms,
    bool? showConstellationFigures,
    bool? showNakshatraPictograms,
    bool? showAngles,
    bool? showLots,
    bool? showChartOverlay,
  }) {
    return PlanetariumDisplayOptions(
      showConstellations: showConstellations ?? this.showConstellations,
      showStarLabels: showStarLabels ?? this.showStarLabels,
      showEcliptic: showEcliptic ?? this.showEcliptic,
      showEquator: showEquator ?? this.showEquator,
      showHorizon: showHorizon ?? this.showHorizon,
      translucentGround: translucentGround ?? this.translucentGround,
      showHouses: showHouses ?? this.showHouses,
      darkSky: darkSky ?? this.darkSky,
      showOrbits: showOrbits ?? this.showOrbits,
      showSightline: showSightline ?? this.showSightline,
      showSignPictograms: showSignPictograms ?? this.showSignPictograms,
      showConstellationFigures:
          showConstellationFigures ?? this.showConstellationFigures,
      showNakshatraPictograms:
          showNakshatraPictograms ?? this.showNakshatraPictograms,
      showAngles: showAngles ?? this.showAngles,
      showLots: showLots ?? this.showLots,
      showChartOverlay: showChartOverlay ?? this.showChartOverlay,
    );
  }
}

class PlanetariumHit {
  final String kind; // 'body' | 'star'
  final String id;
  final String name;
  final String subtitle;
  final List<String> detailLines;
  final Offset screenPos;
  final String kbSlug;

  const PlanetariumHit({
    required this.kind,
    required this.id,
    required this.name,
    required this.subtitle,
    required this.detailLines,
    required this.screenPos,
    this.kbSlug = '',
  });
}

String formatPlanetEcliptic(PlanetariumBodyData body) {
  final degInSign = body.eclLon % 30.0;
  final d = degInSign.floor();
  final m = ((degInSign - d) * 60.0).floor();
  return '${d.toString().padLeft(2, '0')}°${m.toString().padLeft(2, '0')}\' ${body.signName}';
}

String planetGlyphFor(String name) => bodyGlyph(name);
