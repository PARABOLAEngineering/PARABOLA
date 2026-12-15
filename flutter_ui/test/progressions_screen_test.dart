import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart' show buildParabolaRoute;
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/print/print_jobs.dart';
import 'package:flutter_ui/screens/progressions_screen.dart';
import 'package:flutter_ui/services/feature_route_dispatcher.dart';

const _jd = 2447337.35556; // 24 June 1988, Boston
const _args = {'jdUt': _jd, 'lat': 42.36, 'lon': -71.06, 'hsys': 'P', 'label': 'Ana'};

Map<String, dynamic> chart(Map<String, (double, double)> bodies, {double asc = 100, double mc = 10}) => {
      'asc': asc,
      'mc': mc,
      'planets': [
        for (final e in bodies.entries) {'name': e.key, 'lon': e.value.$1, 'speedLon': e.value.$2},
      ],
    };

Widget app({Object? args, Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: (s) => s.name == '/' && args != null
          ? MaterialPageRoute<void>(settings: RouteSettings(name: '/progressions', arguments: args), builder: (_) => const ProgressionsScreen())
          : buildParabolaRoute(s),
    );

Future<void> settle(WidgetTester t, Finder until) async {
  await t.runAsync(() async {
    for (var i = 0; i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await t.pump();
      if (until.evaluate().isNotEmpty) return;
    }
  });
}

void main() {
  group('contacts to the natal chart', () {
    test('orb, direction and timing, across 0° Aries', () {
      final hits = progressedContacts(
        chart({'Sun': (300, 1), 'Moon': (0.2, 13)}),
        chart({'Sun': (359.7, 1), 'Moon': (60, 13)}),
        technique: ProgressionTechnique.secondary,
        hasHouses: false,
      );
      final sun = hits.singleWhere((h) => h['bodyA'] == 'Sun' && h['aspectName'] == 'Conjunction');
      expect(sun['bodyB'], 'Moon');
      expect(sun['orbDeg'], closeTo(0.5, 1e-9));
      expect(sun['isApplying'], isTrue);
      expect(sun['yearsToExact'], closeTo(0.5, 1e-9));
    });

    test('a retrograde body approaches from the other side', () {
      final hits = progressedContacts(
        chart({'Mercury': (110, 1), 'Venus': (10, 1)}),
        chart({'Mercury': (100.4, -0.8)}),
        technique: ProgressionTechnique.secondary,
        hasHouses: false,
      );
      expect(hits.single, containsPair('aspectName', 'Square'));
      expect(hits.single['isApplying'], isTrue);
      expect(hits.single['yearsToExact'], closeTo(0.5, 1e-9));
    });

    test('solar arc moves everything forward, retrogrades included', () {
      final hits = progressedContacts(
        chart({'Mars': (20, -0.3), 'Venus': (50.5, 1)}),
        chart({'Mars': (50, -0.3), 'Venus': (80.5, 1)}),
        technique: ProgressionTechnique.solarArc,
        hasHouses: false,
      );
      final mars = hits.firstWhere((h) => h['bodyA'] == 'Mars' && h['bodyB'] == 'Venus');
      expect(mars['isApplying'], isTrue);
      expect(mars['yearsToExact'], closeTo(0.5, 1e-9));
    });

    test('a point that has hardly moved is not a contact', () {
      expect(
        progressedContacts(
          chart({'Pluto': (220, 0.01), 'Neptune': (280, 0.01)}),
          chart({'Pluto': (220.4, 0.01), 'Neptune': (280.3, 0.01)}),
          technique: ProgressionTechnique.secondary,
          hasHouses: false,
        ),
        isEmpty,
      );
    });
  });

  test('only bodies that really move backward are marked retrograde', () {
    JsonMap c(double lon) => {'planets': [{'name': 'Saturn', 'lon': lon, 'isRetrograde': true}]};
    final progressed = progressedRows(c(268), c(266), hasHouses: false).single;
    expect([progressed.natalRx, progressed.movedRx], [true, true]);
    final directed = progressedRows(c(268), c(304), hasHouses: false, directed: true).single;
    expect([directed.natalRx, directed.movedRx], [true, false]);
  });

  group('screen', () {
    final skip = !ParabolaBridge.isAvailable;

    testWidgets('switches technique, steps the date and prints', (t) async {
      t.view
        ..physicalSize = const Size(1200, 1800)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(args: {..._args, 'targetJdUt': _jd + 38.5 * kTropicalYear}));
      await settle(t, find.byKey(const Key('progressions_positions')));
      expect(find.byKey(const Key('progressions_wheel')), findsOneWidget);
      // Secondary-progressed Sun, 38.5 days on: 10° Leo.
      expect(find.textContaining('Age 38.5'), findsOneWidget);
      expect(find.text("10°15' Leo"), findsOneWidget);

      await t.ensureVisible(find.byKey(const Key('progressions_solarArc')));
      await t.tap(find.byKey(const Key('progressions_solarArc')));
      await settle(t, find.text("07°33' Sagittarius")); // natal Moon 0°49' Scorpio + 36°44'
      expect(find.text("07°33' Sagittarius"), findsOneWidget);

      await t.tap(find.byKey(const Key('progressions_year_on')));
      await t.pump();
      expect(find.textContaining('Age 39.5'), findsOneWidget);
      await settle(t, find.text("08°30' Sagittarius"));

      await t.tap(find.byKey(const Key('progressions_print_btn')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('print_preview_screen')), findsOneWidget);
    }, skip: skip);

    testWidgets('fits a small phone in Spanish at large text', (t) async {
      t.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(() {
        t.view.reset();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await t.pumpWidget(app(args: _args, locale: const Locale('es')));
      await settle(t, find.byKey(const Key('progressions_wheel')));
      expect(t.takeException(), isNull);
      expect(find.text('Arco solar'), findsOneWidget);
    }, skip: skip);

    testWidgets('searching for progressions opens this screen on the same chart', (t) async {
      await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        onGenerateRoute: buildParabolaRoute,
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => FeatureRouteDispatcher.dispatch(c, 'observatory:progressions_solar_arc', jdUt: _jd, lat: 42.36, lon: -71.06, chartName: 'Ana'),
            child: const Text('go'),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('progressions_screen')), findsOneWidget);
      expect(find.textContaining('Ana'), findsWidgets);
      await settle(t, find.byKey(const Key('progressions_positions')));
    }, skip: skip);
  });
}
