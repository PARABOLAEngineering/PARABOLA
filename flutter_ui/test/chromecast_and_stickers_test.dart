import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/services/cast_session_service.dart';
import 'package:flutter_ui/services/castv2_client.dart';
import 'package:flutter_ui/services/mdns_cast_discovery.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/astro_sticker_sheet.dart';
import 'package:flutter_ui/widgets/cast_remote_sheet.dart';
import 'package:flutter_ui/widgets/qr_share_sheet.dart';

class _DirectHttpOverrides extends HttpOverrides {}

void main() {
  tearDown(() async {
    ParabolaFeatureGates.resetForTest();
    await CastSessionService.instance.resetForTest();
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  group('Castv2 Protobuf Codec & Direct Media Handshake', () {
    test('CastMessageCodec & CastFrameStreamDecoder handle fragmented chunks', () {
      const msg1 = CastMessage(
        sourceId: 'sender-0',
        destinationId: 'receiver-0',
        namespace: CastV2Client.nsReceiver,
        payloadUtf8: '{"type":"GET_STATUS","requestId":1}',
      );
      const msg2 = CastMessage(
        sourceId: 'sender-0',
        destinationId: 'transport-7',
        namespace: CastV2Client.nsMedia,
        payloadUtf8: '{"type":"LOAD","requestId":2}',
      );

      final f1 = CastMessageCodec.encodeFrame(msg1);
      final f2 = CastMessageCodec.encodeFrame(msg2);
      final combined = Uint8List.fromList([...f1, ...f2]);

      final decoder = CastFrameStreamDecoder();
      final out = <CastMessage>[];
      // Split across 3 arbitrary boundaries including mid-header and mid-payload
      out.addAll(decoder.addChunk(combined.sublist(0, 3)));
      out.addAll(decoder.addChunk(combined.sublist(3, f1.length + 7)));
      out.addAll(decoder.addChunk(combined.sublist(f1.length + 7)));

      expect(out.length, 2);
      expect(out[0].destinationId, 'receiver-0');
      expect(out[0].namespace, CastV2Client.nsReceiver);
      expect(out[0].jsonPayload?['requestId'], 1);
      expect(out[1].destinationId, 'transport-7');
      expect(out[1].namespace, CastV2Client.nsMedia);
      expect(out[1].jsonPayload?['type'], 'LOAD');
    });

    test('CastV2Client completes CONNECT -> LAUNCH CC1AD845 -> LOAD -> PONG', () async {
      final serverToClient = StreamController<List<int>>();
      final serverDecoder = CastFrameStreamDecoder();
      final sentToReceiver = <CastMessage>[];

      late final CastV2Client client;
      client = CastV2Client.fromTransport(
        inbound: serverToClient.stream,
        sendRaw: (bytes) {
          for (final msg in serverDecoder.addChunk(bytes)) {
            sentToReceiver.add(msg);
            final json = msg.jsonPayload;
            if (msg.namespace == CastV2Client.nsReceiver &&
                json?['type'] == 'LAUNCH') {
              serverToClient.add(
                CastMessageCodec.encodeFrame(
                  CastMessage(
                    sourceId: 'receiver-0',
                    destinationId: 'sender-0',
                    namespace: CastV2Client.nsReceiver,
                    payloadUtf8: jsonEncode({
                      'type': 'RECEIVER_STATUS',
                      'requestId': json?['requestId'],
                      'status': {
                        'applications': [
                          {
                            'appId': CastV2Client.defaultMediaReceiverAppId,
                            'sessionId': 'sess-astro-42',
                            'transportId': 'web-99',
                          }
                        ],
                      },
                    }),
                  ),
                ),
              );
            } else if (msg.namespace == CastV2Client.nsMedia &&
                json?['type'] == 'LOAD') {
              serverToClient.add(
                CastMessageCodec.encodeFrame(
                  CastMessage(
                    sourceId: 'web-99',
                    destinationId: 'sender-0',
                    namespace: CastV2Client.nsMedia,
                    payloadUtf8: jsonEncode({
                      'type': 'MEDIA_STATUS',
                      'requestId': json?['requestId'],
                      'status': [
                        {'playerState': 'PLAYING'}
                      ],
                    }),
                  ),
                ),
              );
            }
          }
        },
        onClose: () async => serverToClient.close(),
      );

      final loaded = await client.loadStageFrame(
        imageUrl: 'http://192.168.1.50:49152/stage_frame.png?rev=1',
        title: 'LIVE SKY (UTC)',
        subtitle: 'Greenwich Observatory',
      );
      expect(loaded, isTrue);
      expect(client.mediaTransportId, 'web-99');
      expect(client.appSessionId, 'sess-astro-42');

      // Verify exact sequence of outbound namespaces & JSON messages
      expect(
        sentToReceiver.any((m) =>
            m.destinationId == 'receiver-0' &&
            m.namespace == CastV2Client.nsConnection &&
            m.jsonPayload?['type'] == 'CONNECT'),
        isTrue,
      );
      expect(
        sentToReceiver.any((m) =>
            m.destinationId == 'web-99' &&
            m.namespace == CastV2Client.nsConnection &&
            m.jsonPayload?['type'] == 'CONNECT'),
        isTrue,
      );
      final loadMsg = sentToReceiver.firstWhere(
        (m) => m.namespace == CastV2Client.nsMedia && m.jsonPayload?['type'] == 'LOAD',
      );
      expect(
        (loadMsg.jsonPayload?['media'] as Map?)?['contentId'],
        'http://192.168.1.50:49152/stage_frame.png?rev=1',
      );

      // Verify automatic heartbeat PONG on inbound PING
      final sentBefore = sentToReceiver.length;
      serverToClient.add(
        CastMessageCodec.encodeFrame(
          const CastMessage(
            sourceId: 'receiver-0',
            destinationId: 'sender-0',
            namespace: CastV2Client.nsHeartbeat,
            payloadUtf8: '{"type":"PING"}',
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sentToReceiver.length, greaterThan(sentBefore));
      expect(sentToReceiver.last.namespace, CastV2Client.nsHeartbeat);
      expect(sentToReceiver.last.jsonPayload?['type'], 'PONG');

      await client.close();
      expect(client.isClosed, isTrue);
    });
  });

  group('mDNS Filtering, Subnet Selection & LAN /stage_frame.png', () {
    test('MdnsCastScanner filters virtual/cellular interfaces and builds QU/QM queries', () {
      expect(MdnsCastScanner.isEligibleLanInterfaceName('wlan0'), isTrue);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('eth0'), isTrue);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('en0'), isTrue);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('lo'), isFalse);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('rmnet_data0'), isFalse);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('tun0'), isFalse);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('utun4'), isFalse);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('wg0'), isFalse);
      expect(MdnsCastScanner.isEligibleLanInterfaceName('docker0'), isFalse);

      expect(MdnsCastScanner.isUsableLanIpv4('192.168.1.55'), isTrue);
      expect(MdnsCastScanner.isUsableLanIpv4('127.0.0.1'), isFalse);
      expect(MdnsCastScanner.isUsableLanIpv4('169.254.12.9'), isFalse);
      expect(MdnsCastScanner.isUsableLanIpv4('0.0.0.0'), isFalse);

      final qu = MdnsCastScanner.buildPtrQueryPacket(
        const [kGoogleCastServiceType],
        unicastResponse: true,
      );
      final qm = MdnsCastScanner.buildPtrQueryPacket(
        const [kGoogleCastServiceType],
        unicastResponse: false,
      );
      expect(qu.sublist(qu.length - 4), [0x00, 0x0C, 0x80, 0x01]);
      expect(qm.sublist(qm.length - 4), [0x00, 0x0C, 0x00, 0x01]);
    });

    test('selectBestLanIpv4 prefers matching /24 Wi-Fi subnet over VPN/Docker/cell', () {
      final chosen = CastSessionService.selectBestLanIpv4(
        const [
          (interfaceName: 'rmnet0', ip: '10.42.0.9'),
          (interfaceName: 'docker0', ip: '172.17.0.1'),
          (interfaceName: 'tun0', ip: '10.8.0.2'),
          (interfaceName: 'eth0', ip: '192.168.88.10'),
          (interfaceName: 'wlan0', ip: '192.168.1.50'),
        ],
        targetHost: '192.168.1.240',
      );
      expect(chosen, '192.168.1.50');
    });

    test('LAN HTTP server serves /stage_frame.png with CORS & connects via Castv2', () async {
      final service = CastSessionService.instance;
      final url = await service.startLanStageServer(
        bindAddress: InternetAddress.loopbackIPv4,
      );
      expect(url, isNotNull);

      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          final req = await client.getUrl(Uri.parse('${url}stage_frame.png'));
          final res = await req.close();
          expect(res.statusCode, HttpStatus.ok);
          expect(res.headers.contentType?.mimeType, 'image/png');
          expect(res.headers.value('access-control-allow-origin'), '*');
          final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
          expect(bytes.length, greaterThan(8));
          expect(bytes.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
        } finally {
          client.close();
        }
      }, _DirectHttpOverrides());

      // Verify CastSessionService.connectToCastDevice completes full Castv2 flow
      final inboundCtrl = StreamController<List<int>>();
      final serverDecoder = CastFrameStreamDecoder();
      service.castV2ClientFactoryOverride = (dev) async {
        return CastV2Client.fromTransport(
          inbound: inboundCtrl.stream,
          sendRaw: (bytes) {
            for (final msg in serverDecoder.addChunk(bytes)) {
              final j = msg.jsonPayload;
              if (msg.namespace == CastV2Client.nsReceiver &&
                  j?['type'] == 'LAUNCH') {
                inboundCtrl.add(
                  CastMessageCodec.encodeFrame(
                    CastMessage(
                      sourceId: 'receiver-0',
                      destinationId: 'sender-0',
                      namespace: CastV2Client.nsReceiver,
                      payloadUtf8: jsonEncode({
                        'type': 'RECEIVER_STATUS',
                        'requestId': j?['requestId'],
                        'status': {
                          'applications': [
                            {'transportId': 'cast-tx-1', 'sessionId': 's-1'}
                          ],
                        },
                      }),
                    ),
                  ),
                );
              } else if (msg.namespace == CastV2Client.nsMedia &&
                  j?['type'] == 'LOAD') {
                inboundCtrl.add(
                  CastMessageCodec.encodeFrame(
                    CastMessage(
                      sourceId: 'cast-tx-1',
                      destinationId: 'sender-0',
                      namespace: CastV2Client.nsMedia,
                      payloadUtf8: jsonEncode({
                        'type': 'MEDIA_STATUS',
                        'requestId': j?['requestId'],
                        'status': [
                          {'playerState': 'PLAYING'}
                        ],
                      }),
                    ),
                  ),
                );
              }
            }
          },
          onClose: () async => inboundCtrl.close(),
        );
      };

      final dev = DiscoveredCastDevice(
        id: 'cc-test-1',
        name: 'Living Room TV',
        model: 'Chromecast Ultra',
        host: '127.0.0.1',
        port: 8009,
        protocol: 'chromecast',
      );
      final outcome = await service.connectToCastDevice(dev);
      expect(outcome.connectedDirect, isTrue);
      expect(service.isCasting, isTrue);
      expect(service.state.transport, 'chromecast_castv2');
      expect(service.state.deviceName, 'Living Room TV');

      await service.disconnect();
      expect(service.isCasting, isFalse);
    });
  });

  group('Astro Stickers, Google Messages, iMessage & Cast UI', () {
    test('Rust FFI sticker & stage PNG bridge works when native lib is loaded', () {
      if (!ParabolaBridge.isAvailable) return;
      final templates = ParabolaBridge().listStickerTemplates();
      expect(templates.length, 16);
      expect(templates.map((t) => t['id']), contains('mercury_retrograde'));

      final sticker = ParabolaBridge().renderAstroSticker({
        'template': 'natal_wheel',
        'jdUt': 2451545.0,
        'hasLocation': true,
        'transparentDieCut': true,
      });
      expect(sticker, isNotNull);
      expect((sticker!['deepLinkUri'] as String), startsWith('parabola://v1/sticker?'));
      expect((sticker['altText'] as String), contains('Sun in'));
      final png = base64Decode(sticker['pngBase64'] as String);
      expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

      final stagePng = ParabolaBridge().renderCastStagePng(width: 640, height: 360);
      expect(stagePng, isNotNull);
      expect(stagePng!.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    });

    for (final size in const [Size(360, 800), Size(1280, 800)]) {
      testWidgets('AstroStickerSheet renders & triggers share/gmsg/pack at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        ParabolaFeatureGates.debugOverrideMessagingStickersEnabled = true;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final sharedCalls = <bool>[];
        var packSynced = false;

        ParabolaPlatformService.instance.getMessagingCapabilitiesOverride = () async =>
            const MessagingCapabilities(
              platform: 'android',
              googleMessagesAvailable: true,
              stickerPackAuthority: 'science.deptoftheunseen.parabola.stickers',
              stagingDir: '/tmp/parabola_test_stickers',
            );
        ParabolaPlatformService.instance.shareRichStickerOverride = ({
          required String filePath,
          required String title,
          required String altText,
          required String deepLinkUri,
          bool preferGoogleMessages = false,
        }) async {
          sharedCalls.add(preferGoogleMessages);
          return true;
        };
        ParabolaPlatformService.instance.stageNativeStickerPackOverride = ({
          required double jdUt,
          bool hasLocation = true,
          double lat = 51.4779,
          double lon = -0.0015,
          String hsys = 'W',
          String? title,
        }) async {
          packSynced = true;
          return {
            'items': [
              {'template': 'natal_wheel'},
              {'template': 'big_three_badge'},
            ],
          };
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showAstroStickerSheet(
                    ctx,
                    jdUt: 2461041.5,
                    title: 'New Year 2026',
                  ),
                  child: const Text('OpenStickers'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenStickers'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('astro_sticker_sheet')), findsOneWidget);
        expect(find.byKey(const Key('sticker_template_big_three_badge')), findsOneWidget);
        expect(find.byKey(const Key('share_google_messages_btn')), findsOneWidget);

        final moonChip = find.byKey(const Key('sticker_template_moon_phase'));
        await tester.ensureVisible(moonChip);
        await tester.pumpAndSettle();
        await tester.tap(moonChip);
        await tester.pumpAndSettle();

        final shareBtn = find.byKey(const Key('share_rich_sticker_btn'));
        await tester.ensureVisible(shareBtn);
        await tester.pumpAndSettle();
        await tester.tap(shareBtn);
        await tester.pumpAndSettle();

        final gmsgBtn = find.byKey(const Key('share_google_messages_btn'));
        await tester.ensureVisible(gmsgBtn);
        await tester.pumpAndSettle();
        await tester.tap(gmsgBtn);
        await tester.pumpAndSettle();

        final syncBtn = find.byKey(const Key('sync_sticker_pack_btn'));
        await tester.ensureVisible(syncBtn);
        await tester.pumpAndSettle();
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();

        expect(sharedCalls, [false, true]);
        expect(packSynced, isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Messaging stickers are release-gated by default in QrShareSheet and showAstroStickerSheet', (tester) async {
      expect(ParabolaFeatureGates.messagingStickersEnabled, isFalse);

      final rows = List.generate(
        21,
        (r) => List.generate(21, (c) => (r + c).isEven ? '1' : '0').join(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showQrShareSheet(
                      ctx,
                      chartInput: const {'jd_ut': 2451545.0, 'lat': 40.71, 'lon': -74.0},
                      initialBundle: {
                        'title': 'Gated Stickers QR',
                        'primaryUri': 'parabola://v1/chart?t=test',
                        'allUrisText': 'parabola://v1/chart?t=test',
                        'kind': 'chart',
                        'isMultipart': false,
                        'omittedMediaCount': 0,
                        'frames': [
                          {
                            'index': 1,
                            'total': 1,
                            'uri': 'parabola://v1/chart?t=test',
                            'size': 21,
                            'rows': rows,
                          }
                        ],
                      },
                    ),
                    child: const Text('OpenGatedQr'),
                  ),
                  ElevatedButton(
                    onPressed: () => showAstroStickerSheet(
                      ctx,
                      jdUt: 2451545.0,
                      title: 'Blocked Stickers',
                    ),
                    child: const Text('BlockedStickers'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('BlockedStickers'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('astro_sticker_sheet')), findsNothing);

      await tester.tap(find.text('OpenGatedQr'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('open_sticker_studio_btn')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('QrShareSheet opens AstroStickerSheet via Stickers & Messages button', (tester) async {
      ParabolaFeatureGates.debugOverrideMessagingStickersEnabled = true;
      ParabolaPlatformService.instance.getMessagingCapabilitiesOverride = () async =>
          const MessagingCapabilities(platform: 'ios', iMessageExtensionAvailable: true);

      final rows = List.generate(
        21,
        (r) => List.generate(21, (c) => (r + c).isEven ? '1' : '0').join(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showQrShareSheet(
                  ctx,
                  chartInput: const {'jd_ut': 2451545.0, 'lat': 40.71, 'lon': -74.0},
                  initialBundle: {
                    'title': 'NYC Chart',
                    'primaryUri': 'parabola://v1/chart?t=test',
                    'allUrisText': 'parabola://v1/chart?t=test',
                    'kind': 'chart',
                    'isMultipart': false,
                    'omittedMediaCount': 0,
                    'frames': [
                      {
                        'index': 1,
                        'total': 1,
                        'uri': 'parabola://v1/chart?t=test',
                        'size': 21,
                        'rows': rows,
                      }
                    ],
                  },
                ),
                child: const Text('OpenQrShare'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenQrShare'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final btn = find.byKey(const Key('open_sticker_studio_btn'));
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('astro_sticker_sheet')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CastConnectSheet stays shut when gated and connects when enabled', (tester) async {
      ParabolaFeatureGates.debugOverrideCastingEnabled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showCastConnectSheet(ctx),
                child: const Text('GatedCast'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('GatedCast'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cast_connect_sheet')), findsNothing);

      ParabolaFeatureGates.debugOverrideCastingEnabled = true;
      addTearDown(ParabolaFeatureGates.resetForTest);

      final service = CastSessionService.instance;
      final dev = DiscoveredCastDevice(
        id: 'chromecast-1',
        name: 'Observatory OLED',
        model: 'Google TV',
        host: '127.0.0.1',
        port: 8009,
        protocol: 'chromecast',
      );
      ParabolaPlatformService.instance.discoverCastDevicesOverride =
          ({int timeoutMs = 1500}) async => [dev];

      final inboundCtrl = StreamController<List<int>>();
      final serverDecoder = CastFrameStreamDecoder();
      service.castV2ClientFactoryOverride = (d) async {
        return CastV2Client.fromTransport(
          inbound: inboundCtrl.stream,
          sendRaw: (bytes) {
            for (final msg in serverDecoder.addChunk(bytes)) {
              final j = msg.jsonPayload;
              if (msg.namespace == CastV2Client.nsReceiver && j?['type'] == 'LAUNCH') {
                inboundCtrl.add(
                  CastMessageCodec.encodeFrame(
                    CastMessage(
                      sourceId: 'receiver-0',
                      destinationId: 'sender-0',
                      namespace: CastV2Client.nsReceiver,
                      payloadUtf8: jsonEncode({
                        'type': 'RECEIVER_STATUS',
                        'requestId': j?['requestId'],
                        'status': {
                          'applications': [
                            {'transportId': 'tv-tx-1', 'sessionId': 's-tv'}
                          ],
                        },
                      }),
                    ),
                  ),
                );
              } else if (msg.namespace == CastV2Client.nsMedia && j?['type'] == 'LOAD') {
                inboundCtrl.add(
                  CastMessageCodec.encodeFrame(
                    CastMessage(
                      sourceId: 'tv-tx-1',
                      destinationId: 'sender-0',
                      namespace: CastV2Client.nsMedia,
                      payloadUtf8: jsonEncode({
                        'type': 'MEDIA_STATUS',
                        'requestId': j?['requestId'],
                        'status': [
                          {'playerState': 'PLAYING'}
                        ],
                      }),
                    ),
                  ),
                );
              }
            }
          },
          onClose: () async => inboundCtrl.close(),
        );
      };

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showCastConnectSheet(ctx),
                child: const Text('OpenCastSheet'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenCastSheet'));
      await tester.pump();
      for (var i = 0; i < 15 && find.byKey(const Key('cast_connect_device_chromecast-1')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      final castBtn = find.byKey(const Key('cast_connect_device_chromecast-1'));
      expect(castBtn, findsOneWidget);
      await tester.ensureVisible(castBtn);
      await tester.pumpAndSettle();
      await tester.tap(castBtn);
      for (var i = 0; i < 20 && !service.isCasting; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(service.isCasting, isTrue);
      expect(service.state.transport, 'chromecast_castv2');
      expect(tester.takeException(), isNull);

      await tester.runAsync(() => service.resetForTest());
      await tester.pump();
    });
  });

  group('Sticker Chart Context Resolution (Non-Transit Epoch Integrity)', () {
    test('resolveStickerChartContext prefers natal/event chart over transit nowUtcJd()', () {
      // 1985-06-15 09:30:00 UTC -> JD ~ 2446231.895833
      const expected1985Jd = 2446231.8958333335;

      // Case A: Case chart lookup via caseId & chartId (when chartInput is null)
      final fromCase = resolveStickerChartContext(
        caseId: 'case_alice',
        chartId: 'ch_natal',
        caseLookup: (id) => {
          'id': id,
          'title': 'Alice Case',
          'primaryChartId': 'ch_natal',
          'charts': [
            {
              'id': 'ch_natal',
              'label': 'Alice Natal',
              'jdUt': expected1985Jd,
              'lat': 40.7128,
              'lon': -74.006,
              'locationKnown': true,
              'hsys': 'P',
              'siderealAyanamsa': 1,
            },
          ],
        },
      );
      expect(fromCase.jdUt, closeTo(expected1985Jd, 1e-6));
      expect(fromCase.lat, closeTo(40.7128, 1e-4));
      expect(fromCase.hsys, 'P');
      expect(fromCase.siderealAyanamsa, 1);
      expect(fromCase.title, 'Alice Natal');

      // Case B: chartInput carrying calendar date/time without explicit jdUt
      final fromYmd = resolveStickerChartContext(
        chartInput: const {
          'label': 'Historical Event',
          'year': 1985,
          'month': 6,
          'day': 15,
          'timeType': 'EXACT',
          'timeStr': '09:30:00',
          'lat': 51.5,
          'lon': -0.1,
        },
      );
      expect(fromYmd.jdUt, closeTo(expected1985Jd, 1e-5));
      expect(fromYmd.title, 'Historical Event');
    });

    testWidgets('QrShareSheet opens AstroStickerSheet with chart epoch instead of current transit time', (tester) async {
      ParabolaFeatureGates.debugOverrideMessagingStickersEnabled = true;
      ParabolaPlatformService.instance.getMessagingCapabilitiesOverride = () async =>
          const MessagingCapabilities(platform: 'ios', iMessageExtensionAvailable: true);

      final rows = List.generate(
        21,
        (r) => List.generate(21, (c) => (r + c).isEven ? '1' : '0').join(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showQrShareSheet(
                  ctx,
                  chartInput: const {
                    'label': 'Maya Natal',
                    'year': 1985,
                    'month': 6,
                    'day': 15,
                    'timeType': 'EXACT',
                    'timeStr': '09:30:00',
                    'lat': 40.71,
                    'lon': -74.0,
                  },
                  initialBundle: {
                    'title': 'Maya Natal',
                    'primaryUri': 'parabola://v1/chart?t=test',
                    'allUrisText': 'parabola://v1/chart?t=test',
                    'kind': 'chart',
                    'isMultipart': false,
                    'omittedMediaCount': 0,
                    'frames': [
                      {
                        'index': 1,
                        'total': 1,
                        'uri': 'parabola://v1/chart?t=test',
                        'size': 21,
                        'rows': rows,
                      }
                    ],
                  },
                ),
                child: const Text('OpenNatalQr'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenNatalQr'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final btn = find.byKey(const Key('open_sticker_studio_btn'));
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('astro_sticker_sheet')), findsOneWidget);
      final epochWidget = tester.widget<Text>(
        find.byKey(const Key('sticker_sheet_epoch_text')),
      );
      expect(epochWidget.data, contains('1985-06-15 09:30'));
      expect(find.textContaining('2446231.'), findsWidgets);
      expect(find.textContaining('2026-'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
