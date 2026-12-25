import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../icons/parabola_icons.dart';
import '../l10n/parabola_l10n.dart';
import '../services/cast_session_service.dart';
import '../services/platform_service.dart';
import '../theme.dart';

/// The phone while the full app is on a TV: a trackpad for it, and a keyboard.
class CastTrackpadView extends StatefulWidget {
  const CastTrackpadView({super.key});

  @override
  State<CastTrackpadView> createState() => _CastTrackpadViewState();
}

class _CastTrackpadViewState extends State<CastTrackpadView> {
  final _text = TextEditingController();
  bool _typing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send(Map<String, Object?> input) => ParabolaPlatformService.instance.sendStageInput(input);

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final service = CastSessionService.instance;
    final st = service.state;
    Widget button(String key, IconData icon, String label, VoidCallback onPressed, {Color? color}) => IconButton(
          key: Key(key),
          tooltip: label,
          constraints: const BoxConstraints.tightFor(width: 56, height: 56),
          icon: Icon(icon, size: 24, color: color ?? AppTheme.text),
          onPressed: onPressed,
        );
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(children: [
                Icon(PIcons.tv_rounded, color: AppTheme.secondary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    st.deviceName.isNotEmpty ? st.deviceName : l.shellWideDisplay,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Expanded(
                child: Semantics(
                  label: l.shellTvTrackpadHint,
                  child: _Trackpad(
                    onInput: _send,
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          l.shellTvTrackpadHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 14),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_typing)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                    key: const Key('cast_type_field'),
                    controller: _text,
                    autofocus: true,
                    decoration: InputDecoration(labelText: l.shellTvType),
                    onChanged: (t) => _send({'type': 'text', 'text': t}),
                    onSubmitted: (_) {
                      _send({'type': 'enter'});
                      _text.clear();
                      setState(() => _typing = false);
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                button('cast_back_btn', PIcons.arrow_back_rounded,
                    MaterialLocalizations.of(context).backButtonTooltip, () => _send({'type': 'back'})),
                button('cast_type_btn', PIcons.keyboard_rounded, l.shellTvType, () => setState(() => _typing = !_typing)),
                button('cast_peek_phone_btn', PIcons.smartphone_rounded, l.shellPeekPhoneUi,
                    () => service.setPeekPhoneUi(true)),
                button('cast_disconnect_btn', PIcons.close_rounded, l.shellDisconnect, service.disconnect,
                    color: AppTheme.error),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// One finger moves, a tap clicks, tap-then-hold drags; two fingers scroll and zoom.
class _Trackpad extends StatefulWidget {
  final void Function(Map<String, Object?>) onInput;
  final Widget child;
  const _Trackpad({required this.onInput, required this.child});

  @override
  State<_Trackpad> createState() => _TrackpadState();
}

class _TrackpadState extends State<_Trackpad> {
  final Map<int, Offset> _fingers = {};
  Duration _downAt = Duration.zero;
  Duration _tapAt = Duration.zero;
  double _travel = 0;
  bool _dragging = false;
  bool _panning = false;
  // A finger left over from a pan must not jerk the pointer or click.
  bool _spent = false;
  Offset _panFrom = Offset.zero;
  double _spreadFrom = 1;

  Offset get _middle => _fingers.values.reduce((a, b) => a + b) / _fingers.length.toDouble();
  double get _spread => math.max(1, (_fingers.values.first - _fingers.values.last).distance);

  void _down(PointerDownEvent e) {
    _fingers[e.pointer] = e.localPosition;
    if (_fingers.length == 1) {
      _downAt = e.timeStamp;
      _travel = 0;
      _spent = false;
      if (_tapAt != Duration.zero && e.timeStamp - _tapAt < const Duration(milliseconds: 280)) {
        _dragging = true;
        widget.onInput({'type': 'down'});
      }
    } else if (_fingers.length == 2) {
      _release();
      _panning = true;
      _spent = true;
      _panFrom = _middle;
      _spreadFrom = _spread;
      widget.onInput({'type': 'panStart'});
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_fingers.containsKey(e.pointer)) return;
    _fingers[e.pointer] = e.localPosition;
    if (_panning && _fingers.length == 2) {
      final pan = (_middle - _panFrom) * 2;
      widget.onInput({'type': 'pan', 'x': pan.dx, 'y': pan.dy, 'scale': _spread / _spreadFrom});
    } else if (!_spent) {
      _travel += e.delta.distance;
      // Slow movements are precise, quick ones cross the TV.
      final gain = 1.3 + math.min(e.delta.distance / 8, 2.7);
      widget.onInput({'type': 'move', 'dx': e.delta.dx * gain, 'dy': e.delta.dy * gain});
    }
  }

  void _up(PointerEvent e) {
    if (_fingers.remove(e.pointer) == null) return;
    if (_panning) {
      if (_fingers.length < 2) {
        _panning = false;
        widget.onInput({'type': 'panEnd'});
      }
      return;
    }
    if (_spent) return;
    final tap = e is PointerUpEvent && _travel < 10 && e.timeStamp - _downAt < const Duration(milliseconds: 250);
    if (tap && !_dragging) {
      widget.onInput({'type': 'move', 'dx': 0.0, 'dy': 0.0}); // Shows a hidden pointer.
      widget.onInput({'type': 'down'});
      _dragging = true;
    }
    _release();
    _tapAt = tap ? e.timeStamp : Duration.zero;
  }

  void _release() {
    if (!_dragging) return;
    _dragging = false;
    widget.onInput({'type': 'up'});
  }

  @override
  Widget build(BuildContext context) => Listener(
        key: const Key('cast_remote_trackpad'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.border),
          ),
          child: Center(child: widget.child),
        ),
      );
}
