import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/planetarium/actual_sky_band.dart';
import 'package:flutter_ui/planetarium/actual_sky_frame.dart';
import 'package:flutter_ui/screens/chart_view_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

ActualSkyFrame _fixture() {
  final raw = jsonDecode(File('test/fixtures/actual_sky_frame.json').readAsStringSync())
      as Map<String, dynamic>;
  // Generated from the core for 2025-12-05 (Sun in Ophiuchus), band 20°.
  return ActualSkyFrame.fromWire(raw);
}

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 600, height: 300, child: child)),
      ),
    );

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  group('ActualSkyFrame', () {
    test('parses the fixture', () {
      final f = _fixture();
      expect(f.bodies.map((b) => b.name), contains('Mars'));
      final mars = f.bodies.firstWhere((b) => b.name == 'Mars');
      expect(mars.constellation.name, 'Ophiuchus');
      expect(mars.nearBoundary, isFalse);
      expect(mars.spokenSummary, 'Mars in Ophiuchus, 4.4 degrees from the Sagittarius boundary');
      expect(f.bandDeg, 20.0);
      expect(f.boundaries, isNotEmpty);
      expect(f.boundaries.every((b) => b.points.length >= 2), isTrue);
      expect(f.figures.first.segments, isNotEmpty);
      final close = ActualSkyBody.fromWire({
        'name': 'Moon',
        'constellation': {'abbr': 'Sco', 'name': 'Scorpius'},
        'boundaryDistDeg': 0.2,
        'nearestNeighbour': {'abbr': 'Oph', 'name': 'Ophiuchus'},
      });
      expect(close.nearBoundary, isTrue);
    });
  });

  group('ActualSkyBand', () {
    testWidgets('renders and labels every body for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(ActualSkyBand(frame: _fixture())));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Painter nodes have no widget of their own, so search the semantics tree.
      expect(find.semantics.byLabel(RegExp(r'^Actual sky along the ecliptic')), findsOne);
      expect(find.semantics.byLabel('Sun in Ophiuchus, 2.5 degrees from the Scorpius boundary'),
          findsOne);
      // Jupiter is half the sky away from the Sun: still reachable, marked off-screen.
      expect(find.semantics.byLabel(RegExp(r'^Jupiter in Gemini.*off to the (left|right)$')),
          findsOne);
      expect(find.semantics.byLabel('Ophiuchus, constellation, holds Sun and Mars'), findsOne);
      handle.dispose();
    });

    testWidgets('tapping a body shows its tooltip', (tester) async {
      await tester.pumpWidget(_host(ActualSkyBand(frame: _fixture())));
      // Centred on the Sun at lon 252.1, lat 0.
      await tester.tapAt(tester.getCenter(find.byType(ActualSkyBand)));
      await tester.pump();
      expect(find.text('Sun in Ophiuchus'), findsOneWidget);
      expect(find.text('2.5° from the Scorpius boundary'), findsOneWidget);
      expect(find.textContaining('RA 16h 47m'), findsOneWidget);
    });

    testWidgets('Tab steps between bodies; Escape closes the tooltip', (tester) async {
      await tester.pumpWidget(_host(ActualSkyBand(frame: _fixture())));
      await tester.tapAt(tester.getTopLeft(find.byType(ActualSkyBand)) + const Offset(8, 8)); // focus, empty sky
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(find.text('Mars in Ophiuchus'), findsOneWidget);
      expect(find.text('4.4° from the Sagittarius boundary'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Mars in Ophiuchus'), findsNothing);
      // Pan and zoom keys keep working.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('Experiment unlock card', () {
    testWidgets('toggles Actual-Sky mode and announces it', (tester) async {
      await tester.pumpWidget(_host(
          const ExperimentUnlockCard(slug: 'kb://astronomy/where-is-ophiuchus')));
      final ctrl = AppThemeController.instance;
      expect(ctrl.isExperimentUnlocked('actual_sky'), isFalse);
      await tester.tap(find.text('Show me the actual sky'));
      await tester.pump();
      expect(ctrl.isExperimentUnlocked('actual_sky'), isTrue);
      expect(find.text('Hide Actual-Sky mode'), findsOneWidget);
      expect(find.textContaining('Actual-Sky mode is on'), findsOneWidget);
      await tester.tap(find.text('Hide Actual-Sky mode'));
      await tester.pump();
      expect(ctrl.isExperimentUnlocked('actual_sky'), isFalse);
    });

    testWidgets('Human Design article gets its own lens switch; others get nothing',
        (tester) async {
      await tester.pumpWidget(_host(const Column(children: [
        ExperimentUnlockCard(slug: 'kb://traditions/human-design'),
        ExperimentUnlockCard(slug: 'kb://planets/mars'),
      ])));
      expect(find.byType(FilledButton), findsOneWidget);
      await tester.tap(find.text('Turn on the Human Design lens'));
      await tester.pump();
      expect(AppThemeController.instance.isExperimentUnlocked('human_design'), isTrue);
      expect(find.text('Turn off the Human Design lens'), findsOneWidget);
    });
  });

  testWidgets('the Sky chart style is hidden until Actual-Sky mode is unlocked',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      onGenerateRoute: buildParabolaRoute,
      home: const ChartViewScreen(initialArgs: {
        'label': 'Sky Test',
        'type': 'natal',
        'hasLocation': true,
        'hasHouses': true,
        'hsys': 'P',
        'chartData': {'jdUt': 2451545.0, 'lat': 51.5, 'lon': -0.12, 'hsys': 'P'},
      }),
    ));
    for (var i = 0; i < 40; i++) {
      if (find.byKey(const Key('chart_style_switcher')).evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('chart_style_switcher')), findsOneWidget);
    expect(find.byKey(const Key('chart_style_actual_sky')), findsNothing);

    // The core refuses the frame while the mode is locked.
    ParabolaBridge().setExperimentUnlocked('actual_sky', true);
    addTearDown(() => ParabolaBridge().setExperimentUnlocked('actual_sky', false));
    AppThemeController.instance.setExperimentUnlocked('actual_sky', true, persistToRust: false);
    await tester.pump();
    final sky = find.byKey(const Key('chart_style_actual_sky'));
    expect(sky, findsOneWidget);
    await tester.ensureVisible(sky);
    await tester.tap(sky);
    await tester.pump();
    expect(find.byKey(const Key('chart_actual_sky_view')), findsOneWidget);
    expect(find.byType(ActualSkyBand), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
