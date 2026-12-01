import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../screens/acg_globe_painter.dart';
import 'production_models.dart';
import 'production_stage_host.dart';

/// Worker handshake token length; must match `WORKER_TOKEN_LEN` in
/// `src/media_production.rs`.
const int _workerTokenLength = 32;

/// Ensures fonts and ACG vector meshes are loaded prior to frame 0 so
/// offscreen renders match interactive builds cleanly.
Future<void> ensureMediaAssetsPreloaded() async {
  try {
    final loader = FontLoader('AstroSymbols')
      ..addFont(rootBundle.load('assets/fonts/DejaVuSans.ttf'))
      ..addFont(rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'));
    await loader.load();
    await Future<void>.delayed(Duration.zero);
  } catch (_) {
    // Tests running without full asset bundles fall back cleanly to system glyphs.
  }
  WorldVectorMesh.instance;
}

class CapturedFramePacket {
  final int frameIndex;
  final int width;
  final int height;
  final int layoutPaintUs;
  final int rasterUs;
  final int readbackUs;
  final bool vsyncStalled;
  final Uint8List rgbaBytes;

  const CapturedFramePacket({
    required this.frameIndex,
    required this.width,
    required this.height,
    required this.layoutPaintUs,
    required this.rasterUs,
    required this.readbackUs,
    required this.vsyncStalled,
    required this.rgbaBytes,
  });
}

/// Independent Flutter offscreen rendering pipeline driven deterministically
/// via direct `BuildOwner` + `PipelineOwner` + `RenderRepaintBoundary` capture.
class OffscreenStageRenderer {
  final ValueNotifier<MediaFrameCommand> frameNotifier =
      ValueNotifier<MediaFrameCommand>(const MediaFrameCommand());
  final ValueNotifier<MediaSceneStaticData> staticNotifier =
      ValueNotifier<MediaSceneStaticData>(const MediaSceneStaticData());

  late final PipelineOwner _pipelineOwner;
  late final BuildOwner _buildOwner;
  late final RenderRepaintBoundary _repaintBoundary;
  late final RenderView _renderView;
  late final RenderObjectToWidgetElement<RenderBox> _rootElement;
  bool _initialized = false;
  int _lastW = 0;
  int _lastH = 0;
  final bool presentToView;

  OffscreenStageRenderer({this.presentToView = false});

  void _ensureInitialized(int width, int height) {
    if (_initialized) {
      if (width != _lastW || height != _lastH) {
        _lastW = width;
        _lastH = height;
        _renderView.configuration = _viewConfigFor(width, height);
      }
      return;
    }

    _lastW = width;
    _lastH = height;
    _pipelineOwner = PipelineOwner();
    _buildOwner = BuildOwner(focusManager: FocusManager())
      ..onBuildScheduled = () {};
    _repaintBoundary = RenderRepaintBoundary();

    final views = WidgetsBinding.instance.platformDispatcher.views;
    final view = views.isNotEmpty
        ? views.first
        : WidgetsBinding.instance.platformDispatcher.implicitView!;

    _renderView = RenderView(
      view: view,
      configuration: _viewConfigFor(width, height),
      child: _repaintBoundary,
    )..automaticSystemUiAdjustment = false;

    _pipelineOwner.rootNode = _renderView;
    _renderView.prepareInitialFrame();

    _rootElement = RenderObjectToWidgetAdapter<RenderBox>(
      container: _repaintBoundary,
      debugShortDescription: '[parabola-media-stage]',
      child: ProductionStageHost(
        frameListenable: frameNotifier,
        staticListenable: staticNotifier,
      ),
    ).attachToRenderTree(_buildOwner);

    _initialized = true;
  }

  static ViewConfiguration _viewConfigFor(int width, int height) {
    final size = Size(width.toDouble(), height.toDouble());
    final tight = BoxConstraints.tight(size);
    return ViewConfiguration(
      logicalConstraints: tight,
      physicalConstraints: tight,
      devicePixelRatio: 1.0,
    );
  }

  void setStaticData(MediaSceneStaticData data) {
    staticNotifier.value = data;
  }

  Future<CapturedFramePacket> renderAndCapture(MediaFrameCommand cmd) async {
    _ensureInitialized(cmd.width, cmd.height);
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle &&
        (SchedulerBinding.instance.hasScheduledFrame ||
            SchedulerBinding.instance.transientCallbackCount > 0)) {
      final ts = Duration(microseconds: cmd.timestampUs);
      SchedulerBinding.instance.handleBeginFrame(ts);
      SchedulerBinding.instance.handleDrawFrame();
    }
    frameNotifier.value = cmd;

    final layoutSw = Stopwatch()..start();
    _buildOwner.buildScope(_rootElement);
    _pipelineOwner.flushLayout();
    _pipelineOwner.flushCompositingBits();
    _pipelineOwner.flushPaint();
    _buildOwner.finalizeTree();
    layoutSw.stop();

    if (presentToView) {
      try {
        _renderView.compositeFrame();
      } catch (_) {}
    }

    bool vsyncStalled = false;
    final rasterSw = Stopwatch()..start();
    final ui.Image image;
    switch (cmd.captureMethod) {
      case MediaCaptureMethod.windowVsyncScheduled:
        try {
          _renderView.compositeFrame();
        } catch (_) {}
        SchedulerBinding.instance.scheduleFrame();
        vsyncStalled = await Future.any<bool>([
          SchedulerBinding.instance.endOfFrame.then((_) => false),
          Future<bool>.delayed(const Duration(milliseconds: 350), () => true),
        ]);
        image = _repaintBoundary.toImageSync(pixelRatio: 1.0);
        break;
      case MediaCaptureMethod.repaintBoundaryAsync:
        image = await _repaintBoundary.toImage(pixelRatio: 1.0);
        break;
      case MediaCaptureMethod.sceneSync:
        image = _repaintBoundary.toImageSync(pixelRatio: 1.0);
        break;
    }
    rasterSw.stop();

    final readbackSw = Stopwatch()..start();
    final ByteData? byteData =
        await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    readbackSw.stop();
    image.dispose();

    if (byteData == null) {
      throw StateError(
        'Failed to read rawRgba pixels for frame ${cmd.frameIndex} (${cmd.width}x${cmd.height})',
      );
    }

    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );

    return CapturedFramePacket(
      frameIndex: cmd.frameIndex,
      width: cmd.width,
      height: cmd.height,
      layoutPaintUs: layoutSw.elapsedMicroseconds,
      rasterUs: rasterSw.elapsedMicroseconds,
      readbackUs: readbackSw.elapsedMicroseconds,
      vsyncStalled: vsyncStalled,
      rgbaBytes: bytes,
    );
  }

  void dispose() {
    if (_initialized) {
      _buildOwner.finalizeTree();
      _renderView.dispose();
    }
    frameNotifier.dispose();
    staticNotifier.dispose();
  }
}

