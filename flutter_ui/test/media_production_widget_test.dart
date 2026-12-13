import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/media/media_worker.dart';
import 'package:flutter_ui/media/production_models.dart';
import 'package:flutter_ui/screens/acg_view_screen.dart';

MediaSceneStaticData _sampleStaticData() {
  final samplePlanets = [
    {'name': 'Sun', 'lon': 280.37, 'speedLon': 1.02},
    {'name': 'Moon', 'lon': 223.32, 'speedLon': 13.2},
    {'name': 'Mercury', 'lon': 271.89, 'speedLon': 1.45},
    {'name': 'Venus', 'lon': 241.57, 'speedLon': 1.18},
    {'name': 'Mars', 'lon': 327.96, 'speedLon': 0.78},
    {'name': 'Jupiter', 'lon': 25.25, 'speedLon': 0.14},
    {'name': 'Saturn', 'lon': 40.40, 'speedLon': 0.08},
  ];
  final cusps = [
    0.0,
    12.0,
    42.0,
    72.0,
    102.0,
    132.0,
    162.0,
    192.0,
    222.0,
    252.0,
    282.0,
    312.0,
    342.0,
  ];
  final acgCurves = [
    {
      'planet': 'Venus',
      'zenithLat': 21.3,
      'zenithLon': -42.5,
      'mc': [
        [
          {'lat': -60.0, 'lon': -42.5},
          {'lat': 60.0, 'lon': -42.5},
        ],
      ],
      'ic': [
        [
          {'lat': -60.0, 'lon': 137.5},
          {'lat': 60.0, 'lon': 137.5},
        ],
      ],
      'asc': [
        [
          {'lat': -50.0, 'lon': -95.0},
          {'lat': 0.0, 'lon': -48.0},
          {'lat': 50.0, 'lon': 5.0},
        ],
      ],
      'dsc': [
        [
          {'lat': -50.0, 'lon': 85.0},
          {'lat': 50.0, 'lon': -175.0},
        ],
      ],
    },
  ];
  final acgCities = [
    {
      'city': 'Lisbon',
      'country': 'PT',
      'lat': 38.72,
      'lon': -9.14,
      'planet': 'Venus',
      'angle': 'ASC',
      'orbDeg': 0.42,
      'distanceKm': 46.7,
      'population': 544851,
    },
  ];
  final acgParans = [
    {
      'planetA': 'Venus',
      'angleA': 'MC',
      'planetB': 'Jupiter',
      'angleB': 'ASC',
      'lat': 34.2,
      'lon': -42.5,
    },
  ];
  return MediaSceneStaticData(
    sceneRevision: 1,
    title: 'PARABOLA PRODUCTION TEST',
    subtitle: 'J2000.0 Reference',
    lat: 40.71,
    lon: -74.0,
    hasLocation: true,
    natalCusps: cusps,
    natalPlanets: samplePlanets,
    acgCurves: acgCurves,
    acgCities: acgCities,
    acgParans: acgParans,
  );
}

