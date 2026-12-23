import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/civil_time.dart';
import '../ffi_bridge.dart';
import '../print/print_jobs.dart';
import '../print/print_sheet.dart';
import '../l10n/parabola_l10n.dart';
import '../services/feature_route_dispatcher.dart';
import '../theme.dart';
import '../widgets/astro_primitives.dart';
import '../widgets/chart_context_selector_bar.dart';
import '../widgets/dashboard/universal_search_sheet.dart';
import '../widgets/knowledgebase_sheet.dart';
import '../widgets/observatory/cyclic_index_view.dart';
import '../widgets/observatory/observatory_jyotish_panels.dart';
import '../widgets/observatory/observatory_tropical_panels.dart';
import '../widgets/observatory/observatory_varga_panel.dart';
import '../icons/parabola_icons.dart';
import '../design_tokens.dart';

class _ObservatorySectionDef {
  final String id;
  final String title;
  final String tradition; // 'jyotish' | 'tropical' | 'both'
  final String minExposure; // 'standard' | 'advanced' | 'research'
  final IconData icon;
  final String? kbSlug;
  /// Knowledge lens that must be on for the section to be listed.
  final String? lens;

  const _ObservatorySectionDef({
    required this.id,
    required this.title,
    required this.tradition,
    required this.minExposure,
    required this.icon,
    this.kbSlug,
    this.lens,
  });
}

const List<_ObservatorySectionDef> _kObservatorySections = [
  _ObservatorySectionDef(id: 'observatory_overview', title: 'Overview', tradition: 'both', minExposure: 'standard', icon: PIcons.dashboard_customize_rounded),
  // Sidereal (12)
  _ObservatorySectionDef(id: 'varga_explorer', title: 'Varga Explorer (D1–D150)', tradition: 'jyotish', minExposure: 'advanced', icon: PIcons.grid_view_rounded, kbSlug: 'kb://traditions/shodashavarga'),
  _ObservatorySectionDef(id: 'varga_d9', title: 'Navamsha (D-9)', tradition: 'jyotish', minExposure: 'standard', icon: PIcons.grid_on_rounded, kbSlug: 'kb://traditions/shodashavarga'),
  _ObservatorySectionDef(id: 'varga_d150', title: 'Nadiamsa (D-150)', tradition: 'jyotish', minExposure: 'research', icon: PIcons.grain_rounded, kbSlug: 'kb://traditions/d150-nadiamsa'),
  _ObservatorySectionDef(id: 'shadbala', title: 'Shadbala & Avasthas', tradition: 'jyotish', minExposure: 'advanced', icon: PIcons.balance_rounded, kbSlug: 'kb://traditions/shadbala-and-avasthas'),
  _ObservatorySectionDef(id: 'ashtakavarga', title: 'Ashtakavarga & Kakshyas', tradition: 'jyotish', minExposure: 'advanced', icon: PIcons.table_chart_rounded, kbSlug: 'kb://traditions/ashtakavarga'),
  _ObservatorySectionDef(id: 'yogas_explorer', title: 'Classical Yogas', tradition: 'jyotish', minExposure: 'advanced', icon: PIcons.auto_awesome_rounded, kbSlug: 'kb://traditions/shadbala-and-avasthas'),
  _ObservatorySectionDef(id: 'overlay_special_lagnas', title: 'Special Lagnas & Upagrahas', tradition: 'jyotish', minExposure: 'standard', icon: PIcons.adjust_rounded, kbSlug: 'kb://traditions/jaimini-sutras'),
  _ObservatorySectionDef(id: 'dasha_explorer', title: 'Dasha Explorer', tradition: 'jyotish', minExposure: 'standard', icon: PIcons.hourglass_bottom_rounded, kbSlug: 'kb://traditions/dasha-systems'),
  _ObservatorySectionDef(id: 'jaimini', title: 'Jaimini Sutras', tradition: 'jyotish', minExposure: 'advanced', icon: PIcons.hub_rounded, kbSlug: 'kb://traditions/jaimini-sutras'),
  _ObservatorySectionDef(id: 'nakshatra_explorer', title: 'Nakshatra & Ashtakoota', tradition: 'jyotish', minExposure: 'standard', icon: PIcons.brightness_3_rounded, kbSlug: 'kb://traditions/nakshatras-lunar-mansions'),
  _ObservatorySectionDef(id: 'panchanga', title: 'Daily Panchanga', tradition: 'jyotish', minExposure: 'standard', icon: PIcons.wb_sunny_outlined, kbSlug: 'kb://traditions/panchanga-muhurta'),
  _ObservatorySectionDef(id: 'muhurta', title: 'Electional Muhurta', tradition: 'jyotish', minExposure: 'advanced', icon: PIcons.event_available_rounded, kbSlug: 'kb://traditions/panchanga-muhurta'),
  _ObservatorySectionDef(id: 'varshaphala_kp', title: 'Varshaphala & KP 249', tradition: 'jyotish', minExposure: 'research', icon: PIcons.track_changes_rounded, kbSlug: 'kb://traditions/varshaphala-tajika'),
  // Tropical (11 incl. overlays & Temporal Lab)
  _ObservatorySectionDef(id: 'tropical_dignities', title: 'Dignities & Bounds', tradition: 'tropical', minExposure: 'advanced', icon: PIcons.shield_outlined, kbSlug: 'kb://traditions/hellenistic-and-medieval-methods'),
  _ObservatorySectionDef(id: 'master_of_nativity', title: 'Master of the Nativity', tradition: 'tropical', minExposure: 'advanced', icon: PIcons.workspace_premium_rounded, kbSlug: 'kb://traditions/master-of-the-nativity'),
  _ObservatorySectionDef(id: 'antiscia', title: 'Antiscia & Mirrors', tradition: 'tropical', minExposure: 'advanced', icon: PIcons.flip_rounded, kbSlug: 'kb://traditions/antiscia-contra-antiscia'),
  _ObservatorySectionDef(id: 'overlay_antiscia', title: 'Chart Overlays Control', tradition: 'both', minExposure: 'standard', icon: PIcons.layers_rounded, kbSlug: 'kb://traditions/antiscia-contra-antiscia'),
  _ObservatorySectionDef(id: 'zr_explorer', title: 'Zodiacal Releasing Bridge', tradition: 'tropical', minExposure: 'standard', icon: PIcons.timelapse_rounded, kbSlug: 'kb://traditions/zodiacal-releasing'),
  _ObservatorySectionDef(id: 'profections_firdaria', title: 'Profections & Firdaria', tradition: 'tropical', minExposure: 'standard', icon: PIcons.rotate_right_rounded, kbSlug: 'kb://traditions/annual-profections'),
  _ObservatorySectionDef(id: 'primary_directions', title: 'Distributions & Directions', tradition: 'tropical', minExposure: 'research', icon: PIcons.explore_rounded, kbSlug: 'kb://traditions/hellenistic-and-medieval-methods'),
  _ObservatorySectionDef(id: 'tropical_charts', title: 'Returns, Harmonics & 90° Dial', tradition: 'tropical', minExposure: 'research', icon: PIcons.donut_large_rounded, kbSlug: 'kb://traditions/uranian-midpoints-90-dial'),
  _ObservatorySectionDef(id: 'progressions_solar_arc', title: 'Progressions, Solar Arc & Returns', tradition: 'tropical', minExposure: 'standard', icon: PIcons.timeline_rounded, kbSlug: 'kb://traditions/annual-profections'),
  _ObservatorySectionDef(id: 'electional_lab', title: 'Electional, Horary & Hours', tradition: 'tropical', minExposure: 'advanced', icon: PIcons.event_available_rounded, kbSlug: 'kb://traditions/hellenistic-and-medieval-methods'),
  _ObservatorySectionDef(id: 'cyclic_index', title: 'Cyclic Index', tradition: 'both', minExposure: 'standard', icon: PIcons.show_chart_rounded, kbSlug: 'kb://traditions/barbault-cyclic-index', lens: 'mundane'),
  _ObservatorySectionDef(id: 'temporal_research_lab', title: 'Temporal Query Lab', tradition: 'both', minExposure: 'research', icon: PIcons.query_stats_rounded),
];

