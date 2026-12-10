import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/generated/app_localizations.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/ios_chrome.dart';
import 'package:flutter_ui/widgets/knowledgebase_sheet.dart';
import 'package:flutter_ui/widgets/numerology_card.dart';

Widget _app(Widget body, {Locale? locale}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: body)),
    );

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  testWidgets('the lens stays off until the disclaimer is accepted', (tester) async {
    final ctrl = AppThemeController.instance;
    await tester.pumpWidget(_app(ExperimentUnlockCard(slug: 'kb://traditions/numerology')));

    await tester.tap(find.text('Turn on the Numerology lens'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('numerology_disclaimer_dialog')), findsOneWidget);
    expect(find.textContaining('not a science'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ctrl.isExperimentUnlocked('numerology'), isFalse);

    await tester.tap(find.text('Turn on the Numerology lens'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(ctrl.isExperimentUnlocked('numerology'), isTrue);

    // Turning it off needs no confirmation.
    await tester.tap(find.text('Turn off the Numerology lens'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('numerology_disclaimer_dialog')), findsNothing);
    expect(ctrl.isExperimentUnlocked('numerology'), isFalse);
  });

  testWidgets('Spanish strings for the switch and the note', (tester) async {
    await tester.pumpWidget(_app(ExperimentUnlockCard(slug: 'kb://traditions/numerology'),
        locale: const Locale('es')));
    await tester.tap(find.text('Activar la lente de numerología'));
    await tester.pumpAndSettle();
    expect(find.text('Antes de activar la numerología'), findsOneWidget);
    expect(find.text('Entiendo'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(AppThemeController.instance.isExperimentUnlocked('numerology'), isFalse);
  });

  testWidgets('a partial date shows no numbers', (tester) async {
    await tester.pumpWidget(_app(const NumerologyCard(year: 1990, datePrecision: 'year_only')));
    expect(find.byKey(const Key('numerology_needs_exact_date')), findsOneWidget);
    expect(find.byKey(const Key('numerology_compute')), findsNothing);
    // The reminder is always there, and reopens the full note.
    await tester.tap(find.byKey(const Key('numerology_reminder_open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('numerology_disclaimer_close')), findsOneWidget);
  });

  group('with the core', () {
    late ParabolaBridge bridge;
    setUp(() {
      bridge = ParabolaBridge();
      bridge.setExperimentUnlocked('numerology', true);
    });
    tearDown(() => bridge.setExperimentUnlocked('numerology', false));

    testWidgets('the card shows the life path in both traditions', (tester) async {
      // 9 Nov 2000: Western 11 + 9 + 2 = 22 (master); Hindu 9+1+1+2 = 13 → 4.
      await tester.pumpWidget(_app(const NumerologyCard(year: 2000, month: 11, day: 9)));
      await tester.tap(find.byKey(const Key('numerology_compute')));
      await tester.pump();
      expect(find.text('Life Path'), findsOneWidget);
      expect(find.text('22'), findsOneWidget);
      expect(find.text('Birthday number'), findsOneWidget);

      await tester.tap(find.text('Hindu'));
      await tester.pump();
      expect(find.text('Bhagyank (destiny number)'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Mulank (birth-day number)'), findsOneWidget);
      expect(find.textContaining('Rahu'), findsWidgets);
    });

    testWidgets('sidereal charts start on the Hindu numbers, in Spanish too', (tester) async {
      AppThemeController.instance.setActiveLanguage('es', persistToRust: false);
      addTearDown(() => AppThemeController.instance.setActiveLanguage('en', persistToRust: false));
      await tester.pumpWidget(_app(
        const NumerologyCard(year: 1990, month: 5, day: 15, zodiacMode: 'sidereal'),
        locale: const Locale('es'),
      ));
      await tester.enterText(find.byKey(const Key('numerology_name_field')), 'John');
      await tester.tap(find.text('Calcular'));
      await tester.pump();
      expect(find.text('Bhagyank (número del destino)'), findsOneWidget);
      expect(find.text('Número del nombre'), findsOneWidget);
      expect(find.text('9'), findsOneWidget); // JOHN in Chaldean: 1+7+5+5 = 18 → 9
      expect(find.text('Simbólica, no predictiva. No decidas nada solo a partir de números.'), findsOneWidget);
    });

    test('the lens is adjacent and its articles appear', () {
      final lens = resolveTraditionLensCatalog().firstWhere((l) => l['id'] == 'numerology');
      expect(lens['kind'], 'adjacent');
      expect(bridge.getKnowledgeArticle('kb://numerology/western-33'), isNotNull);
      expect(bridge.getKnowledgeArticle('kb://numerology/hindu-1')!['relatedSlugs'], contains('kb://bodies/sun'));
    });
  }, skip: !ParabolaBridge.isAvailable);
}
