import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/widgets/asteroid_catalog_card.dart';

/// The full MPCORB catalogue: downloader, and search/charting through the real core.
/// Needs core/LaminarOne/ephe/mpcorb.bin (scripts/pack_mpcorb.py) and its shards.
void main() {
  final shards = Directory('../core/LaminarOne/ephe/shards_mpcorb');
  final hasCatalog = ParabolaBridge.isAvailable &&
      ParabolaBridge().getAsteroidCatalogStatus()?['installed'] == true;

  test('downloader fetches every shard, reports progress and resumes', () async {
    // Widget tests in this file make the binding answer every HttpClient with 400.
    await HttpOverrides.runWithHttpOverrides(() => _downloadCheck(shards), _RealHttp());
  }, skip: !shards.existsSync());

  test('search reaches the whole catalogue and a found object can be charted', () {
    final b = ParabolaBridge();
    final hits = b.getAsteroidCatalog(query: 'sedna', tier: 'all_300', limit: 10);
    expect(hits.totalCount, greaterThan(1500000));
    final sedna = hits.asteroids.firstWhere((a) => a['name'] == 'Sedna');
    expect(sedna['orbitClass'], 'distant');
    final res = b.computeAsteroidPositions(
      jdUt: 2451545.0,
      lat: 40.7,
      lon: -74.0,
      tier: 'pinned_only',
      asteroidIds: [(sedna['bodyId'] as num).toInt()],
    );
    final list = (res?['asteroids'] as List).cast<Map>();
    expect(list.single['name'], 'Sedna');
    expect((list.single['distAu'] as num) > 80, isTrue);
  }, skip: !hasCatalog);

  testWidgets('settings card shows the installed catalogue', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AsteroidCatalogCard())));
    expect(find.textContaining('minor planets from the Minor Planet Center'), findsOneWidget);
    expect(find.byKey(const Key('asteroid_catalog_download')), findsNothing);
  }, skip: !hasCatalog);
}

class _RealHttp extends HttpOverrides {}

Future<void> _downloadCheck(Directory shards) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final served = <String>[];
    server.listen((req) async {
      final f = File('${shards.path}/${req.uri.pathSegments.last}');
      served.add(req.uri.pathSegments.last);
      if (f.existsSync()) {
        await req.response.addStream(f.openRead());
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    final out = Directory.systemTemp.createTempSync('mpcorb_dl_');
    final url = 'http://127.0.0.1:${server.port}/rel/mpcorb.parts.json';
    try {
      final seen = <double>[];
      await downloadAsteroidCatalog(
        manifestUrl: url,
        stagingDir: out.path,
        onProgress: (d, t) => seen.add(d / t),
      );
      expect(seen.last, 1.0);
      for (final f in shards.listSync().whereType<File>()) {
        final got = File('${out.path}/${f.uri.pathSegments.last}');
        expect(got.lengthSync(), f.lengthSync(), reason: got.path);
      }
      served.clear();
      await downloadAsteroidCatalog(manifestUrl: url, stagingDir: out.path, onProgress: (_, _) {});
      expect(served, ['mpcorb.parts.json'], reason: 'complete parts are not fetched again');
    } finally {
      await server.close(force: true);
      out.deleteSync(recursive: true);
    }
}
