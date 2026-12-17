import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/planetarium/ar/ar_sky_bridge.dart';
import 'package:flutter_ui/planetarium/planetarium_scene.dart';
import 'package:flutter_ui/planetarium/vector_planetarium_renderer.dart';
import 'package:flutter_ui/screens/planetarium_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  group('Planetarium Realistic Horizon Scenery, Translucent Ground & Isolated AR Sky', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
      ArSkyBridge.debugForceSimulatedCamera = true;
    });

    tearDown(() {
      ArSkyBridge.debugForceSimulatedCamera = false;
      ParabolaFeatureGates.resetForTest();
      AppThemeController.instance.resetForTest();
    });

    test('the opening view is mostly sky, with the horizon still in it', () {
      // Window, and the part of it left for the sky.
      for (final (window, view) in const [
        (Size(1600, 1000), Size(1600, 737)),
        (Size(1280, 800), Size(1280, 537)),
        (Size(360, 800), Size(360, 515)),
      ]) {
        final horizon = CelestialDomeProjection(
          size: view,
          azimuthDeg: 180,
          altitudeDeg: PlanetariumCameraState.framingAltitudeDeg(window),
          fovScale: 1,
        ).projectAzAlt(180, 0)!.offset.dy;
        expect(horizon / view.height, inInclusiveRange(0.8, 0.95), reason: '$window');
      }
    });

    testWidgets(
      'Dark-sky horizon scenery occludes below-horizon Sun until Translucent Ground is toggled on',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final scene = PlanetariumScene.demoFallback(hasObserver: true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: PlanetariumScreen(initialScene: scene),
          ),
        );
        await tester.pumpAndSettle();

        // Face south, then drag the view down so both the Moon (+34°) and the
        // below-horizon Sun (-24°) sit inside the viewport.
        await tester.tap(find.text('S'));
        await tester.pumpAndSettle();
        await tester.timedDragFrom(
            const Offset(400, 350), const Offset(0, -125), const Duration(seconds: 1));
        await tester.pumpAndSettle();

        final customPaintFinder = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.size == Size.infinite,
        );
        expect(customPaintFinder, findsOneWidget);
        final paintBox = tester.renderObject<RenderBox>(customPaintFinder);

        final camera =
            (tester.widget<CustomPaint>(customPaintFinder).painter! as dynamic).camera
                as PlanetariumCameraState;
        final proj = CelestialDomeProjection(
          size: paintBox.size,
          azimuthDeg: camera.azimuthDeg,
          altitudeDeg: camera.altitudeDeg,
          fovScale: camera.fovScale,
        );

        final sun = scene.bodies.firstWhere((b) => b.name == 'Sun');
        final sunLocal = proj.projectAzAlt(sun.azimuthDeg, sun.altitudeDeg)!.offset;
        final sunGlobal = paintBox.localToGlobal(sunLocal);

        // With opaque horizon ground (default), tapping below-horizon Sun selects nothing
        await tester.tapAt(sunGlobal);
        await tester.pumpAndSettle();
        expect(find.text('kb://planetarium/bodies/sun'), findsNothing);

        // Above-horizon Moon (+34°) IS selectable
        final moon = scene.bodies.firstWhere((b) => b.name == 'Moon');
        final moonLocal = proj.projectAzAlt(moon.azimuthDeg, moon.altitudeDeg)!.offset;
        await tester.tapAt(paintBox.localToGlobal(moonLocal));
        await tester.pumpAndSettle();
        expect(find.text('kb://planetarium/bodies/moon'), findsOneWidget);

        // Enable Translucent Ground -> Sun beneath the horizon becomes visible & selectable with underfoot context
        final tgChip = find.byKey(const Key('planetarium_translucent_ground_chip'));
        await tester.ensureVisible(tgChip);
        await tester.tap(tgChip);
        await tester.pumpAndSettle();

        await tester.tapAt(sunGlobal);
        await tester.pumpAndSettle();
        expect(find.text('kb://planetarium/bodies/sun'), findsOneWidget);
        expect(find.textContaining('below S horizon • underfoot'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AR CAMERA superimposes Jupiter symbol and Jupiter facts tooltip when pointed at Jupiter, and switches back cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        ParabolaFeatureGates.debugOverrideArSkyCameraEnabled = true;

        final scene = PlanetariumScene.demoFallback(hasObserver: true);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: PlanetariumScreen(initialScene: scene),
          ),
        );
        await tester.pumpAndSettle();

        // Enter isolated AR CAMERA mode
        await tester.tap(find.byKey(const Key('planetarium_ar_mode_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('planetarium_ar_view')), findsOneWidget);

        // Point AR camera attitude directly at Jupiter (Az 138°, Alt 41° in demoFallback)
        ArSkyBridge.instance.debugInjectAttitude(
          azimuthDeg: 138.0,
          altitudeDeg: 41.0,
        );
        await tester.pumpAndSettle();

        // Verify Jupiter lock-on tooltip, planetary symbol ♃, astronomy/astrology facts & screen reader announcement
        expect(find.byKey(const Key('ar_locked_facts_tooltip')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('ar_locked_body_symbol')))
              .data,
          '♃',
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ar_locked_facts_tooltip')),
            matching: find.text('♃'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ar_locked_facts_tooltip')),
            matching: find.text('Jupiter'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Largest Planet in the Solar System'),
          findsOneWidget,
        );
        expect(
          AppThemeController.instance.recentAnnouncements
              .any((m) => m.contains('AR Sky locked on Jupiter')),
          isTrue,
        );

        // Switch back to Night Sky cleanly without errors
        await tester.tap(find.text('NIGHT SKY'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('planetarium_ar_view')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
