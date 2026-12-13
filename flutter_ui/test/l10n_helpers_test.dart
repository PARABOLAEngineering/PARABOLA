import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/l10n/astro_names.dart';
import 'package:flutter_ui/l10n/locale_format.dart';
import 'package:flutter_ui/l10n/parabola_l10n.dart';
import 'package:flutter_ui/theme.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUp(() => AppThemeController.instance.resetForTest());

  test('core names and phrases follow the app language', () {
    final es = lookupAppLocalizations(const Locale('es'));
    final en = lookupAppLocalizations(const Locale('en'));
    expect(localizeAstroName(es, 'Mars'), 'Marte');
    expect(localizeAstroName(es, 'North Node'), 'Nodo Norte');
    expect(localizeAstroName(es, 'Eris'), 'Eris');
    expect(localizeAstroPhrase(es, 'Mars trine Moon in Scorpio'), 'Marte trígono Luna in Escorpio');
    expect(localizeAstroPhrase(en, 'Mars trine Moon'), 'Mars trine Moon');
  });

  test('dates and decimals use the app language, not the phone', () async {
    await initializeDateFormatting('es');
    AppThemeController.instance.setActiveLanguage('es', persistToRust: false);
    expect(formatDecimal(29.53, 2), '29,53');
    expect(appDateFormat('MMMM').format(DateTime(2024, 4, 1)), 'abril');
    AppThemeController.instance.setActiveLanguage('en', persistToRust: false);
    expect(formatDecimal(29.53, 2), '29.53');
  });

  test('sky event sentences read as Spanish', () async {
    final es = await AppLocalizations.delegate.load(const Locale('es'));
    expect(localizeAstroPhrase(es, 'Mercury stations retrograde at 27° Aries'),
        'Mercurio hace estación retrógrada a 27° de Aries');
    expect(localizeAstroPhrase(es, 'Pluto enters Aquarius (retrograde)'), 'Plutón entra en Acuario (retrógrado)');
    expect(localizeAstroPhrase(es, 'Full Moon in Libra'), 'Luna Llena en Libra');
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(localizeAstroPhrase(en, 'Full Moon in Libra'), 'Full Moon in Libra');
  });
}
