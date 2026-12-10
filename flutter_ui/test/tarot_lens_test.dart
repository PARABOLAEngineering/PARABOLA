import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/ios_chrome.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  testWidgets('the tarot article carries its own lens switch', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ExperimentUnlockCard(slug: 'kb://traditions/tarot')),
    ));
    await tester.tap(find.text('Turn on the Tarot lens'));
    await tester.pump();
    expect(AppThemeController.instance.isExperimentUnlocked('tarot'), isTrue);
    expect(find.text('Turn off the Tarot lens'), findsOneWidget);
    await tester.tap(find.text('Turn off the Tarot lens'));
    await tester.pump();
    expect(AppThemeController.instance.isExperimentUnlocked('tarot'), isFalse);
  });

  test('turning tarot on adds an adjacent lens and decan cards', () {
    final bridge = ParabolaBridge();
    bridge.setExperimentUnlocked('tarot', false);
    expect(resolveTraditionLensCatalog().any((l) => l['id'] == 'tarot'), isFalse);
    bridge.setExperimentUnlocked('tarot', true);
    addTearDown(() => bridge.setExperimentUnlocked('tarot', false));
    final tarot = resolveTraditionLensCatalog().firstWhere((l) => l['id'] == 'tarot');
    expect(tarot['kind'], 'adjacent');
    final decan = bridge.getKnowledgeArticle('kb://decans/aries-1')!;
    final facts = (decan['factoids'] as List).cast<Map>();
    expect(facts.any((f) => f['tradition'] == 'tarot' && f['term'] == 'Two of Wands'), isTrue);
    expect(bridge.getKnowledgeArticle('kb://tarot/minor-arcana-decans'), isNotNull);
  }, skip: !ParabolaBridge.isAvailable);
}
