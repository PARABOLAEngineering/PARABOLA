import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'pad_state.dart';

/// Desktop Flutter never sees controllers, so these ask the system directly.
/// shortcut: one controller at a time, enough for an app with one user.
abstract interface class PadReader {
  /// Looks for a controller; true when one is ready.
  bool connect();

  /// The latest reading, or null once the controller is gone.
  PadState? read();

  static PadReader? forThisPlatform() {
    try {
      if (Platform.isLinux) return LinuxPadReader();
      if (Platform.isWindows) return WindowsPadReader();
    } catch (_) {} // no such system library: no controllers
    return null; // Android and macOS send theirs over the platform channel
  }
}

class LinuxPadReader implements PadReader {
  static final _libc = DynamicLibrary.process();
  static final _open = _libc.lookupFunction<Int Function(Pointer<Utf8>, Int), int Function(Pointer<Utf8>, int)>('open');
  static final _close = _libc.lookupFunction<Int Function(Int), int Function(int)>('close');
  static final _read = _libc.lookupFunction<IntPtr Function(Int, Pointer<Uint8>, Size),
      int Function(int, Pointer<Uint8>, int)>('read', isLeaf: true);
  static final _ioctl = _libc.lookupFunction<Int Function(Int, UnsignedLong, VarArgs<(Pointer<Uint8>,)>),
      int Function(int, int, Pointer<Uint8>)>('ioctl');

  static const _bufferSize = 1024;
  final Pointer<Uint8> _buffer = malloc<Uint8>(_bufferSize);
  int _fd = -1;
  JoystickDecoder? _decoder;

  static String _vendor(String js) {
    try {
      return File('/sys/class/input/$js/device/id/vendor').readAsStringSync().trim();
    } catch (_) {
      return '';
    }
  }

  @override
  bool connect() {
    final List<String> found;
    try {
      found = [
        for (final f in Directory('/dev/input').listSync())
          if (f.path.split('/').last case final n when RegExp(r'^js\d+$').hasMatch(n)) n
      ]..sort();
    } catch (_) {
      return false;
    }
    // Steam Input shows its own pad beside the real one; reading both, or the
    // wrong one, would ignore the player's Steam button layout.
    final vendors = {for (final n in found) n: _vendor(n)};
    found.sort((x, y) => (vendors[x] == '28de' ? 0 : 1) - (vendors[y] == '28de' ? 0 : 1));
    return found.any((n) => _tryOpen('/dev/input/$n', vendors[n]!));
  }

  bool _tryOpen(String path, String vendor) {
    final p = path.toNativeUtf8();
    final fd = _open(p, 0x800); // read only, non-blocking
    malloc.free(p);
    if (fd < 0) return false;
    List<int>? codes(int countRequest, int mapRequest, int width) {
      if (_ioctl(fd, countRequest, _buffer) < 0) return null;
      final n = _buffer[0];
      if (_ioctl(fd, mapRequest, _buffer) < 0) return null;
      return [for (var i = 0; i < n; i++) width == 1 ? _buffer[i] : _buffer.cast<Uint16>()[i]];
    }

    final axes = codes(0x80016a11, 0x80406a32, 1); // JSIOCGAXES, JSIOCGAXMAP
    final buttons = codes(0x80016a12, 0x84006a34, 2); // JSIOCGBUTTONS, JSIOCGBTNMAP
    if (axes != null && buttons != null) {
      final d = JoystickDecoder(buttons, axes, positional: vendor == '054c' || vendor == '057e');
      if (d.isGamepad) {
        _fd = fd;
        _decoder = d;
        return true;
      }
    }
    _close(fd);
    return false;
  }

  @override
  PadState? read() {
    final d = _decoder;
    if (d == null) return null;
    final bytes = _buffer.asTypedList(_bufferSize).buffer.asByteData();
    while (true) {
      final n = _read(_fd, _buffer, _bufferSize);
      if (n <= 0) {
        // Nothing new looks the same as unplugged here, so check the device.
        if (_ioctl(_fd, 0x80016a11, _buffer) >= 0) return d.state;
        _close(_fd);
        _decoder = null;
        return null;
      }
      for (var at = 0; at + 8 <= n; at += 8) {
        d.add(bytes, at);
      }
    }
  }
}

/// XInput: Xbox controllers, and every other kind when Steam Input is on.
class WindowsPadReader implements PadReader {
  static final _getState = DynamicLibrary.open('xinput1_4.dll')
      .lookupFunction<Uint32 Function(Uint32, Pointer<Uint8>), int Function(int, Pointer<Uint8>)>('XInputGetState');
  final Pointer<Uint8> _state = calloc<Uint8>(16);
  int _slot = 0;

  @override
  bool connect() {
    for (_slot = 0; _slot < 4; _slot++) {
      if (_getState(_slot, _state) == 0) return true;
    }
    return false;
  }

  @override
  PadState? read() => _getState(_slot, _state) == 0
      ? PadState.xinput(_state.asTypedList(16).buffer.asByteData())
      : null;
}
