import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/planetarium/star_field.dart';

void main() {
  final field = StarField.parse(ByteData.sublistView(
      File('assets/planetarium/stars.dat').readAsBytesSync()));

  test('the catalogue is whole and brightest first', () {
    expect(field.length, 8404);
    expect(field.mags.first, closeTo(-1.46, 0.01)); // Sirius
    expect(field.mags, orderedEquals([...field.mags]..sort()));
  });

  for (final (year, jd, tolerance) in const [
    ('2026', 2461391.3, 0.1),
    ('1026', 2095900.5, 0.3),
  ]) {
    test('every named star of the engine sits on a catalogue star in $year', () {
      final scene = PlanetariumScene.fromJson(ParabolaBridge()
          .getPlanetariumFrame(jdUt: jd, lat: 51.5074, lon: -0.1278)!);
      expect(scene.stars.length, greaterThan(80));
      final sky = [
        for (var i = 0; i < field.length; i++)
          if (j2000ToSky(field.vectors[i * 3], field.vectors[i * 3 + 1],
                  field.vectors[i * 3 + 2], scene)
              case (final e, final n, final u))
            liftByAir(e, n, u),
      ];
      for (final s in scene.stars) {
        final az = s.azimuthDeg * math.pi / 180, alt = s.altitudeDeg * math.pi / 180;
        final x = math.cos(alt) * math.sin(az),
            y = math.cos(alt) * math.cos(az),
            z = math.sin(alt);
        final best = sky.fold(
            -1.0, (m, v) => math.max(m, v.$1 * x + v.$2 * y + v.$3 * z));
        expect(math.acos(best.clamp(-1.0, 1.0)) * 180 / math.pi, lessThan(tolerance),
            reason: s.name);
      }
    }, skip: !ParabolaBridge.isAvailable);
  }
}
