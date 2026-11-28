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

/// Emoji for a body, or null when the body keeps its classic glyph.
String? emojiPackGlyph(String body) => kEmojiGlyphPack[normalizeGlyphBody(body)];
