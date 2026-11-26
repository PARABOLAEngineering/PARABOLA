import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';

void main() {
  tearDown(() {
    ParabolaPlatformService.instance.resetTestOverrides();
  });

  group('ParabolaPlatformService CLI startup routing', () {
    test('ingestStartupCliArgs parses --open-case / --open-chart and consumes once',
        () async {
      final svc = ParabolaPlatformService.instance;
      svc.ingestStartupCliArgs(['--open-case', 'case_alpha', '--open-chart', 'ch_2']);

      final first = await svc.consumeInitialIncoming();
      expect(first, isNotNull);
      expect(first!.type, 'share_payload');
      expect(first.shareText, 'parabola://v1/case/case_alpha?chart=ch_2');

      final second = await svc.consumeInitialIncoming();
      expect(second, isNull);
    });

    test('ingestStartupCliArgs supports equals syntax and direct deep links',
        () async {
      final svc = ParabolaPlatformService.instance;
      svc.ingestStartupCliArgs(['--open-case=case_eq']);
      final eqPayload = await svc.consumeInitialIncoming();
      expect(eqPayload?.shareText, 'parabola://v1/case/case_eq');

      svc.ingestStartupCliArgs(['parabola://v1/case/case_dl?chart=c9']);
      final dlPayload = await svc.consumeInitialIncoming();
      expect(dlPayload?.shareText, 'parabola://v1/case/case_dl?chart=c9');

      svc.ingestStartupCliArgs(['--open-case', 'should_clear']);
      svc.resetTestOverrides();
      expect(await svc.consumeInitialIncoming(), isNull);
    });
  });

  testWidgets(
      'DashboardScreen consumes queued Recon CLI --open-case and navigates to /case_workspace',
      (tester) async {
    Object? capturedArgs;
    final svc = ParabolaPlatformService.instance;
    svc.ingestStartupCliArgs([
      '--open-case',
      'case_recon_e2e',
      '--open-chart',
      'chart_natal_1',
    ]);

    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/',
        routes: {
          '/': (_) => const DashboardScreen(
                debugEmptyVault: true,
                forceFirstRunPrompt: false,
              ),
          '/case_workspace': (context) {
            capturedArgs = ModalRoute.of(context)?.settings.arguments;
            return const Scaffold(body: Text('RECON_CASE_OPENED'));
          },
        },
      ),
    );

    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('RECON_CASE_OPENED'), findsOneWidget);
    expect(capturedArgs, isA<Map<String, dynamic>>());
    final map = capturedArgs! as Map<String, dynamic>;
    expect(map['caseId'], 'case_recon_e2e');
    expect(map['openChartId'], 'chart_natal_1');
  });
}
