import 'package:flutter/material.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/chart/glyph_style.dart';

void main() {
  test('body names normalize like the Rust intent bus', () {
    expect(normalizeGlyphBody('  North   Node '), 'north node');
    expect(normalizeGlyphBody('SUN\t'), 'sun');
    expect(normalizeGlyphBody(''), '');
  });

  test('hex colours normalize to canonical #RRGGBB', () {
    expect(normalizeGlyphColorHex('#abc'), '#AABBCC');
    expect(normalizeGlyphColorHex('ff8800'), '#FF8800');
    expect(normalizeGlyphColorHex('#FF880080'), '#FF8800');
    expect(normalizeGlyphColorHex('#12'), isNull);
    expect(normalizeGlyphColorHex('not-a-colour'), isNull);
    expect(glyphColorFromHex('#FF8800'), const Color(0xFFFF8800));
    expect(glyphColorToHex(const Color(0xFFFF8800)), '#FF8800');
  });

  test('wire parsing keeps last duplicate and drops empty entries', () {
    final config = GlyphStyleConfig.fromWire(<String, dynamic>{
      'dynamicSunMoon': false,
      'overrides': [
        {'body': 'Sun', 'text': '☀', 'color': '#abc'},
        {'body': 'sun', 'text': 'SOL', 'color': 'ff8800'},
        {'body': 'Moon'},
        {'body': 'bad body!', 'text': 'X'},
        {'body': 'Mars', 'asset': 'glyphs/mars.png'},
      ],
    });
    expect(config.dynamicSunMoon, isFalse);
    expect(config.overrides.length, 2);
    final sun = config.overrideFor('SUN');
    expect(sun?.text, 'SOL');
    expect(sun?.color, '#FF8800');
    final mars = config.overrideFor('mars');
    expect(mars?.asset, 'glyphs/mars.png');
    expect(config.overrideFor('moon'), isNull);
  });

  test('wire payload round-trips', () {
    const config = GlyphStyleConfig(
      dynamicSunMoon: true,
      overrides: [
        GlyphOverrideStyle(body: 'sun', text: '☀', color: '#FFD60A'),
        GlyphOverrideStyle(body: 'moon', asset: 'glyphs/moon.png'),
      ],
    );
    final again = GlyphStyleConfig.fromWire(config.toWire());
    expect(again, config);
  });

  test('withOverride replaces, adds and removes deterministically', () {
    const base = GlyphStyleConfig(
      overrides: [GlyphOverrideStyle(body: 'sun', text: '☀')],
    );
    final added = base.withOverride(
      const GlyphOverrideStyle(body: 'Moon', text: '☽'),
    );
    expect(added.overrides.length, 2);

    final replaced = added.withOverride(
      const GlyphOverrideStyle(body: 'sun', text: 'SOL', color: '#FF8800'),
    );
    expect(replaced.overrides.length, 2);
    expect(replaced.overrideFor('sun')?.text, 'SOL');
    expect(replaced.overrideFor('sun')?.color, '#FF8800');

    final removed = replaced.withOverride(
      const GlyphOverrideStyle(body: 'Sun'),
    );
    expect(removed.overrides.length, 1);
    expect(removed.overrideFor('sun'), isNull);
    expect(removed.withoutOverride('Moon').overrides, isEmpty);
  });

  test('glyph packs normalize and survive the wire', () {
    expect(normalizeGlyphPack('Emoji'), GlyphPack.emoji);
    expect(normalizeGlyphPack('emoji-pack'), GlyphPack.emoji);
    expect(normalizeGlyphPack('classic'), GlyphPack.classic);
    expect(normalizeGlyphPack('unicode'), GlyphPack.classic);
    expect(normalizeGlyphPack(null), GlyphPack.classic);

    const config = GlyphStyleConfig(pack: GlyphPack.emoji);
    final wire = config.toWire();
    expect(wire['pack'], 'emoji');
    expect(GlyphStyleConfig.fromWire(wire).pack, GlyphPack.emoji);
    expect(
      GlyphStyleConfig.fromWire(<String, dynamic>{'pack': 'unknown'}).pack,
      GlyphPack.classic,
    );
    expect(config.copyWith(pack: GlyphPack.classic).pack, GlyphPack.classic);
    expect(config.copyWith().pack, GlyphPack.emoji);
  });

  test('empty or invalid wire payload falls back to dynamic defaults', () {
    expect(GlyphStyleConfig.fromWire(null), const GlyphStyleConfig());
    expect(
      GlyphStyleConfig.fromWire(<String, dynamic>{'overrides': 'nope'}),
      const GlyphStyleConfig(),
    );
  });
}
