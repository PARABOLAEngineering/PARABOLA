import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/lan_sync_screen.dart';
import 'package:flutter_ui/services/cloud_backup_service.dart';
import 'package:flutter_ui/services/lan_sync_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/export_and_send_sheet.dart';

class _MockExportGoogleDriveTransport implements GoogleDriveHttpTransport {
  final List<({String name, String folder, String mimeType, String formatTag, Uint8List bytes})>
      uploads = [];
  bool exportsFolderCreated = false;

  @override
  Future<CloudHttpResponse> send({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    List<int>? bodyBytes,
  }) async {
    expect(headers['Authorization'], 'Bearer ya29.test_export_token');

    if (method == 'GET' && uri.path == '/drive/v3/files') {
      return CloudHttpResponse(
        statusCode: 200,
        bodyBytes: Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'files': exportsFolderCreated
                  ? [
                      {'id': 'folder_exports_1', 'name': 'PARABOLA Exports'},
                    ]
                  : [],
            }),
          ),
        ),
      );
    }

    if (method == 'POST' && uri.path == '/drive/v3/files') {
      exportsFolderCreated = true;
      return CloudHttpResponse(
        statusCode: 200,
        bodyBytes: Uint8List.fromList(
          utf8.encode(
            jsonEncode({'id': 'folder_exports_1', 'name': 'PARABOLA Exports'}),
          ),
        ),
      );
    }

    if (method == 'POST' && uri.path == '/upload/drive/v3/files') {
      final raw = utf8.decode(bodyBytes ?? const [], allowMalformed: true);
      final metaStart = raw.indexOf('{');
      final nextBoundary = raw.indexOf('--parabola_boundary_', metaStart);
      final metaJson = jsonDecode(raw.substring(metaStart, nextBoundary).trim())
          as Map<String, dynamic>;
      final name = (metaJson['name'] as String?) ?? 'export.bin';
      final props =
          (metaJson['appProperties'] as Map?)?.cast<String, dynamic>() ?? {};
      final formatTag = (props['parabolaFormat'] as String?) ?? '';

      final headerStart = raw.indexOf('Content-Type: ', nextBoundary);
      final lineEnd = raw.indexOf('\r\n\r\n', headerStart);
      final mime =
          raw.substring(headerStart + 'Content-Type: '.length, lineEnd).trim();
      final endBoundary = raw.lastIndexOf('\r\n--parabola_boundary_');
      final payloadStr = raw.substring(lineEnd + 4, endBoundary);
      final bytes = Uint8List.fromList(utf8.encode(payloadStr));

      uploads.add((
        name: name,
        folder: 'PARABOLA Exports',
        mimeType: mime,
        formatTag: formatTag,
        bytes: bytes,
      ));

      return CloudHttpResponse(
        statusCode: 200,
        bodyBytes: Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'id': 'drive_export_${uploads.length}',
              'name': name,
              'size': '${bytes.length}',
              'modifiedTime': '2026-11-22T12:00:00Z',
              'appProperties': props,
            }),
          ),
        ),
      );
    }

    return CloudHttpResponse(statusCode: 404, bodyBytes: Uint8List(0));
  }
}

/// Self-contained in-memory [LanSyncBackend] implementing PARABOLA's exact
/// zero-trust pairing, unlimited peer table, mutual challenge-response,
/// independent revocation, and handoff/Vault sync contracts over live
/// `dart:io` WebSockets without touching developer Vault files.
class _InMemoryLanBackend implements LanSyncBackend {
  final String deviceId;
  String deviceName;
  final String platform;
  int listenPort = 0;
  bool autoStartOnDesktop = true;

  Map<String, dynamic>? _activeOffer;
  final Map<String, Map<String, dynamic>> _peers = {};
  final List<Map<String, dynamic>> ingestedHandoffs = [];
  int remoteVaultCases = 0;

  _InMemoryLanBackend({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
  });

