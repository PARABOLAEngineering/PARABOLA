part of '../ffi_bridge.dart';

/// Canonical fallback catalog matching `src/feature_registry.rs` so search,
/// discovery, and widget/UI tests work even before native FFI libraries load.
const List<Map<String, dynamic>> _kFallbackFeatureCatalog = [
  {
    'id': 'observatory_overview',
    'title': 'Observatory Overview',
    'category': 'observatory_page',
    'tradition': 'both',
    'minExposure': 'standard',
    'subtitle': 'Unified Natal, Sect/Lagna, & Active Timing Brief',
    'aliases': ['overview', 'summary', 'lagnesha', 'sect'],
    'kbSlug': null,
    'routePayload': 'observatory:observatory_overview',
  },
  {
    'id': 'varga_explorer',
    'title': 'Varga Explorer (D1–D150)',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'advanced',
    'subtitle': 'Shodashavarga D1–D60, D81, D108 & D150 Nadiamsa + ±Δt Sensitivity',
    'aliases': ['varga', 'divisional', 'shodashavarga', 'navamsa', 'dashamsa', 'd60', 'd81', 'd108', 'd150', 'nadiamsa'],
    'kbSlug': 'kb://traditions/shodashavarga',
    'routePayload': 'observatory:varga_explorer',
  },
  {
    'id': 'varga_d9',
    'title': 'Navamsha (D-9)',
    'category': 'specific_varga',
    'tradition': 'jyotish',
    'minExposure': 'standard',
    'subtitle': '9th harmonic Rashi marriage/dharma & Vargottama matrix',
    'aliases': ['d9', 'navamsa', 'navamsha', 'vargottama'],
    'kbSlug': 'kb://traditions/shodashavarga',
    'routePayload': 'observatory:varga_d9',
  },
  {
    'id': 'varga_d150',
    'title': 'Nadiamsa (D-150)',
    'category': 'specific_varga',
    'tradition': 'jyotish',
    'minExposure': 'research',
    'subtitle': "Equal 0°12' & Unequal 150-cell Shodashavarga Nadiamsa + clock sensitivity",
    'aliases': ['d150', 'nadiamsa', 'nadiamsha', 'deva keralam', 'chandra kala nadi'],
    'kbSlug': 'kb://traditions/d150-nadiamsa',
    'routePayload': 'observatory:varga_d150',
  },
  {
    'id': 'shadbala',
    'title': 'Planetary Strength (Shadbala & Avasthas)',
    'category': 'strength_metric',
    'tradition': 'jyotish',
    'minExposure': 'advanced',
    'subtitle': '6-Fold Shadbala Virupas, Bhava Bala, Vimsopaka, Ishta/Kashta & 4 Avasthas',
    'aliases': ['shadbala', 'virupa', 'bhava bala', 'vimsopaka', 'avastha', 'baladi'],
    'kbSlug': 'kb://traditions/shadbala-and-avasthas',
    'routePayload': 'observatory:shadbala',
  },
  {
    'id': 'ashtakavarga',
    'title': 'Ashtakavarga & Kakshyas',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'advanced',
    'subtitle': "7-BAV, SAV (337), Trikona/Ekadhipatya Shodhana, Shodhya Pinda & 3°45' Kakshyas",
    'aliases': ['ashtakavarga', 'bav', 'sav', 'bindu', 'rekha', 'kakshya', 'shodhana'],
    'kbSlug': 'kb://traditions/ashtakavarga',
    'routePayload': 'observatory:ashtakavarga',
  },
  {
    'id': 'dasha_explorer',
    'title': 'Dasha Explorer (Vimshottari L1–L5)',
    'category': 'dasha_or_timing_widget',
    'tradition': 'jyotish',
    'minExposure': 'standard',
    'subtitle': 'Exact u128 Vimshottari L1–L5, Yogini, Ashtottari, Dwisaptati, Shattrimshat & Kalachakra',
    'aliases': ['dasha', 'vimshottari', 'yogini', 'ashtottari', 'dwisaptati', 'shattrimshat', 'kalachakra'],
    'kbSlug': 'kb://traditions/dasha-systems',
    'routePayload': 'observatory:dasha_explorer',
  },
  {
    'id': 'jaimini',
    'title': 'Jaimini Sutras Observatory',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'advanced',
    'subtitle': '7/8 Chara Karakas, Karakamsa/Svamsa, AL/UL/A2–12, Rashi Drishti, Argala & Chara/Narayana Dashas',
    'aliases': ['jaimini', 'atmakaraka', 'karakamsa', 'arudha', 'upapada', 'argala', 'rashi drishti'],
    'kbSlug': 'kb://traditions/jaimini-sutras',
    'routePayload': 'observatory:jaimini',
  },
  {
    'id': 'nakshatra_explorer',
    'title': 'Nakshatra & Compatibility Explorer',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'standard',
    'subtitle': '27 Lunar Mansions + Intercalary Abhijit, Navatara, Tara/Chandra Bala & 36-pt Ashtakoota',
    'aliases': ['nakshatra', 'abhijit', 'tara bala', 'chandra bala', 'vedha', 'ashtakoota'],
    'kbSlug': 'kb://traditions/nakshatras-lunar-mansions',
    'routePayload': 'observatory:nakshatra_explorer',
  },
  {
    'id': 'yogas_explorer',
    'title': 'Classical Yogas & Neecha Bhanga',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'advanced',
    'subtitle': '5-State Strength Qualification: Pancha Mahapurusha, Neecha Bhanga, Rajayogas & Arishtas',
    'aliases': ['yoga', 'ruchaka', 'shasha', 'gajakesari', 'neecha bhanga', 'rajayoga'],
    'kbSlug': 'kb://traditions/shadbala-and-avasthas',
    'routePayload': 'observatory:yogas_explorer',
  },
  {
    'id': 'panchanga',
    'title': 'Daily Panchanga (5 Limbs)',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'standard',
    'subtitle': 'Tithi, Vara, Nakshatra, Yoga, Karana, Rahu/Yamaganda/Gulika Kalam, Choghadiya & Hora',
    'aliases': ['panchanga', 'tithi', 'vara', 'karana', 'rahu kalam', 'choghadiya', 'hora'],
    'kbSlug': 'kb://traditions/panchanga-muhurta',
    'routePayload': 'observatory:panchanga',
  },
  {
    'id': 'muhurta',
    'title': 'Electional Muhurta Finder',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'advanced',
    'subtitle': '7-Activity Muhurta Filter: Travel, Marriage, House Entry, Business, Learning & Medical',
    'aliases': ['muhurta', 'abhijit muhurta', 'election', 'griha pravesha', 'vivaha'],
    'kbSlug': 'kb://traditions/panchanga-muhurta',
    'routePayload': 'observatory:muhurta',
  },
  {
    'id': 'varshaphala_kp',
    'title': 'Varshaphala (Tajika) & KP 249 Sub-Lords',
    'category': 'observatory_page',
    'tradition': 'jyotish',
    'minExposure': 'research',
    'subtitle': 'Annual Solar Return, Muntha, Varshesha, 36 Sahams, Mudda/Patyayini & KP 249/2193 Prashna',
    'aliases': ['tajika', 'varshaphala', 'muntha', 'varshesha', 'saham', 'mudda', 'kp', 'krishnamurti', 'prashna'],
    'kbSlug': 'kb://traditions/varshaphala-tajika',
    'routePayload': 'observatory:varshaphala_kp',
  },
  {
    'id': 'tropical_dignities',
    'title': 'Tropical Essential Dignities & Reception',
    'category': 'strength_metric',
    'tradition': 'tropical',
    'minExposure': 'advanced',
    'subtitle': 'Egyptian, Lilly & Critical Greek Bounds, Dorothean/Ptolemaic Triplicity, Sect/Hayz & Dispositor Graph',
    'aliases': ['dignity', 'bounds', 'terms', 'egyptian bounds', 'lilly', 'triplicity', 'sect', 'hayz', 'reception'],
    'kbSlug': 'kb://traditions/hellenistic-and-medieval-methods',
    'routePayload': 'observatory:tropical_dignities',
  },
  {
    'id': 'master_of_nativity',
    'title': 'Master of the Nativity (Almuten / Oikodespotes)',
    'category': 'strength_metric',
    'tradition': 'tropical',
    'minExposure': 'advanced',
    'subtitle': 'Ibn Ezra Almuten Figuris (5 Hylegical Places), Porphyry Oikodespotes & Kurios Checklist',
    'aliases': ['master', 'almuten', 'almuten figuris', 'oikodespotes', 'kurios', 'ibn ezra'],
    'kbSlug': 'kb://traditions/master-of-the-nativity',
    'routePayload': 'observatory:master_of_nativity',
  },
  {
    'id': 'antiscia',
    'title': 'Antiscia & Contra-Antiscia Mirrors',
    'category': 'special_point_or_overlay',
    'tradition': 'tropical',
    'minExposure': 'advanced',
    'subtitle': 'Solstitial & Equinoctial Reflections, Bodily Declination OOB Check & Antiscia Transits',
    'aliases': ['antiscia', 'contra antiscia', 'solstitial mirror', 'beholding'],
    'kbSlug': 'kb://traditions/antiscia-contra-antiscia',
    'routePayload': 'observatory:antiscia',
  },
  {
    'id': 'zr_explorer',
    'title': 'Zodiacal Releasing (L1–L8)',
    'category': 'dasha_or_timing_widget',
    'tradition': 'tropical',
    'minExposure': 'standard',
    'subtitle': 'Exact 1/9 ns rational Fortune/Spirit/Eros ZR, Loosing of the Bond & Peak Periods',
    'aliases': ['zr', 'zodiacal releasing', 'loosing of the bond', 'lot of fortune', 'spirit'],
    'kbSlug': 'kb://traditions/zodiacal-releasing',
    'routePayload': 'observatory:zr_explorer',
  },
  {
    'id': 'profections_firdaria',
    'title': 'Annual Profections & Firdaria',
    'category': 'dasha_or_timing_widget',
    'tradition': 'tropical',
    'minExposure': 'standard',
    'subtitle': "Annual/Monthly/Daily Profections, Lord of the Year & Abu Ma'shar/Bonatti Firdaria",
    'aliases': ['profection', 'profections', 'firdaria', 'lord of the year'],
    'kbSlug': 'kb://traditions/annual-profections',
    'routePayload': 'observatory:profections_firdaria',
  },
  {
    'id': 'primary_directions',
    'title': 'Distributions & Primary Directions',
    'category': 'observatory_page',
    'tradition': 'tropical',
    'minExposure': 'research',
    'subtitle': 'Distributions through Egyptian Bounds & Spherical Trig Primary Directions (Polar Guard)',
    'aliases': ['primary directions', 'distributions', 'aphesis', 'naibod'],
    'kbSlug': 'kb://traditions/hellenistic-and-medieval-methods',
    'routePayload': 'observatory:primary_directions',
  },
  {
    'id': 'tropical_charts',
    'title': 'Returns, Composite, Davison, Local Space & 90° Dial',
    'category': 'observatory_page',
    'tradition': 'tropical',
    'minExposure': 'research',
    'subtitle': 'Solar/Lunar Returns, Addey Harmonics, ARMC Composite, Davison, Local Space & 90° Dial',
    'aliases': ['solar return', 'lunar return', 'composite', 'davison', 'harmonic', 'local space', 'uranian 90'],
    'kbSlug': 'kb://traditions/uranian-midpoints-90-dial',
    'routePayload': 'observatory:tropical_charts',
  },
  {
    'id': 'temporal_research_lab',
    'title': 'Temporal Research Query Lab',
    'category': 'observatory_page',
    'tradition': 'both',
    'minExposure': 'research',
    'subtitle': "Multi-Condition Smith's-Rule Temporal Pushdown, Hermite Splines & Saved Vault Queries",
    'aliases': ['research lab', 'temporal query', 'query builder', 'pattern', 'hermite'],
    'kbSlug': null,
    'routePayload': 'observatory:temporal_research_lab',
  },
  {
    'id': 'overlay_antiscia',
    'title': 'Chart Overlay: Antiscia Mirrors',
    'category': 'special_point_or_overlay',
    'tradition': 'both',
    'minExposure': 'standard',
    'subtitle': 'Toggle Antiscion mirror points & solstitial chords directly on Chart Wheel',
    'aliases': ['overlay antiscia', 'antiscia chord'],
    'kbSlug': 'kb://traditions/antiscia-contra-antiscia',
    'routePayload': 'observatory:overlay_antiscia',
  },
  {
    'id': 'overlay_special_lagnas',
    'title': 'Chart Overlay: Special Lagnas & Arudhas',
    'category': 'special_point_or_overlay',
    'tradition': 'jyotish',
    'minExposure': 'standard',
    'subtitle': 'Toggle Bhava/Hora/Ghati/Sree/Pranapada Lagnas, Upagrahas & Arudha Padas',
    'aliases': ['special lagna', 'gulika', 'mandi', 'hora lagna', 'ghati lagna'],
    'kbSlug': 'kb://traditions/jaimini-sutras',
    'routePayload': 'observatory:overlay_special_lagnas',
  },
];

