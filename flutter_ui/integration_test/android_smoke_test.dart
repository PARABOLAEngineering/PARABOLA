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
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/lot_card.dart';
import 'package:integration_test/integration_test.dart';

const routes = [
  '/sidereal_observatory', '/observatory', '/dasha_view', '/zr_view',
  '/lunations_view', '/pattern_search', '/year_ephemeris', '/acg_view',
  '/planetarium', '/timeline', '/chart_view', '/chart_defaults',
  '/knowledgebase', '/developer_console', '/audio_studio', '/sky_calendar',
  '/progressions', '/multi_wheel', '/circles', '/wheel_widget', '/library',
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

  Future<void> openFrom(WidgetTester t, void Function(BuildContext) open) async {
    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.darkTheme,
      onGenerateRoute: (r) => r.name == '/' ? null : buildParabolaRoute(r),
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => open(c), child: const Text('go'))),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  testWidgets('a star article shows its sections and is usable with TalkBack', (t) async {
    final semantics = t.ensureSemantics();
    await openFrom(t, (c) => showKnowledgebaseArticleSheet(c, slug: 'kb://stars/zet_psc'));
    expect(find.byKey(const Key('knowledge_article_modal')), findsOneWidget);
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await t.scrollUntilVisible(find.byKey(const Key('kb_section_star_mansions')), 300,
        scrollable: find
            .descendant(of: find.byKey(const Key('knowledge_article_modal')), matching: find.byType(Scrollable))
            .first);
    expect(t.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('a lot leads to the releasing article and back to that lot', (t) async {
    await openFrom(
        t,
        (c) => showLotCard(c, lotName: 'Eros', chartArgs: {'jdUt': 2451545.0, 'lat': 0.0, 'lon': 0.0}));
    await t.tap(find.text('How Zodiacal Releasing works'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('kb_release_from_lot')));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('a month of heliacal events loads', (t) async {
    final b = ParabolaBridge();
    final sw = Stopwatch()..start();
    final ev = await t.runAsync(() => b.getSkyEvents(
        jdStart: 2461375.5, jdEnd: 2461406.5, kinds: ['heliacal'], lat: 51.5, lon: 0.0));
    expect(ev, isNotEmpty); // December 2026: Mercury's last morning
    debugPrint('PARABOLA heliacal month: ${ev!.length} events in ${sw.elapsedMilliseconds} ms');
  });
}
