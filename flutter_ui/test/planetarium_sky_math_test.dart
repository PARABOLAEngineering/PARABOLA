import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/planetarium/sky_math.dart';

double _gap(double a, double b) => ((a - b + 540.0) % 360.0 - 180.0).abs();

void main() {
  group('angles match the native core (swe_houses_ex2 ascmc)', () {
    // armc, asc, mc, vertex, obliquity, latitude from compute_planetarium_frame.
    const rows = [
      [203.1507024810843, 272.5148863671949, 204.98708913068305, 132.90574690667736, 23.437676716054877, 38.84622],
      [47.7127675426566, 158.9813975874941, 50.155643782412724, 308.29127601015983, 23.43767487302794, 69.65],
      [324.3470290244167, 45.38342653944461, 321.9804353183735, 274.0689706468462, 23.43767239541075, -33.87],
    ];
    for (final r in rows) {
      test('lat ${r[5]}', () {
        expect(_gap(ascendantDeg(r[0], r[5], r[4]), r[1]), lessThan(1e-6));
        expect(_gap(midheavenDeg(r[0], r[4]), r[2]), lessThan(1e-6));
        expect(_gap(vertexDeg(r[0], r[5], r[4]), r[3]), lessThan(1e-6));
      });
    }
  });

  group('Hermetic lots match the core catalogue (arabic_parts.rs)', () {
    void check(Map<String, double> bodies, double asc, bool isDay, Map<String, double> want) {
      final got = {for (final l in hermeticLots(asc: asc, lon: bodies, isDay: isDay)) l.id: l.lon};
      expect(got.keys.toSet(), want.keys.toSet());
      for (final k in want.keys) {
        expect(_gap(got[k]!, want[k]!), lessThan(1e-9), reason: k);
      }
    }

    test('night chart', () => check(
          const {'Sun': 280.36891852655395, 'Moon': 223.32375107586074, 'Mercury': 271.88927691808897, 'Venus': 241.56578826436763, 'Mars': 327.96330251251163, 'Jupiter': 25.25308717416781, 'Saturn': 40.395663298506506},
          272.5148863671949,
          false,
          const {'fortune': 329.56005381788816, 'spirit': 215.46971891650168, 'eros_hermetic': 246.41881701932894, 'victory_hermetic': 102.73151810952874, 'necessity_hermetic': 214.8441094673957, 'courage_hermetic': 270.91813506181836, 'nemesis_hermetic': 343.35049584781325},
        ));
    test('day chart', () => check(
          const {'Sun': 280.67475293416084, 'Moon': 226.9237570703714, 'Mercury': 272.356391970524, 'Venus': 241.9285520340041, 'Mars': 328.1960058415058, 'Jupiter': 25.265467577901404, 'Saturn': 40.389762165248676},
          60.96731984098294,
          true,
          const {'fortune': 7.216323977193497, 'spirit': 114.71831570477238, 'eros_hermetic': 188.17755617021467, 'victory_hermetic': 331.51447171411195, 'necessity_hermetic': 155.82725184765246, 'courage_hermetic': 99.98763797667067, 'nemesis_hermetic': 27.79388165292776},
        ));
  });

  group('DiurnalSky winding', () {
    final key = PlanetariumScene.demoFallback(jdUt: 2451545.0, lat: 38.85, lon: -77.31);

    test('stars move by the same rotation as an exact horizon conversion', () {
      final sky = DiurnalSky(key);
      const dt = 3.0 / 24.0;
      final wound = sky.at(key.jdUt + dt);
      expect(wound.lstDeg, closeTo(norm360(key.lstDeg + siderealDegPerDay * dt), 1e-9));
      for (final s in wound.stars) {
        final h = eqToHorizon(s.raDeg, s.decDeg, wound.lstDeg, key.lat);
        expect(_gap(s.azimuthDeg, h.az), lessThan(1e-9));
        expect(s.altitudeDeg, closeTo(h.alt, 1e-9));
      }
    });

    test('one sidereal day brings every star back', () {
      final sky = DiurnalSky(key);
      final a = sky.at(key.jdUt + 0.1);
      final b = sky.at(key.jdUt + 0.1 + 360.0 / siderealDegPerDay);
      for (var i = 0; i < a.stars.length; i++) {
        expect(b.stars[i].altitudeDeg, closeTo(a.stars[i].altitudeDeg, 1e-6));
      }
    });

    test('angles wind with the sky and whole-sign cusps follow the Ascendant', () {
      final sky = DiurnalSky(key);
      final w = sky.at(key.jdUt + 0.37);
      expect(_gap(w.asc!, ascendantDeg(w.lstDeg, key.lat, key.trueObliquityDeg)), lessThan(1e-9));
      expect(w.cusps[1], (w.asc! / 30).floor() * 30.0);
      expect(w.vertex, isNotNull);
    });

    test('bodies drift along the ecliptic at their keyframe speed', () {
      final moon0 = key.bodies.firstWhere((b) => b.name == 'Moon');
      final moon = DiurnalSky(key).at(key.jdUt + 0.5).bodies.firstWhere((b) => b.name == 'Moon');
      expect(_gap(moon.eclLon, moon0.eclLon + moon0.speedLon * 0.5), lessThan(1e-9));
    });
  });

  group('chart-to-chart passage', () {
    test('ends exactly on the target and stays sidereally steady', () {
      const from = 2444000.25, to = 2459000.8;
      expect(strobeJd(from, to, 0.0), from);
      expect(strobeJd(from, to, 1.0), closeTo(to, 1e-6));
      // Mid-passage samples differ from the start by whole sidereal days plus
      // a small fraction, so the stars barely turn between frames.
      double lst(double jd) => norm360(siderealDegPerDay * (jd - from));
      final a = lst(strobeJd(from, to, 0.40)), b = lst(strobeJd(from, to, 0.41));
      expect(_gap(a, b), lessThan(5.0));
    });

    test('backward passages work too', () {
      expect(strobeJd(2459000.8, 2444000.25, 1.0), closeTo(2444000.25, 1e-6));
    });
  });

  test('precession moves a natal point forward among the stars', () {
    expect(precessLon(10.0, 2451545.0, 2451545.0 + 365.25 * 72), closeTo(11.0057, 1e-3));
  });
}
