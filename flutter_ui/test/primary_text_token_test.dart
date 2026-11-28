import 'package:flutter_ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('primaryText clears WCAG AA on every builtin light theme', () {
    for (final theme in kBuiltinThemes) {
      if (theme.isDark) {
        expect(theme.primaryText, theme.primary,
            reason: '${theme.id}: dark themes keep the accent');
        continue;
      }
      final ratio = ThemeContrastSummary.contrastRatio(
        theme.primaryText,
        theme.surface,
      );
      expect(ratio, greaterThanOrEqualTo(4.5),
          reason: '${theme.id}: primary text $ratio:1 on ${theme.surface}');
    }
  });

  test('primaryText is a distinct, darker tone on light themes', () {
    final light = kBuiltinThemes.where((t) => !t.isDark).toList();
    expect(light, isNotEmpty);
    for (final theme in light) {
      expect(
        ThemeContrastSummary.contrastRatio(theme.primaryText, theme.surface),
        greaterThanOrEqualTo(
          ThemeContrastSummary.contrastRatio(theme.primary, theme.surface),
        ),
        reason: '${theme.id}: text tone must never be lighter than the fill',
      );
    }
  });
}
