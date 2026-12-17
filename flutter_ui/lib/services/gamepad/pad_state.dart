import 'dart:typed_data';

/// One reading of a controller. Buttons use XInput's bit layout on every
/// platform; sticks run -1..1 with right and down positive, triggers 0..1.
class PadState {
  static const up = 0x1, down = 0x2, left = 0x4, right = 0x8;
  static const start = 0x10, select = 0x20, l3 = 0x40, r3 = 0x80, lb = 0x100, rb = 0x200;
  static const a = 0x1000, b = 0x2000, x = 0x4000, y = 0x8000;

  final int buttons;
  final double lx, ly, rx, ry, lt, rt;
  const PadState({
    this.buttons = 0,
    this.lx = 0,
    this.ly = 0,
    this.rx = 0,
    this.ry = 0,
    this.lt = 0,
    this.rt = 0,
  });

  bool get isNeutral =>
      buttons == 0 && lx == 0 && ly == 0 && rx == 0 && ry == 0 && lt == 0 && rt == 0;

  /// Worn sticks never rest at exactly zero.
  static double _dead(double v) =>
      v.abs() < 0.2 ? 0 : ((v.abs() - 0.2) / 0.8).clamp(0.0, 1.0) * v.sign;

  factory PadState.raw(int buttons, double lx, double ly, double rx, double ry, double lt, double rt) =>
      PadState(
        buttons: buttons,
        lx: _dead(lx),
        ly: _dead(ly),
        rx: _dead(rx),
        ry: _dead(ry),
        lt: _dead(lt),
        rt: _dead(rt),
      );

  /// From Windows' XINPUT_STATE (16 bytes).
  factory PadState.xinput(ByteData d) {
    double axis(int at) => d.getInt16(at, Endian.little) / 32767;
    return PadState.raw(d.getUint16(4, Endian.little), axis(8), -axis(10), axis(12), -axis(14),
        d.getUint8(6) / 255, d.getUint8(7) / 255);
  }
}

/// Follows a Linux joystick device: the driver says which button and axis
/// each number means, then sends changes.
class JoystickDecoder {
  final List<int> buttonCodes, axisCodes;

  /// PlayStation and Nintendo drivers name X and Y by position; Xbox-style
  /// drivers (Steam's virtual pad too) name them by the letter on the button.
  final bool positional;
  JoystickDecoder(this.buttonCodes, this.axisCodes, {this.positional = false});

  /// Some mice and keyboards also show up as joysticks: ask for an A button.
  bool get isGamepad => buttonCodes.contains(0x130) && axisCodes.contains(0) && axisCodes.contains(1);

  late final _bits = <int, int>{
    0x130: PadState.a,
    0x131: PadState.b,
    0x133: positional ? PadState.y : PadState.x,
    0x134: positional ? PadState.x : PadState.y,
    0x136: PadState.lb,
    0x137: PadState.rb,
    0x13a: PadState.select,
    0x13b: PadState.start,
    0x13d: PadState.l3,
    0x13e: PadState.r3,
    0x220: PadState.up,
    0x221: PadState.down,
    0x222: PadState.left,
    0x223: PadState.right,
  };
  int _buttons = 0;
  final _axes = <int, double>{};

  /// One 8-byte js_event.
  void add(ByteData d, int at) {
    final value = d.getInt16(at + 4, Endian.host);
    final type = d.getUint8(at + 6) & 0x7f; // 0x80 marks the opening state
    final number = d.getUint8(at + 7);
    if (type == 1 && number < buttonCodes.length) {
      final bit = _bits[buttonCodes[number]] ?? 0;
      _buttons = value != 0 ? _buttons | bit : _buttons & ~bit;
    } else if (type == 2 && number < axisCodes.length) {
      _axes[axisCodes[number]] = value / 32767;
    }
  }

  PadState get state {
    double axis(int code) => _axes[code] ?? 0;
    double trigger(int code) => ((_axes[code] ?? -1) + 1) / 2;
    final hatX = axis(0x10), hatY = axis(0x11);
    final hat = (hatY < -0.5 ? PadState.up : 0) |
        (hatY > 0.5 ? PadState.down : 0) |
        (hatX < -0.5 ? PadState.left : 0) |
        (hatX > 0.5 ? PadState.right : 0);
    // Without RX/RY the right stick is on Z/RZ and the triggers on BRAKE/GAS.
    final xbox = axisCodes.contains(3);
    return PadState.raw(_buttons | hat, axis(0), axis(1), axis(xbox ? 3 : 2), axis(xbox ? 4 : 5),
        trigger(xbox ? 2 : 10), trigger(xbox ? 5 : 9));
  }
}
