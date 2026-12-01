import '../ffi_bridge.dart';

const Map<int, int> _kSignDomicileRulerId = {
  0: 4, // Aries -> Mars
  1: 3, // Taurus -> Venus
  2: 2, // Gemini -> Mercury
  3: 1, // Cancer -> Moon
  4: 0, // Leo -> Sun
  5: 2, // Virgo -> Mercury
  6: 3, // Libra -> Venus
  7: 4, // Scorpio -> Mars
  8: 5, // Sagittarius -> Jupiter
  9: 6, // Capricorn -> Saturn
  10: 6, // Aquarius -> Saturn
  11: 5, // Pisces -> Jupiter
};

double _norm360(double deg) {
  final m = deg % 360.0;
  return m < 0 ? m + 360.0 : m;
}

int _houseForLon(double lon, List<double> cusps, {String hsys = 'W'}) {
  final n = _norm360(lon);
  if (cusps.length < 13) {
    return ((n / 30.0).floor() % 12) + 1;
  }
  if (hsys.toUpperCase() == 'W') {
    final ascSign = (_norm360(cusps[1]) / 30.0).floor() % 12;
    final pSign = (n / 30.0).floor() % 12;
    return ((pSign - ascSign) % 12) + 1;
  }
  for (int h = 1; h <= 12; h++) {
    final c1 = _norm360(cusps[h]);
    final c2 = _norm360(cusps[h == 12 ? 1 : h + 1]);
    if (c1 <= c2) {
      if (n >= c1 && n < c2) return h;
    } else {
      if (n >= c1 || n < c2) return h;
    }
  }
  return 1;
}

class _FallbackPartDef {
  final String id;
  final String name;
  final String category;
  final String dayText;
  final String? nightText;
  final bool traditional;
  final double? Function(_FallbackChartCtx ctx, bool isDay,
      double? fortuneLon, double? spiritLon) compute;

  const _FallbackPartDef({
    required this.id,
    required this.name,
    required this.category,
    required this.dayText,
    this.nightText,
    required this.traditional,
    required this.compute,
  });

  bool get reversesAtNight => nightText != null;
}

class _FallbackChartCtx {
  final Map<int, double> bodyLon;
  final List<double> cusps;
  final double asc;
  final double mc;
  final double dsc;
  final double ic;
  final String hsys;

  _FallbackChartCtx(this.bodyLon, this.cusps, this.asc, this.mc, this.hsys)
      : dsc = _norm360(asc + 180.0),
        ic = _norm360(mc + 180.0);

  double? body(int id) => bodyLon[id];
  double? cusp(int h) => cusps.length > h ? _norm360(cusps[h]) : null;
  double? rulerOfHouse(int h) {
    final c = cusp(h);
    if (c == null) return null;
    final s = (c / 30.0).floor() % 12;
    return bodyLon[_kSignDomicileRulerId[s] ?? 0];
  }
}

double? _tri(double? a, double? b, double? c) {
  if (a == null || b == null || c == null) return null;
  return _norm360(a + b - c);
}

