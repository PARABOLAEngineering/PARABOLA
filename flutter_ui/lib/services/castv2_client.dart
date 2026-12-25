import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Google Cast V2 wire frame matching `extensions.api.cast_channel.CastMessage`.
class CastMessage {
  final int protocolVersion;
  final String sourceId;
  final String destinationId;
  final String namespace;
  final int payloadType;
  final String? payloadUtf8;
  final Uint8List? payloadBinary;

  const CastMessage({
    this.protocolVersion = 0, // CASTV2_1_0
    this.sourceId = 'sender-0',
    required this.destinationId,
    required this.namespace,
    this.payloadType = 0, // STRING
    this.payloadUtf8,
    this.payloadBinary,
  });

  Map<String, dynamic>? get jsonPayload {
    final raw = payloadUtf8;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }
}

/// Zero-dependency length-prefixed Protobuf encoder/decoder for Castv2 TLS streams.
class CastMessageCodec {
  static void _writeVarint(BytesBuilder bb, int value) {
    var v = value;
    while (v >= 0x80) {
      bb.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    bb.addByte(v & 0x7F);
  }

  static void _writeBytesField(BytesBuilder bb, int fieldNumber, Uint8List data) {
    _writeVarint(bb, (fieldNumber << 3) | 2);
    _writeVarint(bb, data.length);
    bb.add(data);
  }

  /// Encodes [msg] into Protobuf wire format without the 4-byte length header.
  static Uint8List encodeBody(CastMessage msg) {
    final bb = BytesBuilder(copy: false);
    // Field 1: protocol_version (varint)
    _writeVarint(bb, (1 << 3) | 0);
    _writeVarint(bb, msg.protocolVersion);
    // Field 2: source_id
    _writeBytesField(bb, 2, Uint8List.fromList(utf8.encode(msg.sourceId)));
    // Field 3: destination_id
    _writeBytesField(bb, 3, Uint8List.fromList(utf8.encode(msg.destinationId)));
    // Field 4: namespace
    _writeBytesField(bb, 4, Uint8List.fromList(utf8.encode(msg.namespace)));
    // Field 5: payload_type (varint)
    _writeVarint(bb, (5 << 3) | 0);
    _writeVarint(bb, msg.payloadType);
    // Field 6 or 7: payload
    if (msg.payloadUtf8 != null) {
      _writeBytesField(bb, 6, Uint8List.fromList(utf8.encode(msg.payloadUtf8!)));
    } else if (msg.payloadBinary != null) {
      _writeBytesField(bb, 7, msg.payloadBinary!);
    }
    return bb.toBytes();
  }

  /// Encodes [msg] with the Castv2 4-byte big-endian length prefix.
  static Uint8List encodeFrame(CastMessage msg) {
    final body = encodeBody(msg);
    final out = Uint8List(4 + body.length);
    final bd = ByteData.sublistView(out);
    bd.setUint32(0, body.length, Endian.big);
    out.setRange(4, out.length, body);
    return out;
  }

  static ({int value, int nextOffset})? _readVarint(Uint8List data, int offset) {
    var result = 0;
    var shift = 0;
    var i = offset;
    while (i < data.length && shift < 56) {
      final b = data[i++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) {
        return (value: result, nextOffset: i);
      }
      shift += 7;
    }
    return null;
  }

  /// Decodes a single unframed Protobuf CastMessage body.
  static CastMessage? decodeBody(Uint8List data) {
    var protocolVersion = 0;
    var sourceId = '';
    var destinationId = '';
    var namespace = '';
    var payloadType = 0;
    String? payloadUtf8;
    Uint8List? payloadBinary;

    var off = 0;
    while (off < data.length) {
      final tagRes = _readVarint(data, off);
      if (tagRes == null) return null;
      off = tagRes.nextOffset;
      final tag = tagRes.value;
      final field = tag >> 3;
      final wireType = tag & 0x07;

      if (wireType == 0) {
        final v = _readVarint(data, off);
        if (v == null) return null;
        off = v.nextOffset;
        if (field == 1) protocolVersion = v.value;
        if (field == 5) payloadType = v.value;
      } else if (wireType == 2) {
        final lenRes = _readVarint(data, off);
        if (lenRes == null) return null;
        off = lenRes.nextOffset;
        final len = lenRes.value;
        if (len < 0 || off + len > data.length) return null;
        final slice = data.sublist(off, off + len);
        off += len;
        switch (field) {
          case 2:
            sourceId = utf8.decode(slice, allowMalformed: true);
            break;
          case 3:
            destinationId = utf8.decode(slice, allowMalformed: true);
            break;
          case 4:
            namespace = utf8.decode(slice, allowMalformed: true);
            break;
          case 6:
            payloadUtf8 = utf8.decode(slice, allowMalformed: true);
            break;
          case 7:
            payloadBinary = Uint8List.fromList(slice);
            break;
        }
      } else {
        // Unsupported wire type
        return null;
      }
    }

    if (namespace.isEmpty) return null;
    return CastMessage(
      protocolVersion: protocolVersion,
      sourceId: sourceId,
      destinationId: destinationId,
      namespace: namespace,
      payloadType: payloadType,
      payloadUtf8: payloadUtf8,
      payloadBinary: payloadBinary,
    );
  }
}

/// Reassembles fragmented/coalesced Castv2 length-prefixed TCP chunks into whole frames.
class CastFrameStreamDecoder {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  List<CastMessage> addChunk(List<int> chunk) {
    if (chunk.isNotEmpty) {
      _buffer.add(chunk);
    }
    var bytes = _buffer.toBytes();
    final out = <CastMessage>[];
    var off = 0;

