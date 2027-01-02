import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/services/cast_session_service.dart';
import 'package:flutter_ui/services/cast_stage.dart';
import 'package:flutter_ui/services/castv2_client.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/widgets/cast_trackpad.dart';

const _channel = 'science.deptoftheunseen.parabola/external_stage';

/// A TV that agrees to mirroring, or declines it.
class _FakeTv {
  _FakeTv({this.accepts = true, this.video});
  final bool accepts;
  final Map<String, Object?>? video;
  final inbound = StreamController<List<int>>();
  final sent = <Map<String, dynamic>>[];
  final _decoder = CastFrameStreamDecoder();

  late final CastV2Client client = CastV2Client.fromTransport(
    inbound: inbound.stream,
    sendRaw: (bytes) {
      for (final m in _decoder.addChunk(bytes)) {
        final j = m.jsonPayload ?? {};
        sent.add(j);
        if (j['type'] == 'LAUNCH') {
          _reply(CastV2Client.nsReceiver, {
            'type': 'RECEIVER_STATUS',
            'requestId': j['requestId'],
            'status': {
              'applications': [
                {'appId': 'SOMETHING', 'transportId': 'other', 'sessionId': 'x'},
                {'appId': j['appId'], 'transportId': 'app-1', 'sessionId': 's'},
              ],
            },
          });
        } else if (j['type'] == 'OFFER') {
          _reply(CastV2Client.nsMirroring, {
            'type': 'ANSWER',
            'seqNum': j['seqNum'],
            'result': accepts ? 'ok' : 'error',
            if (accepts)
              'answer': {
                'udpPort': 2345,
                'sendIndexes': [0],
                'ssrcs': [77],
                if (video != null) 'constraints': {'video': video},
              },
          });
        }
      }
    },
  );

  void _reply(String ns, Map<String, Object?> json) => inbound.add(CastMessageCodec.encodeFrame(CastMessage(
        sourceId: 'app-1', destinationId: 'sender-0', namespace: ns, payloadUtf8: jsonEncode(json))));
}

const _tvDevice = DiscoveredCastDevice(
    id: 'tv', name: 'Living Room', model: 'TV', host: '127.0.0.1', port: 8009, protocol: 'chromecast');

