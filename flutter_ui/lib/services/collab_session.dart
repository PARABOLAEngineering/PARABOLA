import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../ffi_bridge.dart';

/// Someone in a session, as the host's server describes them.
@immutable
class SessionPerson {
  final String id;
  final String name;
  final bool present;
  final bool consentsToRecording;

  const SessionPerson({
    required this.id,
    required this.name,
    this.present = false,
    this.consentsToRecording = false,
  });

  factory SessionPerson.fromJson(Map m) => SessionPerson(
        id: '${m['id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        present: m['present'] == true,
        consentsToRecording: m['consentsToRecording'] == true,
      );
}

/// A note or a raised hand in the session's conversation.
@immutable
class SessionNote {
  final String? fromName; // null = the host
  final String text;
  final bool hand;
  final double atUnix;

  const SessionNote(this.fromName, this.text, this.hand, this.atUnix);
}

/// Where someone is pointing on the shared wheel (0..1 of its square).
@immutable
class SessionPointer {
  final String? name; // null = the host
  final Offset at;
  final DateTime seen;

  const SessionPointer(this.name, this.at, this.seen);
}

/// A collaborative session: the host shares a chart and its moment; everyone
/// points, writes notes and raises hands; recording needs everyone's yes.
///
/// State, never pixels: each side draws the chart itself, so it stays sharp
/// and a screen reader on either side reads the real chart. For now guests are
/// on this device (Link on 127.0.0.1); a WebRTC relay can carry the same events.
class CollabSession extends ChangeNotifier {
  CollabSession._();
  static final CollabSession instance = CollabSession._();

  /// 'host', 'guest' or null.
  String? role;
  String title = '';
  String? sessionId;
  int port = 0;
  bool recording = false;
  bool ended = false;
  String? youId;
  final Map<String, SessionPerson> people = {};
  final List<SessionNote> notes = [];
  final Map<String, SessionPointer> pointers = {};

  /// The chart the host is showing (sanitized chart arguments), and a counter
  /// that changes whenever the host opens a different chart.
  Map<String, dynamic>? sharedChart;
  int sharedChartVersion = 0;
  double? sharedMomentJd;

  /// Recording-indicator changes, for the shell to announce.
  final StreamController<bool> recordingChanges = StreamController.broadcast();

  bool get active => role != null && !ended;
  bool get isHost => role == 'host' && !ended;
  bool get isGuest => role == 'guest' && !ended;
  List<SessionPerson> get guestsHere =>
      people.values.where((p) => p.present).toList();

  int _cursor = 0;
  Timer? _hostPoll;
  HttpClient? _http;
  String? _secret;
  StreamSubscription<String>? _sse;
  DateTime _lastPointerSent = DateTime(0);
  DateTime _lastMomentSent = DateTime(0);

  // ── Host ──────────────────────────────────────────────────────────────

  dynamic _link(String action, [Map<String, dynamic> args = const {}]) {
    if (!ParabolaBridge.isAvailable) {
      throw StateError('PARABOLA native core unavailable.');
    }
    final res = ParabolaBridge().dispatchIntent({
      'Link': {'action': action, 'args': args},
    });
    if (res is Map && res['Error'] is Map) {
      throw StateError('${res['Error']['reason']}');
    }
    final r = res is Map ? res['LinkResult'] : null;
    return r is Map ? r['data'] : null;
  }

  /// Starts hosting. Returns an error message, or null.
  String? start(String sessionTitle) {
    try {
      final s = _link('sessionStart', {'title': sessionTitle});
      _reset();
      role = 'host';
      sessionId = '${s['id']}';
      title = '${s['title']}';
      port = (s['port'] as num?)?.toInt() ?? 0;
      _cursor = 0;
      _hostPoll = Timer.periodic(
          const Duration(milliseconds: 120), (_) => _pollHost());
      notifyListeners();
      return null;
    } catch (e) {
      return _message(e);
    }
  }