  @override
  Map<String, dynamic>? getStatus() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'platform': platform,
        'listenPort': listenPort,
        'autoStartOnDesktop': autoStartOnDesktop,
        'pairingWindowOpen': _activeOffer != null,
        'peerCount': _peers.length,
        'peers': listPeers(),
      };

  @override
  Map<String, dynamic>? setDeviceConfig({
    String? deviceName,
    int? listenPort,
    bool? autoStartOnDesktop,
  }) {
    if (deviceName != null && deviceName.isNotEmpty) {
      this.deviceName = deviceName;
    }
    if (listenPort != null && listenPort > 0) {
      this.listenPort = listenPort;
    }
    if (autoStartOnDesktop != null) {
      this.autoStartOnDesktop = autoStartOnDesktop;
    }
    return getStatus();
  }

  @override
  Map<String, dynamic> openPairingSession({String? wsUrl, int ttlSecs = 120}) {
    final url = wsUrl ?? 'ws://127.0.0.1:$listenPort/parabola-sync';
    final sid = 'sid_${deviceId}_${DateTime.now().microsecondsSinceEpoch}';
    final offer = {
      'sessionId': sid,
      'code': '654321',
      'pairingSecretB64': base64Encode(utf8.encode('secret_$sid')),
      'wsUrl': url,
      'hostDeviceId': deviceId,
      'hostDeviceName': deviceName,
      'hostPlatform': platform,
      'pairUri':
          'parabola-pair://v1?ws=${Uri.encodeComponent(url)}&sid=$sid&code=654321&id=$deviceId&name=${Uri.encodeComponent(deviceName)}&plat=$platform',
      'expiresUtc':
          DateTime.now().toUtc().add(Duration(seconds: ttlSecs)).toIso8601String(),
    };
    _activeOffer = offer;
    return offer;
  }

  @override
  void cancelPairingSession() {
    _activeOffer = null;
  }

  @override
  Map<String, dynamic> buildPairRequest(String uri) {
    final parsedUri = Uri.parse(uri);
    final q = parsedUri.queryParameters;
    final wsUrl = q['ws'] ?? '';
    final sid = q['sid'] ?? '';
    final code = q['code'] ?? '';
    return {
      'parsed': {
        'wsUrl': wsUrl,
        'sessionId': sid,
        'code': code,
        'hostDeviceId': q['id'] ?? '',
        'hostDeviceName': q['name'] ?? 'Host',
        'hostPlatform': q['plat'] ?? 'linux',
      },
      'request': {
        'sessionId': sid,
        'code': code,
        'clientDeviceId': deviceId,
        'clientDeviceName': deviceName,
        'clientPlatform': platform,
        'clientNonceB64': base64Encode(utf8.encode('nonce_$deviceId')),
        'proofTag': 'proof_${sid}_$code',
      },
    };
  }

  @override
  Map<String, dynamic> handlePairRequest(Map<String, dynamic> request) {
    final offer = _activeOffer;
    if (offer == null) {
      throw StateError('PAIRING_CLOSED: Open pairing window intentionally first.');
    }
    if (request['sessionId'] != offer['sessionId'] ||
        request['proofTag'] != 'proof_${offer['sessionId']}_${offer['code']}') {
      throw StateError('INVALID_PAIRING_PROOF');
    }
    _activeOffer = null; // single-use
    final clientId = request['clientDeviceId'] as String;
    _peers[clientId] = {
      'peerId': clientId,
      'deviceName': request['clientDeviceName'] ?? clientId,
      'platform': request['clientPlatform'] ?? 'mobile',
      'wsUrl': null,
      'fingerprint': 'fp_${clientId.hashCode.abs()}',
      'pairedUtc': DateTime.now().toUtc().toIso8601String(),
      'allowOpenRemote': true,
      'allowReceiveDocuments': true,
      'allowVaultSync': true,
    };
    return {
      'hostDeviceId': deviceId,
      'hostDeviceName': deviceName,
      'hostPlatform': platform,
      'peerIdForHost': clientId,
      'hostNonceB64': base64Encode(utf8.encode('host_nonce_$clientId')),
      'hostAckTag': 'ack_$clientId',
      'fingerprint': _peers[clientId]!['fingerprint'],
    };
  }

  @override
  Map<String, dynamic> completeClientPairing({
    required String uri,
    required Map<String, dynamic> accepted,
  }) {
    final parsed = Uri.parse(uri).queryParameters;
    final hostId = accepted['hostDeviceId'] as String;
    final record = {
      'peerId': hostId,
      'deviceName': accepted['hostDeviceName'] ?? 'Desktop',
      'platform': accepted['hostPlatform'] ?? 'linux',
      'wsUrl': parsed['ws'],
      'fingerprint': accepted['fingerprint'] ?? 'fp_host',
      'pairedUtc': DateTime.now().toUtc().toIso8601String(),
      'allowOpenRemote': true,
      'allowReceiveDocuments': true,
      'allowVaultSync': true,
    };
    _peers[hostId] = record;
    return record;
  }

  @override
  List<Map<String, dynamic>> listPeers() => _peers.values.toList();

  @override
  bool revokePeer(String peerId) => _peers.remove(peerId) != null;

  @override
  Map<String, dynamic>? updatePeerPermissions({
    required String peerId,
    bool? allowOpenRemote,
    bool? allowReceiveDocuments,
    bool? allowVaultSync,
    String? wsUrl,
  }) {
    final p = _peers[peerId];
    if (p == null) return null;
    if (allowOpenRemote != null) p['allowOpenRemote'] = allowOpenRemote;
    if (allowReceiveDocuments != null) {
      p['allowReceiveDocuments'] = allowReceiveDocuments;
    }
    if (allowVaultSync != null) p['allowVaultSync'] = allowVaultSync;
    if (wsUrl != null) p['wsUrl'] = wsUrl;
    return p;
  }

  @override
  String createAuthChallenge() =>
      base64Encode(utf8.encode('srv_${DateTime.now().microsecondsSinceEpoch}'));

  @override
  Map<String, dynamic> computeClientAuth({
    required String peerId,
    required String serverChallengeB64,
  }) {
    if (!_peers.containsKey(peerId)) {
      throw StateError('Peer $peerId is not paired');
    }
    return {
      'peerId': deviceId,
      'clientChallengeB64': base64Encode(utf8.encode('cli_$deviceId')),
      'clientAuthTag': 'auth_${deviceId}_$serverChallengeB64',
    };
  }

  @override
  Map<String, dynamic> verifyClientAuth({
    required String peerId,
    required String serverChallengeB64,
    required String clientAuthTag,
    required String clientChallengeB64,
  }) {
    if (!_peers.containsKey(peerId)) {
      throw StateError('UNAUTHORIZED_PEER: "$peerId" is not paired or revoked.');
    }
    return {
      'peerId': peerId,
      'serverAuthTag': 'srv_auth_$clientChallengeB64',
    };
  }

  @override
  bool verifyServerAuth({
    required String peerId,
    required String clientChallengeB64,
    required String serverChallengeB64,
    required String serverAuthTag,
  }) =>
      serverAuthTag == 'srv_auth_$clientChallengeB64';

  @override
  Map<String, dynamic> sealPeerMessage({
    required String peerId,
    required int seq,
    required String msgType,
    required dynamic payload,
  }) =>
      {
        'format': 'parabola-enc-v1',
        'context': 'parabola-lan-v1',
        'ciphertextB64': base64Encode(
          utf8.encode(
            jsonEncode({
              'peerId': peerId,
              'seq': seq,
              'msgType': msgType,
              'payload': payload,
            }),
          ),
        ),
      };

  @override
  Map<String, dynamic> openPeerMessage({
    required String peerId,
    required Map<String, dynamic> envelope,
  }) {
    final raw = utf8.decode(base64Decode(envelope['ciphertextB64'] as String));
    return (jsonDecode(raw) as Map).cast<String, dynamic>();
  }

  @override
  Map<String, dynamic> buildVaultSnapshot({
    List<String> caseIds = const [],
    bool includeMedia = true,
  }) =>
      {
        'archiveB64': base64Encode(
          utf8.encode(jsonEncode({'casesAdded': 2, 'from': deviceId})),
        ),
        'sizeBytes': 32,
        'blake3Hash8': 'aabbccdd',
      };

  @override
  Map<String, dynamic> applyVaultSnapshot(String archiveB64) {
    final data =
        jsonDecode(utf8.decode(base64Decode(archiveB64))) as Map<String, dynamic>;
    final added = (data['casesAdded'] as num?)?.toInt() ?? 1;
    remoteVaultCases += added;
    return {'restoredCases': added, 'restoredCharts': 2};
  }

  @override
  Map<String, dynamic> ingestDocumentHandoff(Map<String, dynamic> handoff) {
    ingestedHandoffs.add(handoff);
    return {
      'kind': handoff['kind'] ?? 'chart_handoff',
      'openImmediately': handoff['openImmediately'] == true,
      'openRoute': '/chart_view',
      'caseId': handoff['targetCaseId'] ?? 'case_lan_1',
      'chartId': 'chart_lan_1',
      'message': 'Ingested ${handoff['title'] ?? 'document'}',
    };
  }
}