void main() {
  final platform = ParabolaPlatformService.instance;
  final service = CastSessionService.instance;

  tearDown(() async {
    isCastStage = false;
    CastStageHost.chart.value = null;
    await service.resetForTest();
    platform.resetTestOverrides();
    ParabolaFeatureGates.resetForTest();
  });

  test('live cast negotiates video, starts the stream and stops when the TV goes away', () async {
    final tv = _FakeTv(video: {
      'maxDimensions': {'width': 3840, 'height': 2160, 'frameRate': '60000/1000'},
      'maxBitRate': 8000000,
    });
    service.castV2ClientFactoryOverride = (_) async => tv.client;
    Map<String, Object?>? stream;
    platform.startCastStreamOverride = (args) async {
      stream = args;
      return true;
    };
    final res = await service.connectToCastDevice(_tvDevice);
    expect(res.connectedDirect, isTrue);
    expect(service.isLive, isTrue);
    expect(service.state.transport, 'chromecast_live');
    expect(tv.sent.any((m) => m['type'] == 'LAUNCH' && m['appId'] == CastV2Client.mirroringAppId), isTrue);
    expect(stream, containsPair('port', 2345));
    expect(stream, containsPair('receiverSsrc', 77));
    expect([stream!['width'], stream!['height'], stream!['fps'], stream!['bitrate']], [1920, 1080, 60, 8000000]);
    final offered = (tv.sent.firstWhere((m) => m['type'] == 'OFFER')['offer']['supportedStreams'] as List).single as Map;
    final key = stream!['aesKey'] as Uint8List;
    expect(offered['aesKey'], [for (final b in key) b.toRadixString(16).padLeft(2, '0')].join());
    expect(offered['ssrc'], stream!['senderSsrc']);

    await tv.inbound.close();
    await pumpEventQueue();
    expect(service.isLive, isFalse);
    expect(service.isCasting, isFalse);
  });

  test('a TV that says nothing about its limits gets 1080p at 30, a small one 720p', () {
    CastMirrorSession? answer(Object? constraints) => CastMirrorSession.fromAnswer({
          'udpPort': 1, 'sendIndexes': [0], 'ssrcs': [2], 'constraints': ?constraints,
        }, senderSsrc: 1, aesKey: Uint8List(16), aesIvMask: Uint8List(16));
    expect((answer(null)!.height, answer(null)!.fps), (1080, 30));
    final small = answer({'video': {'maxDimensions': {'width': 1280, 'height': 720, 'frameRate': '60'}}})!;
    expect((small.height, small.fps), (720, 60));
    expect(CastMirrorSession.fromAnswer({'udpPort': 0}, senderSsrc: 1, aesKey: Uint8List(0), aesIvMask: Uint8List(0)), isNull);
  });

  test('a TV that declines falls back instead of claiming a live stream', () async {
    service.castV2ClientFactoryOverride = (_) async => _FakeTv(accepts: false).client;
    platform.startCastStreamOverride = (_) async => fail('must not stream');
    // The fallback also launches a receiver; this fake never loads media, so only liveness matters.
    unawaited(service.connectToCastDevice(_tvDevice));
    await pumpEventQueue();
    expect(service.isLive, isFalse);
  });

  test('stopping while the LAN stage starts leaves nothing running', () async {
    Future<void> stopWhen(bool Function() ready, {String? targetHost}) async {
      final start = service.startLanStageServer(targetHost: targetHost);
      while (!ready()) {
        await Future<void>.delayed(Duration.zero);
      }
      await service.stopLanStageServer();
      expect(await start, isNull);
      expect(service.lanServerRunning, isFalse);
      expect(service.lanServerUrl, isNull);
    }

    await stopWhen(() => true); // Before the port is open.
    await stopWhen(() => service.lanServerRunning); // While the address is looked up.
    expect(await service.startLanStageServer(), isNotNull);
    await stopWhen(() => true, targetHost: '127.0.0.1'); // While a running stage is re-addressed.
  });

  testWidgets('trackpad: move, tap to click, tap-hold to drag, two fingers to scroll', (tester) async {
    final got = <String>[];
    platform.stageInputOverride = (m) => got.add(m['type'] as String);
    await tester.pumpWidget(const MaterialApp(home: CastTrackpadView()));
    final pad = tester.getCenter(find.byKey(const Key('cast_remote_trackpad')));

    await tester.tapAt(pad);
    expect(got, ['move', 'down', 'up']);
    got.clear();
    await tester.pump(const Duration(seconds: 1));

    final one = await tester.startGesture(pad);
    await one.moveBy(const Offset(40, 0), timeStamp: const Duration(milliseconds: 400));
    await one.up(timeStamp: const Duration(milliseconds: 800));
    expect(got, ['move']);
    got.clear();

    final a = await tester.startGesture(pad, pointer: 11);
    final b = await tester.startGesture(pad + const Offset(60, 0), pointer: 12);
    await a.moveBy(const Offset(0, -30));
    await a.up();
    await b.moveBy(const Offset(0, 20));
    await b.up();
    expect(got, ['panStart', 'pan', 'panEnd']);
    got.clear();

    await tester.tap(find.byKey(const Key('cast_back_btn')));
    expect(got, ['back']);
  });

  testWidgets('the TV opens what the phone opens and obeys its pointer and typing', (tester) async {
    isCastStage = true;
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1920 / 1440;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ParabolaApp());
    await tester.pump(const Duration(milliseconds: 100));

    Future<void> tell(String method, Object args) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          _channel, const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)), (_) {});
      await tester.pump();
      await tester.pump(Duration(milliseconds: method == 'onStageInput' ? 40 : 600));
    }

    Future<void> follow(List<String> pages) =>
        tell('onStageStateUpdated', jsonEncode({'pages': pages, 'settings': 0}));
    final home = StageRouteObserver.encodePage('/', null);
    final library = StageRouteObserver.encodePage('/knowledgebase', null);
    await follow([home, library]);
    await tester.pump(const Duration(seconds: 1)); // The page slides in, covering the dashboard.
    await tester.pump();
    expect(StageRouteObserver.current!.pages, [home, library]);
    expect(find.byKey(const Key('parabola_remote_control_view')), findsNothing);

    // Point at a text field, click it, type.
    final field = find.descendant(of: find.byType(TextField), matching: find.byType(EditableText)).first;
    final target = tester.getCenter(field);
    await tell('onStageInput', {'type': 'move', 'dx': target.dx - 720, 'dy': target.dy - 405});
    await tell('onStageInput', {'type': 'down'});
    await tell('onStageInput', {'type': 'up'});
    await tell('onStageInput', {'type': 'text', 'text': 'Saturn'});
    expect(tester.widget<EditableText>(field).controller.text, 'Saturn');

    // Repeating the same pages must not undo what was done on the TV.
    await tell('onStageInput', {'type': 'back'});
    await tester.pump(const Duration(milliseconds: 600));
    expect(StageRouteObserver.current!.pages, [home]);
    await follow([home, library]);
    expect(StageRouteObserver.current!.pages, [home]);
    await follow([home]);
    expect(StageRouteObserver.current!.pages, [home]);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
}