final List<_FallbackPartDef> _kFallbackParts = [
  _FallbackPartDef(
    id: 'fortune',
    name: 'Fortune',
    category: 'Hermetic',
    dayText: 'ASC + Moon - Sun',
    nightText: 'ASC + Sun - Moon',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, c.body(1), c.body(0)) : _tri(c.asc, c.body(0), c.body(1)),
  ),
  _FallbackPartDef(
    id: 'spirit',
    name: 'Spirit',
    category: 'Hermetic',
    dayText: 'ASC + Sun - Moon',
    nightText: 'ASC + Moon - Sun',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, c.body(0), c.body(1)) : _tri(c.asc, c.body(1), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'eros_hermetic',
    name: 'Eros (Hermetic)',
    category: 'Hermetic',
    dayText: 'ASC + Venus - Spirit',
    traditional: true,
    compute: (c, _, _, sp) => _tri(c.asc, c.body(3), sp),
  ),
  _FallbackPartDef(
    id: 'victory_hermetic',
    name: 'Victory (Hermetic)',
    category: 'Hermetic',
    dayText: 'ASC + Jupiter - Spirit',
    traditional: true,
    compute: (c, _, _, sp) => _tri(c.asc, c.body(5), sp),
  ),
  _FallbackPartDef(
    id: 'necessity_hermetic',
    name: 'Necessity (Hermetic)',
    category: 'Hermetic',
    dayText: 'ASC + Mercury - Spirit',
    traditional: true,
    compute: (c, _, _, sp) => _tri(c.asc, c.body(2), sp),
  ),
  _FallbackPartDef(
    id: 'courage_hermetic',
    name: 'Courage (Hermetic)',
    category: 'Hermetic',
    dayText: 'ASC + Mars - Spirit',
    traditional: true,
    compute: (c, _, _, sp) => _tri(c.asc, c.body(4), sp),
  ),
  _FallbackPartDef(
    id: 'nemesis_hermetic',
    name: 'Nemesis (Hermetic)',
    category: 'Hermetic',
    dayText: 'ASC + Saturn - Spirit',
    traditional: true,
    compute: (c, _, _, sp) => _tri(c.asc, c.body(6), sp),
  ),
  _FallbackPartDef(
    id: 'ability',
    name: 'Ability',
    category: 'Mind & Spirit',
    dayText: 'ASC + Mars - Ruler of ASC',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(4), c.rulerOfHouse(1)),
  ),
  _FallbackPartDef(
    id: 'astrology',
    name: 'Astrology',
    category: 'Mind & Spirit',
    dayText: 'ASC + Uranus - Mercury',
    traditional: false,
    compute: (c, _, _, _) => _tri(c.asc, c.body(7), c.body(2)),
  ),
  _FallbackPartDef(
    id: 'love',
    name: 'Love',
    category: 'Love & Family',
    dayText: 'ASC + Venus - Sun',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(3), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'marriage',
    name: 'Marriage',
    category: 'Love & Family',
    dayText: 'ASC + Cusp 7th - Venus',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.cusp(7), c.body(3)),
  ),
  _FallbackPartDef(
    id: 'marriage_of_man_1',
    name: 'Marriage of Man (1)',
    category: 'Love & Family',
    dayText: 'ASC + Venus - Saturn',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(3), c.body(6)),
  ),
  _FallbackPartDef(
    id: 'marriage_of_woman_1',
    name: 'Marriage of Woman (1)',
    category: 'Love & Family',
    dayText: 'ASC + Saturn - Venus',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(6), c.body(3)),
  ),
  _FallbackPartDef(
    id: 'children',
    name: 'Children',
    category: 'Love & Family',
    dayText: 'ASC + Saturn - Jupiter',
    nightText: 'ASC + Jupiter - Saturn',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, c.body(6), c.body(5)) : _tri(c.asc, c.body(5), c.body(6)),
  ),
  _FallbackPartDef(
    id: 'father',
    name: 'Father',
    category: 'Love & Family',
    dayText: 'ASC + Sun - Saturn',
    nightText: 'ASC + Saturn - Sun',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, c.body(0), c.body(6)) : _tri(c.asc, c.body(6), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'mother_2',
    name: 'Mother (2)',
    category: 'Love & Family',
    dayText: 'ASC + Moon - Venus',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(1), c.body(3)),
  ),
  _FallbackPartDef(
    id: 'friends_1',
    name: 'Friends (1)',
    category: 'Love & Family',
    dayText: 'ASC + Moon - Venus',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(1), c.body(3)),
  ),
  _FallbackPartDef(
    id: 'vocation',
    name: 'Vocation',
    category: 'Career & Wealth',
    dayText: 'MC + Moon - Sun',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.mc, c.body(1), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'fame',
    name: 'Fame',
    category: 'Career & Wealth',
    dayText: 'ASC + Jupiter - Sun',
    nightText: 'ASC + Sun - Jupiter',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, c.body(5), c.body(0)) : _tri(c.asc, c.body(0), c.body(5)),
  ),
  _FallbackPartDef(
    id: 'honour',
    name: 'Honour',
    category: 'Career & Wealth',
    dayText: 'ASC + 19° Aries - Sun',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, 19.0, c.body(0)),
  ),
  _FallbackPartDef(
    id: 'possessions',
    name: 'Possessions',
    category: 'Career & Wealth',
    dayText: 'ASC + Cusp 2nd - Ruler 2nd',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.cusp(2), c.rulerOfHouse(2)),
  ),
  _FallbackPartDef(
    id: 'commerce_1',
    name: 'Commerce (1)',
    category: 'Career & Wealth',
    dayText: 'ASC + Mercury - Sun',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(2), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'inheritance_1',
    name: 'Inheritance (1)',
    category: 'Career & Wealth',
    dayText: 'ASC + Moon - Saturn',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(1), c.body(6)),
  ),
  _FallbackPartDef(
    id: 'increase',
    name: 'Increase',
    category: 'Career & Wealth',
    dayText: 'ASC + Jupiter - Sun',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(5), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'knowledge',
    name: 'Knowledge',
    category: 'Mind & Spirit',
    dayText: 'ASC + Moon - Mercury',
    nightText: 'ASC + Mercury - Moon',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, c.body(1), c.body(2)) : _tri(c.asc, c.body(2), c.body(1)),
  ),
  _FallbackPartDef(
    id: 'understanding',
    name: 'Understanding',
    category: 'Mind & Spirit',
    dayText: 'ASC + Mars - Mercury',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(4), c.body(2)),
  ),
  _FallbackPartDef(
    id: 'genius',
    name: 'Genius',
    category: 'Mind & Spirit',
    dayText: 'ASC + Sun - Neptune',
    traditional: false,
    compute: (c, _, _, _) => _tri(c.asc, c.body(0), c.body(8)),
  ),
  _FallbackPartDef(
    id: 'death_delay',
    name: 'Death / Delay',
    category: 'Health & Crisis',
    dayText: 'ASC + Cusp 8th - Moon',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.cusp(8), c.body(1)),
  ),
  _FallbackPartDef(
    id: 'sickness',
    name: 'Sickness',
    category: 'Health & Crisis',
    dayText: 'ASC + Mars - Saturn',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(4), c.body(6)),
  ),
  _FallbackPartDef(
    id: 'secret_enemies_1',
    name: 'Secret Enemies (1)',
    category: 'Health & Crisis',
    dayText: 'ASC + Cusp 12th - Ruler 12th',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.cusp(12), c.rulerOfHouse(12)),
  ),
  _FallbackPartDef(
    id: 'journeys_land',
    name: 'Journeys (Land)',
    category: 'Travel & Destiny',
    dayText: 'ASC + Cusp 9th - Ruler 9th',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.cusp(9), c.rulerOfHouse(9)),
  ),
  _FallbackPartDef(
    id: 'journeys_water',
    name: 'Journeys (Water)',
    category: 'Travel & Destiny',
    dayText: 'ASC + 15° Cancer - Saturn',
    nightText: 'ASC + Saturn - 15° Cancer',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.asc, 105.0, c.body(6)) : _tri(c.asc, c.body(6), 105.0),
  ),
  _FallbackPartDef(
    id: 'destiny',
    name: 'Destiny',
    category: 'Travel & Destiny',
    dayText: 'MC + Sun - Moon',
    nightText: 'MC + Moon - Sun',
    traditional: true,
    compute: (c, day, _, _) =>
        day ? _tri(c.mc, c.body(0), c.body(1)) : _tri(c.mc, c.body(1), c.body(0)),
  ),
  _FallbackPartDef(
    id: 'luck',
    name: 'Luck',
    category: 'Travel & Destiny',
    dayText: 'ASC + Moon - Jupiter',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.asc, c.body(1), c.body(5)),
  ),
  _FallbackPartDef(
    id: 'sudden_advancement',
    name: 'Sudden Advancement',
    category: 'Travel & Destiny',
    dayText: 'ASC + Fortune - Saturn',
    traditional: true,
    compute: (c, _, fort, _) => _tri(c.asc, fort, c.body(6)),
  ),
  _FallbackPartDef(
    id: 'legal_affairs',
    name: 'Legal Affairs',
    category: 'General',
    dayText: 'Cusp 9th + Cusp 3rd - Venus',
    traditional: true,
    compute: (c, _, _, _) => _tri(c.cusp(9), c.cusp(3), c.body(3)),
  ),
];

