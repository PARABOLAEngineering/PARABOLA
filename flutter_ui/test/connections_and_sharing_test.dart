import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/connections_sheet.dart';

void main() {
  tearDown(() => AppThemeController.instance.resetForTest());

  test('connection visibility defaults on and survives a wire round trip', () {
    const prefs = WorkspacePreferencesConfig();
    expect(prefs.showShareIcon, isTrue);
    expect(prefs.showCastIcon, isTrue);
    expect(prefs.showLanSyncIcon, isTrue);
    expect(prefs.autoReconnectPairedDevices, isTrue);

    expect(WorkspacePreferencesConfig.fromWire(const {}).showShareIcon, isTrue);
    final off = WorkspacePreferencesConfig.fromWire(const {
      'showShareIcon': false,
      'showCastIcon': false,
      'showLanSyncIcon': false,
      'autoReconnectPairedDevices': false,
    });
    expect(off.showShareIcon, isFalse);
    expect(off.showCastIcon, isFalse);
    expect(off.showLanSyncIcon, isFalse);
    expect(off.autoReconnectPairedDevices, isFalse);

    final back = WorkspacePreferencesConfig.fromWire(off.toWire());
    expect(back.showShareIcon, isFalse);
    expect(back.showCastIcon, isFalse);
  });

  testWidgets('Connections sheet honours the three feature toggles', (
    tester,
  ) async {
    AppThemeController.instance.updateWorkspacePreferences(
      const WorkspacePreferencesConfig(
        showShareIcon: false,
        showCastIcon: true,
        showLanSyncIcon: false,
      ),
      persistToRust: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open_connections'),
                onPressed: () => showConnectionsSheet(
                  context,
                  onShare: () {},
                  onOpenSettings: () {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_connections')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('connections_share_row')), findsNothing);
    expect(find.byKey(const Key('connections_cast_row')), findsOneWidget);
    expect(find.byKey(const Key('connections_lan_row')), findsNothing);
    expect(
      find.byKey(const Key('connections_auto_reconnect_row')),
      findsOneWidget,
    );

    // Turning a hidden action back on makes it appear without reopening.
    AppThemeController.instance.updateWorkspacePreferences(
      AppThemeController.instance.workspacePreferences.copyWith(
        showShareIcon: true,
      ),
      persistToRust: false,
    );
    await tester.pump();
    expect(find.byKey(const Key('connections_share_row')), findsOneWidget);
  });
}
