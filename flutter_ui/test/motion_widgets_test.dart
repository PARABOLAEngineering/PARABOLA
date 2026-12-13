import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/media/production_models.dart';
import 'package:flutter_ui/media/production_stage_host.dart';
import 'package:flutter_ui/screens/motion_studio_screen.dart';
import 'package:flutter_ui/theme.dart';

const _planets = [
  {'name': 'Sun', 'lon': 11.4, 'speedLon': 0.98, 'house': 10},
  {'name': 'Moon', 'lon': 103.2, 'speedLon': 13.1, 'house': 1},
  {
    'name': 'Mars',
    'lon': 27.5,
    'speedLon': -0.2,
    'isRetrograde': true,
    'house': 10,
  },
];
const _aspects = [
  {'bodyA': 'Sun', 'bodyB': 'Moon', 'aspectName': 'Square', 'orbDeg': 1.8},
];

MediaFrameCommand _frame(double t, {String scene = 'standardChart'}) =>
    MediaFrameCommand.fromJson({
      'timestampUs': (t * 1e6).round(),
      'width': 1080,
      'height': 1080,
      'sceneKind': scene,
      'planets': _planets,
      'aspects': _aspects,
      'cusps': [for (var i = 0; i < 13; i++) i * 30.0],
      'overlays': [
        {
          'id': 'm',
          'text': '',
          'kind': 'tooltip',
          'anchor': 'Mars',
          'fields': ['sign', 'degree', 'rx'],
          'startSec': 1,
          'endSec': 3,
          'animation': 'scalePop',
        },
        {
          'id': 'sm',
          'text': '',
          'kind': 'tooltip',
          'anchor': 'Sun',
          'anchorB': 'Moon',
          'startSec': 1,
          'endSec': 3,
        },
        {
          'id': 'c',
          'text': 'Back up your files',
          'kind': 'caption',
          'startSec': 4,
          'endSec': 6,
        },
        {
          'id': 'ti',
          'text': 'MERCURY RETROGRADE',
          'kind': 'title',
          'startSec': 4,
          'endSec': 6,
        },
      ],
    });

void main() {
  testWidgets(
    'stage shows anchored tooltips only inside their window, and taps bodies',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final frame = ValueNotifier(_frame(2));
      final tapped = <String>[];
      await tester.pumpWidget(
        ProductionStageHost(
          frameListenable: frame,
          staticListenable: ValueNotifier(const MediaSceneStaticData()),
          onBodyTap: tapped.add,
        ),
      );
      expect(find.textContaining('27° Aries ℞'), findsOneWidget);
      expect(find.text('Sun □ Moon'), findsOneWidget);
      expect(find.text('orb 1.8°'), findsOneWidget);
      expect(find.text('Back up your files'), findsNothing);

      await tester.tap(find.bySemanticsLabel(RegExp(r'^Mars, ')));
      expect(tapped, ['Mars']);

      frame.value = _frame(5);
      await tester.pump();
      expect(find.textContaining('27° Aries ℞'), findsNothing);
      expect(find.text('Sun □ Moon'), findsNothing);
      expect(find.text('Back up your files'), findsOneWidget);
      expect(find.text('MERCURY RETROGRADE'), findsOneWidget);

      // Globe scene has no wheel: tooltips fall back to cards.
      frame.value = _frame(2, scene: 'acgGlobe');
      await tester.pump();
      expect(find.text('Sun □ Moon'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('worker-style stage builds no tap targets', (tester) async {
    tester.view.physicalSize = const Size(1080, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProductionStageHost(
        frameListenable: ValueNotifier(_frame(2)),
        staticListenable: ValueNotifier(const MediaSceneStaticData()),
      ),
    );
    expect(find.bySemanticsLabel(RegExp(r'^Mars, ')), findsNothing);
  });

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets(
      'MotionStudioScreen builds at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const MotionStudioScreen(),
          ),
        );
        await tester.pump();
        final ex = tester.takeException();
        expect(
          ex,
          isNull,
          reason:
              '$ex ${(ex as dynamic)?.diagnostics?.map((d) => d.toString()).join('\n')}',
        );
        // The screen's own list: the preview stage has a ListView of its own.
        final list = find
            .descendant(
              of: find.byKey(const Key('motion_studio_list')),
              matching: find.byType(Scrollable),
            )
            .first;
        for (final k in [
          'motion_play_clean_btn',
          'motion_record_btn',
          'motion_script_editor',
          'motion_compile_btn',
        ]) {
          final f = find.byKey(Key(k));
          if (f.evaluate().isEmpty) {
            await tester.scrollUntilVisible(f, 300, scrollable: list);
          }
          expect(f, findsOneWidget, reason: k);
        }
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('motion_compile_btn')));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