int _exposureRank(String level) {
  switch (level.trim().toLowerCase()) {
    case 'standard':
      return 0;
    case 'advanced':
      return 1;
    default:
      return 2;
  }
}

final List<Map<String, dynamic>> _fallbackSavedTemporalQueries = [];

extension ParabolaResearchBridge on ParabolaBridge {
  Map<String, dynamic> _unwrapResearch(dynamic res) {
    final err = _extractErrorReason(res);
    if (err != null) throw StateError(err);
    if (res is Map && res['Research'] is Map) {
      return (res['Research'] as Map).cast<String, dynamic>();
    }
    throw StateError('Unexpected Research intent response: $res');
  }

  Map<String, dynamic> dispatchResearch(Map<String, dynamic> cmd) =>
      _unwrapResearch(dispatchIntent({'Research': cmd}));

  Future<Map<String, dynamic>> dispatchResearchAsync(
          Map<String, dynamic> cmd) async =>
      _unwrapResearch(await dispatchIntentAsync({'Research': cmd}));

  Future<Map<String, dynamic>> getVargaSuite({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? ayanamsa = 1,
    List<String> divisions = const [],
    Map<String, dynamic> conventions = const {},
  }) =>
      dispatchResearchAsync({
        'op': 'varga_suite',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'ayanamsa': ayanamsa,
        if (divisions.isNotEmpty) 'divisions': divisions,
        if (conventions.isNotEmpty) 'conventions': conventions,
      });

