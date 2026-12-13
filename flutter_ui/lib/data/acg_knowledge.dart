import 'package:flutter/material.dart';
import '../theme.dart';
import '../utils/astro_symbols.dart';

const Map<String, Color> kAcgPlanetColors = {
  'Sun': Color(0xFFFFC107),
  'Moon': Color(0xFFE0E6F8),
  'Mercury': Color(0xFF00E5FF),
  'Venus': Color(0xFFFF6EC7),
  'Mars': Color(0xFFFF5252),
  'Jupiter': Color(0xFFAB47BC),
  'Saturn': Color(0xFF90A4AE),
  'Uranus': Color(0xFF18FFFF),
  'Neptune': Color(0xFF536DFE),
  'Pluto': Color(0xFFFF4081),
  'True Node': Color(0xFF00E676),
  'Mean Node': Color(0xFF00E676),
  'North Node': Color(0xFF00E676),
  'Chiron': Color(0xFFFFB74D),
};

const Map<String, String> kAcgPlanetSymbols = kBodyGlyphs;

Color acgColorForPlanet(String planet) =>
    kAcgPlanetColors[planet] ?? AppTheme.secondary;

String acgSymbolForPlanet(String planet) =>
    planet == 'North Node' ? '☊' : bodyGlyph(planet);

class AcgKnowledgeEntry {
  final String topic;
  final String title;
  final String subtitle;
  final String astronomy;
  final String astrology;
  final List<String> keywords;
  final String kbSlug;
  final Color accentColor;
  final double? lat;
  final double? lon;

  const AcgKnowledgeEntry({
    required this.topic,
    required this.title,
    required this.subtitle,
    required this.astronomy,
    required this.astrology,
    required this.keywords,
    required this.kbSlug,
    required this.accentColor,
    this.lat,
    this.lon,
  });
}

/// Knowledgebase topic index prepared for compiled PARABOLA Knowledgebase linking.
const Map<String, String> kAcgKnowledgeCatalog = {
  'kb://acg/concepts/mc-line': 'Midheaven (MC) Meridians & Upper Culmination',
  'kb://acg/concepts/ic-line': 'Imum Coeli (IC) Meridians & Lower Culmination',
  'kb://acg/concepts/asc-line': 'Ascendant (ASC) Eastern Horizon Great Circles',
  'kb://acg/concepts/dsc-line': 'Descendant (DSC) Western Horizon Great Circles',
  'kb://acg/concepts/parans': 'Paranatellonta (Crossings & Latitude Bands)',
  'kb://acg/concepts/zenith': 'Sub-Planetary Zenith & Anti-Zenith (Nadir) Peaks',
  'kb://acg/concepts/orb': 'Angular Orbs & Great-Circle Proximity',
  'kb://acg/concepts/globe-view': 'Orthographic 3D Spherical Projection vs. Flat Equirectangular',
};

class AcgKnowledge {
  static String formatLat(double lat) {
    final hemi = lat >= 0 ? 'N' : 'S';
    return '${lat.abs().toStringAsFixed(2)}°$hemi';
  }

  static String formatLon(double lon) {
    final hemi = lon >= 0 ? 'E' : 'W';
    return '${lon.abs().toStringAsFixed(2)}°$hemi';
  }

