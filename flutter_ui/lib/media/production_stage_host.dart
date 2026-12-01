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
import '../icons/parabola_icons.dart';

/// Deterministic production host reusing PARABOLA's actual ChartWheelPainter,
/// AcgGlobePainter, AcgWorldMapPainter, and vector overlays driven strictly by
/// externally supplied [MediaFrameCommand] timestamps.
class ProductionStageHost extends StatelessWidget {
  final ValueListenable<MediaFrameCommand> frameListenable;
  final ValueListenable<MediaSceneStaticData> staticListenable;

  const ProductionStageHost({
    super.key,
    required this.frameListenable,
    required this.staticListenable,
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
                  return _ProductionStageViewport(
                    cmd: cmd,
                    staticData: staticData,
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
              selectedPlanetIndex: highlightedIndex,
            ),
          ),
          for (var i = 0; i < normalized.length; i++)
            () {
              final p = normalized[i];
              final rad =
                  ((180.0 + ascLon - spreadLons[i]) % 360.0) * math.pi / 180.0;
              final isSel = highlightedIndex == i;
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
        ],
      ),
    );
  }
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
            child: ListView(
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

  const _MediaOverlayLayer({
    required this.overlays,
    required this.stageSize,
    required this.timeSec,
  });

  @override
  Widget build(BuildContext context) {
    final sorted = [...overlays]..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    final children = <Widget>[];
    for (final ov in sorted) {
      if (timeSec < ov.startSec || timeSec > ov.endSec) continue;
      final inAlpha = ov.entryDurationSec > 1e-6
          ? ((timeSec - ov.startSec) / ov.entryDurationSec).clamp(0.0, 1.0)
          : 1.0;
      final outAlpha = ov.exitDurationSec > 1e-6
          ? ((ov.endSec - timeSec) / ov.exitDurationSec).clamp(0.0, 1.0)
          : 1.0;
      final env = Curves.easeOutCubic.transform(math.min(inAlpha, outAlpha));
      final effectiveOpacity = (ov.opacity * env).clamp(0.0, 1.0);
      if (effectiveOpacity <= 0.01) continue;

      final dyOffset = ov.animation == OverlayAnimationKind.slideUp
          ? (1.0 - env) * 18.0
          : 0.0;
      final scale = ov.animation == OverlayAnimationKind.scalePop
          ? 0.88 + 0.12 * env
          : 1.0;

      final left = ov.xNorm * stageSize.width;
      final top = ov.yNorm * stageSize.height + dyOffset;
      final maxW = ov.widthNorm * stageSize.width;

      children.add(
        Positioned(
          left: left,
          top: top,
          width: maxW,
          child: Opacity(
            opacity: effectiveOpacity,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topLeft,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Color(ov.bgColorArgb),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Color(ov.borderColorArgb), width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ov.text,
                      style: TextStyle(
                        fontFamily: 'AstroSymbols',
                        color: Color(ov.textColorArgb),
                        fontSize: ov.fontSize,
                        fontWeight: FontWeight.values[
                            ((ov.fontWeight ~/ 100) - 1).clamp(0, 8)],
                      ),
                    ),
                    if (ov.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        ov.subtitle,
                        style: TextStyle(
                          color: Color(ov.textColorArgb).withAlpha(200),
                          fontSize: math.max(10.0, ov.fontSize * 0.68),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Stack(fit: StackFit.expand, children: children);
  }
}
