import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Records PARABOLA's own window, with the facecam drawn inside it.
///
/// It captures the app's frames itself (a [RepaintBoundary] around the whole
/// app), so it needs no screen-capture permission, works the same on X11,
/// Wayland, macOS and Windows, and can never record other apps or
/// notifications. ffmpeg encodes the frames and records the microphone.
///
/// shortcut: desktop only; phones use the system screen recorder until a
/// native ReplayKit / MediaProjection path is added.
class ScreenRecorder extends ChangeNotifier {
  ScreenRecorder._();
  static final ScreenRecorder instance = ScreenRecorder._();

  /// Wraps the app; [startRecording] captures what is inside it.
  final GlobalKey boundaryKey = GlobalKey(debugLabel: 'screen_recorder');

  static bool get supported =>
      !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);

  bool get recording => _video != null;
  DateTime? startedAt;
  String? lastOutput;

  /// The end of ffmpeg's messages from the last recording, for diagnosis.
  String ffmpegLog = '';
  int framesWritten = 0;
  bool withMicrophone = true;

  // Facecam: shown over the app (and so in the recording) while on.
  bool facecamOn = false;
  ui.Image? facecamFrame;
  Offset facecamCenter = const Offset(0.86, 0.80); // fraction of the window
  double facecamSize = 160;
  bool facecamRound = true;
  String? facecamError;

  Process? _video;
  Process? _camera;
  Timer? _tick;
  bool _busy = false;
  int _w = 0, _h = 0;
  double _ratio = 1;
  String? _tmpOut;
  String? _finalOut;

  // ── ffmpeg ────────────────────────────────────────────────────────────

  /// PARABOLA_FFMPEG_BIN, the bundled sidecar, or ffmpeg on PATH. The
  /// sidecar has no device inputs, so the camera and microphone need a full
  /// ffmpeg; without one, recording still works, silently.
  static String ffmpegBin() {
    final env = Platform.environment['PARABOLA_FFMPEG_BIN']?.trim();
    if (env != null && env.isNotEmpty) return env;
    final dir = File(Platform.resolvedExecutable).parent.path;
    for (final name in ['ffmpeg', 'ffmpeg.exe', 'ffmpeg-parabola', 'ffmpeg-parabola.exe']) {
      final f = File('$dir${Platform.pathSeparator}$name');
      if (f.existsSync()) return f.path;
    }
    return Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  }

  Future<Set<String>> _devices(String bin) async {
    try {
      final r = await Process.run(bin, ['-hide_banner', '-devices']);
      final out = '${r.stdout}';
      return {
        for (final d in ['pulse', 'alsa', 'v4l2', 'avfoundation', 'dshow'])
          if (RegExp('^ *D.? +$d\\b', multiLine: true).hasMatch(out) ||
              out.contains(' $d ')) d,
      };
    } catch (_) {
      return {};
    }
  }

  /// Windows names its devices; take the first camera or microphone.
  Future<String?> _dshowName(String bin, String kind) async {
    try {
      final r = await Process.run(bin, ['-hide_banner', '-list_devices', 'true', '-f', 'dshow', '-i', 'dummy']);
      final m = RegExp('"([^"]+)" \\($kind\\)').firstMatch('${r.stderr}');
      return m?.group(1);
    } catch (_) {
      return null;
    }
  }

  /// The ffmpeg input arguments for the microphone on this OS, if any.
  Future<List<String>?> _micInput(String bin, Set<String> dev) async {
    if (Platform.isLinux && dev.contains('pulse')) return ['-f', 'pulse', '-i', 'default'];
    if (Platform.isLinux && dev.contains('alsa')) return ['-f', 'alsa', '-i', 'default'];
    if (Platform.isMacOS && dev.contains('avfoundation')) return ['-f', 'avfoundation', '-i', ':0'];
    if (Platform.isWindows && dev.contains('dshow')) {
      final name = await _dshowName(bin, 'audio');
      if (name != null) return ['-f', 'dshow', '-i', 'audio=$name'];
    }
    return null;
  }

  Future<List<String>?> _cameraInput(String bin, Set<String> dev) async {
    if (Platform.isLinux && dev.contains('v4l2')) {
      return ['-f', 'v4l2', '-framerate', '15', '-video_size', '640x480', '-i', '/dev/video0'];
    }
    if (Platform.isMacOS && dev.contains('avfoundation')) {
      return ['-f', 'avfoundation', '-framerate', '15', '-video_size', '640x480', '-i', '0:none'];
    }
    if (Platform.isWindows && dev.contains('dshow')) {
      final name = await _dshowName(bin, 'video');
      if (name != null) return ['-f', 'dshow', '-i', 'video=$name'];
    }
    return null;
  }

  // ── Facecam ───────────────────────────────────────────────────────────

  static const _camW = 320, _camH = 240;

  /// Starts or stops the camera preview. Returns an error code, or null.
  Future<String?> setFacecam(bool on) async {
    if (!on) {
      _camera?.kill();
      _camera = null;
      facecamOn = false;
      facecamFrame = null;
      notifyListeners();
      return null;
    }
    if (!supported) return 'unsupported';
    final bin = ffmpegBin();
    final input = await _cameraInput(bin, await _devices(bin));
    if (input == null) return facecamError = 'noCamera';
    try {
      _camera = await Process.start(bin, [
        '-hide_banner', '-loglevel', 'error', ...input,
        '-vf', 'scale=$_camW:$_camH,hflip', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-',
      ]);
    } catch (_) {
      return facecamError = 'noFfmpeg';
    }
    facecamOn = true;
    facecamError = null;
    notifyListeners();
    final frameBytes = _camW * _camH * 4;
    final pending = BytesBuilder(copy: false);
    _camera!.stdout.listen((chunk) {
      pending.add(chunk);
      if (pending.length < frameBytes) return;
      final all = pending.takeBytes();
      final start = all.length - all.length % frameBytes - frameBytes;
      final frame = Uint8List.sublistView(all, start, start + frameBytes);
      pending.add(Uint8List.sublistView(all, start + frameBytes));
      ui.decodeImageFromPixels(frame, _camW, _camH, ui.PixelFormat.rgba8888, (img) {
        final old = facecamFrame;
        facecamFrame = img;
        old?.dispose();
        notifyListeners();
      });
    });
    unawaited(_camera!.exitCode.then((_) {
      if (facecamOn) {
        facecamOn = false;
        facecamError = 'cameraStopped';
        notifyListeners();
      }
    }));
    return null;
  }

  void moveFacecam(Offset centerFraction) {
    facecamCenter = Offset(centerFraction.dx.clamp(0.05, 0.95), centerFraction.dy.clamp(0.05, 0.95));
    notifyListeners();
  }

  void setFacecamLook({double? size, bool? round}) {
    if (size != null) facecamSize = size.clamp(96.0, 360.0);
    if (round != null) facecamRound = round;
    notifyListeners();
  }

  // ── Recording ─────────────────────────────────────────────────────────

  /// Starts recording into [dir]. Returns an error code, or null.
  Future<String?> startRecording(String dir, {String name = 'PARABOLA'}) async {
    if (recording) return null;
    if (!supported) return 'unsupported';
    final box = boundaryKey.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return 'notReady';
    // At most 1920 wide, even dimensions (x264 needs them).
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    _ratio = view.devicePixelRatio;
    if (box.size.width * _ratio > 1920) _ratio = 1920 / box.size.width;
    _w = (box.size.width * _ratio).floor() & ~1;
    _h = (box.size.height * _ratio).floor() & ~1;
    final bin = ffmpegBin();
    final mic = withMicrophone ? await _micInput(bin, await _devices(bin)) : null;
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-').substring(0, 19);
    final safe = name.replaceAll(RegExp(r'[^\w\- ]'), '').trim();
    _finalOut = '$dir${Platform.pathSeparator}${safe.isEmpty ? 'PARABOLA' : safe} $stamp.mp4';
    _tmpOut = '$_finalOut.part.mp4';
    try {
      _video = await Process.start(bin, [
        '-hide_banner', '-loglevel', 'error', '-y',
        '-f', 'rawvideo', '-use_wallclock_as_timestamps', '1',
        '-pix_fmt', 'rgba', '-s', '${_w}x$_h', '-i', '-',
        if (mic != null) ...['-use_wallclock_as_timestamps', '1', ...mic],
        '-vf', 'pad=ceil(iw/2)*2:ceil(ih/2)*2',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p',
        '-fps_mode', 'cfr', '-r', '30',
        if (mic != null) ...['-c:a', 'aac', '-b:a', '160k', '-shortest'],
        '-movflags', '+faststart', _tmpOut!,
      ]);
    } catch (_) {
      _video = null;
      return 'noFfmpeg';
    }
    ffmpegLog = '';
    _video!.stderr.transform(const SystemEncoding().decoder).listen((t) {
      // Keep the end of ffmpeg's messages for when a recording fails.
      final all = ffmpegLog + t;
      ffmpegLog = all.length > 4000 ? all.substring(all.length - 4000) : all;
    });
    startedAt = DateTime.now();
    framesWritten = 0;
    _tick = Timer.periodic(const Duration(milliseconds: 33), (_) => _capture());
    notifyListeners();
    return null;
  }

  Future<void> _capture() async {
    if (_busy || _video == null) return;
    final box = boundaryKey.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    _busy = true;
    try {
      var image = await box.toImage(pixelRatio: _ratio);
      if (image.width != _w || image.height != _h) {
        image = await _fit(image); // the window was resized
      }
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      final p = _video;
      if (bytes != null && p != null) {
        p.stdin.add(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
        await p.stdin.flush();
        framesWritten++;
      }
    } catch (_) {
      // A frame lost is better than a stopped recording.
    } finally {
      _busy = false;
    }
  }

  Future<ui.Image> _fit(ui.Image src) async {
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    final s = (_w / src.width) < (_h / src.height) ? _w / src.width : _h / src.height;
    final dw = src.width * s, dh = src.height * s;
    c.drawRect(ui.Rect.fromLTWH(0, 0, _w.toDouble(), _h.toDouble()), ui.Paint()..color = const ui.Color(0xFF000000));
    c.drawImageRect(src, ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
        ui.Rect.fromLTWH((_w - dw) / 2, (_h - dh) / 2, dw, dh), ui.Paint()..filterQuality = ui.FilterQuality.medium);
    src.dispose();
    return rec.endRecording().toImage(_w, _h);
  }

  /// Stops and returns the file's path, or null if nothing was written.
  Future<String?> stopRecording() async {
    final p = _video;
    if (p == null) return null;
    _tick?.cancel();
    _tick = null;
    while (_busy) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    _video = null;
    try {
      await p.stdin.close();
    } catch (_) {}
    // ffmpeg finishes the file when its input ends; stop the microphone too.
    final code = await p.exitCode.timeout(const Duration(seconds: 20), onTimeout: () {
      p.kill(ProcessSignal.sigint);
      return p.exitCode;
    });
    startedAt = null;
    final tmp = File(_tmpOut!);
    if ((code == 0 || code == 255) && tmp.existsSync() && tmp.lengthSync() > 0) {
      lastOutput = tmp.renameSync(_finalOut!).path;
    } else {
      lastOutput = null;
    }
    notifyListeners();
    return lastOutput;
  }
}
