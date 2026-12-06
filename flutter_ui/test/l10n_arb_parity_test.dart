import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the localization contract: every ARB locale must carry every message
/// the English template defines. `flutter gen-l10n` only warns about a missing
/// message, so a forgotten language would quietly fall back to English at
/// runtime; this fails the suite instead.
void main() {
  test('every ARB locale covers the English template', () {
    final dir = Directory('lib/l10n');
    final templateFile = File('${dir.path}/app_en.arb');
    final template =
        jsonDecode(templateFile.readAsStringSync()) as Map<String, dynamic>;
    final messageKeys =
        template.keys.where((k) => !k.startsWith('@')).toSet();

    final locales = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'))
        .where((f) => !f.path.endsWith('/app_en.arb'))
        .toList();
    expect(locales, isNotEmpty, reason: 'no locale ARB files found');

    for (final file in locales) {
      final name = file.uri.pathSegments.last;
      final pack = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final missing = messageKeys.where((k) => !pack.containsKey(k)).toList();
      expect(
        missing,
        isEmpty,
        reason: '$name is missing ${missing.length} message(s): $missing',
      );
    }
  });
}
