import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../theme.dart';
import 'platform_service.dart';
import 'user_location_service.dart';

/// Requests from voice assistants (Siri, Google Assistant, shortcuts) arrive
/// as `parabola://v1/voice/<action>?...` links:
///
/// - `person?details=born 3 March 1991 at 7:30 pm in Lagos&name=Ana[&me=1]`
/// - `me?details=...` (the user's own chart)
/// - `compat?with=Ana[&details=...][&person=Ben]`
/// - `moment[?name=Our first date]`
///
/// Each runs one intent, speaks the answer, and shows it.
class VoiceActions {
  static const prefix = 'parabola://v1/voice/';

  static bool handles(String raw) => raw.trim().startsWith(prefix);

  /// Runs the request; returns what was said.
  static Future<String> handle(BuildContext context, String raw, {bool speak = true}) async {
    final uri = Uri.tryParse(raw.trim());
    final q = uri?.queryParameters ?? const <String, String>{};
    final action = uri?.pathSegments.length == 2 ? uri!.pathSegments[1] : '';
    final String said;
    switch (action) {
      case 'person':
        said = _addPerson(q['details'] ?? '', q['name'], isSelf: _truthy(q['me']));
      case 'me':
        said = _addPerson(q['details'] ?? '', null, isSelf: true);
      case 'compat':
        said = _compatibility(context, q);
      case 'moment':
        said = saveMomentNow(name: q['name']).message;
      default:
        said = "Sorry, I don't know how to do that yet.";
    }
    if (speak && context.mounted) await speakAnswer(context, said);
    return said;
  }

  static bool _truthy(String? v) =>
      const {'1', 'true', 'yes', 'me'}.contains((v ?? '').trim().toLowerCase());

  static String _addPerson(String details, String? name, {required bool isSelf}) {
    if (details.trim().isEmpty) {
      return 'Tell me the birth date, and if you know them, the time and place.';
    }
    final res = ParabolaBridge().dispatchIntent({
      'AddPersonFromText': {'text': details, 'name': name, 'is_self': isSelf},
    });
    if (_error(res) case final e?) return e;
    final c = (res as Map)['CaseDetail']?['case'] as Map?;
    final chart = ((c?['charts'] as List?) ?? const []).cast<Map>().firstOrNull;
    final who = isSelf ? 'you' : (c?['title'] as String? ?? 'them');
    final when = (chart?['dateDisplay'] as String?) ?? '';
    final where = (chart?['locationName'] as String?) ?? '';
    return 'Saved $who${when.isEmpty ? '' : ', born $when'}${where.isEmpty ? '' : ' in $where'}.';
  }

  static String _compatibility(BuildContext context, Map<String, String> q) {
    final other = (q['with'] ?? '').trim();
    if (other.isEmpty) return 'Who should I compare you with?';
    // New person spoken with their details: save them first.
    if ((q['details'] ?? '').trim().isNotEmpty) {
      final saved = _addPerson(q['details']!, other, isSelf: false);
      if (!saved.startsWith('Saved')) return saved;
    }
    final reading = readCompatibility(other, personA: q['person']);
    if (reading.error != null) return reading.error!;
    if (context.mounted) showCompatibilitySheet(context, reading.reading!);
    return reading.reading!['spoken'] as String? ?? '';
  }

  /// Speaks through the screen reader when one is on (so the two never talk
  /// over each other), else through the platform voice.
  static Future<void> speakAnswer(BuildContext context, String text) async {
    if (text.isEmpty) return;
    final screenReader = MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
    if (screenReader) {
      // ignore: deprecated_member_use
      await SemanticsService.announce(text, Directionality.of(context));
    } else {
      await ParabolaPlatformService.instance.speak(text, appLanguage: AppThemeController.instance.activeLanguageCode);
    }
  }
}

String? _error(dynamic res) => res is Map && res['Error'] is Map
    ? res['Error']['reason'] as String?
    : (res is Map ? null : 'PARABOLA could not do that right now.');

/// Compatibility of [personA] (default: the user) with [personB].
({Map<String, dynamic>? reading, String? error}) readCompatibility(String personB,
    {String? personA}) {
  final res = ParabolaBridge().dispatchIntent({
    'ReadCompatibility': {'person_a': personA, 'person_b': personB},
  });
  if (_error(res) case final e?) return (reading: null, error: e);
  final r = (res as Map)['Compatibility']?['reading'];
  return r is Map
      ? (reading: r.cast<String, dynamic>(), error: null)
      : (reading: null, error: 'PARABOLA could not read that pair.');
}

/// Saves this moment here (or at [jdUt]); returns the case and a sentence.
({Map<String, dynamic>? caseData, String message}) saveMomentNow({String? name, double? jdUt}) {
  final loc = UserLocationService.instance.currentLocation;
  final res = ParabolaBridge().dispatchIntent({
    'SaveMoment': {
      'name': name,
      'jd_ut': jdUt,
      if (!loc.isFallback)
        'place': {
          'lat': loc.lat,
          'lon': loc.lon,
          'locationName': loc.locationName,
          'timezone': loc.timezone,
        },
    },
  });
  if (_error(res) case final e?) return (caseData: null, message: e);
  final c = ((res as Map)['CaseDetail']?['case'] as Map?)?.cast<String, dynamic>();
  return (caseData: c, message: 'Saved this moment as ${c?['title'] ?? 'a new chart'}.');
}

/// "The arc of your lives, together": score, verdict, what binds and what to
/// work on.
Future<void> showCompatibilitySheet(BuildContext context, Map<String, dynamic> r) {
  final score = (r['score'] as num?)?.toInt() ?? 0;
  List<String> list(String k) => ((r[k] as List?) ?? const []).map((e) => '$e').toList();
  final a = r['nameA'] as String? ?? 'You';
  final b = r['nameB'] as String? ?? '';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        key: const Key('compatibility_sheet'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('THE ARC OF YOUR LIVES, TOGETHER',
                style: TextStyle(
                    color: AppTheme.secondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2)),
            const SizedBox(height: 10),
            Semantics(
              label: '$a and $b, $score out of 100, ${r['verdict']}',
              excludeSemantics: true,
              child: Row(children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: Stack(alignment: Alignment.center, children: [
                    CircularProgressIndicator(
                      value: score / 100,
                      strokeWidth: 6,
                      backgroundColor: AppTheme.primary.withValues(alpha: 0.15),
                      color: AppTheme.secondary,
                    ),
                    Text('$score',
                        style: TextStyle(
                            color: AppTheme.text, fontSize: 22, fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('$a & $b',
                        style: TextStyle(
                            color: AppTheme.text, fontSize: 19, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('${r['verdict']}',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 14)),
                  ]),
                ),
              ]),
            ),
            for (final (title, key, icon) in [
              ('What draws you together', 'strengths', PIcons.favorite_rounded),
              ('What to work on', 'challenges', PIcons.tune_rounded),
              ('Good to know', 'notes', PIcons.info_outline_rounded),
            ])
              if (list(key).isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(title,
                    style: TextStyle(
                        color: AppTheme.text, fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 6),
                for (final line in list(key))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(icon, size: 16, color: AppTheme.secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(line,
                            style: TextStyle(
                                color: AppTheme.text, fontSize: 13.5, height: 1.35)),
                      ),
                    ]),
                  ),
              ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('compatibility_read_aloud'),
                onPressed: () => VoiceActions.speakAnswer(ctx, r['spoken'] as String? ?? ''),
                icon: const Icon(PIcons.volume_up_rounded, size: 18),
                label: const Text('Read aloud'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
