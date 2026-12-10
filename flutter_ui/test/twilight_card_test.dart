import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/widgets/chart/twilight_card.dart';

void main() {
  // London, 21 June 2024: sunset about 20:21 UT.
  const jun21 = 2460482.5;
  testWidgets('a chart cast just after sunset gets a twilight card', (tester) async {
    final r = TwilightCard.reportFor(jun21 + 20.6 / 24, 51.5074, -0.1278)!;
    expect(TwilightCard.summary(r), allOf(contains('after sunset'), contains('Twilight chart')));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TwilightCard(report: r)))));
    expect(find.text('As a night chart'), findsOneWidget);
    expect(find.textContaining('Sunset 20:'), findsOneWidget);
  }, skip: !ParabolaBridge.isAvailable);

  test('a midday chart gets none', () {
    expect(TwilightCard.reportFor(jun21 + 0.5, 51.5074, -0.1278), isNull);
  }, skip: !ParabolaBridge.isAvailable);
}
