import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/monetization/ad_banner.dart';
import 'package:flutter_ui/monetization/ad_bridge.dart';
import 'package:flutter_ui/monetization/ad_provider.dart';
import 'package:flutter_ui/monetization/ad_slot.dart';
import 'package:flutter_ui/monetization/edition.dart';
import 'package:flutter_ui/widgets/support_parabola_sheet.dart';

void main() {
  group('FOSS edition is fail-closed', () {
    test('default build identifies as foss', () {
      expect(AppEdition.isFoss, isTrue);
      expect(AppEdition.isStore, isFalse);
      expect(AppEdition.id, 'foss');
      expect(AppEdition.label, contains('FOSS'));
    });

    test('ads are not allowed', () {
      expect(AdEditionPolicy.adsAllowed, isFalse);
    });

    test('load returns none even when a test override is set', () async {
      AdBridge.debugRenderOverride = AdRender.banner;
      AdBridge.clearCache();
      expect(await AdBridge.load(AdSlot.dashboardFooter), AdRender.none);
      AdBridge.debugRenderOverride = null;
      AdBridge.clearCache();
    });

    test('banner builder returns null', () {
      expect(AdBridge.buildBanner(_noContext, AdSlot.chartFooter), isNull);
    });
  });

  group('AdBannerSlot', () {
    testWidgets('renders zero pixels in the FOSS edition', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AdBannerSlot(slot: AdSlot.dashboardFooter),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AdBannerSlot), findsOneWidget);
      expect(
        tester.getSize(find.byType(AdBannerSlot)).height,
        lessThanOrEqualTo(0.01),
      );
    });
  });

  group('Voluntary sponsor message', () {
    test('is unavailable in the FOSS edition', () async {
      AdBridge.resetSponsorMessageState();
      expect(AdBridge.supportsSponsorMessage, isFalse);
      expect(
        await AdBridge.showSponsorMessage(_noContext),
        same(SponsorMessageResult.unavailable),
      );
    });

    testWidgets('Support sheet draws no sponsor button in the FOSS edition', (
      tester,
    ) async {
      AdBridge.resetSponsorMessageState();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showSupportParabolaSheet(ctx),
                child: const Text('Open Support'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Support'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sponsor_message_btn')), findsNothing);
      expect(find.text('Watch a sponsor message'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('store build offers it, explains the trade, and never gates', (
      tester,
    ) async {
      AdBridge.resetSponsorMessageState();
      AdBridge.debugSponsorOverride = SponsorMessageResult.completed;
      addTearDown(AdBridge.resetSponsorMessageState);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showSupportParabolaSheet(ctx),
                child: const Text('Open Support'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Support'));
      await tester.pumpAndSettle();

      final button = find.byKey(const Key('sponsor_message_btn'));
      expect(button, findsOneWidget);
      expect(
        find.textContaining('no paywall, nothing gated'),
        findsOneWidget,
      );

      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Thank you'),
        findsOneWidget,
      );
      // Let the toast timer expire so no pending timer outlives the test.
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      // Still no unlocked content claim anywhere in the sheet.
      expect(find.textContaining('unlocked'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

/// `buildBanner` short-circuits before reading the context, so any constructed
/// object is acceptable for the FOSS path.
final BuildContext _noContext = _FakeContext();

class _FakeContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