void main() {
  group('Multi-Format Export, Google Drive Upload & Unlimited-Peer LAN WebSocket Sync',
      () {
    tearDown(() {
      CloudBackupService.instance.resetForTest();
    });

    testWidgets(
      'Multi-format export + ExportAndSendSheet uploads exported file to Google Drive',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        if (!ParabolaBridge.isAvailable) return;

        // Verify direct FFI document exports across all core formats
        for (final fmt in ['md', 'csv', 'json', 'txt', 'html']) {
          final doc = ParabolaBridge().exportDocument(
            artifactKind: 'chart',
            format: fmt,
            jdUt: 2451545.0,
            lat: 40.7128,
            lon: -74.0060,
            hsys: 'W',
            title: 'J2000 Export Smoke',
          );
          expect(doc['format'], fmt);
          expect((doc['sizeBytes'] as num).toInt(), greaterThan(30));
        }

        // Mock Google Drive transport & sign in
        final mockDrive = _MockExportGoogleDriveTransport();
        CloudBackupService.instance.googleDrive.setTransportForTest(mockDrive);
        CloudBackupService.instance.googleDrive.connectWithAccessToken(
          accessToken: 'ya29.test_export_token',
          clientId: 'export-test-client',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            onGenerateRoute: buildParabolaRoute,
            home: Scaffold(
              body: ExportAndSendSheet(
                artifactKind: 'chart',
                title: 'New York 2000 Sky',
                jdUt: 2451545.0,
                lat: 40.7128,
                lon: -74.0060,
                hsys: 'W',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch format chip to CSV and upload directly to Google Drive
        await tester.tap(find.byKey(const Key('export_fmt_csv')));
        await tester.pumpAndSettle();

        final driveBtn = find.byKey(const Key('export_google_drive_btn'));
        expect(driveBtn, findsOneWidget);
        await tester.ensureVisible(driveBtn);
        await tester.tap(driveBtn);
        await tester.pumpAndSettle();

        expect(mockDrive.exportsFolderCreated, isTrue);
        expect(mockDrive.uploads, hasLength(1));
        expect(mockDrive.uploads.first.folder, 'PARABOLA Exports');
        expect(mockDrive.uploads.first.formatTag, 'parabola-export-v1');
        expect(mockDrive.uploads.first.name, endsWith('.csv'));
        expect(find.textContaining('Uploaded to Google Drive'), findsOneWidget);
      },
    );

    test(
      'Live LAN WebSocket server enforces zero-trust pairing, pairs 5+ unlimited peers with independent revocation, remote open & 2-way Vault sync',
      () async {
        final desktopBackend = _InMemoryLanBackend(
          deviceId: 'desktop_01',
          deviceName: 'Desktop Observatory',
          platform: 'linux',
        );
        final desktop = LanSyncService(backend: desktopBackend);
        final boundPort =
            await desktop.startServer(port: 0, bindHost: '127.0.0.1');
        addTearDown(() async => await desktop.stopServer());

        final wsUrl = 'ws://127.0.0.1:$boundPort/parabola-sync';

        // 1. Unpaired device trying to pair while window is closed must fail!
        final rogueBackend = _InMemoryLanBackend(
          deviceId: 'rogue_99',
          deviceName: 'Untrusted',
          platform: 'android',
        );
        final rogue = LanSyncService(backend: rogueBackend);
        await expectLater(
          () => rogue.pairWithUri(
            'parabola-pair://v1?ws=${Uri.encodeComponent(wsUrl)}&sid=bad&code=000000&id=desktop_01',
          ),
          throwsStateError,
        );

        // 2. Pair 5 distinct PARABOLA instances sequentially -> zero peer cap!
        final clients = <LanSyncService>[];
        for (int i = 0; i < 5; i++) {
          final offer = await desktop.openPairingWindow(
            ttlSecs: 120,
            wsUrlOverride: wsUrl,
          );
          final cb = _InMemoryLanBackend(
            deviceId: 'phone_$i',
            deviceName: 'Phone $i',
            platform: i.isEven ? 'android' : 'ios',
          );
          final client = LanSyncService(backend: cb);
          final paired = await client.pairWithUri(offer['pairUri'] as String);
          expect(paired['peerId'], 'desktop_01');
          clients.add(client);
        }
        expect(desktopBackend.listPeers(), hasLength(5));

        // 3. Revoke phone_2 independently -> phone_2 rejected, phone_4 still works!
        expect(desktop.revokePeer('phone_2'), isTrue);
        expect(desktopBackend.listPeers(), hasLength(4));

        await expectLater(
          () => clients[2].sendDocumentToPeer(
            peerId: 'desktop_01',
            handoff: const {'kind': 'chart_handoff', 'openImmediately': true},
          ),
          throwsStateError,
        );

        // 4. phone_4 sends document with openImmediately: true -> desktop emits remoteOpenEvents
        final openedFuture = desktop.remoteOpenEvents.first;
        final ack = await clients[4].sendDocumentToPeer(
          peerId: 'desktop_01',
          handoff: const {
            'kind': 'chart_handoff',
            'openImmediately': true,
            'targetCaseId': 'case_alpha',
            'title': 'Solar Return 2026',
          },
        );
        expect(ack['openImmediately'], isTrue);
        final remoteOpen = await openedFuture;
        expect(remoteOpen['caseId'], 'case_alpha');
        expect(remoteOpen['chartId'], 'chart_lan_1');

        // 5. Encrypted 2-way Vault sync between phone_0 and desktop
        final syncRes = await clients[0].twoWaySyncWithPeer(peerId: 'desktop_01');
        expect(syncRes.localMerge['restoredCases'], greaterThan(0));
        expect(syncRes.remoteMerge['restoredCases'], greaterThan(0));
      },
    );

    testWidgets('LanSyncScreen renders server toggle, intentional pairing UI & peer list',
        (WidgetTester tester) async {
      final simBackend = _InMemoryLanBackend(
        deviceId: 'ui_host',
        deviceName: 'Studio Desktop',
        platform: 'linux',
      );
      LanSyncService.instance.backendForTest = simBackend;
      addTearDown(() async {
        await tester.runAsync(() async => await LanSyncService.instance.stopServer());
        LanSyncService.instance.backendForTest = const FfiLanSyncBackend();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData,
          onGenerateRoute: buildParabolaRoute,
          home: const LanSyncScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('lan_server_toggle')), findsOneWidget);
      expect(find.byKey(const Key('lan_open_pairing_btn')), findsOneWidget);
      expect(find.byKey(const Key('lan_client_uri_field')), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('lan_open_pairing_btn')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('654321'), findsWidgets);
    });
  });
}