  static String _planetSlug(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.contains('sun')) return 'sun';
    if (lower.contains('moon')) return 'moon';
    if (lower.contains('mercury')) return 'mercury';
    if (lower.contains('venus')) return 'venus';
    if (lower.contains('mars')) return 'mars';
    if (lower.contains('jupiter')) return 'jupiter';
    if (lower.contains('saturn')) return 'saturn';
    if (lower.contains('uranus')) return 'uranus';
    if (lower.contains('neptune')) return 'neptune';
    if (lower.contains('pluto')) return 'pluto';
    if (lower.contains('node')) return 'north-node';
    if (lower.contains('chiron')) return 'chiron';
    return 'body';
  }

  static String _canonicalAngle(String angle) {
    switch (angle.trim().toUpperCase()) {
      case 'MC':
      case 'MIDHEAVEN':
        return 'MC';
      case 'IC':
      case 'IMUM COELI':
        return 'IC';
      case 'ASC':
      case 'AC':
      case 'ASCENDANT':
        return 'ASC';
      case 'DSC':
      case 'DC':
      case 'DESCENDANT':
        return 'DSC';
      default:
        return 'MC';
    }
  }

  static (String title, String desc, List<String> keywords) _planetInfo(
      String slug) {
    switch (slug) {
      case 'sun':
        return (
          'Solar Vitality & Identity',
          'Illuminates core vitality, creative authority, visibility, and sovereign self-expression.',
          const ['Vitality', 'Recognition', 'Leadership', 'Purpose'],
        );
      case 'moon':
        return (
          'Lunar Memory, Safety & Rhythm',
          'Heightens emotional attunement, domestic belonging, bodily intuition, and ancestral roots.',
          const ['Belonging', 'Nurturing', 'Intuition', 'Home'],
        );
      case 'mercury':
        return (
          'Mercurial Intellect & Exchange',
          'Accelerates study, speech, writing, commerce, curiosity, and nimble local networking.',
          const ['Communication', 'Writing', 'Study', 'Trade'],
        );
      case 'venus':
        return (
          'Venusian Harmony, Art & Affection',
          'Draws beauty, romance, diplomacy, social ease, artistic patronage, and sensual enjoyment.',
          const ['Romance', 'Artistry', 'Diplomacy', 'Pleasure'],
        );
      case 'mars':
        return (
          'Martial Drive, Courage & Friction',
          'Ignites initiative, physical vigor, decisive competition, courage, and sharp confrontations.',
          const ['Initiative', 'Drive', 'Courage', 'Competition'],
        );
      case 'jupiter':
        return (
          'Jovian Abundance & Wisdom',
          'Expands optimism, teaching, publishing, generous alliances, travel, and timely opportunity.',
          const ['Expansion', 'Fortune', 'Teaching', 'Travel'],
        );
      case 'saturn':
        return (
          'Saturnian Mastery, Structure & Duty',
          'Forges enduring discipline, architectural rigor, sobriety, accountability, and slow mastery.',
          const ['Mastery', 'Structure', 'Endurance', 'Authority'],
        );
      case 'uranus':
        return (
          'Uranian Breakthrough & Awakening',
          'Disrupts stale routines with sudden insights, radical freedom, invention, and restlessness.',
          const ['Breakthrough', 'Freedom', 'Invention', 'Change'],
        );
      case 'neptune':
        return (
          'Neptunian Imagination & Dissolution',
          'Opens mystical sensitivity, poetic dreamscapes, compassion, and porous personal boundaries.',
          const ['Mysticism', 'Compassion', 'Dreaming', 'Cinema'],
        );
      case 'pluto':
        return (
          'Plutonian Depth, Power & Metamorphosis',
          'Exposes hidden power dynamics, taboo truths, psychological alchemy, and irreversible rebirth.',
          const ['Transformation', 'Power', 'Depth', 'Rebirth'],
        );
      case 'north-node':
        return (
          'Nodal Destiny & Collective Pull',
          'Highlights unfamiliar growth edges, karmic milestones, and fateful encounters with the era.',
          const ['Destiny', 'Growth Edge', 'Synchronicity', 'Direction'],
        );
      case 'chiron':
        return (
          'Chironic Wound & Mentorship',
          'Brings tender vulnerability into focus alongside hard-won wisdom, healing, and teaching.',
          const ['Healing', 'Vulnerability', 'Mentorship', 'Craft'],
        );
      default:
        return (
          'Planetary Resonance',
          'Amplifies this celestial body along the local meridian or horizon.',
          const ['Angularity', 'Resonance'],
        );
    }
  }

  static (String name, String geom, String arena) _angleInfo(String angle) {
    switch (_canonicalAngle(angle)) {
      case 'MC':
        return (
          'Midheaven (MC)',
          'Upper culmination meridian (H = 0°) where the body reaches highest altitude due south/north.',
          'Public vocation, reputation, worldly ambition, external recognition, and life direction.',
        );
      case 'IC':
        return (
          'Imum Coeli (IC)',
          'Lower culmination anti-meridian opposite the MC (H = 180°) transiting deepest beneath Earth.',
          'Private sanctuary, home, family lineage, psychological foundations, and inner restoration.',
        );
      case 'ASC':
        return (
          'Ascendant (ASC)',
          'Eastern horizon great-circle arc (altitude = 0°, sin H < 0) where the body rises.',
          'Immediate embodiment, first impressions, physical vitality, solo initiative, and direct outlook.',
        );
      default:
        return (
          'Descendant (DSC)',
          'Western horizon great-circle arc (altitude = 0°, sin H > 0) where the body sets.',
          'One-to-one partnerships, lovers, collaborators, projection, clients, and open negotiations.',
        );
    }
  }

  static const Map<String, (String sub, String desc)> _lineTable = {
    'sun:MC': ('Solar Peak & Public Calling', 'Places you center-stage professionally; leadership, awards, and unmistakable identity thrive here.'),
    'sun:IC': ('Radiance of Home & Heritage', 'Strengthens confidence from the inside out; a warm place to build a homestead or trace roots.'),
    'sun:ASC': ('Vital Presence & Authentic Start', 'Boosts physical charisma and clear self-determination; others immediately register your presence.'),
    'sun:DSC': ('Shining Through Allies & Partners', 'Attracts luminous, strong-willed partners and vibrant public mirror relationships.'),
    'moon:MC': ('Public Caretaker & Emotional Echo', 'Connects vocation with public mood, hospitality, caregiving, or deeply felt creative work.'),
    'moon:IC': ('Heartland & Deep Belonging', 'Classic nesting line; heightens nostalgia, domestic comfort, and intuitive security.'),
    'moon:ASC': ('Empathy on the Sleeve', 'Makes feelings visible in demeanor; sharpens gut instincts, mood sensitivity, and receptivity.'),
    'moon:DSC': ('Bonding Through Intimacy & Care', 'Draws nurturing or fluctuating partnerships built on emotional closeness and shared domestic life.'),
    'mercury:MC': ('Voice, Letters & Intellectual Craft', 'Ideal for journalism, teaching, software architecture, speeches, and visible analytical reputation.'),
    'mercury:IC': ('Thoughtful Study & Family Dialogue', 'Turns private life into a library or workshop; active local errands and reflective journaling.'),
    'mercury:ASC': ('Quick Wit & Agile Perception', 'Accelerates learning, languages, conversations, and restlessness for new ideas.'),
    'mercury:DSC': ('Dialogue, Contracts & Clever Mirrors', 'Attracts talkative collaborators, students, editors, and lively intellectual sparring.'),
    'venus:MC': ('Grace, Taste & Social Applause', 'Smooths career ascent via charm, aesthetics, design, music, diplomacy, and likability.'),
    'venus:IC': ('Sanctuary of Beauty & Ease', 'Favors beautifying home spaces, serene domestic affection, and unhurried enjoyment.'),
    'venus:ASC': ('Magnetism, Charm & Aesthetics', 'Refines personal style and draws warm welcomes, romance, and artistic appreciation.'),
    'venus:DSC': ('Partnership Sweetness & Harmony', 'Prime line for romance, marriage, collaborative art, and mutually gracious agreements.'),
    'mars:MC': ('Bold Ambition & Competitive Edge', 'Propels decisive career breakthroughs and physical stamina; watch for impatience with superiors.'),
    'mars:IC': ('Restless Foundations & Assertion', 'Stirs fierce protective instincts, renovations, or heat in domestic spaces; requires active outlet.'),
    'mars:ASC': ('Warrior Vitality & First Strike', 'Fuels athletics, courage, solo entrepreneurship, and direct confrontation without hesitation.'),
    'mars:DSC': ('Passion, Sparring & Sparks', 'Magnifies sexual magnetism and fierce rivals alike; relationships demand honesty and clear boundaries.'),
    'jupiter:MC': ('Good Fortune & Expansive Standing', 'Traditional success line for prestige, publishing, broad patronage, law, and generous mentors.'),
    'jupiter:IC': ('Abundant Hearth & Spacious Roots', 'Supports spacious homes, family luck, optimism in private life, and welcoming hospitality.'),
    'jupiter:ASC': ('Big Horizons & Cheerful Buoyancy', 'Broadens worldview, confidence, physical vigor, and fortunate timing on new ventures.'),
    'jupiter:DSC': ('Generous Allies & Fortunate Unions', 'Brings optimistic mentors, beneficial partners, international ties, and shared growth.'),
    'saturn:MC': ('Gravitas, Responsibility & Legacy', 'Rewards rigorous effort with lasting stature, though shortcuts are tested; demanding career focus.'),
    'saturn:IC': ('Anchor, Solitude & Foundation Stone', 'Calls for serious domestic duty, mature pacing, and laying durable long-term roots.'),
    'saturn:ASC': ('Stoic Self-Discipline & Craft', 'Heightens self-reliance, realism, and austere poise; loneliness lifts when dedicated to craft.'),
    'saturn:DSC': ('Tested Commitments & Loyal Bonds', 'Filters relationships toward enduring maturity, formal contracts, and sober mutual duty.'),
    'uranus:MC': ('Sudden Pivot & Rebel Genius', 'Sparks unconventional career reinventions, tech innovation, and refusal of rigid hierarchies.'),
    'uranus:IC': ('Unsettled Roots & Electric Home', 'Frequent moves, unconventional household setups, or liberating breaks from family patterns.'),
    'uranus:ASC': ('Radical Originality & Quicksilver', 'Magnetizes eccentric circles, abrupt awakenings, and fierce allegiance to personal autonomy.'),
    'uranus:DSC': ('Lightning Attraction & Open Ties', 'Draws brilliant, unpredictable companions who resist conventional script and demand space.'),
    'neptune:MC': ('Visionary Aura & Calling Beyond Ego', 'Supports film, music, philanthropy, and spiritual leadership; clarify practical agreements carefully.'),
    'neptune:IC': ('Mystic Retreat Near Water', 'Draws near coastlines, studios, or quiet contemplation; guard against domestic escapism.'),
    'neptune:ASC': ('Porous Sensitivity & Poetic Haze', 'Deepens imagination, glamour, and subtle empathy; prioritize grounding habits and sleep.'),
    'neptune:DSC': ('Soulful Devotion & Idealization', 'Creates enchanting or elusive bonds; discern genuine empathy from rose-tinted projection.'),
    'pluto:MC': ('Uncompromising Power & Reinvention', 'Confronts authority structures directly; fuels deep research, crisis leadership, and total reinvention.'),
    'pluto:IC': ('Excavation of Roots & Deep Regeneration', 'Stirs intense psychological clearing around home, ancestry, and hidden emotional bedrock.'),
    'pluto:ASC': ('Magnetic Intensity & Rebirth', 'Strips away superficial personas; demands total authenticity and personal transformation.'),
    'pluto:DSC': ('Fateful Bonds & Power Mirrors', 'Attracts transformative, intense relationships that reveal shadow and demand mutual honesty.'),
    'north-node:MC': ('Vocation Aligned with the Future', 'Opens timely public doors where personal gifts meet collective cultural currents.'),
    'north-node:IC': ('Karmic Homecoming & Lineage Growth', 'Reshapes private foundations toward the life path you are growing into.'),
    'north-node:ASC': ('Magnetic Synchronicities in Person', 'Serendipitous meetings and physical presence keep nudging you forward onto your path.'),
    'north-node:DSC': ('Fateful Encounters & Key Allies', 'Significant partners and teachers tend to appear right when your path turns a corner.'),
  };

  static AcgKnowledgeEntry explainLine(
    String planet,
    String angle, {
    double? lat,
    double? lon,
  }) {
    final slug = _planetSlug(planet);
    final code = _canonicalAngle(angle);
    final sym = acgSymbolForPlanet(planet);
    final color = acgColorForPlanet(planet);
    final (archTitle, archDesc, kws) = _planetInfo(slug);
    final (angleName, geom, arena) = _angleInfo(code);
    final specific = _lineTable['$slug:$code'];

    return AcgKnowledgeEntry(
      topic: 'line',
      title: '$sym $planet $code — $angleName',
      subtitle: specific?.$1 ?? archTitle,
      astronomy: geom,
      astrology: specific != null ? '${specific.$2} Arena: $arena' : '$archDesc Arena: $arena',
      keywords: kws,
      kbSlug: 'kb://acg/lines/$slug-${code.toLowerCase()}',
      accentColor: color,
      lat: lat,
      lon: lon,
    );
  }

  static AcgKnowledgeEntry explainParan(
    String planetA,
    String angleA,
    String planetB,
    String angleB,
    double lat, {
    double? lon,
    String? nearestCity,
    String? country,
    double? distanceKm,
    List<String> majorCities = const [],
  }) {
    final slugA = _planetSlug(planetA);
    final slugB = _planetSlug(planetB);
    final aa = _canonicalAngle(angleA);
    final ab = _canonicalAngle(angleB);
    final (_, _, kwsA) = _planetInfo(slugA);
    final (_, _, kwsB) = _planetInfo(slugB);
    final (_, _, arenaA) = _angleInfo(aa);
    final (_, _, arenaB) = _angleInfo(ab);
    final latStr = formatLat(lat);
    final nearStr = (nearestCity != null && nearestCity.isNotEmpty)
        ? ' • near $nearestCity${country != null && country.isNotEmpty ? ", $country" : ""}'
            '${distanceKm != null ? " (${distanceKm.toStringAsFixed(0)} km)" : ""}'
        : '';
    final bandStr = majorCities.isEmpty ? '' : ' Latitude band cities: ${majorCities.join(", ")}.';

    return AcgKnowledgeEntry(
      topic: 'paran',
      title:
          '${acgSymbolForPlanet(planetA)} $planetA $aa × ${acgSymbolForPlanet(planetB)} $planetB $ab Paran',
      subtitle: 'Crossing at $latStr$nearStr',
      astronomy:
          'Along $latStr, Earth’s daily rotation carries every city through $planetA $aa and $planetB $ab within the same sidereal cycle. The dashed latitude parallel shows the full east-west paran belt.',
      astrology:
          'Fuses $planetA ($arenaA) with $planetB ($arenaB). Expect both themes to interlock anywhere near $latStr.$bandStr',
      keywords: [...kwsA.take(2), ...kwsB.take(2), latStr],
      kbSlug: 'kb://acg/concepts/parans',
      accentColor: acgColorForPlanet(planetA),
      lat: lat,
      lon: lon,
    );
  }

  static AcgKnowledgeEntry explainZenith(
    String planet,
    double lat,
    double lon, {
    bool isNadir = false,
  }) {
    final slug = _planetSlug(planet);
    final sym = acgSymbolForPlanet(planet);
    final (archTitle, archDesc, kws) = _planetInfo(slug);
    return AcgKnowledgeEntry(
      topic: isNadir ? 'nadir' : 'zenith',
      title: '$sym $planet ${isNadir ? "Nadir (IC Peak)" : "Zenith (Overhead)"}',
      subtitle: '$archTitle • ${formatLat(lat)}, ${formatLon(lon)}',
      astronomy: isNadir
          ? 'Situated along $planet IC at latitude −δ, directly beneath Earth at -90° nadir.'
          : 'Sub-planetary zenith along $planet MC where declination equals latitude (φ = δ, altitude = 90° straight overhead).',
      astrology:
          '$archDesc Focuses the ${isNadir ? "IC inward sanctuary" : "MC public meridian"} expression intensely within ~70–250 miles.',
      keywords: [...kws.take(3), isNadir ? 'Nadir' : 'Zenith'],
      kbSlug: 'kb://acg/concepts/zenith',
      accentColor: acgColorForPlanet(planet),
      lat: lat,
      lon: lon,
    );
  }

  static AcgKnowledgeEntry explainCityHit(Map<String, dynamic> city) {
    final planet = city['planet']?.toString() ?? 'Sun';
    final angle = city['angle']?.toString() ?? 'MC';
    final name = city['city']?.toString() ?? '';
    final admin1 = city['admin1']?.toString() ?? '';
    final cc = city['country']?.toString() ?? '';
    final orb = (city['orbDeg'] as num?)?.toDouble() ?? 0.0;
    final distKm = (city['distanceKm'] as num?)?.toDouble() ?? 0.0;
    final pop = (city['population'] as num?)?.toInt() ?? 0;
    final lat = (city['lat'] as num?)?.toDouble();
    final lon = (city['lon'] as num?)?.toDouble();
    final lineInfo = explainLine(planet, angle);
    final place = [
      name,
      if (admin1.isNotEmpty) admin1,
      if (cc.isNotEmpty) cc,
    ].join(', ');

    return AcgKnowledgeEntry(
      topic: 'city',
      title: '$place — ${acgSymbolForPlanet(planet)} $planet $angle',
      subtitle:
          'Orb ${orb.toStringAsFixed(2)}° (~${distKm.toStringAsFixed(0)} km)${pop > 0 ? " • Pop $pop" : ""}',
      astronomy:
          'This city sits ${orb.toStringAsFixed(2)}° (${distKm.toStringAsFixed(0)} km) from the exact spherical $planet $angle locus. ${lineInfo.astronomy}',
      astrology: lineInfo.astrology,
      keywords: [...lineInfo.keywords.take(3), '${orb.toStringAsFixed(1)}° Orb'],
      kbSlug: lineInfo.kbSlug,
      accentColor: lineInfo.accentColor,
      lat: lat,
      lon: lon,
    );
  }

  static AcgKnowledgeEntry explainNatal(double lat, double lon) {
    return AcgKnowledgeEntry(
      topic: 'natal',
      title: '★ Birth Reference Location',
      subtitle: '${formatLat(lat)}, ${formatLon(lon)}',
      astronomy:
          'Geographic origin from which your natal house cusps, Ascendant, and Midheaven were calculated.',
      astrology:
          'Relocating toward planetary MC/IC/ASC/DSC lines shifts local angular emphasis while keeping your natal planetary aspects constant.',
      keywords: const ['Birthplace', 'Relocation Reference', 'Anchor'],
      kbSlug: 'kb://acg/concepts/orb',
      accentColor: AppTheme.secondary,
      lat: lat,
      lon: lon,
    );
  }

  static AcgKnowledgeEntry explainConcept(String key) {
    switch (key.trim().toUpperCase()) {
      case 'MC':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: 'Midheaven (MC) Filter',
          subtitle: 'Upper Culmination Meridians',
          astronomy: 'Constant-longitude lines where bodies pass highest due south/north.',
          astrology: 'Highlights career visibility, mastery, authority, and public reputation.',
          keywords: const ['Vocation', 'Visibility', 'Meridian'],
          kbSlug: 'kb://acg/concepts/mc-line',
          accentColor: AppTheme.primary,
        );
      case 'IC':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: 'Imum Coeli (IC) Filter',
          subtitle: 'Lower Culmination Meridians',
          astronomy: 'Anti-meridian opposite the MC (hour angle 180°).',
          astrology: 'Highlights home, sanctuary, family lineage, and psychological bedrock.',
          keywords: const ['Home', 'Roots', 'Sanctuary'],
          kbSlug: 'kb://acg/concepts/ic-line',
          accentColor: AppTheme.primary,
        );
      case 'ASC':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: 'Ascendant (ASC) Filter',
          subtitle: 'Eastern Rising Horizon Arcs',
          astronomy: 'Half of the diurnal horizon great circle where bodies physically rise.',
          astrology: 'Colors personal style, health, drive, and direct initiative.',
          keywords: const ['Embodiment', 'Horizon', 'Initiative'],
          kbSlug: 'kb://acg/concepts/asc-line',
          accentColor: AppTheme.secondary,
        );
      case 'DSC':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: 'Descendant (DSC) Filter',
          subtitle: 'Western Setting Horizon Arcs',
          astronomy: 'Western half of the diurnal horizon great circle where bodies set.',
          astrology: 'Highlights partners, allies, collaborations, and projected qualities.',
          keywords: const ['Partnership', 'Mirrors', 'Union'],
          kbSlug: 'kb://acg/concepts/dsc-line',
          accentColor: AppTheme.secondary,
        );
      case 'ORB':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: 'Angular Orb Slider (1° – 10°)',
          subtitle: 'Great-Circle City Matching Radius',
          astronomy: '1° of spherical arc equals ~111 km (69 miles) at Earth’s surface.',
          astrology: '0°–2° is intense; 3°–5° is classic operational ACG orb; >6° is diffuse.',
          keywords: const ['Orb', '1° ≈ 111 km', 'Proximity'],
          kbSlug: 'kb://acg/concepts/orb',
          accentColor: AppTheme.secondary,
        );
      case 'GLOBE3D':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: '3D Orthographic Vector Globe',
          subtitle: 'True Spherical Distortion-Free View',
          astronomy: 'Orthographic projection preserves true polar symmetry, horizon curves, and antipodal parans.',
          astrology: 'Drag to spin Earth effortlessly, scroll/pinch to zoom, and click any curve, zenith, or crossing.',
          keywords: const ['3D Globe', 'Drag to Spin', 'Zero Polar Distortion'],
          kbSlug: 'kb://acg/concepts/globe-view',
          accentColor: AppTheme.secondary,
        );
      case 'FLAT2D':
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: '2D Equirectangular World Map',
          subtitle: 'Global Simultaneous Overview',
          astronomy: 'Shows all -180° to +180° longitudes simultaneously across latitude parallels.',
          astrology: 'Ideal for scanning full latitude bands along a Paran or comparing eastern/western hemispheres.',
          keywords: const ['Equirectangular', 'Latitude Bands', 'Global Scan'],
          kbSlug: 'kb://acg/concepts/globe-view',
          accentColor: AppTheme.primary,
        );
      case 'PARANS':
      default:
        return AcgKnowledgeEntry(
          topic: 'concept',
          title: 'Spherical Parans (Paranatellonta)',
          subtitle: 'Where Two Planetary Lines Cross',
          astronomy: 'Exact great-circle intersections between Meridian and Horizon curves at altitude 0°.',
          astrology: 'Activates an entire latitude belt (±2°) around Earth with the blended energy of both bodies.',
          keywords: const ['Crossings', 'Latitude Band', 'Synthesis'],
          kbSlug: 'kb://acg/concepts/parans',
          accentColor: AppTheme.secondary,
        );
    }
  }
}
