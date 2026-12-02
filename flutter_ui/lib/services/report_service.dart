import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app_version.dart';

/// PARABOLA's own report relay (tools/report-relay, a Cloudflare Worker): it
/// emails reports to the maintainer, whose address lives only in Cloudflare.
/// Another build can send reports elsewhere with
/// --dart-define=PARABOLA_REPORT_ENDPOINT=https://...
const String kReportEndpoint = String.fromEnvironment(
  'PARABOLA_REPORT_ENDPOINT',
  defaultValue: 'https://reports.puzzlebox.dev/report',
);

/// Where people can write directly when they want a conversation.
const String kReportsEmail = 'reports@puzzlebox.dev';

enum ReportKind {
  problem('Problem', 'Something is wrong or confusing'),
  bug('Bug', 'Something crashed or gave a wrong result'),
  idea('Idea', 'A feature or improvement');

  final String label;
  final String hint;
  const ReportKind(this.label, this.hint);
}

/// Everything a report will contain, so the sheet can show it verbatim
/// before anything leaves the device.
class ProblemReport {
  final ReportKind kind;
  final String message;
  final String replyTo; // optional; empty keeps the report anonymous
  final String? deviceDetails; // null when the person left it out
  final String? diagnostics; // recent errors / actions / anonymized chart

  const ProblemReport({
    required this.kind,
    required this.message,
    this.replyTo = '',
    this.deviceDetails,
    this.diagnostics,
  });

  String get subject => 'PARABOLA ${kind.label.toLowerCase()} report ($kAppVersion)';

  /// The exact text that is sent.
  String get body => [
        message.trim(),
        if (deviceDetails != null) '\n---\n$deviceDetails',
        if (diagnostics != null && diagnostics!.isNotEmpty) '\n---\n$diagnostics',
      ].join('\n');

  Map<String, Object> toRelayJson() => {
        'kind': kind.name,
        'version': appVersionLabel,
        'message': body,
        if (replyTo.trim().isNotEmpty) 'email': replyTo.trim(),
        'website': '', // honeypot: always empty from the app
      };
}

/// App and device facts that help reproduce a problem. Nothing from the
/// vault: no charts, names, birth data or locations.
String reportDeviceDetails({
  required double textScale,
  required double displayScale,
  required bool highVisibility,
  required String themeId,
  required String locale,
  required String screen,
}) =>
    [
      'App: PARABOLA $appVersionLabel',
      'OS: ${kIsWeb ? 'web' : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}'}',
      'Locale: $locale',
      'Screen: $screen',
      'Text size: ${(textScale * 100).round()}%, display size: ${(displayScale * 100).round()}%',
      'Theme: $themeId${highVisibility ? ' (high visibility)' : ''}',
    ].join('\n');

sealed class ReportResult {
  const ReportResult();
}

class ReportSent extends ReportResult {
  const ReportSent();
}

class ReportFailed extends ReportResult {
  final String reason;
  const ReportFailed(this.reason);
}

class ReportService {
  ReportService._();
  static final instance = ReportService._();

  static const cooldown = Duration(seconds: 60);
  DateTime? _lastSent;

  @visibleForTesting
  Future<(int, String)> Function(String json)? transportOverride;

  @visibleForTesting
  void resetForTest() {
    _lastSent = null;
    transportOverride = null;
  }

  Duration get waitBeforeNext {
    final last = _lastSent;
    if (last == null) return Duration.zero;
    final left = cooldown - DateTime.now().difference(last);
    return left.isNegative ? Duration.zero : left;
  }

  Future<ReportResult> send(ProblemReport report) async {
    if (report.message.trim().length < 5) {
      return const ReportFailed('Please describe what happened.');
    }
    if (kReportEndpoint.isEmpty) {
      return const ReportFailed('Reporting isn\'t set up in this build.');
    }
    final wait = waitBeforeNext;
    if (wait > Duration.zero) {
      return ReportFailed('Please wait ${wait.inSeconds} s before sending another report.');
    }
    try {
      final (status, text) =
          await (transportOverride ?? _post)(jsonEncode(report.toRelayJson()))
              .timeout(const Duration(seconds: 20));
      final ok = status >= 200 &&
          status < 300 &&
          (jsonDecode(text) as Map?)?['success'] == true;
      if (status == 429) {
        return const ReportFailed('Too many reports from this network. Try again in a minute.');
      }
      if (!ok) return ReportFailed('The report service said no (HTTP $status).');
      _lastSent = DateTime.now();
      return const ReportSent();
    } on TimeoutException {
      return const ReportFailed('No answer from the report service.');
    } catch (_) {
      return const ReportFailed('Couldn\'t reach the report service. Check your connection.');
    }
  }

  static Future<(int, String)> _post(String json) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse(kReportEndpoint));
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set(HttpHeaders.userAgentHeader, 'PARABOLA/$kAppVersion');
      req.add(utf8.encode(json));
      final res = await req.close();
      return (res.statusCode, await res.transform(utf8.decoder).join());
    } finally {
      client.close();
    }
  }
}
