import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/parabola_l10n.dart';
import '../planetarium/planetarium_renderer.dart';
import '../planetarium/planetarium_scene.dart';
import '../services/cast_session_service.dart';
import '../theme.dart';
import 'acg_globe_painter.dart';
import 'acg_view_screen.dart' show AcgWorldMapPainter;
import 'chart_wheel_painter.dart';
import '../icons/parabola_icons.dart';
import '../utils/civil_time.dart';
import '../media/studio/slide_renderer.dart';

double _bodyLonDeg(Map<String, dynamic> m) =>
    ((m['lon'] ?? m['longitude'] ?? 0) as num).toDouble();

class _StagePrimaryCanvas extends StatelessWidget {
  final CastStageSnapshot st;

  const _StagePrimaryCanvas({required this.st});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: _buildCanvasContent(),
    );
  }

  Widget _buildCanvasContent() {
    if (st.viewMode == 'acg_globe') {
      final selIdx = st.selectedPlanetIndex;
      final highlightedPlanet =
          (selIdx != null && selIdx >= 0 && selIdx < st.planets.length)
              ? st.planets[selIdx]['name'] as String?
              : null;
      return CustomPaint(
        painter: st.acg2dMode
            ? AcgWorldMapPainter(
                curves: st.acgCurves,
                cities: st.acgCities,
                parans: st.acgParans,
                birthLat: st.hasLocation ? st.lat : null,
                birthLon: st.hasLocation ? st.lon : null,
                hoveredPlanet: highlightedPlanet,
              )
            : AcgGlobePainter(
                curves: st.acgCurves,
                cities: st.acgCities,
                parans: st.acgParans,
                centerLonDeg: st.globeLon,
                centerLatDeg: st.globeLat,
                zoom: st.globeZoom,
                birthLat: st.hasLocation ? st.lat : null,
                birthLon: st.hasLocation ? st.lon : null,
                hoveredPlanet: highlightedPlanet,
                themeToken: AcgGlobePainter.currentThemeToken(),
              ),
        child: const SizedBox.expand(),
      );
    }

    if (st.viewMode == 'zr') {
      return _StageZrPanel(periods: st.zrPeriods);
    }

    if (st.viewMode == 'planetarium_sky' ||
        st.viewMode == 'planetarium_solar') {
      final scene = st.planetariumScene ??
          PlanetariumScene.demoFallback(
            jdUt: st.jdUt,
            hasObserver: st.hasLocation,
            lat: st.lat,
            lon: st.lon,
          );
      final mode = st.viewMode == 'planetarium_solar'
          ? PlanetariumMode.solarSystem
          : PlanetariumMode.nightSky;
      final camera = PlanetariumCameraState(
        azimuthDeg: st.skyAzimuthDeg,
        altitudeDeg: st.skyAltitudeDeg,
        fovScale: st.skyFovScale,
        orreryYawDeg: st.orreryYawDeg,
        orreryPitchDeg: st.orreryPitchDeg,
        orreryZoom: st.orreryZoom,
      );
      final strategy = PlanetariumRendererRegistry.instance.defaultStrategy;
      return strategy.buildViewport(
        scene: scene,
        mode: mode,
        camera: camera,
        options: const PlanetariumDisplayOptions(),
        selectedTargetId: st.selectedBodyName,
        hoveredTargetId: null,
      );
    }

    return Center(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wheelSide = math.max(
            160.0,
            math.min(constraints.maxWidth, constraints.maxHeight) - 24.0,
          );
          return _StageWheelWithGlyphs(st: st, wheelSide: wheelSide);
        },
      ),
    );
  }
}

class _StageWheelWithGlyphs extends StatelessWidget {
  final CastStageSnapshot st;
  final double wheelSide;

  const _StageWheelWithGlyphs({required this.st, required this.wheelSide});

