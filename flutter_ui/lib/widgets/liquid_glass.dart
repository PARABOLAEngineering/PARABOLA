import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';

/// A real "liquid glass" surface for the Liquid Glass theme.
///
/// Two layers make it read as a lens instead of as frosted plastic:
///
/// 1. **Refraction.** On Impeller, a fragment-shader [ui.ImageFilter]
///    (`shaders/liquid_glass.frag`) samples the blurred backdrop and displaces
///    it along the rounded-rect normal, strongest in a ~18 px rim band. That is
///    the bulge Apple's Liquid Glass shows at the edges.
/// 2. **Specular rim.** A sweep-gradient stroke, brightest upper-left, plus a
///    top sheen and a bottom inner shadow.
///
/// On Skia (or before the shader program is ready) it degrades to a blurred,
/// tinted slab with the same painted rim — still glass, just without lensing.
///
/// Cost control: keep this on chrome surfaces only (nav bar, sheets, hero
/// cards, the wheel frame), and wrap it in a [RepaintBoundary] so scrolling
/// content beneath it does not force a re-raster of the glass.
class LiquidGlassSurface extends StatefulWidget {
  final Widget? child;
  final BorderRadius? borderRadius;
  final double blurSigma;
  final double refraction;
  final double band;
  final double specular;
  final Color? tint;
  final double tintAmount;
  final double edgeLight;
  final double sheen;
  final List<BoxShadow>? shadow;
  final EdgeInsetsGeometry? padding;

  /// Slow drift of the specular sweep. Off by default; only the hero card
  /// should breathe, and never when reduced motion is requested.
  final bool animateSheen;

  const LiquidGlassSurface({
    super.key,
    this.child,
    this.borderRadius,
    this.blurSigma = 18.0,
    this.refraction = 14.0,
    this.band = 18.0,
    this.specular = 0.55,
    this.tint,
    this.tintAmount = 0.16,
    this.edgeLight = 0.05,
    this.sheen = 0.05,
    this.shadow,
    this.padding,
    this.animateSheen = false,
  });

  /// Whether the refractive path is available on this renderer.
  static bool get isRefractionAvailable =>
      ui.ImageFilter.isShaderFilterSupported;

