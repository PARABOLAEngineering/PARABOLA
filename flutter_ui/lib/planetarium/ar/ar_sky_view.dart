import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../accessibility/astro_semantics.dart';
import '../../theme.dart';
import '../../widgets/knowledgebase_sheet.dart';
import '../planetarium_scene.dart';
import '../vector_planetarium_renderer.dart';
import 'ar_sky_bridge.dart';
import 'planetarium_body_facts.dart';
import '../../icons/parabola_icons.dart';
import '../../design_tokens.dart';

class _ArTargetCandidate {
  final String id;
  final String name;
  final String symbol;
  final String eclipticText;
  final double azimuthDeg;
  final double altitudeDeg;
  final double angularDistDeg;
  final Offset screenPos;
  final double? visualMag;
  final double? distAu;
  final bool isRetrograde;

  const _ArTargetCandidate({
    required this.id,
    required this.name,
    required this.symbol,
    required this.eclipticText,
    required this.azimuthDeg,
    required this.altitudeDeg,
    required this.angularDistDeg,
    required this.screenPos,
    this.visualMag,
    this.distAu,
    this.isRetrograde = false,
  });
}

/// Strictly isolated AR Sky Camera Overlay Widget.
///
/// Renders camera video (when granted/supported on iOS/Android) OR an atmospheric
/// simulated night viewfinder on desktop/headless runs, superimposes the realistic
/// observer Zodiacal Belt (±8°) and planets with prominent planetary symbols, and
/// displays a rich facts tooltip when pointing the center reticle at Jupiter or any
/// celestial target. Errors inside AR are caught locally and never affect the rest
/// of PARABOLA.
class PlanetariumArSkyView extends StatefulWidget {
  final PlanetariumScene scene;
  final PlanetariumDisplayOptions options;
  final double initialAzimuthDeg;
  final double initialAltitudeDeg;
  final VoidCallback? onExitAr;

  const PlanetariumArSkyView({
    super.key,
    required this.scene,
    required this.options,
    this.initialAzimuthDeg = 180.0,
    this.initialAltitudeDeg = 32.0,
    this.onExitAr,
  });

  @override
  State<PlanetariumArSkyView> createState() => _PlanetariumArSkyViewState();
}

class _PlanetariumArSkyViewState extends State<PlanetariumArSkyView> {
  StreamSubscription<ArSkyAttitude>? _attSub;
  ArSessionStartResult _session = const ArSessionStartResult();
  ArSkyAttitude _attitude =
      const ArSkyAttitude(azimuthDeg: 180.0, altitudeDeg: 32.0);
  Offset? _lastDragPos;
  String? _manualPinnedTargetId;
  String? _lastAnnouncedTargetId;

  @override
  void initState() {
    super.initState();
    _attitude = ArSkyAttitude(
      azimuthDeg: widget.initialAzimuthDeg,
      altitudeDeg: widget.initialAltitudeDeg,
    );
    _startArSafely();
  }

  Future<void> _startArSafely() async {
    _attSub = ArSkyBridge.instance.attitudeStream.listen((att) {
      if (!mounted) return;
      setState(() => _attitude = att);
      _maybeAnnounceLockedTarget();
    });
    final res = await ArSkyBridge.instance.startSession(
      initialAzimuthDeg: widget.initialAzimuthDeg,
      initialAltitudeDeg: widget.initialAltitudeDeg,
    );
    if (!mounted) return;
    setState(() {
      _session = res;
      _attitude = ArSkyBridge.instance.currentAttitude;
    });
    _maybeAnnounceLockedTarget();
  }

  @override
  void dispose() {
    _attSub?.cancel();
    ArSkyBridge.instance.stopSession();
    super.dispose();
  }