List<Map<String, dynamic>> fallbackListArabicPartsCatalog({
  String? query,
  String? category,
  bool traditionalOnly = false,
}) {
  final q = query?.trim().toLowerCase() ?? '';
  final cat = category?.trim().toLowerCase() ?? '';
  return _kFallbackParts
      .where((d) {
        if (traditionalOnly && !d.traditional) return false;
        if (cat.isNotEmpty && cat != 'all' && d.category.toLowerCase() != cat) {
          return false;
        }
        if (q.isNotEmpty &&
            !d.name.toLowerCase().contains(q) &&
            !d.id.toLowerCase().contains(q) &&
            !d.category.toLowerCase().contains(q) &&
            !d.dayText.toLowerCase().contains(q) &&
            !(d.nightText?.toLowerCase().contains(q) ?? false)) {
          return false;
        }
        return true;
      })
      .map((d) => <String, dynamic>{
            'id': d.id,
            'name': d.name,
            'category': d.category,
            'formulaDayText': d.dayText,
            if (d.nightText != null) 'formulaNightText': d.nightText,
            'reversesAtNight': d.reversesAtNight,
            'isTraditional': d.traditional,
            'requiresHouses': true,
          })
      .toList();
}

Map<int, double> _ensureFallbackBodies(
  double jdUt,
  List<Map<String, dynamic>> planets,
) {
  final bodyLon = <int, double>{};
  for (final p in planets) {
    final id = (p['id'] as num?)?.toInt();
    final lon = (p['lon'] as num?)?.toDouble();
    if (id != null && lon != null) bodyLon[id] = _norm360(lon);
  }
  if (bodyLon.isNotEmpty) return bodyLon;
  final d = jdUt - 2451545.0;
  return {
    0: _norm360(280.46 + 0.9856474 * d), // Sun
    1: _norm360(218.32 + 13.176396 * d), // Moon
    2: _norm360(252.25 + 4.09233445 * d), // Mercury
    3: _norm360(181.98 + 1.60213034 * d), // Venus
    4: _norm360(355.43 + 0.52402068 * d), // Mars
    5: _norm360(34.35 + 0.08309121 * d), // Jupiter
    6: _norm360(50.08 + 0.03344414 * d), // Saturn
    7: _norm360(314.05 + 0.01172581 * d), // Uranus
    8: _norm360(304.35 + 0.00598103 * d), // Neptune
    9: _norm360(238.96 + 0.00396444 * d), // Pluto
  };
}

