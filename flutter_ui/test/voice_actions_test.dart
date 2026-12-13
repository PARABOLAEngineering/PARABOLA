import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/services/voice_actions.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  testWidgets('voice: add me, add a person, hear compatibility, save a moment',
      (tester) async {
    final spoken = <String>[];
    ParabolaPlatformService.instance.speakOverride = spoken.add;
    addTearDown(() => ParabolaPlatformService.instance.speakOverride = null);
    ParabolaBridge().dispatchIntent({
      'SetUserLocation': {
        'lat': 6.45,
        'lon': 3.39,
        'location_name': 'Lagos',
        'timezone': 'Africa/Lagos',
      }
    });

    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));

    Future<String> say(String link) async {
      final out = await VoiceActions.handle(ctx, link);
      await tester.pumpAndSettle();
      return out;
    }

    // Before the user has added themselves, the answer says how.
    expect(await say('parabola://v1/voice/compat?with=Nobody'),
        contains('Add yourself first'));

    expect(
        await say('parabola://v1/voice/me?details=${Uri.encodeQueryComponent('born 15 May 1990 at 14:30 in London')}'),
        startsWith('Saved you'));

    // A new person spoken with their details, compared in one request.
    final reading = await say(
        'parabola://v1/voice/compat?with=Ana&details=${Uri.encodeQueryComponent('born 3 March 1991 at 7:30 pm in Lagos')}');
    expect(reading, startsWith('You and Ana:'));
    expect(reading, contains('out of 100'));
    expect(find.byKey(const Key('compatibility_sheet')), findsOneWidget);
    expect(find.text('THE ARC OF YOUR LIVES, TOGETHER'), findsOneWidget);
    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();

    // Ana is now known by name.
    expect(await say('parabola://v1/voice/compat?with=ana'), startsWith('You and Ana:'));

    expect(await say('parabola://v1/voice/moment?name=Our%20first%20date'),
        'Saved this moment as Our first date.');
    expect(await say('parabola://v1/voice/moment'), startsWith('Saved this moment as Moment '));

    // Every answer was spoken.
    expect(spoken.length, 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets('voice: pull a public figure, open a chart, save any moment',
      (tester) async {
    final spoken = <String>[];
    ParabolaPlatformService.instance.speakOverride = spoken.add;
    addTearDown(() => ParabolaPlatformService.instance.speakOverride = null);

    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })),
    ));

    final openedCases = <String>[];
    final openedCharts = <String?>[];
    var openedHereAndNow = 0;

    Future<String> say(String link) async {
      final out = await VoiceActions.handle(
        ctx,
        link,
        openHereAndNow: () => openedHereAndNow++,
        openCase: (caseId, chartId) {
          openedCases.add(caseId);
          openedCharts.add(chartId);
        },
      );
      await tester.pumpAndSettle();
      return out;
    }

    // The assistant searched the web and supplies the birth details.
    final figure = await say(
        'parabola://v1/voice/figure?name=Alexander%20Hamilton'
        '&details=${Uri.encodeQueryComponent('born 11 January 1757 in Charlestown, Nevis')}');
    expect(figure, startsWith('Saved Alexander Hamilton'));
    expect(figure, endsWith('Opening the chart.'));
    expect(openedCases, hasLength(1));
    final figureCase = ParabolaBridge().getCase(openedCases.single)!;
    expect(figureCase['category'], 'celebrity');
    expect(figureCase['primaryChartId'], openedCharts.single);
    final figureChart = (figureCase['charts'] as List).cast<Map>().first;
    expect(figureChart['year'], 1757);
    expect(figureChart['locationName'], contains('Charlestown'));

    // Asked again without details, the saved chart opens by name.
    expect(await say('parabola://v1/voice/figure?name=Alexander'),
        'Opening Alexander Hamilton.');
    expect(openedCases, hasLength(2));

    // Here and now, or a chart already in the vault.
    expect(await say('parabola://v1/voice/open?feature=here_and_now'),
        'Here and now.');
    expect(openedHereAndNow, 1);
    expect(await say('parabola://v1/voice/open?name=Alexander'),
        'Opening Alexander Hamilton.');
    expect(await say('parabola://v1/voice/open?name=Nobody%20Here'),
        contains("couldn't find a chart called Nobody Here"));

    // Any moment by date and place, not just right now.
    expect(
        await say(
            'parabola://v1/voice/moment?name=Boston%20Tea%20Party'
            '&at=${Uri.encodeQueryComponent('16 December 1773')}'
            '&place=Boston'),
        'Saved this moment as Boston Tea Party.');
    final moment = ParabolaBridge().getCase(openedCases.last)!;
    expect(moment['category'], 'event');
    final momentChart = (moment['charts'] as List).cast<Map>().first;
    expect(momentChart['year'], 1773);
    expect(momentChart['role'], 'event');
    expect(momentChart['locationName'], contains('Boston'));

    expect(spoken, hasLength(6));
    expect(tester.takeException(), isNull);
  });
}
