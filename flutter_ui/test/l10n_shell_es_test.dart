import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/services/workspace_tab_manager.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/ios_chrome.dart';
import 'package:flutter_ui/widgets/workspace_browser_shell.dart';

Widget _es(Widget home) => MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  setUp(() => AppThemeController.instance.setActiveLanguage('es', persistToRust: false));
  tearDown(() => AppThemeController.instance.setActiveLanguage('en', persistToRust: false));

  testWidgets('New Tab screen renders in Spanish', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_es(const WorkspaceNewTabScreen()));
    await tester.pump();
    expect(find.text('ESPACIO DE TRABAJO PARABOLA • NUEVA PESTAÑA'), findsOneWidget);
    expect(find.text('Carta del cielo en vivo'), findsOneWidget);
    expect(find.text('Levantar carta nueva'), findsOneWidget);
    expect(find.text('Calendario celeste'), findsOneWidget);
  });

  testWidgets('Destructive confirm dialog defaults are Spanish', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_es(Builder(
      builder: (context) => TextButton(
        onPressed: () => confirmDestructiveAction(context, title: 'T', message: 'M'),
        child: const Text('go'),
      ),
    )));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Mover a la papelera'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.bySemanticsLabel('Mover a la papelera'), findsWidgets);
    handle.dispose();
  });

  test('Built-in tab titles map to Spanish, custom titles pass through', () {
    final l = lookupAppLocalizations(const Locale('es'));
    expect(WorkspaceTabManager.displayTitle(l, 'New Tab'), 'Nueva pestaña');
    expect(WorkspaceTabManager.displayTitle(l, 'Cases'), l.navCases);
    expect(WorkspaceTabManager.displayTitle(l, 'Jane Doe'), 'Jane Doe');
  });
}
