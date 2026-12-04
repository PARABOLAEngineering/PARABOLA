import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../ffi_bridge.dart';
import '../theme.dart';

String ordinalHouse(int n) {
  if (n == 1) return '1st House';
  if (n == 2) return '2nd House';
  if (n == 3) return '3rd House';
  if (n >= 4 && n <= 20) return '${n}th House';
  return 'House $n';
}

/// Converts any ecliptic longitude into clear spoken English (zero unpronounced
/// glyphs or punctuation like ° or ') for screen readers.
String formatSpokenSignLon(double lonDeg) {
  final dms = lonToZodiacDms(lonDeg);
  final degWord = dms.deg == 1 ? 'degree' : 'degrees';
  final minWord = dms.min == 1 ? 'minute' : 'minutes';
  return '${dms.deg} $degWord ${dms.min} $minWord ${dms.signName}';
}

/// Maps ecliptic longitude onto an analog 12-hour clock face aligned with the
/// rendered chart wheel (`Ascendant = 9 o'clock`, `MC ≈ 12 o'clock`).
int spokenWheelClockHour(double lonDeg, double ascAnchorLon) {
  final delta = ((ascAnchorLon - lonDeg) % 360.0 + 360.0) % 360.0;
  final steps = (delta / 30.0).round() % 12;
  return ((9 + steps - 1) % 12) + 1;
}

String formatSpokenPlanet(
  Map<String, dynamic> planet, {
  double? ascAnchorLon,
  bool includeClock = true,
}) {
  final name = (planet['name'] as String?) ?? 'Body';
  final lon = (planet['lon'] as num?)?.toDouble() ?? 0.0;
  final rx = planet['isRetrograde'] == true ? ' Retrograde' : '';
  final oob = planet['isOutOfBounds'] == true ? ', Out of Bounds' : '';
  final house = (planet['house'] as num?)?.toInt() ?? 0;
  final dignity = planet['dignity'] as String?;
  final uncSpan = (planet['uncertaintySpanDeg'] as num?)?.toDouble() ?? 0.0;
  final possibleSigns = ((planet['possibleSigns'] as List?) ?? const [])
      .map((e) => e.toString())
      .toList();

  final con = planet['constellation'];
  final parts = <String>[
    if (con is Map)
      '$name$rx in ${con['name']}${_boundaryPhrase(con)}$oob'
    else if (uncSpan > 0.8 && possibleSigns.isNotEmpty)
      '$name$rx centered near ${formatSpokenSignLon(lon)}, spanning ${uncSpan.toStringAsFixed(1)} degrees across ${possibleSigns.join(" or ")}'
    else
      '$name$rx at ${formatSpokenSignLon(lon)}$oob',
  ];
  if (house > 0) {
    parts.add('in the ${ordinalHouse(house)}');
  }
  if (includeClock && ascAnchorLon != null) {
    final hour = spokenWheelClockHour(lon, ascAnchorLon);
    parts.add('at $hour o\'clock on the wheel');
  }
  if (dignity != null && dignity.trim().isNotEmpty) {
    parts.add('in $dignity');
  }
  return parts.join(', ');
}

/// ", 1.2 degrees from the Scorpius boundary" for an Actual-Sky constellation.
String _boundaryPhrase(Map con) {
  final n = con['nearestNeighbour'];
  final d = (con['boundaryDistDeg'] as num?)?.toDouble();
  if (n is! Map || d == null) return '';
  return ', ${d.toStringAsFixed(1)} degrees from the ${n['name']} boundary';
}

String formatSpokenAspect(Map<String, dynamic> aspect) {
  final a = (aspect['bodyA'] as String?) ?? '';
  final b = (aspect['bodyB'] as String?) ?? '';
  final name = (aspect['aspectName'] as String?) ?? '';
  final orb = ((aspect['orbDeg'] as num?)?.toDouble() ?? 0.0).abs();
  var deg = orb.floor();
  var min = ((orb - deg) * 60.0).round();
  if (min >= 60) {
    min = 0;
    deg += 1;
  }
  final applying = aspect['isApplying'] == true ? 'applying' : 'separating';
  final certain = aspect['certain'] == false ? ', time-sensitive' : '';
  return '$a $name $b, orb $deg ${deg == 1 ? "degree" : "degrees"} $min ${min == 1 ? "minute" : "minutes"}, $applying$certain';
}

String formatSpokenLot(Map<String, dynamic> lot) {
  final name = (lot['name'] as String?) ?? 'Lot';
  final lon = (lot['lon'] as num?)?.toDouble() ?? 0.0;
  final house = (lot['house'] as num?)?.toInt() ?? 0;
  final pos = formatSpokenSignLon(lon);
  return house > 0
      ? 'Lot of $name at $pos, in the ${ordinalHouse(house)}'
      : 'Lot of $name at $pos';
}

