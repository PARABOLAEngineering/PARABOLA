import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/link_settings_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  testWidgets('Link: make a token, see it once, revoke it; every control labelled', (tester) async {
    if (!ParabolaBridge.isAvailable) return;
    tester.view.physicalSize = const Size(1200, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: const LinkSettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Off. PARABOLA never connects out'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.byKey(const Key('link_new_token')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('link_token_name')), 'Bitcoin script');
    await tester.tap(find.byKey(const Key('link_scope_series')));
    await tester.tap(find.byKey(const Key('link_token_create')));
    await tester.pumpAndSettle();
    final secret = tester.widget<SelectableText>(find.byKey(const Key('link_token_secret'))).data!;
    expect(secret, startsWith('plk_'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Bitcoin script'), findsOneWidget);
    expect(find.textContaining('read, series'), findsOneWidget);
    expect(find.text(secret), findsNothing, reason: 'shown once only');

    await tester.tap(find.byTooltip('Revoke Bitcoin script'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Bitcoin script'), findsOneWidget, reason: 'revoking asks first');
    await tester.tap(find.byTooltip('Revoke Bitcoin script'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    expect(find.text('Bitcoin script'), findsNothing);
  });
}
