import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../ffi_bridge.dart';

/// Abstraction over PARABOLA's LAN crypto/pairing/handoff primitives so both
/// production (FFI via [ParabolaBridge]) and multi-instance loopback tests can
/// drive full authenticated WebSocket flows cleanly.
abstract class LanSyncBackend {
  Map<String, dynamic>? getStatus();
  Map<String, dynamic>? setDeviceConfig({
    String? deviceName,
    int? listenPort,
    bool? autoStartOnDesktop,
  });
  Map<String, dynamic> openPairingSession({String? wsUrl, int ttlSecs = 120});
  void cancelPairingSession();
  Map<String, dynamic> buildPairRequest(String uri);
  Map<String, dynamic> handlePairRequest(Map<String, dynamic> request);
  Map<String, dynamic> completeClientPairing({
    required String uri,
    required Map<String, dynamic> accepted,
  });
  List<Map<String, dynamic>> listPeers();
  bool revokePeer(String peerId);
  Map<String, dynamic>? updatePeerPermissions({
    required String peerId,
    bool? allowOpenRemote,
    bool? allowReceiveDocuments,
    bool? allowVaultSync,
    String? wsUrl,
  });
  String createAuthChallenge();
  Map<String, dynamic> computeClientAuth({
    required String peerId,
    required String serverChallengeB64,
  });
  Map<String, dynamic> verifyClientAuth({
    required String peerId,
    required String serverChallengeB64,
    required String clientAuthTag,
    required String clientChallengeB64,
  });
  bool verifyServerAuth({
    required String peerId,
    required String clientChallengeB64,
    required String serverChallengeB64,
    required String serverAuthTag,
  });
  Map<String, dynamic> sealPeerMessage({
    required String peerId,
    required int seq,
    required String msgType,
    required dynamic payload,
  });
  Map<String, dynamic> openPeerMessage({
    required String peerId,
    required Map<String, dynamic> envelope,
  });
  Map<String, dynamic> buildVaultSnapshot({
    List<String> caseIds = const [],
    bool includeMedia = true,
  });
  Map<String, dynamic> applyVaultSnapshot(String archiveB64);
  Map<String, dynamic> ingestDocumentHandoff(Map<String, dynamic> handoff);
}

class FfiLanSyncBackend implements LanSyncBackend {
  const FfiLanSyncBackend();

  @override
  Map<String, dynamic>? getStatus() =>
      ParabolaBridge.isAvailable ? ParabolaBridge().lanGetStatus() : null;

  @override
  Map<String, dynamic>? setDeviceConfig({
    String? deviceName,
    int? listenPort,
    bool? autoStartOnDesktop,
  }) =>
      ParabolaBridge().lanSetDeviceConfig(
        deviceName: deviceName,
        listenPort: listenPort,
        autoStartOnDesktop: autoStartOnDesktop,
      );

  @override
  Map<String, dynamic> openPairingSession({String? wsUrl, int ttlSecs = 120}) =>
      ParabolaBridge().lanOpenPairingSession(wsUrl: wsUrl, ttlSecs: ttlSecs);

  @override
  void cancelPairingSession() => ParabolaBridge().lanCancelPairingSession();

  @override
  Map<String, dynamic> buildPairRequest(String uri) =>
      ParabolaBridge().lanBuildPairRequest(uri);

  @override
  Map<String, dynamic> handlePairRequest(Map<String, dynamic> request) =>
      ParabolaBridge().lanHandlePairRequest(request);

  @override
  Map<String, dynamic> completeClientPairing({
    required String uri,
    required Map<String, dynamic> accepted,
  }) =>
      ParabolaBridge().lanCompleteClientPairing(uri: uri, accepted: accepted);

  @override
  List<Map<String, dynamic>> listPeers() =>
      ParabolaBridge.isAvailable ? ParabolaBridge().lanListPeers() : const [];

  @override
  bool revokePeer(String peerId) => ParabolaBridge().lanRevokePeer(peerId);

