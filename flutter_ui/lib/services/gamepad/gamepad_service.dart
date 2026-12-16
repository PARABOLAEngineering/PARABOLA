import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../keymap.dart';
import '../platform_service.dart';
import 'pad_reader.dart';
import 'pad_state.dart';

/// Takes over the right stick and triggers for a screen. Returns false to
/// leave them to the app (scrolling, and the trigger shortcuts).
typedef PadAnalogHandler = bool Function(PadState state, double seconds);

/// Game controllers, as another way to press the keys PARABOLA already
/// answers to: everything the keyboard reaches, a controller reaches.
///
///  * Left stick moves the focus. The D-pad is the arrow keys, so on a chart
///    it winds and steps time.
///  * A activates, B goes back, the other buttons run rebindable shortcuts.
///  * Right stick scrolls, or whatever the screen's [analogHandlers] say.
class GamepadService {
  GamepadService._();
  static final instance = GamepadService._();

  /// True while the controller was the last thing used.
  final active = ValueNotifier(false);

  /// Where the focused control is, while a controller is in use.
  final cursor = ValueNotifier<Rect?>(null);
  final analogHandlers = <PadAnalogHandler>[];

  static const _buttonKeys = <int, LogicalKeyboardKey>{
    PadState.up: LogicalKeyboardKey.arrowUp,
    PadState.down: LogicalKeyboardKey.arrowDown,
    PadState.left: LogicalKeyboardKey.arrowLeft,
    PadState.right: LogicalKeyboardKey.arrowRight,
    PadState.a: LogicalKeyboardKey.gameButtonA,
    PadState.b: LogicalKeyboardKey.gameButtonB,
    PadState.x: LogicalKeyboardKey.gameButtonX,
    PadState.y: LogicalKeyboardKey.gameButtonY,
    PadState.lb: LogicalKeyboardKey.gameButtonLeft1,
    PadState.rb: LogicalKeyboardKey.gameButtonRight1,
    PadState.start: LogicalKeyboardKey.gameButtonStart,
    PadState.select: LogicalKeyboardKey.gameButtonSelect,
  };

  final PadReader? _reader = PadReader.forThisPlatform();
  bool _started = false;
  bool _connected = false;

  /// Held buttons and stick directions, with the seconds until each repeats.
  final _held = <Object, double>{};
  Map<Axis, ScrollPosition?>? _scrolling;

  void start() {
    if (_started) return;
    _started = true;
    FocusManager.instance.addEarlyKeyEventHandler(_onPlatformKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
      if (e is PointerDownEvent) _setActive(false);
    });
    final clock = Stopwatch()..start();
    void loop() {
      _timer?.cancel();
      final dt = (clock.elapsedMicroseconds / 1e6).clamp(0.0, 0.1);
      clock.reset();
      _tick(dt);
      if (_connected) {
        _timer = Timer(const Duration(milliseconds: 16), loop);
      } else if (_reader != null) {
        _timer = Timer(const Duration(seconds: 2), loop); // look for one again
      }
    }

