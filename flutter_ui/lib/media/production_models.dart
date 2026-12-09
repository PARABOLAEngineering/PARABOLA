import 'package:flutter/foundation.dart';

/// Supported internal media production test scenes (Tests A–F).
enum MediaSceneKind {
  standardChart,
  animatedChart,
  overlaysDemo,
  acgGlobe,
  combinedScene,
  transparencyAlpha;

  static MediaSceneKind fromWire(String? raw) {
    switch (raw) {
      case 'animatedChart':
        return MediaSceneKind.animatedChart;
      case 'overlaysDemo':
        return MediaSceneKind.overlaysDemo;
      case 'acgGlobe':
        return MediaSceneKind.acgGlobe;
      case 'combinedScene':
        return MediaSceneKind.combinedScene;
      case 'transparencyAlpha':
        return MediaSceneKind.transparencyAlpha;
      case 'standardChart':
      default:
        return MediaSceneKind.standardChart;
    }
  }
}

/// Frame capture mechanism under test.
enum MediaCaptureMethod {
  sceneSync,
  repaintBoundaryAsync,
  windowVsyncScheduled;

  static MediaCaptureMethod fromWire(String? raw) {
    switch (raw) {
      case 'repaintBoundaryAsync':
        return MediaCaptureMethod.repaintBoundaryAsync;
      case 'windowVsyncScheduled':
        return MediaCaptureMethod.windowVsyncScheduled;
      case 'sceneSync':
      default:
        return MediaCaptureMethod.sceneSync;
    }
  }
}

/// Visual presentation palette for chart backdrops and typography.
enum MediaThemePreset {
  obsidian,
  helioGold,
  transparentStage;

  static MediaThemePreset fromWire(String? raw) {
    switch (raw) {
      case 'helioGold':
        return MediaThemePreset.helioGold;
      case 'transparentStage':
        return MediaThemePreset.transparentStage;
      case 'obsidian':
      default:
        return MediaThemePreset.obsidian;
    }
  }
}

enum OverlayAnimationKind {
  fade,
  slideUp,
  scalePop;

  static OverlayAnimationKind fromWire(String? raw) {
    switch (raw) {
      case 'slideUp':
        return OverlayAnimationKind.slideUp;
      case 'scalePop':
        return OverlayAnimationKind.scalePop;
      case 'fade':
      default:
        return OverlayAnimationKind.fade;
    }
  }
}

/// What an overlay is; `tooltip` pins itself to a body on the chart wheel.
enum OverlayKind {
  card,
  caption,
  title,
  tooltip;

  static OverlayKind fromWire(String? raw) => switch (raw) {
        'caption' => OverlayKind.caption,
        'title' => OverlayKind.title,
        'tooltip' => OverlayKind.tooltip,
        _ => OverlayKind.card,
      };
}

@immutable
class MediaOverlaySpec {
  final String id;
  final String text;
  final String subtitle;
  final double xNorm;
  final double yNorm;
  final double widthNorm;
  final double fontSize;
  final int fontWeight;
  final int textColorArgb;
  final int bgColorArgb;
  final int borderColorArgb;
  final double opacity;
  final int zIndex;
  final double startSec;
  final double endSec;
  final double entryDurationSec;
  final double exitDurationSec;
  final OverlayAnimationKind animation;
  final OverlayKind kind;

  /// Body a tooltip points at ("Mars"); [anchorB] makes it about their aspect.
  final String? anchor;
  final String? anchorB;

  /// Live facts shown when [text] is empty: name, sign, degree, house, rx,
  /// speed, aspect, orb.
  final List<String> fields;

  const MediaOverlaySpec({
    required this.id,
    required this.text,
    this.subtitle = '',
    this.xNorm = 0.08,
    this.yNorm = 0.72,
    this.widthNorm = 0.44,
    this.fontSize = 18.0,
    this.fontWeight = 700,
    this.textColorArgb = 0xFFEDF2FA,
    this.bgColorArgb = 0xD90F1623,
    this.borderColorArgb = 0x807CE0F4,
    this.opacity = 1.0,
    this.zIndex = 1,
    this.startSec = 0.0,
    this.endSec = 60.0,
    this.entryDurationSec = 0.35,
    this.exitDurationSec = 0.35,
    this.animation = OverlayAnimationKind.slideUp,
    this.kind = OverlayKind.card,
    this.anchor,
    this.anchorB,
    this.fields = const [],
  });

