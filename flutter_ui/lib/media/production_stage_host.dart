import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/acg_knowledge.dart';
import '../ffi_bridge.dart';
import '../screens/acg_globe_painter.dart';
import '../screens/acg_view_screen.dart' show AcgWorldMapPainter;
import '../screens/chart_wheel_painter.dart';
import '../theme.dart';
import 'production_models.dart';
import 'motion/tooltip_text.dart';
import '../icons/parabola_icons.dart';

/// Deterministic production host reusing PARABOLA's actual ChartWheelPainter,
/// AcgGlobePainter, AcgWorldMapPainter, and vector overlays driven strictly by
/// externally supplied [MediaFrameCommand] timestamps.
class ProductionStageHost extends StatelessWidget {
  final ValueListenable<MediaFrameCommand> frameListenable;
  final ValueListenable<MediaSceneStaticData> staticListenable;

  /// Called with a body's name when its glyph on the wheel is tapped (Motion
  /// Studio record mode). Null in the video worker: no tap targets are built.
  final void Function(String bodyName)? onBodyTap;

  const ProductionStageHost({
    super.key,
    required this.frameListenable,
    required this.staticListenable,
    this.onBodyTap,
  });

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: const MediaQueryData(devicePixelRatio: 1.0),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Theme(
          data: AppTheme.darkTheme,
          child: ValueListenableBuilder<MediaSceneStaticData>(
            valueListenable: staticListenable,
            builder: (context, staticData, _) {
              return ValueListenableBuilder<MediaFrameCommand>(
                valueListenable: frameListenable,
                builder: (context, cmd, _) {
                  return _StageScope(
                    cmd: cmd,
                    onBodyTap: onBodyTap,
                    child: _ProductionStageViewport(
                      cmd: cmd,
                      staticData: staticData,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Hands the current frame and tap callback to the chart wheels deep in the
/// scene layouts without threading them through every layout widget.
class _StageScope extends InheritedWidget {
  final MediaFrameCommand cmd;
  final void Function(String bodyName)? onBodyTap;

  const _StageScope({
    required this.cmd,
    required this.onBodyTap,
    required super.child,
  });

  static _StageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StageScope>();

  @override
  bool updateShouldNotify(_StageScope old) =>
      old.cmd != cmd || old.onBodyTap != onBodyTap;
}

class _ProductionStageViewport extends StatelessWidget {
  final MediaFrameCommand cmd;
  final MediaSceneStaticData staticData;

  const _ProductionStageViewport({
    required this.cmd,
    required this.staticData,
  });

  Color get _stageBgColor {
    if (cmd.transparentBackground ||
        cmd.sceneKind == MediaSceneKind.transparencyAlpha ||
        cmd.themePreset == MediaThemePreset.transparentStage) {
      return Colors.transparent;
    }
    if (cmd.themePreset == MediaThemePreset.helioGold) {
      return const Color(0xFF0A0910);
    }
    return AppTheme.background;
  }

  Color get _panelBgColor {
    if (cmd.transparentBackground ||
        cmd.sceneKind == MediaSceneKind.transparencyAlpha) {
      return AppTheme.surface.withAlpha(184);
    }
    if (cmd.themePreset == MediaThemePreset.helioGold) {
      return const Color(0xFF151220);
    }
    return AppTheme.surface;
  }

  Color get _accentColor => cmd.themePreset == MediaThemePreset.helioGold
      ? AppTheme.gold
      : AppTheme.secondary;

  @override
  Widget build(BuildContext context) {
    final size = Size(cmd.width.toDouble(), cmd.height.toDouble());
    final isPortrait = size.height > size.width * 1.05;

    return ColoredBox(
      color: _stageBgColor,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!_stageBgColor.a.isNaN && _stageBgColor.a > 0.0)
              _BackgroundAmbientGlow(
                accent: _accentColor,
                pulse: 0.5 + 0.5 * math.sin(cmd.timestampSec * 1.4),
              ),
            Padding(
              padding: EdgeInsets.all(
                cmd.transparentBackground ||
                        cmd.sceneKind == MediaSceneKind.transparencyAlpha
                    ? math.max(36.0, size.shortestSide * 0.07)
                    : 18.0,
              ),
              child: _buildSceneContent(size, isPortrait),
            ),
            if (cmd.overlays.isNotEmpty)
              _MediaOverlayLayer(
                overlays: cmd.overlays,
                stageSize: size,
                timeSec: cmd.timestampSec,
                // Tooltips draw on the wheel; the globe-only scene has none.
                tooltipsAsCards: cmd.sceneKind == MediaSceneKind.acgGlobe,
                accent: _accentColor,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSceneContent(Size size, bool isPortrait) {
    switch (cmd.sceneKind) {
      case MediaSceneKind.standardChart:
      case MediaSceneKind.animatedChart:
      case MediaSceneKind.overlaysDemo:
        return _ChartStageLayout(
          cmd: cmd,
          staticData: staticData,
          isPortrait: isPortrait,
          panelBg: _panelBgColor,
          accent: _accentColor,
        );
      case MediaSceneKind.acgGlobe:
        return _AcgGlobeStageLayout(
          cmd: cmd,
          staticData: staticData,
          panelBg: _panelBgColor,
          accent: _accentColor,
        );
      case MediaSceneKind.combinedScene:
        return _CombinedStageLayout(
          cmd: cmd,
          staticData: staticData,
          isPortrait: isPortrait,
          panelBg: _panelBgColor,
          accent: _accentColor,
        );
      case MediaSceneKind.transparencyAlpha:
        return _TransparencyAlphaStage(
          cmd: cmd,
          staticData: staticData,
          panelBg: _panelBgColor,
          accent: _accentColor,
        );
    }
  }
}

class _BackgroundAmbientGlow extends StatelessWidget {
  final Color accent;
  final double pulse;

  const _BackgroundAmbientGlow({
    required this.accent,
    required this.pulse,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _AmbientBackdropPainter(accent: accent, pulse: pulse),
      child: const SizedBox.expand(),
    );
  }
}

class _AmbientBackdropPainter extends CustomPainter {
  final Color accent;
  final double pulse;

  const _AmbientBackdropPainter({required this.accent, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.35, size.height * 0.42);
    final r = size.longestSide * 0.65;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withAlpha((16 + pulse * 14).round()),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientBackdropPainter old) =>
      old.accent != accent || (old.pulse - pulse).abs() > 1e-4;
}

class _WheelWithBadges extends StatelessWidget {
  final List<Map<String, dynamic>> planets;
  final List<Map<String, dynamic>> outerPlanets;
  final List<Map<String, dynamic>> aspects;
  final List<Map<String, dynamic>> lots;
  final List<double> cusps;
  final int? highlightedIndex;
  final double side;
  final double pulsePhase;

  const _WheelWithBadges({
    required this.planets,
    required this.outerPlanets,
    required this.aspects,
    required this.lots,
    required this.cusps,
    required this.highlightedIndex,
    required this.side,
    required this.pulsePhase,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = planets
        .map((p) => {
              ...p,
              'lon': ((p['lon'] ?? p['longitude'] ?? 0.0) as num).toDouble(),
            })
        .toList(growable: false);
    final normalizedOuter = outerPlanets
        .map((p) => {
              ...p,
              'lon': ((p['lon'] ?? p['longitude'] ?? 0.0) as num).toDouble(),
            })
        .toList(growable: false);

    final rawLons = normalized
        .map((p) => (p['lon'] as num).toDouble())
        .toList(growable: false);
    final spreadLons = computeSpreadLongitudes(rawLons);
    final ascLon = cusps.length > 1 ? cusps[1] : 0.0;
    final mcLon = cusps.length > 10 ? cusps[10] : null;
    final hasOuter = normalizedOuter.isNotEmpty;
    final radius = side / 2.0;
    final outerZodiac = hasOuter ? radius - 34.0 : radius - 2.0;
    final innerZodiac = outerZodiac - 32.0;
    final outerHouse = innerZodiac - 2.0;
    final innerHouse =
        cusps.length >= 13 ? outerHouse - 24.0 : outerHouse - 8.0;
    final innerCore = innerHouse - 4.0;
    final glyphR = math.max(24.0, innerCore - (hasOuter ? 24.0 : 28.0));

    Offset glyphPos(int i) {
      final rad = ((180.0 + ascLon - spreadLons[i]) % 360.0) * math.pi / 180.0;
      return Offset(
          radius + glyphR * math.cos(rad), radius + glyphR * math.sin(rad));
    }

    int? indexOf(String? name) {
      if (name == null) return null;
      final n = name.toLowerCase();
      final i = normalized.indexWhere(
          (p) => (p['name'] ?? '').toString().toLowerCase() == n);
      return i < 0 ? null : i;
    }

    final scope = _StageScope.maybeOf(context);
    final timeSec = scope?.cmd.timestampSec ?? pulsePhase;
    final tips = <(MediaOverlaySpec, double, int)>[];
    for (final ov in scope?.cmd.overlays ?? const <MediaOverlaySpec>[]) {
      if (ov.kind != OverlayKind.tooltip) continue;
      final i = indexOf(ov.anchor);
      final env = _overlayEnvelope(ov, timeSec);
      if (i != null && env > 0) tips.add((ov, env, i));
    }
    tips.sort((a, b) => a.$1.zIndex.compareTo(b.$1.zIndex));
    // Script-driven frames carry no highlight; tooltips highlight their body.
    final highlighted =
        highlightedIndex ?? (tips.isEmpty ? null : tips.first.$3);
    final onTap = scope?.onBodyTap;

    return SizedBox(
      width: side,
      height: side,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(side, side),
            painter: ChartWheelPainter(
              normalized,
              cusps,
              lots: lots,
              aspects: aspects,
              outerPlanets: normalizedOuter,
              ascOverride: cusps.length > 1 ? ascLon : null,
              mcOverride: mcLon,
              showAspects: true,
              showLots: lots.isNotEmpty,
              showDegreeIndicators: false,
              selectedPlanetIndex: highlighted,
            ),
          ),
          for (var i = 0; i < normalized.length; i++)
            () {
              final p = normalized[i];
              final rad =
                  ((180.0 + ascLon - spreadLons[i]) % 360.0) * math.pi / 180.0;
              final isSel = highlighted == i;
              final badgeRadius = isSel ? 16.0 : 13.0;
              final x = radius + glyphR * math.cos(rad) - badgeRadius;
              final y = radius + glyphR * math.sin(rad) - badgeRadius;
              final name = (p['name'] as String?) ?? '';
              final degStr = formatSignDms(
                rawLons[i],
                includeSeconds: false,
                shortSign: true,
              );
              final ringGlow = isSel
                  ? 0.45 + 0.45 * math.sin(pulsePhase * 6.0)
                  : 0.0;
              return Positioned(
                left: x,
                top: y,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: badgeRadius * 2,
                      height: badgeRadius * 2,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isSel
                            ? AppTheme.secondary.withAlpha(65)
                            : AppTheme.surface.withAlpha(230),
                        border: Border.all(
                          color: isSel
                              ? AppTheme.secondary
                              : AppTheme.border.withAlpha(110),
                          width: isSel ? 1.8 : 1.0,
                        ),
                        boxShadow: isSel
                            ? [
                                BoxShadow(
                                  color: AppTheme.secondary
                                      .withAlpha((ringGlow * 180).round()),
                                  blurRadius: 12,
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        bodyGlyph(name),
                        style: TextStyle(
                          fontFamily: 'AstroSymbols',
                          fontSize: isSel ? 15 : 13,
                          fontWeight: FontWeight.w700,
                          color: isSel ? AppTheme.secondary : AppTheme.gold,
                        ),
                      ),
                    ),
                    Text(
                      degStr.split(' ').first,
                      style: TextStyle(
                        fontSize: 8.0,
                        color: AppTheme.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }(),
          for (final (ov, env, i) in tips)
            Positioned.fill(
              child: _TooltipCallout(
                overlay: ov,
                envelope: env,
                timeSec: timeSec,
                side: side,
                a: glyphPos(i),
                b: indexOf(ov.anchorB) == null
                    ? null
                    : glyphPos(indexOf(ov.anchorB)!),
                text: resolveTooltipText(ov, planets: planets, aspects: aspects),
                glyph: bodyGlyph((normalized[i]['name'] ?? '').toString()),
              ),
            ),
          if (onTap != null)
            for (var i = 0; i < normalized.length; i++)
              () {
                final name = (normalized[i]['name'] ?? '').toString();
                final c = glyphPos(i);
                return Positioned(
                  left: c.dx - 22,
                  top: c.dy - 22,
                  width: 44,
                  height: 44,
                  child: Semantics(
                    button: true,
                    label: '$name, '
                        '${formatSignDms(rawLons[i], includeSeconds: false)}',
                    hint: 'Adds a tooltip on $name',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(name),
                    ),
                  ),
                );
              }(),
        ],
      ),
    );
  }
}

/// 0 when [ov] is not on screen at [t], else its eased entry/exit envelope.
double _overlayEnvelope(MediaOverlaySpec ov, double t) {
  if (t < ov.startSec || t > ov.endSec) return 0.0;
  final inA = ov.entryDurationSec > 1e-6
      ? ((t - ov.startSec) / ov.entryDurationSec).clamp(0.0, 1.0)
      : 1.0;
  final outA = ov.exitDurationSec > 1e-6
      ? ((ov.endSec - t) / ov.exitDurationSec).clamp(0.0, 1.0)
      : 1.0;
  return Curves.easeOutCubic.transform(math.min(inA, outA));
}

/// Applies an overlay's fade / slide-up / scale-pop at envelope [env].
Widget _animateOverlay(MediaOverlaySpec ov, double env, Widget child,
    {Alignment origin = Alignment.topLeft, double slide = 18.0}) {
  Widget w = child;
  if (ov.animation == OverlayAnimationKind.scalePop) {
    w = Transform.scale(scale: 0.88 + 0.12 * env, alignment: origin, child: w);
  } else if (ov.animation == OverlayAnimationKind.slideUp) {
    w = Transform.translate(offset: Offset(0, (1.0 - env) * slide), child: w);
  }
  return Opacity(opacity: (ov.opacity * env).clamp(0.0, 1.0), child: w);
}

TextStyle _overlayTextStyle(MediaOverlaySpec ov, double fontSize) => TextStyle(
      fontFamily: 'AstroSymbols',
      color: Color(ov.textColorArgb),
      fontSize: fontSize,
      fontWeight: FontWeight.values[((ov.fontWeight ~/ 100) - 1).clamp(0, 8)],
      height: 1.2,
    );

/// A callout bubble pinned to a planet glyph (or the chord between two),
/// laid out inside the wheel square, flipping sides to stay on stage.
class _TooltipCallout extends StatelessWidget {
  final MediaOverlaySpec overlay;
  final double envelope;
  final double timeSec;
  final double side;
  final Offset a;
  final Offset? b;
  final TooltipText text;
  final String glyph;

  const _TooltipCallout({
    required this.overlay,
    required this.envelope,
    required this.timeSec,
    required this.side,
    required this.a,
    required this.b,
    required this.text,
    required this.glyph,
  });

  @override
  Widget build(BuildContext context) {
    final ov = overlay;
    final scale = (side / 420.0).clamp(0.7, 2.6);
    final pad = 10.0 * scale;
    final gap = 26.0 * scale;
    final w = math.min(side * 0.62, 250.0 * scale);
    final headline = b == null ? '$glyph  ${text.headline}' : text.headline;
    final headStyle = _overlayTextStyle(ov, 15.0 * scale);
    final detailStyle = headStyle.copyWith(
      fontSize: 12.5 * scale,
      fontWeight: FontWeight.w600,
      color: Color(ov.textColorArgb).withAlpha(210),
    );

    // Measured up front (deterministically) so the leader line can meet the
    // bubble's edge and the bubble can be clamped inside the square.
    double measure(String s, TextStyle st, int lines) {
      if (s.isEmpty) return 0.0;
      final tp = TextPainter(
        text: TextSpan(text: s, style: st),
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: w - 2 * pad);
      final h = tp.height;
      tp.dispose();
      return h;
    }

    final detailH = measure(text.detail, detailStyle, 3);
    final h = 2 * pad +
        measure(headline, headStyle, 2) +
        (detailH > 0 ? 4.0 * scale + detailH : 0.0);

    final p = b == null ? a : Offset((a.dx + b!.dx) / 2, (a.dy + b!.dy) / 2);
    final roomRight = side - (p.dx + gap) - 4;
    final roomLeft = p.dx - gap - 4;
    final goRight = roomRight >= w || (roomLeft < w && roomRight >= roomLeft);
    final left = (goRight ? p.dx + gap : p.dx - gap - w)
        .clamp(4.0, math.max(4.0, side - w - 4))
        .toDouble();
    final top =
        (p.dy - h / 2).clamp(4.0, math.max(4.0, side - h - 4)).toDouble();
    final rect = Rect.fromLTWH(left, top, w, h);
    final line = Color(ov.borderColorArgb).withAlpha(255);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _CalloutPainter(
              a: a,
              b: b,
              anchor: p,
              bubble: rect,
              color: line,
              env: (envelope * ov.opacity).clamp(0.0, 1.0),
              pulse: 0.5 + 0.5 * math.sin(timeSec * 4.0),
              scale: scale,
            ),
          ),
        ),
        Positioned(
          left: rect.left,
          top: rect.top,
          width: w,
          child: _animateOverlay(
            ov,
            envelope,
            origin: goRight ? Alignment.centerLeft : Alignment.centerRight,
            slide: 10.0 * scale,
            Container(
              padding: EdgeInsets.all(pad),
              decoration: BoxDecoration(
                color: Color(ov.bgColorArgb),
                borderRadius: BorderRadius.circular(12.0 * scale),
                border: Border.all(color: line, width: 1.4),
                boxShadow: [
                  BoxShadow(color: line.withAlpha(70), blurRadius: 14 * scale),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(headline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: headStyle),
                  if (text.detail.isNotEmpty) ...[
                    SizedBox(height: 4.0 * scale),
                    Text(text.detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: detailStyle),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CalloutPainter extends CustomPainter {
  final Offset a;
  final Offset? b;
  final Offset anchor;
  final Rect bubble;
  final Color color;
  final double env;
  final double pulse;
  final double scale;

  const _CalloutPainter({
    required this.a,
    required this.b,
    required this.anchor,
    required this.bubble,
    required this.color,
    required this.env,
    required this.pulse,
    required this.scale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (env <= 0.01) return;
    final alpha = (255 * env).round();
    final solid = Paint()
      ..color = color.withAlpha(alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * scale
      ..strokeCap = StrokeCap.round;
    final glow = Paint()
      ..color = color.withAlpha((110 * env).round())
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.0 * scale
      ..strokeCap = StrokeCap.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5.0 * scale);

    if (b != null) {
      canvas.drawLine(a, b!, glow);
      canvas.drawLine(a, b!, solid);
    }
    final ringR = 19.0 + 3.0 * pulse;
    for (final c in [a, ?b]) {
      canvas.drawCircle(c, ringR, glow);
      canvas.drawCircle(c, ringR, solid);
    }

    // Leader: from the ring (or chord midpoint) to the nearest bubble edge.
    final q = Offset(anchor.dx.clamp(bubble.left, bubble.right),
        anchor.dy.clamp(bubble.top, bubble.bottom));
    final d = q - anchor;
    if (d.distance < 2) return;
    final start = b == null ? anchor + d / d.distance * ringR : anchor;
    canvas.drawLine(start, q, solid);
    canvas.drawCircle(start, 2.6 * scale, solid..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant _CalloutPainter o) =>
      o.a != a ||
      o.b != b ||
      o.bubble != bubble ||
      o.color != color ||
      o.env != env ||
      o.pulse != pulse ||
      o.scale != scale;
}

class _ChartStageLayout extends StatelessWidget {
  final MediaFrameCommand cmd;
  final MediaSceneStaticData staticData;
  final bool isPortrait;
  final Color panelBg;
  final Color accent;

  const _ChartStageLayout({
    required this.cmd,
    required this.staticData,
    required this.isPortrait,
    required this.panelBg,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final planets =
        cmd.planets.isNotEmpty ? cmd.planets : staticData.natalPlanets;
    final cusps = cmd.cusps.isNotEmpty ? cmd.cusps : staticData.natalCusps;
    final subtitle = staticData.subtitle.isNotEmpty
        ? staticData.subtitle
        : formatJdUtc(cmd.jdUt);

    final wheelCard = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withAlpha(70)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(
            140.0,
            math.min(constraints.maxWidth, constraints.maxHeight) - 12.0,
          );
          return Center(
            child: _WheelWithBadges(
              planets: planets,
              outerPlanets: cmd.outerPlanets,
              aspects: cmd.aspects,
              lots: cmd.lots,
              cusps: cusps,
              highlightedIndex: cmd.highlightedPlanetIndex,
              side: side,
              pulsePhase: cmd.timestampSec,
            ),
          );
        },
      ),
    );

    final telemetryPanel = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HeaderPill(
            title: staticData.title,
            subtitle: '$subtitle • t=${cmd.timestampSec.toStringAsFixed(3)}s',
            accent: accent,
          ),
          const SizedBox(height: 12),
          if (cmd.sceneKind == MediaSceneKind.animatedChart)
            _TransitionMeterBar(
              label: cmd.transitionProgress < 0.5
                  ? 'PHASE I • TRANSIT EVOLUTION'
                  : 'PHASE II • HARMONIC EMPHASIS',
              progress: cmd.transitionProgress,
              accent: accent,
            ),
          const SizedBox(height: 10),
          Expanded(
            // A video frame: never scrolls, so it can't steal the page's swipes.
            child: ListView(
              physics: const NeverScrollableScrollPhysics(),
              primary: false,
              children: [
                for (var i = 0; i < math.min(planets.length, 8); i++)
                  _PlanetRowTile(
                    planet: planets[i],
                    highlighted: cmd.highlightedPlanetIndex == i,
                    accent: accent,
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    if (isPortrait) {
      return Column(
        children: [
          Expanded(flex: 6, child: wheelCard),
          const SizedBox(height: 12),
          Expanded(flex: 4, child: telemetryPanel),
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 12, child: wheelCard),
        const SizedBox(width: 16),
        Expanded(flex: 9, child: telemetryPanel),
      ],
    );
  }
}

class _AcgGlobeStageLayout extends StatelessWidget {
  final MediaFrameCommand cmd;
  final MediaSceneStaticData staticData;
  final Color panelBg;
  final Color accent;

  const _AcgGlobeStageLayout({
    required this.cmd,
    required this.staticData,
    required this.panelBg,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final highlightedParan = (cmd.highlightedParanIndex != null &&
            cmd.highlightedParanIndex! >= 0 &&
            cmd.highlightedParanIndex! < staticData.acgParans.length)
        ? staticData.acgParans[cmd.highlightedParanIndex!]
        : null;
    final selectedCity = (cmd.selectedCityIndex != null &&
            cmd.selectedCityIndex! >= 0 &&
            cmd.selectedCityIndex! < staticData.acgCities.length)
        ? staticData.acgCities[cmd.selectedCityIndex!]
        : (staticData.acgCities.isNotEmpty ? staticData.acgCities.first : null);
    final knowledge = selectedCity != null
        ? AcgKnowledge.explainCityHit(selectedCity)
        : (cmd.hoveredPlanet != null && cmd.hoveredAngle != null
            ? AcgKnowledge.explainLine(cmd.hoveredPlanet!, cmd.hoveredAngle!)
            : null);

    final use2dMap = cmd.acg2dBlend >= 0.5;
    final modeOpacity = use2dMap
        ? ((cmd.acg2dBlend - 0.5) * 2.0).clamp(0.25, 1.0)
        : (1.0 - cmd.acg2dBlend * 2.0).clamp(0.25, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withAlpha(80)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: cmd.acg2dBlend <= 0.0 || cmd.acg2dBlend >= 1.0
                ? 1.0
                : modeOpacity,
            child: CustomPaint(
              painter: use2dMap
                  ? AcgWorldMapPainter(
                      curves: staticData.acgCurves,
                      cities: staticData.acgCities,
                      parans: staticData.acgParans,
                      birthLat: staticData.hasLocation ? staticData.lat : null,
                      birthLon: staticData.hasLocation ? staticData.lon : null,
                      selectedCity: selectedCity,
                      hoveredPlanet: cmd.hoveredPlanet,
                      hoveredAngle: cmd.hoveredAngle,
                      highlightedParan: highlightedParan,
                      highlightedZenithPlanet: cmd.hoveredPlanet,
                    )
                  : AcgGlobePainter(
                      curves: staticData.acgCurves,
                      cities: staticData.acgCities,
                      parans: staticData.acgParans,
                      centerLonDeg: cmd.globeLonDeg,
                      centerLatDeg: cmd.globeLatDeg,
                      zoom: cmd.globeZoom,
                      birthLat: staticData.hasLocation ? staticData.lat : null,
                      birthLon: staticData.hasLocation ? staticData.lon : null,
                      selectedCity: selectedCity,
                      hoveredPlanet: cmd.hoveredPlanet,
                      hoveredAngle: cmd.hoveredAngle,
                      highlightedParan: highlightedParan,
                      highlightedZenithPlanet: cmd.hoveredPlanet,
                      themeToken: AcgGlobePainter.currentThemeToken(),
                    ),
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: 16,
            top: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.background.withAlpha(212),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withAlpha(90)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    use2dMap ? PIcons.map_outlined : PIcons.public,
                    size: 16,
                    color: accent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'ASTROCARTOGRAPHY ${use2dMap ? "EQUIRECTANGULAR" : "3D GLOBE"} • '
                    '(${cmd.globeLonDeg.toStringAsFixed(1)}°, ${cmd.globeLatDeg.toStringAsFixed(1)}°) '
                    '${cmd.globeZoom.toStringAsFixed(2)}x',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (knowledge != null)
            Positioned(
              right: 16,
              bottom: 16,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.background.withAlpha(224),
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: knowledge.accentColor.withAlpha(140)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        knowledge.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'AstroSymbols',
                          color: knowledge.accentColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        knowledge.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CombinedStageLayout extends StatelessWidget {
  final MediaFrameCommand cmd;
  final MediaSceneStaticData staticData;
  final bool isPortrait;
  final Color panelBg;
  final Color accent;

  const _CombinedStageLayout({
    required this.cmd,
    required this.staticData,
    required this.isPortrait,
    required this.panelBg,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final planets =
        cmd.planets.isNotEmpty ? cmd.planets : staticData.natalPlanets;
    final cusps = cmd.cusps.isNotEmpty ? cmd.cusps : staticData.natalCusps;

    final chartPane = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(
            120.0,
            math.min(constraints.maxWidth, constraints.maxHeight) - 8.0,
          );
          return Center(
            child: _WheelWithBadges(
              planets: planets,
              outerPlanets: cmd.outerPlanets,
              aspects: cmd.aspects,
              lots: cmd.lots,
              cusps: cusps,
              highlightedIndex: cmd.highlightedPlanetIndex,
              side: side,
              pulsePhase: cmd.timestampSec,
            ),
          );
        },
      ),
    );

    final globePane = _AcgGlobeStageLayout(
      cmd: cmd,
      staticData: staticData,
      panelBg: panelBg,
      accent: accent,
    );

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: panelBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withAlpha(80)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${staticData.title} • ${formatJdUtc(cmd.jdUt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'FRAME #${cmd.frameIndex} (${cmd.timestampSec.toStringAsFixed(2)}s)',
                style: TextStyle(
                  color: accent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: isPortrait
              ? Column(
                  children: [
                    Expanded(flex: 5, child: chartPane),
                    const SizedBox(height: 12),
                    Expanded(flex: 5, child: globePane),
                  ],
                )
              : Row(
                  children: [
                    Expanded(flex: 10, child: chartPane),
                    const SizedBox(width: 14),
                    Expanded(flex: 12, child: globePane),
                  ],
                ),
        ),
      ],
    );
  }
}

class _TransparencyAlphaStage extends StatelessWidget {
  final MediaFrameCommand cmd;
  final MediaSceneStaticData staticData;
  final Color panelBg;
  final Color accent;

  const _TransparencyAlphaStage({
    required this.cmd,
    required this.staticData,
    required this.panelBg,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final planets =
        cmd.planets.isNotEmpty ? cmd.planets : staticData.natalPlanets;
    final cusps = cmd.cusps.isNotEmpty ? cmd.cusps : staticData.natalCusps;
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = math.max(
                140.0,
                math.min(constraints.maxWidth, constraints.maxHeight) - 8.0,
              );
              return Center(
                child: _WheelWithBadges(
                  planets: planets,
                  outerPlanets: cmd.outerPlanets,
                  aspects: cmd.aspects,
                  lots: cmd.lots,
                  cusps: cusps,
                  highlightedIndex: cmd.highlightedPlanetIndex,
                  side: side,
                  pulsePhase: cmd.timestampSec,
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          flex: 5,
          child: Align(
            alignment: Alignment.center,
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0x990F1623), // semi-transparent alpha = 153
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent, width: 1.5),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'RGBA ALPHA COMPOSITE',
                      style: TextStyle(
                        color: AppTheme.background,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    staticData.title,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    't=${cmd.timestampSec.toStringAsFixed(3)}s • Exterior Clear Alpha=0',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeaderPill extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color accent;

  const _HeaderPill({
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withAlpha(24),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withAlpha(110)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppTheme.text,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11.0,
            ),
          ),
        ],
      ),
    );
  }
}

class _TransitionMeterBar extends StatelessWidget {
  final String label;
  final double progress;
  final Color accent;

  const _TransitionMeterBar({
    required this.label,
    required this.progress,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label (${(p * 100).toStringAsFixed(0)}%)',
          style: TextStyle(
            color: accent,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: p,
            minHeight: 5,
            backgroundColor: AppTheme.background,
            valueColor: AlwaysStoppedAnimation<Color>(accent),
          ),
        ),
      ],
    );
  }
}

class _PlanetRowTile extends StatelessWidget {
  final Map<String, dynamic> planet;
  final bool highlighted;
  final Color accent;

  const _PlanetRowTile({
    required this.planet,
    required this.highlighted,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final name = (planet['name'] ?? '').toString();
    final lon = ((planet['lon'] ?? planet['longitude'] ?? 0.0) as num)
        .toDouble();
    final speed = (planet['speedLon'] as num?)?.toDouble() ?? 0.0;
    final rx = speed < 0 ? ' Rx' : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: highlighted ? accent.withAlpha(32) : AppTheme.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted ? accent : AppTheme.border,
          width: highlighted ? 1.4 : 1.0,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              bodyGlyph(name),
              style: TextStyle(
                fontFamily: 'AstroSymbols',
                fontSize: 14,
                color: highlighted ? accent : AppTheme.gold,
              ),
            ),
          ),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '${formatSignDms(lon, includeSeconds: false)}$rx',
            style: TextStyle(
              fontFamily: 'AstroSymbols',
              color: highlighted ? accent : AppTheme.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaOverlayLayer extends StatelessWidget {
  final List<MediaOverlaySpec> overlays;
  final Size stageSize;
  final double timeSec;
  final bool tooltipsAsCards;
  final Color accent;

  const _MediaOverlayLayer({
    required this.overlays,
    required this.stageSize,
    required this.timeSec,
    required this.tooltipsAsCards,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = [...overlays]..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    final frame = _StageScope.maybeOf(context)?.cmd;
    // Captions and titles scale with the stage; a 1080x1920 export needs
    // bigger type than the 720p the defaults were tuned for.
    final k = stageSize.shortestSide / 720.0;
    final children = <Widget>[];
    for (final ov in sorted) {
      if (ov.kind == OverlayKind.tooltip && !tooltipsAsCards) continue;
      final env = _overlayEnvelope(ov, timeSec);
      if (ov.opacity * env <= 0.01) continue;
      final textColor = Color(ov.textColorArgb);

      switch (ov.kind) {
        case OverlayKind.caption:
          children.add(Positioned(
            left: stageSize.width * 0.06,
            right: stageSize.width * 0.06,
            bottom: stageSize.height * 0.07,
            child: Center(
              child: _animateOverlay(
                ov,
                env,
                origin: Alignment.bottomCenter,
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 20 * k, vertical: 12 * k),
                  decoration: BoxDecoration(
                    color: Color(ov.bgColorArgb),
                    borderRadius: BorderRadius.circular(14 * k),
                    border: Border(
                        bottom: BorderSide(
                            color: Color(ov.borderColorArgb).withAlpha(255),
                            width: 3 * k)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(ov.text,
                          textAlign: TextAlign.center,
                          style: _overlayTextStyle(ov, ov.fontSize * 1.15 * k)),
                      if (ov.subtitle.isNotEmpty)
                        Text(ov.subtitle,
                            textAlign: TextAlign.center,
                            style: _overlayTextStyle(ov, ov.fontSize * 0.8 * k)
                                .copyWith(
                                    color: textColor.withAlpha(200),
                                    fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
              ),
            ),
          ));
        case OverlayKind.title:
          children.add(Positioned(
            left: stageSize.width * 0.05,
            right: stageSize.width * 0.05,
            top: stageSize.height * 0.06,
            child: _animateOverlay(
              ov,
              env,
              origin: Alignment.topCenter,
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 18 * k, vertical: 14 * k),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18 * k),
                  gradient: RadialGradient(
                    radius: 1.4,
                    colors: [
                      AppTheme.background.withAlpha(215),
                      AppTheme.background.withAlpha(0),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ov.text,
                      textAlign: TextAlign.center,
                      style: _overlayTextStyle(ov, ov.fontSize * 2.1 * k)
                          .copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5 * k,
                        shadows: [
                          Shadow(color: accent.withAlpha(150), blurRadius: 18 * k),
                        ],
                      ),
                    ),
                    if (ov.subtitle.isNotEmpty) ...[
                      SizedBox(height: 6 * k),
                      Text(
                        ov.subtitle,
                        textAlign: TextAlign.center,
                        style: _overlayTextStyle(ov, ov.fontSize * 1.0 * k)
                            .copyWith(
                                color: AppTheme.gold,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 2.0 * k),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ));
        case OverlayKind.card:
        case OverlayKind.tooltip:
          final text = ov.kind == OverlayKind.tooltip
              ? resolveTooltipText(ov,
                  planets: frame?.planets ?? const [],
                  aspects: frame?.aspects ?? const [])
              : TooltipText(ov.text, ov.subtitle);
          children.add(Positioned(
            left: ov.xNorm * stageSize.width,
            top: ov.yNorm * stageSize.height,
            width: ov.widthNorm * stageSize.width,
            child: _animateOverlay(
              ov,
              env,
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Color(ov.bgColorArgb),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: Color(ov.borderColorArgb), width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text.headline,
                        style: _overlayTextStyle(ov, ov.fontSize)
                            .copyWith(height: null)),
                    if (text.detail.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        text.detail,
                        style: TextStyle(
                          color: textColor.withAlpha(200),
                          fontSize: math.max(10.0, ov.fontSize * 0.68),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ));
      }
    }
    return Stack(fit: StackFit.expand, children: children);
  }
}
