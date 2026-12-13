import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/accessibility/display_scale.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  test('high visibility lifts muted text to 7:1 (or full text) on every theme',
      () {
    for (final p in kBuiltinThemes) {
      final hv = highVisibilityPalette(p);
      final best = ThemeContrastSummary.contrastRatio(p.text, p.surface);
      final muted = ThemeContrastSummary.contrastRatio(hv.textMuted, hv.surface);
      expect(muted, greaterThanOrEqualTo(best < 7 ? best - 0.01 : 7.0),
          reason: p.id);
      expect(
          ThemeContrastSummary.contrastRatio(hv.border, hv.surface),
          greaterThanOrEqualTo(3.0),
          reason: '${p.id} border');
      expect(hv.surfaceStyle,
          p.surfaceStyle == 'hacker_terminal' ? 'hacker_terminal' : 'flat_high_contrast');
      expect(hv.useAspectDashPatterns, isTrue);
    }
  });

  test('stored display & reading values are allowlisted and clamped', () {
    final c = AccessibilityConfig.fromWire(const {
      'highVisibility': 'ultra',
      'readingFont': '../evil',
      'displayScale': 5,
    });
    expect(c.highVisibility, 'system');
    expect(c.readingFont, 'default');
    expect(c.displayScale, AccessibilityConfig.maxDisplayScale);
    final round = AccessibilityConfig.fromWire(
        const AccessibilityConfig(
                highVisibility: 'on', readingFont: 'intel_one_mono', displayScale: 1.3)
            .toWire());
    expect([round.highVisibility, round.readingFont, round.displayScale],
        ['on', 'intel_one_mono', 1.3]);
  });

  test('in-app text size multiplies the OS text size', () {
    const s = ScaledTextScaler(TextScaler.linear(1.5), 1.2);
    expect(s.scale(10), closeTo(18, 1e-9));
  });

  testWidgets('display size enlarges elements and keeps taps on target',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    var taps = 0;
    late Size seen;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DisplayScale(scale: 1.25, child: child!),
      home: Builder(builder: (context) {
        seen = MediaQuery.sizeOf(context);
        return Align(
          alignment: Alignment.topLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(key: Key('box'), width: 100, height: 100),
          ),
        );
      }),
    ));
    expect(seen, const Size(320, 640)); // laid out for a smaller screen
    final r = tester.getRect(find.byKey(const Key('box')));
    expect(r.width, closeTo(125, 0.01)); // drawn 25% larger
    await tester.tapAt(const Offset(120, 120)); // inside the enlarged box
    expect(taps, 1);
  });
}
