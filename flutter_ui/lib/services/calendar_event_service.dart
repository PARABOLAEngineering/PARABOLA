import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ffi_bridge.dart';
import '../media/studio/slide_renderer.dart';
import '../screens/chart_wheel_painter.dart';
import '../theme.dart';
import 'export_file.dart';
import 'platform_service.dart';

/// One event the user chose to put in their own calendar (an election, a
/// transit). Nothing is written to a calendar without the user confirming it
/// in the calendar app.
class CalendarEventRequest {
  final String title;
  final DateTime startUtc;
  final Duration duration;
  final String description;

  /// `parabola://v1/cases/<case>/charts/<chart>?jd=…`: opens the chart at the
  /// event's moment.
  final String? deepLink;
  final String? location;

  /// The chart picture. Only calendar files (desktop) can carry it; phone
  /// calendars take text only, so there the link stands in for it.
  final Uint8List? chartPng;

  const CalendarEventRequest({
    required this.title,
    required this.startUtc,
    this.duration = const Duration(hours: 1),
    this.description = '',
    this.deepLink,
    this.location,
    this.chartPng,
  });

  String get fullDescription => [
        if (description.isNotEmpty) description,
        if (deepLink != null) 'PARABOLA: $deepLink',
      ].join('\n\n');
}

/// `parabola://v1/cases/<case>/charts/<chart>?jd=<jd>`, or null without ids.
String? chartMomentLink(String? caseId, String? chartId, double jd) =>
    (caseId == null || caseId.isEmpty || chartId == null || chartId.isEmpty)
        ? null
        : 'parabola://v1/cases/${Uri.encodeComponent(caseId)}/charts/'
            '${Uri.encodeComponent(chartId)}?jd=${jd.toStringAsFixed(5)}';

DateTime utcFromJd(double jd) =>
    DateTime.fromMillisecondsSinceEpoch(((jd - 2440587.5) * 86400000).round(), isUtc: true);

/// A single-event RFC 5545 calendar, with the chart picture as an inline
/// attachment when there is one.
String buildEventIcs(CalendarEventRequest e, {DateTime? now}) {
  String esc(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,')
      .replaceAll('\r\n', '\\n')
      .replaceAll('\n', '\\n');
  // RFC 5545 folds at 75 octets; never split a UTF-8 sequence.
  String fold(String line) {
    final bytes = utf8.encode(line);
    if (bytes.length <= 75) return line;
    final out = <String>[];
    var start = 0;
    var limit = 75;
    while (start < bytes.length) {
      var end = (start + limit).clamp(0, bytes.length);
      while (end < bytes.length && (bytes[end] & 0xC0) == 0x80) {
        end--;
      }
      out.add(utf8.decode(bytes.sublist(start, end)));
      start = end;
      limit = 74; // continuation lines start with a space
    }
    return out.join('\r\n ');
  }

  String stamp(DateTime t) {
    final u = t.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}${two(u.month)}${two(u.day)}'
        'T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
  }

  final start = stamp(e.startUtc);
  final uid = '${start}-${e.title.hashCode.toUnsigned(32)}@parabola';
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//PARABOLA//Calendar Event//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    'UID:$uid',
    'DTSTAMP:${stamp(now ?? DateTime.now())}',
    'DTSTART:$start',
    'DTEND:${stamp(e.startUtc.add(e.duration))}',
    fold('SUMMARY:${esc(e.title)}'),
    if (e.fullDescription.isNotEmpty) fold('DESCRIPTION:${esc(e.fullDescription)}'),
    if (e.location != null && e.location!.isNotEmpty) fold('LOCATION:${esc(e.location!)}'),
    if (e.deepLink != null) fold('URL:${e.deepLink}'),
    if (e.chartPng != null)
      fold('ATTACH;ENCODING=BASE64;VALUE=BINARY;FMTTYPE=image/png;'
          'X-FILENAME=chart.png:${base64Encode(e.chartPng!)}'),
    'END:VEVENT',
    'END:VCALENDAR',
  ].join('\r\n') +
      '\r\n';
}

