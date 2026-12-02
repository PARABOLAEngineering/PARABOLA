import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../ffi_bridge.dart';
import '../theme.dart';
import 'astro_symbols.dart' show jdToUtcDateTime;

/// Everyday dates and times for display: local time, in the clock style the
/// person uses (their phone's 12/24-hour setting unless they chose one),
/// instead of UTC, 24-hour ISO stamps or Julian Days.

/// True for a 24-hour clock. Follows the in-app "Clock" choice, then the
/// phone (MediaQuery when a [context] is given, else the platform setting).
bool use24HourClock([BuildContext? context]) {
  switch (AppThemeController.instance.accessibility.clockFormat) {
    case 'h12':
      return false;
    case 'h24':
      return true;
  }
  final fromContext =
      context == null ? null : MediaQuery.maybeAlwaysUse24HourFormatOf(context);
  return fromContext ??
      ui.PlatformDispatcher.instance.alwaysUse24HourFormat;
}

String _locale([BuildContext? context]) {
  final l = context == null ? null : Localizations.maybeLocaleOf(context);
  return (l ?? ui.PlatformDispatcher.instance.locale).toLanguageTag();
}

DateFormat _safe(DateFormat Function(String) make, String locale) {
  try {
    return make(locale);
  } catch (_) {
    return make('en'); // locale data not loaded: fall back, never throw
  }
}

/// "6:12 PM" or "18:12" (with seconds when asked).
String formatClockTime(DateTime t,
    {BuildContext? context, bool? h24, bool seconds = false}) {
  final use24 = h24 ?? use24HourClock(context);
  final pattern = use24
      ? (seconds ? 'HH:mm:ss' : 'HH:mm')
      : (seconds ? 'h:mm:ss a' : 'h:mm a');
  return _safe((l) => DateFormat(pattern, l), _locale(context)).format(t);
}

/// "Tue, Jul 14, 1998" in the reader's locale.
String formatCivilDate(DateTime t, {BuildContext? context, bool weekday = true}) =>
    _safe((l) => weekday ? DateFormat.yMMMEd(l) : DateFormat.yMMMd(l),
            _locale(context))
        .format(t);

/// "Tue, Jul 14, 1998 · 6:12 PM".
String formatCivilDateTime(DateTime t,
        {BuildContext? context, bool? h24, bool seconds = false, bool weekday = true}) =>
    '${formatCivilDate(t, context: context, weekday: weekday)} · '
    '${formatClockTime(t, context: context, h24: h24, seconds: seconds)}';

/// A Julian Day shown as the device's local date and time, with the zone
/// abbreviation: "Tue, Jul 14, 1998 · 6:12 PM EDT".
String formatJdLocal(double jd,
    {BuildContext? context, bool? h24, bool seconds = false, bool weekday = true}) {
  final local = jdToUtcDateTime(jd).toLocal();
  return '${formatCivilDateTime(local, context: context, h24: h24, seconds: seconds, weekday: weekday)}'
      ' ${local.timeZoneName}';
}


/// A Julian Day as the wall-clock time *at a place*: the chart's own zone
/// (or the nearest city's), with its abbreviation, e.g.
/// "Sat, Jan 1, 2000 · 12:00 PM WET". Falls back to the device's zone
/// when there's no place or the core isn't available.
String formatJdAtPlace(double jd,
    {double? lat,
    double? lon,
    String? timezone,
    BuildContext? context,
    bool? h24,
    bool seconds = false,
    bool weekday = true}) {
  Map<String, dynamic>? info;
  if ((timezone != null || (lat != null && lon != null)) &&
      ParabolaBridge.isAvailable) {
    try {
      info = ParabolaBridge()
          .localTimeAt(jd, timezone: timezone, lat: lat, lon: lon);
    } catch (_) {}
  }
  if (info == null) {
    return formatJdLocal(jd,
        context: context, h24: h24, seconds: seconds, weekday: weekday);
  }
  int f(String k) => (info![k] as num?)?.toInt() ?? 0;
  // UTC DateTime only as a field holder, so the device's own DST can't shift it.
  final wall = DateTime.utc(f('year'), f('month'), f('day'), f('hour'),
      f('minute'), f('second'));
  return '${formatCivilDateTime(wall, context: context, h24: h24, seconds: seconds, weekday: weekday)}'
      ' ${info['abbreviation'] ?? ''}'.trimRight();
}
