import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/appearance_settings_screen.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  testWidgets('size sliders take drags without swiping the page away',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final ctrl = AppThemeController.instance;
    final before = ctrl.accessibility;
    addTearDown(() => ctrl.updateAccessibility(before, persistToRust: false));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: const AppearanceAndAccessibilityScreen(initialTab: 2),
    ));
    await tester.pumpAndSettle();

    final slider = find.byKey(const Key('text_size_slider'));
    await tester.scrollUntilVisible(slider, 200,
        scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down));
    await tester.pumpAndSettle();
    final track = tester.getRect(slider);

    // A swipe along the track, away from the thumb, must not change tabs.
    await tester.dragFrom(track.center, const Offset(-160, 4));
    await tester.pump(const Duration(milliseconds: 50)); // mid-swipe, if any
    expect(tester.getRect(slider).left, track.left, reason: 'page swiped away');
    await tester.pumpAndSettle();
    expect(tester.getRect(slider).left, track.left, reason: 'page swiped away');
    final now = tester.getRect(slider);

    // Dragging the thumb changes the text size, applied on release.
    final frac = (ctrl.accessibility.largeTextScale - 0.85) / (2.0 - 0.85);
    final thumb =
        Offset(now.left + 14 + frac * (now.width - 28), now.center.dy);
    await tester.dragFrom(thumb, const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(ctrl.accessibility.largeTextScale,
        greaterThan(before.largeTextScale));
    expect(tester.takeException(), isNull);
  });
}