  @override
  Map<String, dynamic>? updatePeerPermissions({
    required String peerId,
    bool? allowOpenRemote,
    bool? allowReceiveDocuments,
    bool? allowVaultSync,
    String? wsUrl,
  }) =>
      ParabolaBridge().lanUpdatePeerPermissions(
        peerId: peerId,
        allowOpenRemote: allowOpenRemote,
        allowReceiveDocuments: allowReceiveDocuments,
        allowVaultSync: allowVaultSync,
        wsUrl: wsUrl,
      );

  @override
  String createAuthChallenge() => ParabolaBridge().lanCreateAuthChallenge();

  @override
  Map<String, dynamic> computeClientAuth({
    required String peerId,
    required String serverChallengeB64,
  }) =>
      ParabolaBridge().lanComputeClientAuth(
        peerId: peerId,
        serverChallengeB64: serverChallengeB64,
      );

  @override
  Map<String, dynamic> verifyClientAuth({
    required String peerId,
    required String serverChallengeB64,
    required String clientAuthTag,
    required String clientChallengeB64,
  }) =>
      ParabolaBridge().lanVerifyClientAuth(
        peerId: peerId,
        serverChallengeB64: serverChallengeB64,
        clientAuthTag: clientAuthTag,
        clientChallengeB64: clientChallengeB64,
      );

  @override
  bool verifyServerAuth({
    required String peerId,
    required String clientChallengeB64,
    required String serverChallengeB64,
    required String serverAuthTag,
  }) =>
      ParabolaBridge().lanVerifyServerAuth(
        peerId: peerId,
        clientChallengeB64: clientChallengeB64,
        serverChallengeB64: serverChallengeB64,
        serverAuthTag: serverAuthTag,
      );

  @override
  Map<String, dynamic> sealPeerMessage({
    required String peerId,
    required int seq,
    required String msgType,
    required dynamic payload,
  }) =>
      ParabolaBridge().lanSealPeerMessage(
        peerId: peerId,
        seq: seq,
        msgType: msgType,
        payload: payload,
      );

  @override
  Map<String, dynamic> openPeerMessage({
    required String peerId,
    required Map<String, dynamic> envelope,
  }) =>
      ParabolaBridge().lanOpenPeerMessage(peerId: peerId, envelope: envelope);

  @override
  Map<String, dynamic> buildVaultSnapshot({
    List<String> caseIds = const [],
    bool includeMedia = true,
  }) =>
      ParabolaBridge().lanBuildVaultSnapshot(
        caseIds: caseIds,
        includeMedia: includeMedia,
      );

  @override
  Map<String, dynamic> applyVaultSnapshot(String archiveB64) =>
      ParabolaBridge().lanApplyVaultSnapshot(archiveB64);

  @override
  Map<String, dynamic> ingestDocumentHandoff(Map<String, dynamic> handoff) =>
      ParabolaBridge().lanIngestDocumentHandoff(handoff);
}

/// Manages Desktop PARABOLA's authenticated LAN WebSocket server (`/parabola-sync`),
/// intentional zero-trust unlimited-device pairing, remote document handoff
/// (`openImmediately`), and encrypted bidirectional Vault sync.
class LanSyncService extends ChangeNotifier {
  LanSyncService({LanSyncBackend? backend})
      : _backend = backend ?? const FfiLanSyncBackend();

  static final LanSyncService instance = LanSyncService();

  static const int defaultWsPort = 47470;
  static const String wsPath = '/parabola-sync';

  LanSyncBackend _backend;

  @visibleForTesting
  set backendForTest(LanSyncBackend b) {
    _backend = b;
    notifyListeners();
  }

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _serverSub;
  int? _serverPort;
  List<String> _localIpv4s = const ['127.0.0.1'];
  Map<String, dynamic>? _status;
  Map<String, dynamic>? _activeOffer;
  final List<String> _recentActivity = [];
  Timer? _reconnectTimer;
  bool _autoReconnectEnabled = false;
  bool _reconnectInFlight = false;
  final Map<String, bool> _peerReachable = {};