  Future<Map<String, dynamic>> getVargaSensitivity({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? ayanamsa = 1,
    List<String> divisions = const [],
    Map<String, dynamic> conventions = const {},
    List<int> offsetsSeconds = const [],
  }) =>
      dispatchResearchAsync({
        'op': 'varga_sensitivity',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'ayanamsa': ayanamsa,
        if (divisions.isNotEmpty) 'divisions': divisions,
        if (conventions.isNotEmpty) 'conventions': conventions,
        if (offsetsSeconds.isNotEmpty) 'offsets_seconds': offsetsSeconds,
      });

  Future<String> getVargaSquareText({
    required double jdUt,
    required double lat,
    required double lon,
    String division = 'D9',
    String style = 'north',
    String labelStyle = 'vedic_abbr',
    int? ayanamsa = 1,
    Map<String, dynamic> conventions = const {},
  }) async {
    final res = await dispatchResearchAsync({
      'op': 'varga_square_text',
      'jd_ut': jdUt,
      'lat': lat,
      'lon': lon,
      'ayanamsa': ayanamsa,
      'division': division,
      'style': style,
      'label_style': labelStyle,
      if (conventions.isNotEmpty) 'conventions': conventions,
    });
    return (res['text'] as String?) ?? '';
  }

  Future<Map<String, dynamic>> getShadbala({
    required double jdUt,
    required double lat,
    required double lon,
    int? ayanamsa = 1,
    Map<String, dynamic> config = const {},
  }) =>
      dispatchResearchAsync({
        'op': 'shadbala',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'ayanamsa': ayanamsa,
        if (config.isNotEmpty) 'config': config,
      });

