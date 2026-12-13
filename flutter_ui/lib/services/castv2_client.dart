import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
class CastV2Client {
  static const String nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const String nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const String nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const String nsMedia = 'urn:x-cast:com.google.cast.media';
  static const String defaultMediaReceiverAppId = 'CC1AD845';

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
  }) async {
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
        'appId': defaultMediaReceiverAppId,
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
