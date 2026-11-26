import '../widgets/nakshatra_pictograms.dart';

class ZodiacSignKbMeta {
  final int index;
  final String name;
  final String slug;
  final String glyph;
  final String sanskritName;
  final String element;
  final String modality;
  final String polarity;
  final String traditionalRuler;
  final String? modernRuler;
  final String exaltation;
  final String detriment;
  final String fall;
  final String dayTriplicity;
  final String nightTriplicity;
  final String partTriplicity;
  final String overview;
  final String astronomyNote;
  final String imageAsset;
  final String imageUrl;
  final String plateTitle;

  const ZodiacSignKbMeta({
    required this.index,
    required this.name,
    required this.slug,
    required this.glyph,
    required this.sanskritName,
    required this.element,
    required this.modality,
    required this.polarity,
    required this.traditionalRuler,
    this.modernRuler,
    required this.exaltation,
    required this.detriment,
    required this.fall,
    required this.dayTriplicity,
    required this.nightTriplicity,
    required this.partTriplicity,
    required this.overview,
    required this.astronomyNote,
    required this.imageAsset,
    required this.imageUrl,
    required this.plateTitle,
  });

  String get slugUri => 'kb://signs/$slug';
  String get oppositeSlugUri => 'kb://signs/${kZodiacSignKbCatalog[(index + 6) % 12].slug}';
}

class DecanKbInfo {
  final int globalIndex; // 0..35
  final int signIndex; // 0..11
  final int decan1to3; // 1..3
  final String chaldeanRuler;
  final ZodiacSignKbMeta d3Sign;

  const DecanKbInfo({
    required this.globalIndex,
    required this.signIndex,
    required this.decan1to3,
    required this.chaldeanRuler,
    required this.d3Sign,
  });

  ZodiacSignKbMeta get sign => kZodiacSignKbCatalog[signIndex];
  String get roman => const ['I', 'II', 'III'][decan1to3 - 1];
  int get startDeg => (decan1to3 - 1) * 10;
  int get endDeg => startDeg + 10;
  int get absStartDeg => globalIndex * 10;
  int get absEndDeg => absStartDeg + 10;
  String get slugUri => 'kb://decans/${sign.slug}-$decan1to3';
}

class NakshatraKbMeta {
  final int index;
  final String name;
  final String slug;
  final String shortCode;
  final String lord;
  final int vimshottariYears;
  final String symbolName;
  final String deity;
  final String gana;
  final String yogatra;
  final String shakti;
  final String interpretation;

  const NakshatraKbMeta({
    required this.index,
    required this.name,
    required this.slug,
    required this.shortCode,
    required this.lord,
    required this.vimshottariYears,
    required this.symbolName,
    required this.deity,
    required this.gana,
    required this.yogatra,
    required this.shakti,
    required this.interpretation,
  });

  String get slugUri => 'kb://nakshatras/$slug';
  String get spanLabel => nakshatraSpanLabel(index);
}

const List<String> kChaldeanFaceOrder = [
  'Mars',
  'Sun',
  'Venus',
  'Mercury',
  'Moon',
  'Saturn',
  'Jupiter',
];

const List<String> kChaldeanFaceGlyphs = [
  '♂',
  '☉',
  '♀',
  '☿',
  '☽',
  '♄',
  '♃',
];

const List<ZodiacSignKbMeta> kZodiacSignKbCatalog = [
  ZodiacSignKbMeta(
    index: 0,
    name: 'Aries',
    slug: 'aries',
    glyph: '♈',
    sanskritName: 'Mesha',
    element: 'Fire',
    modality: 'Cardinal (Chara)',
    polarity: 'Masculine / Diurnal',
    traditionalRuler: 'Mars',
    exaltation: 'Sun (19° Aries / 10° Vedic)',
    detriment: 'Venus',
    fall: 'Saturn (21° Aries / 20° Vedic)',
    dayTriplicity: 'Sun',
    nightTriplicity: 'Jupiter',
    partTriplicity: 'Saturn',
    overview:
        'Initiatory equinoctial fire sign governed by Mars: direct action, pioneering separation from inertia, courage under uncertainty, and Decans ordered by Mars, Sun, and Venus.',
    astronomyNote:
        'Occupies 0°–30° ecliptic longitude starting at the March vernal equinoctial point in tropical coordinates (Sidereal Mesha aligns near ζ Piscium / Revati-Ashwini junction).',
    imageAsset: 'assets/knowledge/sabian/aries.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Aries_and_Musca_Borealis.jpg',
    plateTitle: 'Aries & Musca Borealis',
  ),
  ZodiacSignKbMeta(
    index: 1,
    name: 'Taurus',
    slug: 'taurus',
    glyph: '♉',
    sanskritName: 'Vrishabha',
    element: 'Earth',
    modality: 'Fixed (Sthira)',
    polarity: 'Feminine / Nocturnal',
    traditionalRuler: 'Venus',
    exaltation: 'Moon (3° Taurus)',
    detriment: 'Mars',
    fall: 'None (Trad.) / Uranus (Mod.)',
    dayTriplicity: 'Venus',
    nightTriplicity: 'Moon',
    partTriplicity: 'Mars',
    overview:
        'Fixed vernal earth sign governed by Venus and exalting the Moon: sensual stewardship, durable construction, rhythmic endurance, and fertile embodiment.',
    astronomyNote:
        'Occupies 30°–60° ecliptic longitude. Its stellar backdrop features the Hyades cluster, Aldebaran (α Tauri), and the Pleiades open cluster (η Tauri / Krittika).',
    imageAsset: 'assets/knowledge/sabian/taurus.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Taurus.jpg',
    plateTitle: 'Taurus',
  ),
  ZodiacSignKbMeta(
    index: 2,
    name: 'Gemini',
    slug: 'gemini',
    glyph: '♊',
    sanskritName: 'Mithuna',
    element: 'Air',
    modality: 'Mutable (Dvisvabhava)',
    polarity: 'Masculine / Diurnal',
    traditionalRuler: 'Mercury',
    exaltation: 'North Node / Rahu (Trad. Vedic 20°)',
    detriment: 'Jupiter',
    fall: 'South Node / Ketu (Trad. Vedic)',
    dayTriplicity: 'Saturn',
    nightTriplicity: 'Mercury',
    partTriplicity: 'Jupiter',
    overview:
        'Double-bodied spring air sign governed by Mercury: articulation, comparative symmetry, translation between viewpoints, and nimble pattern synthesis.',
    astronomyNote:
        'Occupies 60°–90° ecliptic longitude terminating at the northern summer solstice (90° = 0° Cancer). Hosts the galactic anticenter region.',
    imageAsset: 'assets/knowledge/sabian/gemini.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Gemini.jpg',
    plateTitle: 'Gemini',
  ),
  ZodiacSignKbMeta(
    index: 3,
    name: 'Cancer',
    slug: 'cancer',
    glyph: '♋',
    sanskritName: 'Karka',
    element: 'Water',
    modality: 'Cardinal (Chara)',
    polarity: 'Feminine / Nocturnal',
    traditionalRuler: 'Moon',
    exaltation: 'Jupiter (15° Cancer / 5° Vedic)',
    detriment: 'Saturn',
    fall: 'Mars (28° Cancer)',
    dayTriplicity: 'Venus',
    nightTriplicity: 'Mars',
    partTriplicity: 'Moon',
    overview:
        'Solstitial cardinal water sign ruled by the Moon and exalting Jupiter: protective containment, ancestral continuity, tidal attunement, and nurturing shelter.',
    astronomyNote:
        'Begins at 90° ecliptic longitude (summer solstice in the Northern Hemisphere) and spans 90°–120°. Contains the Beehive Cluster (M44 / Pushya).',
    imageAsset: 'assets/knowledge/sabian/cancer.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Cancer.jpg',
    plateTitle: 'Cancer',
  ),
  ZodiacSignKbMeta(
    index: 4,
    name: 'Leo',
    slug: 'leo',
    glyph: '♌',
    sanskritName: 'Simha',
    element: 'Fire',
    modality: 'Fixed (Sthira)',
    polarity: 'Masculine / Diurnal',
    traditionalRuler: 'Sun',
    exaltation: 'None (Trad.)',
    detriment: 'Saturn (Trad.), Uranus (Mod.)',
    fall: 'None (Trad.)',
    dayTriplicity: 'Sun',
    nightTriplicity: 'Jupiter',
    partTriplicity: 'Saturn',
    overview:
        'Fixed high-summer fire sign ruled by the Sun: central radiance, creative sovereignty, magnanimous leadership, and warm self-authenticity.',
    astronomyNote:
        'Spans 120°–150° ecliptic longitude, anchored visually in sidereal sky by the royal star Regulus (α Leonis / Magha).',
    imageAsset: 'assets/knowledge/sabian/leo.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Leo_Major_and_Leo_Minor.jpg',
    plateTitle: 'Leo Major & Leo Minor',
  ),
  ZodiacSignKbMeta(
    index: 5,
    name: 'Virgo',
    slug: 'virgo',
    glyph: '♍',
    sanskritName: 'Kanya',
    element: 'Earth',
    modality: 'Mutable (Dvisvabhava)',
    polarity: 'Feminine / Nocturnal',
    traditionalRuler: 'Mercury',
    exaltation: 'Mercury (15° Virgo)',
    detriment: 'Jupiter, Neptune (Mod.)',
    fall: 'Venus (27° Virgo)',
    dayTriplicity: 'Venus',
    nightTriplicity: 'Moon',
    partTriplicity: 'Mars',
    overview:
        'Double-bodied late-summer earth sign where Mercury rules both domicile and exaltation: discernment, diagnostic craft, refinement, and orderly service.',
    astronomyNote:
        'Spans 150°–180° ecliptic longitude leading into the September equinox (180° = 0° Libra). Home to bright star Spica (α Virginis / Chitra).',
    imageAsset: 'assets/knowledge/sabian/virgo.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Virgo.jpg',
    plateTitle: 'Virgo',
  ),
  ZodiacSignKbMeta(
    index: 6,
    name: 'Libra',
    slug: 'libra',
    glyph: '♎',
    sanskritName: 'Tula',
    element: 'Air',
    modality: 'Cardinal (Chara)',
    polarity: 'Masculine / Diurnal',
    traditionalRuler: 'Venus',
    exaltation: 'Saturn (21° Libra / 20° Vedic)',
    detriment: 'Mars',
    fall: 'Sun (19° Libra / 10° Vedic)',
    dayTriplicity: 'Saturn',
    nightTriplicity: 'Mercury',
    partTriplicity: 'Jupiter',
    overview:
        'Equinoctial cardinal air sign governed by Venus and exalting Saturn: contractual equilibrium, aesthetic proportion, diplomacy, and structured reciprocity.',
    astronomyNote:
        'Begins at 180° ecliptic longitude (September equinox in tropical coordinates) and spans 180°–210°.',
    imageAsset: 'assets/knowledge/sabian/libra.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Libra.jpg',
    plateTitle: 'Libra',
  ),
  ZodiacSignKbMeta(
    index: 7,
    name: 'Scorpio',
    slug: 'scorpio',
    glyph: '♏',
    sanskritName: 'Vrishchika',
    element: 'Water',
    modality: 'Fixed (Sthira)',
    polarity: 'Feminine / Nocturnal',
    traditionalRuler: 'Mars',
    modernRuler: 'Pluto',
    exaltation: 'None (Trad.) / Ketu (Vedic var.)',
    detriment: 'Venus',
    fall: 'Moon (3° Scorpio)',
    dayTriplicity: 'Venus',
    nightTriplicity: 'Mars',
    partTriplicity: 'Moon',
    overview:
        'Fixed autumn water sign governed traditionally by Mars (with Pluto as modern co-ruler): depth investigation, alchemical intensity, strategic focus, and resilient bond-forming.',
    astronomyNote:
        'Spans 210°–240° ecliptic longitude. Passes through the southern Milky Way near red supergiant Antares (α Scorpii / Jyeshtha).',
    imageAsset: 'assets/knowledge/sabian/scorpio.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Scorpio.jpg',
    plateTitle: 'Scorpio',
  ),
  ZodiacSignKbMeta(
    index: 8,
    name: 'Sagittarius',
    slug: 'sagittarius',
    glyph: '♐',
    sanskritName: 'Dhanu',
    element: 'Fire',
    modality: 'Mutable (Dvisvabhava)',
    polarity: 'Masculine / Diurnal',
    traditionalRuler: 'Jupiter',
    exaltation: 'South Node / Ketu (Vedic)',
    detriment: 'Mercury',
    fall: 'North Node / Rahu (Vedic)',
    dayTriplicity: 'Sun',
    nightTriplicity: 'Jupiter',
    partTriplicity: 'Saturn',
    overview:
        'Double-bodied fire sign ruled by Jupiter: cosmological horizon-seeking, synthesis of law and philosophy, long-range navigation, and optimistic teaching.',
    astronomyNote:
        'Spans 240°–270° ecliptic longitude leading to the December winter solstice and sweeping across Sagittarius A* (Galactic Center at ~27° tropical Sagittarius).',
    imageAsset: 'assets/knowledge/sabian/sagittarius.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Sagittarius_and_Corona_Australis,_Microscopium,_and_Telescopium.png',
    plateTitle: 'Sagittarius, Corona Australis & Telescopium',
  ),
  ZodiacSignKbMeta(
    index: 9,
    name: 'Capricorn',
    slug: 'capricorn',
    glyph: '♑',
    sanskritName: 'Makara',
    element: 'Earth',
    modality: 'Cardinal (Chara)',
    polarity: 'Feminine / Nocturnal',
    traditionalRuler: 'Saturn',
    exaltation: 'Mars (28° Capricorn)',
    detriment: 'Moon',
    fall: 'Jupiter (15° Capricorn / 5° Vedic)',
    dayTriplicity: 'Venus',
    nightTriplicity: 'Moon',
    partTriplicity: 'Mars',
    overview:
        'Solstitial cardinal earth sign governed by Saturn and exalting Mars: institutional architecture, disciplined climbing, strategic austerity, and long-horizon mastery.',
    astronomyNote:
        'Begins at 270° ecliptic longitude (Tropic of Capricorn / December solstice in tropical coordinates) and spans 270°–300°.',
    imageAsset: 'assets/knowledge/sabian/capricorn.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Capricornus.jpg',
    plateTitle: 'Capricornus',
  ),
  ZodiacSignKbMeta(
    index: 10,
    name: 'Aquarius',
    slug: 'aquarius',
    glyph: '♒',
    sanskritName: 'Kumbha',
    element: 'Air',
    modality: 'Fixed (Sthira)',
    polarity: 'Masculine / Diurnal',
    traditionalRuler: 'Saturn',
    modernRuler: 'Uranus',
    exaltation: 'None (Trad.)',
    detriment: 'Sun',
    fall: 'None (Trad.)',
    dayTriplicity: 'Saturn',
    nightTriplicity: 'Mercury',
    partTriplicity: 'Jupiter',
    overview:
        'Fixed winter air sign governed traditionally by Saturn (with Uranus as modern co-ruler): systemic distributive vision, civic networks, objective reform, and shared commons.',
    astronomyNote:
        'Spans 300°–330° ecliptic longitude across a region rich in ancient water constellations (Aquarius / Shatabhisha / Dhanishtha).',
    imageAsset: 'assets/knowledge/sabian/aquarius.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Aquarius,_Piscis_Australis_%26_Ballon_Aerostatique.jpg',
    plateTitle: 'Aquarius & Piscis Australis',
  ),
  ZodiacSignKbMeta(
    index: 11,
    name: 'Pisces',
    slug: 'pisces',
    glyph: '♓',
    sanskritName: 'Meena',
    element: 'Water',
    modality: 'Mutable (Dvisvabhava)',
    polarity: 'Feminine / Nocturnal',
    traditionalRuler: 'Jupiter',
    modernRuler: 'Neptune',
    exaltation: 'Venus (27° Pisces)',
    detriment: 'Mercury',
    fall: 'Mercury (15° Pisces)',
    dayTriplicity: 'Venus',
    nightTriplicity: 'Mars',
    partTriplicity: 'Moon',
    overview:
        'Double-bodied water sign governed traditionally by Jupiter (modern Neptune) and exalting Venus: oceanic boundary dissolution, poetic compassion, synthesis, and release before Aries renewal.',
    astronomyNote:
        'Spans the final 30° of the ecliptic (330°–360°), returning full circle to the vernal equinoctial point at 0° Aries.',
    imageAsset: 'assets/knowledge/sabian/pisces.jpg',
    imageUrl:
        'https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Pisces.jpg',
    plateTitle: 'Pisces',
  ),
];

