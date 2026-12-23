import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/observatory/cyclic_index_view.dart';

const _j2000 = 2451545.0;
double _jdOfYear(double y) => _j2000 + (y - 2000) * 365.25;

const _names = ['Jupiter', 'Saturn', 'Uranus', 'Neptune', 'Pluto'];

double _wave(double jd) => 690 - 390 * math.cos(((2000 + (jd - _j2000) / 365.25) - 1983) / 40 * 2 * math.pi);

Map<String, dynamic> _at(double jd) => {
      'jdUt': jd,
      'value': _wave(jd),
      'span': 101.0,
      'longitudes': [290.0, 295.0, 35.0, 318.0, 292.0],
      'pairs': [
        for (var i = 0; i < 5; i++)
          for (var j = i + 1; j < 5; j++)
            {'a': _names[i], 'b': _names[j], 'angle': 10.0 * (i + j), 'waxing': (i + j).isEven},
      ],
    };

/// A fake 1800-2100 series: a 40-year wave from 300° to 1080°, with lows in
/// 1983 and 2023 and a high in 2003.
Map<String, dynamic> _report(double jd, {double? startJd, double? endJd, double? stepDays}) {
  final rep = <String, dynamic>{'at': _at(jd)};
  if (startJd != null) {
    final n = ((endJd! - startJd) / stepDays!).floor() + 1;
    rep['series'] = {
      'startJd': startJd,
      'stepDays': stepDays,
      'values': [for (var k = 0; k < n; k++) _wave(startJd + k * stepDays)],
      'extrema': [
        {'jdUt': _jdOfYear(1983.5), 'value': 300.0, 'isMax': false},
        {'jdUt': _jdOfYear(2003.5), 'value': 1080.0, 'isMax': true},
        {'jdUt': _jdOfYear(2023.5), 'value': 300.0, 'isMax': false},
        {'jdUt': _jdOfYear(2043.5), 'value': 1080.0, 'isMax': true},
      ],
    };
  }
  return rep;
}

void main() {
  testWidgets('cyclic index view shows value, trend, extrema, pairs and speaks a summary', (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final pointCalls = <double>[];

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: CyclicIndexView(
            jdUt: _jdOfYear(2012.5),
            fetch: (jd, {startJd, endJd, stepDays}) async {
              if (startJd == null) pointCalls.add(jd);
              return _report(jd, startJd: startJd, endJd: endJd, stepDays: stepDays);
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 2012.5 sits between the 2003 high and the 2023 low.
    expect(find.text('Falling, from the 2003 high toward the 2023 low'), findsOneWidget);
    expect(find.byKey(const Key('cyclic_next_low')), findsOneWidget);
    expect(find.textContaining('Next low:'), findsOneWidget);
    expect(find.textContaining('Next high:'), findsOneWidget);
    expect(find.text('Jupiter – Saturn'), findsOneWidget);
    expect(find.text('Neptune – Pluto'), findsOneWidget);
    expect(find.text('All five lie within 101° of the zodiac'), findsOneWidget);

    final chart = find.bySemanticsLabel(RegExp(r'^Cyclic index chart, \d{4} to \d{4}\. On .* the index is \d+ degrees\. '
        r'Falling, from the 2003 high toward the 2023 low\. Next low: .*\. Next high: '));
    expect(chart, findsOneWidget);
    expect(find.bySemanticsLabel('Jupiter and Saturn, 10 degrees apart, waning'), findsOneWidget);

    // Jumping to the next low moves the cursor there and loads its pairs.
    await tester.tap(find.byKey(const Key('cyclic_next_low')));
    await tester.pumpAndSettle();
    expect(pointCalls.single, closeTo(_jdOfYear(2023.5), 1e-6));
    expect(tester.widget<Text>(find.byKey(const Key('cyclic_index_value'))).data, matches(RegExp(r'^30\d°$')));
    expect(find.text('Rising, from the 2023 low toward the 2043 high'), findsOneWidget);

    // Zoom out to the whole range.
    await tester.tap(find.byKey(const Key('cyclic_zoom_300')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'^Cyclic index chart, 1800 to 2100')), findsOneWidget);

    // Tapping the chart scrubs and settles.
    await tester.tap(find.byKey(const Key('cyclic_index_chart')));
    await tester.pumpAndSettle();
    expect(pointCalls.length, 2);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('a failed load says what is missing and offers a retry', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(
        body: CyclicIndexView(
          jdUt: _j2000,
          fetch: (jd, {startJd, endJd, stepDays}) async => throw StateError('no ephemeris'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('needs the planetary ephemeris'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  test('the core answers GetCyclicIndex with a series and turning points', () async {
    if (!ParabolaBridge.isAvailable) return;
    final rep = await ParabolaBridge().getCyclicIndex(
      jdUt: _j2000,
      startJd: 2378496.5 + 1800 * 365.25 / 12, // a table node, Jan 1950
      endJd: 2378496.5 + 3000 * 365.25 / 12,
      stepDays: 365.25 / 12,
    );
    final at = rep['at'] as Map;
    expect((at['pairs'] as List).length, 10);
    final series = rep['series'] as Map;
    expect((series['values'] as List).length, 1201);
    final lows = (series['extrema'] as List).where((e) => e['isMax'] == false).toList();
    expect(lows, isNotEmpty);
  });
}