  @override
  Widget build(BuildContext context) {
    final normalizedPlanets = st.planets
        .map((p) => {
              ...p,
              'lon': _bodyLonDeg(p),
            })
        .toList();
    final rawLons = normalizedPlanets.map(_bodyLonDeg).toList();
    final spreadLons = computeSpreadLongitudes(rawLons);
    final ascLon = st.cusps.length > 1 ? st.cusps[1] : 0.0;
    final mcLon = st.cusps.length > 10 ? st.cusps[10] : null;
    final radius = wheelSide / 2.0;
    final chartDefs = AppThemeController.instance.defaultChartSettings;
    final geom = ChartWheelGeometry.compute(
      radius,
      cuspsCount: st.cusps.length,
      hasOuter: false,
      zodiacRingStyle: chartDefs.zodiacRingStyle,
      showNakshatras: chartDefs.showNakshatrasDefault,
    );
    final glyphR = geom.glyphR;

    return SizedBox(
      width: wheelSide,
      height: wheelSide,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(wheelSide, wheelSide),
            painter: ChartWheelPainter(
              normalizedPlanets,
              st.cusps,
              lots: st.lots
                  .map((l) => {...l, 'lon': _bodyLonDeg(l)})
                  .toList(),
              aspects: st.aspects,
              ascOverride: st.cusps.length > 1 ? ascLon : null,
              mcOverride: mcLon,
              showAspects: st.showAspects,
              showLots: st.showLots,
              selectedPlanetIndex: st.selectedPlanetIndex,
            ),
          ),
          for (var i = 0; i < normalizedPlanets.length; i++)
            () {
              final p = normalizedPlanets[i];
              final rad =
                  ((180.0 + ascLon - spreadLons[i]) % 360.0) * math.pi / 180.0;
              final x = radius + glyphR * math.cos(rad) - 14.0;
              final y = radius + glyphR * math.sin(rad) - 14.0;
              final isSel = st.selectedPlanetIndex == i;
              final isRx = p['isRetrograde'] == true;
              final name = (p['name'] as String?) ?? '';
              final glyph = bodyGlyph(name);
              return Positioned(
                key: Key('stage_wheel_glyph_$i'),
                left: x,
                top: y,
                child: GestureDetector(
                  onTap: () => CastSessionService.instance
                      .selectPlanet(isSel ? null : i),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    decoration: BoxDecoration(
                      color: isSel
                          ? AppTheme.secondary.withValues(alpha: 0.24)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: isSel
                          ? Border.all(color: AppTheme.secondary, width: 1.3)
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          glyph,
                          style: TextStyle(
                            fontFamily: 'AstroSymbols',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: isSel ? AppTheme.gold : AppTheme.text,
                          ),
                        ),
                        if (isRx)
                          Text(
                            '℞',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

class _StageZrPanel extends StatelessWidget {
  final List<Map<String, dynamic>> periods;

  const _StageZrPanel({required this.periods});

  @override
  Widget build(BuildContext context) {
    if (periods.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            l10nOf(context).chartStageZrEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 14),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: periods.length,
      separatorBuilder: (_, _) =>
          Divider(height: 1, color: AppTheme.border),
      itemBuilder: (context, i) {
        final p = periods[i];
        final sign = (p['sign'] as String?) ?? '';
        final ruler = (p['ruler'] as String?) ?? '';
        final start = (p['start'] as String?) ?? '';
        final end = (p['end'] as String?) ?? '';
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 96,
                child: Text(
                  sign,
                  style: TextStyle(
                    color: AppTheme.secondary,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              SizedBox(
                width: 84,
                child: Text(
                  ruler,
                  style: TextStyle(color: AppTheme.gold, fontSize: 13),
                ),
              ),
              Expanded(
                child: Text(
                  '${start.length >= 10 ? start.substring(0, 10) : start}  →  ${end.length >= 10 ? end.substring(0, 10) : end}',
                  style:
                      TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── 10-foot TV workspace ─────────────────────────────────────────────────────

/// The views the TV can show, in the order the phone's ◀ ▶ cycle through.
const List<(String, String, IconData)> kTvViews = [
  ('chart', 'Chart', PIcons.donut_large_rounded),
  ('acg_globe', 'Globe', PIcons.public_rounded),
  ('planetarium_sky', 'Night Sky', PIcons.nights_stay_rounded),
  ('planetarium_solar', 'Orrery', PIcons.wb_sunny_outlined),
  ('zr', 'Releasing', PIcons.timeline_rounded),
];

String _tvViewLabel(AppLocalizations l10n, String id, String fallback) => switch (id) {
      'chart' => l10n.chartStageTvChart,
      'acg_globe' => l10n.chartStageTvGlobe,
      'planetarium_sky' => l10n.chartStageTvNightSky,
      'planetarium_solar' => l10n.chartStageTvOrrery,
      'zr' => l10n.chartStageTvReleasing,
      _ => fallback,
    };

/// The TV design space: Chromecast frames render at exactly this size, and
/// wired/mirrored screens scale it to fit, so every TV looks the same.
const Size kTvStageSize = Size(1920, 1080);

const _aspectGlyphs = {
  'conjunction': '☌', 'opposition': '☍', 'trine': '△', 'square': '□',
  'sextile': '⚹', 'quincunx': '⚻', 'semisextile': '⚺', 'semisquare': '∠',
  'sesquiquadrate': '⚼', 'quintile': 'Q', 'biquintile': 'bQ',
};

/// A complete 1920×1080 workspace: header with local time, the view bar,
/// the main canvas and a chart sidebar, sized for reading from a couch.
class TvWorkspace extends StatelessWidget {
  final CastStageSnapshot st;
  const TvWorkspace({super.key, required this.st});

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle(
      style: TextStyle(color: AppTheme.text, fontFamily: DefaultTextStyle.of(context).style.fontFamily),
      child: Container(
        width: kTvStageSize.width,
        height: kTvStageSize.height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppTheme.background,
              Color.lerp(AppTheme.background, AppTheme.primary, 0.08)!,
            ],
          ),
        ),
        // TV overscan: keep everything inside the title-safe area.
        padding: const EdgeInsets.fromLTRB(72, 48, 72, 44),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TvHeader(st: st),
            const SizedBox(height: 26),
            _TvNavBar(st: st),
            const SizedBox(height: 28),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _StagePrimaryCanvas(st: st)),
                  const SizedBox(width: 32),
                  SizedBox(width: 680, child: _TvSidebar(st: st)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TvHeader extends StatelessWidget {
  final CastStageSnapshot st;
  const _TvHeader({required this.st});

  @override
  Widget build(BuildContext context) {
    // The chart's own local time (its place's zone), not the phone's.
    final when = st.hasLocation
        ? formatJdAtPlace(st.jdUt, lat: st.lat, lon: st.lon, context: context)
        : formatJdLocal(st.jdUt, context: context);
    final place = st.hasLocation
        ? (st.subtitle.trim().isNotEmpty ? st.subtitle.trim() : '${st.lat.toStringAsFixed(2)}°, ${st.lon.toStringAsFixed(2)}°')
        : l10nOf(context).chartStageNoBirthplace;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                st.title.isEmpty ? l10nOf(context).chartStageSkyRightNow : st.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, letterSpacing: -1),
              ),
              const SizedBox(height: 6),
              Text(
                '$when  ·  $place',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 28, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
        if (st.frozen)
          Container(
            margin: const EdgeInsets.only(left: 24),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.warning.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppTheme.warning, width: 2),
            ),
            child: Text(l10nOf(context).chartStagePaused,
                style: TextStyle(color: AppTheme.warning, fontSize: 24, fontWeight: FontWeight.w800)),
          ),
        const SizedBox(width: 32),
        Text('PARABOLA',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 10, color: AppTheme.textMuted)),
      ],
    );
  }
}

class _TvNavBar extends StatelessWidget {
  final CastStageSnapshot st;
  const _TvNavBar({required this.st});

  @override
  Widget build(BuildContext context) {
    final current = kTvViews.indexWhere((v) => v.$1 == st.viewMode);
    return Row(
      children: [
        // Shrinks rather than overflows if labels grow (translations).
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                for (final (i, (id, label, icon)) in kTvViews.indexed) ...[
                  if (i > 0) const SizedBox(width: 14),
                  _TvNavPill(
                    label: _tvViewLabel(l10nOf(context), id, label),
                    icon: icon,
                    selected: i == current || (current < 0 && i == 0),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        Text(l10nOf(context).chartStageSwitchViewsHint,
            style: TextStyle(fontSize: 24, color: AppTheme.textMuted)),
      ],
    );
  }
}

class _TvNavPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  const _TvNavPill({required this.label, required this.icon, required this.selected});

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppTheme.background : AppTheme.text;
    return Material(
      color: selected ? AppTheme.primary : AppTheme.surface,
      shape: StadiumBorder(
          side: BorderSide(color: selected ? AppTheme.primary : AppTheme.border, width: 2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 30, color: fg),
              const SizedBox(width: 12),
              Text(label,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _TvSidebar extends StatelessWidget {
  final CastStageSnapshot st;
  const _TvSidebar({required this.st});

  Map<String, dynamic>? _planet(String name) =>
      st.planets.where((p) => p['name'] == name).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final l10n = l10nOf(context);
    final sun = _planet('Sun'), moon = _planet('Moon');
    final rising = st.hasLocation && st.cusps.length >= 13 ? st.cusps[1] : null;
    final aspects = [...st.aspects]..sort((a, b) =>
        (((a['orbDeg'] ?? a['orb'] ?? 99) as num).abs())
            .compareTo(((b['orbDeg'] ?? b['orb'] ?? 99) as num).abs()));
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppTheme.border, width: 2),
      ),
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (sun != null) Expanded(child: _BigThreeCell(l10n.chartStageBigSun, _bodyLonDeg(sun))),
              if (moon != null) Expanded(child: _BigThreeCell(l10n.chartStageBigMoon, _bodyLonDeg(moon))),
              if (rising != null) Expanded(child: _BigThreeCell(l10n.chartStageBigRising, rising)),
            ],
          ),
          const SizedBox(height: 26),
          _heading(l10n.chartStagePlanets),
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final rows = (st.planets.length / 2).ceil().clamp(1, 7);
              final half = rows;
              Widget col(int from) => Column(
                    children: [
                      for (var i = from; i < math.min(from + half, st.planets.length); i++)
                        SizedBox(height: c.maxHeight / rows, child: _planetRow(l10n, st.planets[i], i == st.selectedPlanetIndex)),
                    ],
                  );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: col(0)), const SizedBox(width: 18), Expanded(child: col(half))],
              );
            }),
          ),
          if (st.showAspects && aspects.isNotEmpty) ...[
            const SizedBox(height: 18),
            _heading(l10n.chartStageTightestAspects),
            const SizedBox(height: 10),
            for (final a in aspects.take(4)) _aspectRow(l10n, a),
          ],
          if (st.showLots && st.lots.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              [
                for (final l in st.lots.take(3))
                  '${localizeAstroName(l10n, '${l['name']}')}: ${localizedSignName(((_bodyLonDeg(l) % 360 + 360) % 360 ~/ 30) % 12)} ${(_bodyLonDeg(l) % 30).floor()}°',
              ].join('   ·   '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 22, color: AppTheme.textMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _heading(String t) => Text(t,
      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 4, color: AppTheme.secondary));

  Widget _planetRow(AppLocalizations l10n, Map<String, dynamic> p, bool selected) {
    final lon = _bodyLonDeg(p);
    final sign = ((lon % 360 + 360) % 360 ~/ 30) % 12;
    final deg = (lon % 30 + 30) % 30;
    final retro = p['isRetrograde'] == true;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: selected
          ? BoxDecoration(color: AppTheme.gold.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12))
          : null,
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(bodyGlyph((p['name'] as String?) ?? ''),
                style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 28, color: AppTheme.gold)),
          ),
          Expanded(
            child: Text(localizeAstroName(l10n, '${p['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
          ),
          // Fixed columns so degrees and signs line up down the list.
          SizedBox(
            width: 84,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                  "${deg.floor()}°${((deg - deg.floor()) * 60).floor().toString().padLeft(2, '0')}'",
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 30,
            child: Text(kSignGlyphs[sign],
                style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 26, color: AppTheme.secondary)),
          ),
          SizedBox(
            width: 28,
            child: Text(retro ? '℞' : '',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 24, color: AppTheme.warning, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _aspectRow(AppLocalizations l10n, Map<String, dynamic> a) {
    final b1 = (a['bodyA'] ?? a['body1'] ?? '') as String;
    final b2 = (a['bodyB'] ?? a['body2'] ?? '') as String;
    final typ = ((a['aspectName'] ?? a['aspectType'] ?? '') as String);
    final orb = ((a['orbDeg'] ?? a['orb']) as num?)?.toDouble().abs() ?? 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text('${bodyGlyph(b1)}  ${_aspectGlyphs[typ.toLowerCase()] ?? '·'}  ${bodyGlyph(b2)}',
              style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 30, color: AppTheme.gold)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(localizeAstroPhrase(l10n, '$b1 ${typ.toLowerCase()} $b2'),
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 24)),
          ),
          Text('${orb.toStringAsFixed(1)}°',
              style: TextStyle(fontSize: 24, color: AppTheme.textMuted)),
        ],
      ),
    );
  }
}

