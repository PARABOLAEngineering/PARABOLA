import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/services/collab_session.dart';

/// A second PARABOLA on this device, as plain HTTP: what a guest's app sends.
class _Guest {
  final int port;
  final String secret;
  final _http = HttpClient();
  _Guest(this.port, this.secret);

  Future<(int, Map)> call(String method, String path, [Map? body]) async {
    final req = await _http.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    return (res.statusCode, text.isEmpty ? {} : jsonDecode(text) as Map);
  }
}

void main() {
  test('invites are refused unless they point at this device', () {
    const s = 'plk_0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    expect(parseInvite('parabola-session://127.0.0.1:47123/0123456789abcdef#$s'), isNotNull);
    expect(parseInvite('parabola-session://evil.example:47123/0123456789abcdef#$s'), isNull);
    expect(parseInvite('parabola-session://127.0.0.1.evil.example:47123/0123456789abcdef#$s'), isNull);
    expect(parseInvite('https://127.0.0.1:47123/0123456789abcdef#$s'), isNull);
    expect(parseInvite('parabola-session://127.0.0.1:47123/0123456789abcdef#plk_short'), isNull);
  });

  test('a shared chart carries what draws it, not case ids or contacts', () {
    final out = sanitizeChartArgs({
      'label': 'Ana',
      'caseId': 'c1',
      'chartId': 'x',
      'contactInfo': {'phone': '555'},
      'notes': 'private',
      'chartData': {'jdUt': 2451545.0, 'lat': 1.0, 'lon': 2.0, 'birthPlaceStreet': 'Main St'},
    });
    expect(out.keys, containsAll(['label', 'chartData', 'sessionShared']));
    expect(out.keys, isNot(contains('caseId')));
    expect(out.keys, isNot(contains('contactInfo')));
    expect(out.keys, isNot(contains('notes')));
    expect((out['chartData'] as Map).keys, isNot(contains('birthPlaceStreet')));
  });

  test('a guest joins, follows the chart, and recording waits for their yes', () async {
    if (!ParabolaBridge.isAvailable) return;
    final host = CollabSession.instance;
    addTearDown(host.leave);
    expect(host.start('Tuesday class'), isNull);
    final inv = host.invite('Ana');
    expect(inv.error, isNull);
    final invite = parseInvite(inv.link!)!;
    final guest = _Guest(invite.port, invite.secret);

    var (code, body) = await guest.call('GET', '/v1/session');
    expect(code, 200, reason: '$body');
    expect(body['title'], 'Tuesday class');
    // The invite reaches nothing else, and a guest cannot change what everyone sees.
    expect((await guest.call('GET', '/v1/series')).$1, 404);
    expect((await guest.call('POST', '/v1/intent', {'GetCurrentSky': null})).$1, 404);
    expect((await guest.call('POST', '/v1/session/events', {'type': 'session.state', 'data': {}})).$1, 403);

    (code, body) = await guest.call('POST', '/v1/session/events', {
      'type': 'session.join',
      'data': {'name': 'Someone else', 'consentsToRecording': false},
    });
    expect(code, 200);
    expect((body['event'] as Map)['from']['name'], 'Ana', reason: 'the server names the sender');

    host.shareChart({'label': 'Sky', 'caseId': 'secret', 'chartData': {'jdUt': 2451545.0, 'lat': 0, 'lon': 0}});
    (code, body) = await guest.call('GET', '/v1/session/journal');
    final state = (body['events'] as List).lastWhere((e) => e['type'] == 'session.state');
    expect(state['data']['chart']['label'], 'Sky');
    expect((state['data']['chart'] as Map).containsKey('caseId'), isFalse);

    expect(host.setRecording(true), contains('Ana'));
    await guest.call('POST', '/v1/session/events', {
      'type': 'session.consent',
      'data': {'consentsToRecording': true},
    });
    expect(host.setRecording(true), isNull);
    expect(host.recording, isTrue);

    await host.leave();
    // Ending revokes the invite, and stops Link when it was started only for the session.
    try {
      expect((await guest.call('GET', '/v1/session')).$1, 401);
    } on SocketException {
      // Nothing is listening any more.
    }
  });
}
