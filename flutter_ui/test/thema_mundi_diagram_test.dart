import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/utils/astro_symbols.dart';
import 'package:flutter_ui/widgets/thema_mundi_diagram.dart';

void main() {
  test('planets follow Firmicus and aspects match the sign distances', () {
    expect(
      {for (var s = 3; s <= 9; s++) kThemaMundiRulers[s]: kSignNames[s]},
      {
        'Moon': 'Cancer',
        'Sun': 'Leo',
        'Mercury': 'Virgo',
        'Venus': 'Libra',
        'Mars': 'Scorpio',
        'Jupiter': 'Sagittarius',
        'Saturn': 'Capricorn',
      },
    );
    const signsApart = {'Sextile': 2, 'Square': 3, 'Trine': 4, 'Opposition': 6};
    for (final (a, b, aspect) in kThemaMundiAspects) {
      expect(b - a, signsApart[aspect], reason: aspect);
    }
  });

  testWidgets('the diagram reads out every placement', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ThemaMundiDiagram())),
    ));
    expect(
      find.bySemanticsLabel(RegExp(r'Ascendant: Cancer.*Moon: Cancer.*Saturn: Capricorn.*Opposition')),
      findsOneWidget,
    );
    handle.dispose();
  });
}