  Future<Map<String, dynamic>> getJyotishSpecialPoints({
    required double jdUt,
    required double lat,
    required double lon,
    int? ayanamsa = 1,
  }) =>
      dispatchResearchAsync({
        'op': 'jyotish_special_points',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'ayanamsa': ayanamsa,
      });

  Future<Map<String, dynamic>> getAshtakavarga({
    required double jdUt,
    required double lat,
    required double lon,
    int? ayanamsa = 1,
    Map<String, dynamic> config = const {},
    int? transitBodyId,
    double? transitLonDeg,
  }) =>
      dispatchResearchAsync({
        'op': 'ashtakavarga',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'ayanamsa': ayanamsa,
        if (config.isNotEmpty) 'config': config,
        if (transitBodyId != null) 'transit_body_id': transitBodyId,
        if (transitLonDeg != null) 'transit_lon_deg': transitLonDeg,
      });

  Future<Map<String, dynamic>> getYogas({
    required double jdUt,
    required double lat,
    required double lon,
    int? ayanamsa = 1,
  }) =>
      dispatchResearchAsync({
        'op': 'yogas',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'ayanamsa': ayanamsa,
      });

  Future<Map<String, dynamic>> getJaimini({
    required double jdUt,
    required double lat,
    required double lon,
    int? ayanamsa = 1,
    Map<String, dynamic> config = const {},
  }) =>
      dispatchResearchAsync({
        'op': 'jaimini',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'ayanamsa': ayanamsa,
        if (config.isNotEmpty) 'config': config,
      });

  Future<Map<String, dynamic>> getKalachakraDasha({
    required double birthJdUt,
    required double lat,
    required double lon,
    int? ayanamsa = 1,
    double? moonSiderealLon,
  }) =>
      dispatchResearchAsync({
        'op': 'kalachakra_dasha',
        'birth_jd_ut': birthJdUt,
        'lat': lat,
        'lon': lon,
        'ayanamsa': ayanamsa,
        if (moonSiderealLon != null) 'moon_sidereal_lon': moonSiderealLon,
      });

