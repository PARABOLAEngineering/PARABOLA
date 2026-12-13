import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/case/case_sheets_view.dart';
import 'package:flutter_ui/widgets/case/document_presenter.dart';

Widget _es(Widget home) => MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  setUp(() => AppThemeController.instance.setActiveLanguage('es', persistToRust: false));
  tearDown(() => AppThemeController.instance.setActiveLanguage('en', persistToRust: false));

  testWidgets('sheets list and Connect-a-source dialog render in Spanish', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_es(Scaffold(
      body: CaseSheetsView(
        caseId: 'c',
        sheets: const [
          {'id': 's1', 'title': 'Precios', 'columns': ['Date', 'Close'], 'rows': [['2024-01-01', '1']], 'source': {}},
        ],
        onCaseChanged: (_) {},
      ),
    )));
    await tester.pump();
    expect(find.text('Nueva hoja desde cartas'), findsOneWidget);
    expect(find.text('Importar CSV'), findsOneWidget);
    expect(find.text('1 fila · 2 columnas'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Hoja conectada')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sheet_connect_source')));
    await tester.pumpAndSettle();
    expect(find.text('Conectar una fuente'), findsWidgets);
    expect(find.text('Ejemplos'), findsOneWidget);
    expect(find.text('Detectar formato'), findsOneWidget);
    expect(find.text('Conectar'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('presenter tooltips and labels are Spanish', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_es(const DocumentPresenter(title: 'Doc', slides: ['# Uno', '# Dos'])));
    await tester.pump();
    expect(find.byTooltip('Diapositiva siguiente (flecha derecha)'), findsOneWidget);
    expect(find.byTooltip('Pantalla en negro (F)'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('Pantalla en negro. Pulsa F para volver.')), findsOneWidget);
    handle.dispose();
  });
}
