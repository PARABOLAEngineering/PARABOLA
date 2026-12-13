import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/theme.dart';

double _ratio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
}

// WCAG 2.x: 4.5:1 for body text, 3:1 for accents, icons and large labels.
void main() {
  for (final p in kBuiltinThemes) {
    test('${p.id} keeps readable contrast', () {
      AppThemeController.instance.setActiveTheme(p.id, persistToRust: false);
      for (final bg in [p.background, p.surface, p.surfaceHighlight]) {
        expect(_ratio(p.text, bg), greaterThanOrEqualTo(4.5), reason: 'text');
        expect(_ratio(p.textMuted, bg), greaterThanOrEqualTo(4.5), reason: 'muted text');
        for (final accent in [p.primary, p.secondary, p.gold, p.error]) {
          expect(_ratio(accent, bg), greaterThanOrEqualTo(3.0), reason: 'accent $accent');
        }
      }
      expect(_ratio(AppTheme.onPrimary, p.primary), greaterThanOrEqualTo(3.0),
          reason: 'labels and icons on primary');
      expect(_ratio(AppTheme.onSecondary, p.secondary), greaterThanOrEqualTo(3.0),
          reason: 'labels and icons on secondary');
    });
  }
}
