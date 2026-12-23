import 'dart:convert';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/services/alert_text.dart';

AstroAlertItem keyed(String titleKey, String bodyKey, Map<String, String> args,
        {String category = 'lunation', int daysUntil = 2}) =>
    AstroAlertItem.fromJson({
      'id': 'x',
      'category': category,
      'title': 'Full Moon in Libra',
      'body': 'English body from the core',
      'signName': 'Libra',
      'daysUntil': daysUntil,
      'titleKey': titleKey,
      'bodyKey': bodyKey,
      'args': args,
    });

void main() {
  final es = lookupAppLocalizations(const Locale('es'));
  final en = lookupAppLocalizations(const Locale('en'));
  const lunation = {'name': 'Ana', 'kind': 'full_moon', 'sign': 'Libra', 'house': '6'};

  test('a keyed alert renders in Spanish', () {
    final a = localizeAlert(es, keyed('alertLunationTitle', 'alertLunationBodyHouse', lunation));
    expect(a.title, 'Luna llena en Libra');
    expect(a.body, startsWith('Luna llena en 2 días en tu sexta casa (Libra): '));
    expect(a.body, contains('beber suficiente agua'));
    expect(a.signName, 'Libra');
  });

  test('English renders the core English sentence', () {
    final (title, body) = alertText(en, keyed('alertLunationTitle', 'alertLunationBodyHouse', lunation));
    expect(title, 'Full Moon in Libra');
    expect(body, startsWith('Full Moon in 2 days in your sixth house (Libra) — '));
  });

  test('an unknown or missing key falls back to the English text', () {
    final (title, body) = alertText(es, keyed('alertFromTheFuture', '', const {}));
    expect(title, 'Full Moon in Libra');
    expect(body, 'English body from the core');
  });

  test('vocabulary arguments are translated too', () {
    final transit = keyed('alertTransitTitle', 'alertClientReturnSoonBody',
        const {'name': 'Ana', 'body': 'Saturn', 'aspect': 'square', 'point': 'Sun', 'kind': 'saturn_return'});
    final (title, body) = alertText(es, transit);
    expect(title, 'Saturno en tránsito en cuadratura con Sol natal');
    expect(body, 'Se acerca: Retorno de Saturno de Ana; ¿contactar?');
  });

  test('stargazing and almanac alerts use their own screens’ words', () {
    final shower = keyed('stargazingEvent', 'alertFromPlace', {
      'event': jsonEncode({'kind': 'meteor_shower', 'code': 'PER', 'count': 100}),
      'place': 'Sevilla',
    }, category: 'stargazing');
    expect(alertText(es, shower), ('Máximo de las Perseidas', 'Desde Sevilla.'));

    final almanac = localizeAlert(
        es,
        keyed('alertAlmanacTitle', 'alertAlmanacBody',
            const {'job': 'plant_root', 'verdict': 'best', 'sign': 'Taurus', 'part': 'neck', 'light': 'dark', 'rule': ''},
            category: 'almanac', daysUntil: 1));
    expect(almanac.title, 'Mañana es uno de los mejores días para sembrar cultivos de raíz');
    expect(almanac.body, startsWith('Luna en Tauro ('));
    expect(almanac.chartLabel, es.almTitle);
  });
}
