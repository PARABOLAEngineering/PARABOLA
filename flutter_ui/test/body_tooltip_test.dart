import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/body_tooltip.dart';

void main() {
  testWidgets('body tooltip explains the placement and opens a learning trail',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(
        body: BodyTooltipCard(
          onClose: () => closed = true,
          data: const BodyTooltipData(
            name: 'Mars',
            lon: 12.5, // Aries: Mars's own sign
            speedLon: -0.2,
            house: 7,
            dignity: 'Domicile', // as the core sends it
            aspects: [
              // The core's AnalyzedAspect shape.
              {'bodyA': 'Sun', 'bodyB': 'Mars', 'aspectName': 'Trine', 'orbDeg': -2.1},
              {'bodyA': 'Venus', 'bodyB': 'Jupiter', 'aspectName': 'Square', 'orbDeg': 1.0},
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Mars'), findsWidgets);
    expect(find.textContaining('℞ retrograde'), findsOneWidget);
    expect(find.textContaining('7th house'), findsWidgets);
    expect(find.textContaining('at home here'), findsOneWidget);
    expect(find.byKey(const Key('body_tooltip_tag_aspect_Sun')), findsOneWidget);
    expect(find.textContaining('Sun 2.1°'), findsOneWidget,
        reason: 'the real orb, not a deceptive 0.0°');
    expect(find.byKey(const Key('body_tooltip_tag_aspect_Jupiter')), findsNothing,
        reason: 'only aspects that involve Mars');

    // Into the sign, then onward through one of its tags, then back out.
    final aries = find.byKey(const Key('body_tooltip_tag_kb://signs/aries'));
    await tester.ensureVisible(aries);
    await tester.tap(aries);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('body_tooltip_crumb_1')), findsOneWidget);
    expect(find.textContaining('Aries'), findsWidgets);

    final nextTag = find.byWidgetPredicate((w) =>
        w is ActionChip && '${w.key}'.contains('body_tooltip_tag_'));
    expect(nextTag, findsWidgets, reason: 'articles offer tags to go deeper');
    await tester.ensureVisible(nextTag.first);
    await tester.tap(nextTag.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('body_tooltip_crumb_2')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('body_tooltip_crumb_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('body_tooltip_crumb_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('body_tooltip_crumb_1')), findsNothing);
    expect(find.textContaining('at home here'), findsOneWidget);

    await tester.tap(find.byKey(const Key('body_tooltip_close')));
    expect(closed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tooltip names the Jaimini karaka and links its article', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(
        body: BodyTooltipCard(
          onClose: () {},
          data: const BodyTooltipData(name: 'Venus', lon: 100, karaka: 'DK'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Venus is the Darakaraka (DK)'), findsOneWidget);
    expect(find.byKey(const Key('body_tooltip_tag_kb://traditions/karaka-darakaraka')), findsOneWidget);
  });
}
