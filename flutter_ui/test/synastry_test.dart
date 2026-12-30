import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/synastry_screen.dart';
import 'package:flutter_ui/theme.dart';

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

void main() {
  testWidgets('asks for both charts when none is picked', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.themeData, home: const SynastryScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('synastry_screen')), findsOneWidget);
    expect(find.byKey(const Key('synastry_picker_a')), findsOneWidget);
    expect(find.byKey(const Key('synastry_picker_b')), findsOneWidget);
    expect(find.textContaining(_en.synNeedBoth), findsWidgets);
  });

  testWidgets('reads a real pair end to end through the suite',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bridge = ParabolaBridge();
    if (!ParabolaBridge.isAvailable) return; // no core in this environment

    final caseA = bridge.createCase(
      title: '__syn_test_ana__',
      category: 'relationship',
      summary: 'Synastry suite test',
      tags: const ['test'],
      initialChart: {
        'label': 'Ana',
        'role': 'natal',
        'year': 1990,
        'month': 3,
        'day': 3,
        'timeType': 'EXACT',
        'timeStr': '19:30',
        'locationName': 'Lagos',
        'timezone': 'Africa/Lagos',
        'lat': 6.5244,
        'lon': 3.3792,
        'hsys': 'P',
      },
    );
    final caseB = bridge.createCase(
      title: '__syn_test_ben__',
      category: 'relationship',
      summary: 'Synastry suite test',
      tags: const ['test'],
      initialChart: {
        'label': 'Ben',
        'role': 'natal',
        'year': 1991,
        'month': 6,
        'day': 15,
        'timeType': 'EXACT',
        'timeStr': '08:15',
        'locationName': 'Berlin',
        'timezone': 'Europe/Berlin',
        'lat': 52.52,
        'lon': 13.405,
        'hsys': 'P',
      },
    );
    expect(caseA, isNotNull);
    expect(caseB, isNotNull);
    final idA = caseA!['id'] as String;
    final idB = caseB!['id'] as String;
    final chartA =
        ((caseA['charts'] as List).first as Map)['id'] as String;
    final chartB =
        ((caseB['charts'] as List).first as Map)['id'] as String;

    try {
      final args = {
        'chartA': {
          'caseId': idA,
          'chartId': chartA,
          'label': 'Ana',
          'jdUt': 2447954.5,
          'lat': 6.5244,
          'lon': 3.3792,
          'hsys': 'P',
        },
        'chartB': {
          'caseId': idB,
          'chartId': chartB,
          'label': 'Ben',
          'jdUt': 2448423.0,
          'lat': 52.52,
          'lon': 13.405,
          'hsys': 'P',
        },
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData,
          home: const SizedBox.shrink(),
          onGenerateRoute: (settings) {
            if (settings.name == '/synastry') {
              return MaterialPageRoute(
                builder: (_) => const SynastryScreen(),
                settings: RouteSettings(name: '/synastry', arguments: args),
              );
            }
            return null;
          },
        ),
      );
      tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/synastry');
      await tester.pumpAndSettle(const Duration(seconds: 5));

      // The suite loaded: score card with a real verdict.
      expect(find.byKey(const Key('synastry_score_card')), findsOneWidget);
      expect(find.textContaining('Ana'), findsWidgets);
      expect(find.textContaining('Ben'), findsWidgets);

      // Overlay tab draws the biwheel and lists contacts.
      await tester.tap(find.byKey(const Key('synastry_tab_overlay')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('synastry_overlay_wheel')), findsOneWidget);

      // Composite tab draws the midpoint wheel.
      await tester.tap(find.byKey(const Key('synastry_tab_composite')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('synastry_composite_wheel')), findsOneWidget);

      // Davison tab invites the toggle until it is enabled.
      await tester.tap(find.byKey(const Key('synastry_tab_davison')));
      await tester.pumpAndSettle();
      expect(find.textContaining(_en.synDavisonEnable), findsOneWidget);
      await tester.tap(find.byKey(const Key('synastry_davison_toggle')));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(find.byKey(const Key('synastry_davison_wheel')), findsOneWidget);

      // Learn tab links the suite's articles.
      await tester.tap(find.byKey(const Key('synastry_tab_learn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('synastry_learn_kb://synastry/overview')),
        findsOneWidget,
      );
    } finally {
      if (bridge.listCases().any((c) => c['id'] == idA)) bridge.deleteCase(idA);
      if (bridge.listCases().any((c) => c['id'] == idB)) bridge.deleteCase(idB);
    }
  });
}