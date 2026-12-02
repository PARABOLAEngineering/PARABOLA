import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// What a problem report can optionally carry, kept small and private:
/// - recent errors (scrubbed of home paths and email addresses),
/// - the names of recent intents (never their parameters),
/// - the most recent chart: its date, time, place and settings, plus which
///   personal fields were filled in, never what they say.
/// Errors are also written to a small file so a crash can be reported on
/// the next launch.
class ReportDiagnostics {
  ReportDiagnostics._();
  static final instance = ReportDiagnostics._();

  static const _maxErrors = 6;
  static const _maxIntents = 12;
  static const _chartRecencyIntents = 8;

  final List<Map<String, String>> _errors = [];
  final List<(DateTime, String)> _intents = [];
  int _intentCount = 0;
  Map<String, Object?>? _chartMoment; // values that may be shared
  Map<String, bool>? _chartFilled; // which fields had something in them
  int _chartAtIntent = -1000;
  List<Map<String, String>> _previousSessionErrors = const [];

  @visibleForTesting
  File? logFileOverride;
  File get _logFile => logFileOverride ??
      File('${Directory.systemTemp.path}${Platform.pathSeparator}parabola_error_log.json');

  /// Hooks Flutter and Dart error reporting, keeping the existing handlers,
  /// and loads errors from a previous run that ended badly.
  void install() {
    try {
      if (_logFile.existsSync()) {
        final raw = jsonDecode(_logFile.readAsStringSync());
        if (raw is List) {
          _previousSessionErrors = [
            for (final e in raw.whereType<Map>())
              e.map((k, v) => MapEntry('$k', '$v')),
          ];
        }
        _logFile.deleteSync();
      }
    } catch (_) {}
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      recordError('flutter', details.exception, details.stack);
      previousFlutter?.call(details);
    };
    final previousPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      recordError('dart', error, stack);
      return previousPlatform?.call(error, stack) ?? false;
    };
  }

  /// Errors left over from the last run (it probably crashed).
  List<Map<String, String>> get previousSessionErrors => _previousSessionErrors;
  void clearPreviousSession() => _previousSessionErrors = const [];

  /// The crash offer was shown; keep the errors for a report this session,
  /// but don't offer again.
  bool _crashPromptShown = false;
  bool get crashPromptPending =>
      !_crashPromptShown && _previousSessionErrors.isNotEmpty;
  void clearPreviousSessionPrompt() => _crashPromptShown = true;

  List<Map<String, String>> get recentErrors =>
      [..._previousSessionErrors, ..._errors];

  void recordError(String source, Object error, StackTrace? stack) {
    final frames = (stack?.toString() ?? '')
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .take(10)
        .join('\n');
    _errors.add({
      'time': DateTime.now().toUtc().toIso8601String(),
      'source': source,
      'error': scrub('$error').split('\n').first.take(300),
      'stack': scrub(frames).take(900),
    });
    if (_errors.length > _maxErrors) _errors.removeAt(0);
    try {
      _logFile.writeAsStringSync(jsonEncode(_errors));
    } catch (_) {}
  }

  static final _emailRe = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+');
  static final _homeRe =
      RegExp(r'(/home/|/Users/|C:\\Users\\|/data/user/\d+/)[^/\\\s]+');

  /// Removes home-folder user names and email addresses from text.
  static String scrub(String s) =>
      s.replaceAll(_emailRe, '<email>').replaceAllMapped(_homeRe, (m) => '${m[1]}<user>');

  static const _chartIntents = {
    'GetChartAnalysis', 'GetSparseChart', 'WindChartByAngle', 'CompareCharts',
    'EvaluateTimelineFrame', 'GetZrPeriods', 'GetAcgMapData', 'GetVargaSet',
  };

  /// Called for every intent: keeps its name, and for chart intents the
  /// moment and place (never names or labels).
  void recordIntent(dynamic payload) {
    String name;
    Map? body;
    if (payload is Map && payload.length == 1) {
      name = '${payload.keys.first}';
      final v = payload.values.first;
      if (v is Map) body = v;
    } else if (payload is String && payload.trimLeft().startsWith('{')) {
      try {
        return recordIntent(jsonDecode(payload));
      } catch (_) {
        name = 'intent';
      }
    } else if (payload is String) {
      name = payload.trim().split(RegExp(r'\s+')).first;
    } else {
      name = 'intent';
    }
    _intentCount++;
    _intents.add((DateTime.now().toUtc(), name));
    if (_intents.length > _maxIntents) _intents.removeAt(0);
    if (body != null && _chartIntents.contains(name)) {
      final q = (body['query'] ?? body['query_a'] ?? body) as Map;
      _chartMoment = chartMomentOf(q.cast<String, dynamic>());
      _chartAtIntent = _intentCount;
    }
  }

  /// The shareable part of a chart: when and where, and how it was set up.
  static Map<String, Object?> chartMomentOf(Map<String, dynamic> q) {
    Object? pick(List<String> keys) {
      for (final k in keys) {
        if (q[k] != null) return q[k];
      }
      return null;
    }

    final m = <String, Object?>{
      'jdUt': pick(['jd_ut', 'jdUt', 'jd']),
      'year': q['year'],
      'month': q['month'],
      'day': q['day'],
      'time': pick(['timeStr', 'time_str']),
      'timeType': pick(['timeType', 'time_type']),
      'timezone': q['timezone'],
      'lat': q['lat'],
      'lon': q['lon'],
      'houseSystem': q['hsys'],
      'siderealAyanamsa': pick(['siderealAyanamsa', 'sidereal_ayanamsa']),
      'customSidereal': pick(['siderealConfig', 'sidereal_config']) != null,
    };
    m.removeWhere((_, v) => v == null);
    return m;
  }

  /// Called when a chart is opened: notes which personal fields have
  /// anything in them. The values themselves are never kept.
  void noteChartRecord(Map<String, dynamic>? record) {
    if (record == null) return;
    bool filled(String k) {
      final v = record[k];
      if (v == null) return false;
      if (v is String) return v.trim().isNotEmpty;
      if (v is Map) return v.values.any((x) => x != null && '$x'.trim().isNotEmpty);
      if (v is List) return v.isNotEmpty;
      return true;
    }

    _chartFilled = {
      'name': filled('label') || filled('name'),
      'pronouns': filled('pronouns'),
      'placeName': filled('locationName') || filled('location'),
      'birthTime': filled('timeStr'),
      'timezone': filled('timezone'),
      'contactInfo': filled('contactInfo'),
      'roddenRating': filled('roddenRating'),
      'tags': filled('tags'),
    };
    final data = record['chartData'];
    final moment = chartMomentOf({
      ...record,
      if (data is Map) ...data.cast<String, dynamic>(),
    });
    if (moment.isNotEmpty) _chartMoment = moment;
    _chartAtIntent = _intentCount;
  }

  bool get hasErrorsOrActions => recentErrors.isNotEmpty || _intents.isNotEmpty;

  /// True when a chart was computed or opened within the last few intents.
  bool get hasRecentChart =>
      _chartMoment != null && _intentCount - _chartAtIntent <= _chartRecencyIntents;

  /// Report sections, already trimmed to fit within [budget] characters.
  String sections({
    required bool errors,
    required bool chart,
    int budget = 3200,
  }) {
    final out = StringBuffer();
    if (errors && recentErrors.isNotEmpty) {
      out.writeln('Recent errors:');
      for (final e in recentErrors.reversed.take(4)) {
        out
          ..writeln('- [${e['source']}] ${e['time']}: ${e['error']}')
          ..writeln(e['stack']!.split('\n').take(6).map((l) => '    $l').join('\n'));
      }
    }
    if (errors && _intents.isNotEmpty) {
      out.writeln('Recent actions: ${_intents.map((e) => e.$2).join(' → ')}');
    }
    if (chart && hasRecentChart) {
      out.writeln('Chart (anonymized): ${jsonEncode(_chartMoment)}');
      final f = _chartFilled;
      if (f != null) {
        out.writeln('Fields filled in: ${[
          for (final e in f.entries) '${e.key} ${e.value ? 'yes' : 'no'}',
        ].join(', ')}');
      }
    }
    final s = out.toString().trim();
    return s.length <= budget ? s : '${s.substring(0, budget - 1)}…';
  }

  @visibleForTesting
  void resetForTest() {
    _errors.clear();
    _intents.clear();
    _intentCount = 0;
    _chartMoment = null;
    _chartFilled = null;
    _chartAtIntent = -1000;
    _previousSessionErrors = const [];
    _crashPromptShown = false;
  }

  @visibleForTesting
  void seedPreviousSessionForTest(List<Map<String, String>> errors) =>
      _previousSessionErrors = errors;
}

extension on String {
  String take(int n) => length <= n ? this : '${substring(0, n)}…';
}
