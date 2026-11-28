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
    expect(emojiPackGlyph('Uranus'), isNull);
    expect(emojiPackGlyph('Neptune'), isNull);
    expect(emojiPackGlyph('Pluto'), isNull);
    expect(emojiPackGlyph('Chiron'), isNull);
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
}