List<double> _ensureFallbackCusps(List<double> cusps) {
  if (cusps.length >= 13) return cusps;
  return List<double>.generate(13, (i) => i == 0 ? 0.0 : ((i - 1) * 30.0) % 360.0);
}

Map<String, dynamic> fallbackComputeArabicParts({
  required double jdUt,
  required String hsys,
  required List<Map<String, dynamic>> planets,
  required List<double> cusps,
  required bool isDayChart,
  String? query,
  String? category,
  bool traditionalOnly = false,
  String lotPolarityMode = 'day_night',
  List<String> includeIds = const [],
}) {
  final bodyLon = _ensureFallbackBodies(jdUt, planets);
  final effCusps = _ensureFallbackCusps(cusps);
  final asc = _norm360(effCusps[1]);
  final mc = _norm360(effCusps[10]);
  final ctx = _FallbackChartCtx(bodyLon, effCusps, asc, mc, hsys);

  final effectiveDay = switch (lotPolarityMode) {
    'always_day' => true,
    'always_night' => false,
    _ => isDayChart,
  };
  final fortuneLon = effectiveDay
      ? _tri(asc, ctx.body(1), ctx.body(0))
      : _tri(asc, ctx.body(0), ctx.body(1));
  final spiritLon = effectiveDay
      ? _tri(asc, ctx.body(0), ctx.body(1))
      : _tri(asc, ctx.body(1), ctx.body(0));

  final q = query?.trim().toLowerCase() ?? '';
  final cat = category?.trim().toLowerCase() ?? '';
  final incLower = includeIds.map((e) => e.trim().toLowerCase()).toSet();

  final partsOut = <Map<String, dynamic>>[];
  for (final d in _kFallbackParts) {
    if (incLower.isNotEmpty &&
        !incLower.contains(d.id.toLowerCase()) &&
        !incLower.contains(d.name.toLowerCase())) {
      continue;
    }
    if (traditionalOnly && !d.traditional) continue;
    if (cat.isNotEmpty && cat != 'all' && d.category.toLowerCase() != cat) {
      continue;
    }
    if (q.isNotEmpty &&
        !d.name.toLowerCase().contains(q) &&
        !d.id.toLowerCase().contains(q) &&
        !d.category.toLowerCase().contains(q) &&
        !d.dayText.toLowerCase().contains(q) &&
        !(d.nightText?.toLowerCase().contains(q) ?? false)) {
      continue;
    }
    final lon = d.compute(ctx, effectiveDay, fortuneLon, spiritLon);
    if (lon == null) continue;
    final dms = lonToZodiacDms(lon);
    partsOut.add(<String, dynamic>{
      'id': d.id,
      'name': d.name,
      'category': d.category,
      'formulaSummary': effectiveDay ? d.dayText : (d.nightText ?? d.dayText),
      'reversesAtNight': d.reversesAtNight,
      'isTraditional': d.traditional,
      'lon': lon,
      'signIndex': dms.signIndex,
      'signName': dms.signName,
      'deg': dms.deg,
      'min': dms.min,
      'sec': dms.sec,
      'house': _houseForLon(lon, effCusps, hsys: hsys),
    });
  }

  return {
    'jdUt': jdUt,
    'zodiacMode': 'tropical',
    'isDayChart': isDayChart,
    'polarityApplied': lotPolarityMode,
    'effectiveDayFormula': effectiveDay,
    'totalCatalogCount': _kFallbackParts.length,
    'parts': partsOut,
  };
}

