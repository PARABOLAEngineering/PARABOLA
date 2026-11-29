import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/chart/glyph_style.dart';
import 'package:flutter_ui/screens/chart_wheel_painter.dart';

void main() {
  const List<Map<String, dynamic>> planets = [
    {'id': 0, 'name': 'Sun', 'lon': 12.0, 'glyph': '☉'},
    {'id': 1, 'name': 'Moon', 'lon': 44.0, 'glyph': '☽'},
    {'id': 2, 'name': 'Mercury', 'lon': 70.0, 'glyph': '☿'},
    {'id': 3, 'name': 'Venus', 'lon': 95.0, 'glyph': '♀'},
    {'id': 4, 'name': 'Mars', 'lon': 120.0, 'glyph': '♂', 'isRetrograde': true},
  ];
  const List<double> cusps = [
    0.0, 15.0, 45.0, 75.0, 105.0, 135.0, 165.0,
    195.0, 225.0, 255.0, 285.0, 315.0, 345.0,
  ];

  // The draggable chips on the chart screen draw through paintBodyGlyph, so
  // choosing the emoji pack must mark every mapped body as styled.
  test('emoji pack and overrides route chip glyphs through the wheel resolver', () {
    final classic = ChartWheelPainter(planets, cusps,
        glyphStyle: const GlyphStyleConfig(dynamicSunMoon: false));
    expect(planets.any(classic.hasStyledGlyph), isFalse);

    final emoji = ChartWheelPainter(planets, cusps,
        glyphStyle: const GlyphStyleConfig(pack: GlyphPack.emoji));
    expect(planets.every(emoji.hasStyledGlyph), isTrue);

    final override = ChartWheelPainter(planets, cusps,
        glyphStyle: const GlyphStyleConfig(
          dynamicSunMoon: false,
          overrides: [GlyphOverrideStyle(body: 'mars', text: 'M')],
        ));
    expect(override.hasStyledGlyph(planets[4]), isTrue);
    expect(override.hasStyledGlyph(planets[2]), isFalse);
  });

  testWidgets('emoji + glyphs pack paints the wheel', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              drawInnerPlanetGlyphs: true,
              glyphStyle: const GlyphStyleConfig(pack: GlyphPack.emojiPaired),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      ChartWheelPainter(planets, cusps,
              glyphStyle: const GlyphStyleConfig(pack: GlyphPack.emojiPaired))
          .hasStyledGlyph(planets[0]),
      isTrue,
    );
  });

  testWidgets('custom glyphs paint without disturbing the wheel layer',
      (tester) async {
    final glyphs = const GlyphStyleConfig(
      overrides: [
        GlyphOverrideStyle(body: 'mercury', text: '☿M'),
        GlyphOverrideStyle(body: 'venus', color: '#FF8800'),
        GlyphOverrideStyle(body: 'mars', text: '♂', color: '#30D158'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 340,
          height: 340,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              drawInnerPlanetGlyphs: true,
              showRetrogradeBadge: true,
              glyphStyle: glyphs,
              chartLat: 51.5,
              chartArmc: 123.0,
              isDayChart: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('dynamic Sun/Moon states and sunrise artwork fall back cleanly',
      (tester) async {
    for (final armc in <double?>[null, 0.0, 90.0, 180.0, 270.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: CustomPaint(
              painter: ChartWheelPainter(
                planets,
                cusps,
                drawInnerPlanetGlyphs: true,
                glyphStyle: const GlyphStyleConfig(dynamicSunMoon: true),
                chartLat: 51.5,
                chartArmc: armc,
                isDayChart: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('emoji pack paints every requested body and phase state',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 360,
          height: 360,
          child: CustomPaint(
            painter: ChartWheelPainter(
              planets,
              cusps,
              drawInnerPlanetGlyphs: true,
              showRetrogradeBadge: true,
              glyphStyle: const GlyphStyleConfig(pack: GlyphPack.emoji),
              chartLat: 51.5,
              chartArmc: 180.0,
              isDayChart: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('shouldRepaint notices glyph configuration changes', () {
    final base = ChartWheelPainter(
      planets,
      cusps,
      glyphStyle: const GlyphStyleConfig(),
    );
    final changed = ChartWheelPainter(
      planets,
      cusps,
      glyphStyle: const GlyphStyleConfig(
        dynamicSunMoon: false,
        overrides: [GlyphOverrideStyle(body: 'sun', text: 'SOL')],
      ),
    );
    final emoji = ChartWheelPainter(
      planets,
      cusps,
      glyphStyle: const GlyphStyleConfig(pack: GlyphPack.emoji),
    );
    expect(changed.shouldRepaint(base), isTrue);
    expect(emoji.shouldRepaint(base), isTrue);
    expect(base.shouldRepaint(base), isFalse);
  });
}