  /// Makes an invite link for one person; the link is the only copy of its secret.
  ({String? link, String? error}) invite(String name) {
    try {
      final r = _link('sessionInvite', {'name': name});
      final g = SessionPerson.fromJson(r['guest'] as Map);
      people[g.id] = g;
      notifyListeners();
      return (link: '${r['link']}', error: null);
    } catch (e) {
      return (link: null, error: _message(e));
    }
  }

  String? removeGuest(String id) {
    try {
      _link('sessionRemoveGuest', {'id': id});
      people.remove(id);
      pointers.remove(id);
      notifyListeners();
      return null;
    } catch (e) {
      return _message(e);
    }
  }

  /// Turns recording on or off; on waits for every guest's yes.
  String? setRecording(bool on) {
    try {
      _link('sessionRecording', {'on': on});
      _setRecording(on);
      return null;
    } catch (e) {
      return _message(e);
    }
  }

  /// Shares the chart the host is looking at. Only what draws it travels:
  /// no case ids, contact details or notes.
  void shareChart(Map<String, dynamic> args, {double? momentJd}) {
    if (!isHost) return;
    final chart = sanitizeChartArgs(args);
    sharedChart = chart;
    _publish('session.state', {'chart': chart, 'momentJd': ?momentJd});
  }

  /// The moment the host has wound the chart to (at most 5 a second).
  void shareMoment(double jd) {
    if (!isHost || sharedChart == null) return;
    final now = DateTime.now();
    if (now.difference(_lastMomentSent).inMilliseconds < 200) return;
    _lastMomentSent = now;
    _publish('session.state', {'chart': sharedChart, 'momentJd': jd});
  }

  void _publish(String type, Map<String, dynamic> data) {
    try {
      _link('sessionPublish', {'type': type, 'data': data});
    } catch (e) {
      debugPrint('session publish failed: $e');
    }
  }

  void _pollHost() {
    if (!isHost) return;
    try {
      final r = _link('sessionEvents', {'after': _cursor});
      for (final e in (r?['events'] as List? ?? const [])) {
        _apply((e as Map).cast<String, dynamic>());
      }
    } catch (_) {}
  }

  // ── Guest ─────────────────────────────────────────────────────────────