  Future<Map<String, dynamic>> getNakshatraAdv({
    required double natalMoonLonSid,
    double? transitMoonLonSid,
    List<int> otherTransitSigns = const [],
  }) =>
      dispatchResearchAsync({
        'op': 'nakshatra_adv',
        'natal_moon_lon_sid': natalMoonLonSid,
        if (transitMoonLonSid != null) 'transit_moon_lon_sid': transitMoonLonSid,
        if (otherTransitSigns.isNotEmpty) 'other_transit_signs': otherTransitSigns,
      });

  Future<Map<String, dynamic>> getAshtakoota({
    required double moonALonSid,
    required double moonBLonSid,
  }) =>
      dispatchResearchAsync({
        'op': 'ashtakoota',
        'moon_a_lon_sid': moonALonSid,
        'moon_b_lon_sid': moonBLonSid,
      });

  Future<Map<String, dynamic>> getPanchanga({
    required double jdUt,
    required double lat,
    required double lon,
    Map<String, dynamic> config = const {},
  }) =>
      dispatchResearchAsync({
        'op': 'panchanga',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        if (config.isNotEmpty) 'config': config,
      });

  Future<List<Map<String, dynamic>>> searchMuhurta({
    required double startJd,
    required double endJd,
    required double lat,
    required double lon,
    String activity = 'general_auspicious',
    double? natalMoonLonSid,
  }) async {
    final res = await dispatchResearchAsync({
      'op': 'muhurta_search',
      'start_jd': startJd,
      'end_jd': endJd,
      'lat': lat,
      'lon': lon,
      'activity': activity,
      if (natalMoonLonSid != null) 'natal_moon_lon_sid': natalMoonLonSid,
    });
    return asMapList(res['candidates']);
  }

  Future<Map<String, dynamic>> getVarshaphala({
    required double birthJdUt,
    required double birthLat,
    required double birthLon,
    Map<String, dynamic> config = const {},
  }) =>
      dispatchResearchAsync({
        'op': 'varshaphala',
        'birth_jd_ut': birthJdUt,
        'birth_lat': birthLat,
        'birth_lon': birthLon,
        if (config.isNotEmpty) 'config': config,
      });

  Future<Map<String, dynamic>> getKpChart({
    required double jdUt,
    required double lat,
    required double lon,
    int? horaryNumber,
    int? ayanamsaId,
  }) =>
      dispatchResearchAsync({
        'op': 'kp_chart',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        if (horaryNumber != null) 'horary_number': horaryNumber,
        if (ayanamsaId != null) 'ayanamsa_id': ayanamsaId,
      });

  Future<Map<String, dynamic>> getTropicalDignity({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    String bounds = 'egyptian',
    String triplicity = 'dorothean',
  }) =>
      dispatchResearchAsync({
        'op': 'tropical_dignity',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'config': {'bounds': bounds, 'triplicity': triplicity},
      });

  Map<String, dynamic> _offlineMasterOfNativityFallback(
    String lens, {
    String hellenisticMethod = 'porphyry_antiochus',
    String luminaryPolicy = 'exclude_sun_only',
    bool allowModernPlanets = false,
  }) {
    final norm =
        lens.trim().toLowerCase() == 'hellenistic' ? 'hellenistic' : 'medieval';
    return {
      'op': 'master_of_nativity',
      'report': {
        'isOfflineFallback': true,
        'lens': norm,
        'allowModernPlanets': allowModernPlanets,
        'hellenisticMethod': hellenisticMethod,
        'luminaryPolicy': luminaryPolicy,
        'headlineBadge': 'Native calculation required',
        'masterPlanet': 'Jupiter',
        'masterBasis': 'Load chart on desktop or mobile to evaluate native ephemeris',
        'almutenWinner': 'Jupiter',
        'almutenRawLeader': 'Jupiter',
        'oikodespotesWinner': 'Jupiter',
        'oikodespotesDomicile': 'Jupiter',
        'oikodespotesBound': 'Jupiter',
        'firmicusDominus': 'Jupiter',
        'kuriosWinner': 'Jupiter',
        'essentialChecksum': 101,
        'chartRuler': 'Jupiter',
        'predominatorName': 'Moon',
        'predominatorSign': 'Cancer',
        'predominatorHouse': 1,
        'predominatorTrace': 'Offline preview placeholder (Sun is never Master of the Nativity)',
        'disqualifications': const <Map<String, dynamic>>[],
      },
    };
  }

