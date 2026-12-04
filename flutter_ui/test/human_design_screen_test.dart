import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/human_design_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  final chart = jsonDecode(
    File('test/fixtures/human_design_chart.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  testWidgets('Human Design screen renders the fixture accessibly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: HumanDesignScreen(jdUt: 2449884.0, name: 'Test Natal', chart: chart),
    ));
    await tester.pump();

    expect(find.textContaining('Manifesting Generator', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('Emotional', findRichText: true), findsOneWidget);
    expect(
      find.text('Human Design is a modern synthesis, not a traditional astrological technique.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('hd_about_link')), findsOneWidget);
    // Activation lists are real text: Personality Sun in gate 5 line 2.
    expect(find.text('5.2'), findsWidgets);

    expect(
      find.bySemanticsLabel('Sacral centre, defined, gates 5 and 34 active'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Head centre, defined, gates 63 and 64 active'),
        findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Channel 20 to 34, Throat to Sacral')),
        findsOneWidget);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  test('getHumanDesignChart refuses while locked and answers once unlocked', () {
    if (!ParabolaBridge.isAvailable) return;
    final bridge = ParabolaBridge();
    void unlock(bool on) => bridge.dispatchIntent({
          'SetExperimentUnlocked': {'id': 'human_design', 'unlocked': on},
        });
    expect(() => bridge.getHumanDesignChart(2461014.5), throwsA(anything));
    unlock(true);
    addTearDown(() => unlock(false));
    final live = bridge.getHumanDesignChart(2461014.5)!;
    for (final k in ['hdType', 'authority', 'profile', 'definition', 'definedCenters']) {
      expect(live[k], chart[k], reason: k);
    }
  });
}
