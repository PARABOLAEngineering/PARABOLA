import 'dart:convert';

import 'package:flutter/widgets.dart' show Locale;

import '../ffi_bridge.dart';
import '../l10n/astro_names.dart';
import '../l10n/generated/app_localizations.dart';
import '../theme.dart';

/// Shared astrological constants, glyphs, Julian Date, and DMS/RA/Dec formatters
/// shared cleanly across PARABOLA UI widgets, painters, and bridge code.

/// Converts a dynamic JSON array of maps into typed `Map<String, dynamic>` items.
List<Map<String, dynamic>> asMapList(dynamic raw) {
  if (raw is! List) return const [];
  return raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
}

const List<String> kSignNames = [
  'Aries',
  'Taurus',
  'Gemini',
  'Cancer',
  'Leo',
  'Virgo',
  'Libra',
  'Scorpio',
  'Sagittarius',
  'Capricorn',
  'Aquarius',
  'Pisces',
];

const List<String> kSignShortNames = [
  'Ari',
  'Tau',
  'Gem',
  'Can',
  'Leo',
  'Vir',
  'Lib',
  'Sco',
  'Sag',
  'Cap',
  'Aqu',
  'Pis',
];

const List<String> kSignGlyphs = [
  '♈',
  '♉',
  '♊',
  '♋',
  '♌',
  '♍',
  '♎',
  '♏',
  '♐',
  '♑',
  '♒',
  '♓',
];

/// Hermetic lot names, in the core's lot-index order (SystemCatalog.lots).
List<String> get kLotNames => [
      for (final l in systemCatalog()?['lots'] as List? ?? const [])
        l['name'] as String,
    ];

const Map<String, String> kBodyGlyphs = {
  'Sun': '☉',
  'Moon': '☽',
  'Mercury': '☿',
  'Venus': '♀',
  'Mars': '♂',
  'Jupiter': '♃',
  'Saturn': '♄',
  'Uranus': '♅',
  'Neptune': '♆',
  'Pluto': '♇',
  'Mean Node': '☊',
  'True Node': '☊',
  'South Node': '☋',
  'Ascendant': 'AC',
  'Midheaven': 'MC',
  'Descendant': 'DC',
  'Imum Coeli': 'IC',
  'Vertex': 'Vx',
  'Anti-Vertex': 'AVx',
  'East Point': 'EP',
  'Lot of Fortune': '⊗',
  'Lot of Spirit': '⊙',
  'Lilith': '⚸',
  'True Lilith': '⚸',
  'Interpolated Lilith': '⚸',
  'Earth': '⊕',
  'Selena (White Moon)': '☾',
  'Chiron': '⚷',
  'Pholus': 'Φ',
  'Ceres': '⚳',
  'Pallas': '⚴',
  'Juno': '⚵',
  'Vesta': '⚶',
  'Cupido': 'Cu',
  'Hades': 'Ha',
  'Zeus': 'Ze',
  'Kronos': 'Kr',
  'Apollon': 'Ap',
  'Admetos': 'Ad',
  'Vulkanus': 'Vu',
  'Poseidon': 'Po',
};

String bodyGlyph(String name) {
  final g = kBodyGlyphs[name];
  if (g != null) return g;
  // Midpoints are named "Sun/Moon" by the core.
  final slash = name.indexOf('/');
  if (slash > 0) {
    return '${bodyGlyph(name.substring(0, slash))}/${bodyGlyph(name.substring(slash + 1))}';
  }
  return name.isNotEmpty ? name[0] : '?';
}

/// Julian Day -> proleptic Gregorian calendar (UTC) (Meeus), the same
/// calendar the core uses to read dates (SE_GREG_CAL), so a date round-trips
/// unchanged even before 1582.
DateTime jdToUtcDateTime(double jd) {
  final z = (jd + 0.5).floor();
  final f = (jd + 0.5) - z;
  final alpha = ((z - 1867216.25) / 36524.25).floor();
  final a = z + 1 + alpha - (alpha / 4).floor();
  final b = a + 1524;
  final c = ((b - 122.1) / 365.25).floor();
  final d = (365.25 * c).floor();
  final e = ((b - d) / 30.6001).floor();

  final dayWithFrac = b - d - (30.6001 * e).floor() + f;
  final day = dayWithFrac.floor();
  final month = (e < 14) ? e - 1 : e - 13;
  final year = (month > 2) ? c - 4716 : c - 4715;

  final fracDay = dayWithFrac - day;
  final totalSeconds = (fracDay * 86400).round().clamp(0, 86399);
  final hour = totalSeconds ~/ 3600;
  final minute = (totalSeconds % 3600) ~/ 60;
  final second = totalSeconds % 60;

  return DateTime.utc(year, month, day, hour, minute, second);
}