const List<NakshatraKbMeta> kNakshatraKbCatalog = [
  NakshatraKbMeta(
    index: 0, name: 'Ashwini', slug: 'ashwini', shortCode: 'Asw', lord: 'Ketu', vimshottariYears: 7,
    symbolName: 'Horse Head', deity: 'Ashwini Kumaras (Divine Physicians)', gana: 'Deva',
    yogatra: 'β / γ Arietis (Sheratan / Mesarthim)', shakti: 'Śīghravyāpanī (Shighravyapani — Swift healing & initiation)',
    interpretation: 'First lunar mansion at the sidereal zero point (0°00′–13°20′ Mesha): rapid remedies, spontaneous departures, vital renewal, and swift emergency action.',
  ),
  NakshatraKbMeta(
    index: 1, name: 'Bharani', slug: 'bharani', shortCode: 'Bha', lord: 'Venus', vimshottariYears: 20,
    symbolName: 'Vessel / Yoni', deity: 'Yama (Lord of Restraint & Dharma)', gana: 'Manushya',
    yogatra: '35 / 39 / 41 Arietis (Musca Borealis)', shakti: 'Apabharani (Bearing & cleansing thresholds)',
    interpretation: 'Second mansion (13°20′–26°40′ Mesha): gestation under pressure, moral responsibility, carrying life through creative and finite limits.',
  ),
  NakshatraKbMeta(
    index: 2, name: 'Krittika', slug: 'krittika', shortCode: 'Kri', lord: 'Sun', vimshottariYears: 6,
    symbolName: 'Flame / Razor', deity: 'Agni (Sacred Fire)', gana: 'Rakshasa',
    yogatra: 'η Tauri (Alcyone — Pleiades)', shakti: 'Dahana (Power to burn impurities)',
    interpretation: 'Solar asterism spanning the Aries–Taurus cusp (26°40′ Mesha–10°00′ Vrishabha): razor clarity, catalytic critique, protective austerity, and purifying heat.',
  ),
  NakshatraKbMeta(
    index: 3, name: 'Rohini', slug: 'rohini', shortCode: 'Roh', lord: 'Moon', vimshottariYears: 10,
    symbolName: 'Chariot Wheel', deity: 'Brahma / Prajapati (Creator)', gana: 'Manushya',
    yogatra: 'α Tauri (Aldebaran)', shakti: 'Rohana (Growth & fertile abundance)',
    interpretation: 'Moon\'s beloved fixed mansion in mid-Taurus (10°00′–23°20′ Vrishabha): artistic magnetism, agricultural fertility, cultivation, and sensual charm.',
  ),
  NakshatraKbMeta(
    index: 4, name: 'Mrigashira', slug: 'mrigashira', shortCode: 'Mri', lord: 'Mars', vimshottariYears: 7,
    symbolName: 'Antlered Deer', deity: 'Soma (Nectar of the Moon)', gana: 'Deva',
    yogatra: 'λ Orionis (Meissa)', shakti: 'Prinana (Searching & fulfilling quest)',
    interpretation: 'Bridge mansion from Taurus to Gemini (23°20′ Vrishabha–6°40′ Mithuna): tireless curiosity, subtle scenting of truth, wandering research, and gentle vigilance.',
  ),
  NakshatraKbMeta(
    index: 5, name: 'Ardra', slug: 'ardra', shortCode: 'Ard', lord: 'Rahu', vimshottariYears: 18,
    symbolName: 'Teardrop', deity: 'Rudra (Storm & Dissolution)', gana: 'Manushya',
    yogatra: 'α Orionis (Betelgeuse)', shakti: 'Yatna (Clearing effort through storm)',
    interpretation: 'Storm-lit Gemini mansion (6°40′–20°00′ Mithuna): emotional catharsis, scientific rupture, cleansing rain after arid tension, and piercing intellect.',
  ),
  NakshatraKbMeta(
    index: 6, name: 'Punarvasu', slug: 'punarvasu', shortCode: 'Pun', lord: 'Jupiter', vimshottariYears: 16,
    symbolName: 'Bow & Arrow', deity: 'Aditi (Mother of Bounds Unlimited)', gana: 'Deva',
    yogatra: 'β / α Geminorum (Pollux & Castor)', shakti: 'Vasutva Prapana (Restoration & safe return)',
    interpretation: 'Air-to-water cusp mansion (20°00′ Mithuna–3°20′ Karka): resilient bounce-back after storms, cyclical replenishment, homecoming, and generous shelter.',
  ),
  NakshatraKbMeta(
    index: 7, name: 'Pushya', slug: 'pushya', shortCode: 'Pus', lord: 'Saturn', vimshottariYears: 19,
    symbolName: 'Lotus Bud', deity: 'Brihaspati (Priest of Sacred Counsel)', gana: 'Deva',
    yogatra: 'δ Cancri (Asellus Australis — Beehive Cluster)', shakti: 'Brahmavarchasa (Spiritual & nutritive blossoming)',
    interpretation: 'Center of sidereal Cancer (3°20′–16°40′ Karka): traditional pinnacle of auspicious nourishment, steady counsel, patient mentorship, and institutional care.',
  ),
  NakshatraKbMeta(
    index: 8, name: 'Ashlesha', slug: 'ashlesha', shortCode: 'Ash', lord: 'Mercury', vimshottariYears: 17,
    symbolName: 'Coiled Serpent', deity: 'Nagas (Serpent Guardians)', gana: 'Rakshasa',
    yogatra: 'ε / δ / ζ Hydrae', shakti: 'Visashleshana (Potency to discern & disarm)',
    interpretation: 'Final Cancer mansion (16°40′–30°00′ Karka): coiled kundalini insight, psychological strategy, hypnotic focus, and medicinal transmutation.',
  ),
  NakshatraKbMeta(
    index: 9, name: 'Magha', slug: 'magha', shortCode: 'Mag', lord: 'Ketu', vimshottariYears: 7,
    symbolName: 'Royal Crown', deity: 'Pitris (Ancestral Forebears)', gana: 'Rakshasa',
    yogatra: 'α Leonis (Regulus)', shakti: 'Tyage Kshepani (Ancestral dignity & stewardship)',
    interpretation: 'Throne mansion at the threshold of Leo (0°00′–13°20′ Simha): lineage continuity, ceremonial reverence, royal bearing, and honoring heritage.',
  ),
  NakshatraKbMeta(
    index: 10, name: 'Purva Phalguni', slug: 'purva-phalguni', shortCode: 'PPh', lord: 'Venus', vimshottariYears: 20,
    symbolName: 'Hammock', deity: 'Bhaga (Lord of Delight & Alliance)', gana: 'Manushya',
    yogatra: 'δ Leonis (Zosma)', shakti: 'Prajanana (Creative procreation & celebration)',
    interpretation: 'Mid-Leo Venusian mansion (13°20′–26°40′ Simha): restorative rest, artistic play, affectionate union, and joyous creative fruition.',
  ),
  NakshatraKbMeta(
    index: 11, name: 'Uttara Phalguni', slug: 'uttara-phalguni', shortCode: 'UPh', lord: 'Sun', vimshottariYears: 6,
    symbolName: 'Bedframe', deity: 'Aryaman (Patron of Contracts & Honor)', gana: 'Manushya',
    yogatra: 'β Leonis (Denebola)', shakti: 'Chayani (Prosperity via trusted oaths)',
    interpretation: 'Leo–Virgo bridge mansion (26°40′ Simha–10°00′ Kanya): structured friendship, durable marriage vows, civic philanthropy, and dependable organization.',
  ),
  NakshatraKbMeta(
    index: 12, name: 'Hasta', slug: 'hasta', shortCode: 'Has', lord: 'Moon', vimshottariYears: 10,
    symbolName: 'Open Palm', deity: 'Savitar (Stimulating Solar Artisan)', gana: 'Deva',
    yogatra: 'δ Corvi (Algorab)', shakti: 'Hasta Sthapaniya Agama (Placing skill directly in hand)',
    interpretation: 'Manual dexterity mansion in Virgo (10°00′–23°20′ Kanya): craftsmanship, sleight-of-hand agility, applied healing, and turning abstract ideas tactile.',
  ),
  NakshatraKbMeta(
    index: 13, name: 'Chitra', slug: 'chitra', shortCode: 'Chi', lord: 'Mars', vimshottariYears: 7,
    symbolName: 'Bright Jewel', deity: 'Tvaṣṭṛ (Tvashtar) / Vishvakarma (Celestial Architect)', gana: 'Rakshasa',
    yogatra: 'α Virginis (Spica — Zero Sidereal Reference)', shakti: 'Punya Chayani (Accumulating merit through form)',
    interpretation: 'Brilliantly poised across Virgo–Libra (23°20′ Kanya–6°40′ Tula, opposite 0° Mesha in Chitrapaksha Lahiri): sculptural design, luminous symmetry, and multifaceted beauty.',
  ),
  NakshatraKbMeta(
    index: 14, name: 'Swati', slug: 'swati', shortCode: 'Swa', lord: 'Rahu', vimshottariYears: 18,
    symbolName: 'Swaying Shoot', deity: 'Vayu (Lord of Winds & Breath)', gana: 'Deva',
    yogatra: 'α Boötis (Arcturus)', shakti: 'Pradhvamsa (Wind-borne flexibility & trade)',
    interpretation: 'Autonomous Libra mansion (6°40′–20°00′ Tula): bending without breaking in shifting winds, independent diplomacy, commerce, and self-rooted poise.',
  ),
  NakshatraKbMeta(
    index: 15, name: 'Vishakha', slug: 'vishakha', shortCode: 'Vis', lord: 'Jupiter', vimshottariYears: 16,
    symbolName: 'Triumphal Arch', deity: 'Indragni (Dual Storm-Fire Sovereignty)', gana: 'Rakshasa',
    yogatra: 'α / β Librae (Zubenelgenubi / Zubeneschamali)', shakti: 'Vyapani (One-pointed achievement & harvest)',
    interpretation: 'Libra–Scorpio threshold mansion (20°00′ Tula–3°20′ Vrishchika): forked determination coalescing into triumphant focus, tireless ambition, and ripened fruit.',
  ),
  NakshatraKbMeta(
    index: 16, name: 'Anuradha', slug: 'anuradha', shortCode: 'Anu', lord: 'Saturn', vimshottariYears: 19,
    symbolName: 'Stemmed Lotus', deity: 'Mitra (Lord of Alliances & Friendship)', gana: 'Deva',
    yogatra: 'δ Scorpii (Dschubba)', shakti: 'Radhana (Devotional solidarity under strain)',
    interpretation: 'Devotional mid-Scorpio mansion (3°20′–16°40′ Vrishchika): enduring loyalty in adverse seasons, hidden organizational grit, and blooming above deep water.',
  ),
  NakshatraKbMeta(
    index: 17, name: 'Jyeshtha', slug: 'jyeshtha', shortCode: 'Jye', lord: 'Mercury', vimshottariYears: 17,
    symbolName: 'Royal Umbrella', deity: 'Indra (Ruler of Cosmic Order)', gana: 'Rakshasa',
    yogatra: 'α Scorpii (Antares)', shakti: 'Arohana (Ascent to seniority & protection)',
    interpretation: 'Senior-most Scorpio mansion (16°40′–30°00′ Vrishchika): protective authority forged through trials, sharp occult acuity, and strategic guardianship.',
  ),
  NakshatraKbMeta(
    index: 18, name: 'Mula', slug: 'mula', shortCode: 'Mul', lord: 'Ketu', vimshottariYears: 7,
    symbolName: 'Tied Roots', deity: 'Nirriti (Goddess of Uprooting & Truth)', gana: 'Rakshasa',
    yogatra: 'λ Scorpii (Shaula)', shakti: 'Barhana (Breaking down to root essence)',
    interpretation: 'Galactic-core Sagittarius mansion (0°00′–13°20′ Dhanu): investigating first causes, stripping away ornament to expose bedrock reality, and radical philosophy.',
  ),
  NakshatraKbMeta(
    index: 19, name: 'Purva Ashadha', slug: 'purva-ashadha', shortCode: 'PAs', lord: 'Venus', vimshottariYears: 20,
    symbolName: 'Winnowing Fan', deity: 'Apah (Cosmic Waters)', gana: 'Manushya',
    yogatra: 'δ Sagittarii (Kaus Media)', shakti: 'Varchograhana (Invincible energizing conviction)',
    interpretation: 'Unconquered mid-Sagittarius mansion (13°20′–26°40′ Dhanu): buoyant morale, winnowing chaff from essence, fluid persuasion, and rejuvenating zeal.',
  ),
  NakshatraKbMeta(
    index: 20, name: 'Uttara Ashadha', slug: 'uttara-ashadha', shortCode: 'UAs', lord: 'Sun', vimshottariYears: 6,
    symbolName: 'Elephant Tusk', deity: 'Vishvedevas (Universal Principles)', gana: 'Manushya',
    yogatra: 'σ Sagittarii (Nunki)', shakti: 'Apradhrishya (Unassailable final victory)',
    interpretation: 'Sagittarius–Capricorn cusp mansion (26°40′ Dhanu–10°00′ Makara): patient, ethical endurance across collective consensus leading to irreversible attainment.',
  ),
  NakshatraKbMeta(
    index: 21, name: 'Shravana', slug: 'shravana', shortCode: 'Shr', lord: 'Moon', vimshottariYears: 10,
    symbolName: 'Three Footprints', deity: 'Vishnu (Preserver Stepping Three Realms)', gana: 'Deva',
    yogatra: 'α Aquilae (Altair)', shakti: 'Samhanana (Deep listening & connecting lore)',
    interpretation: 'Heart of Capricorn (10°00′–23°20′ Makara): attentive ear, oral transmission of wisdom, organizational poise, and quiet strategic observance.',
  ),
  NakshatraKbMeta(
    index: 22, name: 'Dhanishtha', slug: 'dhanishta', shortCode: 'Dha', lord: 'Mars', vimshottariYears: 7,
    symbolName: 'Damru Drum', deity: 'Ashta Vasus (Eight Elemental Treasures)', gana: 'Rakshasa',
    yogatra: 'β Delphini (Rotanev)', shakti: 'Khyapayitri (Resonant wealth & rhythmic fame)',
    interpretation: 'Capricorn–Aquarius cusp mansion (23°20′ Makara–6°40′ Kumbha): martial percussion, disciplined synchronization in ensemble teams, and tangible prosperity.',
  ),
  NakshatraKbMeta(
    index: 23, name: 'Shatabhisha', slug: 'shatabhisha', shortCode: 'Sha', lord: 'Rahu', vimshottariYears: 18,
    symbolName: 'Healing Circle', deity: 'Varuna (Keeper of Cosmic Laws & Remedies)', gana: 'Rakshasa',
    yogatra: 'λ Aquarii (Hydor)', shakti: 'Bheshaja (A hundred medicines & containment)',
    interpretation: 'Mid-Aquarius mansion (6°40′–20°00′ Kumbha): austere privacy, technical systems diagnostics, pharmacological healing, and confronting hidden complexity.',
  ),
  NakshatraKbMeta(
    index: 24, name: 'Purva Bhadrapada', slug: 'purva-bhadrapada', shortCode: 'PBh', lord: 'Jupiter', vimshottariYears: 16,
    symbolName: 'Sword Blade', deity: 'Aja Ekapada (One-Footed Lightning Being)', gana: 'Manushya',
    yogatra: 'α Pegasi (Markab)', shakti: 'Yajamana Udyamana (Elevating inner fire)',
    interpretation: 'Aquarius–Pisces boundary mansion (20°00′ Kumbha–3°20′ Meena): scorching idealism, austere penance, fierce honesty, and Janus-faced vision.',
  ),
  NakshatraKbMeta(
    index: 25, name: 'Uttara Bhadrapada', slug: 'uttara-bhadrapada', shortCode: 'UBh', lord: 'Saturn', vimshottariYears: 19,
    symbolName: 'Twin Serpents', deity: 'Ahir Budhnya (Serpent of Ocean Depths)', gana: 'Manushya',
    yogatra: 'γ Pegasi / α Andromedae (Algenib / Alpheratz)', shakti: 'Varshodyamana (Monsoon rain stabilizing soil)',
    interpretation: 'Deep-water Pisces mansion (3°20′–16°40′ Meena): contemplative composure, timeless patience, grounded compassion, and quiet oceanic depth.',
  ),
  NakshatraKbMeta(
    index: 26, name: 'Revati', slug: 'revati', shortCode: 'Rev', lord: 'Mercury', vimshottariYears: 17,
    symbolName: 'Swimming Fish', deity: 'Pushan (Shepherd of Safe Journeys)', gana: 'Deva',
    yogatra: 'ζ Piscium (Revati Epoch Fiducial Star)', shakti: 'Kshiradyapani (Nourishing safe passage home)',
    interpretation: 'Final lunar mansion closing the 360° circle (16°40′–30°00′ Meena): gentle guidance across boundaries, empathetic imagination, hospitality, and safe completion.',
  ),
];