class CalendarEventService {
  static const _channel = MethodChannel('science.deptoftheunseen.parabola/platform');

  @visibleForTesting
  static Future<bool> Function(CalendarEventRequest e)? addOverride;

  /// Opens the device calendar with [e] prefilled. Phones: the calendar app's
  /// own new-event screen. Desktop: an .ics file opened in the default
  /// calendar app (with the chart picture attached). False if nothing opened.
  static Future<bool> add(CalendarEventRequest e) async {
    if (addOverride != null) return addOverride!(e);
    final svc = ParabolaPlatformService.instance;
    if (svc.isMobileNative) {
      try {
        return await _channel.invokeMethod<bool>('addCalendarEvent', {
              'title': e.title,
              'startMs': e.startUtc.millisecondsSinceEpoch,
              'endMs': e.startUtc.add(e.duration).millisecondsSinceEpoch,
              'description': e.fullDescription,
              'url': e.deepLink,
              'location': e.location,
            }) ??
            false;
      } catch (_) {
        return false;
      }
    }
    try {
      final dir = await Directory.systemTemp.createTemp('parabola_event_');
      final file = File('${dir.path}/${_safeName(e.title)}.ics');
      await file.writeAsString(buildEventIcs(e), flush: true);
      if (await svc.openFile(file.path, mimeType: 'text/calendar')) return true;
      // No calendar app: keep a copy where the user can find it.
      return await saveExportFile('${_safeName(e.title)}.ics', buildEventIcs(e)) != null;
    } catch (_) {
      return false;
    }
  }

  static String _safeName(String s) {
    final t = s.replaceAll(RegExp(r'[^\w\- ]+', unicode: true), '').trim();
    return t.isEmpty ? 'PARABOLA event' : (t.length > 60 ? t.substring(0, 60) : t);
  }
}

List<Map<String, dynamic>> _planetsOf(Map<String, dynamic>? res) => [
      for (final p in ((res?['planets'] as List?) ?? const []).whereType<Map>())
        if (p['name'] is String && p['lon'] is num) {'name': p['name'], 'lon': (p['lon'] as num).toDouble()},
    ];

List<double> _cuspsOf(Map<String, dynamic>? res) {
  final c = [for (final v in ((res?['cusps'] as List?) ?? const [])) if (v is num) v.toDouble()];
  return c.length >= 13 ? c : List<double>.generate(13, (i) => ((i - 1) * 30.0) % 360);
}

/// The sky at [jd] for a place, as a sparse chart query.
Map<String, dynamic> momentQuery(double jd, {double? lat, double? lon, String hsys = 'W'}) {
  final t = utcFromJd(jd);
  String two(int v) => v.toString().padLeft(2, '0');
  return {
    'year': t.year,
    'month': t.month,
    'day': t.day,
    'timeType': 'EXACT',
    'timeStr': '${two(t.hour)}:${two(t.minute)}:${two(t.second)}',
    'timezone': 'UTC',
    'lat': ?lat,
    'lon': ?lon,
    'hsys': hsys,
    'bodyIds': List<int>.from(kPlanetIds),
  };
}

/// A wheel picture: [inner] chart, with [outer] (e.g. transits) around it.
/// Null when the core can't compute it; the event is still added without it.
Future<Uint8List?> renderChartPicture({
  required Map<String, dynamic> inner,
  Map<String, dynamic>? outer,
}) async {
  try {
    if (!ParabolaBridge.isAvailable) return null;
    final a = ParabolaBridge().getSparseChart(inner);
    final planets = _planetsOf(a);
    if (planets.isEmpty) return null;
    final b = outer == null ? null : ParabolaBridge().getSparseChart(outer);
    return await renderWidgetToPng(
      ColoredBox(
        color: AppTheme.background,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              _cuspsOf(a),
              outerPlanets: _planetsOf(b),
              showAspects: false,
              showLots: false,
            ),
          ),
        ),
      ),
      const Size(640, 640),
    );
  } catch (_) {
    return null;
  }
}

