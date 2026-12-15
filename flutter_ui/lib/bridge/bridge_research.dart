part of '../ffi_bridge.dart';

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
        'transit_body_id': ?transitBodyId,
        'transit_lon_deg': ?transitLonDeg,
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
        'moon_sidereal_lon': ?moonSiderealLon,
      });

  Future<Map<String, dynamic>> getNakshatraAdv({
    required double natalMoonLonSid,
    double? transitMoonLonSid,
    List<int> otherTransitSigns = const [],
  }) =>
      dispatchResearchAsync({
        'op': 'nakshatra_adv',
        'natal_moon_lon_sid': natalMoonLonSid,
        'transit_moon_lon_sid': ?transitMoonLonSid,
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
      'natal_moon_lon_sid': ?natalMoonLonSid,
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
        'horary_number': ?horaryNumber,
        'ayanamsa_id': ?ayanamsaId,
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
      return const {};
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
        'sidereal_ayanamsa': ?siderealAyanamsa,
        'profile': profile,
        'custom_orb': ?customOrb,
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
    final res = await dispatchResearchAsync({
      'op': 'run_temporal_query',
      'spec': spec,
    });
    return (res['report'] as Map).cast<String, dynamic>();
  }

  Future<String> saveTemporalQuery(Map<String, dynamic> spec) async {
    final res = await dispatchResearchAsync({
      'op': 'save_temporal_query',
      'spec': spec,
    });
    return (res['path'] as String?) ?? '';
  }

  Future<List<Map<String, dynamic>>> listTemporalQueries() async {
    final res = await dispatchResearchAsync({'op': 'list_temporal_queries'});
    return asMapList(res['queries']);
  }

  Future<bool> deleteTemporalQuery(String queryId) async {
    final res = await dispatchResearchAsync({
      'op': 'delete_temporal_query',
      'query_id': queryId,
    });
    return res['deleted'] == true;
  }

  Future<String> exportTemporalQuery(
      Map<String, dynamic> report, String format) async {
    final res = await dispatchResearchAsync({
      'op': 'export_temporal_query',
      'report': report,
      'format': format,
    });
    return (res['content'] as String?) ?? '';
  }

  List<Map<String, dynamic>> searchUniversal({
    required String query,
    String? categoryFilter,
    bool includeKb = true,
    bool includeCases = false,
    bool includeSavedQueries = true,
  }) {
    try {
      final res = dispatchResearch({
        'op': 'search_universal',
        'query': query,
        'category_filter': ?categoryFilter,
        'include_kb': includeKb,
        'include_cases': includeCases,
        'include_saved_queries': includeSavedQueries,
      });
      return asMapList(res['hits']);
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> getSecondaryProgression({
    required double birthJdUt,
    required double targetJdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int? siderealAyanamsa,
    /// 'secondary' (day = year), 'tertiary' (day = sidereal month) or 'minor' (month = year).
    String rate = 'secondary',
    /// 'quotidian' (cast for the progressed moment) or 'solar_arc' (natal MC
    /// moved by the arc, Ascendant and cusps derived from it).
    String angles = 'quotidian',
  }) =>
      dispatchResearchAsync({
        'op': 'secondary_progression',
        'birth_jd_ut': birthJdUt,
        'target_jd_ut': targetJdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'sidereal_ayanamsa': ?siderealAyanamsa,
        'rate': rate,
        'angles': angles,
      });

  /// New and full moons of the secondary-progressed Moon, by age.
  Future<Map<String, dynamic>> getProgressedLunations({
    required double birthJdUt,
    double spanYears = 100,
  }) =>
      dispatchResearchAsync({
        'op': 'progressed_lunations',
        'birth_jd_ut': birthJdUt,
        'span_years': spanYears,
      });

  /// Valens decennials, lord of the orb and Gauquelin sectors.
  Future<Map<String, dynamic>> getExtraTechniques({
    required double birthJdUt,
    required double targetJdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
  }) async {
    final res = await dispatchResearchAsync({
      'op': 'extra_techniques',
      'birth_jd_ut': birthJdUt,
      'target_jd_ut': targetJdUt,
      'lat': lat,
      'lon': lon,
      'hsys': hsys,
    });
    return (res['report'] as Map?)?.cast<String, dynamic>() ?? const {};
  }

  Future<Map<String, dynamic>> getSolarArcDirections({
    required double birthJdUt,
    required double targetJdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int? siderealAyanamsa,
  }) =>
      dispatchResearchAsync({
        'op': 'solar_arc_directions',
        'birth_jd_ut': birthJdUt,
        'target_jd_ut': targetJdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'sidereal_ayanamsa': ?siderealAyanamsa,
      });

  Future<Map<String, dynamic>> getPlanetaryReturn({
    required double birthJdUt,
    required double afterJdUt,
    required double lat,
    required double lon,
    required int bodyId,
    String hsys = 'P',
    int? siderealAyanamsa,
  }) =>
      dispatchResearchAsync({
        'op': 'planetary_return',
        'birth_jd_ut': birthJdUt,
        'after_jd_ut': afterJdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'body_id': bodyId,
        'sidereal_ayanamsa': ?siderealAyanamsa,
      });

  Future<Map<String, dynamic>> getPlanetaryHours({
    required double jdUt,
    required double lat,
    required double lon,
  }) =>
      dispatchResearchAsync({
        'op': 'planetary_hours',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
      });

  Future<Map<String, dynamic>> judgeHorary({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int quesitedHouse = 7,
    bool includeMinor = false,
    int? siderealAyanamsa,
  }) =>
      dispatchResearchAsync({
        'op': 'horary_judgment',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'quesited_house': quesitedHouse,
        'include_minor_aspects': includeMinor,
        'sidereal_ayanamsa': ?siderealAyanamsa,
      });

  Future<Map<String, dynamic>> getDecumbiture({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int? siderealAyanamsa,
  }) =>
      dispatchResearchAsync({
        'op': 'decumbiture',
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'hsys': hsys,
        'sidereal_ayanamsa': ?siderealAyanamsa,
      });

  Future<Map<String, dynamic>> getMundaneReport({
    required double startJdUt,
    required double endJdUt,
  }) =>
      dispatchResearchAsync({
        'op': 'mundane_report',
        'start_jd_ut': startJdUt,
        'end_jd_ut': endJdUt,
      });

  Future<Map<String, dynamic>> searchElections({
    required String category,
    required double startJdUt,
    required double endJdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    int stepMinutes = 60,
    int maxResults = 10,
    double minScore = 55.0,
    bool vetoVoidOfCourse = true,
    bool includeHoraryJudgment = false,
    int horaryQuesitedHouse = 7,
  }) =>
      dispatchResearchAsync({
        'op': 'electional_search',
        'config': {
          'category': category,
          'startJdUt': startJdUt,
          'endJdUt': endJdUt,
          'lat': lat,
          'lon': lon,
          'hsys': hsys,
          'stepMinutes': stepMinutes,
          'maxResults': maxResults,
          'minScore': minScore,
          'vetoVoidOfCourse': vetoVoidOfCourse,
          'includeHoraryJudgment': includeHoraryJudgment,
          'horaryQuesitedHouse': horaryQuesitedHouse,
        },
      });

  Future<List<Map<String, dynamic>>> setElectionAlert(
      Map<String, dynamic> alert) async {
    final res = await dispatchResearchAsync({
      'op': 'set_election_alert',
      'alert': alert,
    });
    return asMapList(res['alerts']);
  }

  Future<List<Map<String, dynamic>>> listElectionAlerts() async {
    final res = await dispatchResearchAsync({'op': 'list_election_alerts'});
    return asMapList(res['alerts']);
  }

  Future<bool> deleteElectionAlert(String id) async {
    final res = await dispatchResearchAsync({
      'op': 'delete_election_alert',
      'id': id,
    });
    return res['deleted'] == true;
  }

  Future<List<Map<String, dynamic>>> dueElectionAlerts(double nowJdUt) async {
    final res = await dispatchResearchAsync({
      'op': 'due_election_alerts',
      'now_jd_ut': nowJdUt,
    });
    return asMapList(res['alerts']);
  }

  List<Map<String, dynamic>> evaluatePinnedFeatures({
    required List<Map<String, dynamic>> pins,
    required double jdUt,
    required double lat,
    required double lon,
    int? siderealAyanamsa,
  }) {
    if (pins.isEmpty) return const [];
    try {
      final res = dispatchResearch({
        'op': 'evaluate_pinned_features',
        'pins': pins,
        'jd_ut': jdUt,
        'lat': lat,
        'lon': lon,
        'sidereal_ayanamsa': ?siderealAyanamsa,
      });
      return asMapList(res['items']);
    } catch (_) {
      return const [];
    }
  }
}