class _FallbackStarDef {
  final String id;
  final String name;
  final String bayer;
  final String constellation;
  final double mag;
  final String nature;
  final String brief;
  final bool royal;
  final bool behenian;
  final bool major30;
  final double lonJ2000;
  final double latJ2000;

  const _FallbackStarDef(
    this.id,
    this.name,
    this.bayer,
    this.constellation,
    this.mag,
    this.nature,
    this.brief, {
    this.royal = false,
    this.behenian = false,
    this.major30 = true,
    required this.lonJ2000,
    required this.latJ2000,
  });
}

const List<_FallbackStarDef> _kFallbackStars = [
  _FallbackStarDef('gam_peg', 'Algenib', 'γ Peg', 'Pegasus', 2.83,
      'Mars • Mercury', 'Sharp intellect, outspoken conviction, and impulsive ambition.',
      major30: false, lonJ2000: 9.15, latJ2000: 12.60),
  _FallbackStarDef('bet_per', 'Algol', 'β Per', 'Perseus', 2.09,
      'Saturn • Jupiter', 'Behenian eclipsing binary; fierce intensity and focus.',
      behenian: true, lonJ2000: 56.17, latJ2000: 22.42),
  _FallbackStarDef('eta_tau', 'Alcyone', 'η Tau', 'Taurus', 2.85,
      'Moon • Mars', 'Central Pleiad; keen vision and mystic insight.',
      behenian: true, lonJ2000: 60.00, latJ2000: 4.05),
  _FallbackStarDef('alf_tau', 'Aldebaran', 'α Tau', 'Taurus', 0.87, 'Mars',
      'Royal Watcher of the East; honor through steadfast integrity.',
      royal: true, behenian: true, lonJ2000: 69.79, latJ2000: -5.47),
  _FallbackStarDef('bet_ori', 'Rigel', 'β Ori', 'Orion', 0.18,
      'Jupiter • Saturn', 'Foot of Orion; inventive mastery and craftsmanship.',
      lonJ2000: 76.83, latJ2000: -31.12),
  _FallbackStarDef('alf_aur', 'Capella', 'α Aur', 'Auriga', 0.08,
      'Mars • Mercury', 'Behenian Goat Star; curiosity and swift learning.',
      behenian: true, lonJ2000: 81.86, latJ2000: 22.87),
  _FallbackStarDef('alf_ori', 'Betelgeuse', 'α Ori', 'Orion', 0.45,
      'Mars • Mercury', 'Shoulder of Orion; martial distinction and initiative.',
      lonJ2000: 88.75, latJ2000: -16.03),
  _FallbackStarDef('alf_cma', 'Sirius', 'α CMa', 'Canis Major', -1.46,
      'Jupiter • Mars', 'Brightest night star & Behenian guardian; renown.',
      behenian: true, lonJ2000: 104.08, latJ2000: -39.61),
  _FallbackStarDef('alf_car', 'Canopus', 'α Car', 'Carina', -0.62,
      'Saturn • Jupiter', 'Pilot of Argo; far navigation and conservative wisdom.',
      lonJ2000: 104.97, latJ2000: -75.83),
  _FallbackStarDef('alf_gem', 'Castor', 'α Gem', 'Gemini', 1.58, 'Mercury',
      'Mortal Twin; penetrating analytical intellect and wit.',
      lonJ2000: 110.24, latJ2000: 10.09),
  _FallbackStarDef('bet_gem', 'Pollux', 'β Gem', 'Gemini', 1.16, 'Mars',
      'Immortal Twin; bold physical or forensic stamina.',
      lonJ2000: 113.22, latJ2000: 6.68),
  _FallbackStarDef('alf_cmi', 'Procyon', 'α CMi', 'Canis Minor', 0.40,
      'Mercury • Mars', 'Behenian herald of Sirius; swift ascent and enterprise.',
      behenian: true, lonJ2000: 115.79, latJ2000: -16.02),
  _FallbackStarDef('alf_leo', 'Regulus', 'α Leo', 'Leo', 1.36,
      'Mars • Jupiter', 'Royal Watcher of the North; sovereign grace and renown.',
      royal: true, behenian: true, lonJ2000: 149.83, latJ2000: 0.46),
  _FallbackStarDef('bet_leo', 'Denebola', 'β Leo', 'Leo', 2.14,
      'Saturn • Venus', 'Tail of the Lion; unconventional philanthropy.',
      lonJ2000: 171.62, latJ2000: 12.27),
  _FallbackStarDef('eta_uma', 'Alkaid', 'η UMa', 'Ursa Major', 1.85,
      'Mars', 'Behenian Tip of the Dipper; ceremonial command.',
      behenian: true, lonJ2000: 176.93, latJ2000: 54.40),
  _FallbackStarDef('del_crv', 'Algorab', 'δ Crv', 'Corvus', 2.95,
      'Mars • Saturn', 'Behenian Crow\'s Wing; trenchant realism and strategy.',
      behenian: true, lonJ2000: 193.45, latJ2000: -12.19),
  _FallbackStarDef('alf_vir', 'Spica', 'α Vir', 'Virgo', 0.98,
      'Venus • Mars', 'Behenian ear of wheat (Chitra); brilliance and artistry.',
      behenian: true, lonJ2000: 203.84, latJ2000: -2.05),
  _FallbackStarDef('alf_boo', 'Arcturus', 'α Boo', 'Boötes', -0.05,
      'Mars • Jupiter', 'Behenian Bear-Watcher; pioneering exploration and justice.',
      behenian: true, lonJ2000: 204.24, latJ2000: 30.73),
  _FallbackStarDef('alf_crb', 'Alphecca', 'α CrB', 'Corona Borealis', 2.22,
      'Venus • Mercury', 'Behenian Crown Jewel; poetic grace and refinement.',
      behenian: true, lonJ2000: 222.29, latJ2000: 44.32),
  _FallbackStarDef('alf_sco', 'Antares', 'α Sco', 'Scorpius', 1.06,
      'Mars • Jupiter', 'Royal Watcher of the West; fearlessness and strategic vision.',
      royal: true, behenian: true, lonJ2000: 249.77, latJ2000: -4.57),
  _FallbackStarDef('sgr_a', 'Galactic Center', 'Sgr A*',
      'Sagittarius', 6.0, 'Jupiter • Sun',
      'Milky Way core axis; vast cosmological vision and collective synthesis.',
      lonJ2000: 266.85, latJ2000: -5.61),
  _FallbackStarDef('alf_lyr', 'Vega', 'α Lyr', 'Lyra', 0.03,
      'Venus • Mercury', 'Behenian Falling Eagle; musical enchantment and poise.',
      behenian: true, lonJ2000: 285.32, latJ2000: 61.73),
  _FallbackStarDef('alf_aql', 'Altair', 'α Aql', 'Aquila', 0.76,
      'Mars • Jupiter', 'Flying Eagle; daring enterprise and valour.',
      lonJ2000: 301.77, latJ2000: 29.31),
  _FallbackStarDef('del_cap', 'Deneb Algedi', 'δ Cap', 'Capricornus',
      2.85, 'Saturn • Jupiter',
      'Behenian Goat\'s Tail; juridical wisdom and civic integrity.',
      behenian: true, lonJ2000: 323.54, latJ2000: -2.60),
  _FallbackStarDef('alf_psa', 'Fomalhaut', 'α PsA', 'Piscis Austrinus', 1.17,
      'Venus • Mercury', 'Royal Watcher of the South; poetic idealism and vision.',
      royal: true, lonJ2000: 333.86, latJ2000: -21.13),
];