void main() {
  testWidgets(
      'OffscreenStageRenderer renders Tests A-F, preserves alpha, seeks deterministically & live-edits overlays',
      (tester) async {
    await tester.runAsync(() async {
      await ensureMediaAssetsPreloaded();
      final renderer = OffscreenStageRenderer();
      addTearDown(renderer.dispose);
      final staticData = _sampleStaticData();
      renderer.setStaticData(staticData);

      final cam0 = evaluateDeterministicAcgCamera(mediaTimeSec: 0.0);
      final cam1 = evaluateDeterministicAcgCamera(mediaTimeSec: 1.5);
      expect(cam1.centerLonDeg, isNot(cam0.centerLonDeg));

      // Test A (Standard Chart @ 1280x720) & deterministic replay
      final cmdA = MediaFrameCommand(
        frameIndex: 0,
        timestampUs: 0,
        width: 1280,
        height: 720,
        sceneKind: MediaSceneKind.standardChart,
        planets: staticData.natalPlanets,
        cusps: staticData.natalCusps,
      );
      final capA1 = await renderer.renderAndCapture(cmdA);
      final capA2 = await renderer.renderAndCapture(cmdA);
      expect(capA1.rgbaBytes.length, 1280 * 720 * 4);
      expect(listEquals(capA1.rgbaBytes, capA2.rgbaBytes), isTrue);

      // Test D (Priority ACG Globe @ 1280x720, then seek forward, seek back, verify pixel identity)
      final globeAt0 = MediaFrameCommand(
        frameIndex: 0,
        timestampUs: 0,
        width: 1280,
        height: 720,
        sceneKind: MediaSceneKind.acgGlobe,
        globeLonDeg: cam0.centerLonDeg,
        globeLatDeg: cam0.centerLatDeg,
        globeZoom: cam0.zoom,
        hoveredPlanet: 'Venus',
        hoveredAngle: 'ASC',
        selectedCityIndex: 0,
        highlightedParanIndex: 0,
      );
      final globeAt45 = MediaFrameCommand(
        frameIndex: 45,
        timestampUs: 1500000,
        width: 1280,
        height: 720,
        sceneKind: MediaSceneKind.acgGlobe,
        globeLonDeg: cam1.centerLonDeg,
        globeLatDeg: cam1.centerLatDeg,
        globeZoom: cam1.zoom,
        hoveredPlanet: 'Venus',
        hoveredAngle: 'ASC',
        selectedCityIndex: 0,
        highlightedParanIndex: 0,
      );
      final g0Pass1 = await renderer.renderAndCapture(globeAt0);
      final g45 = await renderer.renderAndCapture(globeAt45);
      final g0Pass2 = await renderer.renderAndCapture(globeAt0);
      expect(listEquals(g0Pass1.rgbaBytes, g45.rgbaBytes), isFalse);
      expect(listEquals(g0Pass1.rgbaBytes, g0Pass2.rgbaBytes), isTrue);

      // Test C (Live overlay edit without restarting renderer)
      final overlayBefore = MediaFrameCommand(
        frameIndex: 10,
        timestampUs: 333333,
        width: 1080,
        height: 1920,
        sceneKind: MediaSceneKind.overlaysDemo,
        planets: staticData.natalPlanets,
        cusps: staticData.natalCusps,
        overlays: const [
          MediaOverlaySpec(
            id: 'title',
            text: 'INITIAL CALLOUT',
            subtitle: 'Live Test',
            xNorm: 0.08,
            yNorm: 0.72,
            widthNorm: 0.80,
          ),
        ],
      );
      final overlayAfter = MediaFrameCommand(
        frameIndex: 10,
        timestampUs: 333333,
        width: 1080,
        height: 1920,
        sceneKind: MediaSceneKind.overlaysDemo,
        planets: staticData.natalPlanets,
        cusps: staticData.natalCusps,
        overlays: const [
          MediaOverlaySpec(
            id: 'title',
            text: 'UPDATED CALLOUT LIVE',
            subtitle: 'Edited Mid-Preview',
            xNorm: 0.08,
            yNorm: 0.72,
            widthNorm: 0.80,
            textColorArgb: 0xFFF3C969,
          ),
        ],
      );
      final ov1 = await renderer.renderAndCapture(overlayBefore);
      final ov2 = await renderer.renderAndCapture(overlayAfter);
      expect(ov1.rgbaBytes.length, 1080 * 1920 * 4);
      expect(listEquals(ov1.rgbaBytes, ov2.rgbaBytes), isFalse);

      // Test E (Combined scene @ 1080x1080 square)
      final combined = await renderer.renderAndCapture(
        MediaFrameCommand(
          frameIndex: 5,
          timestampUs: 166667,
          width: 1080,
          height: 1080,
          sceneKind: MediaSceneKind.combinedScene,
          planets: staticData.natalPlanets,
          cusps: staticData.natalCusps,
          highlightedPlanetIndex: 1,
          globeLonDeg: cam1.centerLonDeg,
          globeLatDeg: cam1.centerLatDeg,
        ),
      );
      expect(combined.rgbaBytes.length, 1080 * 1080 * 4);

      // Test F (Transparency preservation: alpha == 0, 0 < alpha < 255, alpha == 255)
      final alphaFrame = await renderer.renderAndCapture(
        MediaFrameCommand(
          frameIndex: 0,
          timestampUs: 0,
          width: 640,
          height: 360,
          sceneKind: MediaSceneKind.transparencyAlpha,
          transparentBackground: true,
          themePreset: MediaThemePreset.transparentStage,
          planets: staticData.natalPlanets,
          cusps: staticData.natalCusps,
        ),
      );
      final rgba = alphaFrame.rgbaBytes;
      // Exterior corner pixel (0, 0) must be strictly transparent
      expect(rgba[3], 0);
      bool sawTranslucent = false;
      bool sawOpaque = false;
      for (var i = 3; i < rgba.length; i += 4) {
        final a = rgba[i];
        if (a > 0 && a < 255) sawTranslucent = true;
        if (a == 255) sawOpaque = true;
        if (sawTranslucent && sawOpaque) break;
      }
      expect(sawTranslucent, isTrue);
      expect(sawOpaque, isTrue);
    });
  });
}