String _bodySlugForName(String name) => switch (name) {
      'Sun' => 'kb://bodies/sun',
      'Moon' => 'kb://bodies/moon',
      'Mercury' => 'kb://bodies/mercury',
      'Venus' => 'kb://bodies/venus',
      'Mars' => 'kb://bodies/mars',
      'Jupiter' => 'kb://bodies/jupiter',
      'Saturn' => 'kb://bodies/saturn',
      'Uranus' => 'kb://bodies/uranus',
      'Neptune' => 'kb://bodies/neptune',
      'Pluto' => 'kb://bodies/pluto',
      _ => 'kb://bodies/lunar-nodes',
    };

String _formatNakDegree(int totalArcMin) {
  final signIdx = (totalArcMin ~/ 1800) % 12;
  final inSign = totalArcMin % 1800;
  final deg = inSign ~/ 60;
  final min = inSign % 60;
  final s = kZodiacSignKbCatalog[signIdx];
  return '$deg°${min.toString().padLeft(2, '0')}′ ${s.sanskritName} (${s.name})';
}

String nakshatraSpanLabel(int nakIndex0to26) {
  final idx = ((nakIndex0to26 % 27) + 27) % 27;
  return '${_formatNakDegree(idx * 800)} – ${_formatNakDegree((idx + 1) * 800)}';
}