    while (off + 4 <= bytes.length) {
      final len = ByteData.sublistView(bytes, off, off + 4).getUint32(0, Endian.big);
      if (len <= 0 || len > 1024 * 1024) {
        // Invalid frame size; reset buffer
        _buffer.clear();
        return out;
      }
      if (off + 4 + len > bytes.length) break;
      final body = Uint8List.sublistView(bytes, off + 4, off + 4 + len);
      off += 4 + len;
      final decoded = CastMessageCodec.decodeBody(body);
      if (decoded != null) out.add(decoded);
    }

    if (off > 0) {
      _buffer.clear();
      if (off < bytes.length) {
        _buffer.add(Uint8List.sublistView(bytes, off));
      }
    }
    return out;
  }
}

/// Pure-Dart direct Chromecast Castv2 TLS (`port 8009`) controller.
/// What the TV agreed to receive.
class CastMirrorSession {
  static const int maxBitrate = 12000000;

  final int udpPort;
  final int senderSsrc;
  final int receiverSsrc;
  final Uint8List aesKey;
  final Uint8List aesIvMask;
  final int width;
  final int height;
  final int fps;
  final int bitrate;

  const CastMirrorSession({
    required this.udpPort,
    required this.senderSsrc,
    required this.receiverSsrc,
    required this.aesKey,
    required this.aesIvMask,
    required this.width,
    required this.height,
    required this.fps,
    required this.bitrate,
  });

  static CastMirrorSession? fromAnswer(
    Object? answer, {
    required int senderSsrc,
    required Uint8List aesKey,
    required Uint8List aesIvMask,
  }) {
    if (answer is! Map) return null;
    final port = answer['udpPort'];
    final ssrcs = answer['ssrcs'];
    final indexes = answer['sendIndexes'];
    if (port is! int || port < 1 || port > 65535) return null;
    if (ssrcs is! List || ssrcs.isEmpty || ssrcs.first is! int) return null;
    if (indexes is! List || !indexes.contains(0)) return null;
    final constraints = answer['constraints'];
    final video = constraints is Map ? constraints['video'] : null;
    final max = video is Map ? video['maxDimensions'] : null;
    // Older Chromecasts do 1080p at 30 only, so 60 needs the TV to say so.
    final maxFps = max is Map ? _rate(max['frameRate']) : 30.0;
    final full = max is! Map || ((max['width'] as num?) ?? 1920) >= 1920;
    final width = full ? 1920 : 1280;
    final height = full ? 1080 : 720;
    final pixels = video is Map ? video['maxPixelsPerSecond'] : null;
    final fast = maxFps >= 59 && (pixels is! num || pixels >= width * height * 59);
    final limit = video is Map ? video['maxBitRate'] : null;
    return CastMirrorSession(
      udpPort: port,
      senderSsrc: senderSsrc,
      receiverSsrc: ssrcs.first as int,
      aesKey: aesKey,
      aesIvMask: aesIvMask,
      width: width,
      height: height,
      fps: fast ? 60 : 30,
      bitrate: limit is num && limit > 0 ? min(limit.toInt(), maxBitrate) : maxBitrate,
    );
  }