int _expRank(String exp) {
  switch (exp.toLowerCase()) {
    case 'standard':
      return 0;
    case 'advanced':
      return 1;
    default:
      return 2;
  }
}


/// Localized section title; falls back to the English definition.
String _sectionTitle(BuildContext context, _ObservatorySectionDef s) {
  final l = l10nOf(context);
  return switch (s.id) {
    'observatory_overview' => l.toolObsSectionOverview,
    'varga_explorer' => l.toolObsSectionVargaExplorer,
    'shadbala' => l.toolObsSectionShadbala,
    'ashtakavarga' => l.toolObsSectionAshtakavarga,
    'yogas_explorer' => l.toolObsSectionYogas,
    'overlay_special_lagnas' => l.toolObsSectionSpecialLagnas,
    'dasha_explorer' => l.toolObsSectionDashaExplorer,
    'jaimini' => l.toolObsSectionJaimini,
    'nakshatra_explorer' => l.toolObsSectionNakshatra,
    'panchanga' => l.toolObsSectionPanchanga,
    'muhurta' => l.toolObsSectionMuhurta,
    'varshaphala_kp' => l.toolObsSectionVarshaphala,
    'tropical_dignities' => l.toolObsSectionDignities,
    'master_of_nativity' => l.toolObsSectionMasterOfNativity,
    'antiscia' => l.toolObsSectionAntiscia,
    'overlay_antiscia' => l.toolObsSectionOverlays,
    'zr_explorer' => l.toolObsSectionZr,
    'profections_firdaria' => l.toolObsSectionProfections,
    'primary_directions' => l.toolObsSectionDirections,
    'tropical_charts' => l.toolObsSectionTropicalCharts,
    'progressions_solar_arc' => l.toolObsSectionProgressions,
    'electional_lab' => l.toolObsSectionElectional,
    'temporal_research_lab' => l.toolObsSectionTemporalLab,
    'cyclic_index' => l.cyclesSectionTitle,
    _ => s.title,
  };
}

class AdvancedAnalysisHubScreen extends StatefulWidget {
  final String? initialFeatureId;
  final double? jdUt;
  final double? lat;
  final double? lon;
  final String hsys;
  final int ayanamsa;
  final String? chartName;
  final String? initialQueryId;

  const AdvancedAnalysisHubScreen({
    super.key,
    this.initialFeatureId,
    this.jdUt,
    this.lat,
    this.lon,
    this.hsys = 'W',
    this.ayanamsa = 1,
    this.chartName,
    this.initialQueryId,
  });

  @override
  State<AdvancedAnalysisHubScreen> createState() =>
      _AdvancedAnalysisHubScreenState();
}