String nakshatraPadaSignName(int nakIndex0to26, int pada1to4) {
  final idx = ((nakIndex0to26 % 27) + 27) % 27;
  final p = pada1to4.clamp(1, 4) - 1;
  final sign = kZodiacSignKbCatalog[(idx * 4 + p) % 12];
  return '${sign.glyph} ${sign.name} (${sign.sanskritName})';
}

DecanKbInfo decanInfoFor(int sign0to11, int decan1to3) {
  final s = ((sign0to11 % 12) + 12) % 12;
  final d = decan1to3.clamp(1, 3);
  final dec0 = d - 1;
  final globalIdx = s * 3 + dec0;
  return DecanKbInfo(
    globalIndex: globalIdx,
    signIndex: s,
    decan1to3: d,
    chaldeanRuler: kChaldeanFaceOrder[globalIdx % 7],
    d3Sign: kZodiacSignKbCatalog[(s + dec0 * 4) % 12],
  );
}

DecanKbInfo decanInfoForLon(double lonDeg) {
  final norm = ((lonDeg % 360.0) + 360.0) % 360.0;
  final sign = (norm ~/ 30.0).clamp(0, 11);
  final dec = ((norm % 30.0) ~/ 10.0).clamp(0, 2) + 1;
  return decanInfoFor(sign, dec);
}

String signSlugForIndex(int sign0to11) {
  final i = ((sign0to11 % 12) + 12) % 12;
  return kZodiacSignKbCatalog[i].slugUri;
}

String decanSlugFor(int sign0to11, int decan1to3) =>
    decanInfoFor(sign0to11, decan1to3).slugUri;

String nakshatraSlugForIndex(int idx0to26) {
  final i = ((idx0to26 % 27) + 27) % 27;
  return kNakshatraKbCatalog[i].slugUri;
}

String? _stripKbPrefix(String raw, List<String> prefixes) {
  var s = raw
      .trim()
      .split('?')
      .first
      .trim()
      .toLowerCase()
      .replaceFirst('parabola://v1/knowledge/', '')
      .replaceFirst('parabola://knowledge/', '')
      .replaceFirst('kb://', '');
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  for (final p in prefixes) {
    if (s.startsWith(p)) return s.substring(p.length);
  }
  return null;
}

int? parseSignSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['signs/', 'sign/', 'rashi/']);
  if (rest == null) return null;
  final clean = rest.trim().replaceAll('_', '-');
  final numVal = int.tryParse(clean);
  if (numVal != null && numVal >= 1 && numVal <= 12) return numVal - 1;
  for (var i = 0; i < kZodiacSignKbCatalog.length; i++) {
    final m = kZodiacSignKbCatalog[i];
    if (m.slug == clean || m.sanskritName.toLowerCase() == clean) return i;
  }
  return null;
}

int? parseDecanSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['decans/', 'decan/']);
  if (rest == null) return null;
  final clean = rest.trim().replaceAll('_', '-');
  final numVal = int.tryParse(clean);
  if (numVal != null && numVal >= 1 && numVal <= 36) return numVal - 1;
  final dash = clean.lastIndexOf('-');
  if (dash <= 0) return null;
  final signPart = clean.substring(0, dash);
  final decVal = int.tryParse(clean.substring(dash + 1));
  if (decVal == null || decVal < 1 || decVal > 3) return null;
  for (var i = 0; i < kZodiacSignKbCatalog.length; i++) {
    if (kZodiacSignKbCatalog[i].slug == signPart) {
      return i * 3 + (decVal - 1);
    }
  }
  return null;
}

int? parseNakshatraSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['nakshatras/', 'nakshatra/', 'naks/']);
  if (rest == null) return null;
  final clean = rest.trim().replaceAll('_', '-').replaceAll(' ', '-');
  final numVal = int.tryParse(clean);
  if (numVal != null && numVal >= 1 && numVal <= 27) return numVal - 1;
  if (clean == 'dhanishtha' || clean == 'shravishtha') return 22;
  for (var i = 0; i < kNakshatraKbCatalog.length; i++) {
    final m = kNakshatraKbCatalog[i];
    if (m.slug == clean || m.shortCode.toLowerCase() == clean) return i;
  }
  return null;
}

/// Canonical metadata for each of the 12 astrological Houses (Hellenistic Topoi,
/// Medieval Domus, Modern Houses, and Jyotisha Bhāvas).
class HouseKbMeta {
  final int number;
  final String slug;
  final String roman;
  final String ordinal;
  final String ordinalWord;
  final String sanskritSlug;
  final String sanskritShort;
  final String sanskritIast;
  final String devanagari;
  final String sanskritAlternates;
  final String greekSlug;
  final String greekShort;
  final String greekName;
  final String latinName;
  final String angularity;
  final String wshAspect;
  final String? joy;
  final String ibnEzraScore;
  final int kalapurushaSign;
  final String vedicClasses;
  final String purushartha;
  final String primaryKaraka;
  final String karaka;
  final String bhavatBhavam;
  final String diurnalZone;
  final String overview;
  final String modernWarning;
  final List<String> aliases;

  const HouseKbMeta({
    required this.number,
    required this.slug,
    required this.roman,
    required this.ordinal,
    required this.ordinalWord,
    required this.sanskritSlug,
    required this.sanskritShort,
    required this.sanskritIast,
    required this.devanagari,
    required this.sanskritAlternates,
    required this.greekSlug,
    required this.greekShort,
    required this.greekName,
    required this.latinName,
    required this.angularity,
    required this.wshAspect,
    required this.joy,
    required this.ibnEzraScore,
    required this.kalapurushaSign,
    required this.vedicClasses,
    required this.purushartha,
    required this.primaryKaraka,
    required this.karaka,
    required this.bhavatBhavam,
    required this.diurnalZone,
    required this.overview,
    required this.modernWarning,
    required this.aliases,
  });

  String get slugUri => 'kb://houses/$slug';
  String get oppositeSlugUri => 'kb://houses/${((number + 5) % 12) + 1}';
}