  /// Warms the shader asset once at startup so the first glass surface does
  /// not render a frame un-refracted while the bundle loads.
  static void warmUp() {
    if (!isRefractionAvailable) return;
    _LiquidGlassSurfaceState._loadProgram();
  }

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface>
    with SingleTickerProviderStateMixin {
  static Future<ui.FragmentProgram?>? _programFuture;

  ui.FragmentShader? _shader;
  AnimationController? _sheenController;

  static Future<ui.FragmentProgram?> _loadProgram() {
    return _programFuture ??= () async {
      try {
        return await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      } catch (_) {
        // Skia-only builds, widget tests and asset-stripped bundles land here.
        return null;
      }
    }();
  }

  @override
  void initState() {
    super.initState();
    _loadProgram().then((program) {
      if (!mounted || program == null || _shader != null) return;
      final shader = program.fragmentShader();
      _setUniforms(shader);
      setState(() => _shader = shader);
    });
    if (widget.animateSheen &&
        !AppThemeController.instance.accessibility.reduceMotion) {
      _sheenController = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 9),
      )..repeat();
    }
  }

  void _setUniforms(ui.FragmentShader shader) {
    // Indices 0 and 1 are reserved by the engine for the texture size.
    final tint = widget.tint ?? AppTheme.surface;
    shader
      ..setFloat(2, math.max(0, _radiusPx))
      ..setFloat(3, widget.refraction)
      ..setFloat(4, widget.band)
      ..setFloat(5, widget.specular)
      ..setFloat(6, tint.r)
      ..setFloat(7, tint.g)
      ..setFloat(8, tint.b)
      ..setFloat(9, widget.tintAmount)
      ..setFloat(10, widget.edgeLight)
      ..setFloat(11, widget.sheen);
  }

  double get _radiusPx {
    final br = widget.borderRadius;
    if (br == null) return 0.0;
    final r = br.topLeft.x;
    return r >= 999 ? 999 : r;
  }

  @override
  void dispose() {
    _sheenController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final br = widget.borderRadius ?? BorderRadius.zero;
    final dark = AppTheme.isDark;
    final tint = widget.tint ?? AppTheme.surface;
    final canRefract =
        _shader != null && LiquidGlassSurface.isRefractionAvailable;

    final inner = Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: BackdropFilter(
              filter: canRefract
                  ? ui.ImageFilter.compose(
                      outer: ui.ImageFilter.shader(
                        _shader!,
                        filterQuality: ui.FilterQuality.medium,
                      ),
                      inner: ui.ImageFilter.blur(
                        sigmaX: widget.blurSigma,
                        sigmaY: widget.blurSigma,
                        tileMode: ui.TileMode.clamp,
                      ),
                    )
                  : ui.ImageFilter.blur(
                      sigmaX: widget.blurSigma,
                      sigmaY: widget.blurSigma,
                      tileMode: ui.TileMode.clamp,
                    ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: br,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      tint.withValues(
                        alpha: canRefract
                            ? widget.tintAmount * 0.4
                            : (dark ? 0.42 : 0.30),
                      ),
                      tint.withValues(
                        alpha: canRefract
                            ? widget.tintAmount
                            : (dark ? 0.30 : 0.22),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation:
                    _sheenController ??
                    const AlwaysStoppedAnimation<double>(0.0),
                builder: (context, _) => CustomPaint(
                  painter: _GlassRimPainter(
                    radius: br,
                    strength: canRefract ? 1.0 : 1.35,
                    dark: dark,
                    phase: (_sheenController?.value ?? 0.0) * 2 * math.pi,
                  ),
                ),
              ),
            ),
          ),
        ),
        widget.child ?? const SizedBox.expand(),
      ],
    );

    final clipped = ClipRRect(
      borderRadius: br,
      clipBehavior: Clip.antiAlias,
      child: inner,
    );

    final box = widget.shadow == null
        ? clipped
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: br,
              boxShadow: widget.shadow,
            ),
            child: clipped,
          );

    if (widget.padding == null) return box;
    return Padding(padding: widget.padding!, child: box);
  }
}

/// Painted glass rim: specular sweep + inner bottom shadow + hairline.
class _GlassRimPainter extends CustomPainter {
  final BorderRadius radius;
  final double strength;
  final bool dark;
  final double phase;

  const _GlassRimPainter({
    required this.radius,
    required this.strength,
    required this.dark,
    this.phase = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect.deflate(0.5));

    // Specular sweep: brightest upper-left, dimmest lower-right.
    final sweep = SweepGradient(
      startAngle: -2.35,
      endAngle: 3.05,
      colors: [
        Colors.white.withValues(alpha: 0.62 * strength),
        Colors.white.withValues(alpha: 0.10 * strength),
        Colors.white.withValues(alpha: 0.02 * strength),
        Colors.white.withValues(alpha: 0.26 * strength),
        Colors.white.withValues(alpha: 0.62 * strength),
      ],
      stops: const [0.0, 0.16, 0.52, 0.78, 1.0],
      transform: GradientRotation(phase),
    ).createShader(rect);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..shader = sweep,
    );

    // Hairline just inside the rim for volume.
    canvas.drawRRect(
      rrect.deflate(1.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = Colors.white.withValues(
          alpha: (dark ? 0.10 : 0.35) * strength,
        ),
    );

    // Bottom inner shadow: the slab has thickness.
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      Rect.fromLTRB(0, size.height * 0.78, size.width, size.height),
      Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: dark ? 0.13 : 0.07),
              ],
            ).createShader(
              Rect.fromLTRB(0, size.height * 0.78, size.width, size.height),
            ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassRimPainter old) =>
      old.radius != radius ||
      old.strength != strength ||
      old.dark != dark ||
      old.phase != phase;
}
