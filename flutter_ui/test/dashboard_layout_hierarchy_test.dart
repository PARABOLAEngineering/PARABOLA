import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  tearDown(() {
    AppThemeController.instance.resetForTest();
  });

  for (final size in const [Size(360, 800), Size(1280, 800)]) {
    testWidgets(
      'Current chart hero leads dashboard top above Planetarium (~60% subordinate) and investigator card at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        AppThemeController.instance.updateInvestigatorProfile(
          const InvestigatorProfileConfig(
            displayName: 'Test Investigator',
            focusTradition: 'hellenistic',
            promptCompleted: true,
          ),
          persistToRust: false,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const DashboardScreen(
              debugEmptyVault: true,
              forceFirstRunPrompt: false,
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final heroFinder = find.byKey(const Key('dashboard_current_chart_hero'));
        final planetariumCardFinder =
            find.byKey(const Key('dashboard_planetarium_card'));
        final planetariumBtnFinder =
            find.byKey(const Key('dashboard_planetarium_btn'));
        final liveSkyBtnFinder = find.byKey(const Key('dashboard_live_sky_btn'));
        final investigatorBtnFinder =
            find.byKey(const Key('dashboard_investigator_edit_btn'));

        expect(heroFinder, findsOneWidget);
        expect(planetariumCardFinder, findsOneWidget);
        expect(planetariumBtnFinder, findsOneWidget);
        expect(liveSkyBtnFinder, findsOneWidget);
        expect(investigatorBtnFinder, findsOneWidget);

        final heroRect = tester.getRect(heroFinder);
        final planetariumCardRect = tester.getRect(planetariumCardFinder);
        final investigatorRect = tester.getRect(investigatorBtnFinder);

        // Current Chart Hero must sit at the top, above Planetarium and Investigator Card.
        expect(heroRect.top, lessThan(planetariumCardRect.top));
        expect(planetariumCardRect.bottom, lessThanOrEqualTo(investigatorRect.top));

        // Planetarium is subordinated (~<= 60% vertical prominence vs Current Chart Hero).
        expect(
          planetariumCardRect.height,
          lessThanOrEqualTo(heroRect.height * 0.65),
        );

        expect(tester.takeException(), isNull);
      },
    );
  }
}