/// Worker loop executed when PARABOLA launches with `--parabola-media-worker`
/// or `PARABOLA_MEDIA_WORKER=1`. Communicates over `PARABOLA_MEDIA_SOCKET`.
Future<void> runMediaProductionWorker(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await ensureMediaAssetsPreloaded();

  final sockPath = Platform.environment['PARABOLA_MEDIA_SOCKET'];
  if (sockPath == null || sockPath.isEmpty) {
    stderr.writeln('PARABOLA_MEDIA_SOCKET is not set.');
    exit(2);
  }

  // Proves to the Rust controller that this is the worker it spawned. The
  // Windows transport is a loopback TCP port any local process could dial, so
  // the first bytes on the socket are this per-spawn secret.
  final token = Platform.environment['PARABOLA_MEDIA_TOKEN'];
  if (token == null || token.length != _workerTokenLength) {
    stderr.writeln('PARABOLA_MEDIA_TOKEN is not set or malformed.');
    exit(2);
  }

  final surfaceMode = Platform.environment['PARABOLA_MEDIA_SURFACE'] ?? 'invisible';
  final renderer = OffscreenStageRenderer(
    presentToView: surfaceMode == 'visible',
  );

  Socket? sock;
  try {
    sock = await _connectWorkerSocket(sockPath);
    sock.add(utf8.encode(token));
    await sock.flush();
  } catch (e) {
    stderr.writeln('Failed to connect media socket $sockPath: $e');
    exit(3);
  }

  final reader = _SocketFrameReader(sock);
  try {
    while (true) {
      final msgTypeBytes = await reader.readExact(1);
      if (msgTypeBytes == null) break; // clean EOF
      final msgType = msgTypeBytes[0];

      final lenBytes = await reader.readExact(4);
      if (lenBytes == null) break;
      final payloadLen = ByteData.sublistView(lenBytes).getUint32(0, Endian.little);
      final payloadBytes =
          payloadLen > 0 ? await reader.readExact(payloadLen) : Uint8List(0);
      if (payloadBytes == null) break;

      if (msgType == 9) {
        // Shutdown
        sock.add(Uint8List.fromList([0, 0, 0, 0, 0]));
        await sock.flush();
        break;
      }

      try {
        if (msgType == 1) {
          final jsonMap =
              jsonDecode(utf8.decode(payloadBytes)) as Map<String, dynamic>;
          renderer.setStaticData(MediaSceneStaticData.fromJson(jsonMap));
          sock.add(Uint8List.fromList([0, 0, 0, 0, 0]));
        } else if (msgType == 2) {
          final jsonMap =
              jsonDecode(utf8.decode(payloadBytes)) as Map<String, dynamic>;
          final cmd = MediaFrameCommand.fromJson(jsonMap);
          final packet = await renderer.renderAndCapture(cmd);

          final hdr = ByteData(32);
          hdr.setUint8(0, 0); // status = ok
          hdr.setUint8(1, packet.vsyncStalled ? 1 : 0);
          hdr.setUint16(2, 0, Endian.little);
          hdr.setUint32(4, packet.layoutPaintUs, Endian.little);
          hdr.setUint32(8, packet.rasterUs, Endian.little);
          hdr.setUint32(12, packet.readbackUs, Endian.little);
          hdr.setUint64(16, packet.frameIndex, Endian.little);
          hdr.setUint64(24, packet.rgbaBytes.length, Endian.little);
          sock.add(hdr.buffer.asUint8List());
          sock.add(packet.rgbaBytes);
        } else {
          _sendError(sock, 'Unknown media worker opcode $msgType');
        }
      } catch (e, st) {
        _sendError(sock, 'Worker error: $e\n$st');
      }
      await sock.flush();
    }
  } finally {
    await sock.close();
    renderer.dispose();
  }
  exit(0);
}

