import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../theme.dart';

/// Dates and numbers in the app's chosen language (not the phone's): the
/// Investigator Profile language, or the quick-toggle secondary language.
String get appLocaleName => Intl.canonicalizedLocale(AppThemeController.instance.activeLocale.toLanguageTag());

final _loaded = <String>{};

DateFormat appDateFormat(String skeletonOrPattern) {
  final loc = appLocaleName;
  final known = DateFormat.localeExists(loc) ? loc : 'en';
  // The bundled (local) date data loads synchronously; the returned Future is already done.
  if (!_loaded.contains(known)) {
    initializeDateFormatting(known);
    _loaded.add(known);
  }
  return DateFormat(skeletonOrPattern, known);
}

/// e.g. formatDecimal(29.53, 2) → "29.53" in English, "29,53" in Spanish.
String formatDecimal(num value, int digits) {
  final loc = appLocaleName;
  final f = NumberFormat.decimalPatternDigits(locale: NumberFormat.localeExists(loc) ? loc : 'en', decimalDigits: digits);
  return f.format(value);
}
