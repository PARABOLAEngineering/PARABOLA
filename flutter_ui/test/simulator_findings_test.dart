// Faults first seen on the iPhone simulator, 2026-12-18.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/knowledgebase_screen.dart';
import 'package:flutter_ui/screens/notifications_screen.dart';
import 'package:flutter_ui/services/notification_bus_service.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  setUp(AppThemeController.instance.resetForTest);

  testWidgets('opening Alerts does not rebuild the alert badge mid-build', (t) async {
    final open = ValueNotifier(false);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Column(children: [
        ListenableBuilder(listenable: NotificationBusService.instance, builder: (_, __) => const SizedBox()),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: open,
            builder: (_, show, __) => show ? const NotificationsScreen() : const SizedBox(),
          ),
        ),
      ]),
    ));
    open.value = true;
    await t.pump();
    expect(t.takeException(), isNull);
    await t.pump(const Duration(seconds: 1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an empty Knowledgebase search fits above the keyboard', (t) async {
    t.view.physicalSize = const Size(440, 956);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: const KnowledgebaseScreen()));
    await t.pumpAndSettle();
    t.takeException();
    await t.enterText(find.byKey(const Key('kb_search_field')), 'zzzzqqq');
    t.view.viewInsets = const FakeViewPadding(bottom: 420);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('kb_empty_show_all_lenses_btn')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
