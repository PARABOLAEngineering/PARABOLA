import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../ffi_bridge.dart';
import '../theme.dart';
import 'astro_symbols.dart' show jdToUtcDateTime;
import '../timeline/timeline_models.dart' show deepTimeJdToDisplayUtc;

/// The astronomical UTC stamp, for deep time.
String deepTimeUtcLabel(double jd) => deepTimeJdToDisplayUtc(jd);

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

/// The calendar day (UT) of a Julian Day, for timelines measured in days or
/// years: "Jul 14, 1998", or the astronomical stamp before 1 CE.
String formatJdDay(double jd, {BuildContext? context}) {
  final t = jdToUtcDateTime(jd);
  return t.year < 1 ? deepTimeUtcLabel(jd) : formatCivilDate(t, context: context, weekday: false);
}

/// "July 1998".
String formatMonthYear(DateTime t, {BuildContext? context}) =>
    _safe((l) => DateFormat.yMMMM(l), _locale(context)).format(t);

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


/// A wall-clock reading at a place, held in a UTC [DateTime] so the device's
/// own DST can never shift the fields.
typedef _PlaceWall = ({DateTime wall, String zone});

/// Resolves the local wall clock at a place. The nearest-city lookup is the
/// slow part, so each place's zone is cached: scrubbing then only pays for the
/// fast conversion.
_PlaceWall? _wallAtPlace(double jd, {double? lat, double? lon, String? timezone}) {
  if (!ParabolaBridge.isAvailable) return null;
  final placeKey = lat != null && lon != null
      ? '${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)}'
      : null;
  if (placeKey == null && timezone == null) return null;
  final zone = timezone ?? (placeKey == null ? null : _placeZones[placeKey]);
  Map<String, dynamic>? info;
  try {
    info = ParabolaBridge().localTimeAt(jd,
        timezone: zone,
        lat: zone == null ? lat : null,
        lon: zone == null ? lon : null);
    if (placeKey != null && zone == null && info?['timezone'] is String) {
      if (_placeZones.length > 256) _placeZones.clear();
      _placeZones[placeKey] = info!['timezone'] as String;
    }
  } catch (_) {
    return null;
  }
  if (info == null) return null;
  int f(String k) => (info![k] as num?)?.toInt() ?? 0;
  final wall = DateTime.utc(f('year'), f('month'), f('day'), f('hour'),
      f('minute'), f('second'));
  return (wall: wall, zone: '${info['abbreviation'] ?? ''}'.trim());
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
  final at = _wallAtPlace(jd, lat: lat, lon: lon, timezone: timezone);
  if (at == null) {
    return formatJdLocal(jd,
        context: context, h24: h24, seconds: seconds, weekday: weekday);
  }
  return '${formatCivilDateTime(at.wall, context: context, h24: h24, seconds: seconds, weekday: weekday)}'
      ' ${at.zone}'.trimRight();
}

/// A moment split into the three things people read separately: the year,
/// the weekday + month + day, and the clock time with its zone.
///
/// Keeping them apart lets a screen put the year big on a deep-time timeline
/// while the month/day and clock stay secondary — instead of one long ISO
/// string nobody parses while scrubbing.
class CivilMomentParts {
  final String yearLabel;
  final String dateLabel;
  final String timeLabel;
  final String full;

  const CivilMomentParts({
    required this.yearLabel,
    required this.dateLabel,
    required this.timeLabel,
    required this.full,
  });
}

/// Year, date and clock for a Julian Day, in the same style as
/// [formatChartMoment]. Deep time (before 1 CE) keeps an astronomical UTC
/// reading because time zones mean nothing there.
///
/// Scrubbing rebuilds this several times per frame (bar readout, preview pill
/// and the chart header), and resolving a place's clock is a core round-trip,
/// so identical moments are memoised for the duration of the scrub.
CivilMomentParts chartMomentParts(double jd,
    {double? lat,
    double? lon,
    bool hasLocation = true,
    String? timezone,
    BuildContext? context,
    bool weekday = true}) {
  final h24 = use24HourClock(context);
  final key = '${(jd * 86400000).round()}|'
      '${lat?.toStringAsFixed(3)}|${lon?.toStringAsFixed(3)}|'
      '${hasLocation ? 1 : 0}|${timezone ?? ''}|'
      '${_locale(context)}|${h24 ? 1 : 0}|${weekday ? 1 : 0}|'
      '${ParabolaBridge.isAvailable ? 1 : 0}';
  final cached = _momentPartsCache[key];
  if (cached != null) return cached;
  final parts = _chartMomentParts(
    jd,
    lat: lat,
    lon: lon,
    hasLocation: hasLocation,
    timezone: timezone,
    context: context,
    h24: h24,
    weekday: weekday,
  );
  if (_momentPartsCache.length >= 64) _momentPartsCache.clear();
  _momentPartsCache[key] = parts;
  return parts;
}

