// Stops new hard-coded English from creeping into the UI. Each file may keep at
// most the number of literals recorded in l10n_hardcoded_baseline.json; counts can
// only go down. Regenerate after converting files:
//   UPDATE_L10N_BASELINE=1 flutter test test/l10n_hardcoded_strings_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _literal = r'''(?:'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)")''';
final _patterns = [
  RegExp(r'\bText\(\s*' + _literal),
  RegExp(r'\b(?:tooltip|labelText|hintText|helperText|errorText|semanticLabel|semanticsLabel|label|title|subtitle|message|content|text):\s*(?:const\s+)?(?:Text\(\s*)?' + _literal),
  RegExp(r'\b(?:announce|sendAnnouncement)\(\s*(?:[\w.()]+,\s*)?' + _literal),
];
// A user-visible English phrase: two letters in a row and not an identifier-like key.
final _english = RegExp(r'[A-Za-z]{2,}');
final _keyLike = RegExp(r'^[a-z0-9_./:-]+$');

Map<String, int> scan() {
  final counts = <String, int>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    final path = f.path.replaceAll('\\', '/');
    if (!path.endsWith('.dart') || path.contains('/l10n/generated/')) continue;
    final src = f.readAsStringSync();
    var n = 0;
    for (final p in _patterns) {
      for (final m in p.allMatches(src)) {
        final s = m.group(1) ?? m.group(2) ?? '';
        // Interpolations only join strings already localized ('${l.a} · $b'); letters there aren't English.
        final text = s.replaceAll(RegExp(r'\$\{[^}]*(\}|$)|\$\w+'), '');
        if (_english.hasMatch(text) && !_keyLike.hasMatch(text)) n++;
      }
    }
    if (n > 0) counts[path] = n;
  }
  return counts;
}

void main() {
  test('no file gains hard-coded user-visible English', () {
    final counts = scan();
    final baselineFile = File('test/l10n_hardcoded_baseline.json');
    if (Platform.environment['UPDATE_L10N_BASELINE'] == '1') {
      final sorted = Map.fromEntries(counts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
      baselineFile.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(sorted)}\n');
      return;
    }
    final baseline = (jsonDecode(baselineFile.readAsStringSync()) as Map).cast<String, int>();
    final grown = [
      for (final e in counts.entries)
        if (e.value > (baseline[e.key] ?? 0)) '${e.key}: ${e.value} (allowed ${baseline[e.key] ?? 0})',
    ];
    expect(grown, isEmpty,
        reason: 'New hard-coded UI text; put it in lib/l10n/fragments/<area>.en.json and .es.json, '
            'run scripts/l10n_merge.py --gen and use l10nOf(context):\n${grown.join('\n')}');
  });
}
