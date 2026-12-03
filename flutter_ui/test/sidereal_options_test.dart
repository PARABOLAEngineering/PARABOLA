import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/sidereal_observatory_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/advanced_sidereal_options_dropdown.dart';

import 'support/core_catalogs.dart';

void main() {
  testWidgets(
      'Advanced Sidereal Options starts collapsed, expands, emits presets, and enforces model compatibility',
      (tester) async {
    tester.view.physicalSize = const Size(420, 880);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Map<String, dynamic>? latestConfig;
    int latestAyaId = 1;
    bool observatoryTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: AdvancedSiderealOptionsDropdown(
              ayanamshaId: latestAyaId,
              siderealCatalog: kTestSiderealCatalog,
              onAyanamshaIdChanged: (id) => latestAyaId = id,
              onChanged: (cfg) => latestConfig = cfg,
              onOpenObservatory: () => observatoryTapped = true,
            ),
          ),
        ),
      ),
    );

    // Collapsed by default: title visible, preset chips & observatory button hidden
    expect(find.byKey(const Key('advanced_sidereal_options_dropdown')),
        findsOneWidget);
    expect(find.text('Advanced Sidereal Options'), findsOneWidget);
    expect(find.byKey(const Key('open_sidereal_observatory_btn')),
        findsNothing);

    // Expand dropdown
    await tester.tap(find.byKey(const Key('advanced_sidereal_options_toggle')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('open_sidereal_observatory_btn')),
        findsOneWidget);
    expect(find.byKey(const Key('sidereal_preset_solar_system_invariable')),
        findsOneWidget);

    // Select Solar-System Invariable Plane preset
    await tester
        .tap(find.byKey(const Key('sidereal_preset_solar_system_invariable')));
    await tester.pumpAndSettle();
    expect(latestConfig, isNotNull);
    expect(latestConfig!['frame']['kind'], 'solarSystemInvariable');
    expect(latestConfig!['projection'], 'solarSystemPlaneProjection');

    // Select Modern IAU 2006 / 2000A preset
    await tester.tap(find.byKey(const Key('sidereal_preset_modern_iau2006a')));
    await tester.pumpAndSettle();
    expect(latestConfig!['precession']['kind'], 'iau2006');
    expect(latestConfig!['nutation'], 'iau2000A');
    expect(latestConfig!['frame']['kind'], 'eclipticOfDate');

    // Switch Precession -> Legacy IAU 1976: incompatible IAU 2000A must auto-adjust!
    await tester.tap(find.byKey(const Key('sidereal_precession_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Legacy IAU 1976 (Lieske)').last);
    await tester.pumpAndSettle();

    expect(latestConfig!['precession']['kind'], 'legacyIau1976');
    expect(latestConfig!['nutation'], isNot('iau2000A'));
    expect(latestConfig!['nutation'], 'iau1980');
    expect(find.textContaining('Adjusted Nutation'), findsOneWidget);

    // Open Observatory callback fires
    await tester.ensureVisible(
        find.byKey(const Key('open_sidereal_observatory_btn')));
    await tester.tap(find.byKey(const Key('open_sidereal_observatory_btn')));
    await tester.pumpAndSettle();
    expect(observatoryTapped, isTrue);
  });

  for (final size in [const Size(360, 800), const Size(1280, 800)]) {
    testWidgets(
        'SiderealObservatoryScreen renders all tabs cleanly at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const SiderealObservatoryScreen(offlinePreviewOnly: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SIDEREAL OBSERVATORY'), findsOneWidget);
      expect(find.text('COMPARED CONFIGURATIONS'), findsOneWidget);
      if (find.text('Sun').evaluate().isEmpty) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(find.text('Sun'), findsOneWidget);

      // Drift Curves tab
      await tester.tap(find.text('Drift'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('ayanamsha_drift_painter')), findsOneWidget);

      // Diagnostics tab
      await tester.tap(find.text('Diagnostics'));
      await tester.pumpAndSettle();
      expect(find.text('REPRODUCIBILITY FINGERPRINT'), findsOneWidget);

      // Benchmarks tab
      await tester.tap(find.text('Benchmarks'));
      await tester.pumpAndSettle();
      expect(find.text('RUN 7-WORKLOAD SIDEREAL BENCHMARK'), findsOneWidget);
    });
  }

  test(
      'Live FFI bridge validates SiderealConfig, computes Nakshatras + fingerprint, and rejects incompatible models',
      () {
    if (!ParabolaBridge.isAvailable) return;

    final bridge = ParabolaBridge();
    final validCfg = {
      'precession': {'kind': 'iau2006'},
      'nutation': 'iau2000A',
      'frameBias': 'iau2006',
      'ayanamsha': {'kind': 'lahiri'},
      'frame': {'kind': 'solarSystemInvariable'},
      'projection': 'solarSystemPlaneProjection',
      'timeScale': 'ut',
      'backend': 'auto',
      'allowExtrapolatedEpochs': false,
      'presetName': 'Solar-System Invariable Plane',
    };

    final analysis = bridge.getChartAnalysis(
      jdUt: 2451545.0,
      lat: 40.7128,
      lon: -74.0060,
      siderealConfig: validCfg,
    );
    expect(analysis, isNotNull);
    final fp = analysis!['reproducibilityFingerprint'] as String?;
    expect(fp, isNotNull);
    expect(fp!, startsWith('L1SID-v1-'));
    expect(analysis['siderealDiagnostics'], isNotNull);
    final planets = analysis['planets'] as List;
    expect(planets, isNotEmpty);
    final firstPlanet = planets.first as Map;
    expect(firstPlanet['nakshatra'], isA<String>());
    expect((firstPlanet['nakshatra'] as String), isNotEmpty);

    final invalidCfg = {
      'precession': {'kind': 'legacyIau1976'},
      'nutation': 'iau2000A',
      'frameBias': 'none',
      'ayanamsha': {'kind': 'lahiri'},
      'frame': {'kind': 'eclipticOfDate'},
      'projection': 'traditionalAyanamshaSubtraction',
      'timeScale': 'ut',
      'backend': 'auto',
      'allowExtrapolatedEpochs': false,
    };

    expect(
      () => bridge.getChartAnalysis(
        jdUt: 2451545.0,
        lat: 40.7128,
        lon: -74.0060,
        siderealConfig: invalidCfg,
      ),
      throwsA(isA<StateError>()),
    );
  });
}