  /// Joins from an invite link. Only loopback hosts are contacted, so a link
  /// can never send the invite's secret off this device.
  Future<String?> join(
    String inviteLink, {
    required String name,
    required bool consentsToRecording,
  }) async {
    final invite = parseInvite(inviteLink);
    if (invite == null) return 'invalidInvite';
    _reset();
    role = 'guest';
    port = invite.port;
    sessionId = invite.sessionId;
    _secret = invite.secret;
    _http = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final info = await _get('/v1/session');
      title = '${info['title'] ?? ''}';
      recording = info['recording'] == true;
      youId = '${(info['you'] as Map?)?['id'] ?? ''}';
      for (final p in (info['participants'] as List? ?? const [])) {
        final person = SessionPerson.fromJson(p as Map);
        people[person.id] = person;
      }
      await _post('session.join', {
        'name': name,
        'consentsToRecording': consentsToRecording,
      });
      _cursor = 0;
      _follow();
      notifyListeners();
      return null;
    } catch (e) {
      _reset();
      notifyListeners();
      return _message(e);
    }
  }

  Future<String?> setConsent(bool yes) async {
    try {
      await _post('session.consent', {'consentsToRecording': yes});
      return null;
    } catch (e) {
      return _message(e);
    }
  }

  // ── Everyone ──────────────────────────────────────────────────────────

  /// Where I point on the wheel, 0..1 (at most 10 a second).
  void sendPointer(Offset at) {
    if (!active) return;
    final now = DateTime.now();
    if (now.difference(_lastPointerSent).inMilliseconds < 100) return;
    _lastPointerSent = now;
    final data = {'x': at.dx.clamp(0.0, 1.0), 'y': at.dy.clamp(0.0, 1.0)};
    if (isHost) {
      _publish('session.pointer', data);
    } else {
      unawaited(_post('session.pointer', data).catchError((_) => <String, dynamic>{}));
    }
  }

  Future<String?> sendNote(String text, {bool hand = false}) async {
    final t = text.trim();
    if (!active || (t.isEmpty && !hand)) return null;
    final data = {'text': t.length > 2000 ? t.substring(0, 2000) : t};
    try {
      if (isHost) {
        _link('sessionPublish', {'type': 'session.note', 'data': data});
      } else {
        await _post(hand ? 'session.hand' : 'session.note', data);
      }
      return null;
    } catch (e) {
      return _message(e);
    }
  }

  /// Ends hosting (revokes every invite) or leaves as a guest.
  Future<void> leave() async {
    if (isHost) {
      try {
        _link('sessionEnd');
      } catch (_) {}
    } else if (isGuest) {
      try {
        await _post('session.leave', const {});
      } catch (_) {}
    }
    _reset();
    notifyListeners();
  }

  // ── Events ────────────────────────────────────────────────────────────

  @visibleForTesting
  void applyForTest(Map<String, dynamic> e) => _apply(e);

  void _apply(Map<String, dynamic> e) {
    final seq = (e['seq'] as num?)?.toInt() ?? 0;
    if (seq <= _cursor) return;
    _cursor = seq;
    final type = '${e['type']}';
    final data = (e['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final from = e['from'] is Map ? SessionPerson.fromJson(e['from'] as Map) : null;
    if (from != null && from.id.isNotEmpty) people[from.id] = from;
    final key = from?.id ?? 'host';
    switch (type) {
      case 'session.state':
        final chart = (data['chart'] as Map?)?.cast<String, dynamic>();
        if (chart != null && !mapEquals(chart, sharedChart) && !isHost) {
          sharedChart = chart;
          sharedChartVersion++;
        }
        sharedMomentJd = (data['momentJd'] as num?)?.toDouble();
      case 'session.pointer':
        if (key != (isHost ? 'host' : youId)) {
          pointers[key] = SessionPointer(
            from?.name,
            Offset((data['x'] as num?)?.toDouble() ?? 0.5,
                (data['y'] as num?)?.toDouble() ?? 0.5),
            DateTime.now(),
          );
        }
      case 'session.note' || 'session.hand':
        notes.add(SessionNote(from?.name, '${data['text'] ?? ''}',
            type == 'session.hand', (e['atUnix'] as num?)?.toDouble() ?? 0));
        if (notes.length > 500) notes.removeRange(0, notes.length - 500);
      case 'session.leave':
        pointers.remove(key);
      case 'session.recording':
        _setRecording(data['on'] == true);
        return;
      case 'session.end':
        if (isGuest) {
          ended = true;
          _stopTransport();
        }
    }
    notifyListeners();
  }

  void _setRecording(bool on) {
    if (recording == on) return;
    recording = on;
    recordingChanges.add(on);
    notifyListeners();
  }

  // ── Guest transport (HTTP + server-sent events on 127.0.0.1) ──────────

  Uri _uri(String path, [Map<String, String>? q]) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: q);

  Future<Map<String, dynamic>> _get(String path) async {
    final req = await _http!.getUrl(_uri(path));
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_secret');
    return _read(await req.close());
  }

  Future<Map<String, dynamic>> _post(String type, Map<String, dynamic> data) async {
    if (_http == null) throw StateError('Not in a session');
    final req = await _http!.postUrl(_uri('/v1/session/events'));
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_secret');
    req.headers.contentType = ContentType.json;
    // Link refuses chunked bodies, so send the length.
    final bytes = utf8.encode(jsonEncode({'type': type, 'data': data}));
    req.contentLength = bytes.length;
    req.add(bytes);
    return _read(await req.close());
  }

  Future<Map<String, dynamic>> _read(HttpClientResponse res) async {
    final body = await res.transform(utf8.decoder).join();
    final m = body.isEmpty ? <String, dynamic>{} : (jsonDecode(body) as Map).cast<String, dynamic>();
    if (res.statusCode == 410) {
      ended = true;
      throw StateError('sessionEnded');
    }
    if (res.statusCode != 200) throw StateError('${m['error'] ?? res.statusCode}');
    return m;
  }

  void _follow() async {
    if (!isGuest || _http == null) return;
    try {
      final req = await _http!.getUrl(_uri('/v1/session/events', {'after': '$_cursor'}));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_secret');
      final res = await req.close();
      if (res.statusCode == 410 || res.statusCode == 401) {
        ended = true;
        notifyListeners();
        return;
      }
      final buf = StringBuffer();
      _sse = res.transform(utf8.decoder).transform(const LineSplitter()).listen(
        (line) {
          if (line.startsWith('data:')) {
            buf.write(line.substring(5).trim());
          } else if (line.isEmpty && buf.isNotEmpty) {
            final raw = buf.toString();
            buf.clear();
            try {
              final m = jsonDecode(raw);
              if (m is Map && m.containsKey('seq')) {
                _apply(m.cast<String, dynamic>());
              } else if (m is Map) {
                _apply({'seq': _cursor + 1, 'type': 'session.end', 'data': {}});
              }
            } catch (_) {}
          }
        },
        onDone: () {
          // Dropped: resume from the last event unless the session is over.
          if (isGuest) {
            Future.delayed(const Duration(seconds: 1), _follow);
          }
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (isGuest) Future.delayed(const Duration(seconds: 2), _follow);
    }
  }

  void _stopTransport() {
    _hostPoll?.cancel();
    _hostPoll = null;
    _sse?.cancel();
    _sse = null;
    _http?.close(force: true);
    _http = null;
  }

  void _reset() {
    _stopTransport();
    role = null;
    title = '';
    sessionId = null;
    _secret = null;
    youId = null;
    ended = false;
    recording = false;
    people.clear();
    notes.clear();
    pointers.clear();
    sharedChart = null;
    sharedMomentJd = null;
    _cursor = 0;
  }

  static String _message(Object e) =>
      e is StateError ? e.message : e.toString();
}

/// An invite link: `parabola-session://127.0.0.1:<port>/<session>#<secret>`.
/// Anything not on this device, or not shaped like an invite, is refused.
({int port, String sessionId, String secret})? parseInvite(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'parabola-session') return null;
  if (!const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host)) return null;
  final sid = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
  if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(sid)) return null;
  if (!RegExp(r'^plk_[0-9a-f]{64}$').hasMatch(uri.fragment)) return null;
  if (uri.port < 1024) return null;
  return (port: uri.port, sessionId: sid, secret: uri.fragment);
}

/// The parts of a chart's arguments that draw it, and nothing else.
Map<String, dynamic> sanitizeChartArgs(Map<String, dynamic> args) {
  const keep = {
    'label', 'date', 'location', 'timezone', 'hasLocation', 'locationKnown',
    'type', 'isLiveSky', 'houseSystem', 'hsys', 'vargaDivision', 'zodiac', 'chartStyle',
  };
  const keepData = {
    'jdUt', 'lat', 'lon', 'timezone', 'houseSystem', 'hsys', 'zodiacMode',
    'ayanamsa', 'siderealAyanamsa', 'vargaDivision', 'hasHouses', 'hasLocation',
  };
  final out = <String, dynamic>{
    for (final e in args.entries)
      if (keep.contains(e.key) && (e.value is String || e.value is num || e.value is bool))
        e.key: e.value,
  };
  final cd = args['chartData'];
  if (cd is Map) {
    out['chartData'] = <String, dynamic>{
      for (final e in cd.entries)
        if (keepData.contains(e.key) && (e.value is String || e.value is num || e.value is bool))
          '${e.key}': e.value,
    };
  }
  out['sessionShared'] = true;
  return out;
}