  factory MediaOverlaySpec.fromJson(Map<String, dynamic> m) {
    return MediaOverlaySpec(
      id: (m['id'] ?? 'overlay').toString(),
      text: (m['text'] ?? '').toString(),
      subtitle: (m['subtitle'] ?? '').toString(),
      xNorm: ((m['xNorm'] as num?)?.toDouble() ?? 0.08).clamp(-0.5, 1.5),
      yNorm: ((m['yNorm'] as num?)?.toDouble() ?? 0.72).clamp(-0.5, 1.5),
      widthNorm:
          ((m['widthNorm'] as num?)?.toDouble() ?? 0.44).clamp(0.15, 0.96),
      fontSize: ((m['fontSize'] as num?)?.toDouble() ?? 18.0).clamp(9.0, 72.0),
      fontWeight: (m['fontWeight'] as num?)?.toInt() ?? 700,
      textColorArgb: (m['textColorArgb'] as num?)?.toInt() ?? 0xFFEDF2FA,
      bgColorArgb: (m['bgColorArgb'] as num?)?.toInt() ?? 0xD90F1623,
      borderColorArgb: (m['borderColorArgb'] as num?)?.toInt() ?? 0x807CE0F4,
      opacity: ((m['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      zIndex: (m['zIndex'] as num?)?.toInt() ?? 1,
      startSec: (m['startSec'] as num?)?.toDouble() ?? 0.0,
      endSec: (m['endSec'] as num?)?.toDouble() ?? 60.0,
      entryDurationSec:
          ((m['entryDurationSec'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 5.0),
      exitDurationSec:
          ((m['exitDurationSec'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 5.0),
      animation: OverlayAnimationKind.fromWire(m['animation']?.toString()),
      kind: OverlayKind.fromWire(m['kind']?.toString()),
      anchor: _nonEmpty(m['anchor']),
      anchorB: _nonEmpty(m['anchorB']),
      fields: [
        for (final f in (m['fields'] as List?) ?? const []) f.toString(),
      ],
    );
  }
}

String? _nonEmpty(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// Static scene geometry & cached ACG/natal payload sent once per scene setup.
class MediaSceneStaticData {
  final int sceneRevision;
  final String title;
  final String subtitle;
  final double lat;
  final double lon;
  final bool hasLocation;
  final List<double> natalCusps;
  final List<Map<String, dynamic>> natalPlanets;
  final List<Map<String, dynamic>> acgCurves;
  final List<Map<String, dynamic>> acgCities;
  final List<Map<String, dynamic>> acgParans;

  const MediaSceneStaticData({
    this.sceneRevision = 0,
    this.title = 'PARABOLA PRODUCTION',
    this.subtitle = '',
    this.lat = 51.4779,
    this.lon = -0.0015,
    this.hasLocation = true,
    this.natalCusps = const [],
    this.natalPlanets = const [],
    this.acgCurves = const [],
    this.acgCities = const [],
    this.acgParans = const [],
  });

  factory MediaSceneStaticData.fromJson(Map<String, dynamic> m) {
    List<Map<String, dynamic>> listOfMaps(String key) {
      final raw = m[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(growable: false);
    }

    final rawCusps = m['natalCusps'];
    final cusps = rawCusps is List
        ? rawCusps
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList(growable: false)
        : const <double>[];

    return MediaSceneStaticData(
      sceneRevision: (m['sceneRevision'] as num?)?.toInt() ?? 0,
      title: (m['title'] ?? 'PARABOLA PRODUCTION').toString(),
      subtitle: (m['subtitle'] ?? '').toString(),
      lat: (m['lat'] as num?)?.toDouble() ?? 51.4779,
      lon: (m['lon'] as num?)?.toDouble() ?? -0.0015,
      hasLocation: (m['hasLocation'] as bool?) ?? true,
      natalCusps: cusps,
      natalPlanets: listOfMaps('natalPlanets'),
      acgCurves: listOfMaps('acgCurves'),
      acgCities: listOfMaps('acgCities'),
      acgParans: listOfMaps('acgParans'),
    );
  }
}

/// Deterministic per-frame state command issued by Rust over the media pipe.
class MediaFrameCommand {
  final int frameIndex;
  final int timestampUs;
  final int fpsNum;
  final int fpsDen;
  final int width;
  final int height;
  final MediaSceneKind sceneKind;
  final MediaThemePreset themePreset;
  final bool transparentBackground;
  final MediaCaptureMethod captureMethod;
  final double jdUt;
  final List<Map<String, dynamic>> planets;
  final List<Map<String, dynamic>> outerPlanets;
  final List<Map<String, dynamic>> aspects;
  final List<Map<String, dynamic>> lots;
  final List<double> cusps;
  final int? highlightedPlanetIndex;
  final String? hoveredPlanet;
  final String? hoveredAngle;
  final int? highlightedParanIndex;
  final int? selectedCityIndex;
  final double globeLonDeg;
  final double globeLatDeg;
  final double globeZoom;
  final double acg2dBlend;
  final double transitionProgress;
  final List<MediaOverlaySpec> overlays;

  const MediaFrameCommand({
    this.frameIndex = 0,
    this.timestampUs = 0,
    this.fpsNum = 30,
    this.fpsDen = 1,
    this.width = 1280,
    this.height = 720,
    this.sceneKind = MediaSceneKind.standardChart,
    this.themePreset = MediaThemePreset.obsidian,
    this.transparentBackground = false,
    this.captureMethod = MediaCaptureMethod.sceneSync,
    this.jdUt = 2451545.0,
    this.planets = const [],
    this.outerPlanets = const [],
    this.aspects = const [],
    this.lots = const [],
    this.cusps = const [],
    this.highlightedPlanetIndex,
    this.hoveredPlanet,
    this.hoveredAngle,
    this.highlightedParanIndex,
    this.selectedCityIndex,
    this.globeLonDeg = -35.0,
    this.globeLatDeg = 22.0,
    this.globeZoom = 1.05,
    this.acg2dBlend = 0.0,
    this.transitionProgress = 0.0,
    this.overlays = const [],
  });

  double get timestampSec => timestampUs / 1e6;

  factory MediaFrameCommand.fromJson(Map<String, dynamic> m) {
    List<Map<String, dynamic>> listOfMaps(String key) {
      final raw = m[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(growable: false);
    }

    final rawCusps = m['cusps'];
    final cusps = rawCusps is List
        ? rawCusps
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList(growable: false)
        : const <double>[];

    final rawOverlays = m['overlays'];
    final overlays = rawOverlays is List
        ? rawOverlays
            .whereType<Map>()
            .map((e) => MediaOverlaySpec.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false)
        : const <MediaOverlaySpec>[];

    return MediaFrameCommand(
      frameIndex: (m['frameIndex'] as num?)?.toInt() ?? 0,
      timestampUs: (m['timestampUs'] as num?)?.toInt() ?? 0,
      fpsNum: (m['fpsNum'] as num?)?.toInt() ?? 30,
      fpsDen: (m['fpsDen'] as num?)?.toInt() ?? 1,
      width: (m['width'] as num?)?.toInt() ?? 1280,
      height: (m['height'] as num?)?.toInt() ?? 720,
      sceneKind: MediaSceneKind.fromWire(m['sceneKind']?.toString()),
      themePreset: MediaThemePreset.fromWire(m['themePreset']?.toString()),
      transparentBackground: (m['transparentBackground'] as bool?) ?? false,
      captureMethod: MediaCaptureMethod.fromWire(m['captureMethod']?.toString()),
      jdUt: (m['jdUt'] as num?)?.toDouble() ?? 2451545.0,
      planets: listOfMaps('planets'),
      outerPlanets: listOfMaps('outerPlanets'),
      aspects: listOfMaps('aspects'),
      lots: listOfMaps('lots'),
      cusps: cusps,
      highlightedPlanetIndex:
          (m['highlightedPlanetIndex'] as num?)?.toInt(),
      hoveredPlanet: m['hoveredPlanet']?.toString(),
      hoveredAngle: m['hoveredAngle']?.toString(),
      highlightedParanIndex: (m['highlightedParanIndex'] as num?)?.toInt(),
      selectedCityIndex: (m['selectedCityIndex'] as num?)?.toInt(),
      globeLonDeg: (m['globeLonDeg'] as num?)?.toDouble() ?? -35.0,
      globeLatDeg: (m['globeLatDeg'] as num?)?.toDouble() ?? 22.0,
      globeZoom: (m['globeZoom'] as num?)?.toDouble() ?? 1.05,
      acg2dBlend: (m['acg2dBlend'] as num?)?.toDouble() ?? 0.0,
      transitionProgress:
          (m['transitionProgress'] as num?)?.toDouble() ?? 0.0,
      overlays: overlays,
    );
  }
}
