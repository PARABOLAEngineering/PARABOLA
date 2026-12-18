import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/services/learning_trail.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/lot_card.dart';

Widget _app(Widget Function(BuildContext) b) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Builder(builder: b)),
    );

void main() {
  setUp(LearningTrail.instance.reset);

  testWidgets('lot card shows the meaning and formula', (t) async {
    final info = ParabolaBridge().getLotInfo('Eros')!;
    await t.pumpWidget(_app((c) => LotCard(info: info, onHowZr: () {})));
    expect(find.text('${info['name']}'), findsOneWidget);
    expect(find.text('${info['meaning']}'), findsOneWidget);
    expect(find.text('How Zodiacal Releasing works'), findsOneWidget);
  });

  Future<void> openZr(WidgetTester t) async {
    await t.pumpWidget(_app((c) => TextButton(
        onPressed: () =>
            showKnowledgebaseArticleSheet(c, slug: kZrArticleSlug),
        child: const Text('go'))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  testWidgets('ZR article offers release from the trail lot', (t) async {
    final info = ParabolaBridge().getLotInfo('Eros')!;
    LearningTrail.instance.start(
        kind: 'lot',
        id: '${info['id']}',
        name: 'Eros',
        zrLotIndex: (info['zrLotIndex'] as num).toInt(),
        chartArgs: {'jdUt': 2451545.0, 'lat': 0.0, 'lon': 0.0});
    await openZr(t);
    expect(find.text('Release from the Lot of Eros'), findsOneWidget);
  });

  testWidgets('ZR article has no release button without a trail', (t) async {
    await openZr(t);
    expect(find.byKey(const Key('kb_release_from_lot')), findsNothing);
  });
}