class _AdvancedAnalysisHubScreenState extends State<AdvancedAnalysisHubScreen> {
  late String _activeFeatureId =
      widget.initialFeatureId ?? 'observatory_overview';
  String _traditionFilter = 'all'; // 'all' | 'jyotish' | 'tropical'
  double _jdUt = 2451545.0;
  double _lat = 51.4779;
  double _lon = -0.0015;
  String _hsys = 'W';
  int _ayanamsa = 1;
  String? _chartName;
  bool _argsApplied = false;

  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _payload;

  // Interactive parameters across templates
  ResolvedChartContext? _chartContext;
  String _selectedVarga = 'D9';
  bool _vargaIsSouth = false;
  VargaConventionsConfig _vargaConventions = const VargaConventionsConfig();
  String _squareText = '';
  Map<String, dynamic>? _selectedVargaAnalysis;
  Map<String, dynamic>? _vargaSensitivity;
  double _activeMoonLonSid = 120.0;
  double _partnerMoonLonSid = 45.0;
  int _zrLotIndex = 0;
  String _boundsProfile = 'egyptian';
  String _masterLens = 'medieval';
  String _hellenisticMethod = 'porphyry_antiochus';
  String _luminaryPolicy = 'exclude_sun_only';
  bool _allowModernMasterPlanets =
      AppThemeController.instance.defaultChartSettings.allowModernMasterOfNativity;
  String _muhurtaActivity = 'general_auspicious';
  int? _kpHoraryNumber;
  final TextEditingController _kpHoraryCtrl = TextEditingController();
  int _profectionHouse = 1;
  String _temporalExportText = '';
  List<Map<String, dynamic>> _savedQueries = const [];

