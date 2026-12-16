import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design_tokens.dart';
import '../theme.dart';
import '../icons/parabola_icons.dart';

/// Wraps any PARABOLA chart view (Circular Wheel, Biwheel, North Indian Diamond,
/// South Indian 4x4) with non-intrusive pinch/button/Ctrl+scroll zoom (`1.0x..4.0x`),
/// passive double-tap reset (zero single-tap delay), explicit `-`/`+` size controls,
/// and a bottom drag-resize grip (`chart_resize_grip`).
///
/// At default rest (`zoom == 1.0`, `sizeScale == 1.0`), child layout and tap coordinates
/// remain identical so wheel ring hit-testing and planet winding work without drift.
class ChartZoomResizeFrame extends StatefulWidget {
  final Widget Function(double effectiveSize) builder;
  final double baseSize;
  final double minSize;
  final double maxSize;
  final bool interactionLocked;
  final double initialSizeScale;

  /// Two fingers turning the chart: start, clockwise radians since then, end.
  final VoidCallback? onTwistStart;
  final ValueChanged<double>? onTwistUpdate;
  final VoidCallback? onTwistEnd;

  const ChartZoomResizeFrame({
    super.key,
    required this.builder,
    required this.baseSize,
    this.minSize = 180.0,
    this.maxSize = 680.0,
    this.interactionLocked = false,
    this.initialSizeScale = 1.0,
    this.onTwistStart,
    this.onTwistUpdate,
    this.onTwistEnd,
  });

  @override
  State<ChartZoomResizeFrame> createState() => _ChartZoomResizeFrameState();
}

class _ChartZoomResizeFrameState extends State<ChartZoomResizeFrame> {
  final TransformationController _transformCtrl = TransformationController();
  double _zoomScale = 1.0;
  double _sizeScale = 1.0;
  double? _manualHeightPx;

  DateTime? _lastTapTime;
  Offset? _lastTapPos;