  double _angularSepDeg(double az1, double alt1, double az2, double alt2) {
    final a1 = alt1 * math.pi / 180.0;
    final a2 = alt2 * math.pi / 180.0;
    final dAz = (az1 - az2) * math.pi / 180.0;
    final cosD =
        (math.sin(a1) * math.sin(a2) + math.cos(a1) * math.cos(a2) * math.cos(dAz))
            .clamp(-1.0, 1.0);
    return math.acos(cosD) * 180.0 / math.pi;
  }

  _ArTargetCandidate? _findLockedOrSelectedTarget(Size viewportSize) {
    if (viewportSize.isEmpty) return null;
    final fovScale = (58.0 / _attitude.fovDeg).clamp(0.5, 4.0);
    final proj = CelestialDomeProjection(
      size: viewportSize,
      azimuthDeg: _attitude.azimuthDeg,
      altitudeDeg: _attitude.altitudeDeg,
      fovScale: fovScale,
    );

    _ArTargetCandidate? nearestInReticle;
    _ArTargetCandidate? manualPinned;

    for (final b in widget.scene.bodies) {
      if (b.id == 14) continue;
      final az = widget.scene.hasObserver ? b.azimuthDeg : ((-b.raDeg) % 360.0 + 360.0) % 360.0;
      final alt = widget.scene.hasObserver ? b.altitudeDeg : b.decDeg;
      final sp = proj.projectAzAlt(az, alt);
      if (sp == null) continue;
      final ang = _angularSepDeg(_attitude.azimuthDeg, _attitude.altitudeDeg, az, alt);
      final cand = _ArTargetCandidate(
        id: 'body_${b.id}',
        name: b.name,
        symbol: planetGlyphFor(b.name),
        eclipticText: formatPlanetEcliptic(b),
        azimuthDeg: az,
        altitudeDeg: alt,
        angularDistDeg: ang,
        screenPos: sp.offset,
        visualMag: b.visualMag,
        distAu: b.distAu,
        isRetrograde: b.isRetrograde,
      );
      if (_manualPinnedTargetId == cand.id) manualPinned = cand;
      if (ang <= 7.5 &&
          (nearestInReticle == null || ang < nearestInReticle.angularDistDeg)) {
        nearestInReticle = cand;
      }
    }

    if (nearestInReticle != null) return nearestInReticle;

    // Also allow aiming at 1st-magnitude reference stars if no planet is centered
    for (final s in widget.scene.stars) {
      if (s.mag > 2.2) continue;
      final az = widget.scene.hasObserver ? s.azimuthDeg : ((-s.raDeg) % 360.0 + 360.0) % 360.0;
      final alt = widget.scene.hasObserver ? s.altitudeDeg : s.decDeg;
      final sp = proj.projectAzAlt(az, alt);
      if (sp == null) continue;
      final ang = _angularSepDeg(_attitude.azimuthDeg, _attitude.altitudeDeg, az, alt);
      final cand = _ArTargetCandidate(
        id: 'star_${s.id}',
        name: s.name,
        symbol: '✦',
        eclipticText: 'Constellation ${s.constellation}',
        azimuthDeg: az,
        altitudeDeg: alt,
        angularDistDeg: ang,
        screenPos: sp.offset,
        visualMag: s.mag,
      );
      if (_manualPinnedTargetId == cand.id) manualPinned = cand;
      if (ang <= 5.5 &&
          (nearestInReticle == null || ang < nearestInReticle.angularDistDeg)) {
        nearestInReticle = cand;
      }
    }

    return manualPinned ?? nearestInReticle;
  }

