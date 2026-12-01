import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_ui/chart/glyph_style.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/chart/glyph_emoji_pack.dart';

void main() {
  test('emoji pack maps every requested body', () {
    expect(emojiPackGlyph('Sun'), '☀️');
    expect(emojiPackGlyph('Moon'), '🌙');
    expect(emojiPackGlyph('Mercury'), '🦜');
    expect(emojiPackGlyph('Venus'), '💜');
    expect(emojiPackGlyph('Mars'), '🔪');
    expect(emojiPackGlyph('Jupiter'), '🙏');
    expect(emojiPackGlyph('Saturn'), '🪐');
    expect(emojiPackGlyph('Mean Node'), '🐲');
    expect(emojiPackGlyph('True Node'), '🐲');
    expect(emojiPackGlyph('North Node'), '🐲');
    expect(emojiPackGlyph('Rahu'), '🐲');
    expect(emojiPackGlyph('South Node'), '🐍');
    expect(emojiPackGlyph('Ketu'), '🐍');
    expect(emojiPackGlyph('Uranus'), '👽');
    expect(emojiPackGlyph('Neptune'), '😶‍🌫️');
    expect(emojiPackGlyph('Pluto'), '🕶️');
    expect(emojiPackGlyph('Chiron'), isNull);
  });

  test('every pack and pictogram emoji has bundled Twemoji artwork', () {
    final dir = Directory('assets/twemoji');
    final emoji = {
      ...kEmojiGlyphPack.values,
      ...kEmojiGlyphColors.keys,
    };
    for (final e in emoji) {
      expect(File('${dir.path}/${twemojiAsset(e).split('/').last}').existsSync(), isTrue,
          reason: '$e -> ${twemojiAsset(e)}');
    }
    // Twemoji keeps FE0F only inside ZWJ sequences.
    expect(twemojiAsset('☀️'), 'assets/twemoji/2600.svg');
    expect(twemojiAsset('😶‍🌫️'), 'assets/twemoji/1f636-200d-1f32b-fe0f.svg');
  });

  test('sun emoji follows the daily state', () {
    expect(emojiSunGlyph(SunGlyphPhase.day), '☀️');
    expect(emojiSunGlyph(SunGlyphPhase.night), '☀️');
    expect(emojiSunGlyph(SunGlyphPhase.sunrise), '🌅');
    expect(emojiSunGlyph(SunGlyphPhase.sunset), '🌄');
    expect(emojiSunGlyph(SunGlyphPhase.noon), '🏜️');
    expect(emojiSunGlyph(SunGlyphPhase.afternoon), '🌇');
  });

  test('moon emoji bins elongation into the eight classic phases', () {
    expect(emojiMoonGlyph(0.0), '🌑');
    expect(emojiMoonGlyph(359.0), '🌑');
    expect(emojiMoonGlyph(45.0), '🌒');
    expect(emojiMoonGlyph(90.0), '🌓');
    expect(emojiMoonGlyph(135.0), '🌔');
    expect(emojiMoonGlyph(180.0), '🌕');
    expect(emojiMoonGlyph(225.0), '🌖');
    expect(emojiMoonGlyph(270.0), '🌗');
    expect(emojiMoonGlyph(315.0), '🌘');
    // Bins are centred on the phase angles, so slightly past full stays full.
    expect(emojiMoonGlyph(200.0), '🌕');
    expect(emojiMoonGlyph(160.0), '🌕');
    expect(emojiMoonGlyph(-90.0), '🌗');
    expect(emojiMoonGlyph(450.0), '🌓');
  });

  group('emoji + glyphs pack', () {
    test('wire round-trip', () {
      expect(normalizeGlyphPack('emoji_paired'), GlyphPack.emojiPaired);
      expect(glyphPackWire(GlyphPack.emojiPaired), 'emoji_paired');
      expect(normalizeGlyphPack(glyphPackWire(GlyphPack.emojiPaired)),
          GlyphPack.emojiPaired);
    });

    test('every pack emoji has a tint colour', () {
      for (final e in kEmojiGlyphPack.values) {
        expect(kEmojiGlyphColors.containsKey(e), isTrue, reason: e);
      }
    });

    test('tints stay readable on light and dark backgrounds', () {
      double ratio(Color a, Color b) {
        final la = a.computeLuminance(), lb = b.computeLuminance();
        return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
      }

      for (final bg in const [Color(0xFFFFFFFF), Color(0xFF0B0C0F)]) {
        for (final c in kEmojiGlyphColors.values) {
          expect(ratio(readableTint(c, bg), bg), greaterThanOrEqualTo(3.0));
        }
      }
    });
  });
}