  @override
  void initState() {
    super.initState();
    final loc = AppThemeController.instance.userLocation;
    _jdUt = widget.jdUt ?? nowUtcJd();
    _lat = widget.lat ?? loc?.lat ?? 51.4779;
    _lon = widget.lon ?? loc?.lon ?? -0.0015;
    _hsys = widget.hsys;
    _ayanamsa = widget.ayanamsa;
    _chartName = widget.chartName;
    if (_activeFeatureId == 'varga_d150') _selectedVarga = 'D150';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_argsApplied) {
      _argsApplied = true;
      final args = ModalRoute.of(context)?.settings.arguments;
      final resolved = resolveSmartChartFallback(routeArgs: args);
      _chartContext = resolved;
      if (args is ObservatoryRouteArgs) {
        _activeFeatureId = args.featureId;
      } else if (args is Map && args['featureId'] is String) {
        _activeFeatureId = args['featureId'] as String;
      }
      _jdUt = resolved.jdUt;
      _lat = resolved.lat;
      _lon = resolved.lon;
      _hsys = resolved.hsys;
      _ayanamsa = resolved.siderealAyanamsa ?? 1;
      _chartName = resolved.displayTitle;
      if (_activeFeatureId == 'varga_d150') _selectedVarga = 'D150';
      if (_activeFeatureId == 'varga_d9') _selectedVarga = 'D9';
      _loadActiveFeature();
    }
  }

  void _applyChartContext(ResolvedChartContext next) {
    setState(() {
      _chartContext = next;
      _jdUt = next.jdUt;
      _lat = next.lat;
      _lon = next.lon;
      _hsys = next.hsys;
      _ayanamsa = next.siderealAyanamsa ?? 1;
      _chartName = next.displayTitle;
    });
    _loadActiveFeature();
  }

  @override
  void dispose() {
    _kpHoraryCtrl.dispose();
    super.dispose();
  }

  _ObservatorySectionDef get _activeMeta =>
      _kObservatorySections.firstWhere(
        (s) => s.id == _activeFeatureId,
        orElse: () => _kObservatorySections.first,
      );

  Future<void> _loadActiveFeature() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_activeFeatureId == 'temporal_research_lab') {
        _savedQueries = await ParabolaBridge().listTemporalQueries();
      }
      if (!ParabolaBridge.isAvailable) {
        setState(() {
          _payload = {
            'offlinePreview': true,
            'featureId': _activeFeatureId,
            'jdUt': _jdUt,
            'lat': _lat,
            'lon': _lon,
          };
          _loading = false;
        });
        return;
      }

      final b = ParabolaBridge();
      Map<String, dynamic> data;
      switch (_activeFeatureId) {
        case 'observatory_overview':
        case 'panchanga':
          data = await b.getPanchanga(jdUt: _jdUt, lat: _lat, lon: _lon);
          break;
        case 'varga_explorer':
        case 'varga_d9':
        case 'varga_d150':
          final convMap = _vargaConventions.toWire();
          data = await b.getVargaSuite(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            ayanamsa: _ayanamsa,
            conventions: convMap,
          );
          _selectedVargaAnalysis = b.getVargaChart(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            hsys: _hsys,
            siderealAyanamsa: _ayanamsa,
            division: _selectedVarga,
            conventions: convMap,
          );
          _vargaSensitivity = await b.getVargaSensitivity(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            ayanamsa: _ayanamsa,
          );
          _squareText = await b.getVargaSquareText(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            division: _selectedVarga,
            ayanamsa: _ayanamsa,
            conventions: convMap,
          );
          break;
        case 'shadbala':
          data = await b.getShadbala(jdUt: _jdUt, lat: _lat, lon: _lon, ayanamsa: _ayanamsa);
          break;
        case 'ashtakavarga':
          data = await b.getAshtakavarga(jdUt: _jdUt, lat: _lat, lon: _lon, ayanamsa: _ayanamsa);
          break;
        case 'yogas_explorer':
          data = await b.getYogas(jdUt: _jdUt, lat: _lat, lon: _lon, ayanamsa: _ayanamsa);
          break;
        case 'overlay_special_lagnas':
          data = await b.getJyotishSpecialPoints(jdUt: _jdUt, lat: _lat, lon: _lon, ayanamsa: _ayanamsa);
          break;
        case 'dasha_explorer':
          data = await b.getKalachakraDasha(birthJdUt: _jdUt, lat: _lat, lon: _lon, ayanamsa: _ayanamsa);
          break;
        case 'jaimini':
          data = await b.getJaimini(jdUt: _jdUt, lat: _lat, lon: _lon, ayanamsa: _ayanamsa);
          break;
        case 'nakshatra_explorer':
          final chartMap = b.getChartAnalysis(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            hsys: _hsys,
            siderealAyanamsa: _ayanamsa,
          );
          final planets = asMapList(chartMap?['planets']);
          for (final p in planets) {
            if (p['id'] == 1 ||
                '${p['name'] ?? ''}'.trim().toLowerCase() == 'moon') {
              final ml = (p['lon'] as num?)?.toDouble();
              if (ml != null && ml.isFinite) _activeMoonLonSid = ml;
              break;
            }
          }
          final nakData = await b.getNakshatraAdv(
            natalMoonLonSid: _activeMoonLonSid,
            transitMoonLonSid: _partnerMoonLonSid,
          );
          final kootaData = await b.getAshtakoota(
            moonALonSid: _activeMoonLonSid,
            moonBLonSid: _partnerMoonLonSid,
          );
          data = {
            ...nakData,
            'ashtakoota': kootaData['report'] ?? kootaData,
          };
          break;
        case 'muhurta':
          final list = await b.searchMuhurta(
            startJd: _jdUt,
            endJd: _jdUt + 7.0,
            lat: _lat,
            lon: _lon,
            activity: _muhurtaActivity,
          );
          data = {'candidates': list};
          break;
        case 'varshaphala_kp':
          final kp = await b.getKpChart(jdUt: _jdUt, lat: _lat, lon: _lon, horaryNumber: _kpHoraryNumber);
          final taj = await b.getVarshaphala(birthJdUt: _jdUt, birthLat: _lat, birthLon: _lon);
          data = {'kp': kp['report'], 'tajika': taj['report']};
          break;
        case 'tropical_dignities':
          data = await b.getTropicalDignity(jdUt: _jdUt, lat: _lat, lon: _lon, hsys: _hsys, bounds: _boundsProfile);
          break;
        case 'master_of_nativity':
          data = await b.getMasterOfNativity(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            hsys: _hsys,
            lens: _masterLens,
            hellenisticMethod: _hellenisticMethod,
            luminaryPolicy: _luminaryPolicy,
            allowModernPlanets: _allowModernMasterPlanets,
          );
          break;
        case 'antiscia':
        case 'overlay_antiscia':
          data = await b.getAntiscia(jdUt: _jdUt, lat: _lat, lon: _lon, hsys: _hsys);
          break;
        case 'profections_firdaria':
          final prof = await b.getProfections(
            birthJdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            targetJd: nowUtcJd(),
          );
          Map<String, dynamic>? extra;
          try {
            extra = await b.getExtraTechniques(
                birthJdUt: _jdUt, targetJdUt: nowUtcJd(), lat: _lat, lon: _lon, hsys: _hsys);
          } catch (_) {}
          data = {...prof, 'extraTechniques': ?extra};
          break;
        case 'zr_explorer':
          data = b.getZrPeriods(
                jdUt: _jdUt,
                lat: _lat,
                lon: _lon,
                hsys: _hsys,
                lotIndex: _zrLotIndex,
                siderealAyanamsa: _ayanamsa,
              ) ??
              const <String, dynamic>{};
          break;
        case 'primary_directions':
          final pd = await b.getPrimaryDirections(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            hsys: _hsys,
          );
          final dist = await b.getDistributions(
            jdUt: _jdUt,
            lat: _lat,
            lon: _lon,
            hsys: _hsys,
            boundsProfile: _boundsProfile,
          );
          data = {
            'primaryDirections': pd['report'] ?? pd,
            'distributions': dist['report'] ?? dist,
          };
          break;
        case 'tropical_charts':
          final harm = await b.getHarmonicSpectrum(jdUt: _jdUt, lat: _lat, lon: _lon, hsys: _hsys);
          final ls = await b.getLocalSpace(jdUt: _jdUt, lat: _lat, lon: _lon, hsys: _hsys);
          final dial = await b.getUranian90Dial(jdUt: _jdUt, lat: _lat, lon: _lon, hsys: _hsys);
          data = {'harmonics': harm['report'], 'localSpace': ls['report'], 'dial90': dial};
          break;
        case 'progressions_solar_arc':
          final target = nowUtcJd();
          Map<String, dynamic>? prog;
          Map<String, dynamic>? tertiary;
          Map<String, dynamic>? minor;
          Map<String, dynamic>? arc;
          Map<String, dynamic>? sunRet;
          Map<String, dynamic>? moonRet;
          try {
            prog = await b.getSecondaryProgression(
              birthJdUt: _jdUt,
              targetJdUt: target,
              lat: _lat,
              lon: _lon,
              hsys: _hsys,
              siderealAyanamsa: _ayanamsa,
            );
          } catch (_) {}
          for (final rate in const ['tertiary', 'minor']) {
            try {
              final r = await b.getSecondaryProgression(
                birthJdUt: _jdUt,
                targetJdUt: target,
                lat: _lat,
                lon: _lon,
                hsys: _hsys,
                siderealAyanamsa: _ayanamsa,
                rate: rate,
              );
              if (rate == 'tertiary') tertiary = r; else minor = r;
            } catch (_) {}
          }
          try {
            arc = await b.getSolarArcDirections(
              birthJdUt: _jdUt,
              targetJdUt: target,
              lat: _lat,
              lon: _lon,
              hsys: _hsys,
              siderealAyanamsa: _ayanamsa,
            );
          } catch (_) {}
          try {
            sunRet = await b.getPlanetaryReturn(
              birthJdUt: _jdUt,
              afterJdUt: target,
              lat: _lat,
              lon: _lon,
              bodyId: 0,
              hsys: _hsys,
              siderealAyanamsa: _ayanamsa,
            );
          } catch (_) {}
          try {
            moonRet = await b.getPlanetaryReturn(
              birthJdUt: _jdUt,
              afterJdUt: target,
              lat: _lat,
              lon: _lon,
              bodyId: 1,
              hsys: _hsys,
              siderealAyanamsa: _ayanamsa,
            );
          } catch (_) {}
          data = {
            'progression': prog?['chart'],
            'tertiary': tertiary?['chart'],
            'minor': minor?['chart'],
            'solarArc': arc?['chart'],
            'sunReturn': sunRet?['report'],
            'moonReturn': moonRet?['report'],
          };
          break;
        case 'electional_lab':
          final now = nowUtcJd();
          Map<String, dynamic>? elections;
          Map<String, dynamic>? hours;
          Map<String, dynamic>? mundane;
          Map<String, dynamic>? decumbiture;
          List<Map<String, dynamic>> alerts = const [];
          try {
            // Rank the best available windows; the panel labels grades and
            // warns when nothing clears the traditional 55/100 bar.
            elections = await b.searchElections(
              category: 'general',
              startJdUt: now,
              endJdUt: now + 21.0,
              lat: _lat,
              lon: _lon,
              hsys: _hsys,
              stepMinutes: 60,
              maxResults: 6,
              minScore: 0.0,
            );
            final rep = (elections['report'] as Map?)?.cast<String, dynamic>();
            final list = rep?['candidates'] as List?;
            final best = list != null && list.isNotEmpty
                ? ((list.first as Map)['score'] as num?)?.toDouble()
                : null;
            if (rep != null && (best == null || best < 55.0)) {
              rep['thresholdRelaxed'] = true;
            }
          } catch (_) {}
          try {
            hours = await b.getPlanetaryHours(jdUt: now, lat: _lat, lon: _lon);
          } catch (_) {}
          try {
            mundane = await b.getMundaneReport(
              startJdUt: now - 365.0 * 2,
              endJdUt: now + 365.0 * 2,
            );
          } catch (_) {}
          try {
            decumbiture = await b.getDecumbiture(
              jdUt: now,
              lat: _lat,
              lon: _lon,
              hsys: _hsys,
              siderealAyanamsa: _ayanamsa,
            );
          } catch (_) {}
          try {
            alerts = await b.listElectionAlerts();
          } catch (_) {}
          data = {
            'elections': elections?['report'],
            'hours': hours?['report'],
            'mundane': mundane?['report'],
            'decumbiture': decumbiture?['report'],
            'alerts': alerts,
          };
          break;
        case 'temporal_research_lab':
          final spec = {
            'id': widget.initialQueryId ?? 'lab_query_1',
            'name': 'Profection House $_profectionHouse Lab',
            'birthJdUt': _jdUt,
            'birthLat': _lat,
            'birthLon': _lon,
            'startJd': _jdUt,
            'endJd': _jdUt + 365.25 * 5.0,
            'predicates': [
              {'kind': 'annual_profection', 'house': _profectionHouse},
            ],
          };
          data = await b.runTemporalQuery(spec);
          break;
        default:
          data = {'featureId': _activeFeatureId};
      }
      if (!mounted) return;
      setState(() {
        _payload = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _selectSection(String id) {
    if (_activeFeatureId == id) return;
    setState(() {
      _activeFeatureId = id;
      if (id == 'varga_d150') _selectedVarga = 'D150';
      if (id == 'varga_d9') _selectedVarga = 'D9';
    });
    _loadActiveFeature();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppThemeController.instance,
      builder: (context, _) {
        final ctrl = AppThemeController.instance;
        final curRank = _expRank(ctrl.exposureLevel);
        final filtered = _kObservatorySections.where((s) {
          final tradOk = _traditionFilter == 'all' ||
              s.tradition == _traditionFilter ||
              s.tradition == 'both';
          final expOk = _expRank(s.minExposure) <= curRank ||
              s.id == _activeFeatureId;
          final lensOk = s.lens == null || ctrl.knowledgeLenses.isLensActive(s.lens!);
          return tradOk && expOk && lensOk;
        }).toList();
        final l10n = l10nOf(context);
        final meta = _activeMeta;
        final isPinned = ctrl.isFeaturePinned(meta.id);

        return Scaffold(
          key: const Key('advanced_analysis_hub_screen'),
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            backgroundColor: AppTheme.appBarSurface,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.obsTitle,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${_chartName ?? l10n.toolObsLiveResearchEpoch} • ${formatChartMoment(_jdUt, lat: _lat, lon: _lon)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5),
                ),
              ],
            ),
            actions: [
              const LanguageQuickToggleButton(),
              IconButton(
                key: const Key('observatory_search_btn'),
                tooltip: l10n.dashSearchTooltip,
                icon: Icon(PIcons.search_rounded, color: AppTheme.secondary),
                onPressed: () => showUniversalSearchSheet(
                  context,
                  jdUt: _jdUt,
                  lat: _lat,
                  lon: _lon,
                  hsys: _hsys,
                  ayanamsa: _ayanamsa,
                  chartName: _chartName,
                  onOpenFeature: _selectSection,
                ),
              ),
              if (_payload != null)
                PrintButton(
                  key: const Key('observatory_print_btn'),
                  size: 22,
                  job: (l) => dataJob(
                    l,
                    title: _sectionTitle(context, meta),
                    subtitle: [
                      _chartName ?? l.toolObsLiveResearchEpoch,
                      formatChartMoment(_jdUt, lat: _lat, lon: _lon, weekday: false),
                    ].join(' · '),
                    data: _payload!,
                  ),
                ),
              IconButton(
                key: const Key('observatory_pin_active_btn'),
                tooltip: isPinned
                    ? l10n.actionUnpinFromDashboard
                    : l10n.actionPinToDashboard,
                icon: Icon(
                  isPinned ? PIcons.push_pin_rounded : PIcons.push_pin_outlined,
                  color: isPinned ? AppTheme.gold : AppTheme.textMuted,
                ),
                onPressed: () => ctrl.togglePinnedFeature(
                  PinnedFeatureRefConfig(
                    id: meta.id,
                    kind: 'observatory_page',
                    label: meta.title,
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildControlStrip(ctrl),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 900;
                    if (isWide) {
                      return Row(
                        children: [
                          SizedBox(
                            width: 268,
                            child: Material(
                              color: AppTheme.surface.withValues(alpha: 0.72),
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border(
                                      right: BorderSide(color: AppTheme.border)),
                                ),
                                child: ListView(
                                  key: const Key('observatory_sidebar_rail'),
                                  padding: const EdgeInsets.all(10),
                                  children: filtered.map((s) {
                                    final selected = s.id == _activeFeatureId;
                                    return ListTile(
                                      key: Key('obs_nav_${s.id}'),
                                      dense: true,
                                      selected: selected,
                                      selectedTileColor: AppTheme.primary
                                          .withValues(alpha: 0.14),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10)),
                                      leading: Icon(
                                        s.icon,
                                        size: 18,
                                        color: selected
                                            ? AppTheme.primary
                                            : AppTheme.textMuted,
                                      ),
                                      title: Text(
                                        _sectionTitle(context, s),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: selected
                                              ? AppTheme.text
                                              : AppTheme.textMuted,
                                          fontSize: 12.5,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                      onTap: () => _selectSection(s.id),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: _buildDetailBody(meta)),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Container(
                          height: 44,
                          color: AppTheme.surface.withValues(alpha: 0.6),
                          child: SingleChildScrollView(
                            key: const Key('observatory_mobile_section_strip'),
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            child: Row(
                              children: [
                                for (var idx = 0; idx < filtered.length; idx++) ...[
                                  if (idx > 0) const SizedBox(width: 6),
                                  ChoiceChip(
                                    key: Key('obs_nav_${filtered[idx].id}'),
                                    avatar: Icon(filtered[idx].icon, size: 14),
                                    label: Text(_sectionTitle(context, filtered[idx]),
                                        style: const TextStyle(fontSize: 11)),
                                    selected:
                                        filtered[idx].id == _activeFeatureId,
                                    visualDensity: AppDensity.compact,
                                    onSelected: (_) =>
                                        _selectSection(filtered[idx].id),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        Expanded(child: _buildDetailBody(meta)),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlStrip(AppThemeController ctrl) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final lvl in const ['standard', 'advanced', 'research'])
            ChoiceChip(
              key: Key('exposure_btn_$lvl'),
              label: Text(
                switch (lvl) {
                  'standard' => l10nOf(context).obsExposureStandard,
                  'advanced' => l10nOf(context).obsExposureAdvanced,
                  _ => l10nOf(context).obsExposureResearch,
                },
                style: const TextStyle(fontSize: 11),
              ),
              selected: ctrl.exposureLevel == lvl,
              visualDensity: AppDensity.compact,
              onSelected: (_) => ctrl.setExposureLevel(lvl),
            ),
          const SizedBox(width: 6),
          for (final t in const [
            ('all', 'All'),
            ('jyotish', 'Sidereal'),
            ('tropical', 'Tropical'),
          ])
            FilterChip(
              key: Key('tradition_filter_${t.$1}'),
              label: Text(
                  switch (t.$1) {
                    'jyotish' => l10nOf(context).obsFilterSidereal,
                    'tropical' => l10nOf(context).obsFilterTropical,
                    _ => l10nOf(context).obsFilterAll,
                  },
                  style: const TextStyle(fontSize: 11)),
              selected: _traditionFilter == t.$1,
              visualDensity: AppDensity.compact,
              onSelected: (_) => setState(() => _traditionFilter = t.$1),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailBody(_ObservatorySectionDef meta) {
    return ListView(
      key: Key('observatory_section_${meta.id}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ChartContextSelectorBar(
              current: _chartContext ??
                  ResolvedChartContext(
                    label: _chartName ?? l10nOf(context).toolObsChartFallback,
                    jdUt: _jdUt,
                    lat: _lat,
                    lon: _lon,
                    hsys: _hsys,
                    siderealAyanamsa: _ayanamsa,
                  ),
              onContextChanged: _applyChartContext,
            ),
          ),
        ),
        AstroSectionCard(
          title: _sectionTitle(context, meta),
          subtitle: '${switch (meta.tradition) {
            'jyotish' => l10nOf(context).obsFilterSidereal,
            'tropical' => l10nOf(context).obsFilterTropical,
            _ => l10nOf(context).toolObsBothTraditions,
          }.toUpperCase()} • ${switch (meta.minExposure) {
            'standard' => l10nOf(context).obsExposureStandard,
            'advanced' => l10nOf(context).obsExposureAdvanced,
            _ => l10nOf(context).obsExposureResearch,
          }.toUpperCase()}',
          icon: meta.icon,
          trailing: meta.kbSlug != null
              ? TextButton.icon(
                  onPressed: () => showKnowledgebaseArticleSheet(
                    context,
                    slug: meta.kbSlug!,
                  ),
                  icon: const Icon(PIcons.menu_book_rounded, size: 15),
                  label: Text(l10nOf(context).obsDocsButton, style: const TextStyle(fontSize: 11)),
                )
              : null,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AstroStatusPill(
                label: ParabolaBridge.isAvailable
                    ? l10nOf(context).toolObsNativeActive
                    : l10nOf(context).toolObsOfflinePreview,
                color: ParabolaBridge.isAvailable
                    ? AppTheme.success
                    : AppTheme.gold,
              ),
              AstroStatusPill(
                label: 'Hsys $_hsys • Aya $_ayanamsa',
                color: AppTheme.secondary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (_error != null)
          AstroEmptyState(
            icon: PIcons.warning_amber_rounded,
            title: l10nOf(context).toolObsComputationNotice,
            subtitle: _error!,
            action: OutlinedButton(
              onPressed: _loadActiveFeature,
              child: Text(l10nOf(context).actionRetry),
            ),
          )
        else
          _renderTemplateForSection(meta.id),
      ],
    );
  }

  Widget _renderTemplateForSection(String id) {
    final ctx = _chartContext ??
        ResolvedChartContext(
          label: _chartName ?? l10nOf(context).toolObsChartFallback,
          jdUt: _jdUt,
          lat: _lat,
          lon: _lon,
          hsys: _hsys,
          siderealAyanamsa: _ayanamsa,
        );
    switch (id) {
      case 'varga_explorer':
      case 'varga_d9':
      case 'varga_d150':
        return ObservatoryVargaPanel(
          chartContext: ctx,
          selectedVarga: _selectedVarga,
          isSouthStyle: _vargaIsSouth,
          conventions: _vargaConventions,
          vargaSuiteReport: _payload,
          selectedVargaAnalysis: _selectedVargaAnalysis,
          sensitivityReport: _vargaSensitivity,
          squareText: _squareText,
          onSelectVarga: (v) {
            setState(() => _selectedVarga = v);
            _loadActiveFeature();
          },
          onToggleSouth: (s) => setState(() => _vargaIsSouth = s),
          onConventionsChanged: (next) {
            setState(() => _vargaConventions = next);
            _loadActiveFeature();
          },
        );
      case 'overlay_special_lagnas':
      case 'shadbala':
      case 'ashtakavarga':
      case 'yogas_explorer':
      case 'dasha_explorer':
      case 'jaimini':
      case 'nakshatra_explorer':
      case 'panchanga':
      case 'muhurta':
      case 'varshaphala_kp':
        return buildObservatoryJyotishPanel(
          context,
          featureId: id,
          chartContext: ctx,
          payload: _payload,
          activeMoonLonSid: _activeMoonLonSid,
          partnerMoonLonSid: _partnerMoonLonSid,
          onPartnerMoonChanged: (lon) {
            setState(() => _partnerMoonLonSid = lon);
            _loadActiveFeature();
          },
          muhurtaActivity: _muhurtaActivity,
          onMuhurtaActivityChanged: (act) {
            setState(() => _muhurtaActivity = act);
            _loadActiveFeature();
          },
          kpHoraryCtrl: _kpHoraryCtrl,
          onCastKpHorary: (numVal) {
            setState(() => _kpHoraryNumber = numVal);
            _loadActiveFeature();
          },
        );
      case 'observatory_overview':
      case 'overlay_antiscia':
      case 'tropical_dignities':
      case 'master_of_nativity':
      case 'antiscia':
      case 'zr_explorer':
      case 'profections_firdaria':
      case 'primary_directions':
      case 'tropical_charts':
      case 'progressions_solar_arc':
      case 'electional_lab':
        return buildObservatoryTropicalPanel(
          context,
          featureId: id,
          chartContext: ctx,
          payload: _payload,
          boundsProfile: _boundsProfile,
          onBoundsChanged: (bp) {
            setState(() => _boundsProfile = bp);
            _loadActiveFeature();
          },
          masterLens: _masterLens,
          onMasterLensChanged: (lens) {
            setState(() => _masterLens = lens);
            _loadActiveFeature();
          },
          hellenisticMethod: _hellenisticMethod,
          onHellenisticMethodChanged: (m) {
            setState(() => _hellenisticMethod = m);
            _loadActiveFeature();
          },
          luminaryPolicy: _luminaryPolicy,
          onLuminaryPolicyChanged: (pol) {
            setState(() => _luminaryPolicy = pol);
            _loadActiveFeature();
          },
          allowModernPlanets: _allowModernMasterPlanets,
          onAllowModernPlanetsChanged: (v) {
            setState(() => _allowModernMasterPlanets = v);
            _loadActiveFeature();
          },
          zrLotIndex: _zrLotIndex,
          onZrLotChanged: (lotIdx) {
            setState(() => _zrLotIndex = lotIdx);
            _loadActiveFeature();
          },
        );
      case 'temporal_research_lab':
        return _buildTemporalLabTemplate();
      case 'cyclic_index':
        return CyclicIndexView(key: ValueKey(_jdUt), jdUt: _jdUt);
      default:
        return buildObservatoryTropicalPanel(
          context,
          featureId: 'observatory_overview',
          chartContext: ctx,
          payload: _payload,
          boundsProfile: _boundsProfile,
          onBoundsChanged: (bp) {
            setState(() => _boundsProfile = bp);
            _loadActiveFeature();
          },
          masterLens: _masterLens,
          onMasterLensChanged: (lens) {
            setState(() => _masterLens = lens);
            _loadActiveFeature();
          },
          hellenisticMethod: _hellenisticMethod,
          onHellenisticMethodChanged: (m) {
            setState(() => _hellenisticMethod = m);
            _loadActiveFeature();
          },
          luminaryPolicy: _luminaryPolicy,
          onLuminaryPolicyChanged: (pol) {
            setState(() => _luminaryPolicy = pol);
            _loadActiveFeature();
          },
          allowModernPlanets: _allowModernMasterPlanets,
          onAllowModernPlanetsChanged: (v) {
            setState(() => _allowModernMasterPlanets = v);
            _loadActiveFeature();
          },
          zrLotIndex: _zrLotIndex,
          onZrLotChanged: (lotIdx) {
            setState(() => _zrLotIndex = lotIdx);
            _loadActiveFeature();
          },
        );
    }
  }

  Widget _buildTemporalLabTemplate() {
    final rep = _payload ?? const {};
    final trace = asMapList(rep['trace']);
    final matches = asMapList(rep['matches']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AstroSectionCard(
          title: l10nOf(context).toolObsQueryBuilderTitle,
          subtitle: l10nOf(context).toolObsQueryBuilderSubtitle,
          icon: PIcons.query_stats_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10nOf(context).toolObsProfectionCondition, style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [1, 4, 7, 10, 11].map((h) => ChoiceChip(
                  label: Text('H$h', style: const TextStyle(fontSize: 11)),
                  selected: _profectionHouse == h,
                  visualDensity: AppDensity.compact,
                  onSelected: (_) => setState(() => _profectionHouse = h),
                )).toList(),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('temporal_run_query_btn'),
                    onPressed: _loadActiveFeature,
                    icon: const Icon(PIcons.play_arrow_rounded, size: 17),
                    label: Text(l10nOf(context).obsRunQueryButton),
                  ),
                  OutlinedButton.icon(
                    key: const Key('temporal_save_query_btn'),
                    onPressed: () async {
                      await ParabolaBridge().saveTemporalQuery({
                        'id': 'prof_h$_profectionHouse',
                        'name': 'Profection H$_profectionHouse Search',
                        'birthJdUt': _jdUt,
                        'birthLat': _lat,
                        'birthLon': _lon,
                        'startJd': _jdUt,
                        'endJd': _jdUt + 365.25 * 5.0,
                        'predicates': [
                          {'kind': 'annual_profection', 'house': _profectionHouse},
                        ],
                      });
                      _savedQueries = await ParabolaBridge().listTemporalQueries();
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(PIcons.bookmark_add_outlined, size: 16),
                    label: Text(
                      l10nOf(context).obsSaveQueryButton(_savedQueries.length),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final txt = await ParabolaBridge().exportTemporalQuery(rep, 'csv');
                      setState(() => _temporalExportText = txt);
                      await Clipboard.setData(ClipboardData(text: txt));
                    },
                    child: Text(l10nOf(context).obsExportCsvButton),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (trace.isNotEmpty)
          AstroSectionCard(
            title: l10nOf(context).toolObsTraceTitle,
            icon: PIcons.speed_rounded,
            child: AstroScrollableDataTable(
              columns: [l10nOf(context).toolObsColPredicate, l10nOf(context).toolObsColSmithCost, l10nOf(context).toolObsColInput, l10nOf(context).toolObsColOut, l10nOf(context).toolObsColIntervals],
              rows: trace.map((t) => [
                '${t['predicate'] ?? ''}',
                ((t['smithScore'] as num?)?.toDouble() ?? 0).toStringAsFixed(1),
                ((t['inputDays'] as num?)?.toDouble() ?? 0).toStringAsFixed(1),
                ((t['survivingDays'] as num?)?.toDouble() ?? 0).toStringAsFixed(1),
                '${t['survivingIntervals'] ?? 0}',
              ]).toList(),
            ),
          ),
        const SizedBox(height: 10),
        AstroSectionCard(
          title: l10nOf(context).toolObsMatchingIntervals(matches.length),
          icon: PIcons.date_range_rounded,
          child: matches.isEmpty
              ? Text(l10nOf(context).toolObsTapRunQuery(l10nOf(context).obsRunQueryButton), style: const TextStyle(fontSize: 12))
              : Column(
                  children: matches.take(15).map((m) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${m['startUtc']} -> ${m['endUtc']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${((m['durationDays'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)} d • ${((m['evidence'] as List?) ?? const []).join(', ')}',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                  )).toList(),
                ),
        ),
        if (_temporalExportText.isNotEmpty) ...[
          const SizedBox(height: 10),
          AstroCollapsiblePanel(
            title: l10nOf(context).toolObsExportedCsv,
            initiallyExpanded: true,
            child: SelectableText(
              _temporalExportText,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ],
      ],
    );
  }
}
