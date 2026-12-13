import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/monetization/ad_banner.dart';
import 'package:flutter_ui/monetization/ad_bridge.dart';
import 'package:flutter_ui/monetization/ad_slot.dart';
import 'package:flutter_ui/monetization/edition.dart';
import 'package:flutter_ui/monetization/sponsor_opt_in.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/support_parabola_sheet.dart';

// Store-only cases run with: flutter test --dart-define=PARABOLA_EDITION=store test/sponsor_placements_switch_test.dart
void main() {
  void resetPrefs() {
    final c = AppThemeController.instance;
    c.updateWorkspacePreferences(
        c.workspacePreferences.copyWith(sponsorOptIn: false, sponsorPromptAnswered: false));
  }

  tearDown(() {
    resetPrefs();
    AdEditionPolicy.debugInIndia = null;
    AdBridge.debugRenderOverride = null;
    AdBridge.clearCache();
  });

  test('ads are opt-in: off by default, and the old always-on key is ignored', () {
    expect(const WorkspacePreferencesConfig().sponsorOptIn, isFalse);
    expect(WorkspacePreferencesConfig.fromWire(const {'sponsorPlacements': true}).sponsorOptIn, isFalse);
    final on = WorkspacePreferencesConfig.fromWire(const {'sponsorOptIn': true, 'sponsorPromptAnswered': true});
    expect(on.sponsorOptIn, isTrue);
    expect(on.toWire()['sponsorOptIn'], isTrue);
    expect(AdEditionPolicy.userAllowsSponsorPlacements, isFalse);
    expect(AdEditionPolicy.adsAllowed, isFalse);
    AdEditionPolicy.setUserAllowsSponsorPlacements(false);
    expect(AdEditionPolicy.shouldAskSponsorOptIn, isFalse, reason: 'answering counts, either way');
  });

  testWidgets('before opting in, a placement never asks the provider', (tester) async {
    AdEditionPolicy.debugInIndia = false;
    AdBridge.debugRenderOverride = AdRender.house(title: 'Support PARABOLA', body: 'b');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdBannerSlot(slot: AdSlot.dashboardFooter))));
    await tester.pumpAndSettle();
    expect(find.text('Support PARABOLA'), findsNothing);
    expect(await AdBridge.load(AdSlot.dashboardFooter), AdRender.none);
  });

  testWidgets('first-run question: "No thanks" keeps ads off; "Turn on ads" opts in', (tester) async {
    AdEditionPolicy.debugInIndia = false;
    for (final (key, expected) in [('sponsor_opt_in_decline', false), ('sponsor_opt_in_accept', true)]) {
      resetPrefs();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(onPressed: () => maybeAskSponsorOptIn(ctx), child: const Text('Go')),
          ),
        ),
      ));
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Show sponsor placements?'), findsOneWidget);
      expect(find.textContaining('no ad code runs'), findsOneWidget);
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(AdEditionPolicy.userAllowsSponsorPlacements, expected);
      expect(AdEditionPolicy.shouldAskSponsorOptIn, isFalse);
      // Asked once only.
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Show sponsor placements?'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    }
  }, skip: !AppEdition.isStore);

  testWidgets('turning placements off from a banner hides it and the provider is never asked again',
      (tester) async {
    AdEditionPolicy.debugInIndia = false;
    AdEditionPolicy.setUserAllowsSponsorPlacements(true);
    AdBridge.debugRenderOverride = AdRender.house(title: 'Support PARABOLA', body: 'b', actionLabel: '', actionUrl: '');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdBannerSlot(slot: AdSlot.dashboardFooter))));
    await tester.pumpAndSettle();
    expect(find.text('Support PARABOLA'), findsOneWidget);
    expect(find.byTooltip('Hide this placement'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ad_hide_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Hide for now'), findsOneWidget);
    await tester.tap(find.text('Turn off sponsor placements'));
    await tester.pumpAndSettle();
    expect(find.text('Support PARABOLA'), findsNothing);
    expect(AdEditionPolicy.adsAllowed, isFalse);
    expect(await AdBridge.load(AdSlot.dashboardFooter), AdRender.none);
    await tester.pump(const Duration(seconds: 12)); // let the toast expire
  }, skip: !AppEdition.isStore);

  testWidgets('Support sheet switch turns placements back on', (tester) async {
    AdEditionPolicy.debugInIndia = false;
    AdEditionPolicy.setUserAllowsSponsorPlacements(false);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(onPressed: () => showSupportParabolaSheet(ctx), child: const Text('Open')),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final sw = find.byKey(const Key('sponsor_placements_switch'));
    await tester.ensureVisible(sw);
    expect(tester.widget<SwitchListTile>(sw).value, isFalse);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(AdEditionPolicy.userAllowsSponsorPlacements, isTrue);
  }, skip: !AppEdition.isStore);

  testWidgets('FOSS builds draw no switch at all', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(onPressed: () => showSupportParabolaSheet(ctx), child: const Text('Open')),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sponsor_placements_switch')), findsNothing);
  }, skip: AppEdition.isStore);
}