const List<HouseKbMeta> kHouseKbCatalog = [
  HouseKbMeta(
    number: 1,
    slug: '1',
    roman: 'I',
    ordinal: '1st',
    ordinalWord: 'first',
    sanskritSlug: 'tanu',
    sanskritShort: 'Tanu',
    sanskritIast: 'Tanu Bhāva',
    devanagari: 'तनु भाव',
    sanskritAlternates: 'Lagna, Kalpa, Udaya, Mūrti, Ādya, Horā, Deha, Śīrṣa',
    greekSlug: 'horoskopos',
    greekShort: 'Horoskopos',
    greekName: 'Ὡροσκόπος (Horoskopos — Hour-Watcher / Steering Oar)',
    latinName: 'Horoscopus / Vita (Prime Angle)',
    angularity: 'Angular (Kentron)',
    wshAspect: 'Co-Present (0°)',
    joy: 'Mercury (Horizon / Common)',
    ibnEzraScore: '+12 (Rank 1)',
    kalapurushaSign: 0,
    vedicClasses: 'Kendra (1,4,7,10) • Trikoṇa (1,5,9) • Viṣṇu & Lakṣmī Sthāna',
    purushartha: 'Dharma',
    primaryKaraka: 'Sun',
    karaka: 'Sun (Sūrya)',
    bhavatBhavam: '1st from 1st = 1st (Root of the chart; also 10th from 4th, 5th from 9th)',
    diurnalZone:
        'Eastern Horizon (In Whole Sign, straddles the rising degree; in quadrant divisions, begins at the mathematical Ascendant descending ~0–2h below the eastern horizon).',
    overview:
        'Signifies the living body, vitality, physical constitution, temperament, head, self-direction, dignity, and overall trajectory of the nativity. Because Bhāva 1 is simultaneously a Kendra (pillar of action) and a Trikoṇa (grace), fortifying the Lagna and its lord supports every other house (BPHS Ch. 11; Phaladīpikā 1.11).',
    modernWarning:
        'Modern astrology reads the 1st as embodied persona and existential orientation, while strictly distinguishing it from Aries/Mars (\'Alphabet\' conflation falsely assumes every Ascendant acts fiery).',
    aliases: [
      'tanu', 'tanu-bhava', 'lagna', 'kalpa', 'udaya', 'murti', 'adya', 'hora', 'deha',
      'horoskopos', 'oiax', 'vita', 'asc', 'ascendant',
    ],
  ),
  HouseKbMeta(
    number: 2,
    slug: '2',
    roman: 'II',
    ordinal: '2nd',
    ordinalWord: 'second',
    sanskritSlug: 'dhana',
    sanskritShort: 'Dhana',
    sanskritIast: 'Dhana Bhāva',
    devanagari: 'धन भाव',
    sanskritAlternates: 'Kuṭumba, Vāk / Vāṇī, Artha, Vitta, Kośa, Netra, Bhukti',
    greekSlug: 'bios',
    greekShort: 'Bios / Gate of Hades',
    greekName: 'Βίος (Bios — Livelihood) / Ἅιδου Πύλη (Gate of Hades)',
    latinName: 'Lucrum / Porta Inferni',
    angularity: 'Succedent (Epanaphora)',
    wshAspect: 'In Aversion (+30°)',
    joy: null,
    ibnEzraScore: '+6 (Rank 7)',
    kalapurushaSign: 1,
    vedicClasses: 'Paṇaphara (2,5,8,11) • Māraka (2,7) • Parāśraya (2,12)',
    purushartha: 'Artha',
    primaryKaraka: 'Jupiter',
    karaka: 'Jupiter (Guru) • sec: Mercury (Vāṇī)',
    bhavatBhavam:
        '2nd from 2nd = 3rd; 12th from the 3rd (explaining primary Māraka / death-inflicting status in BPHS Ch. 44)',
    diurnalZone:
        'Lower-East quadrant below the eastern horizon (~2–4h prior to rising; diurnal motion carries bodies here upward into the 1st house).',
    overview:
        'Governs accumulated liquid wealth (Dhana), sustenance and diet, speech (Vāk), early family lineage (Kuṭumba), face/right eye, and movable possessions. In Hellenistic astrology its aversion (+30°) to the Ascendant earned the title Gate of Hades yet supports bodily sustenance (Bios) of the 1st.',
    modernWarning:
        'Modern readings emphasize self-worth, material values, and embodied resources without conflating the 2nd House itself with Taurus/Venus.',
    aliases: ['dhana', 'dhana-bhava', 'kutumba', 'vak', 'vani', 'vitta', 'kosha', 'bios', 'gate-of-hades', 'lucrum'],
  ),
  HouseKbMeta(
    number: 3,
    slug: '3',
    roman: 'III',
    ordinal: '3rd',
    ordinalWord: 'third',
    sanskritSlug: 'sahaja',
    sanskritShort: 'Sahaja',
    sanskritIast: 'Sahaja Bhāva',
    devanagari: 'सहज भाव',
    sanskritAlternates: 'Bhrātṛ, Parākrama, Vikrama, Duścikya, Vīrya, Dhairya, Karṇa',
    greekSlug: 'thea',
    greekShort: 'Thea (Goddess)',
    greekName: 'Θεά (Thea — Goddess) / Ἀδελφοί (Siblings)',
    latinName: 'Dea / Fratres',
    angularity: 'Cadent (Apoklima)',
    wshAspect: 'Sinister Sextile (+60°)',
    joy: 'Moon (Nocturnal)',
    ibnEzraScore: '+3 (Rank 10)',
    kalapurushaSign: 2,
    vedicClasses: 'Āpoklima (3,6,9,12) • Upacaya (3,6,10,11) • Triṣaḍāya (3,6,11)',
    purushartha: 'Kāma',
    primaryKaraka: 'Mars',
    karaka: 'Mars (Maṅgala — courage & siblings) • sec: Mercury (communication)',
    bhavatBhavam: '3rd from 3rd = 5th; 8th from 8th (secondary house of vitality and longevity)',
    diurnalZone:
        'Lower-East celestial sphere (~4–6h before rising, between the Gate of Hades and the Imum Coeli nadir).',
    overview:
        'Signifies courage (Parākrama), younger siblings (Bhrātṛ), self-initiative, short journeys, manual arts, writing, throat/arms/shoulders, and sacred ritual habit. Because the Moon rejoices here (Valens, Firmicus) and aspects the Ascendant by sextile, cadency softens into supportive motion; as an Upacaya house, malefics here build grit over time.',
    modernWarning:
        'Modern readings explore perception, daily environment, and learning style without reducing the 3rd House to Gemini or Hermes-Mercury alone.',
    aliases: ['sahaja', 'sahaja-bhava', 'bhratri', 'bhratr', 'parakrama', 'vikrama', 'dushchikya', 'virya', 'thea', 'goddess', 'dea'],
  ),
  HouseKbMeta(
    number: 4,
    slug: '4',
    roman: 'IV',
    ordinal: '4th',
    ordinalWord: 'fourth',
    sanskritSlug: 'sukha',
    sanskritShort: 'Sukha',
    sanskritIast: 'Sukha Bhāva',
    devanagari: 'सुख भाव',
    sanskritAlternates: 'Bandhu, Mātṛ, Gṛha, Hibuka, Pātāla, Vāhana, Hṛdaya, Kṣetra',
    greekSlug: 'hypogeion',
    greekShort: 'Hypogeion (IC)',
    greekName: 'Ὑπόγειον (Hypogeion — Subterranean / Nadir Pivot)',
    latinName: 'Imum Coeli (IC) / Genitor',
    angularity: 'Angular (Kentron)',
    wshAspect: 'Sinister Square (+90°)',
    joy: null,
    ibnEzraScore: '+9 (Rank 4)',
    kalapurushaSign: 3,
    vedicClasses: 'Kendra (1,4,7,10)',
    purushartha: 'Mokṣa',
    primaryKaraka: 'Moon',
    karaka: 'Moon (Candra — mother/happiness) & Mercury (education) • sec: Mars (land), Venus (vehicles)',
    bhavatBhavam: '4th from 4th = 7th (inner domestic foundation sustains external partnerships)',
    diurnalZone:
        'Lower Meridian (Nadir / IC = MC + 180°, midnight point beneath the earth where stars culminate invisibly before beginning their ascent toward the east).',
    overview:
        'Governs ancestral roots, landed property, dwelling (Gṛha), vehicles (Vāhana), formal learning, inner peace/heart (Sukha, Hṛdaya), and final resting conditions. Classical tradition highlights a genuine cross-cultural distinction: Hellenistic/Medieval authors assign the 4th primarily to Father and patrimony (with Mother often on the 10th), whereas Jyotisha canonically assigns Mother (Mātṛ) to the 4th (BPHS 11.5; Phaladīpikā 1.15).',
    modernWarning:
        'Modern psychological astrology calls the 4th the deep psychological root and private haven; avoid flattening it into \'Cancer\'—a Saturn-ruled IC behaves structurally differently.',
    aliases: ['sukha', 'sukha-bhava', 'bandhu', 'matri', 'matr', 'griha', 'hibuka', 'patala', 'vahana', 'hypogeion', 'imum-coeli', 'ic', 'nadir'],
  ),
  HouseKbMeta(
    number: 5,
    slug: '5',
    roman: 'V',
    ordinal: '5th',
    ordinalWord: 'fifth',
    sanskritSlug: 'putra',
    sanskritShort: 'Putra',
    sanskritIast: 'Putra Bhāva',
    devanagari: 'पुत्र भाव',
    sanskritAlternates: 'Suta, Buddhi, Dhī, Mantra, Pūrvapuṇya, Ātmaja, Vidyā',
    greekSlug: 'agathe-tyche',
    greekShort: 'Agathe Tyche',
    greekName: 'Ἀγαθὴ Τύχη (Agathe Tyche — Good Fortune) / Τέκνα (Children)',
    latinName: 'Bona Fortuna / Filii',
    angularity: 'Succedent (Epanaphora)',
    wshAspect: 'Sinister Trine (+120°)',
    joy: 'Venus (Nocturnal)',
    ibnEzraScore: '+7 (Rank 6)',
    kalapurushaSign: 4,
    vedicClasses: 'Trikoṇa (1,5,9) • Paṇaphara (2,5,8,11) • Lakṣmī Sthāna',
    purushartha: 'Dharma',
    primaryKaraka: 'Jupiter',
    karaka: 'Jupiter (Guru — children, wisdom, counsel)',
    bhavatBhavam: '5th from 5th = 9th (cultivated intelligence & Pūrvapuṇya flower as grace and Dharma)',
    diurnalZone:
        'Lower-West celestial quadrant (~2–4h after setting at the Descendant, sinking toward the Imum Coeli nadir).',
    overview:
        'Signifies progeny (Putra/Suta), discerning intellect (Buddhi/Dhī), mantra and sacred counsel, creative generation, romance, and past-life merit (Pūrvapuṇya). Casting an unbroken trine to the Ascendant and hosting Venus\'s nocturnal Joy (Good Fortune), it represents delight in enduring creation.',
    modernWarning:
        'Modern practice highlights play, creative expression, and romance without reducing the 5th House to solar Leo.',
    aliases: ['putra', 'putra-bhava', 'suta', 'buddhi', 'dhi', 'mantra', 'purvapunya', 'atmaja', 'agathe-tyche', 'good-fortune', 'bona-fortuna'],
  ),
  HouseKbMeta(
    number: 6,
    slug: '6',
    roman: 'VI',
    ordinal: '6th',
    ordinalWord: 'sixth',
    sanskritSlug: 'ripu',
    sanskritShort: 'Ripu',
    sanskritIast: 'Ripu / Ari Bhāva',
    devanagari: 'रिपु / अरि भाव',
    sanskritAlternates: 'Ari, Śatru, Roga, Ṛṇa, Kṣata, Sevā, Vighna, Upacaya',
    greekSlug: 'kake-tyche',
    greekShort: 'Kake Tyche',
    greekName: 'Κακὴ Τύχη (Kake Tyche — Bad Fortune) / Σίνος (Injury)',
    latinName: 'Mala Fortuna / Valetudo',
    angularity: 'Cadent (Apoklima)',
    wshAspect: 'In Aversion (+150°)',
    joy: 'Mars (Nocturnal)',
    ibnEzraScore: '+1 (Rank 12)',
    kalapurushaSign: 5,
    vedicClasses: 'Āpoklima (3,6,9,12) • Upacaya (3,6,10,11) • Duḥsthāna / Trika • Triṣaḍāya (3,6,11)',
    purushartha: 'Artha',
    primaryKaraka: 'Mars',
    karaka: 'Mars (Maṅgala — injury, battle) & Saturn (Śani — toil, chronic disease)',
    bhavatBhavam: '6th from 6th = 11th (struggle against obstacles matures into competitive victory & gains)',
    diurnalZone:
        'Sub-horizon western descent (~0–2h immediately after setting beneath the western horizon).',
    overview:
        'Governs acute illness (Roga), adversaries and litigation (Ripu/Śatru), debts (Ṛṇa), daily labor and subordinates (Sevā), and small animals. Cadent and in aversion (+150°) to the Ascendant—where Mars has its nocturnal Joy—this Duḥsthāna is simultaneously an Upacaya house whose difficulties yield mastery over enemies and disciplined service.',
    modernWarning:
        'Modern astrology emphasizes health maintenance, routines, craft discipline, and daily work without reducing the 6th to Virgo.',
    aliases: ['ripu', 'ripu-bhava', 'ari', 'ari-bhava', 'shatru', 'satru', 'roga', 'rina', 'rna', 'seva', 'kake-tyche', 'bad-fortune', 'mala-fortuna'],
  ),
  HouseKbMeta(
    number: 7,
    slug: '7',
    roman: 'VII',
    ordinal: '7th',
    ordinalWord: 'seventh',
    sanskritSlug: 'kalatra',
    sanskritShort: 'Kalatra',
    sanskritIast: 'Kalatra / Yuvati Bhāva',
    devanagari: 'कलत्र / युवति भाव',
    sanskritAlternates: 'Yuvati, Jāyā, Dāra, Dyūna, Jāmitra, Mada, Kāma, Astamana',
    greekSlug: 'dysis',
    greekShort: 'Dysis (DSC)',
    greekName: 'Δύσις (Dysis — Setting Pivot) / Γάμος (Marriage)',
    latinName: 'Occasus / Nuptiae',
    angularity: 'Angular (Kentron)',
    wshAspect: 'Opposition (180°)',
    joy: null,
    ibnEzraScore: '+10 (Rank 3)',
    kalapurushaSign: 6,
    vedicClasses: 'Kendra (1,4,7,10) • Māraka (2,7)',
    purushartha: 'Kāma',
    primaryKaraka: 'Venus',
    karaka: 'Venus (Śukra — marriage & passion; BPHS) • Jupiter noted for husband in Bṛhat Jātaka / Phaladīpikā',
    bhavatBhavam: '7th from 7th = 1st (the Other mirrors the Self); also 12th from the 8th (→ primary Māraka house)',
    diurnalZone:
        'Western Horizon (Descendant = ASC + 180°, setting pivot where diurnal celestial motion carries bodies downward below the western horizon).',
    overview:
        'Signifies marriage and committed partnerships (Kalatra/Jāyā), contractual alliances, public rivals/opponents, trade, travel/residence abroad, and physical desire (Kāma). Literally \'Setting\' (Dysis / Astamana) directly opposite the rising Self, making it a primary pivot alongside its secondary Māraka status (12th from 8th).',
    modernWarning:
        'Modern psychology reads the 7th as interpersonal projection and contractual reciprocity; avoid equating the 7th directly with Libra/Venus.',
    aliases: ['kalatra', 'kalatra-bhava', 'yuvati', 'yuvati-bhava', 'jaya', 'dara', 'dyuna', 'jamitra', 'astamana', 'dysis', 'occasus', 'dsc', 'dc', 'descendant'],
  ),
  HouseKbMeta(
    number: 8,
    slug: '8',
    roman: 'VIII',
    ordinal: '8th',
    ordinalWord: 'eighth',
    sanskritSlug: 'randhra',
    sanskritShort: 'Randhra',
    sanskritIast: 'Randhra / Āyuḥ Bhāva',
    devanagari: 'रन्ध्र / आयुः भाव',
    sanskritAlternates: 'Āyu / Āyuḥ, Mṛtyu, Nidhana, Chidra, Māṅgalya, Vināśa',
    greekSlug: 'argos',
    greekShort: 'Argos (Idle Place)',
    greekName: 'Ἀργός (Argos — Idle Place) / Ἐπικαταφορά (Decline toward Death)',
    latinName: 'Piger Locus / Mors',
    angularity: 'Succedent (Epanaphora)',
    wshAspect: 'In Aversion (-150°)',
    joy: null,
    ibnEzraScore: '+4 (Rank 9, var. 5)',
    kalapurushaSign: 7,
    vedicClasses: 'Paṇaphara (2,5,8,11) • Duḥsthāna / Trika',
    purushartha: 'Mokṣa',
    primaryKaraka: 'Saturn',
    karaka: 'Saturn (Śani — Āyuṣkāraka, significator of longevity)',
    bhavatBhavam: '8th from 8th = 3rd (secondary longevity pillar); also 2nd from 7th (partner\'s resources / joint estate)',
    diurnalZone:
        'Upper-West diurnal arc (~2–4h prior to setting at the western horizon, descending after culminating).',
    overview:
        'Governs span of life and longevity (Āyuḥ), abrupt vulnerability or fissures (Randhra/Chidra), death and manner of passing (Nidhana), inheritance, hidden research, occult depth, and spouse\'s resources (Māṅgalya / 2nd from 7th). Because it stands in aversion (-150°) to the rising degree—literally declining toward the setting edge—classical texts treat it seriously while counting Saturn here as protective of lifespan.',
    modernWarning:
        'Modern astrology examines shared finances, deep psychological transformation, and taboo; do NOT conflate the 8th House with Scorpio/Pluto.',
    aliases: ['randhra', 'randhra-bhava', 'ayu', 'ayus', 'ayuh', 'mrityu', 'nidhana', 'chidra', 'mangalya', 'argos', 'epikataphora', 'mors'],
  ),
  HouseKbMeta(
    number: 9,
    slug: '9',
    roman: 'IX',
    ordinal: '9th',
    ordinalWord: 'ninth',
    sanskritSlug: 'dharma',
    sanskritShort: 'Dharma',
    sanskritIast: 'Dharma / Bhāgya Bhāva',
    devanagari: 'धर्म / भाग्य भाव',
    sanskritAlternates: 'Bhāgya, Guru, Pitṛ, Tapas, Śubha, Daiva, Tīrtha, Vidyā',
    greekSlug: 'theos',
    greekShort: 'Theos (God)',
    greekName: 'Θεός (Theos — God) / Ἀποδημία (Foreign Travel / Oracles)',
    latinName: 'Deus / Peregrinatio',
    angularity: 'Cadent (Apoklima)',
    wshAspect: 'Dexter Trine (-120°)',
    joy: 'Sun (Diurnal)',
    ibnEzraScore: '+5 (Rank 8, var. 4)',
    kalapurushaSign: 8,
    vedicClasses: 'Trikoṇa (1,5,9) • Āpoklima (3,6,9,12) • Supreme Lakṣmī Sthāna',
    purushartha: 'Dharma',
    primaryKaraka: 'Jupiter',
    karaka: 'Jupiter (Guru — law, preceptor) & Sun (Sūrya — Pitṛ / father in Jyotisha)',
    bhavatBhavam: '9th from 9th = 5th (sustained ethics & fortune bear fruit as wisdom and lineage)',
    diurnalZone:
        'Upper-West diurnal arc immediately past culmination (~0–2h west of the Midheaven, \'falling away\' / cadent from the zenith).',
    overview:
        'Signifies righteous law and ethics (Dharma), fortune and providence (Bhāgya), philosophical/scriptural wisdom, teachers (Guru), father in Jyotisha (Pitṛ — note the classical contrast with Hellenistic 4th-house Father), pilgrimage, long voyages, and divination. Despite cadency from the MC, its overcoming dexter trine (-120°) to the Ascendant and Sun\'s diurnal Joy make it the supreme fortune house alongside the 5th.',
    modernWarning:
        'Modern practice explores meaning-making, higher education, publishing, and worldviews without equating the 9th House to Sagittarius.',
    aliases: ['dharma', 'dharma-bhava', 'bhagya', 'bhagya-bhava', 'guru', 'pitri', 'pitr', 'tapas', 'shubha', 'daiva', 'theos', 'god', 'deus'],
  ),
  HouseKbMeta(
    number: 10,
    slug: '10',
    roman: 'X',
    ordinal: '10th',
    ordinalWord: 'tenth',
    sanskritSlug: 'karma',
    sanskritShort: 'Karma',
    sanskritIast: 'Karma Bhāva',
    devanagari: 'कर्म भाव',
    sanskritAlternates: 'Ājñā, Rājya, Meṣūraṇa (from Greek Mesouranema), Vyoma, Vṛtti, Kīrti, Māna',
    greekSlug: 'mesouranema',
    greekShort: 'Mesouranema (MC)',
    greekName: 'Μεσουράνημα (Mesouranema — Midheaven) / Πρᾶξις (Praxis)',
    latinName: 'Medium Coeli (MC) / Regnum',
    angularity: 'Angular (Kentron)',
    wshAspect: 'Dexter Square (-90°)',
    joy: null,
    ibnEzraScore: '+11 (Rank 2)',
    kalapurushaSign: 9,
    vedicClasses: 'Kendra (1,4,7,10) • Upacaya (3,6,10,11)',
    purushartha: 'Artha',
    primaryKaraka: 'Sun',
    karaka: 'Sun, Mercury, Jupiter & Saturn (BPHS Ch. 32 assigns all four to Karma Bhāva)',
    bhavatBhavam: '10th from 10th = 7th (public action seeks worldly counterpart and contractual alliance)',
    diurnalZone:
        'Upper Meridian (Midheaven / MC, highest diurnal intersection of the ecliptic with the local meridian; varies in sign relative to the Ascendant at high latitudes).',
    overview:
        'Governs public vocation (Karma/Vṛtti), authority and rank (Rājya/Ājñā), reputation and renown (Kīrti/Māna), and decisive deeds in the world. Standing at the diurnal zenith and overcoming the Ascendant by a dexter square (-90°), its Sanskrit synonym Meṣūraṇa preserves a historic loan directly from Hellenistic Mesouranema.',
    modernWarning:
        'Modern astrology focuses on public calling and societal contribution while separating the 10th House (sign/angle) from Capricorn/Saturn.',
    aliases: ['karma', 'karma-bhava', 'ajna', 'rajya', 'meshurana', 'vyoma', 'vritti', 'kirti', 'mana', 'mesouranema', 'midheaven', 'medium-coeli', 'mc', 'praxis'],
  ),
  HouseKbMeta(
    number: 11,
    slug: '11',
    roman: 'XI',
    ordinal: '11th',
    ordinalWord: 'eleventh',
    sanskritSlug: 'labha',
    sanskritShort: 'Lābha',
    sanskritIast: 'Lābha Bhāva',
    devanagari: 'लाभ भाव',
    sanskritAlternates: 'Āya, Bhava, Prāpti, Siddhi, Jyeṣṭha (Elder Sibling), Mitra',
    greekSlug: 'agathos-daimon',
    greekShort: 'Agathos Daimon',
    greekName: 'Ἀγαθὸς Δαίμων (Agathos Daimon — Good Spirit) / Φίλοι (Friends)',
    latinName: 'Bonus Genius / Amici',
    angularity: 'Succedent (Epanaphora)',
    wshAspect: 'Dexter Sextile (-60°)',
    joy: 'Jupiter (Diurnal)',
    ibnEzraScore: '+8 (Rank 5)',
    kalapurushaSign: 10,
    vedicClasses: 'Paṇaphara (2,5,8,11) • Upacaya (3,6,10,11) • Triṣaḍāya (3,6,11)',
    purushartha: 'Kāma',
    primaryKaraka: 'Jupiter',
    karaka: 'Jupiter (Guru — abundance, elder allies, fulfillment of aims)',
    bhavatBhavam: '11th from 11th = 9th; 2nd from 10th (revenue and tangible rewards generated by career)',
    diurnalZone:
        'Upper-East celestial quadrant (~2–4h east of the Midheaven, ascending steadily toward culmination).',
    overview:
        'Signifies income, gains and revenue (Lābha/Āya), realization of ambitions (Siddhi/Prāpti), patrons and trusted friends (Mitra), and elder siblings (Jyeṣṭha). Hosting Jupiter\'s diurnal Joy (\'Good Spirit\') while ascending toward the Midheaven and overcoming the Ascendant by sextile (-60°), it rewards sustained effort as the strongest Upacaya house.',
    modernWarning:
        'Modern astrology reads the 11th as communities, collective networks, and future hopes without reducing it to Aquarius/Uranus.',
    aliases: ['labha', 'labha-bhava', 'aya', 'prapti', 'siddhi', 'jyeshtha', 'mitra', 'agathos-daimon', 'good-spirit', 'bonus-genius'],
  ),
  HouseKbMeta(
    number: 12,
    slug: '12',
    roman: 'XII',
    ordinal: '12th',
    ordinalWord: 'twelfth',
    sanskritSlug: 'vyaya',
    sanskritShort: 'Vyaya',
    sanskritIast: 'Vyaya Bhāva',
    devanagari: 'व्यय भाव',
    sanskritAlternates: 'Rihpha / Rippha (from Greek Rhiphe), Antya, Mokṣa, Śayana (Sleep), Bandhana',
    greekSlug: 'kakos-daimon',
    greekShort: 'Kakos Daimon',
    greekName: 'Κακὸς Δαίμων (Kakos Daimon — Bad Spirit) / Ἐχθροί (Hidden Foes)',
    latinName: 'Malus Genius / Carcer',
    angularity: 'Cadent (Apoklima)',
    wshAspect: 'In Aversion (-30°)',
    joy: 'Saturn (Diurnal)',
    ibnEzraScore: '+2 (Rank 11)',
    kalapurushaSign: 11,
    vedicClasses: 'Āpoklima (3,6,9,12) • Duḥsthāna / Trika • Parāśraya (2,12)',
    purushartha: 'Mokṣa',
    primaryKaraka: 'Saturn',
    karaka: 'Saturn (Śani — solitude, hardship) • sec: Ketu (Mokṣa liberation), Venus (bed comforts)',
    bhavatBhavam: '12th from 12th = 11th (selfless expenditure, charity, or release completes the cycle back to gain)',
    diurnalZone:
        'Upper-East cadent sector immediately above the Eastern Horizon (~0–2h after having risen above the Ascendant).',
    overview:
        'Governs expenditure and loss (Vyaya), renunciation and final liberation (Mokṣa), secluded places (retreats, hospitals, confinement/Bandhana), sleep and bed pleasures (Śayana), and distant exile. Standing cadent and in aversion (-30°) to the Ascendant—where Saturn has its diurnal Joy—its classical Sanskrit alias Rihpha directly transliterates Hellenistic vocabulary.',
    modernWarning:
        'Modern psychological readings explore dreams, unconscious patterns, compassion, and retreat without conflating the 12th House with Pisces/Neptune.',
    aliases: ['vyaya', 'vyaya-bhava', 'rihpha', 'rippha', 'antya', 'moksha', 'shayana', 'bandhana', 'kakos-daimon', 'bad-spirit', 'malus-genius'],
  ),
];