  final StreamController<Map<String, dynamic>> _remoteOpenController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get remoteOpenEvents =>
      _remoteOpenController.stream;

  bool get isServerRunning => _server != null;
  int get serverPort =>
      _serverPort ??
      (_status?['listenPort'] as num?)?.toInt() ??
      defaultWsPort;
  List<String> get localIpv4Addresses => List.unmodifiable(_localIpv4s);
  Map<String, dynamic>? get status => _status;
  Map<String, dynamic>? get activePairingOffer => _activeOffer;
  List<String> get recentActivity => List.unmodifiable(_recentActivity);
  bool get autoReconnectEnabled => _autoReconnectEnabled;
  bool peerReachable(String peerId) => _peerReachable[peerId] ?? false;

  List<Map<String, dynamic>> get peers {
    final raw = _status?['peers'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return _backend.listPeers();
  }

  String get advertisedWsUrl {
    final host = _localIpv4s.isNotEmpty ? _localIpv4s.first : '127.0.0.1';
    return 'ws://$host:$serverPort$wsPath';
  }

  static bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);

  static bool get _isFlutterTest =>
      Platform.environment.containsKey('FLUTTER_TEST');

  void _recordActivity(String msg) {
    final ts = DateTime.now().toIso8601String().substring(11, 19);
    _recentActivity.insert(0, '[$ts] $msg');
    if (_recentActivity.length > 40) {
      _recentActivity.removeRange(40, _recentActivity.length);
    }
  }