/// Connects to the render worker over whichever transport PARABOLA chose for
/// this platform. On Linux/macOS `PARABOLA_MEDIA_SOCKET` is a Unix domain
/// socket path; on Windows it is a `127.0.0.1:<port>` TCP address (Windows has
/// no Unix domain sockets in the Dart VM). A `host:port` value is therefore
/// treated as TCP everywhere, so the same worker can serve a Windows build.
Future<Socket> _connectWorkerSocket(String sockPath) {
  final tcp = RegExp(r'^([^/]+):(\d+)$').firstMatch(sockPath);
  if (Platform.isWindows || tcp != null) {
    final host = tcp?.group(1) ?? sockPath.split(':').first;
    final port = tcp != null
        ? int.parse(tcp.group(2)!)
        : int.tryParse(sockPath.split(':').last) ?? 0;
    if (host.isEmpty || port == 0) {
      return Future.error(
        'Invalid TCP media socket address "$sockPath" (expected host:port)',
      );
    }
    return Socket.connect(host, port);
  }
  return Socket.connect(
    InternetAddress(sockPath, type: InternetAddressType.unix),
    0,
  );
}

void _sendError(Socket sock, String message) {
  final errBytes = utf8.encode(message);
  final hdr = ByteData(5);
  hdr.setUint8(0, 1); // status = error
  hdr.setUint32(1, errBytes.length, Endian.little);
  sock.add(hdr.buffer.asUint8List());
  sock.add(errBytes);
}

class _SocketFrameReader {
  final Socket _socket;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  late final StreamSubscription<Uint8List> _sub;
  Completer<void>? _waiter;
  bool _done = false;
  Object? _error;

  _SocketFrameReader(this._socket) {
    _sub = _socket.listen(
      (chunk) {
        _buffer.add(chunk);
        _waiter?.complete();
        _waiter = null;
      },
      onError: (Object err) {
        _error = err;
        _done = true;
        _waiter?.complete();
        _waiter = null;
      },
      onDone: () {
        _done = true;
        _waiter?.complete();
        _waiter = null;
      },
      cancelOnError: true,
    );
  }

  Future<Uint8List?> readExact(int count) async {
    while (_buffer.length < count) {
      if (_error != null) {
        throw _error!;
      }
      if (_done) {
        await _sub.cancel();
        return null;
      }
      _waiter ??= Completer<void>();
      await _waiter!.future;
    }
    final all = _buffer.takeBytes();
    final head = Uint8List.sublistView(all, 0, count);
    if (all.length > count) {
      _buffer.add(Uint8List.sublistView(all, count));
    }
    return head;
  }
}
