import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/screens/keyboard_shortcuts_screen.dart';
import 'package:flutter_ui/screens/lan_sync_screen.dart';
import 'package:flutter_ui/theme.dart';

Widget _es(Widget home) => MaterialApp(
      theme: AppTheme.themeData,
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  setUp(() => AppThemeController.instance.setActiveLanguage('es', persistToRust: false));
  tearDown(() => AppThemeController.instance.setActiveLanguage('en', persistToRust: false));

  testWidgets('keyboard shortcuts screen speaks Spanish', (tester) async {
    await tester.pumpWidget(_es(const KeyboardShortcutsScreen()));
    expect(find.text('Atajos de teclado'), findsOneWidget);
    expect(find.byTooltip('Exportar atajos'), findsOneWidget);
    expect(find.byTooltip('Importar atajos'), findsOneWidget);
    expect(find.textContaining('las teclas simples se pausan'), findsOneWidget);
    expect(find.text('Keyboard Shortcuts'), findsNothing);
  });

  testWidgets('LAN sync screen speaks Spanish, tooltips included', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1200, 2600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_es(const LanSyncScreen()));
    await tester.pump();
    expect(find.text('Sincronización LAN y emparejamiento ilimitado'), findsOneWidget);
    expect(find.byTooltip('Actualizar estado LAN'), findsOneWidget);
    expect(find.text('Emparejamiento intencional de confianza cero'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Emparejamiento intencional')), findsWidgets);
    semantics.dispose();
  });
}
