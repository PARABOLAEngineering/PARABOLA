import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/export_file.dart';
import 'package:flutter_ui/services/feed_sources.dart';
import 'package:flutter_ui/widgets/case/case_sheets_view.dart';

class _RealHttp extends HttpOverrides {}

void main() {
  test('RSS 2.0 items become dated rows, newest first', () {
    const rss = '''<?xml version="1.0"?><rss version="2.0"><channel><title>x</title>
<item><title>Older &amp; wiser</title><link>https://e.com/1</link><pubDate>Mon, 01 Apr 2024 15:30:00 +0200</pubDate>
<description><![CDATA[<p>Hello <b>world</b></p>]]></description></item>
<item><title>Newer</title><link>https://e.com/2</link><pubDate>Tue, 02 Apr 2024 00:00:00 GMT</pubDate></item>
</channel></rss>''';
    final t = parseRssOrAtom(rss);
    expect(t.columns, ['Date', 'Title', 'Link', 'Summary']);
    expect(t.rows.first, ['2024-04-02', 'Newer', 'https://e.com/2', '']);
    expect(t.rows.last, ['2024-04-01T13:30', 'Older & wiser', 'https://e.com/1', 'Hello world']);
    expect(detectFeedFormat(rss), 'rss');
  });

  test('Atom entries use href links and ISO dates', () {
    const atom = '''<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>A</title>
<link href="https://e.com/a"/><updated>2024-05-06T07:08:00Z</updated><summary>s</summary></entry></feed>''';
    expect(parseRssOrAtom(atom).rows.single, ['2024-05-06T07:08', 'A', 'https://e.com/a', 's']);
  });

  test('JSON records and timestamp pairs become tables', () {
    final objs = parseJsonTable('{"data":{"items":[{"date":"2024-01-02","close":5},{"date":"2024-01-03","close":6,"note":"x"}]}}');
    expect(objs.columns, ['date', 'close', 'note']);
    expect(objs.rows.last, ['2024-01-03', '6', 'x']);
    final pairs = parseJsonTable('{"prices":[[1704153600000,42000.5],[1704240000000,43000]]}');
    expect(pairs.columns, ['Date', 'Value']);
    expect(pairs.rows.first, ['2024-01-02', '42000.5']);
    expect(detectFeedFormat(' [1]'), 'json');
  });

  test('only http(s) addresses are fetched', () {
    expect(fetchFeedText('file:///etc/passwd'), throwsFormatException);
    expect(fetchFeedText('ftp://x'), throwsFormatException);
  });

  testWidgets('a served CSV connects into a sheet with candles-ready columns', (tester) async {
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) => r.response
        ..write('Date,Open,High,Low,Close,Volume\n2024-01-02,1,2,0.5,1.5,10\n2024-01-03,1.5,3,1,2.5,12\n')
        ..close());
    });
    (String, Map<String, dynamic>, FeedTable)? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDialog(context: context, builder: (_) => const ConnectSourceDialog()),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('source_url')), 'http://127.0.0.1:${server.port}/prices.csv');
    await tester.runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
          await tester.tap(find.byKey(const Key('source_connect')));
          for (var i = 0; i < 50 && result == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
        }, _RealHttp()));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.$2['format'], 'csv');
    expect(ohlcColumns(result!.$3.columns), isNotNull);
    expect(result!.$3.rows.length, 2);
    await tester.runAsync(() => server.close(force: true));
  });

  test('exports never overwrite and strip unsafe characters', () async {
    final dir = Directory.systemTemp.createTempSync('export_');
    final a = await saveExportFile('a/b:c.ics', 'x', downloadsDir: dir.path);
    final b = await saveExportFile('a/b:c.ics', 'y', downloadsDir: dir.path);
    expect(a, endsWith('a_b_c.ics'));
    expect(b, endsWith('a_b_c (2).ics'));
    expect(File(b!).readAsStringSync(), 'y');
    dir.deleteSync(recursive: true);
  });
}