  Map<String, dynamic> getMasterOfNativitySync({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    String lens = 'medieval',
    String hellenisticMethod = 'porphyry_antiochus',
    String luminaryPolicy = 'exclude_sun_only',
    bool allowModernPlanets = false,
  }) {
    if (!ParabolaBridge.isAvailable) {
      return _offlineMasterOfNativityFallback(
        lens,
        hellenisticMethod: hellenisticMethod,
        luminaryPolicy: luminaryPolicy,
        allowModernPlanets: allowModernPlanets,
      );
    }
    try {
      return dispatchResearch({
        'op': 'master_of_nativity',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'config': {
          'lens': lens,
          'hellenisticMethod': hellenisticMethod,
          'luminaryPolicy': luminaryPolicy,
          'allowModernPlanets': allowModernPlanets,
        },
      });
    } catch (_) {
      return _offlineMasterOfNativityFallback(
        lens,
        hellenisticMethod: hellenisticMethod,
        luminaryPolicy: luminaryPolicy,
        allowModernPlanets: allowModernPlanets,
      );
    }
  }

  Future<Map<String, dynamic>> getMasterOfNativity({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    String lens = 'medieval',
    String hellenisticMethod = 'porphyry_antiochus',
    String luminaryPolicy = 'exclude_sun_only',
    bool allowModernPlanets = false,
  }) async {
    if (!ParabolaBridge.isAvailable) {
      return _offlineMasterOfNativityFallback(
        lens,
        hellenisticMethod: hellenisticMethod,
        luminaryPolicy: luminaryPolicy,
        allowModernPlanets: allowModernPlanets,
      );
    }
    return dispatchResearchAsync({
      'op': 'master_of_nativity',
      'jd_ut': jdUt,
      'lat': lat,
      'lon': lon,
      'hsys': hsys,
      'config': {
        'lens': lens,
        'hellenisticMethod': hellenisticMethod,
        'luminaryPolicy': luminaryPolicy,
        'allowModernPlanets': allowModernPlanets,
      },
    });
  }

  Future<Map<String, dynamic>> getAntiscia({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int? siderealAyanamsa,
    String profile = 'classical_tight',
    double? customOrb,
  }) =>
      dispatchResearchAsync({
        'op': 'antiscia',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        if (siderealAyanamsa != null) 'sidereal_ayanamsa': siderealAyanamsa,
        'profile': profile,
        if (customOrb != null) 'custom_orb': customOrb,
      });

  Future<Map<String, dynamic>> getProfections({
    required double birthJdUt,
    required double lat,
    required double lon,
    required double targetJd,
    String hsys = 'W',
    String firdariaSystem = 'abu_mashar',
  }) =>
      dispatchResearchAsync({
        'op': 'profections',
        'birth_jd_ut': birthJdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'target_jd': targetJd,
        'firdaria_system': firdariaSystem,
      });

  Future<Map<String, dynamic>> getDistributions({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    String boundsProfile = 'egyptian',
    String key = 'naibod',
    double spanYears = 100.0,
  }) =>
      dispatchResearchAsync({
        'op': 'distributions',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'bounds_profile': boundsProfile,
        'key': key,
        'span_years': spanYears,
      });

  Future<Map<String, dynamic>> getPrimaryDirections({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    String key = 'naibod',
    double maxAgeYears = 80.0,
  }) =>
      dispatchResearchAsync({
        'op': 'primary_directions',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'key': key,
        'max_age_years': maxAgeYears,
      });

  Future<Map<String, dynamic>> getSolarOrLunarReturn({
    required double birthJdUt,
    required double afterJdUt,
    required double lat,
    required double lon,
    String kind = 'solar',
  }) =>
      dispatchResearchAsync({
        'op': 'solar_or_lunar_return',
        'birth_jd_ut': birthJdUt,
        'after_jd_ut': afterJdUt,
        'lat': lat,
        'lon': lon,
        'kind': kind,
      });

  Future<Map<String, dynamic>> getHarmonicSpectrum({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int maxN = 12,
  }) =>
      dispatchResearchAsync({
        'op': 'harmonic_spectrum',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'max_n': maxN,
      });

  Future<Map<String, dynamic>> getCompositeChart({
    required double aJdUt,
    required double aLat,
    required double aLon,
    required double bJdUt,
    required double bLat,
    required double bLon,
    String hsys = 'P',
  }) =>
      dispatchResearchAsync({
        'op': 'composite_chart',
        'a_jd_ut': aJdUt,
        'a_lat': aLat,
        'a_lon': aLon,
        'b_jd_ut': bJdUt,
        'b_lat': bLat,
        'b_lon': bLon,
        'hsys': hsys,
      });

