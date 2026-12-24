import 'package:flutter/painting.dart';

import '../theme.dart';

/// The Golden Dawn's King Scale: the twelve signs run once round the colour
/// wheel, Aries scarlet, Taurus red-orange, Gemini orange, Cancer amber, Leo
/// yellow, Virgo yellow-green, Libra emerald, Scorpio green-blue, Sagittarius
/// blue, Capricorn indigo, Aquarius violet, Pisces crimson. Hues in degrees.
const List<double> kKingScaleSignHues = [
  0, 18, 32, 44, 54, 80, 140, 176, 215, 242, 275, 330,
];

/// The same scale's element colours: fire scarlet, earth olive, air pale
/// yellow, water blue. Order: fire, earth, air, water.
const List<double> kKingScaleElementHues = [4, 95, 52, 220];
const List<String> kElementKeys = ['fire', 'earth', 'air', 'water'];

/// One colour of a palette and why it is there.
class PaletteSwatch {
  final String role; // rising | sun | moon | venus | mars
  final int sign; // 0 = Aries … 11 = Pisces
  final Color color;
  const PaletteSwatch(this.role, this.sign, this.color);
}

class ZodiacPalette {
  final List<PaletteSwatch> swatches;

  /// Planets and the Ascendant in each element: fire, earth, air, water.
  final List<int> elementCounts;
  const ZodiacPalette(this.swatches, this.elementCounts);

  int get dominantElement {
    var best = 0;
    for (var i = 1; i < 4; i++) {
      if (elementCounts[i] > elementCounts[best]) best = i;
    }
    return best;
  }

  /// The leading colour: the Rising sign's, or the Sun's without a birth time.
  PaletteSwatch get lead => swatches.first;
  PaletteSwatch? of(String role) {
    for (final s in swatches) {
      if (s.role == role) return s;
    }
    return null;
  }

  /// Element colours for the wheel: the King Scale's, deeper for the elements
  /// this chart has more of.
  Map<String, Color> get elementColors => {
        for (var i = 0; i < 4; i++)
          kElementKeys[i]: HSLColor.fromAHSL(
            1,
            kKingScaleElementHues[i],
            (0.42 + 0.08 * elementCounts[i]).clamp(0.42, 0.9),
            const [0.56, 0.46, 0.66, 0.58][i],
          ).toColor(),
      };
}

int _sign(double lon) => ((lon % 360 + 360) % 360 ~/ 30).clamp(0, 11);

/// Each role's tone, so two bodies in one sign still give two colours:
/// (saturation, lightness).
const Map<String, (double, double)> _tones = {
  'rising': (0.72, 0.56),
  'sun': (0.88, 0.58),
  'moon': (0.38, 0.74),
  'venus': (0.55, 0.66),
  'mars': (0.82, 0.46),
};

/// A palette from a chart: [planetLon] by English body name ("Sun", "Moon"…),
/// [ascendant] only when the birth time is known.
ZodiacPalette zodiacPaletteFor(Map<String, double> planetLon, double? ascendant) {
  final swatches = <PaletteSwatch>[];
  void add(String role, double? lon) {
    if (lon == null) return;
    final sign = _sign(lon);
    final (s, l) = _tones[role]!;
    swatches.add(PaletteSwatch(
        role, sign, HSLColor.fromAHSL(1, kKingScaleSignHues[sign], s, l).toColor()));
  }

  add('rising', ascendant);
  for (final (role, body) in const [
    ('sun', 'Sun'),
    ('moon', 'Moon'),
    ('venus', 'Venus'),
    ('mars', 'Mars'),
  ]) {
    add(role, planetLon[body]);
  }
  final counts = [0, 0, 0, 0];
  for (final body in const ['Sun', 'Moon', 'Mercury', 'Venus', 'Mars', 'Jupiter', 'Saturn']) {
    final lon = planetLon[body];
    if (lon != null) counts[_sign(lon) % 4]++;
  }
  if (ascendant != null) counts[_sign(ascendant) % 4]++;
  return ZodiacPalette(swatches, counts);
}

/// [c] made lighter (on dark [bg]) or darker (on light) until it reaches
/// [target] contrast with every colour in [bgs].
Color fitContrast(Color c, List<Color> bgs, double target, {required bool dark}) {
  var h = HSLColor.fromColor(c);
  bool ok(Color x) => bgs.every((b) => ThemeContrastSummary.contrastRatio(x, b) >= target);
  for (var i = 0; i < 50 && !ok(h.toColor()); i++) {
    h = h.withLightness((h.lightness + (dark ? 0.02 : -0.02)).clamp(0.0, 1.0));
  }
  return h.toColor();
}

/// An app theme from [z]: surfaces tinted with the leading colour, accents
/// from the Rising (or Sun), Moon and Sun, text that keeps WCAG AA contrast.
ParabolaThemePalette zodiacTheme(ZodiacPalette z,
    {required bool dark, required String id, required String name, required String subtitle}) {
  final base = dark ? kCupertinoMidnightPalette : kCupertinoDaylightPalette;
  final hue = HSLColor.fromColor(z.lead.color).hue;
  Color tone(double s, double l) => HSLColor.fromAHSL(1, hue, s, l).toColor();
  final background = dark ? tone(0.32, 0.075) : tone(0.30, 0.965);
  final surface = dark ? tone(0.22, 0.12) : tone(0.20, 0.995);
  final bgs = [background, surface];
  Color accent(PaletteSwatch? s, double target) =>
      fitContrast((s ?? z.lead).color, bgs, target, dark: dark);
  final elements = z.elementColors;
  return base.copyWith(
    id: id,
    name: name,
    subtitle: subtitle,
    isBuiltin: false,
    background: background,
    appBarSurface: background,
    surface: surface,
    surfaceHighlight: dark ? tone(0.20, 0.18) : tone(0.22, 0.91),
    border: dark ? tone(0.18, 0.28) : tone(0.18, 0.80),
    primary: accent(z.lead, 3.0),
    secondary: accent(z.of('moon'), 3.0),
    gold: accent(z.of('sun'), 3.0),
    text: fitContrast(dark ? tone(0.12, 0.95) : tone(0.30, 0.10), bgs, 7.0, dark: dark),
    textMuted: fitContrast(dark ? tone(0.10, 0.72) : tone(0.15, 0.38), bgs, 4.5, dark: dark),
    fireElement: fitContrast(elements['fire']!, bgs, 3.0, dark: dark),
    earthElement: fitContrast(elements['earth']!, bgs, 3.0, dark: dark),
    airElement: fitContrast(elements['air']!, bgs, 3.0, dark: dark),
    waterElement: fitContrast(elements['water']!, bgs, 3.0, dark: dark),
  );
}