double utcDateTimeToJd(DateTime utc) =>
    utc.toUtc().millisecondsSinceEpoch / 86400000.0 + 2440587.5;

double nowUtcJd() => utcDateTimeToJd(DateTime.now().toUtc());

String formatIsoDateTime(DateTime dt, {bool includeSeconds = false}) {
  final y = dt.year.toString().padLeft(4, '0');
  final mo = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mi = dt.minute.toString().padLeft(2, '0');
  if (!includeSeconds) return '$y-$mo-$d $hh:$mi';
  final ss = dt.second.toString().padLeft(2, '0');
  return '$y-$mo-$d $hh:$mi:$ss';
}

const List<String> _kFullMonthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String formatLongDate(DateTime dt) =>
    '${_kFullMonthNames[(dt.month - 1).clamp(0, 11)]} ${dt.day}, ${dt.year}';

String formatClock12h(DateTime dt, {bool includeSeconds = false}) {
  final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final mi = dt.minute.toString().padLeft(2, '0');
  final suffix = dt.hour >= 12 ? 'pm' : 'am';
  if (!includeSeconds) return '$h12:$mi $suffix';
  final ss = dt.second.toString().padLeft(2, '0');
  return '$h12:$mi:$ss $suffix';
}

int? _monthNumberFromName(String raw) {
  final target = raw.trim().toLowerCase();
  for (var i = 0; i < _kFullMonthNames.length; i++) {
    final full = _kFullMonthNames[i].toLowerCase();
    if (full == target || full.substring(0, 3) == target) {
      return i + 1;
    }
  }
  return null;
}

/// Parses legacy vault date/time strings without `package:intl`.
DateTime? parseLegacyVaultDateTimeUtc(String dateStr, [String? timeStr]) {
  final rawDate = dateStr.trim();
  if (rawDate.isEmpty) return null;

  int? year, month, day;
  final isoDate =
      RegExp(r'^(-?\d{1,4})-(\d{1,2})-(\d{1,2})$').firstMatch(rawDate);
  if (isoDate != null) {
    year = int.tryParse(isoDate.group(1)!);
    month = int.tryParse(isoDate.group(2)!);
    day = int.tryParse(isoDate.group(3)!);
  } else {
    final namedDate =
        RegExp(r'^([A-Za-z]+)\.?\s+(\d{1,2}),?\s+(-?\d{1,4})$')
            .firstMatch(rawDate);
    if (namedDate != null) {
      month = _monthNumberFromName(namedDate.group(1)!);
      day = int.tryParse(namedDate.group(2)!);
      year = int.tryParse(namedDate.group(3)!);
    }
  }
  if (year == null ||
      month == null ||
      day == null ||
      month < 1 ||
      month > 12 ||
      day < 1 ||
      day > 31) {
    return null;
  }

  final rawTime = (timeStr ?? '').trim();
  if (rawTime.isNotEmpty) {
    final tm = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([aApP][mM])?$')
        .firstMatch(rawTime);
    if (tm != null) {
      var hour = int.parse(tm.group(1)!);
      final minute = int.parse(tm.group(2)!);
      final second = tm.group(3) != null ? int.parse(tm.group(3)!) : 0;
      final ampm = tm.group(4)?.toLowerCase();
      if (ampm == 'am') {
        if (hour == 12) hour = 0;
      } else if (ampm == 'pm') {
        if (hour < 12) hour += 12;
      }
      if (hour >= 0 &&
          hour <= 23 &&
          minute >= 0 &&
          minute <= 59 &&
          second >= 0 &&
          second <= 59) {
        return DateTime.utc(year, month, day, hour, minute, second);
      }
    }
  }
  return DateTime.utc(year, month, day, 12, 0, 0);
}

