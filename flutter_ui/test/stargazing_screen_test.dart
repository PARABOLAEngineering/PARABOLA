import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/screens/stargazing_screen.dart';
import 'package:flutter_ui/services/user_location_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:intl/date_symbol_data_local.dart';

const _start = 2461397.0; // local noon opening the night

class _FakeSource extends StargazingSource {
  final alerts = <Map<String, dynamic>>[];
  final removed = <String>[];
  int nightCalls = 0;

  @override
  Future<Map<String, dynamic>> night(double jd, double lat, double lon) async {
    nightCalls++;
    return {
      'nightStartJd': _start,
      'sunsetJd': _start + 0.18,
      'sunriseJd': _start + 0.82,
      'moonriseJd': _start + 0.75,
      'moonIllumination': 0.04,
      'moonPhaseIndex': 7,
      'darkWindows': [
        {'startJd': _start + 0.30, 'endJd': _start + 0.70},
      ],
      'darkHours': 9.6,
      'milkyWay': {
        'windows': [
          {'startJd': _start + 0.55, 'endJd': _start + 0.70},
        ],
        'hours': 3.6,
        'bestJd': _start + 0.68,
        'bestAltDeg': 31.4,
        'bestAzDeg': 160.0,
        'highestPossibleAltDeg': 41.0,
        'visibility': 'good',
      },
      'planets': [
        {'name': 'Jupiter', 'magnitude': -2.6, 'optics': 'naked_eye', 'bestJd': _start + 0.4, 'bestAltDeg': 58.0, 'bestAzDeg': 180.0, 'partOfNight': 'all_night'},
        {'name': 'Neptune', 'magnitude': 7.9, 'optics': 'binoculars', 'bestJd': _start + 0.3, 'bestAltDeg': 20.0, 'bestAzDeg': 250.0, 'partOfNight': 'evening'},
        {'name': 'Mercury', 'magnitude': 99.0, 'optics': 'telescope', 'bestJd': null, 'partOfNight': ''},
      ],
      'samples': [
        for (var i = 0; i <= 96; i++)
          {'jdUt': _start + i / 96, 'sunAlt': 40 - 80 * (1 - ((i - 48).abs() / 48)), 'moonAlt': i > 72 ? 10.0 : -10.0, 'coreAlt': 0.0},
      ],
    };
  }

  @override
  Future<List<Map<String, dynamic>>> outlook(double jd0, double jd1, double lat, double lon) async => [
        {'jdUt': _start + 20.3, 'kind': 'planet_parade', 'subType': 'evening', 'count': 5, 'bodies': ['Venus', 'Mars', 'Jupiter', 'Saturn', 'Mercury']},
        {'jdUt': _start + 40.6, 'kind': 'meteor_shower', 'code': 'GEM', 'count': 120, 'subType': 'strong', 'value': 150.0},
        {'jdUt': _start + 60.4, 'kind': 'eclipse', 'subType': 'lunar_total', 'bodies': ['Moon'], 'value': 1.36},
        {'jdUt': _start + 70.3, 'kind': 'milky_way', 'value': 4.5},
      ];

  @override
  Future<Set<String>> alertIds() async => {};

  @override
  Future<void> setAlert(Map<String, dynamic> alert) async => alerts.add(alert);

  @override
  Future<void> removeAlert(String id) async => removed.add(id);

  @override
  void savePlace(DetectedUserLocationConfig p) {}
}

Widget _app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('es');
  });
  tearDown(() {
    UserLocationService.instance.resetForTest();
    AppThemeController.instance.resetForTest();
  });

  void placeLondon() => UserLocationService.instance.setManualLocation(
        const DetectedUserLocationConfig(lat: 51.5, lon: -0.13, locationName: 'London', timezone: 'Europe/London', source: 'manual'),
        notify: false,
      );

  testWidgets('without a place it asks for one instead of faking a sky', (tester) async {
    final src = _FakeSource();
    await tester.pumpWidget(_app(StargazingScreen(source: src, nowJd: _start + 0.4)));
    await tester.pump();
    expect(find.text('Where do you look up from?'), findsOneWidget);
    expect(find.byKey(const Key('stargazing_choose_place')), findsOneWidget);
    expect(src.nightCalls, 0);
  });

  testWidgets('tonight, the year ahead and a one-tap alert, all with spoken labels', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    placeLondon();
    final src = _FakeSource();
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(StargazingScreen(source: src, nowJd: _start + 0.4)));
    await tester.pumpAndSettle();

    expect(find.text('Tonight from London'), findsOneWidget);
    expect(find.text('9 h 36 min of true darkness'), findsOneWidget);
    expect(find.textContaining('Waning crescent Moon, 4% lit'), findsOneWidget);
    expect(find.textContaining('31° high in the south'), findsOneWidget);
    // Seen planets only; Neptune says what it takes.
    expect(find.text('Jupiter'), findsOneWidget);
    expect(find.text('Binoculars'), findsOneWidget);
    expect(find.text('Mercury'), findsNothing);
    // The timeline speaks as one sentence.
    expect(find.bySemanticsLabel(RegExp(r'^Tonight.s sky from noon to noon\. Sunset at .*Truly dark from')), findsOneWidget);

    expect(find.text('5 planets in the evening sky'), findsOneWidget);
    expect(find.text('Geminids peak'), findsOneWidget);
    expect(find.text('Up to 120 meteors an hour. A bright Moon hides the faint ones.'), findsOneWidget);
    expect(find.text('Lunar eclipse visible here'), findsOneWidget);
    expect(find.text('Total, magnitude 1.36 from here'), findsOneWidget);
    expect(find.text('Milky Way core night'), findsOneWidget);

    final alert = find.bySemanticsLabel(RegExp(r'^Alert me: Geminids peak'));
    expect(alert, findsOneWidget);
    await tester.tap(find.byKey(Key('stargazing_alert_stargazing:meteor_shower:GEM:${(_start + 40.6 - 0.13 / 360).floor()}')));
    await tester.pumpAndSettle();
    expect(src.alerts, hasLength(1));
    expect(src.alerts.single['category'], 'stargazing:meteor_shower');
    expect(src.alerts.single['title'], 'Geminids peak');
    expect(src.alerts.single['leadMinutes'], 360);
    expect(find.bySemanticsLabel(RegExp(r'^Alert set: Geminids peak')), findsOneWidget);
    expect(find.text('Alert set'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('speaks Spanish', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    placeLondon();
    await tester.pumpWidget(_app(StargazingScreen(source: _FakeSource(), nowJd: _start + 0.4), locale: const Locale('es')));
    await tester.pumpAndSettle();
    expect(find.text('Esta noche desde London'), findsOneWidget);
    expect(find.text('9 h 36 min de oscuridad total'), findsOneWidget);
    expect(find.text('Máximo de las Gemínidas'), findsOneWidget);
    expect(find.text('5 planetas en el cielo del anochecer'), findsOneWidget);
  });
}