  Future<List<String>> refreshLocalAddresses() async {
    final found = <String>[];
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address.isNotEmpty) {
            found.add(addr.address);
          }
        }
      }
    } catch (_) {}
    if (found.isEmpty) found.add('127.0.0.1');
    _localIpv4s = found;
    return _localIpv4s;
  }

  Map<String, dynamic>? refreshStatus() {
    try {
      _status = _backend.getStatus();
    } catch (_) {}
    notifyListeners();
    return _status;
  }

  Future<void> maybeAutoStartOnDesktop() async {
    if (!isDesktopPlatform || _isFlutterTest || !ParabolaBridge.isAvailable) {
      return;
    }
    try {
      final st = refreshStatus();
      final auto = st?['autoStartOnDesktop'] != false;
      final port = (st?['listenPort'] as num?)?.toInt() ?? defaultWsPort;
      if (auto && !isServerRunning) {
        await startServer(port: port);
      }
    } catch (_) {}
  }

  /// Keep already-paired devices reachable without a new pairing ceremony.
  /// Pairing keys persist in the vault, so reconnecting is a silent
  /// authenticated WebSocket handshake; nothing is paired again and no code
  /// window opens. Safe to call on app start, after unlock, and from the
  /// Connections & Sharing settings toggle.
  void configureAutoReconnect({required bool enabled}) {
    _autoReconnectEnabled = enabled;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (!enabled || !isDesktopPlatform || _isFlutterTest) {
      notifyListeners();
      return;
    }
    _reconnectTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      unawaited(reconnectPairedDevices());
    });
    unawaited(reconnectPairedDevices());
    notifyListeners();
  }

  /// Probe every peer that has a known WebSocket URL, re-authenticating with
  /// the stored pairing keys. Returns how many answered. Network changes (a
  /// new LAN or a tailnet) are retried on the timer while the toggle is on.
  Future<int> reconnectPairedDevices() async {
    if (_reconnectInFlight || !ParabolaBridge.isAvailable) return 0;
    _reconnectInFlight = true;
    var reconnected = 0;
    try {
      final known = peers.where((p) {
        final id = (p['peerId'] as String?) ?? '';
        final url = (p['wsUrl'] as String?) ?? '';
        return id.isNotEmpty && url.trim().isNotEmpty;
      }).toList();
      for (final peer in known) {
        final id = peer['peerId'] as String;
        final label = (peer['deviceName'] as String?)?.trim();
        final name = (label == null || label.isEmpty) ? id : label;
        final previous = _peerReachable[id];
        try {
          final (ws, it) = await _openAuthedClient(id);
          reconnected += 1;
          _peerReachable[id] = true;
          if (previous != true) {
            _recordActivity('Reconnected to paired device $name');
          }
          await it.cancel();
          await ws.close();
        } catch (_) {
          _peerReachable[id] = false;
          if (previous != false) {
            _recordActivity('Paired device $name is offline; retrying');
          }
        }
      }
    } finally {
      _reconnectInFlight = false;
    }
    notifyListeners();
    return reconnected;
  }

  Future<int> startServer({int? port, String bindHost = '0.0.0.0'}) async {
    await stopServer();
    await refreshLocalAddresses();
    final st = refreshStatus();
    final desiredPort =
        port ?? (st?['listenPort'] as num?)?.toInt() ?? defaultWsPort;
    final server = await HttpServer.bind(bindHost, desiredPort, shared: true);
    _server = server;
    _serverPort = server.port;
    _serverSub = server.listen((HttpRequest req) async {
      if (req.uri.path == wsPath || req.uri.path == '/') {
        if (WebSocketTransformer.isUpgradeRequest(req)) {
          final ws = await WebSocketTransformer.upgrade(req);
          unawaited(_handleServerSocket(ws));
          return;
        }
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
    _recordActivity('WebSocket server listening on $advertisedWsUrl');
    notifyListeners();
    return server.port;
  }

  Future<void> stopServer() async {
    await _serverSub?.cancel();
    _serverSub = null;
    await _server?.close(force: true);
    _server = null;
    _serverPort = null;
    notifyListeners();
  }

  static void _wsSend(WebSocket ws, Map<String, dynamic> msg) =>
      ws.add(jsonEncode(msg));

  static void _wsError(WebSocket ws, Object reason) =>
      _wsSend(ws, {'op': 'error', 'reason': '$reason'});

  Future<void> _handleServerSocket(WebSocket ws) async {
    final iterator = StreamIterator<dynamic>(ws);
    String? authedPeerId;
    try {
      final serverChallengeB64 = _backend.createAuthChallenge();
      _wsSend(ws, {
        'op': 'challenge',
        'serverChallengeB64': serverChallengeB64,
        'protocol': 'parabola-lan-v1',
      });

      while (await iterator.moveNext()) {
        final raw = iterator.current;
        if (raw is! String) continue;
        Map<String, dynamic> msg;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! Map) throw const FormatException('Expected object');
          msg = decoded.cast<String, dynamic>();
        } catch (e) {
          _wsError(ws, 'Invalid JSON: $e');
          continue;
        }

        final op = (msg['op'] as String?) ?? '';
        if (op == 'pair_request') {
          try {
            final acc = _backend.handlePairRequest(msg);
            _wsSend(ws, {'op': 'pair_accepted', ...acc});
            _activeOffer = null;
            _recordActivity(
              'Paired new instance ${msg['clientDeviceName'] ?? msg['clientDeviceId']}',
            );
            refreshStatus();
          } catch (e) {
            _wsError(ws, e);
          }
          break;
        } else if (op == 'auth') {
          final peerId = (msg['peerId'] as String?) ?? '';
          final cch = (msg['clientChallengeB64'] as String?) ?? '';
          final tag = (msg['clientAuthTag'] as String?) ?? '';
          try {
            final ver = _backend.verifyClientAuth(
              peerId: peerId,
              serverChallengeB64: serverChallengeB64,
              clientAuthTag: tag,
              clientChallengeB64: cch,
            );
            authedPeerId = peerId;
            _wsSend(ws, {
              'op': 'auth_ok',
              'serverAuthTag': ver['serverAuthTag'],
            });
          } catch (e) {
            _wsError(ws, e);
            break;
          }
        } else if (op == 'sealed') {
          if (authedPeerId == null) {
            _wsError(ws, 'UNAUTHORIZED: Authenticate before sending frames');
            break;
          }
          final pid = authedPeerId;
          final env = (msg['envelope'] as Map?)?.cast<String, dynamic>();
          if (env == null) {
            _wsError(ws, 'Missing envelope');
            continue;
          }
          try {
            final frame = _backend.openPeerMessage(peerId: pid, envelope: env);
            final peerMeta = peers.firstWhere(
              (p) => p['peerId'] == pid,
              orElse: () => const {},
            );
            final seq = (frame['seq'] as num?)?.toInt() ?? 0;
            final mtype = (frame['msgType'] as String?) ?? '';
            final payload = (frame['payload'] as Map?)?.cast<String, dynamic>() ??
                const <String, dynamic>{};

            String replyType = 'error';
            dynamic replyPayload = {'reason': 'Unsupported message'};

            if (mtype == 'document_handoff') {
              if (peerMeta['allowReceiveDocuments'] == false) {
                replyPayload = {'reason': 'Peer lacks document permission'};
              } else {
                final mutableHandoff = Map<String, dynamic>.from(payload);
                if (mutableHandoff['openImmediately'] == true &&
                    peerMeta['allowOpenRemote'] == false) {
                  mutableHandoff['openImmediately'] = false;
                }
                final ingest = _backend.ingestDocumentHandoff(mutableHandoff);
                replyType = 'handoff_ack';
                replyPayload = ingest;
                _recordActivity('Received ${ingest['kind']} -> ${ingest['message']}');
                if (ingest['openImmediately'] == true &&
                    !_remoteOpenController.isClosed) {
                  _remoteOpenController.add(ingest);
                }
              }
            } else if (mtype == 'vault_pull') {
              if (peerMeta['allowVaultSync'] == false) {
                replyPayload = {'reason': 'Peer lacks Vault sync permission'};
              } else {
                replyType = 'vault_snapshot';
                replyPayload = _backend.buildVaultSnapshot();
                _recordActivity('Served encrypted Vault snapshot to $pid');
              }
            } else if (mtype == 'vault_push') {
              if (peerMeta['allowVaultSync'] == false) {
                replyPayload = {'reason': 'Peer lacks Vault sync permission'};
              } else {
                final archiveB64 = (payload['archiveB64'] as String?) ?? '';
                final rep = _backend.applyVaultSnapshot(archiveB64);
                replyType = 'vault_sync_ack';
                replyPayload = rep;
                _recordActivity(
                  'Merged Vault push from $pid (${rep['restoredCases'] ?? 0} cases)',
                );
              }
            }

            final sealedReply = _backend.sealPeerMessage(
              peerId: pid,
              seq: seq + 1,
              msgType: replyType,
              payload: replyPayload,
            );
            _wsSend(ws, {'op': 'sealed', 'envelope': sealedReply});
          } catch (e) {
            _wsError(ws, e);
          }
        } else {
          _wsError(ws, 'Unsupported op: $op');
        }
      }
    } finally {
      await iterator.cancel();
      await ws.close();
    }
  }

  Future<Map<String, dynamic>> openPairingWindow({
    int ttlSecs = 120,
    String? wsUrlOverride,
  }) async {
    if (!isServerRunning && !(_isFlutterTest && wsUrlOverride != null)) {
      await startServer(port: _isFlutterTest ? 0 : null);
    }
    await refreshLocalAddresses();
    final targetUrl =
        (wsUrlOverride != null && wsUrlOverride.trim().isNotEmpty)
            ? wsUrlOverride.trim()
            : advertisedWsUrl;
    final offer = _backend.openPairingSession(
      wsUrl: targetUrl,
      ttlSecs: ttlSecs,
    );
    _activeOffer = offer;
    _recordActivity('Opened pairing window (${offer['code']})');
    refreshStatus();
    return offer;
  }

  void cancelPairingWindow() {
    _backend.cancelPairingSession();
    _activeOffer = null;
    refreshStatus();
  }

  Future<Map<String, dynamic>> pairWithUri(String uri) async {
    final built = _backend.buildPairRequest(uri);
    final parsed = (built['parsed'] as Map).cast<String, dynamic>();
    final req = (built['request'] as Map).cast<String, dynamic>();
    final wsUrl = (parsed['wsUrl'] as String?) ?? '';
    if (wsUrl.isEmpty) {
      throw StateError('Pairing URI missing WebSocket endpoint.');
    }

    final ws = await WebSocket.connect(wsUrl);
    final it = StreamIterator<dynamic>(ws);
    try {
      if (!await it.moveNext()) {
        throw StateError('Host closed connection before challenge.');
      }
      ws.add(jsonEncode({'op': 'pair_request', ...req}));
      if (!await it.moveNext()) {
        throw StateError('Host closed connection during pairing.');
      }
      final resp = jsonDecode(it.current as String) as Map<String, dynamic>;
      if (resp['op'] == 'error') {
        throw StateError((resp['reason'] as String?) ?? 'Pairing rejected.');
      }
      final acc = Map<String, dynamic>.from(resp)..remove('op');
      final peer = _backend.completeClientPairing(uri: uri, accepted: acc);
      _recordActivity('Paired with host ${peer['deviceName']}');
      refreshStatus();
      return peer;
    } finally {
      await it.cancel();
      await ws.close();
    }
  }

  Future<(WebSocket, StreamIterator<dynamic>)> _openAuthedClient(
    String peerId, {
    String? wsUrlOverride,
  }) async {
    final targetPeer = peers.firstWhere(
      (p) => p['peerId'] == peerId,
      orElse: () => const {},
    );
    final wsUrl = (wsUrlOverride != null && wsUrlOverride.trim().isNotEmpty)
        ? wsUrlOverride.trim()
        : (targetPeer['wsUrl'] as String?) ?? '';
    if (wsUrl.isEmpty) {
      throw StateError('No WebSocket URL configured for peer "$peerId".');
    }

    final ws = await WebSocket.connect(wsUrl);
    final it = StreamIterator<dynamic>(ws);
    try {
      if (!await it.moveNext()) {
        throw StateError('Peer closed connection before challenge.');
      }
      final chMsg = jsonDecode(it.current as String) as Map<String, dynamic>;
      final srvCh = (chMsg['serverChallengeB64'] as String?) ?? '';
      final hello = _backend.computeClientAuth(
        peerId: peerId,
        serverChallengeB64: srvCh,
      );
      ws.add(jsonEncode({
        'op': 'auth',
        'peerId': hello['peerId'],
        'clientChallengeB64': hello['clientChallengeB64'],
        'clientAuthTag': hello['clientAuthTag'],
      }));
      if (!await it.moveNext()) {
        throw StateError('Peer closed connection during authentication.');
      }
      final authResp = jsonDecode(it.current as String) as Map<String, dynamic>;
      if (authResp['op'] != 'auth_ok') {
        throw StateError(
          (authResp['reason'] as String?) ?? 'Authentication rejected.',
        );
      }
      final ok = _backend.verifyServerAuth(
        peerId: peerId,
        clientChallengeB64: (hello['clientChallengeB64'] as String?) ?? '',
        serverChallengeB64: srvCh,
        serverAuthTag: (authResp['serverAuthTag'] as String?) ?? '',
      );
      if (!ok) {
        throw StateError('Server mutual-authentication signature invalid.');
      }
      return (ws, it);
    } catch (e) {
      await it.cancel();
      await ws.close();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _exchangeSealed(
    String peerId,
    WebSocket ws,
    StreamIterator<dynamic> it,
    int seq,
    String msgType,
    dynamic payload,
  ) async {
    final env = _backend.sealPeerMessage(
      peerId: peerId,
      seq: seq,
      msgType: msgType,
      payload: payload,
    );
    _wsSend(ws, {'op': 'sealed', 'envelope': env});
    if (!await it.moveNext()) {
      throw StateError('Connection closed awaiting reply.');
    }
    final resp = jsonDecode(it.current as String) as Map<String, dynamic>;
    if (resp['op'] == 'error') {
      throw StateError((resp['reason'] as String?) ?? 'Remote LAN error.');
    }
    final replyEnv = (resp['envelope'] as Map).cast<String, dynamic>();
    final frame = _backend.openPeerMessage(peerId: peerId, envelope: replyEnv);
    if (frame['msgType'] == 'error') {
      final errPayload = frame['payload'] as Map?;
      throw StateError(
        (errPayload?['reason'] as String?) ?? 'Remote operation failed.',
      );
    }
    return frame;
  }

  Future<T> _withAuthedClient<T>(
    String peerId,
    String? wsUrlOverride,
    Future<T> Function(WebSocket ws, StreamIterator<dynamic> it) fn,
  ) async {
    final (ws, it) = await _openAuthedClient(peerId, wsUrlOverride: wsUrlOverride);
    try {
      return await fn(ws, it);
    } finally {
      await it.cancel();
      await ws.close();
    }
  }

  Future<Map<String, dynamic>> _pullOnSocket(
    String peerId,
    WebSocket ws,
    StreamIterator<dynamic> it, {
    int seq = 1,
  }) async {
    final pullFrame =
        await _exchangeSealed(peerId, ws, it, seq, 'vault_pull', const {});
    final snap = (pullFrame['payload'] as Map).cast<String, dynamic>();
    return _backend.applyVaultSnapshot((snap['archiveB64'] as String?) ?? '');
  }

  Future<Map<String, dynamic>> _pushOnSocket(
    String peerId,
    WebSocket ws,
    StreamIterator<dynamic> it, {
    int seq = 1,
  }) async {
    final localSnap = _backend.buildVaultSnapshot();
    final pushFrame = await _exchangeSealed(
      peerId,
      ws,
      it,
      seq,
      'vault_push',
      {'archiveB64': localSnap['archiveB64']},
    );
    return (pushFrame['payload'] as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> sendDocumentToPeer({
    required String peerId,
    required Map<String, dynamic> handoff,
    String? wsUrlOverride,
  }) =>
      _withAuthedClient(peerId, wsUrlOverride, (ws, it) async {
        final frame = await _exchangeSealed(
          peerId,
          ws,
          it,
          1,
          'document_handoff',
          handoff,
        );
        final ack = (frame['payload'] as Map).cast<String, dynamic>();
        _recordActivity('Sent ${ack['kind']} to $peerId');
        notifyListeners();
        return ack;
      });

  Future<({Map<String, dynamic> localMerge, Map<String, dynamic> remoteMerge})>
      twoWaySyncWithPeer({
    required String peerId,
    String? wsUrlOverride,
  }) =>
      _withAuthedClient(peerId, wsUrlOverride, (ws, it) async {
        final localReport = await _pullOnSocket(peerId, ws, it, seq: 1);
        final remoteReport = await _pushOnSocket(peerId, ws, it, seq: 3);
        _recordActivity('2-Way Vault sync completed with $peerId');
        refreshStatus();
        return (localMerge: localReport, remoteMerge: remoteReport);
      });

  bool revokePeer(String peerId) {
    final ok = _backend.revokePeer(peerId);
    _recordActivity('Revoked peer $peerId');
    refreshStatus();
    return ok;
  }

  Map<String, dynamic>? updatePeerPermissions({
    required String peerId,
    bool? allowOpenRemote,
    bool? allowReceiveDocuments,
    bool? allowVaultSync,
    String? wsUrl,
  }) {
    final peer = _backend.updatePeerPermissions(
      peerId: peerId,
      allowOpenRemote: allowOpenRemote,
      allowReceiveDocuments: allowReceiveDocuments,
      allowVaultSync: allowVaultSync,
      wsUrl: wsUrl,
    );
    refreshStatus();
    return peer;
  }

  Map<String, dynamic>? setDeviceConfig({
    String? deviceName,
    int? listenPort,
    bool? autoStartOnDesktop,
  }) {
    final st = _backend.setDeviceConfig(
      deviceName: deviceName,
      listenPort: listenPort,
      autoStartOnDesktop: autoStartOnDesktop,
    );
    _status = st;
    notifyListeners();
    return st;
  }
}
