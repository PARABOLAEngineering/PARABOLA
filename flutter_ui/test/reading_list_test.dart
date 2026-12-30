import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/kb/reading_list_view.dart';

void main() {
  test('reading list JSON groups entries and keeps null counts null', () {
    final data = ReadingListData.fromJson({
      'groups': [
        {'id': 'channels'},
        {'id': 'academic'},
      ],
      'entries': [
        {
          'id': 'show-a',
          'group': 'channels',
          'name': 'Show A',
          'detail': 'A show',
          'articles': 115,
          'examples': ['Ep. 1'],
          'links': [
            {'label': 'YouTube', 'url': 'https://example.com/a'},
          ],
        },
        {
          'id': 'ref-b',
          'group': 'academic',
          'name': 'Ref B',
          'detail': 'A reference',
          'articles': null,
          'examples': <String>[],
          'links': <Map<String, String>>[],
        },
      ],
    });
    expect(data.groupOrder, ['channels', 'academic']);
    expect(data.byGroup['channels']!.single.articles, 115);
    expect(
      data.byGroup['channels']!.single.links.single.url,
      'https://example.com/a',
    );
    expect(data.byGroup['academic']!.single.articles, isNull);
  });

  testWidgets('reading list view renders the bundled dataset', (t) async {
    AppThemeController.instance.resetForTest();
    addTearDown(AppThemeController.instance.resetForTest);
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: ReadingListView()),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await t.pump(const Duration(milliseconds: 50));
      if (find
          .byKey(const Key('reading_entry_chris-brennan'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    expect(find.byKey(const Key('kb_reading_list_view')), findsOneWidget);
    expect(
      find.byKey(const Key('reading_entry_chris-brennan')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('reading_link_chris-brennan_youtube')),
      findsOneWidget,
    );
    expect(find.textContaining('Cited in 115 articles'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