String houseSlugForIndex(int house0to11) {
  final i = ((house0to11 % 12) + 12) % 12;
  return kHouseKbCatalog[i].slugUri;
}

String houseSlugForNumber(int house1to12) => houseSlugForIndex(house1to12 - 1);

/// Resolves any canonical or alias House/Bhāva slug (`kb://houses/1`, `kb://bhavas/tanu`,
/// `kb://house/karma`, `kb://houses/horoskopos`, `parabola://v1/knowledge/houses/12th`)
/// into a 0-based index (`0..11`).
int? parseHouseSlugIndex(String raw) {
  final rest = _stripKbPrefix(raw, const ['houses/', 'house/', 'bhavas/', 'bhava/']);
  if (rest == null) return null;
  var clean = rest.trim().replaceAll('_', '-').replaceAll(' ', '-');
  if (clean.startsWith('house-')) {
    clean = clean.substring('house-'.length);
  } else if (clean.startsWith('bhava-')) {
    clean = clean.substring('bhava-'.length);
  }
  if (clean.endsWith('-bhava')) {
    clean = clean.substring(0, clean.length - '-bhava'.length);
  } else if (clean.endsWith('-house')) {
    clean = clean.substring(0, clean.length - '-house'.length);
  }
  var numStr = clean;
  for (final suffix in const ['st', 'nd', 'rd', 'th']) {
    if (numStr.endsWith(suffix)) {
      numStr = numStr.substring(0, numStr.length - suffix.length);
      break;
    }
  }
  final numVal = int.tryParse(numStr);
  if (numVal != null && numVal >= 1 && numVal <= 12) return numVal - 1;
  for (var i = 0; i < kHouseKbCatalog.length; i++) {
    final m = kHouseKbCatalog[i];
    if (m.roman.toLowerCase() == clean ||
        m.ordinalWord == clean ||
        m.sanskritSlug == clean ||
        m.greekSlug == clean ||
        m.aliases.contains(clean)) {
      return i;
    }
  }
  return null;
}

