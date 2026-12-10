import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/tabbed_chart_workspace_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/utils/astro_symbols.dart';
import 'package:flutter_ui/widgets/chart_context_selector_bar.dart';

Widget _es(Widget home) => MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  setUp(() => AppThemeController.instance.setActiveLanguage('es', persistToRust: false));
  tearDown(() => AppThemeController.instance.setActiveLanguage('en', persistToRust: false));

  testWidgets('empty chart workspace speaks Spanish, tooltips included', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_es(const TabbedChartWorkspaceScreen()));
    await tester.pump();
    expect(find.text('No hay pestañas de cartas abiertas.'), findsOneWidget);
    expect(find.text('Abrir pestaña de carta'), findsOneWidget);
    expect(find.text('Espacio de borrador sin guardar'), findsOneWidget);
    // What a screen reader hears for the app-bar "add tab" button.
    final add = find.byTooltip('Abrir pestaña de carta nueva');
    expect(add, findsOneWidget);
    expect(tester.getSemantics(add).tooltip, 'Abrir pestaña de carta nueva');
    semantics.dispose();
  });

  testWidgets('context selector bar badge and chips are Spanish', (tester) async {
    await tester.pumpWidget(_es(Scaffold(
      body: ChartContextSelectorBar(
        current: ResolvedChartContext(label: 'Ana', jdUt: 2451545.0, lat: 40.4, lon: -3.7),
        onContextChanged: (_) {},
      ),
    )));
    expect(find.text('CIELO AHORA'), findsOneWidget);
    expect(find.text('Cielo ahora'), findsOneWidget);
  });

  test('sign positions read in the app language', () {
    expect(formatSignDms(15.5, includeSeconds: false), "15°30' Aries");
    expect(formatSignDms(75.5, includeSeconds: false), "15°30' Géminis");
    AppThemeController.instance.setActiveLanguage('en', persistToRust: false);
    expect(formatSignDms(75.5, includeSeconds: false), "15°30' Gemini");
  });
}