/// Announces a status or astrological change politely to active screen readers
/// (VoiceOver, TalkBack, Orca, NVDA) while logging to [AppThemeController].
void announceForAccessibility(
  BuildContext context,
  String message, {
  Assertiveness assertiveness = Assertiveness.polite,
}) {
  final trimmed = message.trim();
  if (trimmed.isEmpty) return;
  AppThemeController.instance.recordAnnouncement(trimmed);
  try {
    final view = View.maybeOf(context);
    if (view != null) {
      SemanticsService.sendAnnouncement(
        view,
        trimmed,
        Directionality.maybeOf(context) ?? TextDirection.ltr,
        assertiveness: assertiveness,
      );
    }
  } catch (_) {}
}

/// Pure-Dart fallback chart briefing synthesizer when native FFI is unavailable.
Map<String, dynamic> synthesizeDartChartNarration({
  required String chartTitle,
  required String utcDatetime,
  required String zodiacMode,
  required String hsys,
  required bool hasHouses,
  required double asc,
  required double mc,
  required double dsc,
  required double ic,
  required List<Map<String, dynamic>> planets,
  required List<double> cusps,
  required List<Map<String, dynamic>> aspects,
  required List<Map<String, dynamic>> lots,
}) {
  final anchorLon = hasHouses ? asc : 0.0;
  final headline = hasHouses
      ? '$chartTitle. Calculated for $utcDatetime, $zodiacMode zodiac, House system $hsys.'
      : '$chartTitle. Calculated for $utcDatetime, $zodiacMode zodiac. Houseless dial without rising sign or cusps.';

  final sun = planets.where((p) => p['name'] == 'Sun').firstOrNull;
  final moon = planets.where((p) => p['name'] == 'Moon').firstOrNull;
  final bigThree = hasHouses
      ? 'Core placements: ${sun != null ? formatSpokenPlanet(sun) : "Sun unknown"}; ${moon != null ? formatSpokenPlanet(moon) : "Moon unknown"}; Ascendant at ${formatSpokenSignLon(asc)}.'
      : 'No rising sign or house cusps assigned because birth time or location is omitted.';

  final planetNarrations = planets
      .map((p) => formatSpokenPlanet(p, ascAnchorLon: anchorLon))
      .toList();
  final aspectNarrations = aspects.take(14).map(formatSpokenAspect).toList();
  final lotNarrations = lots.map(formatSpokenLot).toList();
  final houseNarrations = cusps.length >= 13
      ? List<String>.generate(
          12,
          (i) => '${ordinalHouse(i + 1)} begins at ${formatSpokenSignLon(cusps[i + 1])}.',
        )
      : const <String>[];

  const clockOrder = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
  final clockWalkthrough = clockOrder.map((hour) {
    final occupants = <String>[];
    for (final p in planets) {
      final lon = (p['lon'] as num?)?.toDouble() ?? 0.0;
      if (spokenWheelClockHour(lon, anchorLon) == hour) {
        occupants.add('${p['name']} (${formatSpokenSignLon(lon)})');
      }
    }
    final label = switch (hour) {
      9 when hasHouses => "9 o'clock (Ascendant / Rising Horizon)",
      12 when hasHouses => "12 o'clock (Midheaven sector)",
      3 when hasHouses => "3 o'clock (Descendant / Setting Horizon)",
      6 when hasHouses => "6 o'clock (Imum Coeli sector)",
      _ => "$hour o'clock",
    };
    return {
      'clockHour': hour,
      'clockLabel': label,
      'occupants': occupants,
      'summary': occupants.isEmpty ? '$label: unoccupied.' : '$label: ${occupants.join("; ")}.',
    };
  }).toList();

  return {
    'chartTitle': chartTitle,
    'utcDatetime': utcDatetime,
    'zodiacLabel': zodiacMode,
    'houseSystemLabel': hasHouses ? 'House System $hsys' : 'Houseless Dial',
    'hasHouses': hasHouses,
    'headline': headline,
    'bigThreeSummary': bigThree,
    'angularAxes': hasHouses
        ? [
            'Ascendant (9 o\'clock): ${formatSpokenSignLon(asc)}',
            'Midheaven (12 o\'clock): ${formatSpokenSignLon(mc)}',
            'Descendant (3 o\'clock): ${formatSpokenSignLon(dsc)}',
            'Imum Coeli (6 o\'clock): ${formatSpokenSignLon(ic)}',
          ]
        : ['Houses unavailable; 0 degrees Aries sits at 9 o\'clock.'],
    'elementAndModalitySummary': '',
    'wheelClockWalkthrough': clockWalkthrough,
    'planetNarrations': planetNarrations,
    'houseNarrations': houseNarrations,
    'aspectNarrations': aspectNarrations,
    'lotNarrations': lotNarrations,
    'fullSpokenScript': [
      headline,
      bigThree,
      if (planetNarrations.isNotEmpty) 'Planets: ${planetNarrations.join(". ")}.',
      if (aspectNarrations.isNotEmpty) 'Aspects: ${aspectNarrations.join(". ")}.',
    ].join('\n\n'),
  };
}
