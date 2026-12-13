import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/content_studio_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';

Widget _es(Widget child) => MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );

void main() {
  setUp(() {
    AppThemeController.instance.resetForTest();
    AppThemeController.instance.setActiveLanguage('es', persistToRust: false);
  });
  tearDown(() {
    AppThemeController.instance.setActiveLanguage('en', persistToRust: false);
    AppThemeController.instance.resetForTest();
  });

  testWidgets('experiment card and factoid chrome come out in Spanish', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_es(Scaffold(
      body: Column(children: [
        const ExperimentUnlockCard(slug: 'kb://traditions/tarot'),
        KnowledgeFactoidCard(
          factoid: const {'id': 'f1', 'tradition': 'personal', 'text': 'x'},
          onDelete: () {},
        ),
      ]),
    )));
    expect(find.text('EXPERIMENTAL'), findsOneWidget);
    expect(find.text('Activar la lente del tarot'), findsOneWidget);
    expect(find.text('Turn on the Tarot lens'), findsNothing);
    expect(find.byTooltip('Quitar apunte aportado'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Activar la lente del tarot')), findsOneWidget);
    await tester.tap(find.text('Activar la lente del tarot'));
    await tester.pump();
    expect(find.text('Desactivar la lente del tarot'), findsOneWidget);
    expect(find.text('La lente del tarot está activada.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Create & Share screen is localized', (tester) async {
    await tester.pumpWidget(_es(const ContentStudioScreen()));
    expect(find.text('Crear y compartir'), findsOneWidget);
    expect(find.text('Estudio de pegatinas'), findsOneWidget);
    expect(find.text('CREAR'), findsOneWidget);
    expect(find.text('Create & Share'), findsNothing);
  });
}
