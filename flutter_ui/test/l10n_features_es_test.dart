import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/audio_studio_screen.dart';
import 'package:flutter_ui/screens/circles_screen.dart';
import 'package:flutter_ui/screens/resource_library_screen.dart';
import 'package:flutter_ui/services/resource_library.dart';
import 'package:flutter_ui/screens/sky_calendar_screen.dart';
import 'package:flutter_ui/theme.dart';
import 'package:intl/date_symbol_data_local.dart';

class _Source extends CirclesSource {
  @override
  List<Map<String, dynamic>> listPeople() => [
        for (final (id, title, tag) in [('me', 'Yo mismo', 'circle:me'), ('ana', 'Ana', 'circle:inner')])
          {'id': id, 'title': title, 'tags': [tag], 'primaryChart': {'id': '$id-chart', 'jdUt': 2451545.0}},
      ];

  @override
  bool setTags(String caseId, List<String> tags) => true;

  @override
  Map<String, dynamic>? compare(Map<String, dynamic> a, Map<String, dynamic> b) => {
        'crossAspects': [
          {'bodyA': 'Venus', 'bodyB': 'Moon', 'aspectName': 'Trine', 'orbDeg': 1.2, 'certain': true},
        ],
      };

  @override
  Map<String, dynamic>? compareNow(Map<String, dynamic> chart) => null;

  @override
  Map<String, dynamic>? compatibility(String a, String b) => null;
}

Widget _es(Widget home) => MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  setUpAll(() => initializeDateFormatting('es'));
  setUp(() => AppThemeController.instance.setActiveLanguage('es', persistToRust: false));
  tearDown(() => AppThemeController.instance.resetForTest());

  testWidgets('sky calendar: Spanish month, weekdays, tooltips and day labels', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sem = tester.ensureSemantics();
    await tester.pumpWidget(_es(SkyCalendarScreen(initialMonth: DateTime(2024, 4, 1))));
    await tester.pump();
    expect(find.text('abril de 2024'), findsOneWidget);
    expect(find.text('Calendario del cielo'), findsOneWidget);
    expect(find.text('lun'), findsOneWidget);
    expect(find.byTooltip('Mes anterior'), findsOneWidget);
    expect(find.text('Estaciones'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^martes, 2 de abril de 2024: ')), findsOneWidget);
    sem.dispose();
  });

  testWidgets('circles: Spanish rings, tooltips and screen-reader labels', (tester) async {
    final sem = tester.ensureSemantics();
    await tester.pumpWidget(_es(CirclesScreen(source: _Source())));
    expect(find.text('Círculos'), findsOneWidget);
    expect(find.text('Círculo íntimo'), findsOneWidget);
    expect(find.byTooltip('Añadir a una persona'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Ana\nCírculo íntimo · tu Venus en trígono con Luna de Ana')), findsOneWidget);
    expect(circlesSummary({CircleRing.inner: ['Ana']}, lookupAppLocalizations(const Locale('es'))),
        'Círculo íntimo: Ana. Cercanos: nadie todavía. Más amplio: nadie todavía.');
    sem.dispose();
  });

  test('audio studio clip label reads in Spanish', () {
    final c = AudioClipModel.tone(440, label: 'Tono 440 Hz', seconds: 5);
    expect(clipSemanticsLabel(0, 1, c, lookupAppLocalizations(const Locale('es'))),
        startsWith('Clip 1 de 1: Tono 440 Hz, de 0:00 a 0:05, ganancia'));
  });

  testWidgets('resource library: Spanish shelf, tooltips and licences', (tester) async {
    final dir = Directory.systemTemp.createTempSync('library_es');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(_es(ResourceLibraryScreen(store: LibraryStore(dir))));
    expect(find.text('Biblioteca de recursos'), findsOneWidget);
    expect(find.byTooltip('Buscar'), findsOneWidget);
    expect(find.textContaining('Dominio público en EE. UU.'), findsWidgets);
    expect(find.textContaining('Tetrabiblos'), findsWidgets);
  });
}
