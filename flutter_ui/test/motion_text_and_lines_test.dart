import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/media/motion/motion_player.dart';
import 'package:flutter_ui/media/motion/script_lines.dart';
import 'package:flutter_ui/media/motion/tooltip_text.dart';
import 'package:flutter_ui/media/production_models.dart';

const _planets = [
  {'name': 'Sun', 'lon': 11.4, 'speedLon': 0.98, 'house': 10},
  {'name': 'Moon', 'lon': 103.2, 'speedLon': 13.1, 'house': 1},
  {
    'name': 'Mercury',
    'lon': 27.6,
    'speedLon': -0.31,
    'isRetrograde': true,
    'house': 10,
  },
  {'name': 'Venus', 'lon': 200.0, 'speedLon': 1.2, 'house': 4},
];
const _aspects = [
  {'bodyA': 'Sun', 'bodyB': 'Moon', 'aspectName': 'Square', 'orbDeg': 1.8},
  {
    'bodyA': 'Mercury',
    'bodyB': 'Sun',
    'aspectName': 'Conjunction',
    'orbDeg': -6.2,
  },
  {'bodyA': 'Moon', 'bodyB': 'Mercury', 'aspectName': 'Square', 'orbDeg': 14.0},
];

TooltipText _tip(Map<String, dynamic> json) => resolveTooltipText(
  MediaOverlaySpec.fromJson({
    'id': 't',
    'text': '',
    'kind': 'tooltip',
    ...json,
  }),
  planets: _planets,
  aspects: _aspects,
);

void main() {
  group('resolveTooltipText', () {
    test('body facts in the order sign/degree/rx', () {
      final t = _tip({
        'anchor': 'Mercury',
        'fields': ['sign', 'degree', 'rx'],
      });
      expect(t.toString(), 'Mercury · 27° Aries ℞');
      expect(t.spoken, 'Mercury, 27° Aries retrograde');
    });

    test('defaults, house, speed, tightest aspect and orb', () {
      expect(_tip({'anchor': 'mercury'}).toString(), 'Mercury · 27° Aries ℞');
      final t = _tip({
        'anchor': 'Mercury',
        'fields': ['house', 'speed', 'aspect', 'orb'],
      });
      expect(t.detail, 'House 10 · -0.31°/day · ☌ Sun · orb 6.2°');
      // rx on a direct planet adds nothing.
      expect(
        _tip({
          'anchor': 'Venus',
          'fields': ['sign', 'rx'],
        }).detail,
        'Libra',
      );
    });

    test('pair tooltip shows the aspect and orb, or the separation', () {
      final t = _tip({'anchor': 'Sun', 'anchorB': 'Moon'});
      expect(t.toString(), 'Sun □ Moon · orb 1.8°');
      expect(t.spoken, 'Sun square Moon, orb 1.8°');
      expect(
        _tip({'anchor': 'Sun', 'anchorB': 'Venus'}).toString(),
        'Sun – Venus · 171.4° apart',
      );
    });

    test('own text wins; unknown body falls back to its name', () {
      expect(
        _tip({'anchor': 'Venus', 'text': "Don't text your ex"}).toString(),
        "Don't text your ex",
      );
      expect(_tip({'anchor': 'Chiron'}).toString(), 'Chiron');
    });
  });

  group('script lines', () {
    test('time formatting', () {
      expect(formatScriptTime(0), '0');
      expect(formatScriptTime(1.04), '1');
      expect(formatScriptTime(1.46), '1.5');
      expect(formatScriptTime(65.5), '1:05.5');
      expect(formatScriptTime(600), '10:00');
    });

    test('tip and caption lines', () {
      expect(
        formatTipLine(1.5, 'Mercury', fields: ['sign', 'degree', 'rx']),
        '1.5+3 tip Mercury sign,degree,rx',
      );
      expect(
        formatTipLine(5, 'Venus', fields: ['sign'], text: 'Say "hi"'),
        '5+3 tip Venus "Say ”hi”"',
      );
      expect(formatTipLine(2, 'Mars'), '2+3 tip Mars');
      expect(
        formatCaptionLine(9.25, 'Back up', durationSec: 2),
        '9.3+2 caption "Back up"',
      );
    });

    test('append and error line numbers', () {
      expect(appendScriptLine('a', 'b'), 'a\nb\n');
      expect(appendScriptLine('a\n', 'b'), 'a\nb\n');
      expect(appendScriptLine('', 'b'), 'b\n');
      expect(errorLineNumber('line 7: unknown command'), 7);
      expect(errorLineNumber('oops'), isNull);
    });
  });

  group('overlay JSON', () {
    test('legacy overlays keep defaults', () {
      final o = MediaOverlaySpec.fromJson({'id': 'x', 'text': 'Hi'});
      expect(o.kind, OverlayKind.card);
      expect(o.anchor, isNull);
      expect(o.anchorB, isNull);
      expect(o.fields, isEmpty);
      expect(o.animation, OverlayAnimationKind.fade);
    });

    test('new fields parse', () {
      final o = MediaOverlaySpec.fromJson({
        'id': 'x',
        'text': '',
        'kind': 'tooltip',
        'anchor': 'Sun',
        'anchorB': 'Moon',
        'fields': ['aspect', 'orb'],
      });
      expect(o.kind, OverlayKind.tooltip);
      expect((o.anchor, o.anchorB), ('Sun', 'Moon'));
      expect(o.fields, ['aspect', 'orb']);
      expect(
        MediaOverlaySpec.fromJson({
          'id': 'c',
          'text': 'a',
          'kind': 'caption',
          'anchor': '',
        }).anchor,
        isNull,
      );
      expect(OverlayKind.fromWire('title'), OverlayKind.title);
      expect(OverlayKind.fromWire('bogus'), OverlayKind.card);
    });
  });

  group('MotionSpec', () {
    test('time warp is piecewise linear and drives the sky JD', () {
      final s = MotionSpec.fromJson({
        'durationSec': 12,
        'jdStartUt': 2460401.5,
        'jdSpanDays': 21,
        'scriptDriven': true,
        'fps': {'num': 30, 'den': 1},
        'timeWarp': [
          [0, 0],
          [4, 0],
          [9, 1],
          [12, 1],
        ],
      });
      expect(s.warp(2), 0);
      expect(s.warp(6.5), closeTo(0.5, 1e-9));
      expect(s.warp(20), 1);
      expect(s.jdAt(6.5), closeTo(2460412.0, 1e-9));
      expect(MotionSpec.fromJson({'scriptDriven': true}).warp(1), 0);
    });

    test('frame builder caches a still sky', () {
      var calls = 0;
      final b = MotionFrameBuilder(
        MotionSpec.fromJson({
          'durationSec': 5,
          'scriptDriven': true,
          'width': 1080,
          'height': 1920,
        }),
        chartAt: (jd, lat, lon, hsys) {
          calls++;
          return {
            'planets': _planets,
            'aspects': _aspects,
            'cusps': [for (var i = 0; i < 13; i++) i * 30.0],
          };
        },
      );
      b.staticData();
      final f = b.frameAt(2.5);
      b.frameAt(4.0);
      expect(calls, 1);
      expect(f.planets.length, 4);
      expect(f.timestampUs, 2500000);
      expect((f.width, f.height), (1080, 1920));
    });
  });
}