List<Map<String, dynamic>>? _cachedHouseArticles;

List<Map<String, dynamic>>? _cachedSignArticles;
List<Map<String, dynamic>>? _cachedDecanArticles;
List<Map<String, dynamic>>? _cachedNakshatraArticles;

List<Map<String, dynamic>> fallbackSignArticles() {
  if (_cachedSignArticles != null) return _cachedSignArticles!;
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < 12; i++) {
    final m = kZodiacSignKbCatalog[i];
    final modNote = m.modernRuler != null ? ' (Modern Co-Ruler: ${m.modernRuler})' : '';
    final dec1 = decanInfoFor(i, 1).chaldeanRuler;
    final dec2 = decanInfoFor(i, 2).chaldeanRuler;
    final dec3 = decanInfoFor(i, 3).chaldeanRuler;
    final naks = nakshatraSegmentsForSign(i)
        .map((seg) => kNakshatraKbCatalog[seg.nakshatraIndex])
        .toList();
    final key = 'sign_${m.slug}';
    out.add({
      'slug': m.slugUri,
      'category': 'signs',
      'title': '${m.glyph} ${m.name} (${m.sanskritName})',
      'subtitle': '${m.element} • ${m.modality} • Ruler: ${m.traditionalRuler}$modNote',
      'symbol': m.glyph,
      'astronomy': m.astronomyNote,
      'astrology':
          '${m.overview}\n\nDomicile Ruler: ${m.traditionalRuler}$modNote. Exaltation: ${m.exaltation}. Detriment: ${m.detriment}. Fall: ${m.fall}. Polarity: ${m.polarity}.',
      'preparationNotes':
          'Click any ${m.name} sector or degree badge on PARABOLA\'s Circular Wheel or Vedic Square to inspect its sign rulerships, overlapping Decans ($dec1/$dec2/$dec3), and Nakshatras (${naks.map((n) => n.name).join(', ')}).',
      'keywords': [m.name, m.sanskritName, m.element, m.modality, m.traditionalRuler, 'Zodiac Sign'],
      'relatedSlugs': [
        kZodiacSignKbCatalog[(i + 11) % 12].slugUri,
        kZodiacSignKbCatalog[(i + 1) % 12].slugUri,
        m.oppositeSlugUri,
        _bodySlugForName(m.traditionalRuler),
        decanSlugFor(i, 1),
        decanSlugFor(i, 2),
        decanSlugFor(i, 3),
        ...naks.map((n) => n.slugUri),
        'kb://traditions/essential-dignities-receptions',
        'kb://traditions/decans-faces',
      ],
      'imageAsset': m.imageAsset,
      'nasaId': 'PD-1824 • Urania\'s Mirror (${m.plateTitle})',
      'nasaCredit':
          'Sidney Hall — Urania\'s Mirror (${m.plateTitle}, London, 1824) • Public Domain',
      'nasaUrl': m.imageUrl,
      'scienceFacts': [
        {'label': 'Ecliptic Longitude', 'value': '${i * 30}°–${(i + 1) * 30}° (${m.name} / ${m.sanskritName})'},
        {'label': 'Element & Modality', 'value': '${m.element} • ${m.modality}'},
        {'label': 'Domicile Ruler', 'value': '${m.traditionalRuler}$modNote'},
        {'label': 'Exaltation / Fall', 'value': 'Exalt: ${m.exaltation} • Fall: ${m.fall}'},
        {'label': 'Dorothean Triplicity', 'value': 'Day: ${m.dayTriplicity} • Night: ${m.nightTriplicity} • Part: ${m.partTriplicity}'},
      ],
      'sources': const [
        'Ptolemy — Tetrabiblos (Essential Dignities & Zodiac Sectors)',
        'Dorotheus of Sidon — Carmen Astrologicum (Triplicities)',
        'Brihat Parashara Hora Shastra (Rashi Characteristics)',
      ],
      'deepLinkUri': 'parabola://v1/knowledge/signs/${m.slug}',
      'traditions': const ['astronomy', 'hellenistic', 'medieval', 'vedic'],
      'factoids': [
        {
          'id': 'builtin_astronomy_${key}_astro',
          'tradition': 'astronomy',
          'term': '30° Ecliptic Sector (${i * 30}°–${(i + 1) * 30}°)',
          'text': m.astronomyNote,
          'isUserContributed': false,
        },
        {
          'id': 'builtin_hellenistic_${key}_hellen',
          'tradition': 'hellenistic',
          'term': 'Domicile of ${m.traditionalRuler} & Dorothean Triplicity',
          'text':
              'Steered by ${m.traditionalRuler}; Exaltation: ${m.exaltation}; Detriment: ${m.detriment}; Fall: ${m.fall}. Triplicity lords: Day ${m.dayTriplicity}, Night ${m.nightTriplicity}, Participating ${m.partTriplicity}.',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_medieval_${key}_med',
          'tradition': 'medieval',
          'term': 'Three 10° Chaldean Faces ($dec1, $dec2, $dec3)',
          'text':
              'First Decan (0°–10°): $dec1; Second Decan (10°–20°): $dec2; Third Decan (20°–30°): $dec3.',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_vedic_${key}_vedic',
          'tradition': 'vedic',
          'term': 'Sidereal ${m.sanskritName} Rashi & Overlapping Nakshatras',
          'text':
              'Called ${m.sanskritName} in Jyotisha (${m.modality} Rashi). Houses the sidereal Nakshatra quarters of ${naks.map((n) => n.name).join(', ')}.',
          'isUserContributed': false,
        },
      ],
      'isUserContributed': false,
    });
  }
  _cachedSignArticles = out;
  return out;
}

List<Map<String, dynamic>> fallbackDecanArticles() {
  if (_cachedDecanArticles != null) return _cachedDecanArticles!;
  final out = <Map<String, dynamic>>[];
  for (var idx = 0; idx < 36; idx++) {
    final signIdx = idx ~/ 3;
    final dec = (idx % 3) + 1;
    final d = decanInfoFor(signIdx, dec);
    final sign = d.sign;
    final prevIdx = idx == 0 ? 35 : idx - 1;
    final nextIdx = idx == 35 ? 0 : idx + 1;
    final key = 'dec_${sign.slug}_$dec';
    out.add({
      'slug': d.slugUri,
      'category': 'decans',
      'title': '${sign.glyph} ${sign.name} Decan ${d.roman} (${d.startDeg}°–${d.endDeg}°)',
      'subtitle':
          'Chaldean Face: ${d.chaldeanRuler} • D-3 Triplicity: ${d.d3Sign.name} (${d.d3Sign.traditionalRuler})',
      'symbol': sign.glyph,
      'astronomy':
          'Uniform 10° ecliptic segment covering ${d.startDeg}°00′–${d.endDeg}°00′ ${sign.name} (absolute longitude ${d.absStartDeg}°–${d.absEndDeg}°, Decan #${idx + 1} of 36).',
      'astrology':
          'Combines ${sign.name} (${sign.element} • ${sign.modality}, governed by ${sign.traditionalRuler}) with the sub-rulership of ${d.chaldeanRuler}\'s Chaldean Face and the ${d.d3Sign.name} Triplicity / Vedic Drekkana D-3 (${d.d3Sign.traditionalRuler}). Planets here filter ${sign.name} themes through ${d.chaldeanRuler}\'s agency.',
      'preparationNotes':
          'Enable Zodiac Ring Style -> 36 Decans (10°) in Chart Defaults to view Chaldean ruler glyphs directly on the inner wheel ring and hover/click any 10° wedge.',
      'keywords': [
        '${sign.name} Decan $dec',
        '${d.chaldeanRuler} Face',
        '${d.d3Sign.name} D-3',
        sign.name,
        'Decan',
        'Face',
      ],
      'relatedSlugs': [
        decanSlugFor(prevIdx ~/ 3, (prevIdx % 3) + 1),
        decanSlugFor(nextIdx ~/ 3, (nextIdx % 3) + 1),
        sign.slugUri,
        _bodySlugForName(d.chaldeanRuler),
        d.d3Sign.slugUri,
        'kb://traditions/decans-faces',
      ],
      'imageAsset': sign.imageAsset,
      'nasaId': 'PD-1824 • Urania\'s Mirror (${sign.plateTitle})',
      'nasaCredit':
          'Sidney Hall — Urania\'s Mirror (${sign.plateTitle}, London, 1824) • Public Domain',
      'nasaUrl': sign.imageUrl,
      'scienceFacts': [
        {'label': 'Sign Span', 'value': '${d.startDeg}°–${d.endDeg}° ${sign.name} (Decan ${d.roman} / 3)'},
        {'label': 'Absolute Ecliptic', 'value': '${d.absStartDeg}°–${d.absEndDeg}° (Face #${idx + 1} of 36)'},
        {'label': 'Chaldean Face Ruler', 'value': d.chaldeanRuler},
        {
          'label': 'Triplicity / Drekkana D-3',
          'value': '${d.d3Sign.glyph} ${d.d3Sign.name} (Lord: ${d.d3Sign.traditionalRuler})',
        },
      ],
      'sources': const [
        'Firmicus Maternus — Mathesis (36 Decans)',
        'William Lilly — Christian Astrology (Chaldean Faces)',
        'Brihat Parashara Hora Shastra — Drekkana (D-3)',
      ],
      'deepLinkUri': 'parabola://v1/knowledge/decans/${sign.slug}-$dec',
      'traditions': const ['hellenistic', 'medieval', 'vedic', 'astronomy'],
      'factoids': [
        {
          'id': 'builtin_hellenistic_${key}_face',
          'tradition': 'hellenistic',
          'term': 'Chaldean Face Ruler: ${d.chaldeanRuler} (Face #${idx + 1}/36)',
          'text':
              '${sign.name} Decan $dec spans ${d.startDeg}°–${d.endDeg}° ${sign.name}. Under descending Chaldean planetary speed (♄ ♃ ♂ ☉ ♀ ☿ ☽ starting at 0° Aries with Mars), a planet positioned here receives minor essential dignity (+1 Face) when it is ${d.chaldeanRuler}.',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_vedic_${key}_d3',
          'tradition': 'vedic',
          'term': 'Drekkana (D-3) Harmonic: ${d.d3Sign.name} (${d.d3Sign.sanskritName})',
          'text':
              'In Vedic Parashari Drekkana (D-3) and modern element-triplicity decanates, the ${d.roman} decan of ${sign.name} (${sign.sanskritName}) projects harmonically into ${d.d3Sign.name} (${d.d3Sign.sanskritName}, governed by ${d.d3Sign.traditionalRuler}).',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_astronomy_${key}_astro',
          'tradition': 'astronomy',
          'term': 'Ecliptic Partition ${d.absStartDeg}°–${d.absEndDeg}°',
          'text':
              'Represents a uniform 10° ecliptic arc (1/36 of the celestial circle) aligned with ancient Egyptian 10-day heliacal decanal calendars.',
          'isUserContributed': false,
        },
      ],
      'isUserContributed': false,
    });
  }
  _cachedDecanArticles = out;
  return out;
}

