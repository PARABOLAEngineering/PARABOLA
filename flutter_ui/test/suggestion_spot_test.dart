import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/services/suggestion_service.dart';
import 'package:flutter_ui/widgets/suggestion_spot.dart';

void main() {
  final svc = SuggestionService.instance;
  final log = <String>[];

  setUp(() {
    svc.reset();
    log.clear();
    svc.record = (n, k) => log.add('$k:$n');
    svc.suggest = (f) => switch (f) {
      'body:venus' => {
        'node': 'lot:eros',
        'title': 'Eros',
        'wildcard': true,
        'topic': 'Love',
      },
      'body:mars' => {'node': 'house:1', 'title': 'First house'},
      _ => null,
    };
  });

  Widget app() => const MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SuggestionSpot()),
  );

  testWidgets('shows the sentence, tap records follow', (tester) async {
    await tester.pumpWidget(app());
    expect(find.text('Love: Eros?'), findsNothing);
    svc.focus('body:venus');
    await tester.pumpAndSettle();
    expect(find.text('Love: Eros?'), findsOneWidget);
    await tester.tap(find.text('Love: Eros?'));
    expect(log, contains('follow:lot:eros'));
  });

  testWidgets('replaced unfollowed suggestion records ignore', (tester) async {
    await tester.pumpWidget(app());
    svc.focus('body:venus');
    svc.focus('body:mars');
    await tester.pumpAndSettle();
    expect(find.text('What about First house?'), findsOneWidget);
    expect(log, contains('ignore:lot:eros'));
  });

  testWidgets('the search-field button follows the current suggestion', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SuggestionHintButton()),
    ));
    svc.focus('body:venus');
    await tester.pump();
    svc.focus('body:mars');
    await tester.pump();
    expect(find.byTooltip('What about First house?'), findsOneWidget);
  });
}