    // Android and macOS push readings when something moves. The loop then runs
    // until everything is let go, for repeats and smooth scrolling.
    ParabolaPlatformService.instance.onGamepad = (s) {
      _pushed = s;
      if (_connected) return;
      _connected = true;
      loop();
    };
    loop();
  }

  Timer? _timer;
  PadState? _pushed;
  double _idle = 0;

  void _tick(double dt) {
    final reader = _reader;
    if (reader != null) {
      if (!_connected) _connected = reader.connect();
      if (!_connected) return;
    }
    final s = reader == null ? _pushed : reader.read();
    if (s == null) {
      _connected = false;
      _held.clear();
      return;
    }
    // Another window is in front: its presses are not ours.
    final life = WidgetsBinding.instance.lifecycleState;
    update(life == null || life == AppLifecycleState.resumed ? s : const PadState(), dt);
    _idle = s.isNeutral ? _idle + dt : 0;
    // Let a scroll that follows the focus finish before the cursor stops.
    if (reader == null && _idle > 1) _connected = false;
  }

  void _setActive(bool on) {
    if (active.value == on) return;
    active.value = on;
    if (!on) cursor.value = null;
    // The focus ring is a controller user's cursor, so always draw it.
    FocusManager.instance.highlightStrategy =
        on ? FocusHighlightStrategy.alwaysTraditional : FocusHighlightStrategy.automatic;
  }

  /// Acts on one reading taken [dt] seconds after the last.
  @visibleForTesting
  void update(PadState s, double dt) {
    final analog = s.rx != 0 || s.ry != 0 || s.lt != 0 || s.rt != 0;
    if (analog) _setActive(true);
    final taken = analogHandlers.reversed.toList().any((h) => h(s, dt));

    for (final e in _buttonKeys.entries) {
      _hold(e.value, s.buttons & e.key != 0, dt, (repeat) {
        // Only the arrows and shoulders make sense held down.
        if (!repeat || e.key <= PadState.right || e.key == PadState.lb || e.key == PadState.rb) {
          _press(e.value, repeat: repeat);
        }
      });
    }
    _hold('lt', !taken && s.lt > 0.5, dt, (r) => _press(LogicalKeyboardKey.gameButtonLeft2, repeat: r));
    _hold('rt', !taken && s.rt > 0.5, dt, (r) => _press(LogicalKeyboardKey.gameButtonRight2, repeat: r));

    final sideways = s.lx.abs() > s.ly.abs();
    _hold(TraversalDirection.left, sideways && s.lx < -0.5, dt, (_) => _moveFocus(TraversalDirection.left));
    _hold(TraversalDirection.right, sideways && s.lx > 0.5, dt, (_) => _moveFocus(TraversalDirection.right));
    _hold(TraversalDirection.up, !sideways && s.ly < -0.5, dt, (_) => _moveFocus(TraversalDirection.up));
    _hold(TraversalDirection.down, !sideways && s.ly > 0.5, dt, (_) => _moveFocus(TraversalDirection.down));

    if (taken || (s.rx == 0 && s.ry == 0)) {
      _scrolling = null;
    } else {
      _scroll(Offset(s.rx, s.ry) * 1400 * dt);
    }
    if (active.value) cursor.value = _focusedRect();
  }

  Rect? _focusedRect() {
    final focus = FocusManager.instance.primaryFocus;
    final box = focus?.context?.findRenderObject();
    // A whole screen holding the focus is not a control to point at.
    if (box is! RenderBox || !box.attached || !box.hasSize || focus is FocusScopeNode || focus!.skipTraversal) {
      return null;
    }
    return focus.rect;
  }

  void _hold(Object id, bool down, double dt, void Function(bool repeat) fire) {
    final wait = _held[id];
    if (!down) {
      _held.remove(id);
    } else if (wait == null) {
      _held[id] = 0.4;
      _setActive(true);
      fire(false);
    } else if (wait - dt <= 0) {
      _held[id] = 0.09;
      fire(true);
    } else {
      _held[id] = wait - dt;
    }
  }

  /// Android delivers controller buttons as keys of its own.
  KeyEventResult _onPlatformKey(KeyEvent e) {
    final k = e.logicalKey;
    if (!KeyBinding.padKeys.contains(k)) {
      _setActive(false);
      return KeyEventResult.ignored;
    }
    _setActive(true);
    if (k != LogicalKeyboardKey.gameButtonA && k != LogicalKeyboardKey.gameButtonB) {
      return KeyEventResult.ignored; // the shortcuts hear it on their own
    }
    if (e is KeyDownEvent) _press(k);
    return KeyEventResult.handled;
  }

  void _press(LogicalKeyboardKey key, {bool repeat = false}) {
    final typing = KeymapController.isTyping;
    if (key == LogicalKeyboardKey.gameButtonA) {
      if (typing) {
        unawaited(ParabolaPlatformService.instance.showOnScreenKeyboard());
      } else if (!_send(key)) {
        _send(LogicalKeyboardKey.enter); // nothing focused: e.g. the chart's selected body
      }
    } else if (key == LogicalKeyboardKey.gameButtonB) {
      typing ? FocusManager.instance.primaryFocus?.unfocus() : _send(LogicalKeyboardKey.escape);
    } else {
      _send(key, repeat: repeat);
    }
  }

  /// Offers the key to the focused widget and everything around it, the way
  /// Flutter does with a real one. True when something used it.
  bool _send(LogicalKeyboardKey key, {bool repeat = false}) {
    const physical = PhysicalKeyboardKey.gameButton1;
    final event = repeat
        ? KeyRepeatEvent(physicalKey: physical, logicalKey: key, timeStamp: Duration.zero)
        : KeyDownEvent(physicalKey: physical, logicalKey: key, timeStamp: Duration.zero);
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return false;
    for (final node in [focus, ...focus.ancestors]) {
      switch (node.onKeyEvent?.call(node, event)) {
        case KeyEventResult.handled:
          return true;
        case KeyEventResult.skipRemainingHandlers:
          return false;
        case KeyEventResult.ignored || null:
      }
    }
    return false;
  }

  void _moveFocus(TraversalDirection d) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context == null || focus!.focusInDirection(d)) return;
    // Nothing that way: up and down walk the reading order, so no corner of a
    // screen is out of reach.
    if (d == TraversalDirection.down) focus.nextFocus();
    if (d == TraversalDirection.up) focus.previousFocus();
  }

  void _scroll(Offset delta) {
    _scrolling ??= {for (final a in Axis.values) a: _scrollableNear(a)};
    if (delta.dy != 0) _scrolling![Axis.vertical]?.pointerScroll(delta.dy);
    if (delta.dx != 0) _scrolling![Axis.horizontal]?.pointerScroll(delta.dx);
  }

  /// The list the focus is in, or else the biggest one on the screen.
  ScrollPosition? _scrollableNear(Axis axis) {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return null;
    bool moves(ScrollPosition p) => p.hasContentDimensions && p.maxScrollExtent > p.minScrollExtent;
    final around = Scrollable.maybeOf(context, axis: axis)?.position;
    if (around != null && moves(around)) return around;
    ScrollPosition? best;
    void visit(Element e) {
      if (e is StatefulElement && e.state is ScrollableState) {
        final p = (e.state as ScrollableState).position;
        if (p.axis == axis &&
            moves(p) &&
            Visibility.of(e) &&
            p.viewportDimension > (best?.viewportDimension ?? 0)) {
          best = p;
        }
      }
      e.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return best;
  }
}
