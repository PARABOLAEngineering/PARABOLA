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
/// - `figure?name=Alexander Hamilton&details=born 11 January 1757 in Nevis`
///   (a public figure, supplied from the assistant's search)
/// - `open?name=Noah Kahan` or `open?feature=here_and_now`
/// - `compat?with=Ana[&details=...][&person=Ben]`
/// - `moon` (the Moon's sign and phase now)
/// - `moment[?name=Our first date][&at=4 July 1776 at noon&place=Philadelphia]`
///
/// Each runs one intent, speaks the answer, and shows it.
class VoiceActions {
  static const prefix = 'parabola://v1/voice/';

  static bool handles(String raw) => raw.trim().startsWith(prefix);

  /// Runs the request; returns what was said.
  ///
  /// [openHereAndNow] and [openCase] let the screen that owns the chart
  /// navigate to it. Without them the answer is spoken but nothing moves.
  static Future<String> handle(
    BuildContext context,
    String raw, {
    bool speak = true,
    void Function()? openHereAndNow,
    void Function(String caseId, String? chartId)? openCase,
  }) async {
    final uri = Uri.tryParse(raw.trim());
    final q = uri?.queryParameters ?? const <String, String>{};
    final action = uri?.pathSegments.length == 2 ? uri!.pathSegments[1] : '';
    final String said;
    switch (action) {
      case 'person':
        final saved = _addPerson(q['details'] ?? '', q['name'],
            isSelf: _truthy(q['me']), category: q['category']);
        _openSavedCase(saved.caseData, openCase);
        said = saved.message;
      case 'me':
        final saved = _addPerson(q['details'] ?? '', null, isSelf: true);
        _openSavedCase(saved.caseData, openCase);
        said = saved.message;
      case 'figure':
        said = _figure(q, openCase);
      case 'open':
        said = _open(q, openCase, openHereAndNow);
      case 'compat':
        said = _compatibility(context, q);
      case 'moon':
        said = _moonNow();
      case 'moment':
        said = _moment(q, openCase);
      default:
        said = "Sorry, I don't know how to do that yet.";
    }
    if (speak && context.mounted) await speakAnswer(context, said);
    return said;
  }

  static bool _truthy(String? v) =>
      const {'1', 'true', 'yes', 'me'}.contains((v ?? '').trim().toLowerCase());

  /// A public figure: the assistant supplies the name and the birth details
  /// its search found. Without details, an already-saved chart opens by name.
  static String _figure(
    Map<String, String> q,
    void Function(String caseId, String? chartId)? openCase,
  ) {
    final name = (q['name'] ?? q['figure'] ?? '').trim();
    if (name.isEmpty) return 'Who should I pull the chart for?';
    final details = (q['details'] ?? q['birth'] ?? q['born'] ?? '').trim();
    if (details.isNotEmpty) {
      final saved = _addPerson(details, name, isSelf: false, category: 'celebrity');
      if (saved.caseData == null) return saved.message;
      return _openSavedCase(saved.caseData, openCase)
          ? '${saved.message} Opening the chart.'
          : saved.message;
    }
    final existing = ParabolaBridge().findCase(name);
    if (existing != null) {
      _openSavedCase(existing, openCase);
      return 'Opening ${existing['title'] as String? ?? name}.';
    }
    return "I don't have $name's birth details yet. Tell me the date, and if "
        'you know them, the time and place — for example, "$name was born '
        '4 July 1990 at 12:00 pm in Boston".';
  }

  /// Here and now, or a chart already in the vault.
  static String _open(
    Map<String, String> q,
    void Function(String caseId, String? chartId)? openCase,
    void Function()? openHereAndNow,
  ) {
    final id = (q['case_id'] ?? q['id'] ?? '').trim();
    if (id.isNotEmpty) {
      final saved = ParabolaBridge().getCase(id);
      if (saved != null) {
        _openSavedCase(saved, openCase);
        return 'Opening ${saved['title'] as String? ?? id}.';
      }
    }
    final target = (q['name'] ?? q['chart'] ?? q['case'] ?? q['feature'] ?? '').trim();
    if (target.isEmpty || _isHereAndNow(target)) {
      openHereAndNow?.call();
      return 'Here and now.';
    }
    final saved = ParabolaBridge().findCase(target);
    if (saved != null) {
      _openSavedCase(saved, openCase);
      return 'Opening ${saved['title'] as String? ?? target}.';
    }
    return "I couldn't find a chart called $target in your vault. Say a saved "
        "person's name, or 'here and now'.";
  }