CivilMomentParts _chartMomentParts(double jd,
    {double? lat,
    double? lon,
    bool hasLocation = true,
    String? timezone,
    BuildContext? context,
    bool h24 = false,
    bool weekday = true}) {
  final utc = jdToUtcDateTime(jd);
  final loc = _locale(context);

  if (utc.year < 1) {
    final yearNo = 1 - utc.year;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    const dayNames = [
      'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
    ];
    final yearLabel = '$yearNo BCE';
    String dayMonth;
    String weekdayName;
    try {
      dayMonth = _safe((l) => DateFormat.MMMd(l), loc)
          .format(DateTime.utc(2000, utc.month, utc.day));
      weekdayName = _safe((l) => DateFormat.E(l), loc).format(utc);
    } catch (_) {
      dayMonth = '${months[utc.month - 1]} ${utc.day}';
      weekdayName = dayNames[utc.weekday - 1];
    }
    final dateLabel = weekday ? '$dayMonth · $weekdayName' : dayMonth;
    final timeLabel =
        '${formatClockTime(utc, context: context, h24: true)} UTC';
    return CivilMomentParts(
      yearLabel: yearLabel,
      dateLabel: dateLabel,
      timeLabel: timeLabel,
      full: '$yearLabel · $dateLabel · $timeLabel',
    );
  }

  final at = hasLocation
      ? _wallAtPlace(jd, lat: lat, lon: lon, timezone: timezone)
      : null;
  final wall = at?.wall ?? utc.toLocal();
  final zone = at?.zone.isNotEmpty == true
      ? at!.zone
      : (at == null ? wall.timeZoneName : '');
  final yearLabel = _safe((l) => DateFormat.y(l), loc).format(wall);
  final dateLabel = _safe((l) => DateFormat.MMMEd(l), loc).format(wall);
  final timeLabel =
      '${formatClockTime(wall, context: context, h24: h24)}${zone.isEmpty ? '' : ' $zone'}';
  return CivilMomentParts(
    yearLabel: yearLabel,
    dateLabel: dateLabel,
    timeLabel: timeLabel,
    full: '$dateLabel $yearLabel · $timeLabel',
  );
}

final Map<String, CivilMomentParts> _momentPartsCache = {};

final Map<String, String> _placeZones = {};

/// The moment of a chart, for display: its place's local time when it has a
/// location, else the device's. Years before 1 CE keep the astronomical
/// UTC stamp (time zones mean nothing there), e.g. "44 BCE-03-15 12:00 UTC".
String formatChartMoment(double jd,
    {double? lat,
    double? lon,
    bool hasLocation = true,
    String? timezone,
    BuildContext? context,
    bool seconds = false,
    bool weekday = true}) {
  if (jdToUtcDateTime(jd).year < 1) return deepTimeUtcLabel(jd);
  return hasLocation && (timezone != null || (lat != null && lon != null))
      ? formatJdAtPlace(jd,
          lat: lat, lon: lon, timezone: timezone, context: context,
          seconds: seconds, weekday: weekday)
      : formatJdLocal(jd, context: context, seconds: seconds, weekday: weekday);
}

/// Day/month order people in this region expect for numeric dates.
String dateOrderForLocale([ui.Locale? locale]) {
  final cc = (locale ?? ui.PlatformDispatcher.instance.locale).countryCode;
  // Month-first regions; everywhere else writes the day first.
  return const {'US', 'PH', 'FM', 'MH', 'PW', 'GU', 'AS', 'PR', 'VI', 'UM'}
          .contains(cc)
      ? 'mdy'
      : 'dmy';
}

/// What typed date/time text was read as, by the core's forgiving reader.
class DateTimeReading {
  final int year;
  final int? month;
  final int? day;
  final int hour, minute, second;
  /// "exact" | "noon" | "midnight" | "sunrise" | "unknown" | "now"
  final String timeKind;
  final double jdUt;
  final String timezone;
  final List<String> notes;

  const DateTimeReading(this.year, this.month, this.day, this.hour, this.minute,
      this.second, this.timeKind, this.jdUt, this.timezone, this.notes);

  bool get hasTime => timeKind == 'exact' || timeKind == 'now' || timeKind == 'midnight' || timeKind == 'noon';

  /// Wall-clock fields as a UTC-held DateTime (no zone shifting).
  DateTime get wall => DateTime.utc(year, month ?? 1, day ?? 1, hour, minute, second);
}

/// Reads text like "Jul 14 1998 6:12 pm", "14/7/98 18:12" or "tomorrow noon".
/// Returns null with [onError] given the reason when it can't. [timezone] /
/// [lat]+[lon] say where a wall-clock time should be read.
DateTimeReading? readDateTimeText(String raw,
    {String? timezone,
    double? lat,
    double? lon,
    String? locationName,
    void Function(String reason)? onError}) {
  if (!ParabolaBridge.isAvailable) return null;
  try {
    final r = ParabolaBridge().parseDateTimeInput(raw, context: {
      'timezone': ?timezone,
      'lat': ?lat,
      'lon': ?lon,
      'locationName': ?locationName,
      'deviceOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      'order': dateOrderForLocale(),
    });
    int i(String k) => (r[k] as num?)?.toInt() ?? 0;
    return DateTimeReading(
      i('year'),
      (r['month'] as num?)?.toInt(),
      (r['day'] as num?)?.toInt(),
      i('hour'),
      i('minute'),
      i('second'),
      (r['timeKind'] as String?) ?? 'exact',
      (r['jdUt'] as num).toDouble(),
      (r['timezone'] as String?) ?? 'UTC',
      [for (final n in (r['notes'] as List? ?? const [])) '$n'],
    );
  } on StateError catch (e) {
    onError?.call(e.message);
    return null;
  } catch (_) {
    onError?.call('Couldn\'t read that date');
    return null;
  }
}

/// Text for a date (and time) field that the reader above reads back the
/// same way everywhere: English month names, the person's clock style.
String formatDateTimeForField(DateTime wall, {bool withTime = true, bool? h24}) {
  final use24 = h24 ?? use24HourClock();
  final pattern = !withTime
      ? 'MMM d, y'
      : (use24 ? 'MMM d, y HH:mm' : 'MMM d, y h:mm a');
  return DateFormat(pattern, 'en').format(wall);
}