class _BigThreeCell extends StatelessWidget {
  final String label;
  final double lon;
  const _BigThreeCell(this.label, this.lon);

  @override
  Widget build(BuildContext context) {
    final sign = ((lon % 360 + 360) % 360 ~/ 30) % 12;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 3, color: AppTheme.textMuted)),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(kSignGlyphs[sign],
                style: TextStyle(fontFamily: 'AstroSymbols', fontSize: 44, color: AppTheme.secondary)),
            const SizedBox(width: 10),
            Flexible(
              child: Text(localizedSignName(sign), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ],
    );
  }
}


/// The Chromecast frame: the TV workspace rendered off screen at 1920×1080
/// with the app's theme and the phone's clock style.
Future<Uint8List> renderTvStagePng(CastStageSnapshot st) => renderWidgetToPng(
      MediaQuery(
        data: MediaQueryData(
          size: kTvStageSize,
          alwaysUse24HourFormat:
              WidgetsBinding.instance.platformDispatcher.alwaysUse24HourFormat,
        ),
        child: Localizations(
          locale: WidgetsBinding.instance.platformDispatcher.locale,
          delegates: const [
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          child: Theme(
            data: AppTheme.themeData,
            child: Material(
              type: MaterialType.transparency,
              child: DefaultTextStyle(
                style: TextStyle(fontFamily: AppTheme.themeData.textTheme.bodyMedium?.fontFamily),
                child: TvWorkspace(st: st),
              ),
            ),
          ),
        ),
      ),
      kTvStageSize,
    );