  void _maybeAnnounceLockedTarget() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final size = box?.hasSize == true ? box!.size : const Size(800, 600);
    final locked = _findLockedOrSelectedTarget(size);
    if (locked != null && locked.id != _lastAnnouncedTargetId) {
      _lastAnnouncedTargetId = locked.id;
      announceForAccessibility(
        context,
        'AR Sky locked on ${locked.name}, ${locked.eclipticText}, altitude ${locked.altitudeDeg.toStringAsFixed(0)} degrees, azimuth ${locked.azimuthDeg.toStringAsFixed(0)} degrees.',
      );
    } else if (locked == null) {
      _lastAnnouncedTargetId = null;
    }
  }

  void _aimAtBody(PlanetariumBodyData b) {
    final az = widget.scene.hasObserver ? b.azimuthDeg : ((-b.raDeg) % 360.0 + 360.0) % 360.0;
    final alt = widget.scene.hasObserver ? b.altitudeDeg : b.decDeg;
    setState(() => _manualPinnedTargetId = 'body_${b.id}');
    ArSkyBridge.instance.setManualAttitude(azimuthDeg: az, altitudeDeg: alt);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      key: const Key('planetarium_ar_view'),
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        final locked = _findLockedOrSelectedTarget(viewportSize);
        final facts = locked != null
            ? resolvePlanetariumBodyFacts(
                name: locked.name,
                fallbackSubtitle: locked.eclipticText,
              )
            : null;
        final fovScale = (58.0 / _attitude.fovDeg).clamp(0.5, 4.0);

        return GestureDetector(
          onPanStart: (d) => _lastDragPos = d.localPosition,
          onPanUpdate: (d) {
            final prev = _lastDragPos ?? d.localPosition;
            final delta = d.localPosition - prev;
            _lastDragPos = d.localPosition;
            final sens = 0.26 / fovScale;
            ArSkyBridge.instance.setManualAttitude(
              azimuthDeg: _attitude.azimuthDeg - delta.dx * sens,
              altitudeDeg: _attitude.altitudeDeg + delta.dy * sens,
            );
          },
          onTapUp: (d) {
            // Allow tapping any nearby visible body in AR view to point & pin it
            final proj = CelestialDomeProjection(
              size: viewportSize,
              azimuthDeg: _attitude.azimuthDeg,
              altitudeDeg: _attitude.altitudeDeg,
              fovScale: fovScale,
            );
            for (final b in widget.scene.bodies) {
              if (b.id == 14) continue;
              final sp = proj.projectSky(
                scene: widget.scene,
                azimuthDeg: b.azimuthDeg,
                altitudeDeg: b.altitudeDeg,
                raDeg: b.raDeg,
                decDeg: b.decDeg,
              );
              if (sp != null && (sp.offset - d.localPosition).distance <= 28.0) {
                _aimAtBody(b);
                return;
              }
            }
          },
          child: Stack(
            children: [
              // Layer 1: Live native camera Texture OR simulated nocturnal viewfinder
              Positioned.fill(
                child: _session.textureId != null
                    ? FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: viewportSize.width,
                          height: viewportSize.height,
                          child: Texture(textureId: _session.textureId!),
                        ),
                      )
                    : Container(
                        decoration: const BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment.center,
                            radius: 1.05,
                            colors: [
                              Color(0xFF0A1429),
                              Color(0xFF050914),
                              Color(0xFF020308),
                            ],
                          ),
                        ),
                      ),
              ),

              // Layer 2: Transparent celestial Zodiacal Belt, planets, symbols & crosshair
              Positioned.fill(
                child: CustomPaint(
                  size: viewportSize,
                  painter: _ArSkyOverlayPainter(
                    scene: widget.scene,
                    attitude: _attitude,
                    options: widget.options,
                    lockedTargetId: locked?.id,
                  ),
                ),
              ),

              // Layer 3: Top telemetry pill + quick target finder (incl. Jupiter)
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: AppTheme.border.withValues(alpha: 0.7)),
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Icon(
                            _session.hasCamera
                                ? PIcons.videocam_rounded
                                : PIcons.view_in_ar_rounded,
                            color: AppTheme.secondary,
                            size: 14,
                          ),
                          Text(
                            'AR SKY • Az ${_attitude.azimuthDeg.toStringAsFixed(0)}° • Alt ${_attitude.altitudeDeg.toStringAsFixed(0)}° • ${_session.statusMessage}',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 10,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: widget.scene.bodies
                            .where((b) =>
                                b.id != 14 &&
                                const {
                                  'Sun',
                                  'Moon',
                                  'Mercury',
                                  'Venus',
                                  'Mars',
                                  'Jupiter',
                                  'Saturn',
                                }.contains(b.name))
                            .map((b) {
                              final isLocked = locked?.id == 'body_${b.id}';
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  key: Key('ar_quick_aim_${b.name.toLowerCase()}'),
                                  avatar: Text(
                                    planetGlyphFor(b.name),
                                    style: TextStyle(
                                      color: isLocked
                                          ? AppTheme.secondary
                                          : AppTheme.text,
                                      fontFamily: 'AstroSymbols',
                                    ),
                                  ),
                                  label: Text(
                                    b.name,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  onPressed: () => _aimAtBody(b),
                                ),
                              );
                            })
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),

              // Layer 4: Locked Celestial Body Facts Tooltip Card (e.g. Jupiter ♃)
              if (locked != null && facts != null)
                Positioned(
                  bottom: 12,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Semantics(
                        container: true,
                        liveRegion: true,
                        label:
                            'AR Target Locked: ${facts.name}. ${facts.headline}. ${facts.astronomyFacts.join(" ")} ${facts.astrologyFacts.join(" ")}',
                        child: Container(
                          key: const Key('ar_locked_facts_tooltip'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: AppTheme.secondary.withValues(alpha: 0.72),
                              width: 1.4,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppTheme.primary
                                            .withValues(alpha: 0.5),
                                      ),
                                    ),
                                    child: Text(
                                      facts.symbol,
                                      key: const Key('ar_locked_body_symbol'),
                                      style: TextStyle(
                                        color: AppTheme.gold,
                                        fontSize: 24,
                                        fontFamily: 'AstroSymbols',
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              facts.name,
                                              style: TextStyle(
                                                color: AppTheme.text,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppTheme.secondary
                                                    .withValues(alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '${locked.eclipticText}${locked.isRetrograde ? ' ℞' : ''}',
                                                style: TextStyle(
                                                  color: AppTheme.secondary,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${facts.headline} • Az ${locked.azimuthDeg.toStringAsFixed(1)}° • Alt ${locked.altitudeDeg.toStringAsFixed(1)}°'
                                          '${locked.distAu != null ? ' • ${locked.distAu!.toStringAsFixed(2)} AU' : ''}',
                                          style: TextStyle(
                                            color: AppTheme.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (facts.kbSlug.isNotEmpty)
                                    IconButton(
                                      key: const Key('ar_facts_kb_btn'),
                                      tooltip:
                                          'Open ${facts.name} NASA Science & Knowledgebase',
                                      icon: Icon(PIcons.menu_book_rounded,
                                          color: AppTheme.secondary, size: 19),
                                      onPressed: () =>
                                          showKnowledgebaseArticleSheet(
                                        context,
                                        slug: facts.kbSlug,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ...facts.astronomyFacts.take(2).map(
                                    (f) => Padding(
                                      padding: const EdgeInsets.only(bottom: 3),
                                      child: Text(
                                        '• $f',
                                        style: TextStyle(
                                          color: AppTheme.text,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ),
                                  ),
                              ...facts.astrologyFacts.take(1).map(
                                    (f) => Padding(
                                      padding: const EdgeInsets.only(bottom: 3),
                                      child: Text(
                                        '• $f',
                                        style: TextStyle(
                                          color: AppTheme.secondary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ),
                                  ),
                              if (facts.observationTip.isNotEmpty)
                                Text(
                                  'Tip: ${facts.observationTip}',
                                  style: TextStyle(
                                    color: AppTheme.gold,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (facts.kbSlug.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                ActionChip(
                                  key: const Key('ar_locked_kb_hyperlink'),
                                  visualDensity: AppDensity.compact,
                                  avatar: Icon(PIcons.public_rounded,
                                      size: 13, color: AppTheme.secondary),
                                  label: const Text(
                                    'NASA Science & Knowledgebase →',
                                    style: TextStyle(fontSize: 10.5),
                                  ),
                                  onPressed: () => showKnowledgebaseArticleSheet(
                                    context,
                                    slug: facts.kbSlug,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ArSkyOverlayPainter extends CustomPainter {
  final PlanetariumScene scene;
  final ArSkyAttitude attitude;
  final PlanetariumDisplayOptions options;
  final String? lockedTargetId;

  const _ArSkyOverlayPainter({
    required this.scene,
    required this.attitude,
    required this.options,
    this.lockedTargetId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final fovScale = (58.0 / attitude.fovDeg).clamp(0.5, 4.0);
    final proj = CelestialDomeProjection(
      size: size,
      azimuthDeg: attitude.azimuthDeg,
      altitudeDeg: attitude.altitudeDeg,
      fovScale: fovScale,
    );

    // 1. Superimposed ±8° Zodiacal Belt + Center Ecliptic
    if (options.showEcliptic && scene.eclipticPoints.isNotEmpty) {
      final nPts = scene.eclipticNorthPoints;
      final sPts = scene.eclipticSouthPoints;
      if (nPts.length == scene.eclipticPoints.length &&
          sPts.length == scene.eclipticPoints.length) {
        final fill = Paint()
          ..color = const Color(0xFFFFD670).withValues(alpha: 0.08)
          ..style = PaintingStyle.fill;
        Offset? pn0;
        Offset? ps0;
        for (int i = 0; i <= scene.eclipticPoints.length; i++) {
          final idx = i % scene.eclipticPoints.length;
          final pn = proj.projectSky(
            scene: scene,
            azimuthDeg: nPts[idx].azimuthDeg,
            altitudeDeg: nPts[idx].altitudeDeg,
            raDeg: nPts[idx].raDeg,
            decDeg: nPts[idx].decDeg,
          );
          final ps = proj.projectSky(
            scene: scene,
            azimuthDeg: sPts[idx].azimuthDeg,
            altitudeDeg: sPts[idx].altitudeDeg,
            raDeg: sPts[idx].raDeg,
            decDeg: sPts[idx].decDeg,
          );
          if (pn == null || ps == null) {
            pn0 = null;
            ps0 = null;
            continue;
          }
          if (pn0 != null &&
              ps0 != null &&
              (pn.offset - pn0).distance < size.longestSide * 0.7) {
            canvas.drawPath(
              Path()
                ..moveTo(pn0.dx, pn0.dy)
                ..lineTo(pn.offset.dx, pn.offset.dy)
                ..lineTo(ps.offset.dx, ps.offset.dy)
                ..lineTo(ps0.dx, ps0.dy)
                ..close(),
              fill,
            );
          }
          pn0 = pn.offset;
          ps0 = ps.offset;
        }
      }

      final eclPaint = Paint()
        ..color = const Color(0xFFFFD670).withValues(alpha: 0.45)
        ..strokeWidth = 1.2;
      Offset? prev;
      for (int i = 0; i <= scene.eclipticPoints.length; i++) {
        final pt = scene.eclipticPoints[i % scene.eclipticPoints.length];
        final sp = proj.projectSky(
          scene: scene,
          azimuthDeg: pt.azimuthDeg,
          altitudeDeg: pt.altitudeDeg,
          raDeg: pt.raDeg,
          decDeg: pt.decDeg,
        );
        if (sp == null) {
          prev = null;
          continue;
        }
        if (prev != null && (sp.offset - prev).distance < size.longestSide) {
          canvas.drawLine(prev, sp.offset, eclPaint);
        }
        prev = sp.offset;
      }
    }

    // 2. Constellations & brightest stars
    final starPts = <String, Offset>{};
    for (final s in scene.stars) {
      final sp = proj.projectSky(
        scene: scene,
        azimuthDeg: s.azimuthDeg,
        altitudeDeg: s.altitudeDeg,
        raDeg: s.raDeg,
        decDeg: s.decDeg,
      );
      if (sp == null) continue;
      starPts[s.id] = sp.offset;
      if (s.mag < 2.8) {
        canvas.drawCircle(
          sp.offset,
          (3.0 - s.mag * 0.45).clamp(1.2, 3.6),
          Paint()..color = const Color(0xFFDDE8FF).withValues(alpha: 0.75),
        );
      }
    }
    if (options.showConstellations) {
      final conPaint = Paint()
        ..color = AppTheme.secondary.withValues(alpha: 0.28)
        ..strokeWidth = 0.95;
      for (final seg in scene.constellations) {
        final a = starPts[seg.aId];
        final b = starPts[seg.bId];
        if (a != null && b != null && (a - b).distance < size.longestSide) {
          canvas.drawLine(a, b, conPaint);
        }
      }
    }

    // 3. Mathematical horizon line in AR camera view
    if (options.showHorizon && scene.hasObserver) {
      final hzPaint = Paint()
        ..color = AppTheme.secondary.withValues(alpha: 0.45)
        ..strokeWidth = 1.2;
      Offset? prev;
      for (int i = 0; i <= 72; i++) {
        final az = i * 5.0;
        final sp = proj.projectAzAlt(az, scene.horizonAltAtAzimuth(az));
        if (sp == null) {
          prev = null;
          continue;
        }
        if (prev != null && (sp.offset - prev).distance < size.longestSide) {
          canvas.drawLine(prev, sp.offset, hzPaint);
        }
        prev = sp.offset;
      }
    }

    // 4. Planets & Symbols
    for (final b in scene.bodies) {
      if (b.id == 14) continue;
      final sp = proj.projectSky(
        scene: scene,
        azimuthDeg: b.azimuthDeg,
        altitudeDeg: b.altitudeDeg,
        raDeg: b.raDeg,
        decDeg: b.decDeg,
      );
      if (sp == null) continue;
      final isLocked = lockedTargetId == 'body_${b.id}';
      final col = b.name == 'Jupiter'
          ? AppTheme.gold
          : (b.name == 'Mars' ? AppTheme.error : AppTheme.secondary);

      if (isLocked) {
        canvas.drawCircle(
          sp.offset,
          24,
          Paint()
            ..color = AppTheme.secondary.withValues(alpha: 0.25)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          sp.offset,
          24,
          Paint()
            ..color = AppTheme.secondary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      }

      canvas.drawCircle(
        sp.offset,
        isLocked ? 8.0 : 5.5,
        Paint()..color = col,
      );
      _paintText(
        canvas,
        '${planetGlyphFor(b.name)} ${b.name}',
        sp.offset + const Offset(14, -10),
        color: isLocked ? Colors.white : col,
        fontSize: isLocked ? 14 : 11.5,
      );
    }

    // 5. Center AR aiming reticle
    final c = Offset(size.width / 2, size.height / 2);
    final retPaint = Paint()
      ..color = (lockedTargetId != null ? AppTheme.secondary : Colors.white)
          .withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    canvas.drawCircle(c, 26, retPaint);
    canvas.drawLine(Offset(c.dx - 34, c.dy), Offset(c.dx - 16, c.dy), retPaint);
    canvas.drawLine(Offset(c.dx + 16, c.dy), Offset(c.dx + 34, c.dy), retPaint);
    canvas.drawLine(Offset(c.dx, c.dy - 34), Offset(c.dx, c.dy - 16), retPaint);
    canvas.drawLine(Offset(c.dx, c.dy + 16), Offset(c.dx, c.dy + 34), retPaint);
  }

  void _paintText(Canvas canvas, String text, Offset pos,
      {required Color color, required double fontSize}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontFamily: 'AstroSymbols',
          fontWeight: FontWeight.w700,
          shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _ArSkyOverlayPainter oldDelegate) =>
      oldDelegate.scene != scene ||
      oldDelegate.attitude != attitude ||
      oldDelegate.options != options ||
      oldDelegate.lockedTargetId != lockedTargetId;
}
