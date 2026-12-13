import 'package:flutter/painting.dart';

import 'glyph_style.dart';

/// PARABOLA's emoji glyph pack.
///
/// This is the only shipped alternative to the classic Unicode symbols. Each
/// body maps to one emoji; the Sun and Moon additionally have per-state
/// variants that are chosen live on the wheel.
const Map<String, String> kEmojiGlyphPack = {
  'sun': '☀️',
  'moon': '🌙',
  'mercury': '🦜',
  'venus': '💜',
  'mars': '🔪',
  'jupiter': '🙏',
  'saturn': '🪐',
  'uranus': '👽',
  'neptune': '😶‍🌫️',
  'pluto': '🕶️',
  // Nodes: Rahu is the north node, Ketu the south node.
  'mean node': '🐲',
  'true node': '🐲',
  'north node': '🐲',
  'rahu': '🐲',
  'south node': '🐍',
  'ketu': '🐍',
};

/// The Sun's daily state, chosen from altitude and hour angle.
enum SunGlyphPhase { night, sunrise, noon, afternoon, day, sunset }

const String _sunDefaultEmoji = '☀️';

String emojiSunGlyph(SunGlyphPhase phase) => switch (phase) {
      SunGlyphPhase.sunrise => '🌅',
      SunGlyphPhase.sunset => '🌄',
      SunGlyphPhase.noon => '🏜️',
      SunGlyphPhase.afternoon => '🌇',
      _ => _sunDefaultEmoji,
    };

/// Eight phase emoji, centred on the classic lunar phases: new, waxing
/// crescent, first quarter, waxing gibbous, full, waning gibbous, last
/// quarter, waning crescent.
const List<String> _moonPhaseEmoji = [
  '🌑',
  '🌒',
  '🌓',
  '🌔',
  '🌕',
  '🌖',
  '🌗',
  '🌘',
];

String emojiMoonGlyph(double elongationDeg) {
  final norm = elongationDeg % 360.0;
  final angle = norm < 0.0 ? norm + 360.0 : norm;
  final index = ((angle + 22.5) ~/ 45) % 8;
  return _moonPhaseEmoji[index];
}

/// The bundled Twemoji artwork for [emoji] (scripts/fetch_twemoji.py), named by
/// Twemoji's rule: U+FE0F is dropped unless the sequence has a ZWJ. Painters
/// fall back to the system emoji font while it loads or if it is not bundled.
String twemojiAsset(String emoji) {
  var cps = emoji.runes.toList();
  if (!cps.contains(0x200D)) cps = cps.where((c) => c != 0xFE0F).toList();
  return 'assets/twemoji/${cps.map((c) => c.toRadixString(16)).join('-')}.svg';
}

/// Emoji for a body, or null when the body keeps its classic glyph.
String? emojiPackGlyph(String body) => kEmojiGlyphPack[normalizeGlyphBody(body)];

/// Dominant colour of each pack emoji (and the dynamic Sun/Moon variants), used
/// to tint the classic glyph in the paired pack so symbol and emoji match.
const Map<String, Color> kEmojiGlyphColors = {
  '☀️': Color(0xFFFFAC33),
  '🌅': Color(0xFFFF8C42),
  '🌄': Color(0xFFF4900C),
  '🏜️': Color(0xFFE5A063),
  '🌇': Color(0xFFF4900C),
  '🌙': Color(0xFFFFD983),
  '🌑': Color(0xFF8899A6),
  '🌒': Color(0xFFFFD983),
  '🌓': Color(0xFFFFD983),
  '🌔': Color(0xFFFFD983),
  '🌕': Color(0xFFFFD983),
  '🌖': Color(0xFFFFD983),
  '🌗': Color(0xFFFFD983),
  '🌘': Color(0xFFFFD983),
  '🦜': Color(0xFFE2453F),
  '💜': Color(0xFFAA8ED6),
  '🔪': Color(0xFF99AAB5),
  '🙏': Color(0xFFFFCC4D),
  '🪐': Color(0xFFF4A261),
  '👽': Color(0xFFCCD6DD),
  '😶‍🌫️': Color(0xFFDEE7ED),
  '🕶️': Color(0xFF31373D),
  '🐲': Color(0xFF77B255),
  '🐍': Color(0xFF77B255),
};

/// [tint] nudged in lightness until it reads at 3:1 on [background] (WCAG for
/// symbols), so a yellow Sun stays visible on light themes.
Color readableTint(Color tint, Color background) {
  double ratio(Color a) {
    final la = a.computeLuminance(), lb = background.computeLuminance();
    return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
  }

  var hsl = HSLColor.fromColor(tint);
  final darken = background.computeLuminance() > 0.4;
  for (var i = 0; i < 20 && ratio(hsl.toColor()) < 3.0; i++) {
    hsl = hsl.withLightness(
        (hsl.lightness + (darken ? -0.04 : 0.04)).clamp(0.0, 1.0));
  }
  return hsl.toColor();
}