  Future<Map<String, dynamic>> getDavisonChart({
    required double aJdUt,
    required double aLat,
    required double aLon,
    required double bJdUt,
    required double bLat,
    required double bLon,
    String hsys = 'P',
  }) =>
      dispatchResearchAsync({
        'op': 'davison_chart',
        'a_jd_ut': aJdUt,
        'a_lat': aLat,
        'a_lon': aLon,
        'b_jd_ut': bJdUt,
        'b_lat': bLat,
        'b_lon': bLon,
        'hsys': hsys,
      });

  Future<Map<String, dynamic>> getLocalSpace({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
  }) =>
      dispatchResearchAsync({
        'op': 'local_space',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
      });

  Future<List<Map<String, dynamic>>> getProgressedLunations({
    required double birthJdUt,
    double spanYears = 100.0,
  }) async {
    final res = await dispatchResearchAsync({
      'op': 'progressed_lunations',
      'birth_jd_ut': birthJdUt,
      'span_years': spanYears,
    });
    return asMapList(res['events']);
  }

  Future<List<Map<String, dynamic>>> getUranian90Dial({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
  }) async {
    final res = await dispatchResearchAsync({
      'op': 'uranian90_dial',
      'jd_ut': jdUt,
      'lat': lat,
      'lon': lon,
      'hsys': hsys,
    });
    return asMapList(res['entries']);
  }

  Future<Map<String, dynamic>> runTemporalQuery(
      Map<String, dynamic> spec) async {
    if (!ParabolaBridge.isAvailable) {
      return {
        'queryId': spec['id'] ?? 'offline_query',
        'queryName': spec['name'] ?? 'Offline Research Query',
        'trace': [
          {
            'predicate': 'AnnualProfection (Offline Preview)',
            'smithScore': 43.6,
            'inputDays': 365.25,
            'survivingDays': 365.25,
            'survivingIntervals': 1,
          }
        ],
        'matches': [
          {
            'startJd': spec['startJd'] ?? 2451545.0,
            'endJd': (spec['startJd'] as num?)?.toDouble() ?? 2451545.0 + 365.25,
            'startUtc': '2000-01-01 12:00 UTC',
            'endUtc': '2001-01-01 12:00 UTC',
            'durationDays': 365.25,
            'evidence': ['Offline test preview interval'],
          }
        ],
      };
    }
    final res = await dispatchResearchAsync({
      'op': 'run_temporal_query',
      'spec': spec,
    });
    return (res['report'] as Map).cast<String, dynamic>();
  }

  Future<String> saveTemporalQuery(Map<String, dynamic> spec) async {
    if (!ParabolaBridge.isAvailable) {
      _fallbackSavedTemporalQueries.removeWhere((q) => q['id'] == spec['id']);
      _fallbackSavedTemporalQueries.add(Map<String, dynamic>.from(spec));
      return 'memory://queries/${spec['id']}.json';
    }
    final res = await dispatchResearchAsync({
      'op': 'save_temporal_query',
      'spec': spec,
    });
    return (res['path'] as String?) ?? '';
  }

  Future<List<Map<String, dynamic>>> listTemporalQueries() async {
    if (!ParabolaBridge.isAvailable) {
      return List<Map<String, dynamic>>.from(_fallbackSavedTemporalQueries);
    }
    final res = await dispatchResearchAsync({'op': 'list_temporal_queries'});
    return asMapList(res['queries']);
  }

  Future<bool> deleteTemporalQuery(String queryId) async {
    if (!ParabolaBridge.isAvailable) {
      final before = _fallbackSavedTemporalQueries.length;
      _fallbackSavedTemporalQueries.removeWhere((q) => q['id'] == queryId);
      return _fallbackSavedTemporalQueries.length < before;
    }
    final res = await dispatchResearchAsync({
      'op': 'delete_temporal_query',
      'query_id': queryId,
    });
    return res['deleted'] == true;
  }

  Future<String> exportTemporalQuery(
      Map<String, dynamic> report, String format) async {
    if (!ParabolaBridge.isAvailable) {
      final matches = asMapList(report['matches']);
      if (format.toLowerCase() == 'csv') {
        return 'start_utc,end_utc,duration_days\n'
            '${matches.map((m) => '${m['startUtc']},${m['endUtc']},${m['durationDays']}').join('\n')}';
      }
      return '# ${report['queryName']}\n\nMatches: ${matches.length}\n';
    }
    final res = await dispatchResearchAsync({
      'op': 'export_temporal_query',
      'report': report,
      'format': format,
    });
    return (res['content'] as String?) ?? '';
  }