  static String _moonNow() {
    final jd = nowUtcJd();
    final loc = UserLocationService.instance.currentLocation;
    final planets = ParabolaBridge()
            .getChartAnalysis(jdUt: jd, lat: loc.lat, lon: loc.lon)?['planets'] as List? ??
        const [];
    final sign = planets
        .whereType<Map>()
        .where((p) => p['name'] == 'Moon')
        .firstOrNull?['signName'] as String?;
    if (sign == null) return "I couldn't work out where the Moon is right now.";
    final phase = ParabolaBridge().getLunationContext(jdEvent: jd)?['moonPhaseName'] as String?;
    return 'The Moon is in $sign${phase == null || phase.isEmpty ? '' : ', $phase'}.';
  }

  static bool _isHereAndNow(String raw) => const {
        'now',
        'here',
        'here and now',
        'here_and_now',
        'live',
        'live sky',
        'current sky',
        'the sky now',
        'the sky',
        'today',
        'this moment',
        'right now',
      }.contains(raw.trim().toLowerCase());

  /// Save this moment — or any moment the assistant named by date, time and
  /// place.
  static String _moment(
    Map<String, String> q,
    void Function(String caseId, String? chartId)? openCase,
  ) {
    final name = (q['name'] ?? q['title'] ?? '').trim();
    final details = (q['details'] ?? q['text'] ?? '').trim();
    final when = (q['at'] ?? q['when'] ?? q['date'] ?? '').trim();
    final place = (q['place'] ?? q['location'] ?? '').trim();
    final text = details.isNotEmpty
        ? details
        : when.isEmpty
            ? ''
            : '$when${place.isEmpty ? '' : ' in $place'}';
    if (text.isNotEmpty) {
      final saved = _saveMomentFromText(text, name.isEmpty ? null : name);
      if (saved.error != null) return saved.error!;
      _openSavedCase(saved.caseData, openCase);
      return 'Saved this moment as ${saved.caseData?['title'] ?? (name.isEmpty ? 'a new chart' : name)}.';
    }
    final now = saveMomentNow(name: name.isEmpty ? null : name);
    _openSavedCase(now.caseData, openCase);
    return now.message;
  }

  static ({Map<String, dynamic>? caseData, String? error}) _saveMomentFromText(
    String text,
    String? name,
  ) {
    final res = ParabolaBridge().dispatchIntent({
      'SaveMomentFromText': {'text': text, 'name': ?name},
    });
    if (_error(res) case final e?) return (caseData: null, error: e);
    final c = ((res as Map)['CaseDetail']?['case'] as Map?)?.cast<String, dynamic>();
    if (c == null) return (caseData: null, error: 'PARABOLA could not save that moment.');
    return (caseData: c, error: null);
  }

  /// Opens the case and its primary chart through the screen that owns the
  /// chart. Returns false when there is nowhere to navigate.
  static bool _openSavedCase(
    Map<String, dynamic>? caseData,
    void Function(String caseId, String? chartId)? openCase,
  ) {
    final id = caseData?['id'] as String?;
    if (id == null || id.isEmpty || openCase == null) return false;
    openCase(id, caseData?['primaryChartId'] as String?);
    return true;
  }

  static ({Map<String, dynamic>? caseData, String message}) _addPerson(
    String details,
    String? name, {
    required bool isSelf,
    String? category,
  }) {
    if (details.trim().isEmpty) {
      return (
        caseData: null,
        message: 'Tell me the birth date, and if you know them, the time and place.',
      );
    }
    final res = ParabolaBridge().dispatchIntent({
      'AddPersonFromText': {
        'text': details,
        'name': name,
        'is_self': isSelf,
        if (category != null && category.trim().isNotEmpty) 'category': category.trim(),
      },
    });
    if (_error(res) case final e?) return (caseData: null, message: e);
    final c = (res as Map)['CaseDetail']?['case'] as Map?;
    final chart = ((c?['charts'] as List?) ?? const []).cast<Map>().firstOrNull;
    final who = isSelf ? 'you' : (c?['title'] as String? ?? 'them');
    final when = (chart?['dateDisplay'] as String?) ?? '';
    final where = (chart?['locationName'] as String?) ?? '';
    return (
      caseData: c?.cast<String, dynamic>(),
      message: 'Saved $who${when.isEmpty ? '' : ', born $when'}${where.isEmpty ? '' : ' in $where'}.',
    );
  }

  static String _compatibility(BuildContext context, Map<String, String> q) {
    final other = (q['with'] ?? '').trim();
    if (other.isEmpty) return 'Who should I compare you with?';
    // New person spoken with their details: save them first.
    if ((q['details'] ?? '').trim().isNotEmpty) {
      final saved = _addPerson(q['details']!, other, isSelf: false);
      if (!saved.message.startsWith('Saved')) return saved.message;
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