  @override
  void initState() {
    super.initState();
    _sizeScale = widget.initialSizeScale.clamp(0.6, 1.8);
    _transformCtrl.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  Matrix4? _transformAtTouch;
  double? _twistFrom;

  void _onInteractionUpdate(ScaleUpdateDetails details) {
    if (_twistFrom == null) {
      // A pinch that has begun to zoom stays a pinch.
      if (widget.onTwistStart == null ||
          widget.interactionLocked ||
          details.pointerCount < 2 ||
          details.rotation.abs() < 0.2 ||
          (details.scale - 1.0).abs() > 0.15) {
        return;
      }
      _twistFrom = details.rotation;
      widget.onTwistStart!();
    }
    _transformCtrl.value = _transformAtTouch!;
    widget.onTwistUpdate?.call(details.rotation - _twistFrom!);
  }

  void _onInteractionEnd(ScaleEndDetails _) {
    if (_twistFrom == null) return;
    _twistFrom = null;
    widget.onTwistEnd?.call();
  }

  void _onTransformChanged() {
    final s = _transformCtrl.value.getMaxScaleOnAxis().clamp(1.0, 4.0);
    if ((s - _zoomScale).abs() > 0.005) {
      setState(() => _zoomScale = s);
    }
  }

  double get _effectiveSize {
    final minS = math.min(widget.minSize, widget.maxSize);
    final maxS = math.max(widget.minSize, widget.maxSize);
    final raw = _manualHeightPx ?? (widget.baseSize * _sizeScale);
    return raw.clamp(minS, maxS);
  }

  void _setZoom(double targetZoom) {
    final clamped = targetZoom.clamp(1.0, 4.0);
    if (clamped <= 1.005) {
      _transformCtrl.value = Matrix4.identity();
      setState(() => _zoomScale = 1.0);
      return;
    }
    final size = _effectiveSize;
    final half = size * 0.5;
    final current = _transformCtrl.value.getMaxScaleOnAxis();
    if (current > 1.01) {
      final ratio = clamped / current;
      final m = _transformCtrl.value.clone();
      final center = Vector3Helpers.scaleAbout(m, clamped, half);
      if (center != null) {
        _transformCtrl.value = center;
      } else {
        m.multiply(Matrix4.diagonal3Values(ratio, ratio, 1.0));
        _transformCtrl.value = m;
      }
    } else {
      final m = Matrix4.identity()
        ..translateByDouble(half * (1.0 - clamped), half * (1.0 - clamped), 0.0, 1.0)
        ..scaleByDouble(clamped, clamped, 1.0, 1.0);
      _transformCtrl.value = m;
    }
    setState(() => _zoomScale = clamped);
  }

  void _adjustSizeByFactor(double delta) {
    final minS = math.min(widget.minSize, widget.maxSize);
    final maxS = math.max(widget.minSize, widget.maxSize);
    final nextPx = (_effectiveSize + delta).clamp(minS, maxS);
    setState(() {
      _manualHeightPx = nextPx;
      _sizeScale = (nextPx / widget.baseSize).clamp(0.5, 2.5);
    });
  }

  void _handlePassivePointerDown(PointerDownEvent ev) {
    if (widget.interactionLocked) return;
    final now = DateTime.now();
    if (_lastTapTime != null && _lastTapPos != null) {
      final dt = now.difference(_lastTapTime!).inMilliseconds;
      final dist = (ev.localPosition - _lastTapPos!).distance;
      if (dt > 20 && dt < 280 && dist < 24.0) {
        _lastTapTime = null;
        _lastTapPos = null;
        if (_zoomScale > 1.05) {
          _setZoom(1.0);
        }
        return;
      }
    }
    _lastTapTime = now;
    _lastTapPos = ev.localPosition;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && !widget.interactionLocked) {
      final ctrlOrMeta = HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed;
      if (ctrlOrMeta) {
        final step = event.scrollDelta.dy < 0 ? 0.2 : -0.2;
        _setZoom(_zoomScale + step);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final eff = _effectiveSize;
    final zoomPct = (_zoomScale * 100).round();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 2,
            children: [
              _miniBtn(
                key: const Key('chart_zoom_out_btn'),
                icon: PIcons.zoom_out_rounded,
                tooltip: 'Zoom out',
                onPressed: _zoomScale > 1.02 ? () => _setZoom(_zoomScale - 0.35) : null,
              ),
              TouchTarget(child: Semantics(
                button: true,
                label: 'Reset zoom. Now $zoomPct percent, ${eff.round()} pixels',
                excludeSemantics: true,
                child: InkWell(
                key: const Key('chart_zoom_reset_btn'),
                onTap: () {
                  _setZoom(1.0);
                  setState(() {
                    _manualHeightPx = null;
                    _sizeScale = 1.0;
                  });
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHighlight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.border.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    '$zoomPct% · ${eff.round()}px',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ))),
              _miniBtn(
                key: const Key('chart_zoom_in_btn'),
                icon: PIcons.zoom_in_rounded,
                tooltip: 'Zoom in',
                onPressed: _zoomScale < 3.95 ? () => _setZoom(_zoomScale + 0.35) : null,
              ),
              const SizedBox(width: 6),
              _miniBtn(
                key: const Key('chart_size_smaller_btn'),
                icon: PIcons.unfold_less_rounded,
                tooltip: 'Shrink chart frame',
                onPressed: () => _adjustSizeByFactor(-32.0),
              ),
              _miniBtn(
                key: const Key('chart_size_larger_btn'),
                icon: PIcons.unfold_more_rounded,
                tooltip: 'Expand chart frame',
                onPressed: () => _adjustSizeByFactor(32.0),
              ),
            ],
          ),
        ),
        SizedBox(
          width: eff,
          height: eff,
          // The wheel; each body inside is its own VoiceOver item.
          child: Semantics(
            label: 'Chart wheel',
            hint: 'Pinch to zoom. Turn two fingers to wind time. Each planet inside can be selected and wound.',
            child: ClipRect(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _handlePassivePointerDown,
              onPointerSignal: _handlePointerSignal,
              child: InteractiveViewer(
                transformationController: _transformCtrl,
                onInteractionStart: (_) =>
                    _transformAtTouch = _transformCtrl.value.clone(),
                onInteractionUpdate: _onInteractionUpdate,
                onInteractionEnd: _onInteractionEnd,
                minScale: 1.0,
                maxScale: 4.0,
                panEnabled: _zoomScale > 1.01 && !widget.interactionLocked,
                scaleEnabled: !widget.interactionLocked,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: eff,
                  height: eff,
                  child: widget.builder(eff),
                ),
              ),
            ),
          )),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          child: GestureDetector(
            key: const Key('chart_resize_grip'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (details) => _adjustSizeByFactor(details.delta.dy),
            child: Container(
              height: 18,
              width: 96,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHighlight.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: AppTheme.border.withValues(alpha: 0.4)),
              ),
              child: Center(
                child: Container(
                  width: 34,
                  height: 3,
                  decoration: BoxDecoration(
                    color: AppTheme.textMuted.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniBtn({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    final t = AppDensity.minTap(context);
    return SizedBox(
      width: t > 0 ? t : 26,
      height: t > 0 ? t : 24,
      child: IconButton(
        key: key,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: 15,
        onPressed: onPressed,
        icon: Icon(
          icon,
          color: onPressed != null
              ? AppTheme.text
              : AppTheme.textMuted.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

class Vector3Helpers {
  static Matrix4? scaleAbout(Matrix4 existing, double targetScale, double half) {
    final storage = existing.storage;
    final curScale = storage[0];
    if (curScale <= 0.01) return null;
    final tx = storage[12];
    final ty = storage[13];
    // Keep current focal center scaled proportionally about frame midpoint
    final cx = (half - tx) / curScale;
    final cy = (half - ty) / curScale;
    final nx = (half - cx * targetScale).clamp(-half * (targetScale - 1.0) * 2, 0.0);
    final ny = (half - cy * targetScale).clamp(-half * (targetScale - 1.0) * 2, 0.0);
    return Matrix4.identity()
      ..translateByDouble(nx, ny, 0.0, 1.0)
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
  }
}