/// Minimal TOML reader for legacy single-chart `natal.toml`/`event.toml` files
/// (`root` scalar keys and `[section]` tables such as `[birth]`).
Map<String, dynamic> parseSimpleVaultToml(String source) {
  final root = <String, dynamic>{};
  var target = root;
  for (final rawLine in const LineSplitter().convert(source)) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      final section = trimmed.substring(1, trimmed.length - 1).trim();
      final existing = root[section];
      target = existing is Map<String, dynamic>
          ? existing
          : (root[section] = <String, dynamic>{});
      continue;
    }
    final eq = trimmed.indexOf('=');
    if (eq <= 0) continue;
    final key = trimmed.substring(0, eq).trim();
    var val = trimmed.substring(eq + 1).trim();
    if (val.startsWith('"') && val.endsWith('"') && val.length >= 2) {
      val = val
          .substring(1, val.length - 1)
          .replaceAll(r'\"', '"')
          .replaceAll(r'\\', '\\');
      target[key] = val;
    } else if (val.startsWith("'") && val.endsWith("'") && val.length >= 2) {
      target[key] = val.substring(1, val.length - 1);
    } else if (val == 'true' || val == 'false') {
      target[key] = val == 'true';
    } else {
      final iVal = int.tryParse(val);
      target[key] = iVal ?? double.tryParse(val) ?? val;
    }
  }
  return root;
}

String formatJdUtc(double jd, {bool includeSeconds = true}) {
  final dt = jdToUtcDateTime(jd);
  return '${formatIsoDateTime(dt, includeSeconds: includeSeconds)} UTC';
}

({int signIndex, String signName, int deg, int min, int sec}) lonToZodiacDms(
    double lonDeg) {
  var norm = lonDeg % 360.0;
  if (norm < 0) norm += 360.0;
  var signIdx = (norm / 30.0).floor() % 12;
  final degRem = norm % 30.0;
  var deg = degRem.floor();
  final minRem = (degRem - deg) * 60.0;
  var min = minRem.floor();
  var sec = ((minRem - min) * 60.0).round();
  if (sec >= 60) {
    sec = 0;
    min += 1;
    if (min >= 60) {
      min = 0;
      deg += 1;
      if (deg >= 30) {
        deg = 0;
        signIdx = (signIdx + 1) % 12;
      }
    }
  }
  return (
    signIndex: signIdx,
    signName: kSignNames[signIdx],
    deg: deg,
    min: min,
    sec: sec,
  );
}

/// "16h47m −22°18'": a true place in the sky, to the minute.
String formatRaDec(double raDeg, double decDeg) {
  final ra = (((raDeg % 360.0) + 360.0) % 360.0 * 4).round() % 1440;
  final dec = (decDeg.abs() * 60).round();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(ra ~/ 60)}h${two(ra % 60)}m ${decDeg < 0 ? '−' : '+'}${two(dec ~/ 60)}°${two(dec % 60)}\'';
}

/// Strings in the app language for code without a BuildContext (painters, formatters).
AppLocalizations appL10n() {
  try {
    return lookupAppLocalizations(AppThemeController.instance.activeLocale);
  } catch (_) {
    return lookupAppLocalizations(const Locale('en'));
  }
}

/// Sign name in the app language; English keeps [kSignNames] / [kSignShortNames].
String localizedSignName(int index, {bool short = false}) {
  final l = appL10n();
  if (l.localeName.startsWith('en')) return short ? kSignShortNames[index] : kSignNames[index];
  final name = localizeAstroName(l, kSignNames[index]);
  return short && name.length > 3 ? name.substring(0, 3) : name;
}

/// Display text ("15°30' Aries"), with the sign named in the app language.
String formatSignDms(double lonDeg,
    {bool includeSeconds = true, bool shortSign = false}) {
  final z = lonToZodiacDms(lonDeg);
  final sign = localizedSignName(z.signIndex, short: shortSign);
  final dStr = z.deg.toString().padLeft(2, '0');
  final mStr = z.min.toString().padLeft(2, '0');
  if (!includeSeconds) {
    return "$dStr°$mStr' $sign";
  }
  final sStr = z.sec.toString().padLeft(2, '0');
  return '$dStr°$mStr\'$sStr" $sign';
}

String formatRaHms(double raDeg) {
  var norm = raDeg % 360.0;
  if (norm < 0) norm += 360.0;
  final totalHours = norm / 15.0;
  final h = totalHours.floor();
  final remM = (totalHours - h) * 60.0;
  final m = remM.floor();
  final s = ((remM - m) * 60.0).round() % 60;
  return '${h.toString().padLeft(2, '0')}h ${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
}

String formatDecDms(double decDeg) {
  final sign = decDeg >= 0 ? '+' : '-';
  final abs = decDeg.abs();
  final d = abs.floor();
  final m = ((abs - d) * 60.0).floor();
  return "$sign${d.toString().padLeft(2, '0')}°${m.toString().padLeft(2, '0')}'";
}