  List<Map<String, dynamic>> getFeatureCatalog({
    String? tradition,
    String? exposureLevel,
  }) {
    if (ParabolaBridge.isAvailable) {
      try {
        final res = dispatchResearch({
          'op': 'get_feature_catalog',
          if (tradition != null) 'tradition': tradition,
          if (exposureLevel != null) 'exposure_level': exposureLevel,
        });
        return asMapList(res['entries']);
      } catch (_) {}
    }
    final maxRank =
        exposureLevel != null ? _exposureRank(exposureLevel) : null;
    final normTrad = tradition?.trim().toLowerCase();
    return _kFallbackFeatureCatalog.where((e) {
      final tradOk = normTrad == null ||
          normTrad.isEmpty ||
          normTrad == 'all' ||
          e['tradition'] == normTrad ||
          e['tradition'] == 'both';
      final expOk = maxRank == null ||
          _exposureRank(e['minExposure'] as String) <= maxRank;
      return tradOk && expOk;
    }).toList();
  }

  List<Map<String, dynamic>> searchUniversal({
    required String query,
    String? categoryFilter,
    bool includeKb = true,
    bool includeCases = false,
    bool includeSavedQueries = true,
  }) {
    if (ParabolaBridge.isAvailable) {
      try {
        final res = dispatchResearch({
          'op': 'search_universal',
          'query': query,
          if (categoryFilter != null) 'category_filter': categoryFilter,
          'include_kb': includeKb,
          'include_cases': includeCases,
          'include_saved_queries': includeSavedQueries,
        });
        return asMapList(res['hits']);
      } catch (_) {}
    }
    final ql = query.trim().toLowerCase();
    final hits = <Map<String, dynamic>>[];
    bool catOk(String c) =>
        categoryFilter == null ||
        categoryFilter.isEmpty ||
        categoryFilter == 'all' ||
        categoryFilter == c;
    for (final f in _kFallbackFeatureCatalog) {
      if (!catOk(f['category'] as String)) continue;
      final aliases = (f['aliases'] as List).cast<String>();
      final matched = ql.isEmpty ||
          (f['title'] as String).toLowerCase().contains(ql) ||
          (f['subtitle'] as String).toLowerCase().contains(ql) ||
          (f['id'] as String).toLowerCase().contains(ql) ||
          aliases.any((a) => a.toLowerCase().contains(ql));
      if (matched) {
        hits.add({
          'id': f['id'],
          'title': f['title'],
          'subtitle': f['subtitle'],
          'category': f['category'],
          'resultKind': 'feature',
          'pinnable': true,
          'kbSlug': f['kbSlug'],
          'routePayload': f['routePayload'],
        });
      }
    }
    if (includeSavedQueries && catOk('saved_temporal_query')) {
      for (final sq in _fallbackSavedTemporalQueries) {
        final nm = (sq['name'] as String?) ?? '';
        final id = (sq['id'] as String?) ?? '';
        if (ql.isEmpty ||
            nm.toLowerCase().contains(ql) ||
            id.toLowerCase().contains(ql)) {
          hits.add({
            'id': id,
            'title': nm,
            'subtitle': 'Saved Temporal Query',
            'category': 'saved_temporal_query',
            'resultKind': 'saved_query',
            'pinnable': true,
            'kbSlug': null,
            'routePayload': 'query:$id',
          });
        }
      }
    }
    return hits;
  }

  List<Map<String, dynamic>> evaluatePinnedFeatures({
    required List<Map<String, dynamic>> pins,
    required double jdUt,
    required double lat,
    required double lon,
    int? siderealAyanamsa,
  }) {
    if (pins.isEmpty) return const [];
    if (ParabolaBridge.isAvailable) {
      try {
        final res = dispatchResearch({
          'op': 'evaluate_pinned_features',
          'pins': pins,
          'jd_ut': jdUt,
          'lat': lat,
          'lon': lon,
          if (siderealAyanamsa != null) 'sidereal_ayanamsa': siderealAyanamsa,
        });
        return asMapList(res['items']);
      } catch (_) {}
    }
    return pins.map((p) {
      final id = (p['id'] as String?) ?? '';
      final meta = _kFallbackFeatureCatalog.cast<Map<String, dynamic>?>().firstWhere(
            (e) => e?['id'] == id,
            orElse: () => null,
          );
      final title = ((p['label'] as String?) ?? '').isNotEmpty
          ? p['label'] as String
          : (meta?['title'] as String?) ?? id;
      return {
        'id': id,
        'kind': (p['kind'] as String?) ?? 'observatory_page',
        'title': title,
        'summaryValue': (meta?['title'] as String?) ?? title,
        'subtitle': (meta?['subtitle'] as String?) ?? 'Tap to open Observatory',
        'routePayload': (meta?['routePayload'] as String?) ?? 'observatory:$id',
      };
    }).toList();
  }
}