  /// "60", "60000/1001" or 60.
  static double _rate(Object? raw) {
    final parts = '$raw'.split('/').map(double.tryParse).toList();
    final top = parts.first;
    if (top == null) return 30;
    final bottom = parts.length > 1 ? parts[1] : 1.0;
    return bottom == null || bottom == 0 ? 30 : top / bottom;
  }
}

class CastV2Client {
  static const String nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const String nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const String nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const String nsMedia = 'urn:x-cast:com.google.cast.media';
  static const String nsMirroring = 'urn:x-cast:com.google.cast.webrtc';
  static const String defaultMediaReceiverAppId = 'CC1AD845';

  /// The receiver every Chromecast has for Chrome's tab mirroring.
  static const String mirroringAppId = '0F5096E8';

  final void Function(Uint8List bytes) _sendRaw;
  final Future<void> Function()? _onClose;
  final CastFrameStreamDecoder _decoder = CastFrameStreamDecoder();
  final StreamController<CastMessage> _messagesCtrl =
      StreamController<CastMessage>.broadcast();

  StreamSubscription<List<int>>? _inboundSub;
  Timer? _heartbeatTimer;
  int _nextRequestId = 1;
  String? _mediaTransportId;
  String? _appSessionId;
  String? _wantedAppId;
  bool _closed = false;

