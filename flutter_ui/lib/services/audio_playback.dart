import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';

/// Plays a rendered WAV: a desktop command-line player (paplay / pw-play /
/// aplay, afplay, PowerShell SoundPlayer) or the `parabola/audio` channel
/// (Android MediaPlayer, iOS AVAudioPlayer). The playhead is a Stopwatch.
class AudioPlayback extends ChangeNotifier {
  static const channel = MethodChannel('parabola/audio');

  bool _playing = false;
  bool get playing => _playing;
  double _fromSec = 0;
  double _durationSec = 0;
  final _clock = Stopwatch();
  Timer? _ticker;
  Process? _process;

  /// Current playhead in seconds (static while stopped).
  double get positionSec => _playing
      ? (_fromSec + _clock.elapsedMicroseconds / 1e6).clamp(0, _durationSec).toDouble()
      : _fromSec;

  static bool get _mobile => Platform.isAndroid || Platform.isIOS;

  /// Plays [wavPath] (a file of [durationSec]) from [fromSec].
  Future<void> play(String wavPath, {required double durationSec, double fromSec = 0}) async {
    await stop();
    _durationSec = durationSec;
    _fromSec = fromSec.clamp(0, durationSec).toDouble();
    if (_mobile) {
      await channel.invokeMethod('play', {'path': wavPath, 'startMs': (_fromSec * 1000).round()});
    } else {
      // Desktop players cannot seek, so play a tail slice rendered by the core.
      var path = wavPath;
      if (_fromSec > 0.01) {
        path = '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_audio_from.wav';
        await ParabolaBridge().renderAudio({
          'clips': [
            {'path': wavPath, 'startSec': _fromSec, 'endSec': durationSec, 'gainDb': 0, 'fadeInSec': 0, 'fadeOutSec': 0},
          ],
          'normalize': false,
          'masterGainDb': 0,
          'sampleRate': 48000,
        }, path);
      }
      final (exe, args) = await _desktopCommand(path);
      final p = await Process.start(exe, args);
      _process = p;
      p.exitCode.then((_) {
        if (identical(_process, p)) _finish();
      });
    }
    _playing = true;
    _clock
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (positionSec >= _durationSec) {
        _finish();
      } else {
        notifyListeners();
      }
    });
    notifyListeners();
  }

  /// Stops playback; the playhead stays where it was.
  Future<void> stop() async {
    if (!_playing) return;
    final pos = positionSec;
    _process?.kill();
    _process = null;
    if (_mobile) {
      try {
        await channel.invokeMethod('stop');
      } catch (_) {}
    }
    _halt(pos);
  }

  /// Moves the playhead while stopped (the caller restarts playback to seek while playing).
  void seek(double sec) {
    _fromSec = sec < 0 ? 0 : sec;
    notifyListeners();
  }

  void _finish() {
    if (!_playing) return;
    _process = null;
    _halt(0);
  }

  void _halt(double pos) {
    _ticker?.cancel();
    _ticker = null;
    _clock.stop();
    _playing = false;
    _fromSec = pos;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _process?.kill();
    if (_mobile && _playing) channel.invokeMethod('stop').catchError((_) => null);
    super.dispose();
  }

  static String? _linuxPlayer;

  static Future<(String, List<String>)> _desktopCommand(String path) async {
    if (Platform.isMacOS) return ('afplay', [path]);
    if (Platform.isWindows) {
      final quoted = path.replaceAll("'", "''");
      return ('powershell', ['-NoProfile', '-Command', "(New-Object Media.SoundPlayer '$quoted').PlaySync()"]);
    }
    if (_linuxPlayer == null) {
      for (final name in const ['paplay', 'pw-play', 'aplay']) {
        final r = await Process.run('which', [name]);
        if (r.exitCode == 0) {
          _linuxPlayer = name;
          break;
        }
      }
    }
    final exe = _linuxPlayer;
    if (exe == null) {
      throw NoAudioPlayerError('No audio player found. Install pulseaudio-utils (paplay), pipewire (pw-play) or alsa-utils (aplay), or export the file to play it.');
    }
    return (exe, [path]);
  }
}

/// Thrown when no system audio player exists; the UI shows its own localized text.
class NoAudioPlayerError extends StateError {
  NoAudioPlayerError(super.message);
}
