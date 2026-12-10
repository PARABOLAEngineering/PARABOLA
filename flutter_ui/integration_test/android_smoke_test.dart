// On-device smoke test: boots the real app (real Rust core over JNI/FFI) and
// opens every advanced route, failing on any Flutter error or exception.
// Run across old/mid/new Android emulators with scripts/android_matrix_test.sh.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/theme.dart';
import 'package:integration_test/integration_test.dart';

const routes = [
  '/sidereal_observatory', '/observatory', '/dasha_view', '/zr_view',
  '/lunations_view', '/pattern_search', '/year_ephemeris', '/acg_view',
  '/planetarium', '/timeline', '/chart_view', '/chart_defaults',
  '/knowledgebase', '/developer_console', '/audio_studio',
];

Future<List<String>> settleCollectingErrors(WidgetTester t, Widget app) async {
  final errors = <String>[];
  final prev = FlutterError.onError;
  FlutterError.onError = (d) => errors.add(d.exceptionAsString().split('\n').first);
  try {
    await t.pumpWidget(app);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  } finally {
    FlutterError.onError = prev;
  }
  final ex = t.takeException();
  if (ex != null) errors.add('$ex');
  return errors;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app boots on this Android', (t) async {
    expect(await settleCollectingErrors(t, const ParabolaApp()), isEmpty);
  });

  // Debug APKs bundle the MPCORB catalogue as an uncompressed asset that the core
  // memory-maps out of the APK (PARABOLA_MPCORB_PATH/_OFFSET/_LEN).
  testWidgets('every-asteroid catalogue loads from the APK and computes Sedna', (t) async {
    final b = ParabolaBridge();
    final st = b.getAsteroidCatalogStatus();
    expect(st?['installed'], isTrue, reason: '$st');
    expect((st!['objects'] as num) > 1500000, isTrue);
    final hits = b.getAsteroidCatalog(query: 'Sedna', tier: 'all_300', limit: 5);
    final sedna = hits.asteroids.firstWhere((a) => a['name'] == 'Sedna');
    final res = b.computeAsteroidPositions(
      jdUt: 2451545.0, lat: 0, lon: 0, tier: 'pinned_only',
      asteroidIds: [(sedna['bodyId'] as num).toInt()],
    );
    expect((res?['asteroids'] as List).single['name'], 'Sedna');
  });

  testWidgets('audio channel answers and the core renders a 1 s tone WAV', (t) async {
    const ch = MethodChannel('parabola/audio');
    expect(await ch.invokeMethod<int>('position'), 0);
    // MainActivity points HOME at the app's files dir.
    final out = '${Platform.environment['HOME']}/smoke_tone.wav';
    final r = await t.runAsync(() => ParabolaBridge().renderAudio({
          'clips': [
            {'toneHz': 440, 'startSec': 0, 'endSec': 1, 'gainDb': -12, 'fadeInSec': 0.1, 'fadeOutSec': 0.1},
          ],
          'normalize': false,
          'masterGainDb': 0,
          'sampleRate': 48000,
        }, out));
    expect((r!['durationSec'] as num).toDouble(), closeTo(1, 0.01));
    expect(File(out).lengthSync(), greaterThan(48000 * 4)); // stereo 16-bit
    expect(await ch.invokeMethod('play', {'path': out, 'startMs': 0}), isTrue);
    expect(await ch.invokeMethod('stop'), isTrue);
    expect(await ch.invokeMethod<int>('position'), 0);
    File(out).deleteSync();
  });

  for (final r in routes) {
    testWidgets('route $r opens cleanly', (t) async {
      final errors = await settleCollectingErrors(
        t,
        MaterialApp(
          key: ValueKey(r),
          theme: AppTheme.darkTheme,
          onGenerateRoute: buildParabolaRoute,
          initialRoute: r,
        ),
      );
      expect(errors, isEmpty, reason: r);
    });
  }
}