bool _starInCatalog(_FallbackStarDef s, String catalog) {
  return switch (catalog) {
    'royal_4' => s.royal,
    'behenian_15' => s.behenian,
    'major_30' => s.major30,
    _ => true,
  };
}

List<Map<String, dynamic>> fallbackListFixedStarsCatalog({String? catalog}) {
  final norm = catalog?.trim().toLowerCase() ?? 'all';
  return _kFallbackStars
      .where((s) => catalog == null || _starInCatalog(s, norm))
      .map((s) => <String, dynamic>{
            'id': s.id,
            'name': s.name,
            'bayer': s.bayer,
            'constellation': s.constellation,
            'mag': s.mag,
            'nature': s.nature,
            'brief': s.brief,
            'isRoyal': s.royal,
            'isBehenian': s.behenian,
            'isMajor30': s.major30,
            'raJ2000Deg': 0.0,
            'decJ2000Deg': 0.0,
          })
      .toList();
}

Map<String, dynamic> fallbackComputeFixedStars({
  required double jdUt,
  required String hsys,
  required List<Map<String, dynamic>> planets,
  required List<double> cusps,
  double? vertex,
  double ayanamsaDeg = 0.0,
  String catalog = 'behenian_15',
  double orbDeg = 1.5,
  bool conjunctionsOnly = false,
  List<String> pinnedIds = const [],
}) {
  final yrsSinceJ2000 = (jdUt - 2451545.0) / 365.25;
  final precessionDeg = yrsSinceJ2000 * (50.28796 / 3600.0);
  final effOrb = orbDeg.clamp(0.5, 3.0);
  final pinSet = pinnedIds.map((e) => e.trim().toLowerCase()).toSet();

  final effCusps = _ensureFallbackCusps(cusps);
  final targets = <({String name, String kind, double lon, double speed})>[];
  if (planets.isNotEmpty) {
    for (final p in planets) {
      targets.add((
        name: (p['name'] as String?) ?? 'Body',
        kind: 'planet',
        lon: _norm360((p['lon'] as num).toDouble()),
        speed: (p['speed'] as num?)?.toDouble() ?? 0.0,
      ));
    }
  } else {
    const names = {
      0: 'Sun',
      1: 'Moon',
      2: 'Mercury',
      3: 'Venus',
      4: 'Mars',
      5: 'Jupiter',
      6: 'Saturn',
      7: 'Uranus',
      8: 'Neptune',
      9: 'Pluto',
    };
    final bodies = _ensureFallbackBodies(jdUt, planets);
    for (final entry in bodies.entries) {
      targets.add((
        name: names[entry.key] ?? 'Body',
        kind: 'planet',
        lon: entry.value,
        speed: entry.key == 1 ? 13.0 : 0.5,
      ));
    }
  }
  final asc = _norm360(effCusps[1]);
  final mc = _norm360(effCusps[10]);
  targets.addAll([
    (name: 'ASC', kind: 'angle', lon: asc, speed: 0.0),
    (name: 'MC', kind: 'angle', lon: mc, speed: 0.0),
    (name: 'DSC', kind: 'angle', lon: _norm360(asc + 180.0), speed: 0.0),
    (name: 'IC', kind: 'angle', lon: _norm360(mc + 180.0), speed: 0.0),
    if (vertex != null)
      (name: 'Vertex', kind: 'angle', lon: _norm360(vertex), speed: 0.0),
  ]);

  final starsOut = <Map<String, dynamic>>[];
  for (final s in _kFallbackStars) {
    final pinned =
        pinSet.contains(s.id.toLowerCase()) || pinSet.contains(s.name.toLowerCase());
    if (!pinned && !_starInCatalog(s, catalog)) continue;
    final lon = _norm360(s.lonJ2000 + precessionDeg - ayanamsaDeg);
    final contacts = <Map<String, dynamic>>[];
    for (final t in targets) {
      final signed = ((lon - t.lon + 540.0) % 360.0) - 180.0;
      final orb = signed.abs();
      if (orb <= effOrb) {
        contacts.add({
          'targetName': t.name,
          'targetKind': t.kind,
          'orbDeg': (orb * 100.0).round() / 100.0,
          'isApplying': t.kind == 'angle' ? signed > 0 : (t.speed * signed >= 0),
        });
      }
    }
    contacts.sort((a, b) =>
        (a['orbDeg'] as num).compareTo(b['orbDeg'] as num));
    if (conjunctionsOnly && !pinned && contacts.isEmpty) continue;
    final dms = lonToZodiacDms(lon);
    starsOut.add({
      'id': s.id,
      'name': s.name,
      'bayer': s.bayer,
      'constellation': s.constellation,
      'mag': s.mag,
      'nature': s.nature,
      'brief': s.brief,
      'isRoyal': s.royal,
      'isBehenian': s.behenian,
      'isMajor30': s.major30,
      'lon': lon,
      'eclLatDeg': s.latJ2000,
      'signIndex': dms.signIndex,
      'signName': dms.signName,
      'deg': dms.deg,
      'min': dms.min,
      'sec': dms.sec,
      'house': _houseForLon(lon, effCusps, hsys: hsys),
      'contacts': contacts,
    });
  }

  starsOut.sort((a, b) {
    final ac = (a['contacts'] as List).isNotEmpty ? 0 : 1;
    final bc = (b['contacts'] as List).isNotEmpty ? 0 : 1;
    if (ac != bc) return ac.compareTo(bc);
    return (a['lon'] as num).compareTo(b['lon'] as num);
  });

  return {
    'jdUt': jdUt,
    'zodiacMode': ayanamsaDeg.abs() > 1e-6 ? 'sidereal' : 'tropical',
    'ayanamsaDeg': ayanamsaDeg,
    'catalogUsed': catalog,
    'orbDeg': effOrb,
    'conjunctionsOnly': conjunctionsOnly,
    'totalCatalogCount': _kFallbackStars.length,
    'stars': starsOut,
  };
}
