import '../../ffi_bridge.dart';

class PlanetariumBodyFactsData {
  final String name;
  final String symbol;
  final String category;
  final String headline;
  final List<String> astronomyFacts;
  final List<String> astrologyFacts;
  final String observationTip;
  final String kbSlug;

  const PlanetariumBodyFactsData({
    required this.name,
    required this.symbol,
    required this.category,
    required this.headline,
    required this.astronomyFacts,
    required this.astrologyFacts,
    required this.observationTip,
    required this.kbSlug,
  });

  factory PlanetariumBodyFactsData.fromJson(Map<String, dynamic> j) =>
      PlanetariumBodyFactsData(
        name: (j['name'] as String?) ?? 'Body',
        symbol: (j['symbol'] as String?) ?? '✦',
        category: (j['category'] as String?) ?? 'Celestial Body',
        headline: (j['headline'] as String?) ?? '',
        astronomyFacts: ((j['astronomyFacts'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        astrologyFacts: ((j['astrologyFacts'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        observationTip: (j['observationTip'] as String?) ?? '',
        kbSlug: (j['kbSlug'] as String?) ?? '',
      );
}

const Map<String, PlanetariumBodyFactsData> _kFallbackFacts = {
  'sun': PlanetariumBodyFactsData(
    name: 'Sun',
    symbol: '☉',
    category: 'Luminary',
    headline: 'G2V Main-Sequence Star • Solar System Barycentric Anchor',
    astronomyFacts: [
      'Radius: 696,340 km (109× Earth); 99.86% of Solar System mass.',
      'Mean distance: 1.000 AU (8m 19s light travel time); mag −26.7.',
    ],
    astrologyFacts: [
      'Signifies vitality, central purpose, sovereign consciousness & diurnal sect ruler.',
    ],
    observationTip: 'Never view through unfiltered optics; track altitude near twilight.',
    kbSlug: 'kb://planetarium/bodies/sun',
  ),
  'moon': PlanetariumBodyFactsData(
    name: 'Moon',
    symbol: '☽',
    category: 'Luminary',
    headline: 'Earth\'s Natural Satellite • ~29.53-Day Synodic Octants',
    astronomyFacts: [
      'Mean distance: 384,400 km; orbit inclined 5.14° to the ecliptic.',
      'Moves ~13.2° per day across all 12 zodiac signs every month.',
    ],
    astrologyFacts: [
      'Signifies rhythm, memory, instinct, tides & nocturnal sect authority.',
    ],
    observationTip: 'Crater relief along the terminator sharpens at First & Last Quarter.',
    kbSlug: 'kb://planetarium/bodies/moon',
  ),
  'mercury': PlanetariumBodyFactsData(
    name: 'Mercury',
    symbol: '☿',
    category: 'Inner Planet',
    headline: 'Innermost Rocky World • 88-Day Heliocentric Orbit',
    astronomyFacts: [
      'Orbit: 0.387 AU; maximum solar elongation 18°–28°.',
      'Retrogrades ~3 times per year around inferior conjunction.',
    ],
    astrologyFacts: [
      'Signifies articulation, analysis, commerce & crossroads messaging.',
    ],
    observationTip: 'Look low near the eastern dawn or western dusk horizon.',
    kbSlug: 'kb://planetarium/bodies/mercury',
  ),
  'venus': PlanetariumBodyFactsData(
    name: 'Venus',
    symbol: '♀',
    category: 'Inner Planet',
    headline: 'Brightest Planet in Earth\'s Sky • Up to −4.7 Magnitude',
    astronomyFacts: [
      'Orbit: 0.723 AU (224.7 days); exhibits crescent-to-gibbous phases.',
    ],
    astrologyFacts: [
      'Signifies harmony, desire, aesthetic value & cohesive attraction.',
    ],
    observationTip: 'Often shines clearly as an Evening or Morning Star in twilight.',
    kbSlug: 'kb://planetarium/bodies/venus',
  ),
  'mars': PlanetariumBodyFactsData(
    name: 'Mars',
    symbol: '♂',
    category: 'Terrestrial Planet',
    headline: 'Iron-Oxide Red Planet • 687-Day Orbit',
    astronomyFacts: [
      'Orbit: 1.524 AU; brightness ranges from −1.2 to −2.9 at opposition.',
    ],
    astrologyFacts: [
      'Signifies drive, incisive courage, severance & directed assertion.',
    ],
    observationTip: 'Warm copper-orange hue distinguishes Mars from background stars.',
    kbSlug: 'kb://planetarium/bodies/mars',
  ),
  'jupiter': PlanetariumBodyFactsData(
    name: 'Jupiter',
    symbol: '♃',
    category: 'Gas Giant',
    headline: 'Largest Planet in the Solar System • 11.86-Year Sidereal Cycle',
    astronomyFacts: [
      'Equatorial radius: 71,492 km (11.2× Earth); 5.204 AU; orbital period 11.862 years.',
      'Second-brightest planet (up to −2.94 mag) with 4 Galilean moons visible in binoculars.',
      'Forms the ~19.86-year Great Conjunction cycle with Saturn along the Zodiacal Belt.',
    ],
    astrologyFacts: [
      'Greater Benefic: signifies expansion, wisdom, generosity, order & ~11.86-year Jupiter Return.',
      'Ruler of Sagittarius & Pisces; exalted in Cancer.',
    ],
    observationTip:
        'Steady golden-white beacon; 10×50 binoculars resolve Io, Europa, Ganymede & Callisto.',
    kbSlug: 'kb://planetarium/bodies/jupiter',
  ),
  'saturn': PlanetariumBodyFactsData(
    name: 'Saturn',
    symbol: '♄',
    category: 'Ringed Gas Giant',
    headline: '29.46-Year Ringed Chronokrator • Guardian of Time & Structure',
    astronomyFacts: [
      'Orbit: 9.58 AU; 29.457 Julian years; icy ring plane spans >270,000 km.',
    ],
    astrologyFacts: [
      'Signifies discipline, time, boundaries & the ~29.5-year Saturn Return.',
    ],
    observationTip: 'Cream-gold steady glow; small amateur telescopes reveal the rings.',
    kbSlug: 'kb://transits/saturn-return',
  ),
  'uranus': PlanetariumBodyFactsData(
    name: 'Uranus',
    symbol: '♅',
    category: 'Ice Giant',
    headline: '84.0-Year Axial-Tilted Ice Giant',
    astronomyFacts: [
      'Orbit: 19.19 AU; 84.02-year period; axial tilt 97.8°.',
    ],
    astrologyFacts: [
      'Signifies sudden awakening, invention & the ~42-year Uranus Opposition.',
    ],
    observationTip: 'Pale cyan dot at ~+5.7 mag visible in binoculars.',
    kbSlug: 'kb://transits/uranus-opposition',
  ),
  'neptune': PlanetariumBodyFactsData(
    name: 'Neptune',
    symbol: '♆',
    category: 'Ice Giant',
    headline: '164.8-Year Outermost Major Planet at 30.1 AU',
    astronomyFacts: [
      'Orbit: 30.07 AU; 164.8-year orbit; methane-blue telescopic disc (+7.8 mag).',
    ],
    astrologyFacts: [
      'Signifies oceanic imagination, transcendence & dissolution of boundaries.',
    ],
    observationTip: 'Best located in binoculars along the Zodiacal Belt.',
    kbSlug: 'kb://planetarium/bodies/neptune',
  ),
  'pluto': PlanetariumBodyFactsData(
    name: 'Pluto',
    symbol: '♇',
    category: 'Kuiper Belt Dwarf Planet',
    headline: '247.9-Year Inclined Orbit • Deep Metamorphosis',
    astronomyFacts: [
      'Orbit inclined 17.1° to the ecliptic (29.7–49.3 AU).',
    ],
    astrologyFacts: [
      'Signifies tectonic transformation & slow generational cycles.',
    ],
    observationTip: 'Telescopic dwarf planet tracked via DE441 ephemeris.',
    kbSlug: 'kb://cycles/saturn-pluto',
  ),
};

PlanetariumBodyFactsData resolvePlanetariumBodyFacts({
  required String name,
  String? fallbackSubtitle,
}) {
  if (ParabolaBridge.isAvailable) {
    try {
      final raw = ParabolaBridge().getPlanetariumBodyFacts(name);
      if (raw != null) {
        return PlanetariumBodyFactsData.fromJson(raw);
      }
    } catch (_) {}
  }

  final key = name.trim().toLowerCase();
  if (_kFallbackFacts.containsKey(key)) {
    return _kFallbackFacts[key]!;
  }
  final glyph = bodyGlyph(name);
  return PlanetariumBodyFactsData(
    name: name,
    symbol: glyph.isNotEmpty ? glyph : '✦',
    category: 'Celestial Object',
    headline: fallbackSubtitle ?? 'Observed Celestial Target',
    astronomyFacts: const [
      'Tracked via PARABOLA DE441 ephemeris & J2000 stellar precession.',
    ],
    astrologyFacts: const [
      'Tap Knowledgebase or return to Night Sky to inspect chart aspects.',
    ],
    observationTip: 'Center the target inside the AR reticle to maintain live lock.',
    kbSlug: '',
  );
}
