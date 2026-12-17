import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/body_tooltip.dart';

const _planets = [
  {'name': 'Sun', 'lon': 0.0},
  {'name': 'Mars', 'lon': 120.0},
  {'name': 'Moon', 'lon': 180.0},
];
const _aspects = [
  {'bodyA': 'Sun', 'bodyB': 'Mars', 'aspectName': 'Trine', 'orbDeg': 0.0},
  {'bodyA': 'Sun', 'bodyB': 'Moon', 'aspectName': 'Opposition', 'orbDeg': 0.0},
];

/// Lines drawn, counted against the same wheel with every aspect line hidden.
int _aspectLines(Set<String> hidden,
    {List<Map<String, dynamic>> aspects = const [], bool cross = false}) {
  int lines(Set<String> h) {
    final canvas = TestRecordingCanvas();
    ChartWheelPainter(
      _planets,
      const [],
      aspects: cross ? const [] : aspects,
      crossAspects: cross ? aspects : const [],
      outerPlanets: cross ? _planets : const [],
      hiddenAspectBodies: h,
      dashAspects: false,
    ).paint(canvas, const Size(400, 400));
    return canvas.invocations
        .where((i) => i.invocation.memberName == #drawLine)
        .length;
  }

  return lines(hidden) - lines({'Sun', 'Mars', 'Moon'});
}

void main() {
  testWidgets('hiding a body drops only its aspect lines', (tester) async {
    expect(_aspectLines({}, aspects: _aspects), 2);
    expect(_aspectLines({'Mars'}, aspects: _aspects), 1);
    expect(_aspectLines({'Sun'}, aspects: _aspects), 0,
        reason: 'hiding every aspect must not fall back to computed ones');
    expect(_aspectLines({'Mars'}, aspects: _aspects, cross: true), 1);
    // No aspects from the core: the painter works them out (trine, opposition, sextile).
    expect(_aspectLines({}), 3);
    expect(_aspectLines({'Mars'}), 1);
  });

  testWidgets('the tooltip switch reports the change', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final changes = <bool>[];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(
        body: BodyTooltipCard(
          onClose: () {},
          data: const BodyTooltipData(name: 'Mars', lon: 12.5),
          onAspectLinesChanged: changes.add,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final toggle = find.text("Show Mars's aspect lines");
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    expect(changes, [false, true]);
  });
}
