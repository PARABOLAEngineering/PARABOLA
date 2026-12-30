import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/almanac_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/screens/lunations_view_screen.dart';
import 'package:flutter_ui/services/incoming_link_router.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  testWidgets('assistant links open screens and search, one after another', (t) async {
    AppThemeController.instance.resetForTest();
    IncomingLinkRouter.instance.resetForTest();
    addTearDown(IncomingLinkRouter.instance.resetForTest);
    t.view.physicalSize = const Size(800, 1200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final platform = ParabolaPlatformService.instance;
    final spoken = <String>[];
    platform.speakOverride = spoken.add;
    addTearDown(platform.resetTestOverrides);

    await t.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      onGenerateRoute: buildParabolaRoute,
      home: const DashboardScreen(debugEmptyVault: true),
    ));

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(String link) async {
      platform.deliverIncomingLink(link);
      await settle();
    }

    await settle();
    await open('parabola://v1/open?feature=almanac');
    expect(find.byType(AlmanacScreen), findsOneWidget);

    // Regression: this was dropped while the almanac was still open.
    await open('parabola://v1/open?feature=moon');
    expect(find.byType(LunationsViewScreen), findsOneWidget);
    expect(spoken.single, matches(RegExp(r'^The Moon is in [A-Z][a-z]+, .+\.$')));

    await open('parabola://v1/search?q=Moon');
    final field = t.widget<TextField>(find.byKey(const Key('universal_search_field')));
    expect(field.controller!.text, 'Moon');
    expect(find.byWidgetPredicate((w) => w.key.toString().contains('search_hit_')), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('assistant links arriving while no dashboard is mounted are queued and replayed', (t) async {
    AppThemeController.instance.resetForTest();
    IncomingLinkRouter.instance.resetForTest();
    addTearDown(IncomingLinkRouter.instance.resetForTest);
    t.view.physicalSize = const Size(800, 1200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final platform = ParabolaPlatformService.instance;

    MaterialApp shell(Widget home) => MaterialApp(
          theme: AppTheme.themeData,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          onGenerateRoute: buildParabolaRoute,
          home: home,
        );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    // App startup (main() calls start) while no dashboard exists yet.
    IncomingLinkRouter.instance.start();
    await t.pumpWidget(shell(const SizedBox.shrink()));
    platform.deliverIncomingLink('parabola://v1/open?feature=almanac');
    platform.deliverIncomingLink('parabola://v1/search?q=Moon');
    await t.pump();
    expect(IncomingLinkRouter.instance.pendingCount, 2);

    // Once the dashboard mounts (unlock / back home), both arrive in order.
    await t.pumpWidget(shell(const DashboardScreen(debugEmptyVault: true)));
    await settle();
    expect(IncomingLinkRouter.instance.pendingCount, 0);
    expect(find.byType(AlmanacScreen), findsOneWidget);
    final field = t.widget<TextField>(find.byKey(const Key('universal_search_field')));
    expect(field.controller!.text, 'Moon');

    // Unmount the dashboard again while a link arrives: still not dropped.
    await t.pumpWidget(shell(const SizedBox.shrink()));
    platform.deliverIncomingLink('parabola://v1/open?feature=almanac');
    await t.pump();
    expect(IncomingLinkRouter.instance.pendingCount, 1);
    await t.pumpWidget(shell(const DashboardScreen(debugEmptyVault: true)));
    await settle();
    expect(IncomingLinkRouter.instance.pendingCount, 0);
    expect(t.takeException(), isNull);
  });

  test('every Android shortcut has its own intent, or the menu drops it', () {
    final xml = File('android/app/src/main/res/xml/shortcuts.xml').readAsStringSync();
    final shortcuts = RegExp(r'<shortcut .*?</shortcut>', dotAll: true).allMatches(xml).map((m) => m[0]!);
    expect(shortcuts, hasLength(6));
    for (final s in shortcuts) {
      final id = RegExp('shortcutId="([^"]+)"').firstMatch(s)![1];
      expect(s, contains('android:data="parabola://v1/open?feature=$id"'));
    }
  });
}