List<Map<String, dynamic>> fallbackNakshatraArticles() {
  if (_cachedNakshatraArticles != null) return _cachedNakshatraArticles!;
  final out = <Map<String, dynamic>>[];
  for (var idx = 0; idx < 27; idx++) {
    final m = kNakshatraKbCatalog[idx];
    final startMin = idx * 800;
    final endMin = (idx + 1) * 800;
    final startDeg = startMin / 60.0;
    final endDeg = endMin / 60.0;
    final spanLabel = m.spanLabel;
    final signStart = (startMin ~/ 1800) % 12;
    final signEnd = ((endMin - 1) ~/ 1800) % 12;
    final padaSigns = [
      for (var p = 1; p <= 4; p++) 'P$p: ${nakshatraPadaSignName(idx, p)}',
    ];
    final key = 'nak_${m.shortCode.toLowerCase()}';
    out.add({
      'slug': m.slugUri,
      'category': 'nakshatras',
      'title': '${m.name} (${m.shortCode}) — Nakshatra #${idx + 1}',
      'subtitle':
          'Lord: ${m.lord} (${m.vimshottariYears}y) • Deity: ${m.deity} • ${m.symbolName}',
      'symbol': m.shortCode,
      'astronomy':
          'Exact sidereal lunar mansion spanning $spanLabel (${startDeg.toStringAsFixed(2)}°–${endDeg.toStringAsFixed(2)}° absolute sidereal longitude). Marker Yogatārā star: ${m.yogatra}. Divided into 4 equal Padas of 3°20′ (${padaSigns.join(', ')}).',
      'astrology':
          '${m.interpretation}\n\nPresiding Deity: ${m.deity}. Traditional Emblem: ${m.symbolName} (Temperament: ${m.gana} Gana). Characteristic Shakti: ${m.shakti}.',
      'preparationNotes':
          'Toggle Nakshatras on PARABOLA\'s Circular Wheel or North/South Indian Square charts (shifted automatically by Lahiri ayanamsa on tropical charts) and click this sector or its pictogram anywhere to jump directly here.',
      'keywords': [m.name, m.shortCode, m.lord, m.deity, m.symbolName, m.yogatra, 'Nakshatra'],
      'relatedSlugs': [
        kNakshatraKbCatalog[(idx + 26) % 27].slugUri,
        kNakshatraKbCatalog[(idx + 1) % 27].slugUri,
        kZodiacSignKbCatalog[signStart].slugUri,
        if (signEnd != signStart) kZodiacSignKbCatalog[signEnd].slugUri,
        _bodySlugForName(m.lord),
        'kb://traditions/nakshatras-lunar-mansions',
        'kb://traditions/vimshottari-dasha',
      ],
      'imageAsset': 'assets/knowledge/nasa/moon.jpg',
      'nasaId': 'GSFC_20171208_Archive_e000868',
      'nasaCredit': 'NASA / Goddard Space Flight Center / LRO',
      'nasaUrl': 'https://science.nasa.gov/moon/',
      'scienceFacts': [
        {'label': 'Sidereal Span', 'value': spanLabel},
        {'label': 'Absolute Sidereal Arc', 'value': '${startDeg.toStringAsFixed(2)}°–${endDeg.toStringAsFixed(2)}° (Mansion #${idx + 1}/27)'},
        {'label': 'Vimshottari Lord', 'value': '${m.lord} (${m.vimshottariYears}-yr Mahadasha)'},
        {'label': 'Yogatārā (Marker Star)', 'value': m.yogatra},
        {'label': 'Deity & Symbol', 'value': '${m.deity} • ${m.symbolName} (${m.gana})'},
        {'label': 'Navamsha Padas (3°20′ ea.)', 'value': padaSigns.join(' | ')},
      ],
      'sources': const [
        'Vedanga Jyotisha / Taittiriya Brahmana (27 Nakshatras)',
        'Brihat Parashara Hora Shastra (Vimshottari & Navamsha Padas)',
        'Sūrya Siddhānta (Yogatārā Junction Star Longitudes)',
      ],
      'deepLinkUri': 'parabola://v1/knowledge/nakshatras/${m.slug}',
      'traditions': const ['vedic', 'astronomy'],
      'factoids': [
        {
          'id': 'builtin_vedic_${key}_jyotish',
          'tradition': 'vedic',
          'term': 'Deity: ${m.deity} • Shakti: ${m.shakti} • Vimshottari: ${m.lord} (${m.vimshottariYears}y)',
          'text': '${m.interpretation} Navamsha (D-9) quarters: ${padaSigns.join(' • ')}.',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_astronomy_${key}_astro',
          'tradition': 'astronomy',
          'term': '13°20′ Sidereal Sector • Yogatārā: ${m.yogatra}',
          'text':
              'Precisely spans $spanLabel along the sidereal ecliptic (360° / 27 = 13°20′ per lunar day; each Pada equals one exact ninth of a 30° Rashi = 3°20′).',
          'isUserContributed': false,
        },
      ],
      'isUserContributed': false,
    });
  }
  _cachedNakshatraArticles = out;
  return out;
}

/// Returns the cached offline fallback list of all 12 House / Bhāva KB articles.
List<Map<String, dynamic>> fallbackHouseArticles() {
  if (_cachedHouseArticles != null) return _cachedHouseArticles!;
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < 12; i++) {
    final m = kHouseKbCatalog[i];
    final signKp = kZodiacSignKbCatalog[m.kalapurushaSign];
    final opp = kHouseKbCatalog[(i + 6) % 12];
    final joyLabel = m.joy ?? 'None (No Planetary Joy)';
    final key = 'house_${m.slug}';
    final relatedSlugs = <String>[
      kHouseKbCatalog[(i + 11) % 12].slugUri,
      kHouseKbCatalog[(i + 1) % 12].slugUri,
      opp.slugUri,
      _bodySlugForName(m.primaryKaraka),
      signKp.slugUri,
      'kb://traditions/annual-profections',
      'kb://traditions/vedic-square-charts',
      if (m.joy != null) 'kb://traditions/sect-hairesis',
    ];
    out.add({
      'slug': m.slugUri,
      'category': 'houses',
      'title': 'House ${m.roman} (${m.ordinal}) — ${m.sanskritIast} • ${m.greekShort}',
      'subtitle':
          '${m.angularity} • ${m.wshAspect} • Puruṣārtha: ${m.purushartha} • Kāraka: ${m.primaryKaraka}',
      'symbol': m.roman,
      'astronomy':
          '${m.diurnalZone} Note the distinction between Whole Sign Houses (where each 30° sign functions as an intact Bhāva/Topos counted from the rising sign) and quadrant house systems (Placidus, Porphyry, Śrīpati, Campanus, Regiomontanus) that subdivide the diurnal semicircle.',
      'astrology':
          '${m.overview}\n\nGreek Topos: ${m.greekName} | Latin Domus: ${m.latinName}.\nJyotisha Class: ${m.vedicClasses} | Puruṣārtha: ${m.purushartha} | Naisargika Kāraka: ${m.karaka}.\nClassical Sanskrit Alternates: ${m.sanskritAlternates}.',
      'preparationNotes':
          'Inspect any House ${m.ordinal} planet badge in the Chart Inspector or tap \'House ${m.number}\' under Details → HOUSE CUSPS to jump directly to ${m.sanskritIast} (${m.greekShort}) or compare its ${opp.ordinal} House axis.',
      'keywords': [
        'House ${m.number}',
        m.ordinal,
        m.roman,
        m.sanskritIast,
        m.sanskritSlug,
        m.greekShort,
        m.purushartha,
        'House / Bhāva',
      ],
      'relatedSlugs': relatedSlugs,
      'imageAsset': signKp.imageAsset,
      'nasaId': 'PD-1824 • Urania\'s Mirror (${signKp.plateTitle})',
      'nasaCredit':
          'Sidney Hall — Urania\'s Mirror (${signKp.plateTitle}, London, 1824; Kālapuruṣa: ${signKp.name}) • Public Domain',
      'nasaUrl': signKp.imageUrl,
      'scienceFacts': [
        {
          'label': 'Hellenistic Angularity & Aspect',
          'value': '${m.angularity} • ${m.wshAspect} from ASC',
        },
        {
          'label': 'Planetary Joy / Ibn Ezra',
          'value': '$joyLabel • Ibn Ezra Strength: ${m.ibnEzraScore}',
        },
        {
          'label': 'Sanskrit Bhāva & Kālapuruṣa',
          'value':
              '${m.sanskritIast} (${m.devanagari}) • Kālapuruṣa: ${signKp.sanskritName} (${signKp.name})',
        },
        {
          'label': 'Vedic Class & Puruṣārtha',
          'value': '${m.vedicClasses} • Puruṣārtha: ${m.purushartha}',
        },
        {
          'label': 'Naisargika Kāraka',
          'value': m.karaka,
        },
        {
          'label': 'Bhāvāt Bhāvam (Opposite House)',
          'value':
              '${m.bhavatBhavam} • Axis Opposite: ${opp.ordinal} House (${opp.sanskritIast})',
        },
      ],
      'sources': const [
        'Bṛhat Parāśara Horā Śāstra (Ch. 11 Bhāva Viveka, Ch. 32 Kārakas, Ch. 44 Mārakas)',
        'Mantreśvara — Phaladīpikā (Ch. 1 & 15) • Varāhamihira — Bṛhat Jātaka (1.15–16)',
        'Vettius Valens — Anthology • Firmicus Maternus — Mathesis (Topoi & Joys)',
        'Abraham Ibn Ezra — Beginning of Wisdom (Domus Strengths & Angularity)',
      ],
      'deepLinkUri': 'parabola://v1/knowledge/houses/${m.slug}',
      'traditions': const ['astronomy', 'hellenistic', 'medieval', 'vedic', 'modern'],
      'factoids': [
        {
          'id': 'builtin_astronomy_${key}_astro',
          'tradition': 'astronomy',
          'term': 'Diurnal Sector — ${m.ordinal} House (${m.roman})',
          'text': m.diurnalZone,
          'isUserContributed': false,
        },
        {
          'id': 'builtin_hellenistic_${key}_hellen',
          'tradition': 'hellenistic',
          'term': '${m.greekName} • ${m.angularity} • Joy: $joyLabel',
          'text':
              'Aspect to rising degree: ${m.wshAspect}. In Annual Profections, turning toward the ${m.ordinal} House places its domicile lord in command as Lord of the Year.',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_medieval_${key}_med',
          'tradition': 'medieval',
          'term': 'Domus ${m.roman}: ${m.latinName} (${m.ibnEzraScore})',
          'text':
              'Medieval strength rubric (Ibn Ezra / Alcabitius): ${m.ibnEzraScore}. ${m.overview}',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_vedic_${key}_vedic',
          'tradition': 'vedic',
          'term': '${m.sanskritIast} (${m.devanagari}) • ${m.purushartha}',
          'text':
              'Classical names: ${m.sanskritAlternates}. Structural groups: ${m.vedicClasses}. Naisargika Kāraka: ${m.karaka}. Bhāvāt Bhāvam: ${m.bhavatBhavam}. (BPHS Ch. 11 & 32; Phaladīpikā Ch. 1 & 15; Bṛhat Jātaka 1.15.)',
          'isUserContributed': false,
        },
        {
          'id': 'builtin_modern_${key}_mod',
          'tradition': 'modern',
          'term': 'Modern Psychological Lens & Anti-Alphabet Boundary (${m.ordinal})',
          'text': m.modernWarning,
          'isUserContributed': false,
        },
      ],
      'isUserContributed': false,
    });
  }
  _cachedHouseArticles = out;
  return out;
}