  CastV2Client._({
    required Stream<List<int>> inbound,
    required void Function(Uint8List bytes) sendRaw,
    Future<void> Function()? onClose,
  })  : _sendRaw = sendRaw,
        _onClose = onClose {
    _inboundSub = inbound.listen(
      (chunk) {
        for (final msg in _decoder.addChunk(chunk)) {
          _handleInbound(msg);
          if (!_messagesCtrl.isClosed) {
            _messagesCtrl.add(msg);
          }
        }
      },
      onError: (_) {},
      onDone: () {
        if (!_closed) {
          close();
        }
      },
    );
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_closed) {
        sendJson(
          destinationId: 'receiver-0',
          namespace: nsHeartbeat,
          payload: const {'type': 'PING'},
        );
      }
    });
  }

  /// Connects directly to a Chromecast device over TLS port 8009 (self-signed cert accepted).
  static Future<CastV2Client> connect(
    String host, {
    int port = 8009,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final socket = await SecureSocket.connect(
      host,
      port,
      timeout: timeout,
      onBadCertificate: (_) => true,
    );
    return CastV2Client._(
      inbound: socket,
      sendRaw: (bytes) => socket.add(bytes),
      onClose: () async {
        try {
          await socket.flush();
        } catch (_) {}
        await socket.close();
      },
    );
  }

  /// Creates a CastV2Client over an arbitrary in-memory stream/sink for testing.
  factory CastV2Client.fromTransport({
    required Stream<List<int>> inbound,
    required void Function(Uint8List bytes) sendRaw,
    Future<void> Function()? onClose,
  }) {
    return CastV2Client._(
      inbound: inbound,
      sendRaw: sendRaw,
      onClose: onClose,
    );
  }

  bool get isClosed => _closed;
  String? get mediaTransportId => _mediaTransportId;
  String? get appSessionId => _appSessionId;

  Stream<CastMessage> get messages => _messagesCtrl.stream;

  void sendJson({
    required String destinationId,
    required String namespace,
    required Map<String, dynamic> payload,
    String sourceId = 'sender-0',
  }) {
    if (_closed) return;
    final frame = CastMessageCodec.encodeFrame(
      CastMessage(
        sourceId: sourceId,
        destinationId: destinationId,
        namespace: namespace,
        payloadUtf8: jsonEncode(payload),
      ),
    );
    _sendRaw(frame);
  }

  void _handleInbound(CastMessage msg) {
    if (msg.namespace == nsHeartbeat) {
      final json = msg.jsonPayload;
      if (json != null && json['type'] == 'PING') {
        sendJson(
          destinationId: msg.sourceId.isNotEmpty ? msg.sourceId : 'receiver-0',
          namespace: nsHeartbeat,
          payload: const {'type': 'PONG'},
        );
      }
    } else if (msg.namespace == nsReceiver) {
      final json = msg.jsonPayload;
      if (json != null && json['type'] == 'RECEIVER_STATUS') {
        _captureReceiverTransport(json);
      }
    }
  }

  void _captureReceiverTransport(Map<String, dynamic> statusPayload) {
    final status = statusPayload['status'];
    if (status is! Map) return;
    final apps = status['applications'];
    if (apps is! List) return;
    for (final rawApp in apps) {
      if (rawApp is! Map) continue;
      final appId = rawApp['appId']?.toString();
      if (appId != null && appId != _wantedAppId) continue;
      final tId = rawApp['transportId']?.toString();
      if (tId != null && tId.isNotEmpty) {
        _mediaTransportId = tId;
        _appSessionId = rawApp['sessionId']?.toString();
        return;
      }
    }
  }

  /// Connects to `receiver-0`, launches the Default Media Receiver (`CC1AD845`),
  /// and connects a virtual channel to the launched application's `transportId`.
  Future<String> launchDefaultMediaReceiver({
    Duration timeout = const Duration(seconds: 8),
  }) =>
      _launchApp(defaultMediaReceiverAppId, timeout);

  Future<String> _launchApp(String appId, Duration timeout) async {
    if (appId != _wantedAppId) {
      _wantedAppId = appId;
      _mediaTransportId = null;
      _appSessionId = null;
    }
    sendJson(
      destinationId: 'receiver-0',
      namespace: nsConnection,
      payload: const {
        'type': 'CONNECT',
        'origin': {},
        'userAgent': 'PARABOLA-Cast/1.0',
      },
    );

    if (_mediaTransportId != null && _mediaTransportId!.isNotEmpty) {
      sendJson(
        destinationId: _mediaTransportId!,
        namespace: nsConnection,
        payload: const {'type': 'CONNECT'},
      );
      return _mediaTransportId!;
    }

    final reqId = _nextRequestId++;
    final completer = Completer<String>();
    late StreamSubscription<CastMessage> sub;

    sub = messages.listen((msg) {
      if (msg.namespace != nsReceiver) return;
      final json = msg.jsonPayload;
      if (json == null) return;
      final type = json['type']?.toString();
      if (type == 'RECEIVER_STATUS') {
        _captureReceiverTransport(json);
        final tId = _mediaTransportId;
        if (tId != null && tId.isNotEmpty && !completer.isCompleted) {
          completer.complete(tId);
        }
      } else if (type == 'LAUNCH_ERROR' &&
          json['requestId'] == reqId &&
          !completer.isCompleted) {
        completer.completeError(
          StateError(json['reason']?.toString() ?? 'Chromecast LAUNCH_ERROR'),
        );
      }
    });

    sendJson(
      destinationId: 'receiver-0',
      namespace: nsReceiver,
      payload: {
        'type': 'LAUNCH',
        'requestId': reqId,
        'appId': appId,
      },
    );

    try {
      final tId = await completer.future.timeout(timeout);
      sendJson(
        destinationId: tId,
        namespace: nsConnection,
        payload: const {'type': 'CONNECT'},
      );
      return tId;
    } finally {
      await sub.cancel();
    }
  }

  /// Opens the TV's mirroring receiver and agrees on one H.264 video stream.
  /// Returns null if the TV declines.
  Future<CastMirrorSession?> startMirroring({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final tId = await _launchApp(mirroringAppId, timeout);
    final rng = Random.secure();
    Uint8List bytes16() => Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    String hex(Uint8List b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
    final key = bytes16();
    final ivMask = bytes16();
    final ssrc = 1 + rng.nextInt(1 << 30);
    final seq = _nextRequestId++;
    final reply = messages
        .where((m) => m.namespace == nsMirroring)
        .map((m) => m.jsonPayload)
        .firstWhere((j) => j?['type'] == 'ANSWER' && (j?['seqNum'] ?? seq) == seq)
        .timeout(timeout);
    sendJson(
      destinationId: tId,
      namespace: nsMirroring,
      payload: {
        'type': 'OFFER',
        'seqNum': seq,
        'offer': {
          'castMode': 'mirroring',
          'receiverGetStatus': true,
          'supportedStreams': [
            {
              'index': 0,
              'type': 'video_source',
              'codecName': 'h264',
              'rtpProfile': 'cast',
              'rtpPayloadType': 96,
              'ssrc': ssrc,
              'maxFrameRate': '60000/1000',
              'timeBase': '1/90000',
              'maxBitRate': CastMirrorSession.maxBitrate,
              'resolutions': [
                {'width': 1920, 'height': 1080},
              ],
              // Milliseconds from phone to picture: enough to resend a lost packet.
              'targetDelay': 100,
              'aesKey': hex(key),
              'aesIvMask': hex(ivMask),
            },
          ],
        },
      },
    );
    final answer = await reply;
    if (answer?['result'] != 'ok') return null;
    return CastMirrorSession.fromAnswer(answer?['answer'], senderSsrc: ssrc, aesKey: key, aesIvMask: ivMask);
  }

  /// Loads PARABOLA's LAN `/stage_frame.png` image URL onto the active Chromecast session.
  Future<bool> loadStageFrame({
    required String imageUrl,
    required String title,
    String subtitle = '',
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final tId = await launchDefaultMediaReceiver(timeout: timeout);
    final reqId = _nextRequestId++;
    final completer = Completer<bool>();
    late StreamSubscription<CastMessage> sub;

    sub = messages.listen((msg) {
      if (msg.namespace != nsMedia) return;
      final json = msg.jsonPayload;
      if (json == null) return;
      final type = json['type']?.toString();
      if (type == 'MEDIA_STATUS' && !completer.isCompleted) {
        completer.complete(true);
      } else if ((type == 'LOAD_FAILED' || type == 'INVALID_REQUEST') &&
          json['requestId'] == reqId &&
          !completer.isCompleted) {
        completer.complete(false);
      }
    });

    sendJson(
      destinationId: tId,
      namespace: nsMedia,
      payload: {
        'type': 'LOAD',
        'requestId': reqId,
        'autoplay': true,
        'media': {
          'contentId': imageUrl,
          'contentType': 'image/png',
          'streamType': 'BUFFERED',
          'metadata': {
            'metadataType': 4, // PhotoMediaMetadata
            'title': title,
            'subtitle': subtitle,
          },
        },
      },
    );

    try {
      return await completer.future.timeout(timeout, onTimeout: () => true);
    } finally {
      await sub.cancel();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    if (_mediaTransportId != null) {
      try {
        final closeFrame = CastMessageCodec.encodeFrame(
          CastMessage(
            sourceId: 'sender-0',
            destinationId: _mediaTransportId!,
            namespace: nsConnection,
            payloadUtf8: '{"type":"CLOSE"}',
          ),
        );
        _sendRaw(closeFrame);
      } catch (_) {}
    }

    await _inboundSub?.cancel();
    _inboundSub = null;
    try {
      await _onClose?.call();
    } catch (_) {}
    if (!_messagesCtrl.isClosed) {
      await _messagesCtrl.close();
    }
  }
}
